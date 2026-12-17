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

## Lion kit (Meshy-derived)
Meshy-generated "Sabertooth" lion GLB (`source/meshy/lion.glb`), cut by `tools/kitpipe`. Check Meshy's plan terms (commercial use) before release.

## three.js TransformControls
`tools/region_painter/addons/controls/TransformControls.js` copied from npm package three@0.187.0, MIT licence, (c) three.js authors. Used by `tools/kit_corrector`.

## Scorpion kit - Venomstrike (Meshy-derived)
Meshy "Mecha Scorpion" GLB supplied by the project owner (source/meshy/scorpion.glb), cut with tools/kitpipe (arthropod template). Check Meshy's plan terms before release.

## Cheetah, hyena, panther, bull, lobster kits (Meshy-derived)
Meshy "Mecha Cheetah / Hyena / Panther / Bull / Lobster" 20k GLBs supplied by the project owner (`source/meshy/<name>.glb`), cut by `tools/kitpipe` (quadruped template; lobster: arthropod template). The lobster source had a half 4th walking leg on each side: islands 10 and 11 were deleted with `tools/blender/remove_islands.py` (untouched original kept as `source/meshy/lobster_original.glb`). Kit names are original. Check Meshy's plan terms (commercial use) before release.

## Bench props and box art
Original work made for this project: `assets/props/*.glb` (tools/blender/props.py) and `assets/kits/<kit>/<kit>_cover.jpg` / `_side.jpg`, rendered from the kit models listed above (tools/blender/render_box_art.py). No third-party assets added.

## Audio
All sound effects and the room tone are generated procedurally at run time by this project's code (no third-party audio). The music (`assets/audio/music/Sprue_Bounce.ogg`, `Late_Night_Build.ogg`, `Sunny_Sprue.ogg`, `Glue_Drying.ogg`) is original, synthesised by `tools/audio/make_music.py` for this project (no samples). Any other track added to `assets/audio/music/` must be listed here with author, source and licence.

## Ironjaw Komodo kit (Meshy-derived)
`source/meshy/ironjaw.glb`: owner's Meshy "Mecha Lizard" image-to-3D model. Check Meshy's plan terms (commercial use) before release.
