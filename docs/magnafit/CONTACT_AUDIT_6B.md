# Phase 6B: physical contact and component ownership audit

Branch `exp/magnafit-rollout`. Zero Meshy credits, deterministic local processing only (Blender BVH, numpy). `main` untouched.

## Rule (now mandatory, enforced by tooling)
Every newly connected component must have a believable contact or near-contact region with a component that is already installed in its current assembly. Reaching its stored final transform is not enough.

## How the game assembles (what the audit models)
Read from `scripts/kit.gd`: every module is built on its own pad as a stand-alone unit (parts can be seated in any order), then the finished unit snaps onto the model in `assembly_order`; a unit can only be attached after the modules before it. So: (1) a module's parts must form ONE connected unit, (2) each module must touch the modules installed before it, (3) the printed manual order ("Seat X on Y") only seats a part on something already seated that it really touches.

## Tools
* `tools/magnafit/rollout/contactlib.py`: shared contact test (area-sampled surface points + `BVHTree.find_nearest` on transformed geometry, never origins or bounding boxes). Thresholds are fractions of the bounding diagonal D (about 12 units): contact = near-surface AREA of at least 6 samples (a single touching vertex has no area and does not count); near distance 0.010 D (shell seams, cap recess); weak contact (WARN) up to 0.015 D (about 0.18 units).
* `tools/magnafit/rollout/contact_audit.py <kit> <out.json>` (Blender): module connectivity, module support in assembly order, printed manual order, every marker joint, loose shells inside a part (with a ray test for "enclosed in the hull"). `CA_KD` / `CA_GLB` audit an older version.
* `tools/magnafit/export_production.py` corrects ownership before naming: (a) a loose shell >= 2% of a part and >= 0.01 D away from it is split off as its own component (pure face partition, nothing moved or rebuilt), (b) a part group that does not touch its own module moves to the module it really touches (body preferred), (c) a module that touches nothing installed yet is deferred in the assembly order, (d) a part's parent is chosen among parts it really touches.
* `tools/magnafit/rollout/apply_kit.sh`: install, reimport, articulation, bag films, audit. `render_states.py`: module-state renders.
Re-run: `python tools/magnafit/rollout/run_kit.py <kit> --force --stage=export`, then `bash tools/magnafit/rollout/apply_kit.sh <godot_console> <iso_appdata> <kit>...`.

## Result (final audit rules; before = commit 9242bd5)
| kit | floating groups before | module attaches to nothing before | joints on empty space before | parts moved to another module | shells split off | tiny loose shells left | contact flags after |
|---|---|---|---|---|---|---|---|
| lion | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| rhino | 7 | 0 | 7 | 14 | 1 | 1 | 0 |
| scorpion | 5 | 2 | 5 | 11 | 0 | 4 | 0 |
| cheetah | 3 | 1 | 3 | 4 | 3 | 0 | 0 |
| hyena | 4 | 0 | 4 | 8 | 0 | 2 | 0 |
| panther | 5 | 0 | 5 | 5 | 2 | 0 | 0 |
| bull | 2 | 1 | 2 | 5 | 0 | 0 | 0 |
| lobster | 10 | 0 | 10 | 12 | 1 | 1 | 0 |

Lion needed nothing (0 before, 0 after) and was not re-exported. After the fix every kit has 0 floating groups, 0 modules attaching to nothing, 0 manual-order faults, 0 joints on empty space. Assembly-order corrections: scorpion (Leg 1 R and Leg 2 L before Pincer R / Leg 1 L), cheetah and bull (Top Mount before Tail), see ORDER_CHANGED in `build/magnafit_rollout/<kit>/export.log`. No components were merged (merging was not needed); 7 loose shells were split off (rhino 1, cheetah 3, panther 2, lobster 1).

## Lobster (the reported case)
Confirmed in the game's own geometry (units = assembled GLB units): `Pincer_L_Block_03` touches `Chassis_Block_09` (gap 0.042) and was 1.283 from its assigned parent `Pincer_L_Block_01`; same on the right. Root cause: modules were assigned by region (position) and the tree grew by minimum gap without checking contact, so antenna-like pieces that sit on the hull were numbered as claw parts. The audit found 10 such floating groups (claws and legs). Correction (A, ownership): all of them now belong to the Chassis module where they really touch, claw and leg modules are single connected units, and a 36%-of-part loose shell was split off and assigned by contact. No geometry was moved: the assembled model is identical. Parts 37 -> 38. Images: `docs/magnafit/contact_audit/images/lobster_before_after.jpg` (final model coloured by module, the left claw as built on its pad, the claw at the moment it is attached).

## Remaining intentional gaps
* Tiny loose shells (0.1% to 0.7% of a part, 0.2 to 0.44 units away) that touch nothing: lobster 1, rhino 1, scorpion 4, hyena 2. All but the two hyena tail shells are enclosed in the hull (ray test 0.88 to 1.0), i.e. not visible; they stay in the part they belong to.
* Weak contacts (WARN, 0.010 D to 0.015 D, a seam between shells) are used by some joints: listed per kit in `docs/magnafit/contact_audit/<kit>.json` (`weak_marker_joints_gap_units`).
* Not constrained: the game lets a player seat the parts of one pad unit in any order. The audit guarantees each module is one connected unit and the printed order is contact-valid, not that every possible order is.

## Compatibility
Part ids changed for rhino, scorpion, cheetah, hyena, panther, bull, lobster. Owner saves are unaffected (they only hold legacy ids and load the legacy kit; `tests/magnafit_legacy_test.gd` passes). Builds started in the FIRST review build (9242bd5) hold rollout-1 ids that now mean different parts: in the review save they were moved to `review_saves/.../backup_9242bd5_builds/` (hyena, lobster, panther). No rollout-1 build ever reached a real save, so no migration was written.

## Regression tests (isolated saves)
smoke_test PASS for wolf, rhino, lion, cheetah, hyena, panther, bull, scorpion, lobster; articulation_test PASS (20 kits); magnafit_legacy_test PASS; workbench_test (lobster, panther): only the two organizer checks that also fail on main. Not run: workbench_test for the other changed kits, a full play-through.
