#!/usr/bin/env bash
# Usage: release.sh <version>
# Builds that version, signs it for updating, and publishes it as a release on GitHub, after asking.
# Copies of the app that are already installed then find it by themselves.
set -euo pipefail

VERSION="${1:?Usage: release.sh <version>, for example 0.3.0}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=release.conf
source "$PROJECT_DIR/script/release.conf"
[[ -n "${GITHUB_REPO:-}" ]] || { echo "Set GITHUB_REPO in script/release.conf first." >&2; exit 1; }

printf '%s\n' "$VERSION" > "$PROJECT_DIR/VERSION"
"$PROJECT_DIR/script/build_and_run.sh" --release > /dev/null

# Only this version, so that the list of updates names nothing that is not published with it.
OUT="$PROJECT_DIR/dist/release"
rm -rf -- "$OUT"
mkdir -p "$OUT"
# A disk image with the app beside a link to Applications, to drag one onto the other: a small window with the
# two as large icons and nothing else, on Finder's own background, which is right in light and in dark appearance.
# Finder lays the window out, which it does on an image that can still be written to.
STAGE="$(mktemp -d)"
trap 'rm -rf -- "$STAGE"' EXIT
mkdir "$STAGE/root"
ditto "$PROJECT_DIR/dist/Dockit.app" "$STAGE/root/Dockit.app"
ln -s /Applications "$STAGE/root/Applications"
hdiutil create -quiet -volname "Dockit" -srcfolder "$STAGE/root" -fs HFS+ -format UDRW "$STAGE/draft.dmg"
# Finder calls a disk after the place it is at. One of its own, because a disk called Dockit may be open already.
DISK="dockit-release-$$"
mkdir "$STAGE/$DISK"
hdiutil attach -quiet -noautoopen -mountpoint "$STAGE/$DISK" "$STAGE/draft.dmg"
# The window is 560 by 340 and its title bar. Places are of the icons' middles, from the top left.
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$DISK"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 760, 488}
    set options to icon view options of container window
    set arrangement of options to not arranged
    set icon size of options to 128
    set text size of options to 13
    set position of item "Dockit.app" of container window to {160, 150}
    set position of item "Applications" of container window to {400, 150}
    update without registering applications
    -- Finder writes the layout down as the window closes, and the window's size only the second time.
    close
    open
    set bounds of container window to {200, 120, 760, 488}
    delay 2
    close
  end tell
end tell
APPLESCRIPT
sync
# Finder may still be holding the disk for a moment after its window has closed.
for attempt in 1 2 3 4 5; do
  hdiutil detach -quiet "$STAGE/$DISK" && break
  [[ "$attempt" != 5 ]] || { echo "The draft disk at $STAGE/$DISK would not eject." >&2; exit 1; }
  sleep 2
done
# The same name each time, which the website links to: releases/latest/download/Dockit.dmg.
hdiutil convert -quiet "$STAGE/draft.dmg" -format UDZO -o "$OUT/Dockit.dmg"
"$PROJECT_DIR/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" --account "$SPARKLE_KEY_ACCOUNT" \
  --download-url-prefix "https://github.com/$GITHUB_REPO/releases/download/v$VERSION/" -o "$OUT/appcast.xml" "$OUT"

echo "Ready in $OUT:"
ls "$OUT"
read -r -p "Publish v$VERSION to github.com/$GITHUB_REPO? [y/N] " answer
[[ "$answer" == [yY] ]] || { echo "Not published."; exit 0; }
gh release create "v$VERSION" "$OUT/Dockit.dmg" "$OUT/appcast.xml" \
  --repo "$GITHUB_REPO" --title "Dockit $VERSION" --generate-notes
