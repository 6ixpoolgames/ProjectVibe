<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the audio system's running changelog. Newest first. -->

# Audio changelog

Audio is the project's bus layout (`res://default_bus_layout.tres`) and `AudioBuses`, sound playback (`SoundDefinition`, `SoundAttenuation`, `SoundManager`, `PawnSounds`, `PawnAudio`), and rooms (`AudioVolume`, `AudioVolumeManager`). Overview: [README.md](README.md). Design: [AUDIO_SPEC.md](../../../docs/audio/AUDIO_SPEC.md) (the buses came from the [dialogue proposal](../../../docs/dialogue/DIALOGUE_PROPOSAL.md) 5.6).

## Refactor candidates

None.

## 2026-12-06

- **PawnAudio: ability sounds on drawn pawns (R2 review).** A pawn this machine only draws doesn't run its abilities, so `ability_started` never came and they were silent; PawnAudio now also listens to `AbilityManager.ability_started_drawn`, sent when a loaded cue moves an ability's start on. A start already heard (the same ability and tick) still plays once.

## 2026-12-02

- `PawnAudio` forgets a pawn through a bound method by id, not a lambda holding the pawn (which can be half freed as a game quits).
- **Fixes from the code review** (`docs/reviews/CODE_REVIEW_2026-12-02.md`): a game's own player that heeds audio volumes and plays again was muffled a little more each time: `AudioVolumeManager.clear` (was `forget`) undoes the volume and filter between sounds. World sounds played on under the pause menu (the SoundManager ran while paused): they pause with the game now, as the dialogue voice does. `PawnAudio` checks range before its per-pawn work, keeps what it has heard with each pawn (it was never pruned), and a pawn coming back into range starts from its state then. Sound volumes are looked up again only once a sound has moved (a physics query per sound per frame before). The audio volume settings file is read through `SettingsFileReader`.

## 2026-12-01
- **Rooms** (audio spec 3.3; the owner: proceed with rooms). `AudioVolume` (an Area3D: reverb through Godot's area reverb, interior settings both ways, an ambience loop, priority where volumes overlap, its own physics layer 20) and `AudioVolumeManager` (a GameMode module: finds the listener's and each sound's volume each physics frame, muffles sounds across a boundary by their player's volume and low-pass, and fades ambiences). Three reverb buses, Room, Hall and Cave, wet only (`default_bus_layout.tres` now has eight buses; `AudioBuses.ROOM`, `HALL`, `CAVE`). The sound manager's placed players and a placed dialogue voice heed volumes; a pooled player is handed back clean. Placeholder room tone, wind and a bird's chirp. `audio_rooms_sample`, a house in a field. `audio_volume_selftest`.

## 2026-11-30

- **Sound playback, first pieces** (the owner: hook up audio, starting with sound definitions and a sound manager, then sounds in the HUD test, with generated placeholders; the audio spec's build order changed to put them first). `SoundDefinition`, `SoundAttenuation` (four presets), `SoundManager` (a GameMode module: pooled players, culling out of earshot, concurrency groups with stealing, a repeat guard, sounds following nodes), `PawnSounds` and `PawnAudio` (a GameMode module: abilities by name from `ability_started`, skipping re-simulation and starts already heard; hits and deaths from Health and death state, since hits are server-side; footsteps by stride). Placeholder sounds synthesised by `tools/audio/make_placeholder_sounds.gd`. `hud_test_sample` uses them. A sound's player is released on its finished signal, not on "not playing": a 3D player starts on the next physics step. Under `--fixed-fps`, a run that quits mid-sound reports the stopped playbacks leaked (the audio thread hasn't had real time to drop them); the test waits for it, and real-time play isn't affected.

- **A fifth bus, `UI`** (`AudioBuses.UI`): the interface's sounds (the skin's hover, click, open, close and error), with its own volume on the Audio page. `make_bus_layout.gd` adds it too.
- **`AudioPlayerSettings` and `AudioOptionsPage`**: the player's volume per bus (Master, Music, SFX, Voice), saved in `user://audio_settings.cfg`, set from Options > Audio.
- **The first bus layout** (the owner's call, dialogue proposal 5.6): `Master` with a hard limiter; `Music` with a ducking compressor keyed from `Voice`, off by default; `SFX`; `Voice` with a high-pass at 80 Hz and a compressor. Written by `tools/audio/make_bus_layout.gd`, then an ordinary file to edit in the Audio panel.
- **`AudioBuses`**: the bus names as constants; `index_or_master` and `name_or_master` warn once for a missing bus, since Godot plays it on `Master` silently; `set_volume_linear`, `volume_linear` and `set_muted` for settings.
