#!/bin/bash
# Writes the file in which installed copies look for a new version:
# Scripts/make-appcast.sh <image> <version> <address of the image> < update key
set -euo pipefail
cd "$(dirname "$0")/.."
signature=$(.build/artifacts/sparkle/Sparkle/bin/sign_update --ed-key-file - "$1")
cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Loudmouth</title>
    <item>
      <title>$2</title>
      <sparkle:version>$2</sparkle:version>
      <sparkle:shortVersionString>$2</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.4</sparkle:minimumSystemVersion>
      <enclosure url="$3" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
