#!/usr/bin/env bash
# Usage: build_and_run.sh [run|--build|--test|--release]
# The version comes from the file VERSION, and where updates come from, from script/release.conf.
# --test opens a copy that works on a scratch copy of the Dock's settings, never the real Dock.
# All but --release build "Dockit Dev", a copy with an identity of its own that never looks for updates,
# so that macOS keeps it apart from the released app. --release builds the app as it is published.
set -euo pipefail

MODE="${1:-run}"
case "$MODE" in run|--build|--test|--release) ;; *) sed -n '2,3p' "$0" >&2; exit 2 ;; esac

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Keep in sync with AppIdentity.
if [[ "$MODE" == --release ]]; then
  NAME="Dockit"; IDENTIFIER="local.docksorter.app"
else
  NAME="Dockit Dev"; IDENTIFIER="local.docksorter.app.dev"
fi
APP="$PROJECT_DIR/dist/$NAME.app"
MACOS_MIN_VERSION="14.0" # Keep in sync with Package.swift.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
# Record the actual linked SDK so AppKit adopts current system control styles.
BUILD=(swift build --package-path "$PROJECT_DIR" -c release
  -Xlinker -platform_version -Xlinker macos -Xlinker "$MACOS_MIN_VERSION" -Xlinker "$SDK_VERSION"
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
VERSION="$(tr -d '[:space:]' < "$PROJECT_DIR/VERSION")"
# shellcheck source=release.conf
source "$PROJECT_DIR/script/release.conf"
# Without a place to look for new versions, the app leaves updating off.
UPDATES=""
if [[ "$MODE" == --release && -n "${GITHUB_REPO:-}" ]]; then
  UPDATES="<key>SUFeedURL</key><string>https://github.com/$GITHUB_REPO/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>"
fi
# Shown in the About panel and in the Finder's Get Info.
COPYRIGHT="$(sed -n 's/^Copyright (c)/©/p' "$PROJECT_DIR/LICENSE")"
"${BUILD[@]}"

rm -rf -- "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# Only the part for this kind of Mac, which is all that the app itself is built for.
ditto --arch "$(uname -m)" \
  "$PROJECT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$SPARKLE"
BIN_DIR="$("${BUILD[@]}" --show-bin-path)"
install -m 755 "$BIN_DIR/Dockit" "$BIN_DIR/DockHelper" "$BIN_DIR/DockGroup" "$APP/Contents/MacOS/"
cp -R "$PROJECT_DIR/Resources/Localizations/"*.lproj "$APP/Contents/Resources/"
if [[ "$MODE" == --release ]]; then
  cp "$PROJECT_DIR/Resources/AppIcon.icns" "$APP/Contents/Resources/"
else
  # Drawn once, and again when the drawing changes.
  DEV_ICON="$PROJECT_DIR/.build/DevIcon.icns"
  if [[ ! -f "$DEV_ICON" || "$PROJECT_DIR/script/make_icon.swift" -nt "$DEV_ICON" ]]; then
    swift "$PROJECT_DIR/script/make_icon.swift" "$DEV_ICON" dev
  fi
  cp "$DEV_ICON" "$APP/Contents/Resources/AppIcon.icns"
  # The name each language gives the app would otherwise be the released app's.
  for strings in "$APP/Contents/Resources/"*.lproj/InfoPlist.strings; do
    printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' "$NAME" "$NAME" > "$strings"
  done
fi
# Every group in the Dock carries its own copy of DockGroup, so the names kept for debugging are left out.
strip -x "$APP/Contents/MacOS/Dockit" "$APP/Contents/MacOS/DockHelper" "$APP/Contents/MacOS/DockGroup"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hant</string><string>zh-Hans</string><string>ja</string><string>ko</string><string>fr</string><string>de</string><string>es</string></array>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>Dockit</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$IDENTIFIER</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>$MACOS_MIN_VERSION</string>
  <key>NSHumanReadableCopyright</key><string>$COPYRIGHT</string>
  $UPDATES
</dict>
</plist>
PLIST
# macOS ties the Accessibility permission to the signature. With a certificate it survives new builds;
# without one ("-"), it has to be granted again each time.
IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ { print $2; exit }')"
# The hardened runtime only loads frameworks signed by the same team, which a build without a certificate has not got.
SIGN=(codesign --force --sign "${IDENTITY:--}")
if [[ -n "$IDENTITY" ]]; then SIGN+=(--options runtime); fi
# From the inside out: what Sparkle carries, then Sparkle, then the app's own programs, then the app.
B="$SPARKLE/Versions/B"
"${SIGN[@]}" "$B/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$B/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$B/Autoupdate" "$B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
"${SIGN[@]}" "$APP/Contents/MacOS/DockHelper" "$APP/Contents/MacOS/DockGroup"
"${SIGN[@]}" "$APP"

case "$MODE" in
  --build|--release) printf '%s\n' "$APP" ;;
  run) open "$APP" ;;
  --test)
    DATA="$(mktemp -d "${TMPDIR:-/tmp}/dockit-test.XXXXXX")"
    DOMAIN="local.docksorter.test"
    defaults export com.apple.dock "$DATA/dock.plist"
    defaults import "$DOMAIN" "$DATA/dock.plist"
    open -n --env "DOCKIT_DOMAIN=$DOMAIN" --env "DOCKIT_DATA_DIR=$DATA" "$APP"
    printf 'Scratch domain: %s\nData: %s\n' "$DOMAIN" "$DATA"
    ;;
esac
