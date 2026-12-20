#!/bin/sh
# Headless integration checks (isolated user dir via override.cfg). GODOT=/path/to/godot sh tools/integration_check.sh > log
G="${GODOT:-godot}"
run() { # name, args...
  N="$1"; shift
  R=$(timeout 330 "$G" --headless --path . -s "$@" 2>&1 | grep -E "^FAIL|^FAILS|SCRIPT ERROR|TIMEOUT|^PASS$|PASSED|ALL PASS|MAGNAFIT LEGACY TEST|Parse Error" | sort | uniq -c | sort -rn | head -6 | tr '\n' ';' | cut -c1-400)
  echo "$N: $R"
}
for K in wolf rhino lion scorpion cheetah hyena panther bull lobster ironjaw rex ironcrest riftspine shatterback hellhorn phantom ravager bastion velocity eclipse; do
  run "smoke $K" tests/smoke_test.gd -- $K
done
run "title_menu" tests/title_menu_test.gd
run "stations" tests/stations_test.gd
run "articulation" tests/articulation_test.gd
run "legacy_save_test" tests/magnafit_legacy_test.gd
run "connector" tests/connector_test.gd
run "verified_graph" tests/verified_graph_test.gd
run "organizer" tests/organizer_check.gd
run "ui" tests/ui_test.gd
run "room" tests/room_test.gd
run "progression" tests/progression_test.gd
run "regression" tests/regression_test.gd
run "finish" tests/finish_test.gd
run "workbench wolf" tests/workbench_test.gd -- wolf
run "workbench rhino" tests/workbench_test.gd -- rhino
echo CHECKS_DONE
