#!/bin/bash
# Packs an app into a disk image for people to download: Scripts/make-dmg.sh <app> <image>
set -euo pipefail
cd "$(dirname "$0")/.."
tools=.build/dmgbuild
[[ -x $tools/bin/dmgbuild ]] || { python3 -m venv $tools && $tools/bin/pip install --quiet dmgbuild==2.0.0; }
rm -f "$2"
$tools/bin/dmgbuild -s Support/dmg.py -D app="$1" Loudmouth "$2"
