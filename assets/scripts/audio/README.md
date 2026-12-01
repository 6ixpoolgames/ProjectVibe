<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the audio system's overview, beside its code. -->

# Audio

The project's audio buses and the helper code uses to find them and set their volumes; and sound playback: sounds as data (`SoundDefinition`, `SoundAttenuation`), a `SoundManager` that plays them in the world, and `PawnAudio`, which plays every pawn's sounds.

**Status:** partly built, tier 0. Built: the buses, the player's volumes, sound definitions, the sound manager (pooling, concurrency, culling), pawns' ability, hit, death and footstep sounds, placeholder sounds. Also the dialogue voice placed in the world (`DialogueVoice.speaker_node`), and rooms: reverb, interior settings and ambience (`AudioVolume`, `AudioVolumeManager`). Not yet (the [audio spec](../../../docs/audio/AUDIO_SPEC.md)): occlusion, mix states, music.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py audio`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| [docs/dialogue/DIALOGUE_PROPOSAL.md](../../../docs/dialogue/DIALOGUE_PROPOSAL.md) | Section 5.6: why the buses are laid out this way |
| [docs/audio/AUDIO_SPEC.md](../../../docs/audio/AUDIO_SPEC.md) | The plan for sound in the world: what's built and what's next |

## The buses

A bus is a mixer channel: sounds play into it, it has its own volume, mute and effects, and it sends its sound on to `Master`. Volume settings and effects for one kind of sound go on its bus, never on each player.

```
Master   (hard limiter, ceiling -0.3 dB: nothing clips, however much plays at once)
├── Music   (compressor keyed from Voice, OFF by default: ducking)
├── SFX
├── Voice   (high-pass at 80 Hz, then a compressor: threshold -18 dB, ratio 3)
├── UI      (the interface's own sounds)
├── Room    (reverb, wet only: small rooms)
├── Hall    (reverb, wet only: big halls)
└── Cave    (reverb, wet only: caves)
```

| Bus | For | Effects |
|---|---|---|
| `Master` | Everything ends here | `AudioEffectHardLimiter` |
| `Music` | Music | `AudioEffectCompressor` with `sidechain` set to `Voice`, threshold -30 dB, ratio 4: the music dips while someone talks. Off until a game turns it on |
| `SFX` | Sound effects | None |
| `UI` | The interface's sounds (the UI skin's hover, click, open, close, error) | None |
| `Room`, `Hall`, `Cave` | Reverb for sounds inside an `AudioVolume`: Godot's area reverb sends them a share, keeping the dry sound on its own bus | `AudioEffectReverb`, dry 0 (Room small and damped, Hall bigger, Cave biggest and brightest) |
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

## Sounds

Names follow Unreal's audio terms.

- **`SoundDefinition`** (Unreal's Sound Cue, kept simple): one sound as a game uses it. Its recordings (one picked at random each play, never the same twice running), volume, random pitch and volume, bus, attenuation, concurrency group and voice limit, what to steal past the limit (oldest, farthest, or nothing), and a repeat guard.
- **`SoundAttenuation`** (Unreal's Sound Attenuation): how a sound in the world fades with distance, as a shared preset: `assets/audio/attenuation/` has voice, sfx_small, sfx_large and ambience.
- **`SoundManager`**, a GameMode module: `play_at(definition, position)`, `play_on(definition, node)` (follows it), `play(definition)` (flat). Players are pooled; sounds out of earshot of the listener (the current camera) aren't played; each group keeps to its limit and `max_voices` caps all. `SoundManager.of(get_tree())` finds it. Sound is presentation only: not in the state store, not replicated, its own randomness.
- **`PawnSounds`** and **`PawnAudio`** (a GameMode module): a pawn's sounds as data (per ability by node name; hit, death, footsteps with a stride), played for every pawn. Abilities from `AbilityManager.ability_started`, skipping rollback re-simulation and starts already heard; hits and deaths from state (Health falling, becoming dead), since hits are decided on the server and every machine has the state; footsteps from how far the visual moves on the ground. It changes nothing in gameplay's code.

## Rooms

An **`AudioVolume`** (Unreal's Audio Volume) is an `Area3D` over a space, with a collision shape covering it:
- **Reverb:** sounds inside send a share (`reverb_amount`) to the Room, Hall or Cave bus (Godot's area reverb).
- **Interior settings:** when the listener and a sound are on different sides of its boundary, the sound is quieter and muffled (`outside_heard_inside_*` and `inside_heard_outside_*`), crossfading over `crossfade_seconds`. `interior` off for an open space.
- **Ambience:** a loop that fades in while the listener is inside.
- Overlapping volumes: the highest `priority` counts. Volumes sit on physics layer 20 (`AudioVolume.LAYER`), so nothing else's queries meet them.

**`AudioVolumeManager`** (a GameMode module) applies the interior settings and ambience each physics frame, for every sound in the group `sounds_in_world`: the sound manager's placed sounds and a placed dialogue voice join it through `AudioVolume.heed(player)`. Godot applies the reverb itself.

**Try it:** `audio_rooms_sample`: a house in a field; walk in and out and listen to the knocking inside and the bird outside.

**Placeholder sounds** (`assets/audio/placeholder/`): swings, hits, a death, a jump, a dash and footsteps, synthesised by `tools/audio/make_placeholder_sounds.gd` (two runs, `--sounds` then `--resources`, importing between), with their definitions and `pawn_sounds.tres`. Replace the recordings in the definitions to use real ones; nothing else changes.

**Try it:** `hud_test_sample` adds a SoundManager and PawnAudio with the placeholder set.

**Add sound to a game:** add a `SoundManager` and a `PawnAudio` (with a `PawnSounds`) to GameMode's modules (the project setting `project_base/game_mode/modules`, or `GameMode.add_module` from a level), and name an ability's sound in the PawnSounds by the ability's node name.

## Tests

`tests/sound_manager_selftest`: definitions' picks; placing, culling, concurrency (oldest, farthest, none), the repeat guard, following and pooling; PawnAudio's ability sounds, hits and deaths from state, and footsteps.

`tests/audio_volume_selftest`: reverb setup and the layer, which volume a point is in (priority), interior settings both ways, a sound's muffling coming and going, a pooled player handed back clean, ambience fading.

`tests/audio_buses_selftest`: the buses load with their sends and effects, and `AudioBuses` finds them, falls back to `Master` with a warning, and sets and reads volumes.
