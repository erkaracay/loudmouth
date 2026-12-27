#!/bin/bash
# Puts a certificate into a keychain of its own on a disposable build machine:
# Scripts/use-certificate.sh <certificate.p12> <password>
set -euo pipefail
[[ ${CI:-} == true ]] || { echo "Only for build machines." >&2; exit 1; }
keychain="$RUNNER_TEMP/loudmouth-$(uuidgen).keychain-db"
lock=$(uuidgen)
security create-keychain -p "$lock" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$lock" "$keychain"
security import "$1" -P "$2" -k "$keychain" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$lock" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
