# Azure Emperor (MF-01) source

`master.glb.part00..02` is the owner's textured Meshy model, split because it is over GitHub's 100 MB file limit.
Joined (`cat master.glb.part0* > textured.glb`) it is byte for byte the supplied file (101,490,148 bytes).
It is the immutable master: nothing writes to it.

Rebuild the kit: `sh tools/dragon/build.sh` (Blender 5.2; prep.py joins the parts itself, then cut.py, order.py,
export_game.py). Review sheets: `tools/dragon/sheets.py` then `compose.py`; every part on its own: `partsheet.py`.
