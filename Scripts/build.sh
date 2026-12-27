#!/bin/bash
# Builds "build/Loudmouth.app", or with "probe" the windowless "build/Loudmouth Probe.app".
set -euo pipefail
cd "$(dirname "$0")/.."

product=Loudmouth
app="build/Loudmouth.app"
plist=Support/Info.plist
if [[ ${1:-} == probe ]]; then
    product=LoudmouthProbe
    app="build/Loudmouth Probe.app"
    plist=Support/Probe-Info.plist
    shift
fi

# With "universal" it also runs on Intel Macs. That needs Xcode, not only the command line tools.
arch=()
[[ ${1:-} == universal ]] && arch=(--arch arm64 --arch x86_64)
swift build -c release ${arch[@]+"${arch[@]}"} --product $product
binary="$(swift build -c release ${arch[@]+"${arch[@]}"} --show-bin-path)/$product"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/"
cp "$plist" "$app/Contents/Info.plist"
if [[ $product == Loudmouth ]]; then
    sparkle="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks" "$app/Contents/Resources"
    cp Support/Loudmouth.icns "$app/Contents/Resources/"
    ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
    # Only apps in a sandbox need these.
    rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
fi
Scripts/sign.sh "$app"
echo "$app"
