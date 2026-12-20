#!/bin/bash
# Build an install image from the already signed app. Do not modify the app.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/Artifacts/ApplicationIsolationManager/IsolationMenu.app"
codesign --verify --strict "$app"
stage="$(mktemp -d "$PWD/.build/aim-image.XXXXXX")"
root="$stage/volume"
mounted="$stage/check"
image="$stage/AIM-Menu-arm64.dmg"
mkdir -p "$root" "$mounted"
ditto "$app" "$root/IsolationMenu.app"
ln -s /Applications "$root/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "Application Isolation Manager" \
    -srcfolder "$root" "$image"
hdiutil verify "$image"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mounted" "$image"
detach_aim_image() {
    hdiutil detach "$mounted" >/dev/null
}
trap detach_aim_image EXIT
test "$(readlink "$mounted/Applications")" = /Applications
codesign --verify --strict "$mounted/IsolationMenu.app"
diff -qr "$app/Contents" "$mounted/IsolationMenu.app/Contents"
detach_aim_image
trap - EXIT
mv "$image" Artifacts/
echo "Verified installed app contents and Applications link on the read-only DMG."
