# Audio (phase 4)

## Architecture (`scripts/audio_manager.gd`, `scripts/audio_panel.gd`)
- One persistent `AudioManager` node (`AudioManager.get_or_create(tree)`), so music continues across kit changes.
- Buses `Music`, `Ambience`, `SFX` under `Master`, created at run time. Four linear volume settings + `music_on` + `shuffle`, saved to `user://audio.json`.
- Music: every ogg/mp3/wav in `assets/audio/music/` is the playlist (sorted; exported `.import`/`.remap` suffixes handled). Sequential or shuffled, never the same track twice in a row, 2.5 s cross-fade, next track on finish, previous/next buttons. No files means silence, no errors.
- Ambience: files in `assets/audio/ambience/`, otherwise a procedural seamless room tone.
- Effects: WbSounds (cardboard, paper, runner, snip, jaw, tick, thud, peg, axle, tab, fanfare), the box (rip, lid), connector sounds and the new `shutter` cue all play on `SFX`.
- Pause menu: `AudioPanel` is a self-contained control (sliders, music on, shuffle, prev/next). It is opened by the "Sound" button now; phase 5's pause menu embeds it. `set_menu_open(true)` ducks the music while it is open.

## Effect coverage
| Wanted | Sound | Status |
|---|---|---|
| Plastic tearing | `box.play_rip` (per tear step) | existing, procedural |
| Cardboard handling | `cardboard` | existing |
| Paper movement | `paper` | existing |
| Nipper cutting | `jaw` + `snip` | existing |
| Small plastic impacts | `tick`, `thud` | existing |
| Mechanical assembly | `peg`, `axle`, `tab` | existing |
| Model completion | `fanfare` | existing |
| Photography | `shutter` | new, procedural |
All effects are procedural (generated at start-up): no third-party audio, no licence needed. They are simple; recorded replacements can be dropped in later.

## Music
Four original tracks ship, made by `tools/audio/make_music.py` (rerun it to change them). More can be added as below.
No music files were added: nothing with a verified commercial licence was available to this session, and nothing was downloaded. Supply about 8-12 loopable or fade-friendly tracks, 2-4 minutes each, OGG Vorbis (about 128-160 kbps to keep the web package small; budget a few MB per track), original or licensed for commercial use:
1. Mellow piano (3-4 tracks), 2. Relaxing instrumental jazz (3 tracks), 3. Acoustic guitar (2-3 tracks), 4. Soft lo-fi (3 tracks).
Name files `assets/audio/music/<title>.ogg`; the file name (underscores to spaces) is the displayed title. Record each track's author, source URL and licence in `CREDITS.md` before committing it. Optional ambience: a quiet room tone / light rain loop in `assets/audio/ambience/`.

## Verified vs implemented
- Verified headless (`tests/audio_test.gd`): buses, persistence, sequential and shuffled order, no immediate repeats, ducking, shutter cue, panel construction.
- Not verified: how anything sounds (no audio device here), real cross-fades with real files, browser autoplay behaviour (browsers start audio after the first click; Godot's web audio usually resumes on input), the web build size with music.
