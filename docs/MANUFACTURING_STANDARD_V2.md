# ModelKit Paradise - Manufacturing Standard V2 (experimental, branch `exp/manufacturing-v2`)

Reference used: the layout and joint logic of a commercial motorised plastic kit manual (studied as an engineering and assembly reference only).
No proprietary design, artwork, page or branding is reproduced. Everything below is our own convention.

Goal: our kits should read as MANUFACTURED plastic kits, not Meshy sculptures cut into chunks. Zero Meshy credits, no remeshing, original exterior geometry / UVs / textures preserved.

## 1. Principles extracted from the reference

| # | Principle (what the reference does) | Our standard |
|---|---|---|
| 1 | A thick **inner frame** carries mechanism, holes and shafts; thin **armor panels** clip onto it | Parts are classed `frame` (chassis / limb cores, thick, take sockets and axles) or `armor` (plates, spikes, shells, take bosses + pegs on their inner side). Frames are parents, armor are children. |
| 2 | Panels never rely on their own thin skin to hold a peg | **Mounting boss**: a short solid cylinder on the panel's inner (mating) side with a flat land; the peg grows from the boss, never from the Meshy skin. |
| 3 | Flat, clean seats where parts meet | **Mating land**: a flat disc (radius 2.2 d, height 0.3 d) at every connector base. It is the only new surface that touches the neighbour. |
| 4 | "Check the shape" icons: D-shaped shafts and holes, parts fit one way only | **D-profile keyed peg + matching D socket**: round peg with one flat (flat offset 0.35 d from axis). Orientation is part of the metadata. |
| 5 | Plain locating pins | **Cylindrical locating peg** (round) when the part is already located by a second connector or has a large flat land. |
| 6 | Armor plates sit on two small pins | **Dual-peg armor mount**: two round pegs 2.6 d apart on a common boss, locates and stops rotation without a key. |
| 7 | "Just place on top" tabs, hooks | **Tab / clip**: thin rectangular tab with a catch, for covers and lids (spec in the library, not yet exercised). |
| 8 | Long shafts with a big head, retained by small push-on caps at pivots | **Axle + retaining cap**: shaft with head flange and a groove; the cap is a separate small part (future: its own runner part). Marks the joint `articulated`. |
| 9 | Left / right parts drawn as mirrors, sub-assemblies built first, then installed | **Mirror pairs** share one connector spec mirrored through the centre plane. **Subassembly order**: limbs are built from the outside in, then installed on the chassis (`depends_on`). |
| 10 | Numbered steps, exploded view, dashed insertion lines, part and runner ids, orientation callouts, close-ups, "parts assembled in step N" | See section 5 (manual standard). |

Connector choice is per joint, never one type for all:
- armor onto frame: dual-peg (plates) or boss + single D peg (small spikes)
- frame onto frame, load bearing: D peg + socket, deep
- pivot: axle + cap
- cover / lid: tab and clip

## 2. Connector library: `tools/kitpipe/connector_lib.py`

Parametric, reusable by any kit (`ConnSpec`):
`kind` (`dpeg`, `dual`, `axle`), `diameter`, `depth`, `clearance` (socket is larger than the peg by this, default 0.04 d per side), `chamfer` (entry cone, fraction of d), `key_flat` (D flat offset, fraction of d), `boss_d` / `boss_h` (boss diameter / height in d), `min_wall` (minimum surrounding material, in d), `axis` (insertion direction).

Placement uses the REAL mating geometry (`contact_patch`): child vertices that lie within a tolerance of the parent surface give the patch centre, the parent's surface normal gives the insertion axis, the child's own contact points give the boss base. The old connector data is only a fallback, and the result records which source was used.
Every male has a female: boss + bore + a hole cut in the parent skin (guarded boolean, falls back to a hidden socket cup and says so).
Several connectors on one part: `compatible_axes()` checks that all insertion axes of a part lie within 35 degrees of one common direction (one-direction assembly); otherwise the joint is flagged.

## 3. Interior surface quality

- New surfaces (lands, bosses, sockets) use ONE texel: the UV of the nearest original vertex of the same part, so the plastic colour matches the part and nothing is stretched. No Meshy texture is ever projected onto new faces.
- Flat shading on new faces, no cut-through jagged faces: booleans are done on small primitive solids; the only boolean on a Meshy part is the guarded hole cut (face-count and area checks, else skipped).
- No internal geometry beyond boss + socket; no hollow-shell reconstruction.
- Original polygons, UVs, normals untouched except the few faces re-triangulated by the hole cut (normals carried over from the nearest original loop).

## 4. Assembly metadata (per connection, `connections.json`)

`id, parent, child, type, spec{...}, position[3], orientation{insertion_axis, key_direction, up}, insertion_direction, assembled_transform (4x4, identity in blockout space), exploded_offset, depends_on[], articulated, retaining_cap, placement_source (contact_patch | fallback), checks{clearance, wall_child, wall_parent, hole_cut}`.
Intended later uses: assembly validation, manual diagrams, hints, photo posing.

## 5. Manual standard

One page = one step (or two small ones): step number badge, real exploded view of the actual geometry with parts moved back along their insertion axes, dashed insertion lines from peg tip to socket, part id + runner id labels (e.g. `D03`), orientation callout ("check the shape" tile showing the D profile) where a key exists, close-up inset for the hardest joint, a "parts assembled in step N" thumbnail for sub-assemblies, a "pass through / just place" label for tabs.
Generated from geometry + `connections.json` by `tools/kitpipe/manual_page.py`.

## 6. Scaling to the other kits (see HANDOFF)

1. Classify parts frame / armor (size, thickness, connection count).
2. Run `leg_experiment.py`'s flow per module: contact_patch -> spec by part class -> build -> checks -> metadata.
3. Review sheet per module, not per part.

## V2.1 results (validation pass, branch exp/manufacturing-v2)
- Generation: about 7 s for all joints (build + hole cuts + validation); 9.5 s including renders and the game export. Zero Meshy credits.
- Library: boss depth/diameter ladders (a boss must lie inside the ORIGINAL part, else a smaller boss / smaller peg / shifted site is tried, else the joint is refused and stays flush), chamfered collar and countersink, one plastic texel, sliver removal after the cut, strict `validate()` (dimensions, clearance, entry angle, insertion-path sweep, seating, walls, no exterior protrusion), `order_valid()`, retaining cap as its own part (`build_cap`).
- Lion: 4 joints built and validated (keyed D peg leg->chassis, dual-peg foot armor, keyed head part, dual-peg body/top mount). The game's connector_test passes on the experimental kit (18 joints) and smoke lion/wolf pass.
- Blocked on real lion parts: axle + cap. All four pivot candidates fail (thin parts: no boss fits, or oblique entry). The axle + separate cap is proven on a block model (`v2_selftest.py`, 17 checks).
- The game snaps parts by target transforms, not by connector geometry, so it cannot reject a wrong-key fit; that rejection is checked geometrically in `v2_selftest.py`.
