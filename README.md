# ModelKit Paradise (working title: Kit Builder)

## [Play the game in your browser](https://jafetmora79-lab.github.io/ModelKit-Paradise/)

[![Click to play ModelKit Paradise](assets/kits/ironjaw/ironjaw_cover.jpg)](https://jafetmora79-lab.github.io/ModelKit-Paradise/)

Buy a model kit, build it from the sprue, paint it, shoot it in the photo studio, post it, gain followers, buy the next kit.
Godot 4.5 (GDScript), web build. Models: Meshy AI + Blender.

- **Start here:** [`HANDOFF.md`](HANDOFF.md) (state, run/test/build, next steps), [`AGENTS.md`](AGENTS.md) (rules for AI agents)
- Docs: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), [`docs/PIPELINE.md`](docs/PIPELINE.md), [`docs/ROADMAP.md`](docs/ROADMAP.md)
- Licences: [`CREDITS.md`](CREDITS.md)

## Run
Open in Godot 4.5+ and press F5 (first open imports assets). Tests: `godot --headless --path . -s tests/smoke_test.gd -- wolf` (or `rhino`).

## Controls
Left-drag move a part - right-drag orbit - middle-drag / Shift+right-drag pan - wheel zoom. `1` stage, `2` tray, `3` both, `4` pads, `H` hint, `T` tidy, `G` guided, `P` paint, `S` stickers.
