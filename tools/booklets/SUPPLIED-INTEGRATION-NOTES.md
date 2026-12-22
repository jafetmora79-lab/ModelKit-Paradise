# 19 assembly booklets for ModelKit Paradise

Extract outside the game. Open project.godot in Godot, wait for import, run proof.tscn. Choose a kit at the upper left. Home opens the inventory. Turn pages with the arrow keys. Zoom with the wheel and drag to pan. The preview starts at Rex. Close exits the proof.

## Integration prompt

Use the existing Wolf paper reader. Import the new kit folders from booklet/ alongside Wolf on an isolated integration branch. Keep the approved Wolf files, project and existing input handlers. No geometry, assembly, paint, packaging or save changes. Do not import the proof project into the game. Resolve assets from each manifest rather than assuming 24 pages. Include JSON files and PNG textures in the export. Reuse fonts and shader. Profile the web download size before shipping all textures. Keep printable PDFs outside the game.

Each folder contains numbered portrait PNGs, links.json and manifest.json. Use title, page count, modules, joins and the mapping from internal mesh names to printed IDs. The two source hashes cover assets/kits/<kit>/<kit>_blockout.glb and scripts/<kit>_kitdata.gd on main as fetched. Compare against the actual build before installing. On mismatch check the content and regenerate if geometry or instructions changed. Never show a current manual for a legacy save with different part numbers. Keep the existing fallback.

Use open_book(paths, links, page) as in proof.gd. Bind part_selected to the existing runner locator, page_changed to per-build memory, and closed to the existing return-to-bench action. The standalone viewer has no gameplay attached. Hide conflicting HUD, old book surfaces and input while reading. Use each module's printed page number from manifest.json. Map Chassis to Body where appropriate. Show the mounting guide when returning from the booth. Never complete a gameplay step by reading.

These are assembly booklets. The guide identifies the painting handoff. Preserve the game's own Paint It Myself prompts, colour masks and deferred joining rules. The orange highlight indicates the piece being fitted. A fitted view is used where a peg approach cannot be reliably inferred. The drawings are static references, not collision-tested trajectories. Pilot the integration on Rex, Eclipse and Lion and verify runner selection, zoom, model correctness and painting handoff. Do not merge until approved.

## Important packaging detail

Each kit folder holds its numbered PNGs inside pages.zip. Leave those inner archives intact. Use this reader's _texture method in the game to read two pages on demand. This avoids 600 imports. It also supports Wolf's original loose textures. Include booklet/*/pages.zip and booklet JSON files in Godot's non-resource export filters, and check that all archives are readable in the exported build. The reader accepts virtual numbered PNG paths exactly as proof.gd constructs them. Do not use ResourceLoader.exists on those virtual paths. The developer generator is optional and does not need to be installed. After validation run python bundle.py in the staging directory to create the corresponding quick/booklet folders.
