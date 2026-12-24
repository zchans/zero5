#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${GODOT_BIN:-}" ]]; then
    python3 tools/restore_project.py --assets-only
else
    python3 tools/restore_project.py
fi
godot="${GODOT_BIN:-godot}"
if [[ -z "${GODOT_BIN:-}" && -x tools/godot-4.7/Godot_v4.7-stable_linux.x86_64 ]]; then
    godot=tools/godot-4.7/Godot_v4.7-stable_linux.x86_64
fi
version=$("$godot" --version)
echo "$version"
[[ $version == 4.7.stable* ]] || { echo 'Expected Godot 4.7 Stable' >&2; exit 1; }
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export XDG_DATA_HOME="$temp/data" XDG_CONFIG_HOME="$temp/config" XDG_CACHE_HOME="$temp/cache"
timeout 120 "$godot" --headless --path prototype --import
for test in initial_menu_test input_prompts_test audio_release_test input_chords_test clearance_test layout_test skyway_test factory_layout_test factory_conveyor_test factory_door_layout_test factory_connection_test factory_tileset_test factory_sprite_edge_test factory_zone_baseline_test level_loader_test repair_lab_test repair_retry_test foundry_route_test foundry_safety_test; do
    timeout 90 "$godot" --headless --fixed-fps 60 --path prototype --script "res://tests/$test.gd" 2>&1 | tee "$temp/$test.log"
    if grep -Eq 'SCRIPT ERROR:|^ERROR:|failure\(s\)' "$temp/$test.log"; then exit 1; fi
    echo "PASS $test"
done

# Physics order, shots, boss windows, boss regression, belt phases, animation lifetimes, room transitions, jump tolerances, the camera, added zones, exported levels, the ways between their rooms and the keys of a real playtest must be render-independent.
for test in runtime_order_test factory_guard_fire_test factory_boss_window_test factory_boss_regression_test factory_machinery_test factory_animation_regression_test factory_passage_test factory_jump_tolerance_test factory_camera_test factory_new_zone_test level_play_test level_passages_test level_events_test level_props_test editor_demo_test; do
    reference=""
    for fps in 30 60 120 144; do
        log="$temp/$test-$fps.log"
        timeout 30 "$godot" --headless --fixed-fps "$fps" --path prototype --script "res://tests/$test.gd" > "$log" 2>&1 || { cat "$log"; exit 1; }
        if grep -Eq 'SCRIPT ERROR:|^ERROR:' "$log"; then cat "$log"; exit 1; fi
        case "$test" in
            runtime_order_test) trace=$(grep '^RUNTIME trace=' "$log") ;;
            factory_guard_fire_test) trace=$(grep '^GUARD RESULT ' "$log") ;;
            factory_boss_window_test) trace=$(grep '^BOSS RESULT ' "$log") ;;
            factory_boss_regression_test) trace=$(grep '^BOSS REGRESSION ' "$log") ;;
            factory_machinery_test) trace=$(grep '^BELT RESULT ' "$log") ;;
            factory_animation_regression_test) trace=$(grep '^ANIMATION RESULT ' "$log") ;;
            factory_passage_test) trace=$(grep '^PASSAGE RESULT ' "$log") ;;
            factory_jump_tolerance_test) trace=$(grep '^TOLERANCE RESULT ' "$log") ;;
            factory_camera_test) trace=$(grep '^CAMERA RESULT ' "$log") ;;
            factory_new_zone_test) trace=$(grep '^NEW ZONE RESULT ' "$log") ;;
            level_play_test) trace=$(grep '^LEVEL RESULT ' "$log") ;;
            level_passages_test) trace=$(grep '^PASSAGES RESULT ' "$log") ;;
            level_events_test) trace=$(grep '^EVENTS RESULT ' "$log") ;;
            level_props_test) trace=$(grep '^ED13 PROPS RESULT ' "$log") ;;
            editor_demo_test) trace=$(grep '^EDITOR DEMO RESULT ' "$log") ;;
        esac
        echo "$fps FPS $trace"
        if [[ -n "$reference" && "$trace" != "$reference" ]]; then echo "$test replay mismatch"; cat "$log"; exit 1; fi
        reference=$trace
    done
    echo "PASS $test"
done
