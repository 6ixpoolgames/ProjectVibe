<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the audio system's overview, beside its code. -->

# Audio

The project's audio buses, and the helper code uses to find them and set their volumes.

**Status:** partly built, tier 0. Not yet: player volume settings (they come with the dialogue box's player settings), music and sound effect players.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py audio`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| [docs/dialogue/DIALOGUE_PROPOSAL.md](../../../docs/dialogue/DIALOGUE_PROPOSAL.md) | Section 5.6: why the buses are laid out this way |

## The buses

A bus is a mixer channel: sounds play into it, it has its own volume, mute and effects, and it sends its sound on to `Master`. Volume settings and effects for one kind of sound go on its bus, never on each player.

```
Master   (hard limiter, ceiling -0.3 dB: nothing clips, however much plays at once)
├── Music   (compressor keyed from Voice, OFF by default: ducking)
├── SFX
├── Voice   (high-pass at 80 Hz, then a compressor: threshold -18 dB, ratio 3)
└── UI      (the interface's own sounds)
```

| Bus | For | Effects |
|---|---|---|
| `Master` | Everything ends here | `AudioEffectHardLimiter` |
| `Music` | Music | `AudioEffectCompressor` with `sidechain` set to `Voice`, threshold -30 dB, ratio 4: the music dips while someone talks. Off until a game turns it on |
| `SFX` | Sound effects | None |
| `UI` | The interface's sounds (the UI skin's hover, click, open, close, error) | None |
| `Voice` | Spoken dialogue, the mumble voice included | `AudioEffectHighPassFilter` (80 Hz, cuts rumble), `AudioEffectCompressor` (evens out loud and quiet voices) |

The layout is `res://default_bus_layout.tres`, the file Godot loads by default. Edit it in the editor's **Audio** panel, along the bottom. `tools/audio/make_bus_layout.gd` wrote it first, and rebuilds it from scratch if needed (it overwrites edits made in the panel): `godot --headless --path . --script res://tools/audio/make_bus_layout.gd`, with the editor closed.

## How to use it

**Play a sound on a bus.** Set the player's `bus`, through `AudioBuses` so a missing bus warns instead of playing on `Master` without a word:
```gdscript
player.bus = AudioBuses.name_or_master(AudioBuses.VOICE)
```

**The player's volumes** are `AudioPlayerSettings.shared()` (saved, applied at start), set from Options > Audio (`AudioOptionsPage`).

**Set a volume from a slider** (0 silent, 1 as mixed): `AudioBuses.set_volume_linear(AudioBuses.MUSIC, slider.value)`. `AudioBuses.set_muted(bus, true)` mutes one.

**Turn on ducking.** In the Audio panel, tick the compressor on `Music`; or in code, `AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(AudioBuses.MUSIC), 0, true)`.

**Add a bus.** Add it in the Audio panel, send it to `Master` (or to another bus, to group them), add a constant for its name to `AudioBuses`, and a row to the table above.

## Tests

`tests/audio_buses_selftest`: the four buses load with their sends and effects, and `AudioBuses` finds them, falls back to `Master` with a warning, and sets and reads volumes.
