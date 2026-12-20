#!/bin/bash
# usage: MODEL=phantom bash tools/magnafit/cuts/batch_model.sh   (run from the repo root; cut_model.py must have produced build/cuts/$MODEL/full)
set -e
B="/c/Program Files/Blender Foundation/Blender 5.2/blender.exe"; T=tools/magnafit/cuts; O=build/cuts/$MODEL
"$B" -b $O/full/eclipse_cuts.blend -P $T/validate_cuts.py 2>&1 | grep -E "VALID |Error|Trace" || true
"$B" -b $O/full/eclipse_cuts.blend -P $T/render_full.py -- $O/full/render 2>&1 | grep -E "RENDERFULL|Error|Trace" || true
python -I $T/mk_pieces.py $O/full
mkdir -p $O/conn; cp $O/full/report.json $O/full/connectors.json $O/conn/
"$B" -b $O/full/eclipse_cuts.blend -P $T/connectors_all.py -- $O/conn 2>&1 | grep -E "CONN|Error|Trace" || true
cp $O/full/render/pieces.json $O/conn/pieces.json
"$B" -b $O/conn/eclipse_cuts_conn.blend -P $T/validate_conn.py 2>&1 | grep -E "VALIDCONN|Error|Trace" || true
python -I $T/mk_samples.py $O/conn
"$B" -b $O/conn/eclipse_cuts_conn.blend -P $T/render_pilot.py -- $O/conn/render 2>&1 | grep -E "RENDERPILOT|Error|Trace" || true
echo BATCHDONE
