#!/usr/bin/env bash
# AUD01: leave the game from each state with sound playing and read the engine's
# leak report. Uses the current display, or Xvfb when there is none.
set -uo pipefail
cd "$(dirname "$0")/.."
godot="${GODOT_BIN:-tools/godot-4.7/Godot_v4.7-stable_linux.x86_64}"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
display=()
if [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then display=(xvfb-run -a); fi
check() {
    local log="$temp/$1.log" code=0
    XDG_DATA_HOME="$temp/$1" timeout 60 "${display[@]}" "$godot" --verbose --path prototype \
        --script res://tests/audio_release_test.gd -- "exit=$1" > "$log" 2>&1 || code=$?
    if ((code)) || grep -Eq 'Leaked instance|still in use|SCRIPT ERROR' "$log"; then
        echo "FAIL $1 exit=$code"
        grep -E 'Leaked instance:|still in use|SCRIPT ERROR' "$log"
        return 1
    fi
    echo "PASS $1"
}
states=(factory boss clear foundry paused sfx title settings left)
failed=0
for ((i = 0; i < ${#states[@]}; i += 4)); do
    pids=()
    for state in "${states[@]:i:4}"; do check "$state" & pids+=($!); done
    for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
done
exit "$failed"
