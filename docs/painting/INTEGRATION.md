# Paint It Myself - integration note

Branch `exp/painting-studio-v1` (worktree `ModelKit-Paradise-painting`). Not merged into main or any manufacturing branch.

## What a kit needs

Nothing kit-specific is hard coded. A kit uses the workflow when all of this holds (`PaintStudio.unsupported_reason`):

1. `assets/paint/<kit>/` exists (generated painting data, see below).
2. The data matches the loaded kit: same modules and parts, same vertex counts and UVs, same texture size, same mask version.
3. The build is not an old unfinished "legacy" build (those keep the classic flow).
4. Every module can be built from its own connections (`Assembly.module_connected`), so deferring the connections between
   modules can never deadlock construction.

Otherwise the kit silently keeps the classic whole-model paint step. The reason is written as a warning in the log.

Modules come from the kit (`Kit.modules`, i.e. the pipeline data's `assembly_order` / `modules`). Any number of modules, any
number of parts per module, any number of colours per module (1 to 6; colours with almost no area on a module fill in by
themselves). The Lion has 8 modules and 38 parts; nothing assumes that.

## Generated data (kept apart from manufacturing sources)

`assets/paint/<kit>/`
- `paint.json` - kit id, mask version, geometry revision, module list (names and parts), palette, optional `plain` (parts with
  no UVs of their own: generated structural components; they are not painted and show one plain colour).
- `factory.bin` - 512 x 512 palette index per texel (the factory colours, six groups).
- `v<i>.bin` - eligible texels of module `i`; `a<i>.bin` - twelve viewpoints for "find".

The **geometry revision** (`PaintData.signature`) hashes part names, module membership, vertex counts, a UV checksum and the
texture size. If a manufacturing run changes any of it, the data is refused at load (no wrong masks), the kit keeps the classic
flow and the data is regenerated:

```
python -I tools/paint/palette.py assets/kits/<kit>/<kit>_albedo.png <work>/factory auto      # or "lion" for the tuned Lion thresholds
godot --path . --resolution 960x720 -s tools/paint/bake_visibility.gd -- <kit> <work> exposed  # needs a GPU
godot --headless --path . -s tools/paint/make_paint_data.gd -- <kit> <work>
godot --headless --path . -s tests/paint_data_test.gd -- <kit>
```
`exposed` also renders each module inside the finished kit and keeps only texels that can be seen from outside, so hidden joints and
mating faces do not count towards coverage. Use `tools/paint/rollout.sh <kit>` to run the three steps.

Saved paint is stored per build (`user://build_<kit>.json`, key `studio`) as compressed coverage per module together with the
revision it was painted against. After a regeneration old coverage is dropped (the build itself is kept).

## Runtime pieces

| File | Role |
|---|---|
| `scripts/paint_data.gd` | loads/validates the data, revision signature |
| `scripts/paint_coat.gd` | one module's mask: spray, 60% fill, undo, save (no scene, headless testable) |
| `scripts/paint_studio.gd` | workflow state of a build: stage build / paint / final, per-module coats |
| `scripts/station_paint_studio.gd` | the booth: stand, pick-map airbrush, module cards, input |
| `scripts/assembly.gd` | `defer_cross` holds back connections between modules in `between()` |
| `scripts/workbench.gd` | choice at unboxing, "Move to painting station", return, save/restore |
| `assets/shaders/paint_coat.gdshader`, `paint_pick.gdshader` | coat reveal and pick map |

Pre-painted kits never create a `PaintStudio` and are unchanged.

## Stages of one build

1. **build** - unbox, cut, sand and build every module on the real mat. `Assembly.between` ignores every joint whose parts are in
   different modules (snaps, hints, auto-placement, "bring fitting pieces"). Manual pages leave out the "Fit the finished X onto Y"
   lines. Manual steps count as done when the module is complete.
2. **paint** - "Move to painting station" appears when every module exists. The tray is hidden on the mat (same build, same save).
   The booth shows module cards, isolates one module on the circular platform. Leaving and resuming at any time is safe.
3. **final** - "Return to workbench" is enabled only when every module is painted. The modules return, laid out in rows, with the
   original finish; the held-back connections open and the existing snapping finishes the model. Completion, reveal, stream and
   commission logic run exactly as before (nothing is registered as a finished model before this).

## Using it for a manufactured kit

Manufacturing only has to deliver what it already delivers (blockout GLB with the kit's parts, albedo texture, pipeline data with
`modules` and `assembly_order`). Then run the three commands above, commit `assets/paint/<kit>/`, and add the kit to nothing else.
New structural components without Meshy textures: give them no UVs and they are recorded under `plain` automatically and keep one
colour; if they do have UVs they are painted like any other part.

## Limits

See HANDOFF.md ("Paint It Myself").
