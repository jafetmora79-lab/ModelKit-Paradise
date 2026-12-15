# Credits & asset licenses

Record the source, author and license of EVERY third-party asset before it goes in the game.
"No license listed" means all rights reserved - do not use.

| Asset | Source URL | Author | License | Commercial OK? | Notes |
|---|---|---|---|---|---|
| Wolf mech kit (`assets/kits/wolf/`) | generated in this project (`tools/build_wolf.py`), based on a ChatGPT-made concept sheet | - | project-owned | yes | Check the AI image terms you used for the reference before release |

## Wolf kit (Meshy-derived)
Mesh generated with Meshy AI from an AI concept image, cut into parts with Blender. Check Meshy's plan terms (commercial use) before release.

## Rhino kit (Meshy-derived)
Meshy "Mecha Rhino" GLB, cut with tools/blender/cut_rhino.py. Check Meshy's plan terms before release.

## Pipeline audit (rhino)
Stage 1 (GLB in Godot) and stage 2 (Blender import/export) are pixel-identical. The loss came from stage 3: voxel remesh + decimate 0.45 + per-vertex colour baking.
The rhino is now cut with `tools/blender/cut_rhino.py`: original faces/UVs/material/normals are kept, only the body is bisected on planes (caps use a neutral texel), pegs/holes are booleans.
Renders: docs/audit/. Lab: `tests/lab.gd`.
