#!/bin/bash
# Updates a real installed copy from a disk image on a disposable build machine: is the new version
# running afterwards, does it keep the audio permission, and is a wrongly signed one refused?
# $1: a folder for pictures of the disk image, if wanted.
set -uo pipefail
cd "$(dirname "$0")/.."
[[ ${CI:-} == true ]] || { echo "Only for build machines." >&2; exit 1; }
failed=0
say() { if [[ $1 == 0 ]]; then echo "ok: $2"; else echo "FAILED: $2"; failed=1; fi; }
wait_for() { for _ in $(seq 90); do "$@" > /dev/null 2>&1 && return 0; sleep 1; done; return 1; }

work="$RUNNER_TEMP/update"
installed=/Applications/Loudmouth.app
log=~/Library/Logs/Loudmouth.log
mkdir -p "$work/site"
Scripts/make-certificate.sh Loudmouth "$work" test && Scripts/use-certificate.sh "$work/certificate.p12" test || exit 1
keys=$(swift Scripts/make-update-key.swift)
secret=$(head -1 <<< "$keys")

# A copy of build/Loudmouth.app that looks for updates on this machine.
version_of() { /usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$1/Contents/Info.plist"; }
is_version() { [[ $(version_of "$installed") == "$1" ]] && pgrep -xq Loudmouth; }
make_version() {
    local app="$work/$1/Loudmouth.app"
    mkdir -p "$work/$1"
    ditto build/Loudmouth.app "$app"
    /usr/libexec/PlistBuddy -c "Delete :SUPublicEDKey" "$app/Contents/Info.plist" > /dev/null 2>&1
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $1" -c "Set :CFBundleShortVersionString $1" \
        -c "Set :SUFeedURL http://localhost:8123/appcast.xml" -c "Add :SUPublicEDKey string $(tail -1 <<< "$keys")" \
        -c "Add :NSAppTransportSecurity dict" -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$app/Contents/Info.plist"
    Scripts/sign.sh "$app"
}
publish() {
    Scripts/make-dmg.sh "$work/$1/Loudmouth.app" "$work/site/Loudmouth.dmg" > /dev/null &&
        Scripts/make-appcast.sh "$work/site/Loudmouth.dmg" "$1" http://localhost:8123/Loudmouth.dmg <<< "$2" > "$work/site/appcast.xml"
}
quit() { pkill -TERM -x Loudmouth; sleep 2; }

make_version 0.0.1 && make_version 0.0.2 && publish 0.0.2 "$secret"
say $? "packs a new version"
swift Scripts/check-update.swift "$work/0.0.1/Loudmouth.app/Contents/Info.plist" "$work/site/Loudmouth.dmg" "$work/site/appcast.xml" || failed=1
python3 -m http.server 8123 --directory "$work/site" > /dev/null 2>&1 &
server=$!
rule=$(codesign -d -r- "$work/0.0.1/Loudmouth.app" 2> /dev/null | sed 's/^designated => //')
echo "macOS knows the app by: $rule"
codesign --verify -R="$rule" "$work/0.0.2/Loudmouth.app"
say $? "the new version counts as the same app"

if [[ -n ${1:-} ]]; then
    open "$work/site/Loudmouth.dmg"
    sleep 4
    screencapture -x "$1/dmg-light.png"
    osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
    sleep 3
    screencapture -x "$1/dmg-dark.png"
    osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'
    hdiutil detach -quiet /Volumes/Loudmouth
fi

# Someone allowed the old version to hear other apps.
rm -rf "$installed" "$log"
ditto "$work/0.0.1/Loudmouth.app" "$installed"
tcc="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
csreq -r="$rule" -b "$work/rule"
sqlite3 "$tcc" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, csreq, flags)
    VALUES ('kTCCServiceAudioCapture', 'io.github.erkaracay.loudmouth', 0, 2, 4, 1, X'$(xxd -p "$work/rule" | tr -d '\n')', 0);"
allowed=$?
killall tccd
permission() { open "$installed"; sleep 3; grep "audio permission" "$log" | tail -1; }

echo "--- update"
open "$installed" --args --update
wait_for is_version 0.0.2
say $? "installs the new version and opens it"
sleep 2
cat "$log"
grep -q "Loudmouth quit$" "$log"
say $? "the old version quit properly"
[[ $(grep -c "Loudmouth started" "$log") == 2 ]]
say $? "opened once"
if [[ $allowed == 0 ]]; then
    [[ $(permission) == *allowed ]]
    say $? "keeps the audio permission"
else
    echo "skipped: macOS keeps the permissions of this machine out of reach"
fi
quit

echo "--- an update signed by someone else"
rm -f "$log"
make_version 0.0.3 && publish 0.0.3 "$(swift Scripts/make-update-key.swift | head -1)"
open "$installed" --args --update
wait_for grep -q "update failed" "$log"
say $? "says that it failed"
[[ $(version_of "$installed") == 0.0.2 ]] && pgrep -xq Loudmouth
say $? "keeps the version it has"
quit

if [[ $allowed == 0 ]]; then
    echo "--- without the certificate, for comparison"
    rm -f "$log"
    codesign --force --sign - "$installed"
    [[ $(permission) != *allowed ]]
    say $? "macOS sees another app"
    quit
fi
kill $server
rm -rf "$installed"
exit $failed
