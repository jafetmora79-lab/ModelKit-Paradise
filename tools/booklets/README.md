# Assembly booklets

`booklet/<kit>/` holds one kit's booklet: `pages.zip` (numbered portrait PNGs, read two at a time on demand by `booklet/reader.gd`),
`links.json` (clickable regions), `manifest.json` (title, page count, modules with printed page numbers, mesh name -> printed part ID, source hashes).
`scripts/booklet_host.gd` shows it full screen over a cutting mat; `Workbench` opens it with M / double-click on the booklet.

## When a booklet is used
`BookletHost.setup` compares the manifest with the kit as the game builds it: part count, every mesh name -> printed number (`def["numbers"]`),
module count and the parts of each module. Any difference (or a `_legacy` kit, or a missing/unreadable archive) keeps the classic booklet
(`scripts/manual.gd`) and logs why with `push_warning`. Reading never completes a step or changes the build.

## Checks
`godot --headless --path . -s tests/booklet_test.gd` (all 20 kits, or `-- rex lion eclipse`). Window screenshots: `tests/booklet_shots.gd`.
The manifest hashes cover `assets/kits/<kit>/<kit>_blockout.glb` and `scripts/<kit>_kitdata.gd` (line endings normalised to LF). If either file changes, regenerate that kit.

## New kits
`python -I tools/booklets/make_booklet.py <kit> [--series "MYTHIC FRAME"]` draws a whole booklet from the game files (numpy, Pillow, PyMuPDF; about a minute).
It follows the owner's supplied pages (checked against Seraph: same layout to about one point). Joint order is the game's step text, then the joints it leaves out.
Moulded pins (`INT_pin`) are drawn blue-grey and holes (`INT_hole`) dark. A small part on a big one is shown as a framed close-up of the place it goes.
Animals: `--beast 1 --series "MECHANICAL BEAST"` (rhino looks the other way: `--beast=-1`); chibis `--series "CHIBI FRAME"`; the rest `NEURAL FRAME` (default view).
Then run `to_webp.py booklet/<kit>/pages.zip` and the booklet test.

## Regenerating
* One kit with the supplied generator (needs the generator folder, a Python venv with numpy, Pillow, reportlab, PyMuPDF, numba):
  `python -I tools/booklets/regen_kit.py <kit> <generator dir> <game export dir> <staging dir> .` - the game export comes from
  `godot --headless --path . -s tools/manuals/export_kit.gd -- <kit> <dir>` (exporter lives on branch `feat/premium-manuals`). It takes the part numbers and step text the game really assigns.
* Wolf: `python -I tools/booklets/make_wolf.py <Wolf-Booklet.pdf> <export dir> .`
* `SUPPLIED-INTEGRATION-NOTES.md` is the supplier's own integration brief.

## Ironcrest
The supplied Ironcrest pages numbered eight parts A08..A15; the game splits runner A and prints them H01..H08. Ironcrest was regenerated with the game's numbers (`regen_kit.py`); all other kits matched as supplied.

## Web
The web export excludes `booklet/*/*` (about 100 MB of PNG archives); the web build keeps the classic booklet. See HANDOFF.

Pages are stored as lossless WebP (`NN.webp`): after adding or regenerating a kit run `python -I tools/booklets/to_webp.py`.
