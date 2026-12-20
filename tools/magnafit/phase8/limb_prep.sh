#!/bin/sh
# usage: LIMB=leg_l sh tools/magnafit/phase8/limb_prep.sh   (system python with numpy/scipy; arm_l needs no prep, it is the frozen reference)
set -e
P=tools/magnafit/phase8
if [ -n "$(python -c "import sys; sys.path.insert(0,'$P'); import limb; print(limb.C.get('src',''))")" ]; then
python $P/transfer_seg.py
else
python $P/colour_classes.py build/p8/master.npz $(python -c "import sys; sys.path.insert(0,'$P'); import limb; print(limb.DIR)")/classes.npz
fi
python - <<PY
import sys, numpy as np; sys.path.insert(0, "$P"); import limb as LB
d = np.load("build/fused/eclipse/mesh.npz"); a = np.load(LB.DIR + "/classes.npz")["arm"]; c = LB.cen_m(d["cen"][a]) @ LB.AX; np.save(LB.DIR + "/s.npy", c - c.min()); print("s range", float(c.max() - c.min()))
PY
if [ "$(python -c "import sys; sys.path.insert(0,'$P'); import limb; print(limb.C['kind'])")" = "body" ]; then
python - <<PY
import sys, numpy as np; sys.path.insert(0, "$P"); import limb as LB
a = np.load(LB.DIR + "/classes.npz")["arm"]; np.savez(LB.DIR + "/plate_labels.npz", arm=a, lab=np.array([""] * len(a)))
PY
elif [ -z "$(python -c "import sys; sys.path.insert(0,'$P'); import limb; print(limb.C.get('src',''))")" ]; then python $P/labels.py; fi
