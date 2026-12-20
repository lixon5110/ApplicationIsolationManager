#!/bin/bash
# Build install images from the already signed apps. Do not modify the apps.
set -euo pipefail
cd "$(dirname "$0")/.."

build_guard_image() (
    app="$1"
    name="$(basename "$app" .app)"
    codesign --verify --strict "$app"
    stage="$(mktemp -d "$PWD/.build/aim-image.XXXXXX")"
    root="$stage/volume"
    mounted="$stage/check"
    image="$stage/$name-arm64.dmg"
    mkdir -p "$root" "$mounted"
    ditto "$app" "$root/$name.app"
    ln -s /Applications "$root/Applications"
    hdiutil create -quiet -format UDZO -fs HFS+ -volname "$2" -srcfolder "$root" "$image"
    hdiutil verify "$image"
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mounted" "$image"
    detach_guard_image() {
        hdiutil detach "$mounted" >/dev/null
    }
    trap detach_guard_image EXIT
    test "$(readlink "$mounted/Applications")" = /Applications
    codesign --verify --strict "$mounted/$name.app"
    diff -qr "$app/Contents" "$mounted/$name.app/Contents"
    detach_guard_image
    trap - EXIT
    mv "$image" Artifacts/
    echo "Verified $name and Applications link on the read-only DMG."
)

build_guard_image "$PWD/Artifacts/ApplicationIsolationManager/SkydiveWeChatGuard.app" "Skydive Guard for WeChat"
build_guard_image "$PWD/Artifacts/SkydiveWeChatGuard-AutoQuit.app" "Skydive Guard - Auto Quit"
