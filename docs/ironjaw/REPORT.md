# Ironjaw (mecha Komodo dragon) - manufacturing test, 2026-12-17

Isolated test. Nothing in the game or in existing kits changed. No Meshy credits used. No reference image was received, so the
model's own armour seams were the guide.

## Rebuild (about 1 minute)
    blender -b --factory-startup -P tools/ironjaw/cut.py -- source/meshy/ironjaw.glb source/ironjaw
    blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/render.py -- docs/ironjaw source/ironjaw/report.json
    blender -b source/ironjaw/ironjaw.blend -P tools/ironjaw/slide_test.py -- source/ironjaw/report.json
Blueprint: `tools/ironjaw/blueprint.py`. Numbers: `source/ironjaw/report.json`.

## Results
- 32 parts: chassis 2, armour 4 (front, rear, two flanks), head 4 (head, jaw, cockpit, neck), legs 4 x 4, tail 6.
- Each part is watertight and one connected piece. No two assembled parts overlap (threshold 2e-8).
- Volume after cutting equals the source (0.130574). Sampled source vertices (22,327) all lie on a part's original surface.
- 31 of 31 joints have a round peg and socket (clearance 0.0008 on a model 1.9 long). Checked inside solid material by ray tests.
- Slide-off test (0.006 / 0.015 / 0.035 along the peg): 28 free. Flank_L needs to go on before Chassis_Rear; Flank_R before
  Rear_R_Hip; Jaw catches very slightly on Head (3e-6) along the mouth line.
- Loose bits made by the cuts were joined to the part whose cut face they share (see `loose_pieces`); five slivers (about 3e-9
  in total) were deleted.

## Rough or not done
- 214,278 triangles (source 184,652). Far too heavy for the web game (current kits are about 23k).
- Left/right are mirrored cuts but not identical: the source is not symmetric (rear hips differ by about 20%, flanks 16%).
- Thin fins remain at some cut edges (foot tops, a tail edge). Cut faces are flat dark, untextured.
- Single round pegs do not stop rotation. Cockpit is a solid block. Peg fit not tried in the game or printed.
- No runners, manual, bags or game data.
