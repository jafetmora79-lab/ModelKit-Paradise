#!/bin/sh
# Headless checks for every kit with painting data: data, workflow and start-mode tests (isolated user dir via override.cfg).
#   GODOT=/path/to/godot tools/paint/test_all.sh [kit ...]
G="${GODOT:-godot}"
KITS="$*"
[ -z "$KITS" ] && KITS=$(ls assets/paint)
for K in $KITS; do
  for T in paint_data_test paint_workflow_test paint_modes_test; do
    R=$(timeout 300 "$G" --headless --path . -s tests/$T.gd -- "$K" 2>&1 | grep -E "^FAIL|SCRIPT ERROR|TIMEOUT|^FAILS" | tr '\n' ';')
    echo "$K $T: $R"
  done
done
