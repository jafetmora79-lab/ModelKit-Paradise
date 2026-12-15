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

## Kit pipeline V2 - mechanical interpretation + 3-connection prototype (lion)
- Tools: `tools/kitpipe/{kitpipe,kit_preview,kit_proto,kit_proto_render}.py`, `tools/kit_corrector/index.html` (select island, reassign, plane cut, manual joint, mirror -> `corrections.json`, consumed by `kitpipe.py apply`).
- Results in `docs/lion/v2/` and `configs/lion/`. End-to-end about 40 s. Reassembly exact (23,118/23,118 polygons, 0.0 position error); assembled-vs-original render diff 0.0.
- Validation: head peg VALID, weapon keyed mount VALID, leg axle INVALID (insertion path 7% blocked; threshold 5%, not loosened).
- Not done: plane cuts are stored but not consumed (no cutting stage); chassis core is one fused island; jaw hinge / mane roots not separated; only the quadruped template; rhino/scorpion/mantis shrimp untested (scorpion + mantis shrimp GLBs needed); no sprue, no game integration.
