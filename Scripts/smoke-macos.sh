#!/bin/bash
# Only launch freshly packaged test apps on a disposable macOS CI runner.
set -euo pipefail
cd "$(dirname "$0")/../Artifacts/ApplicationIsolationManager"
pids=()
cleanup_aim_processes() {
    set +u
    for pid in "${pids[@]}"; do
        kill -TERM "$pid" 2>/dev/null || true
    done
}
trap cleanup_aim_processes EXIT
for name in "SkydiveWeChatGuard" "AIM Target" "AIM Control"; do
    app="$PWD/$name.app"
    exe="$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
    codesign --verify --strict "$app"
    for language in en zh-Hans; do
        plutil -lint "$app/Contents/Resources/$language.lproj/Localizable.strings"
    done
    codesign --display --entitlements - --xml "$app" | python3 -c '
import plistlib, sys
blob = sys.stdin.buffer.read()
if not blob.startswith((b"<?xml", b"<plist", b"bplist")):
    sys.exit("Expected signed entitlements in XML, got " + repr(blob[:60]))
actual = plistlib.loads(blob)
expected = {"com.apple.security.app-sandbox": True}
if sys.argv[1] == "SkydiveWeChatGuard":
    expected["com.apple.security.files.user-selected.read-write"] = True
if actual != expected:
    sys.exit("Unexpected signed entitlements")
' "$exe"
    if [[ "$exe" == SkydiveWeChatGuard ]]; then
        [[ "$(plutil -extract LSUIElement raw "$app/Contents/Info.plist")" == true ]]
        [[ -s "$app/Contents/Resources/AIM.icns" ]]
    else
        [[ "$(plutil -extract LSUIElement raw "$app/Contents/Info.plist")" == false ]]
    fi
    "$app/Contents/MacOS/$exe" &
    pids+=("$!")
    sleep 2
    kill -0 "$!"
    echo "$exe started"
done
sleep 2
for pid in "${pids[@]}"; do kill -0 "$pid"; done
check_aim_activation() {
    /usr/bin/swift - "$1" "$2" "$3" <<'SWIFT'
import AppKit

guard let pid = Int32(CommandLine.arguments[1]),
      let app = NSRunningApplication(processIdentifier: pid),
      app.bundleIdentifier == CommandLine.arguments[3],
      app.activationPolicy == .accessory else {
    fatalError("Expected the packaged manager to be running with accessory activation policy")
}
print("Verified accessory status for packaged SkydiveWeChatGuard " + CommandLine.arguments[2])
SWIFT
}

check_aim_activation "${pids[0]}" "in the menu bar" "local.aim.Manager"
echo "Three processes remained running. Vendor behavior is outside this check."
# Relaunch the same executable with its settings visible. Only stop the process
# that this script owns. Do not terminate another copy by name or bundle ID.
kill -TERM "${pids[0]}"
wait "${pids[0]}" 2>/dev/null || true
"$PWD/SkydiveWeChatGuard.app/Contents/MacOS/SkydiveWeChatGuard" --settings &
pids[0]="$!"
sleep 2
check_aim_activation "${pids[0]}" "launched with --settings" "local.aim.Manager"
kill -TERM "${pids[0]}"
wait "${pids[0]}" 2>/dev/null || true
auto="$PWD/../SkydiveWeChatGuard-AutoQuit.app"
codesign --verify --strict "$auto"
codesign --display --entitlements - --xml "$auto" | python3 -c '
import sys, plistlib
raw = sys.stdin.buffer.read()
if raw and plistlib.loads(raw) != {}:
    sys.exit("Unexpected entitlements in the optional Auto Quit app")
'
[[ "$(plutil -extract LSUIElement raw "$auto/Contents/Info.plist")" == true ]]
"$auto/Contents/MacOS/SkydiveWeChatGuardAutoQuit" --settings &
pids[0]="$!"
sleep 2
check_aim_activation "${pids[0]}" "Auto Quit edition" "local.aim.Manager.AutoQuit"
"$auto/Contents/MacOS/SkydiveWeChatGuardAutoQuit" &
duplicate=$!
for retry in {1..20}; do
    if ! kill -0 "$duplicate" 2>/dev/null; then break; fi
    sleep 0.25
done
if kill -0 "$duplicate" 2>/dev/null; then
    kill -TERM "$duplicate" 2>/dev/null || true
    echo "A second Auto Quit instance remained running" >&2
    exit 1
fi
wait "$duplicate"
kill -0 "${pids[0]}"
echo "Only the original Auto Quit instance remained active."
