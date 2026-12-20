#!/bin/bash
# runs tests/smoke_test.gd for every registered kit; writes <out>/smoke_<kit>.txt (last lines only)
G="/c/Users/Themo/Downloads/godot45/editor/Godot_v4.5-stable_win64_console.exe"; out=$1; shift; mkdir -p "$out"
for k in "$@"; do timeout 280 "$G" --headless --path . -s res://tests/smoke_test.gd -- $k > "$out/smoke_$k.full" 2>&1; echo "rc=$?" >> "$out/smoke_$k.full"; grep -E "^kit:|parts loaded|modules:|PASS|FAIL|rc=" "$out/smoke_$k.full" > "$out/smoke_$k.txt"; done
echo DONE > "$out/done"
