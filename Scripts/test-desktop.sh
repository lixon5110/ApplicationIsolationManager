#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || exit 1

# Reuse the debug objects built for XCTest. No test harness code goes into
# either release ZIP. This process has a separate temporary bundle identifier.
bin="$(swift build --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/aim-visual.XXXXXX")"
fixture="$stage/WindowFixture.app"
mkdir -p "$fixture/Contents/MacOS" "$PWD/Artifacts/Views"
plist="$fixture/Contents/Info.plist"
cp Resources/Info.plist "$plist"
plutil -replace CFBundleIdentifier -string "local.aim.WindowFixture" "$plist"
plutil -replace CFBundleExecutable -string "WindowFixture" "$plist"
python3 Scripts/localize.py "$fixture/Contents/Resources" Manager
xcrun swiftc -parse-as-library -swift-version 6 -target arm64-apple-macosx26.0 \
    -I "$bin/Modules" -profile-generate \
    "$PWD/Scripts/DesktopFixture.swift" \
    "$bin/IsolationMenu.build/"*.swift.o "$bin/IsolationCore.build/"*.swift.o \
    "$bin/TOMLDecoder.build/"*.swift.o -o "$fixture/Contents/MacOS/WindowFixture"
codesign --force --sign - "$fixture"
for language in zh-Hans en; do
    open -n -W --env GITHUB_ACTIONS=true --env RUNNER_ENVIRONMENT=github-hosted \
        --env "AIM_FIXTURE_LANGUAGE=$language" \
        --env "LLVM_PROFILE_FILE=$stage/window-$language.profraw" "$fixture" \
        --args -AppleLanguages "($language)"
    cat "Artifacts/desktop-check-$language.txt"
    test -s "Artifacts/Views/host-$language-native-rules.png"
    test -s "Artifacts/Views/host-$language-native-alert.png"
    test -s "Artifacts/Views/host-$language-native-preflight.png"
    test -s "Artifacts/Views/host-$language-native-host.png"
done
