# MagnaFit production rollout report

Branch `exp/magnafit-rollout` (from `exp/magnafit-v1` ed6a6ae, approved phase 5C). `main` was not touched, nothing merged, no force push, no branch deleted. Zero Meshy credits.
Machine-readable inventory: `docs/magnafit/rollout_manifest.json`. Images: `docs/magnafit/rollout_images/`.

## Result per kit
Parts = production components. Quality = PASS/REVIEW/FAIL components (REVIEW = flags that come from the Meshy source itself: self-overlap, thin walls, open source edges). Gameplay test = production smoke test + production assembly check (every part reaches its target transform, every module attaches) + articulation test.

| kit | parts before | parts now | modules | connectors (invisible) | quality P/R/F | joints | gameplay tests | save compatibility |
|---|---|---|---|---|---|---|---|---|
| lion | 40 | 38 | 8 | 37 | 31/7/0 | 14 | PASS | legacy fallback kept |
| rhino | 40 | 49 | 8 | 48 | 35/14/0 | 13 | PASS | legacy fallback kept |
| scorpion | 34 | 45 | 10 | 44 | 24/21/0 | 19 | PASS | legacy fallback kept |
| cheetah | 32 | 35 | 8 | 34 | 16/19/0 | 13 | PASS | legacy fallback kept |
| hyena | 40 | 32 | 8 | 31 | 13/19/0 | 14 | PASS | legacy fallback kept |
| panther | 40 | 36 | 7 | 35 | 13/23/0 | 16 | PASS | legacy fallback kept |
| bull | 40 | 24 | 8 | 23 | 14/10/0 | 13 | PASS | legacy fallback kept |
| lobster | 16 | 37 | 10 | 36 | 18/19/0 | 17 | PASS | legacy fallback kept |
| wolf | 27 | 27 | 9 | - | n/a | 19 | unchanged, PASS | unchanged |
| ironjaw rex ironcrest riftspine shatterback hellhorn | unchanged | unchanged | | | | | PASS (smoke, assembly) | unchanged |
| phantom ravager bastion velocity eclipse | unchanged | unchanged | | | | | PASS (smoke, assembly) | unchanged |

Unchanged kits (12): wolf (hand-authored, 3 fused shells), 6 dinosaurs and 5 Neural Frame humanoids (single fused shell masters). The 11 are **blocked for now**, see `FEASIBILITY_BLOCKED.md` (feasibility is medium to medium-high via the existing cut boundaries).
Exceptions: bull `body_L_1` needed the automatic strict cap-pruning repair (FAIL 1123 px -> REVIEW 447 px visible reconstructed surface, same class as the approved lion head). Lobster master faces -y (config says +y), handled in the runner.

## What changed in the game
* Data only: new `<kit>_blockout.glb`, `<kit>_parts_flat.glb`, `scripts/<kit>_kitdata.gd` (generated), re-baked bag films, regenerated articulation entries (these 8 kits only, left/right chains forced symmetric).
* Code: `kit_defs.gd` (legacy selection), `kit.gd` (`INT_` interior surfaces keep their material, plastic-inside shader only for legacy kits), `box_scene.gd` (legacy bag film). `Kit._place()`, `connector_fit()`, snapping, tolerances, controls, camera, animations, sounds, manual, economy, prices, commissions, painting: untouched.
* Connectors: logical markers with `geometry=false` (no pegs, no extra geometry); positions are the closest-contact points of the parent/child surfaces.
* Legacy fallback: previous data is kept as `<kit>_legacy` (GLBs, kit data, bag film). A saved in-progress build that contains a part id that only the old kit has loads the legacy kit; everything else gets the new kit. Tested for all 8 kits (`tests/magnafit_legacy_test.gd`). No progress is reset and no reward duplicated, the owner's real saves were only read (never written); the owner has an in-progress lion, it keeps the legacy lion.

## Tests performed (all with an isolated APPDATA, never the real saves)
* smoke_test: all 9 mechanical animals incl. wolf, rhino: PASS
* production assembly check (`tests/magnafit_prod_shot.gd`): all 20 kits, every part exactly on its target (offset 0.0000), all modules attached
* articulation_test (all 20 kits): PASS
* magnafit_legacy_test: PASS (8 kits)
* workbench_test: wolf, rhino, lion, cheetah, scorpion, lobster, bull: everything passes **except two organizer checks ("piece stays in the organizer", "organizer carries its pieces")**. The same two fail on `main` (wolf, checked in a detached worktree), so they are not caused by this work. `finish_test` errors on `main` too (nil workbench, async startup).
* web export (Compatibility, tools/export_presets.web.cfg): succeeds, 0 errors, pck 364 MB; this branch adds about +24 MB (25 MB legacy copies, new kit data is 1.3 MB smaller than the old)
* viewer probe: 20 kits x 3 modes, no errors

## NOT performed
* real mouse/keyboard play-through of a whole build in a window (scripted tests only); audio not heard
* web build was exported, not opened in a browser
* the 7 quadrupeds were not compared against their masters pixel-for-pixel (lion was, in 5B/5C); quality = metrics + renders
* performance/load-time numbers vs baseline (only file sizes compared)
* review build not run to completion on a clean machine (first start imports assets)

## Reusable commands
```
python tools/magnafit/rollout/run_kit.py <kit> [kit ...] [--force] [--stage=build]   # resumable, hash-cached, writes build/magnafit_rollout/<kit>/
python tools/magnafit/install_production.py <kit> build/magnafit_rollout/<kit>/prod --legacy
python tools/magnafit/rollout/regen_articulation.py work/artic/dump.json <kit> ...   # after tools/articulation/dump_parts.gd -- <kit> ...
godot --headless -s tools/bake_bags.gd -- <kit> ...                                   # with APPDATA pointing at an empty folder
python -I tools/magnafit/rollout/make_manifest.py
python tools/magnafit/rollout/package_review.py <godot_editor_exe> [--zip]
```
## Rollback
`git checkout main` is the known-good fallback (never modified). To revert one kit inside this branch: copy `assets/kits/<kit>_legacy/<kit>_legacy_*.glb` back over `assets/kits/<kit>/<kit>_*.glb` (drop the `_legacy` in the name), restore `scripts/<kit>_legacy_kitdata.gd` into `scripts/<kit>_kitdata.gd` (rename class to `<Kit>KitData`), copy `assets/bags/<kit>_legacy.res` over `<kit>.res`, and regenerate articulation (`git checkout main -- scripts/articulation_data.gd` restores all).
## Notes for the owner
* Legacy copies cost 25 MB; they can be dropped once the owner is sure no unfinished old builds matter.
* `docs/v2_experiment/` is now `.gdignore`d: its `lion_kitdata.gd` declared the same `class_name LionKitData` as production and silently won after a re-import.
* `build/` should carry a local `.gdignore` (not versioned): without it Godot packs work files into the exported pck.
* Review build: `build/MagnaFit_Rollout_Review.zip` (527 MB) or folder; `Play_Game.bat` (fresh separate saves), `Inspect_Kits.bat` (old vs new viewer for all 20 kits).
