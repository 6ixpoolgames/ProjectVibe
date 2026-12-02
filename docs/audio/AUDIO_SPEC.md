# Audio Spec v0.2 (partly built: sounds, 3.2, 3.3, 3.6 and 3.7; next occlusion and the mix)

*Written by Claude (claude-opus-5-5, dialogue-ui), 2026-11-30, after the owner asked how Godot handles directional sound and indoor vs outdoor sound. The owner asked for it as a spec to pick up from later. Every design choice below is a proposal until the owner agrees it.*

**Why it exists.** The base has buses and a dialogue voice, but every sound plays flat, as if from the screen. A real-time 3D game needs sounds placed in the world, rooms that sound like rooms, walls that muffle, and a mix that changes with what's happening. This spec says what Godot gives, what we add, and in what order.

## 1. Today

- **Buses** (`res://default_bus_layout.tres`, [assets/scripts/audio/README.md](../../assets/scripts/audio/README.md)): `Master` (limiter), `Music` (ducking compressor keyed from `Voice`, off), `SFX`, `Voice` (high-pass and compressor). `AudioBuses` holds the names, warns on a missing bus, and sets volumes.
- **The dialogue voice** (`DialogueVoice`): a plain `AudioStreamPlayer` on `Voice`, not placed in the world.
- **Other sound** (when this was written, none): since built, pawns' ability, hit, death and footstep sounds, the voice placed in the world and rooms ([4. Build order](#4-build-order), the audio README).

## 2. What Godot gives

| Need | Godot | Notes |
|---|---|---|
| A sound in the world | `AudioStreamPlayer3D` | Distance falloff (`attenuation_model`, `unit_size`, `max_db`, `max_distance`), panning (`panning_strength`), air absorption (`attenuation_filter_cutoff_hz`, `attenuation_filter_db`), a cone (`emission_angle_*`), Doppler |
| Who hears | The current `Camera3D`, or an `AudioListener3D` | |
| Variations | `AudioStreamRandomizer` | Random pick among streams, random pitch and volume |
| Rooms | `Area3D` audio properties | `reverb_bus_*`: send a share to a reverb bus, keeping the normal routing. `audio_bus_override`: reroute entirely (bypasses our category buses) |
| Effects | Bus effects | Reverb, filters, EQ, delay, compressor, limiter, chorus, pitch shift and more |
| Occlusion, HRTF, mix snapshots, concurrency limits | **Not built in** | Ours to add (or a plugin: Steam Audio for HRTF, FMOD or Wwise integrations for a full sound engine) |

## 3. Proposed pieces

Names follow Unreal's audio terms where they fit (rule 2: standard names).

### 3.1 Sound attenuation presets

