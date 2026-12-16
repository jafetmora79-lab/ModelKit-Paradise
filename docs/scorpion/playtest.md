# Venomstrike scorpion - playtest report

How it was tested
- **Engine, real input path** (`tests/play_test.gd`, Godot under Xvfb, 1280x720, software GL): the full Main scene, mouse events injected with `Input.parse_input_event`, so `Main._unhandled_input` -> nippers click -> drag -> snap -> module unit carry -> attach runs exactly as for a player. All 44 parts, 10 modules, then paint, photo studio, economy save/load.
- **Browser** (Playwright + the web build, 1280x720, software WebGL ~3 fps): menu, purchase, sprue view, Body + Pincer L + 2 of 3 Pincer R parts with the real mouse, finish stage via the debug auto-build, real-mouse airbrush on the body, photo studio. NOT done in the browser: a mouse build of all 44 parts, painting all 44 parts with the mouse (software GL is too slow for the time-based airbrush), orbit-view painting.

Results
| Step | Result |
|---|---|
| Buy (menu, cannot-afford, TEST button, buy, open) | works (gameplay/browser_01, 02) |
| Inspect sprues | runners A-J with part numbers; all 44 parts visible in the tray view (browser_03). Labels of small parts overlap (G05/G06) |
| Clip all 44 parts | 44/44 clipped with a click, 0 failures |
| Carry/snap 44 parts + 10 module units | 44/44, 0 retries after the fixes below; final pose error 7e-7 |
| Pincers (partial) | browser_04, browser_05 |
| Complete unpainted | browser_06, engine_02 |
| Paint to 100 percent | engine: 4/4 steps, 44/44 parts at 1.0 (one part through the real mouse, the rest via `kit.spray`, the call `_process` makes). Browser: real-mouse airbrush works (browser_07, 1 of 4 body parts after a slow sweep); 100 percent in the browser only via the debug K key (browser_08) |
| Photo studio | opens, shoots, posts; rating 95/100 on the painted kit (browser_09, 10) |
| Save / load | Economy (owned kits, money, followers, posts) saves to user://save.json and reloads identically. **Assembly progress is NOT saved**: reloading mid-build restarts the kit. A build save is a feature, not done |

Problems found and fixed in shared code (all kits)
1. `SNAP_FAR` 9 -> 14: the Tail pad could not be snapped from the overview camera (looked right on screen, real distance 9-11). 13 failed drags before, 0 after.
2. Paint pick bodies were AABB boxes: 16 of 44 parts could not be reached by the airbrush from the default view. Now the real mesh: 37 of 44 reachable from a normal view, 44 of 44 from 24 orbit views. A few parts still need an orbit (right-drag) to paint and nothing in the guide says so.
3. Manual text said "the wolf" for every kit and claimed "using X's peg connector" for module joints that are snap fits. Now "model" and "Seat ... flush (surface fit, no pin)".
4. "Body DONE" pad label floated over the finished model; sprue number labels stayed after auto-build. Both hidden.
5. The 4-kit menu overflowed 720p (TEST button cut off). Buttons shortened.
6. `kitpipe classify` dropped the `snap_only` override from kit.config.json. Preserved now.
Not fixed: parts that need an orbit to paint; 6 pegged joints have a partly blocked straight insertion path (the game still snaps them); the `valid` count varies by one between identical builds (path-check sampling), the geometry count is stable.

Targeted corrections (pincers, claw hinge, stinger)
- Applied as `corrections.json` joints: claw hinge axle (Pincer_R_Block_01 -> Pincer_R_Group_01, vertical axis at the claw boss) and a keyed stinger mount (Tail_Group_01 -> Tail_Block_01).
- **No effect on geometry**: the hinge axis crosses only one limb section (`no_wall_hit`), the stinger joint has a gap too large for a pin (`gap`). Same structural limit as the lion elbow; fixing it needs a new algorithm (not allowed here).
- Manual time: about 8 minutes, estimated (inspection + hand-written JSON), NOT measured by the corrector GUI. Automatic: ~43 s. Meshy credits: 0.
- Pincer segmentation (shoulder/arm/housing/claws as separate parts) was NOT changed: no reliable neck exists, so no plane cuts were authored. Pincers stay at 2 (L) and 3 (R) parts.
