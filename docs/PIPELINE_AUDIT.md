# Kit deconstruction pipeline audit (scorpion, lobster)

Evidence image: `docs/media/pipeline_audit/scorpion_current_audit.jpg`. Source models are `source/meshy/scorpion.glb` / `lobster.glb` (one textured mesh each; 141 / ~140 welded shells). Nothing here changes the playable kits.

## How the problems originate (`tools/kitpipe/kitpipe.py`, classify)
1. **Parts are the Meshy shells, not a construction plan.** Step 2 starts with every shell as a part and merges the smallest ones into the neighbour they touch most until the count is inside `target_parts` (36-44). Which shells exist, and how big they are, is an accident of the generated model, so equivalent limbs end up with different part lists (scorpion legs 4/5/4/6/4/4, pincers 3 vs 2; lobster pincers 12 vs 10).
2. **Module (limb) membership is decided per shell from its centroid** (`c_u`, `c_v`, `c_w` thresholds in `templates/arthropod.json`). The creature is not mirror symmetric (legs are staggered front-to-back left vs right, see the top view), and legs touch each other near the body, so leg 1/2/3 boundaries are wrong in places and L/R are never built alike.
3. **Names and kinds are guessed from shape** (`Block/Plate/Disc/Group/Spike`), not from anatomy, so a part's name says nothing about what it is. The parent tree is a breadth-first walk over contacts, so the assembly hierarchy is arbitrary.
4. **Connectors are computed from whatever contact patch exists** (PCA of contact points) and default to a round peg sized from the patch. Result: only 9/43 (scorpion) and 6/43 (lobster) are marked valid, 15/43 and 10/43 geometry-checked; sizes and types differ between equivalent joints.
5. **Decorative shells become parts** whenever they exceed `tiny_island_faces` (90) and the count target is already met. The runtime `PartMerge` rule (scripts/part_merge.gd) only patches this afterwards, and picks parents automatically without anatomical confirmation.
6. **Separation surfaces are the shell boundaries** (plus `necks` cuts of fused islands at cross-section minima). They are as clean as the Meshy shells are; there is no planar cut / flange design step, which is why some boundaries look jagged or spiky.

## What was tried (draft, off by default: `KITPIPE_CONSTRUCT=1`)
`construct()` / `segment_limbs()` in kitpipe.py plus a `construction` block in `templates/arthropod.json`: every limb is cut at the same stations (Hip/Thigh/Foot, Arm/Claw, 5 tail segments, 3 chassis zones); small decorative shells follow the structural shell they touch inside the same station; parts chain outward in station order. Limb membership by seeded shortest-path growth from the feet and pincers.
Status: **not converged.** The station and chain logic works, but seeding is not yet reliable (right-side legs 2 and 3 merge, pincers mix, cross-module hardware unions rename parts). No revised kit, connector solids or comparison render were produced. Default behaviour of the pipeline is unchanged (checked: scorpion classify reproduces the committed config).

## Proposed next steps (need your call)
- Seed limbs from the model rather than rules: either click-to-seed (one foot shell + pincer shell per limb, stored in `kit.config.json`) or foot detection from contact with the ground plane. Then stations/chains are deterministic and L/R equal by construction.
- Planar separation: for fused shells crossing a station cut with a plane (existing `plane_cuts` correction), cap, and give every joint one standard peg+socket spec (radius from limb cross-section, same for equivalent joints).
- Then rebuild scorpion and lobster with `tools/kitpipe/run.sh` (bpy 5.3 works for the existing chain: ~45 s) and render the six comparison views.
- The detailed manufacturing specification mentioned in the request did not arrive with the message; please resend it.
