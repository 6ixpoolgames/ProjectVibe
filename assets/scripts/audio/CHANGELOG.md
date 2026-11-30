<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the audio system's running changelog. Newest first. -->

# Audio changelog

Audio is the project's bus layout (`res://default_bus_layout.tres`) and `AudioBuses`. Overview: [README.md](README.md). Design: [dialogue proposal](../../../docs/dialogue/DIALOGUE_PROPOSAL.md) 5.6.

## Refactor candidates

None.

## 2026-11-30

- **A fifth bus, `UI`** (`AudioBuses.UI`): the interface's sounds (the skin's hover, click, open, close and error), with its own volume on the Audio page. `make_bus_layout.gd` adds it too.
- **`AudioPlayerSettings` and `AudioOptionsPage`**: the player's volume per bus (Master, Music, SFX, Voice), saved in `user://audio_settings.cfg`, set from Options > Audio.
- **The first bus layout** (the owner's call, dialogue proposal 5.6): `Master` with a hard limiter; `Music` with a ducking compressor keyed from `Voice`, off by default; `SFX`; `Voice` with a high-pass at 80 Hz and a compressor. Written by `tools/audio/make_bus_layout.gd`, then an ordinary file to edit in the Audio panel.
- **`AudioBuses`**: the bus names as constants; `index_or_master` and `name_or_master` warn once for a missing bus, since Godot plays it on `Master` silently; `set_volume_linear`, `volume_linear` and `set_muted` for settings.
