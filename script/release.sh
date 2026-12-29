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
# A disk image with the app beside a link to Applications, to drag one onto the other.
STAGE="$(mktemp -d)"
trap 'rm -rf -- "$STAGE"' EXIT
ditto "$PROJECT_DIR/dist/Dockit.app" "$STAGE/Dockit.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Dockit" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$OUT/Dockit-$VERSION.dmg"
"$PROJECT_DIR/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" --account "$SPARKLE_KEY_ACCOUNT" \
  --download-url-prefix "https://github.com/$GITHUB_REPO/releases/download/v$VERSION/" -o "$OUT/appcast.xml" "$OUT"

echo "Ready in $OUT:"
ls "$OUT"
read -r -p "Publish v$VERSION to github.com/$GITHUB_REPO? [y/N] " answer
[[ "$answer" == [yY] ]] || { echo "Not published."; exit 0; }
gh release create "v$VERSION" "$OUT/Dockit-$VERSION.dmg" "$OUT/appcast.xml" \
  --repo "$GITHUB_REPO" --title "Dockit $VERSION" --generate-notes
