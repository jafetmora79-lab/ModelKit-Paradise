# Full browser playtest, Venomstrike Scorpion (hand assembly, build styles)

Real Playwright mouse + keyboard events in Chromium (software GL, ~3 fps), web build, `?probe=1` (a test-only state snapshot so the bot knows where things are on screen; it does not touch gameplay). 1280x720.

## Run 1: Hobbyist, all 44 parts
- Sprue clipping: 44 clicks, 0 misses. Part pick-up: 53 drags (44 parts + 9 sub-assemblies), 0 missed grabs.
- Failed placements: **0** (every drag seated; 10/10 modules attached; build 44/44).
- Exercised: wheel depth (14 events), Q/E roll (18 key holds), right-drag turn while holding (6), subassembly carries (9, 3 with Q/E).
- **Total build time: 580 s wall clock** in software-GL browser (~3 fps). Not a human time: a person on a real GPU would be faster at pointing but slower at deciding.
- Deliberate wrong-orientation releases on Hobbyist (4): all four seated anyway, because the magnet had already turned the piece. This means Hobbyist never exercised the "turn it" recovery.
- Painting with real sweeps: steps 3 and 4 finished by real sweeps; step 1 (Body) left 21 parts un-sprayed after 150 s and step 2 left 1, so those two were finished with the debug K key. Total paint phase 346 s. Some body parts sit behind others and need an orbit that the bot did not do smartly.
- Photo studio: opened by real click, Space shoot, result rating 95/100, "Post it" real click: posts 0 -> 1, followers 50 -> 51, money 500 -> 509.
- Save/load: after page reload posts = 1, followers/money persisted. **Assembly progress is not saved** (placed = 0 after reload): only the economy is.
- (In run 1 my bot's Photo studio click used a stale coordinate after the HUD changed, so the studio/post/save steps were repeated in a short second run on an auto-built, painted kit: `F9` debug key under `?probe=1`.)

## Run 2: Expert, first 3 modules (wrong-orientation recovery)
- 3 deliberate mis-turned releases (89, 124, 100 deg): all 3 rejected with "Close, but turn it to match the blueprint (N deg off)...", all 3 recovered by grabbing again and pressing R, then seating. 0 failed placements otherwise.

## Frustrating interactions found
- Body paint: ~half the parts are hidden behind other parts from the default view; there is no on-screen hint to orbit.
- Hobbyist magnet makes mis-turning almost impossible: easy, but it also means rotation controls are rarely needed. Expert is where they matter.
- Software GL frame rate makes holding a piece feel laggy here; not a statement about a real GPU.
- Not tested: touch input, a human's feel of the right-drag sensitivity (0.012 rad/px is a guess), Casual preset in the browser, Q/E with a human's timing.
