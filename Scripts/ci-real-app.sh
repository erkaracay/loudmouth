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
w.writeframes(b"".join(struct.pack("<hh", *[int(9000 * math.sin(i / 16))] * 2) for i in range(44100 * 420)))
PY
afplay tone.wav &
sleep 1

echo "--- permission granted"
tcc="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
sound=yes
sqlite3 "$tcc" .tables > /dev/null 2>&1 || sound=no
if [[ $sound == no ]]; then
    echo "skipped: macOS 27 keeps this database out of reach, so sound is checked on a real Mac"
else
sqlite3 "$tcc" \
    "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags)
     VALUES ('kTCCServiceAudioCapture', 'io.github.erkaracay.loudmouth.probe', 0, 2, 4, 1, 0);" || failed=1
killall tccd
sleep 1
probe loud.log --app proc:afplay --volume 400 --minutes 0.17 --every 3
sleep 11; finish; cat loud.log
expect loud.log "started\(app: \"proc:afplay\"" "takes over the app's sound"
expect loud.log "peak 0\.99[0-9] limiter 0\.9" "boosts it and limits it"
expect loud.log "stopped" "hands it back"

echo "--- another device"
swiftc Scripts/ci-multi-output.swift -o build/MultiOutput && build/MultiOutput
"$app/Contents/MacOS/LoudmouthProbe" --list | head -5
# The Intel machines have one device, which is already the current output: use the Multi-Output one there.
other=NullAudioDevice_UID
"$app/Contents/MacOS/LoudmouthProbe" --list | grep -q "$other.*current output" && other=loudmouth-test-multi
probe moved.log --app proc:afplay --device "$other" --minutes 0.1 --every 3
sleep 7; finish; cat moved.log
expect moved.log "path proc:afplay on $other peak 0\.2[78]" "plays at the same level on the chosen device"

echo "--- a Multi-Output device"
probe multi.log --app proc:afplay --device loudmouth-test-multi --volume 200 --minutes 0.1 --every 3
sleep 7; finish; cat multi.log
expect multi.log "path proc:afplay on loudmouth-test-multi peak 0\.5[4-9]" "plays through a Multi-Output device"

echo "--- long runs: macOS sometimes stops filling a tap, and the app must not stay silent"
swiftc Scripts/ci-player.swift -o build/Player
cp build/Player build/Quiet
build/Player tone 125 & build/Quiet tone 5 zeros 95 tone 25 &
sleep 1
probe long1.log --app proc:afplay --volume 90 --minutes 2 --every 2
probe long2.log --app proc:Player --volume 90 --minutes 2 --every 2 --force
probe quiet.log --app proc:Quiet --volume 90 --minutes 2 --every 2 --force
sleep 122; finish; killall Player Quiet
brief() { grep -E "peak|event" "$1" | sed -E 's/ (path|event) / /; s/ proc.* peak ([0-9.]+) .*/ \1/' | awk '$2 != last { printf "%s %s | ", $1, $2 } { last = $2 } END { print "" }'; }
for f in long1 long2 quiet; do echo "$f: $(brief $f.log)"; done
for f in long1 long2; do
    awk '/peak/ { z = /peak 0\.000/ ? z + 1 : 0; if (z > 1) bad = 1 } END { exit bad }' $f.log && echo "ok: $f never stayed silent, $(grep -c recovered $f.log) recovered" || { echo "FAILED: $f stayed silent"; failed=1; }
done
expect quiet.log "waitingForSound" "leaves an app alone that plays silence"
[[ $(grep "peak" quiet.log | tail -1) == *"peak 0.22"* ]] && echo "ok: hears it when it starts again" || { echo "FAILED: missed the app when it started again"; failed=1; }

echo "--- a pause lets go of the output"
build/Player tone 4 stop 27 tone 30 &
sleep 1
probe pause.log --app proc:Player --volume 50 --minutes 0.7 --every 5 --force
sleep 43; finish; cat pause.log
if [[ $(grep -c "started" pause.log) == 2 ]]; then echo "ok: let go in the pause and came back"; else echo "FAILED: held the output through the pause"; failed=1; fi
fi

echo "--- crashes"
for i in 1 2; do probe "crash$i.log" --app proc:afplay --volume 50 --minutes 1; sleep 3; pkill -9 -x LoudmouthProbe; sleep 1; done
pgrep -xq LoudmouthProbe && { echo "FAILED: it came back by itself"; failed=1; } || echo "ok: stays closed after a crash"
probe safe.log --app proc:afplay --volume 50 --minutes 0.05
sleep 4; finish; cat safe.log
expect safe.log "safe mode" "leaves the sound alone after two crashes"
if grep -q "started" safe.log; then echo "FAILED: processed in safe mode"; failed=1; fi
echo "--- permission not answered yet"
# Last, because the open question keeps coreaudiod waiting for everyone after it.
rm -f ~/Library/Application\ Support/Loudmouth\ Probe/sessions.json
[[ $sound == yes ]] && sqlite3 "$tcc" "DELETE FROM access WHERE client = 'io.github.erkaracay.loudmouth.probe';"
killall tccd
sleep 1
probe wait.log --app proc:afplay --volume 300 --minutes 0.1
sleep 7; finish; cat wait.log
expect wait.log "waitingForPermission" "says that it waits for permission"
expect wait.log "quit \(time is up\)" "quits while it waits"

pgrep -xq afplay && echo "ok: the app kept playing throughout" || { echo "FAILED: the app stopped"; failed=1; }
exit $failed
