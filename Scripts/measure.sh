#!/bin/bash
# Compares what the Mac's own processes cost before, during and after the probe.
#
#   Scripts/measure.sh [seconds per phase] [probe options]
#   Scripts/measure.sh 300 --app com.spotify.client --volume 200 --eq "4,3,1,0,-1,0,1,2,3,3"
#
# Keep the same thing playing through all three phases.
set -euo pipefail
cd "$(dirname "$0")/.."

seconds=120
if [[ ${1:-} =~ ^[0-9]+$ ]]; then seconds=$1; shift; fi
app="$PWD/build/Loudmouth Probe.app"
[[ -d $app ]] || { echo "Run Scripts/build.sh probe first." >&2; exit 1; }
if pgrep -xq LoudmouthProbe; then echo "The probe is already running." >&2; exit 1; fi

out="build/measure-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
# macOS refuses to write an app's output straight into Desktop or Documents.
log=$(mktemp -t loudmouth-probe)
crashes() { find ~/Library/Logs/DiagnosticReports -name 'LoudmouthProbe*' 2>/dev/null | wc -l | tr -d ' '; }

# "pid name cpu-seconds" for the processes that must not work harder because of us.
sample() {
    ps -Axo pid=,time=,comm= | awk '
        { n = split($0, part, "/"); name = part[n]; if (n == 1) name = $3 }  # paths can hold spaces
        name ~ /^(coreaudiod|opendirectoryd|tccd|launchd|WindowServer|logd|LoudmouthProbe)$/ {
            k = split($2, t, ":"); s = 0
            for (i = 1; i <= k; i++) s = s * 60 + t[i]
            print $1, name, s
        }'
}

phase() {
    echo "$1, $seconds seconds"
    sample > "$out/$1.start"
    sleep "$seconds"
    sample > "$out/$1.end"
    awk -v seconds="$seconds" '
        NR == FNR { before[$1] = $3; next }
        { used[$2] += $3 - before[$1] }
        END { for (name in used) printf "%s %.2f\n", name, used[name] / seconds * 100 }
    ' "$out/$1.start" "$out/$1.end" | sort > "$out/$1.cpu"
}

reports=$(crashes)
trap 'pkill -TERM -x LoudmouthProbe || true; cp "$log" "$out/probe.log"' EXIT
phase before
open -g --stdout "$log" --stderr "$log" "$app" --args "$@"
sleep 5
pgrep -xq LoudmouthProbe || { echo "The probe did not stay open:" >&2; cat "$log" >&2; exit 1; }
phase during
pkill -TERM -x LoudmouthProbe || echo "The probe had already quit."
sleep 5
phase after

{
    printf '%-18s %8s %8s %8s\n' "CPU, % of a core" before during after
    for name in LoudmouthProbe coreaudiod opendirectoryd tccd launchd logd WindowServer; do
        printf '%-18s' "$name"
        for p in before during after; do
            printf ' %8s' "$(awk -v n="$name" '$1 == n { print $2; f = 1 } END { if (!f) print "-" }' "$out/$p.cpu")"
        done
        echo
    done
    echo "New crash reports: $(($(crashes) - reports))"
} | tee "$out/summary.txt"
echo
cat "$log"
echo "Saved in $out"
