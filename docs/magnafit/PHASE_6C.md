# Phase 6C: symmetry and runner organization (short)

Branch exp/magnafit-rollout. Contact fixes from 6B preserved (audit after: 0 floating groups, 0 manual-order or joint faults; only the same tiny enclosed loose shells).

## Runner organization (done, 7 kits; lion keeps its approved layout)
Runners are now physical families, separate from the logical modules (`export_production.py`): body and structure, head, claws/front limbs, front-middle legs, rear limbs, weapons, tail. Family comes from the part's source region, so a part owned by the chassis module but anatomically a leg piece rides on the leg runner. Sparse families (< 3 parts) ride with the body runner, overloaded ones split at region boundaries (max 8, up to 10 to avoid a tiny last runner), parts are numbered in anatomical order so mirrored parts sit side by side. The manual's first line lists every runner a step clips from. Checked per kit: every part on exactly one runner, number letter = runner letter, all parts present.

| kit | parts | runners (before: one per module) | runner sizes now | unequal mirrored limbs left (L,R) |
|---|---|---|---|---|
| rhino | 50 | 8 modules -> 8 | [8, 8, 8, 8, 6, 5, 4, 3] ok | {'Front Leg L': (6, 9)} |
| scorpion | 45 | 10 modules -> 6 | [10, 9, 8, 8, 6, 4] ok | {'Leg 2 L': (3, 4), 'Leg 1 L': (2, 3)} |
| cheetah | 38 | 8 modules -> 6 | [9, 8, 7, 6, 4, 4] ok | {'Hind Leg L': (10, 8)} |
| hyena | 30 | 8 modules -> 4 | [9, 7, 7, 7] ok | {'Hind Leg L': (3, 4), 'Front Leg L': (3, 4)} |
| panther | 38 | 7 modules -> 6 | [10, 8, 8, 5, 4, 3] ok | {'Hind Leg L': (4, 6)} |
| bull | 24 | 8 modules -> 5 | [8, 6, 4, 4, 2] ok | {'Hind Leg L': (6, 2)} |
| lobster | 38 | 10 modules -> 6 | [9, 8, 7, 6, 4, 4] ok | {'Leg 1 L': (2, 1)} |
| lion | 38 | 8 modules -> 8 | [10, 7, 6, 5, 5, 2, 2, 1] ok | {'Front Leg L': (7, 6)} |

## Symmetry (not achieved safely)
Matching by reflected position works, but every merge that equalised counts fused shells into one part with a loose sub-shell (audit: floating shell inside a part, enclosed 96 to 100 percent), which breaks the no-floating-components rule. The code is kept (`sym=1` option of the exporter) and is OFF by default. The unequal limbs above are exceptions that need real re-cutting of the mirrored shells (extensive remanufacturing): left unchanged. Hyena fangs: the 2-face slab and the flat-capped disc were merged into the hull (commit 506652b).

## Cosmetic connectors (priority 3): NOT implemented
Would need render-only nodes in the kit scene graph (visible loose, hidden when seated) and surface selection; not started within the time budget, no pilot delivered.

## Tests (isolated saves)
smoke PASS (wolf, rhino, lion, cheetah, hyena, panther, bull, scorpion, lobster), articulation PASS (20 kits), legacy-save test PASS. Not run: workbench test for these changes, in-game play-through of the new runner layout. Part ids/numbers changed again: first-review-build saves of the 7 kits are not compatible (real saves are unaffected, they load the legacy kits).
