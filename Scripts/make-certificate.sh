#!/bin/bash
# Makes a certificate for signing the app: Scripts/make-certificate.sh <name> <folder> <password>
# The folder gets certificate.p12. Free and self-made, so macOS does not know who it belongs to.
set -euo pipefail
name=$1 folder=$2 password=$3
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/settings" <<CONF
[req]
distinguished_name = who
x509_extensions = use
prompt = no
[who]
CN = $name
[use]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
# The system's own openssl writes files that the keychain can read.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 10950 -config "$work/settings" \
    -keyout "$work/key.pem" -out "$work/certificate.pem" 2> /dev/null
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$work/key.pem" -in "$work/certificate.pem" \
    -out "$folder/certificate.p12" -passout "pass:$password"
