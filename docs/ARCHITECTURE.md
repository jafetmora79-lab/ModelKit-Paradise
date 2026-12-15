# Architecture

All game code is in `scripts/` (autoload-free; `scenes/main.tscn` is a single Node3D with `main.gd`).

| File | Role |
|---|---|
| `main.gd` | Scene root. Builds world (env/sun/floor kept as members for the studio), shop/kit picker menu, HUD, input, wires Kit/Studio/FeedUI/Economy. Ticks `economy.tick(delta)` |
| `kit.gd` (`Kit`) | One kit: loads assembled GLB (reference/targets) + flat GLB (tray), parts by **mesh node name**, modules, pads, sprue/nippers (`snip`), drag + snap, hints, peg/hole markers, paint shader (`spray`, texture-revealing), stickers, `set_studio(on)`, `screen_rect(cam)` |
| `kit_defs.gd` (`KitDefs`) | Per-kit definition dict: files, price/followers gate, module mapping fn, step/pad order, paint steps, camera framing. `IDS` lists kits |
| `wolf_markers.gd`, `rhino_markers.gd` | Generated peg/hole joint data (JSON text) from the Blender cut's `markers.json` |
| `studio.gd` (`Studio`) | Photo studio overlay: backdrops, angles, turntable, filters (screen-texture shader), frames, shot grab, scoring, result card, posting |
| `feed_ui.gd` (`FeedUI`) | Feed overlay: post cards (thumbnail, stars, live likes/followers/money, comments) |
| `economy.gd` (`Economy`) | money, followers, kits_built, owned kits, posts; `add_post` (engagement model), `live(post, now)`, `tick`, `buy_kit`, save/load JSON |
| `orbit_camera.gd` | Orbit/pan/zoom rig; `focus`, `focus_view`, `go(target,dist,yaw,pitch)` |

## Conventions
- Kit = two glTFs with identical mesh node names: assembled (final poses) and flat (tray layout). Name L/R parts separately. Part names drive module grouping (`rhino_module()` / `Kit.module_name`).
- Textured kits: `"albedo"` key in the def -> shared StandardMaterial3D with the lossless PNG (mipmaps, anisotropic, cull disabled). Paint shader samples that texture by UV (vertex COLOR fallback).
- Markers: `markers.json` entries `{a,b,p,r,d}` = part a plugs into part b at point p, radius r, direction d (Blender axes; converted to Godot).
- Economy: engagement of a post grows as `1-exp(-age/40s)`; stars multiply likes. Backdrop unlocks by followers live in `Studio.BACKDROPS`.
- Studio scoring: Build 40 + Finish (paint 15 + stickers 5) + Composition 20 + backdrop variety 10 + angle variety 10 + filter 5 = 100; stars = clamp(1+round(total/25), 1, 5).

## Tests (`tests/`)
`smoke_test.gd` (headless: parts start away from targets, snapping, completion, per kit), `studio_test.gd` (auto-builds rhino, studio, shoot, post, screenshots), `shop_test.gd`, `lab.gd` (render lab: original GLB vs in-game).