`SoundAttenuation` (resource; Unreal's Sound Attenuation asset): the 3D settings above as one shareable preset, applied to any `AudioStreamPlayer3D`. It covers falloff, max distance, air absorption, cone, panning and Doppler. A few presets ship with defaults that work: `voice`, `sfx_small`, `sfx_large`, `ambience`. One place to tune how far things carry, instead of per player.

### 3.2 The dialogue voice in the world

`DialogueVoice` gets an optional `speaker_node: Node3D`. When it's set, the voice plays from an `AudioStreamPlayer3D` on that node, with the `voice` attenuation and a cone, so a character facing away is quieter and duller. When it's empty, it plays flat as today: narration, UI, and dialogue the game wants heard clearly wherever the camera is. The generated stream works with either player, so nothing else changes.

### 3.3 Audio volumes: rooms and outdoors

`AudioVolume` (an `Area3D`; Unreal's Audio Volume): marks a space that sounds different.
- **Reverb:** sounds inside it send a share to one of a few shared reverb buses (`Room`, `Hall`, `Cave`), through Godot's `reverb_bus_*`. Their normal routing stays, so `Voice` and `SFX` volume settings still apply.
- **Interior settings** (Unreal's term): when the listener and a sound are on different sides of the volume's boundary, the sound is quieter and low-passed. Outdoor noise is muffled from inside a house, and the house is muffled from the street.
- **Ambience:** an optional looping ambience (wind, room tone) that fades in while the listener is inside.
- Overlapping volumes: the one with the highest `priority` wins, as in Unreal.

The reverb buses join `default_bus_layout.tres`, each sending to `Master`.

### 3.4 Occlusion

`AudioOcclusion` (a GameMode module or a small service; not an autoload, rule 7): every few frames it casts a ray from the listener to each playing 3D sound within range, on a physics mask for walls. A blocked sound fades to a lower volume with a closed low-pass; an open one fades back. It has a budget of rays per frame, oldest checks first, so a crowd of sounds costs the same as a few. Its settings are the mask, the budget, the fade time, and how much a block takes away.

Later, the rays could use the C++ `SightGeometry` the AI already keeps (gameplay-net owns `native/`, so that would be their change).

### 3.5 The mix: states and ducking

`AudioMix` states (Unreal's Sound Mix, lighter than FMOD and Wwise snapshots): named sets of bus volumes and effect settings, such as `default`, `dialogue`, `menu`, `combat` and `underwater`. A state is pushed and popped, and moving between states fades over its own time. The ducking compressor on `Music` stays for dialogue; states cover the rest.

### 3.6 Concurrency and priority

Unreal's Sound Concurrency: at most N sounds of a group at once (`footsteps` 8, `hits` 12), with a rule for the next one (drop the quietest, the oldest, or the new one). A mass battle with 150 pawns can't play 150 footsteps. Players come from a pool per group, not one per pawn.

### 3.7 Sound definitions and gameplay hooks

`SoundDefinition` (resource; Unreal's Sound Cue, kept simple): a stream or `AudioStreamRandomizer`, its bus, its attenuation preset, its concurrency group and its volume. Gameplay plays sounds by event, not by node: a hit, a footstep or an ability step names a definition. Where gameplay hooks in is gameplay-net's area (pawn, abilities, hits): the first step would be a signal or an event list they agree to, kept stable like an owned format. The VFX wishlist item already calls the same idea Unreal GAS's GameplayCues: one cue system for sound and effects is worth a look then.

### 3.8 Listeners

One listener per player: their camera (`camera/` already has one camera per player). Split screen, with several listeners, needs checking in Godot 4.7 before it's promised. Audio is presentation only: positions come from the visuals, not the simulation; nothing is in the state store or replicated.

## 4. Build order

Changed 2026-11-30 (the owner: hook up audio now): sound definitions and gameplay sounds first, so the game is heard.

1. **Built 2026-11-30:** `SoundDefinition`, `SoundAttenuation` presets, `SoundManager` (pooling, concurrency, culling), and pawns' sounds (`PawnSounds`, `PawnAudio`) from signals and state gameplay already has, so no gameplay code changed; synthesised placeholders; in `hud_test_sample`. See the audio README.
2. **Built 2026-12-01:** the dialogue voice in the world (3.2): `DialogueVoice.speaker_node`, `DialogueScreen.say(lines, from)`; T in `hud_test_sample`.
3. **Built 2026-12-01:** `AudioVolume` with reverb buses, interior settings and ambience (3.3), `AudioVolumeManager`, and `audio_rooms_sample`, a house in a field.
4. `AudioOcclusion` (3.4), in the same sample.
5. `AudioMix` states (3.5), and music.
6. Sounds in data gameplay owns (an ability definition naming its sound, a hit's impact sound by material), agreed with gameplay-net.

Testing, as for dialogue while it touches no other system: its own self-tests only (owner, 2026-11-30). Once it hooks into gameplay, the usual policy.

## 5. Open questions

1. ~~Now or after UI v0?~~ Now (2026-11-30), after the UI polish.
2. **Our own pieces, or FMOD/Wwise later?** A sound engine brings snapshots, concurrency, occlusion hooks and a designer tool, but also a licence, a separate tool, and less control from code. Recommendation: our own small pieces now (this spec), and revisit if a game needs more.
3. **HRTF (headphone 3D)?** Recommendation: not in t0; Steam Audio's Godot bindings are a later option.
4. **Physics mask for occlusion:** a new physics layer named for walls that block sound means editing `project.godot` (shared: claim first).
5. **Gameplay hooks:** what the event list looks like, agreed with gameplay-net.
