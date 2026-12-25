#!/bin/bash
# Runs the probe against a real playing app. For disposable build machines only: it grants audio
# permission to the probe by editing the machine's permission database.
set -uo pipefail
cd "$(dirname "$0")/.."
[[ ${CI:-} == true ]] || { echo "Only for build machines. Use Scripts/measure.sh on your Mac." >&2; exit 1; }

app="$PWD/build/Loudmouth Probe.app"
failed=0
expect() { if grep -qE "$2" "$1"; then echo "ok: $3"; else echo "FAILED: $3"; failed=1; fi; }
probe() { local log=$1; shift; open -g -n --stdout "$PWD/$log" --stderr "$PWD/$log" "$app" --args "$@"; }
finish() { for _ in $(seq 40); do pgrep -xq LoudmouthProbe || return 0; sleep 0.5; done; echo "FAILED: still running"; failed=1; }

python3 - <<'PY'
import math, struct, wave
w = wave.open("tone.wav", "wb")
w.setparams((2, 2, 44100, 0, "NONE", ""))
w.writeframes(b"".join(struct.pack("<hh", *[int(9000 * math.sin(i / 16))] * 2) for i in range(44100 * 90)))
PY
afplay tone.wav &
sleep 1

echo "--- permission not answered yet"
probe wait.log --app proc:afplay --volume 300 --minutes 0.1
sleep 7; finish; cat wait.log
expect wait.log "waitingForPermission" "says that it waits for permission"
expect wait.log "quit \(time is up\)" "quits while it waits"

echo "--- permission granted"
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
    "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags)
     VALUES ('kTCCServiceAudioCapture', 'io.github.erkaracay.loudmouth.probe', 0, 2, 4, 1, 0);" || failed=1
killall tccd
sleep 1
probe loud.log --app proc:afplay --volume 400 --minutes 0.17 --every 3
sleep 5
sample LoudmouthProbe 1 -file sample.txt >/dev/null 2>&1; grep -A45 "loudmouth.audio" sample.txt | cut -c1-170 | head -50
for db in ~/Library "/Library"; do echo "$db"; sudo sqlite3 "$db/Application Support/com.apple.TCC/TCC.db" "SELECT service, client, client_type, auth_value, auth_reason, auth_version FROM access WHERE service LIKE '%Audio%' OR service LIKE '%Capture%' OR client LIKE '%loudmouth%'"; done
sudo log show --last 20s --style compact --predicate 'process == "tccd" AND eventMessage CONTAINS[c] "loudmouth"' | cut -c1-400 | tail -25
finish; cat loud.log
expect loud.log "started\(app: \"proc:afplay\"" "takes over the app's sound"
expect loud.log "peak 0\.99[0-9] limiter 0\.9" "boosts it and limits it"
expect loud.log "stopped" "hands it back"

echo "--- another device"
probe moved.log --app proc:afplay --device NullAudioDevice_UID --minutes 0.1 --every 3
sleep 7; finish; cat moved.log
expect moved.log "path proc:afplay on NullAudioDevice_UID peak 0\.27" "plays at the same level on the chosen device"

echo "--- crashes"
for i in 1 2; do probe "crash$i.log" --app proc:afplay --volume 50 --minutes 1; sleep 3; pkill -9 -x LoudmouthProbe; sleep 1; done
pgrep -xq LoudmouthProbe && { echo "FAILED: it came back by itself"; failed=1; } || echo "ok: stays closed after a crash"
probe safe.log --app proc:afplay --volume 50 --minutes 0.05
sleep 4; finish; cat safe.log
expect safe.log "safe mode" "leaves the sound alone after two crashes"
if grep -q "started" safe.log; then echo "FAILED: processed in safe mode"; failed=1; fi
pgrep -xq afplay && echo "ok: the app kept playing throughout" || { echo "FAILED: the app stopped"; failed=1; }
exit $failed
