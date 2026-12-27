#!/bin/bash
# Signs an app: Scripts/sign.sh <app> [certificate]
# With the "Loudmouth" certificate from Scripts/make-keys.sh, macOS sees every version as the same app
# and keeps its audio permission. Without it the signature is for this build only, and macOS asks again.
set -euo pipefail
app=$1
name=${2:-Loudmouth}
identity=$(security find-identity -p codesigning | awk -v name="\"$name\"" 'index($0, name) { print $2; exit }')
[[ -n $identity ]] || { identity=-; echo "Signed for this build only." >&2; }

sparkle="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d $sparkle ]]; then
    for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
        codesign --force --sign "$identity" "$part"
    done
fi
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
