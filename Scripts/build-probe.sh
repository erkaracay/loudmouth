#!/bin/bash
# Builds "build/Loudmouth Probe.app".
set -euo pipefail
cd "$(dirname "$0")/.."

# "Scripts/build-probe.sh universal" also runs on Intel Macs. It needs Xcode, not only the command line tools.
arch=()
[[ ${1:-} == universal ]] && arch=(--arch arm64 --arch x86_64)
swift build -c release ${arch[@]+"${arch[@]}"} --product LoudmouthProbe
binary="$(swift build -c release ${arch[@]+"${arch[@]}"} --show-bin-path)/LoudmouthProbe"
app="build/Loudmouth Probe.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/"
cp Support/Probe-Info.plist "$app/Contents/Info.plist"
# Signed for this Mac only. macOS asks for audio permission again after each new build.
codesign --force --sign - "$app"
echo "$app"
