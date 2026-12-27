#!/bin/bash
# Opens the real app on a disposable build machine: does it stay open, idle, show its panel and quit properly?
# $1: a folder for the pictures.
set -uo pipefail
cd "$(dirname "$0")/.."
[[ ${CI:-} == true ]] || { echo "Only for build machines." >&2; exit 1; }
failed=0
say() { if [[ $1 == 0 ]]; then echo "ok: $2"; else echo "FAILED: $2"; failed=1; fi; }
cpu() { ps -o time= -p "$pid" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'; }
idle() { local a b; a=$(cpu); sleep 10; b=$(cpu); awk -v a="$a" -v b="$b" -v what="$1" 'BEGIN { printf "%s: %.2f%% of a core\n", what, (b - a) * 10; exit (b - a) * 10 > 2 }'; say $? "$1 is idle"; }

python3 - <<'PY'
import math, struct, wave
w = wave.open("tone.wav", "wb")
w.setparams((2, 2, 44100, 0, "NONE", ""))
w.writeframes(b"".join(struct.pack("<hh", *[int(3000 * math.sin(i / 16))] * 2) for i in range(44100 * 120)))
PY
afplay tone.wav &
open build/Loudmouth.app
sleep 3
pid=$(pgrep -x Loudmouth)
say $? "opens"
idle "in the menu bar"
open build/Loudmouth.app  # opening it again shows the panel
sleep 3
screencapture -x "$1/screen.png" && sips -Z 1600 "$1/screen.png" > /dev/null
idle "with the panel open"
ps -o rss= -p "$pid" | awk '{ printf "%.0f MB resident\n", $1 / 1024 }'
press() { osascript -e "tell application \"System Events\" to keystroke \"$1\" using command down"; sleep 2; }
press q
! pgrep -xq Loudmouth
say $? "Command-Q quits from the panel"
# With the permission given beforehand, macOS does not ask in the middle of the typing below.
sqlite3 "$HOME/Library/Application Support/com.apple.TCC/TCC.db" \
    "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags)
     VALUES ('kTCCServiceAudioCapture', 'io.github.erkaracay.loudmouth', 0, 2, 4, 1, 0);"
killall tccd; sleep 1
open build/Loudmouth.app && sleep 2
# The way people open it: another app stays in front.
osascript -e 'tell application "Finder" to activate' -e 'delay 1' \
    -e 'tell application "System Events" to click menu bar item 1 of menu bar 2 of process "Loudmouth"'
sleep 1
osascript -e 'tell application "System Events" to get name of first process whose frontmost is true'
screencapture -x "$1/clicked.png" && sips -Z 1600 "$1/clicked.png" > /dev/null
# Opens the EQ of the app in the first row and types two values.
click() { osascript -l JavaScript -e "ObjC.import('CoreGraphics'); const w = Application('System Events').processes['Loudmouth'].windows[0].position(); for (const kind of [1, 2]) { \$.CGEventPost(0, \$.CGEventCreateMouseEvent(null, kind, \$.CGPointMake(w[0] + $1, w[1] + $2), 0)); delay(0.05) }"; sleep 1; }
click 83 174
click 124 244
osascript -e 'tell application "System Events"' -e 'keystroke "2,3"' -e 'delay 0.5' -e 'keystroke tab' -e 'delay 0.5' \
    -e 'keystroke "-4.1"' -e 'delay 0.5' -e 'end tell'
screencapture -x "$1/typed.png" && sips -Z 1600 "$1/typed.png" > /dev/null
osascript -e 'tell application "System Events" to keystroke return'
sleep 1
screencapture -x "$1/typed-2.png" && sips -Z 1600 "$1/typed-2.png" > /dev/null
press q
! pgrep -xq Loudmouth
say $? "Command-Q quits while another app is in front"
defaults export io.github.erkaracay.loudmouth - | python3 -c 'import plistlib, sys; print(plistlib.loads(sys.stdin.buffer.read()))' | tee /dev/stderr | grep -q "2\.3.*-4\.\(1\|09\)"
say $? "bands can be typed"
open build/Loudmouth.app && sleep 2
open build/Loudmouth.app && sleep 2
press ,
screencapture -x "$1/settings-open.png" && sips -Z 1600 "$1/settings-open.png" > /dev/null
press q
! pgrep -xq Loudmouth
say $? "Command-Q quits from the settings"
open build/Loudmouth.app && sleep 2
pkill -TERM -x Loudmouth
sleep 2
! pgrep -xq Loudmouth
say $? "quits"
cat ~/Library/Logs/Loudmouth.log
grep -q "Loudmouth quit$" ~/Library/Logs/Loudmouth.log
say $? "leaves properly"
grep -qE "^[0-9-]{10} [0-9:.]{12} Loudmouth started" ~/Library/Logs/Loudmouth.log
say $? "writes the time"
[[ -z $(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i loudmouth) ]]
say $? "no crash report"
defaults read io.github.erkaracay.loudmouth | grep "Preferred Position"
killall afplay
exit $failed
