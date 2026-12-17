# UI design system (phase 5, part 1)

## Implemented
- `scripts/ui_style.gd` (`UiStyle`): palette (moss, sage, cream, charcoal, brass), one `Theme` for everything: buttons with normal / hover / pressed (also toggled-on) / disabled states, variations `KitCard`, `KitCardOwned`, `KitCardLocked`, `TitleButton`, `Danger`; label variations `Title`, `Heading`, `Muted`, `Money`; panels, sliders, progress bars, check boxes, line edits; procedural icons (coin, followers, star, rank, knob). ASCII text only.
- `TitleScreen`: Continue (disabled without a save), New game (asks before erasing), Sound, Quit (not on web).
- Kit shop restyled as cards (owned / affordable / locked), money, followers and rank in the header, "Title screen" button.
- `PlayerHud`: two slim pills along the top edge (money, followers, rank; model name with progress bar). The old text panel is gone from the workbench; the work area stays clear.
- `PauseMenu`: Esc on the bare bench (or the "Pause (Esc)" button) pauses the game; Resume, Sound (embedded `AudioPanel`), Kit shop, Start this kit over (confirmation), Title screen. Esc closes it. "Menu" and "Start over" left the bottom bar.
- The photo studio panel and the feed get the shared theme; their own hard-coded colours still override it in places.
- Economy: provisional `reputation()` / `rank_name()` (kits built x 10 + followers / 5; Beginner, Hobbyist, Experienced Builder, Collector, Master Builder). Phase 10 owns the real career rules.

## Not done yet (rest of phase 5)
Settings screen beyond sound, manual interface restyle, cutting/assembly contextual controls restyle, painting interface, completion panel, collection / commission / social screens (the last three do not exist yet), a proper hover/pressed look for the in-world buttons, controller/keyboard navigation, UI scale for small windows.

## Verified vs implemented
- Verified headless (`tests/ui_test.gd`): theme states, HUD numbers, title build, pause opens/pauses and Esc closes, shop cards and owned style, HUD and pause wired on the bench; room, audio, smoke wolf/rhino tests.
- Looked at software-rendered screenshots (`docs/media/ui/`, `tests/ui_shot.gd`): title, shop, bench with pause and sound panel.
- Not verified: mouse interaction, the web build, small window sizes, what Esc does while a bag tear, cut or other mode is active (it still leaves that mode as before).
