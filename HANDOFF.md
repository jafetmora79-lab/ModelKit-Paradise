# Handoff - ModelKit Paradise (working title "Kit Builder")

Read this first, then `docs/ARCHITECTURE.md`, `docs/PIPELINE.md`, `docs/ROADMAP.md`. Rules for AI agents are in `AGENTS.md`.

## The game
Idle/creative loop: **buy a model kit (Zoids-style mecha) -> build it from sprue parts -> optionally paint + sticker it -> shoot a photo in the studio -> post to a fake social feed -> gain followers + money -> buy the next kit.**
Engine: Godot 4.5, GDScript. Ships as a **web build** (Compatibility renderer). Art: Meshy AI models cut into kit parts with Blender. Original designs only - no real Zoids/Tomy IP.

## State (last updated at handoff)
| Area | Status |
|---|---|
| Build loop (tray, sprue nippers, drag/snap, modules, pads, manual steps, hints, peg/hole markers) | Done, both kits |
| Kits | Wolf (27 parts, free starter, stickers) and Rhino (29 parts, $250 + 20 followers, no stickers). Both are original-geometry cuts with the original Meshy texture |
| Paint | Airbrush reveals the original texture per part group (shader). Wolf + rhino |
| Photo studio | 5 backdrops (3 follower-gated), 6 angles, turntable, 6 filters, 3 frames, scored shot (0-100 -> 1-5 stars), caption, post |
| Feed | Posts earn likes/followers/money over ~40 s real time (also while closed), comments, saved |
| Shop | Kit picker doubles as shop; prices + follower gates in `kit_defs.gd`; ownership saved |
| Save | `user://save.json` (money, followers, kits_built, owned, posts incl. base64 thumbs) |
| Hosting | Private artifact page. See "Web build" below |

## Kit pipeline V2 (in progress)
See `tools/kitpipe/README.md`, `docs/lion/v1/` (previews) and `configs/lion/kit.config.json`. Planning stages work for the lion (36 parts); geometry generation is not built yet.

## Next steps (suggested order)
1. **Articulated posing** in the studio (rigid parts pivoting on peg joints; presets stand/stride/crouch/attack). Do NOT use Meshy's auto-rigger - kits are separate rigid parts.
2. More kits (see `docs/PIPELINE.md`) + rhino stickers + paint the remaining rhino regions with the Region Painter.
3. Polish: sounds, tutorial, better feed (reposts, trolls, sponsorships), shop stock rotation.
4. Release prep: Meshy licence check (`CREDITS.md`), web file size (see below).

## Known issues / debt
- Rhino: a few non-manifold edges on parts from peg booleans; inner head cut faces are slightly bumpy.
- Wolf: hind-hip dropped island (~870 faces/side, 99.4% volume kept); two tail joints too thin for pegs.
- Web pck is ~31 MB base64 vs a **32 MiB per-file publish limit** - a third kit needs the pck split or textures shrunk.
- Painter's save-to-file button on the published page untested (copy/paste fallback works).
- Hand-built drag/snap and real mouse paint-sweep only tested through debug helpers/headless, not by a human in a browser (user has played it).

## Environment / how to run
```
godot --path .                                  # play (Godot 4.5; first open imports assets)
godot --headless --path . --import              # after replacing assets
godot --headless --path . -s tests/smoke_test.gd -- wolf     # or rhino; must print PASS
xvfb-run -a godot --rendering-method gl_compatibility --resolution 1100x700 --path . -s tests/studio_test.gd -- out   # studio + feed screenshots
xvfb-run -a godot --rendering-method gl_compatibility --resolution 1100x700 --path . -s tests/shop_test.gd -- shop.png
```
Rendering lab (compare original GLB vs in-game): `tests/lab.gd` (usage in its header; env `LABKIT=wolf`).
Debug keys in game: K = finish paint coat, L = place sticker, "Auto-build" button.

### Web build
`cp tools/export_presets.web.cfg export_presets.cfg` (it is git-ignored in the project root), install Godot 4.5 web export templates, then
`python3 tools/build_web.py /path/to/godot out_dir`. The host used so far serves only html/js/txt, so the wasm (gzip) and pck are base64 `.txt` files and `index.html` gets a fetch() shim. If your host serves .wasm/.pck normally, just use Godot's plain export.
Publishing so far: artifact "Kit Builder - Wolf Mech" (private claude.ai artifact), files `index.html index.pck.b64.txt index.wasm.gz.b64.txt index.js`.

## People / working style
Owner is a hobbyist designer driving with natural-language requests; wants lean credit use ("save credits"), visible results, honest reports (say what is untested). Team = Claude + Blender + Meshy AI.

## Kit pipeline V3 - cutting, build, sprues, playable lion
Run: `PY=<venv python with bpy> tools/kitpipe/run.sh source/meshy/lion.glb work/lion configs/lion/corrections.json -x`, then `python3 tools/kitpipe/kit_export_game.py work/lion/build/game <godot project>` (copies GLBs + albedo, writes `scripts/<kit>_kitdata.gd`). Then add the kit to `KitDefs` (lion is the worked example: `lion_module`, def with `numbers/runners/steps`).
- Stages and timing (from scratch, lion, no human): analyze 1.5 s, classify 0.2, apply 0.2, cut 1.3, preview 15.9, build (validate 39 connectors, real connector solids, caps, parts, sprue layout, game export) 21.6, verify+render 19.5 = ~60 s. Manual correction time is recorded separately in `kit.config.json` -> `manual_correction`. The recorded 2 s / 3 actions is NOT a human measure: I drove the corrector through test hooks. A real human session has not been timed.
- Cuts = polygon assignment by plane (no re-meshing). All 23,118 original polygons are in the 40 parts (position error 0.0). Assembled-vs-original render diff: ~0.004% of pixels differ (hidden cap faces), not zero.
- Result: 40 parts, 8 modules, 39 connectors: 17 fully valid, 22 have real hidden connector geometry, 9 path-blocked (snap-only joints in the game). The three requested joints (head peg at neck/chassis, leg axle between limb sections, cannon tabs + keyed mount) are valid; the leg-axle "7% blocked" was an assembly-order bug in the validator (tested against parts not yet present), fixed; the 5% threshold is unchanged.
- Corrector (`tools/kit_corrector/index.html`): gizmo move/rotate plane cuts with live front/back preview, click-to-place joints with auto size and male/female preview, mirror, undo/redo, rejection rules. Tested headless (Playwright, programmatic transforms) only - never with a real mouse/human.
- Game: runner frames + part numbers (Label3D, hidden when clipped) + manual lines from kitdata. Lion costs $150 / 5 followers. Dev hook: `index.html?unlock=all&kit=lion`. Web build now writes the pck as base64 chunks (12 MiB each) because one file is limited to 32 MiB (pck base64 is ~41 MB).
- Tests run: smoke tests wolf, rhino, lion PASS (headless: parts, modules, snap targets); browser load of lion (screenshots in `docs/lion/v3/game_*.png`). NOT run: shop_test/studio_test (need rendering/args), a full human play-through of the lion, a photo/feed post with the lion, paint steps on the lion.
- Known weaknesses: jaw hinge and mane roots are not separated (head module = 14 parts, interleaved mane geometry blocks 9-30% insertion paths); chassis core is one fused island (armor plates need corrector cuts); thin plates/paw claws have no hidden host volume -> snap-only; no wrist axle; part kind names are heuristic; only the quadruped template exists.
- Next: user plays/approves the lion, then run the same pipeline on the rhino with NO quadruped-specific code (not started). Scorpion / mantis shrimp GLBs not available.
