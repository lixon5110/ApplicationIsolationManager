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
for name in "IsolationMenu" "AIM Target" "AIM Control"; do
    app="$PWD/$name.app"
    exe="$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
    codesign --verify --strict "$app"
    codesign --display --entitlements - --xml "$app" | python3 -c '
import plistlib, sys
blob = sys.stdin.buffer.read()
if not blob.startswith((b"<?xml", b"<plist", b"bplist")):
    sys.exit("Expected signed entitlements in XML, got " + repr(blob[:60]))
actual = plistlib.loads(blob)
expected = {"com.apple.security.app-sandbox": True}
if sys.argv[1] == "IsolationMenu":
    expected["com.apple.security.files.user-selected.read-write"] = True
if actual != expected:
    sys.exit("Unexpected signed entitlements")
' "$exe"
    "$app/Contents/MacOS/$exe" &
    pids+=("$!")
    sleep 2
    kill -0 "$!"
    echo "$exe started"
done
sleep 2
for pid in "${pids[@]}"; do kill -0 "$pid"; done
echo "Three processes remained running. UI interaction and vendor behavior are not covered."
