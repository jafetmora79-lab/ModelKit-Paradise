#!/bin/bash
# usage: MODEL=phantom bash tools/magnafit/cuts/package_viewer.sh  -> build/cuts/<Model>CutReview/ (exe + pck), after batch_model.sh
set -e
O=build/cuts/$MODEL; NAME="$(echo ${MODEL:0:1} | tr a-z A-Z)${MODEL:1}CutReview"; G="/c/Users/Themo/Downloads/godot45/editor/Godot_v4.5-stable_win64_console.exe"
GLBN=$(python -I -c "import sys;sys.path.insert(0,'tools/magnafit/cuts');import model;print(model.GLB)")
python -I - <<PY
import json
G=json.load(open("$O/full/render/pieces.json")); M=json.load(open("$O/conn/assembly_manual.json"))
for s in M["steps"]:
    e=G[s["piece"]]; e["install_step"]=s["step"]
    if s["marker"]: e["snap_marker"]=s["marker"]
    if s["connectors"]: e["connectors"]=s["connectors"]
    e["paint_exclude_materials"]=["INT_graphite","INT_plastic"]
json.dump(G,open("$O/conn/pieces_viewer.json","w"),indent=1)
PY
V=$O/vproj; mkdir -p $V; cp build/cuts/vproj/{main.gd,main.tscn,project.godot,export_presets.cfg} $V/; [ -f build/cuts/vproj/icon.svg ] && cp build/cuts/vproj/icon.svg $V/ || true
cp $O/conn/render/eclipse_cuts_conn.glb $V/eclipse_body.glb; cp $O/conn/pieces_viewer.json $V/pieces.json; cp source/meshy/$GLBN.glb $V/orig_body.glb
timeout 600 "$G" --headless --import --path $V >/dev/null 2>&1 || true
timeout 120 "$G" --headless --path $V -- --selftest 2>&1 | grep -E "SELFTEST|SCRIPT"
mkdir -p build/cuts/$NAME
timeout 400 "$G" --headless --path $V --export-pack "Windows Desktop" "$(cygpath -w $PWD/build/cuts/$NAME/$NAME.pck)" >/dev/null 2>&1 || true
cp build/pc/ModelKitParadise/ModelKitParadise.exe build/cuts/$NAME/$NAME.exe
echo "$MODEL cut-only review (33 pieces, concealed connectors, snap markers). Run $NAME.exe with the .pck beside it." > build/cuts/$NAME/README.txt
timeout 150 "$G" --rendering-driver opengl3 --resolution 1280x900 --path $V -- --assemble --dist 6.2 --yaw 0 --shot "$(cygpath -w $PWD/$O/viewer.png)" 2>&1 | grep -c SHOT || true
ls -la build/cuts/$NAME | tail -n 3
