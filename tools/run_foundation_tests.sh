#!/usr/bin/env bash
set -uo pipefail
project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
godot_bin="$project_root/tools/godot-4.7/Godot_v4.7-stable_linux.x86_64"
log_dir="${1:-/tmp/zero5-foundation-tests}"
mkdir -p "$log_dir"
failed=0
passed=0
for test_file in "$project_root"/prototype/tests/*test.gd; do
  test_name="$(basename "$test_file" .gd)"
  flags=()
  if [[ "$test_name" == foundry_* || "$test_name" == input_chords_test || "$test_name" == input_prompts_test || "$test_name" == audio_release_test || "$test_name" == skyway_test || "$test_name" == layout_test || "$test_name" == factory_layout_test || "$test_name" == factory_conveyor_test || "$test_name" == factory_guard_fire_test || "$test_name" == factory_boss_window_test || "$test_name" == factory_boss_regression_test || "$test_name" == factory_machinery_test || "$test_name" == factory_animation_regression_test || "$test_name" == factory_passage_test || "$test_name" == factory_door_layout_test || "$test_name" == factory_jump_tolerance_test || "$test_name" == factory_camera_test || "$test_name" == factory_zone_baseline_test || "$test_name" == factory_new_zone_test || "$test_name" == level_* || "$test_name" == repair_lab_test || "$test_name" == repair_retry_test || "$test_name" == runtime_order_test || "$test_name" == scrap_canyon_test ]]; then flags=(--fixed-fps 60); fi
  if timeout 90 "$godot_bin" --headless "${flags[@]}" --path "$project_root/prototype" --script "res://tests/$test_name.gd" >"$log_dir/$test_name.log" 2>&1 && ! rg -q 'SCRIPT ERROR:|^ERROR:|failure\(s\)' "$log_dir/$test_name.log"; then
    printf 'PASS %s\n' "$test_name"
    passed=$((passed + 1))
  else
    printf 'FAIL %s (see %s/%s.log)\n' "$test_name" "$log_dir" "$test_name"
    failed=$((failed + 1))
  fi
done
printf '%s passed, %s failed. Logs: %s\n' "$passed" "$failed" "$log_dir"
if (( failed > 0 )); then exit 1; fi
