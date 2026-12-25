#!/bin/bash
# Builds "build/Loudmouth Probe.app".
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product LoudmouthProbe
binary="$(swift build -c release --show-bin-path)/LoudmouthProbe"
app="build/Loudmouth Probe.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/"
cp Support/Probe-Info.plist "$app/Contents/Info.plist"
# Signed for this Mac only. macOS asks for audio permission again after each new build.
codesign --force --sign - "$app"
echo "$app"
