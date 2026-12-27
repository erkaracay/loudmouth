#!/bin/bash
# Run once, on your own Mac. Makes the certificate and the update key that every release is signed with,
# gives them to GitHub, and puts the public half into Support/Info.plist.
#
# Keep the folder it makes somewhere safe. Without it, installed copies can no longer be updated.
set -euo pipefail
cd "$(dirname "$0")/.."
# Outside the repository, where cleaning up cannot delete it.
folder="$HOME/Loudmouth keys"
[[ ! -e $folder ]] || { echo "There are keys already: $folder" >&2; exit 1; }
! /usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Support/Info.plist > /dev/null 2>&1 \
    || { echo "Support/Info.plist has an update key already. New keys would cut off the installed copies." >&2; exit 1; }

umask 077
mkdir "$folder"
password=$(uuidgen)
printf %s "$password" > "$folder/certificate-password.txt"
Scripts/make-certificate.sh Loudmouth "$folder" "$password"
keys=$(swift Scripts/make-update-key.swift)
printf %s "$(head -1 <<< "$keys")" > "$folder/update-key.txt"
/usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $(tail -1 <<< "$keys")" Support/Info.plist

# For builds on this Mac, so that they keep the audio permission too.
security import "$folder/certificate.p12" -P "$password" -T /usr/bin/codesign

if command -v gh > /dev/null && gh auth status > /dev/null 2>&1; then
    base64 -i "$folder/certificate.p12" | gh secret set CERTIFICATE
    gh secret set CERTIFICATE_PASSWORD < "$folder/certificate-password.txt"
    gh secret set UPDATE_KEY < "$folder/update-key.txt"
    echo "GitHub has the keys. Commit Support/Info.plist and keep a copy of \"$folder\"."
else
    echo "Add these on GitHub, under Settings > Secrets and variables > Actions:"
    echo "  CERTIFICATE           base64 -i \"$folder/certificate.p12\" | pbcopy"
    echo "  CERTIFICATE_PASSWORD  pbcopy < \"$folder/certificate-password.txt\""
    echo "  UPDATE_KEY            pbcopy < \"$folder/update-key.txt\""
    echo "Then commit Support/Info.plist and keep a copy of \"$folder\"."
fi
