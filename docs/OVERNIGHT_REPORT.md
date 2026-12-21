# Stability and release pass - 2026-12-21

Branch `feat/player-experience-sandbox`, not merged. All testing used throwaway save folders; real saves were not touched.

## Fixed

- A new or continued game opened at the workbench instead of the hobby room (also on main).
- Cut parts could not stay in the organizer or box (also on main).
- Script errors: delayed effects on freed objects; changing kits from the shop; orders screen if opened in Sandbox
  (the screen is hidden there, so players could not reach it).
- A full display cabinet now says so.
- The five humanoid kits were in no shop category.
- Saves are written atomically, keep the last good copy, and recover from a damaged file.
- The camera button overflowed the bench toolbar at every size (introduced and fixed in this pass).
- The Windows window title said "Kit Builder".

The four suites that failed at the start (cabinet count, two organizer checks, shop) failed the same way on main.
Cabinet count and shop were outdated tests; the organizer was a real defect.

## Added

- Sound cues for spraying, awards, stream news and placing in the cabinet; small pitch and volume variation.
- Relaxed Mode: "Frame my pieces (T)", only on request, with its own off switch in the pause menu.
- Windows standalone build with icon, version 0.9.0.0 and `THIRD_PARTY_NOTICES.txt`.
- `docs/RELEASE_READINESS.md`.

## Regression results

Pass: smoke wolf, smoke rhino, workbench, room, shop (needs a window and a screenshot path), sandbox, save recovery,
streaming, progression, achievements, sponsors, camera help, UI fit (five sizes), Career journey, Sandbox journey.
Stations and Relaxed print PASS and then the engine crashes while closing (exit 139). Stations does the same on main;
the Relaxed test does not exist on main.

## Save reliability

`tests/save_recovery_test.gd` passes: interrupted write, damaged main file restored from the backup, damaged files kept
aside, Career and Sandbox separate, closing during completion. Not tested directly: a power cut or process kill in the
middle of a real write, and restarting with duplicate or half-painted models after damage.

## Gameplay automation

`tests/journey_test.gd` passes for Career and Sandbox using mouse and keyboard events. Lines marked AUTO in its log were
done by internal calls: sliding runners out, opening further bags, most cuts, most joins, sanding, and at times walking
to the bench. So a complete hand-built kit is NOT verified. Sounds were not listened to. The loading screen was not
reliably observed by the journey.

## Performance

Radeon RX 550, 1920x1080, Forward+, vsync off (`tests/perf_test.gd`).

| Scene | Avg fps | 99th percentile ms |
|---|---|---|
| Title | 89 | 12 |
| Workbench, 55-part kit | 99-115 | 12-16 |
| Streaming while building | 109 | 14 |
| Painting booth | 116 | 15 |
| Photography | 70 | 27 |
| Display cabinet, full | 69 | 34 |
| Room, full cabinet | 61 | 34 |
| Computer | 175 | 10 |

Saving takes under 10 ms. Loading takes 3.5-6 s with a longest freeze of about 0.26 s. Memory did not grow over six kit
loads. Opening the kit shop went from about 330 ms to 165 ms (box pictures are now kept loaded). Nothing else was
changed: graphics settings are as approved. The room with a full cabinet is the one scene close to the 60 fps limit.

An early reading of 4.5 s freezes was a measurement error: test scripts load in one go unless told otherwise.

## Stability (soak test)

`tests/soak_test.gd` ran unattended for 40 minutes (102 cycles): station switching, manual, streams, moving projects,
cabinet lighting, computer apps, saving and reloading, switching Career and Sandbox. No script errors and no failed
checks. Game memory stayed about 240 MB and video memory about 525 MB after the first minutes. Node and object counts
rose and fell with the loaded kit and did not trend upward.

One leak was found: a hidden placeholder left behind on every scene load (52 by the end of the run). It is fixed, and a
2.5-minute repeat shows 0 detached nodes. The 40 minutes were not repeated after the fix.

Each cycle had one hitch of 0.4-1.4 s. It is in the steps that reload a scene or open the computer, kit shop or painting station
for the first time after a reload. It was not removed.

## Windows build

`build/windows-standalone/` (not in git): exe 97 MB and pck 360 MB. Starts outside the editor to the title screen with
the right title and icon, uses about 350 MB of memory there, closes with exit code 0 and starts no other process.
All 836 project files checked are in the package except four text notes; the font licences are in the notices file.
The log shows one warning, "Unable to initialize Windows common controls". Not played past the title screen as an
exported build, and not tried on another PC.

The export templates (official Godot 4.5) were added to `%APPDATA%\Godot\export_templates\4.5.stable\`.

## Remaining issues

1. Done after this report: the cabinet now holds 20 (a bottom row, G1 and G2). `tests/furniture_test.gd` is out of date
   (booth, tripod, the removed tool cabinet, two model depths) and fails on those; it was not part of the regression set.
2. Tests crash on exit (stations, Relaxed) after passing.
3. Full hand-built assembly of a kit needs a human playtest.
4. No resolution, fullscreen or vsync setting.
5. Licensing items marked OWNER in `RELEASE_READINESS.md`.
6. A hitch of up to about a second when a scene reloads (see Stability).

## 15-minute owner playtest

Run `build\windows-standalone\ModelKitParadise.exe`. It uses your normal save folder.

1. (2 min) New Game, Career: you should arrive in the hobby room. Walk to the bench.
2. (6 min) Unbox the wolf; cut a runner and join a few parts by hand. Listen to the sounds. Put a part in the organizer.
3. (2 min) Start a stream while building, then end it and check the summary.
4. (2 min) Pause, turn Relaxed Mode on, press T, then move the camera yourself while it is gliding.
5. (2 min) Open the computer and the kit shop; check the Humanoid frames category.
6. (1 min) Quit with the window's close button, start again, Continue: your pieces should be where you left them.

New Game replaces an existing Career save (it asks first), so choose Continue if you want to keep yours.
