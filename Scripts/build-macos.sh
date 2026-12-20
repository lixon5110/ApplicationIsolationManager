#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "请在原生 Apple Silicon macOS 26 环境构建。" >&2
    exit 1
fi

identity="${SIGN_IDENTITY:--}"
swift build -c release --arch arm64
bin="$(swift build -c release --arch arm64 --show-bin-path)"
mkdir -p Artifacts
stage="$(mktemp -d "$PWD/.build/aim-package.XXXXXX")"
out="$stage/ApplicationIsolationManager"
mkdir -p "$out"

xcrun swiftc -parse-as-library -target arm64-apple-macosx26.0 \
    Sources/IsolationMenu/BrandMark.swift Scripts/RenderIcon.swift -o "$stage/RenderIcon"
"$stage/RenderIcon" "$stage/AIM.iconset"
iconutil --convert icns --output "$stage/AIM.icns" "$stage/AIM.iconset"

bundle_app() {
    local name="$1" product="$2" exe="$3" bid="$4" profile="$5"
    local app="$out/$name.app" plist
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    plist="$app/Contents/Info.plist"
    cp Resources/Info.plist "$plist"
    if [[ "$profile" == Canary ]]; then
        plutil -replace CFBundleName -string "$name" "$plist"
        plutil -replace CFBundleDisplayName -string "$name" "$plist"
        plutil -replace CFBundleIdentifier -string "$bid" "$plist"
        plutil -replace CFBundleExecutable -string "$exe" "$plist"
        plutil -replace LSUIElement -bool false "$plist"
    else
        install -m 644 Docs/TOMLDecoder-LICENSE.md "$app/Contents/Resources/"
        install -m 644 "$stage/AIM.icns" "$app/Contents/Resources/AIM.icns"
        plutil -insert CFBundleIconFile -string AIM.icns "$plist"
    fi
    python3 Scripts/localize.py "$app/Contents/Resources" "$profile"
    plutil -lint "$plist" "Resources/$profile.entitlements"
    install -m 755 "$bin/$product" "$app/Contents/MacOS/$exe"
    codesign --force --options runtime --sign "$identity" \
        --entitlements "Resources/$profile.entitlements" "$app"
    codesign --verify --strict --verbose=2 "$app"
    lipo "$app/Contents/MacOS/$exe" -verify_arch arm64
    [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == "$bid" ]]
    [[ "$(plutil -extract CFBundleExecutable raw "$plist")" == "$exe" ]]
}

bundle_app IsolationMenu IsolationMenu IsolationMenu local.aim.Manager Manager
bundle_app "AIM Target" AccessCanary AIMTarget local.aim.Target Canary
bundle_app "AIM Control" AccessCanary AIMControl local.aim.Control Canary

cp README.md README.en.md "$out/"
cp -R Docs Examples "$out/"
mkdir -p "$out/Scripts"
cp Scripts/verify_policy.py "$out/Scripts/"
ditto -c -k --sequesterRsrc --keepParent "$out/IsolationMenu.app" "$stage/AIM-Menu-arm64.zip"
ditto -c -k --sequesterRsrc --keepParent "$out" "$stage/AIM-macOS-arm64.zip"
if [[ -e Artifacts/ApplicationIsolationManager ]]; then
    mv Artifacts/ApplicationIsolationManager "$stage/previous"
fi
mv "$out" Artifacts/
mv "$stage/AIM-macOS-arm64.zip" "$stage/AIM-Menu-arm64.zip" Artifacts/
echo "已构建 Artifacts/ApplicationIsolationManager/IsolationMenu.app"
