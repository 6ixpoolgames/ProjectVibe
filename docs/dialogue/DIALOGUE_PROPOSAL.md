# Dialogue Proposal v0.1 (the typewriter and the mumble voice; agreed; steps 0 to 5 built 2026-11-30)

*Written by Claude (claude-opus-5-5), 2026-11-30, from the owner's decisions the same day. Steps 0 to 5 are built: [dialogue README](../../assets/scripts/dialogue/README.md).*

**Why it exists.** NPCs need to talk. The owner wants dialogue text revealed letter by letter (the standard name is the **typewriter effect**) with a **mumble voice**: gibberish speech made in code from the text being revealed, as in Animal Crossing, Undertale or Celeste. The owner asked for the typewriter to be built properly from the start, not as a sample, so this covers both.

**Before (2026-11-30):** the base had no dialogue, no text reveal and no audio code. The UI system holds one piece, the match options panel.

## 1. Decided

| Question | Answer | Whose call |
|---|---|---|
| How the voice is made | **Syllable-based**: text is split into syllables, one sound per syllable. Each sound is made from **one tone per character**, modulated to sound like the consonants, and shaped into vowels by filters. The standard name for this is the **source-filter model**: a source (the tone) shaped by filters and envelopes | the owner |
| Recorded voices | Later, the owner records a tone for each main character, which replaces the synthesized tone. The modulation and filters work on either. Synthesized tones stay for minor characters and as placeholders | the owner |
| What's recorded (2026-11-30) | Each character gets their own samples, recorded at their own pitch (a recording moved more than about 5 semitones sounds sped up or slowed down). Per character, two sets of three: **three held vowels** ("aah", "eeh", "ooh", 1 to 2 s each, the same pitch) and **three short beeps**. Each profile picks a mode: synthesized, held tones (looped, blended by vowel, with the consonant gestures on top) or beeps (one plays whole per syllable, at its pitch). A beep is picked by the word's hash, not at random, so the same word sounds the same | the owner ("whichever you need"; three each, random or blended); Claude chose which three and the hash pick |
| The tricks | All of them: the same word always sounds the same (hashed, not random), prosody from punctuation, a voice profile full of dials, a cap on sounds per second, cutting off on skip, and the voice following the text reveal | the owner |
| The typewriter | Built properly, as its own system, not a sample | the owner |
| Names | The voice module is **`DialogueVoice`**. A character's settings are a **`VoiceProfile`**, which the module reads to shape the tone. (Unreal uses `DialogueVoice` for the per-speaker asset instead; here it names the module) | the owner |
| Audio buses | The project gets its first bus layout, with a `Voice` bus (section 5.6) | the owner |
| Conversations | Not in v0: a queue of lines only. Branching waits for a game that needs it, and then starts from an established format (Yarn Spinner, Ink or Dialogic) | Claude's recommendation, agreed |
| Networked games | v0 is local only, one box per player's screen. Dialogue started by the simulation waits for a game that needs it | Claude's recommendation, agreed |
| Replays | Not in v0. Later, one event per line's start | Claude's recommendation, agreed |
| Other languages | Non-Latin scripts get one syllable per character. Proper handling waits for localisation | Claude's recommendation, agreed |

## 2. Overview

One line of dialogue goes through four stages. Each stage is a plain class that can be tested without a scene.

```
DialogueLine ──► DialogueMarkup ──► RevealSchedule ──► DialogueTextRevealer (the text)
 (text + speaker)  (parse tags)      (when each          └─► VoiceScheduler ──► VoiceSynth (the sound)
                                      character shows)       (syllables + prosody)
                                                             └── DialogueVoice: the node that owns
                                                                 these, reads the VoiceProfile, plays
```

The **reveal schedule** is the heart of it. When a line starts, every visible character gets the time it appears, worked out once from the speed, the punctuation pauses and the inline tags. The text and the voice both read this one schedule, so they can't drift apart. The voice also knows in advance how long each syllable has before the next one starts.

This follows the project's deadline rule: a line stores when it started, and what's showing is worked out from the time since then, never counted down.

## 3. The pieces

All in a new system folder, `assets/scripts/dialogue/` (with `voice/` inside), with its README, REFERENCE and CHANGELOG.

### 3.1 Data

| Class | What it is |
|---|---|
| `DialogueSpeaker` (resource) | Who is talking: display name, `VoiceProfile`, text colour, and later a portrait. Shared by all of a character's lines |
| `DialogueLine` (resource, or built in code) | One line: the speaker, the text with inline tags, and a mood (a tag such as `mood.angry`, which picks voice offsets). Lines are usually made in code or by a conversation system later, so a `.tres` per line is optional |
| `VoiceProfile` (resource) | One character's voice settings (section 5.4), which `DialogueVoice` reads to shape the tone |

### 3.2 Markup

Text uses BBCode, as Godot's `RichTextLabel` already does for styling (`[b]`, `[color]`, `[wave]`). A few pacing and voice tags are added, in the same style, which is also how Dialogic and Yarn Spinner mark up lines:

| Tag | Does |
|---|---|
| `[pause=0.5]` | Waits half a second at that point |
| `[speed=0.5]…[/speed]` | Reveals the text inside at half speed (or 2 for double) |
| `[mood=angry]…[/mood]` | A mood change partway through the line |
| `[voice=off]…[/voice]` | Text with no voice, such as a sound effect written out (`*crash*`) |
| `[event=name]` | Emits `event_reached(name)` when revealed, for the game to hook (a camera shake, an animation) |

`DialogueMarkup.parse(text)` takes the custom tags out and gives back the BBCode for the label, the plain text, and a list of events keyed by visible character index. Unknown tags are left as BBCode, so a typo shows up on screen rather than disappearing.

### 3.3 The reveal schedule

`RevealSchedule.build(parsed, settings)` gives each visible character a reveal time in seconds from the line's start:

- **Base speed** in characters per second (the standard unit in text-speed settings; default 40).
- **Punctuation pauses**, as dials: after `,` 0.15 s, after `.` `!` `?` 0.35 s, `…` or `...` slower per dot. A full stop that isn't followed by a space (`3.5`, the first dot of `e.g.`) doesn't pause. Abbreviations ending a word (`Mr.`) still do: telling them apart from a sentence's end isn't worth the cost in v0.
- Spaces reveal at once, so words appear in a steady rhythm.
- The tags' pauses and speed changes.

It answers `count_at(seconds)` (how many characters are showing, by binary search), `time_of(index)`, and `duration`.

### 3.4 The text box

| Class | What it does |
|---|---|
| `DialogueTextRevealer` (node) | Drives a `RichTextLabel`'s `visible_characters` from the schedule, emits the signals below and runs the line's clock. Works on any label, so a game can make its own box |
| `DialogueBox` (scene, `Control`) | The default box: speaker name, the label, a "continue" marker once the line is done, and the revealer. Built to be restyled; its look waits for UI v0 |

**Advancing**, as most games do it: the first press of `ui_accept` (or a click) shows the rest of the line at once. The voice stops with a short fade, not a click. A second press moves to the next line. Dials:
- `hold_to_fast_forward`: holding the button reveals at 4× speed.
- `auto_advance_after`: seconds after a line ends to move on by itself (off by default).
- `ignore_input_for`: how long a new line ignores presses (0.15 s), so a press meant for the last line doesn't skip the next.

**Signals:** on the revealer, `line_started(line)`, `characters_revealed(from, to)` (a range, since a slow frame or a skip shows several at once), `event_reached(name)`, `reveal_skipped` and `reveal_finished`; on the box, `line_finished(line)`, `queue_finished` and `event_reached(name)` passed on. The box takes a queue of lines (`show_lines([...])`), enough for a plain conversation.

**Player settings** (in the user's settings, not per line): text speed scale, instant text, voice volume, and voice on or off. These matter for accessibility.

**The clock:** the line's clock moves on with frame time while the box is processing. Pausing the game pauses dialogue, unless the box's `process_mode` says otherwise (a pause-menu tutorial, for example). Dialogue is presentation: it doesn't run on the simulation tick and isn't in the state store.

## 4. Syllables and prosody

### 4.1 `SyllableSplitter`

Splits each word into syllables by the usual rule of thumb for English spelling: a syllable is a run of vowels (`a e i o u`, and `y` after a consonant), with the consonants before it. Trailing consonants go with the last syllable, and a silent final `e` merges into the syllable before it. Each syllable keeps:
- its consonants before and after the vowel, and its vowel group, each sorted into a class (section 5.2)
- the visible index of its first character, which links it to the reveal schedule
- the word's hash (the word in lower case, mixed with the speaker's seed)
- whether it's first or last in its word and sentence, and whether its word is in capitals.

This needn't be correct English syllabification. It only has to produce a speech-like rhythm. Numbers are voiced as one syllable per digit. Non-Latin scripts fall back to one syllable per character (section 8).

### 4.2 Prosody

`VoiceScheduler` turns syllables into **voice events**: start time (the reveal time of its first character), duration (until the next syllable starts, capped by the profile), pitch, loudness and brightness. Rules, each a dial in the profile:

| Rule | Effect |
|---|---|
| Hash | Every word's hash seeds its own `DeterministicRandom`, which picks each syllable's pitch offset and small variations. The same word always sounds the same, and the same line plays the same on every machine |
| Declination | Pitch drifts down over a sentence (about 10% by its end) and resets at the next one |
| `?` | The last syllable or two rise |
| `!` | The sentence is louder and brighter, with a wider pitch range |
| `,` `.` `…` | The reveal schedule's pauses already make the gaps |
| CAPITALS | Louder and higher |
| Mood | The mood tag's offsets (pitch, range, speed, loudness) from the profile |
| Rate cap | At most `max_syllables_per_second` (default 12). At high text speeds syllables are skipped evenly rather than crammed in |

## 5. The voice (`DialogueVoice`)

`DialogueVoice` is the voice module: a node beside the text revealer, made of `VoiceScheduler` (section 4.2), `VoiceSynth` (5.5) and an `AudioStreamPlayer` on the `Voice` bus. It takes the line's syllables and the speaker's `VoiceProfile` when the line starts, and stops when the line is skipped or ends. `DialogueBox` has one. A custom box adds its own beside its revealer.

### 5.1 One tone, modulated (the owner's design)

Each character's voice is **one tone**, the **carrier**:
- **synthesized** (default): an oscillator whose shape is a dial, from sine to triangle, saw or pulse (pulse width as a dial)
- **recorded** (later): a short loop of the character's own hum or held vowel, played at a rate that sets the pitch.

Every syllable is that tone put through:
1. **a pitch envelope**, the prosody's pitch plus small movements
2. **formant filters**: two band-pass filters at the vowel's first two formants (F1, F2), which is what makes a buzz sound like "a" or "i"
3. **an amplitude envelope**: attack, hold and release
4. **a consonant gesture** at the syllable's start (and end, for a trailing consonant), described in 5.2.

### 5.2 Consonants as modulation

Each consonant class is a short **gesture**: envelopes on the tone's amplitude, pitch, filter and modulation, lasting 20–80 ms. They're kept as data in a table with defaults, so they can be tuned without code.

| Class | Letters | The gesture |
|---|---|---|
| Stops | p t k b d g | A short silence (a gap in amplitude), then a fast attack with a quick pitch drop. Voiceless (p t k) have a longer gap and a sharper attack |
| Fricatives | s z f v sh th h | The tone made noisy: **FM with a high index** (frequency modulation fast and deep enough to smear it into a hiss), with the filter opened high for s/sh and low for f/h. Voiced (z v) keep some of the plain tone underneath |
| Nasals | m n ng | The tone low-passed and quieter: a hum |
| Liquids | l r | l: a quick formant glide into the vowel. r: a fast **tremolo** (AM at about 25–30 Hz) for a rolled feel |
| Glides | w y | A formant slide: from u-like for w, from i-like for y |
| Affricates | ch j | A stop, then a short fricative |

Digraphs (`sh`, `th`, `ch`, `ng`, `ph`) are read as one consonant.

**A caveat.** With a plain sine carrier, s and f sound weaker, because there's little to smear. Saw and pulse carriers do better. A `noise_mix` dial (default 0) blends in real noise during fricatives. The design stays one tone, and the dial is there if the owner wants crisper fricatives.

### 5.3 Vowels

| vowel | F1 (Hz) | F2 (Hz) |
|---|---|---|
| a | 800 | 1200 |
| e | 500 | 1900 |
| i | 300 | 2300 |
| o | 500 | 900 |
| u | 300 | 800 |

A vowel group (`ea`, `ou`) glides from its first vowel to its last. The profile's `formant_shift` scales all formants: lower for a big creature, higher for a small one. This is separate from pitch, so a deep-voiced small character is possible.

### 5.4 `VoiceProfile` dials

- **Tone:** `carrier` (synth or recorded), `waveform`, `pulse_width`, `recorded_tone` (an `AudioStream`), `recorded_tone_pitch` (the pitch it was recorded at, so pitch can be set in Hz either way)
- **Pitch:** `base_pitch_hz`, `pitch_range` (in semitones), `declination`, `question_rise`
- **Shape:** `formant_shift`, `formant_strength` (0 is the plain tone, 1 is full vowels), `brightness`
- **Timing:** `syllable_length_max`, `attack`, `release`, `max_syllables_per_second`
- **Character:** `jitter` (the hashed per-syllable pitch variation), `vibrato_rate`, `vibrato_depth`, `noise_mix`, `seed`
- **Consonants:** `consonant_strength` (0 gives Undertale-style plain blips; 1 gives full gestures), and an optional override of the gesture table
- **Moods:** a dictionary from mood tag to offsets (pitch, range, speed, loudness)
- **Output:** `volume_db`, `bus` (default `Voice`)

The defaults should make a pleasant mid voice, so a new speaker sounds right with nothing set.

### 5.5 Playing it

`VoiceSynth` renders voice events into audio frames. It has two outputs:
- **Live:** an `AudioStreamPlayer` with an `AudioStreamGenerator`, one per speaking box, filled a little ahead of the playback position from the scheduled events. Skipping fades out over about 30 ms.
- **Offline:** `render(events) -> PackedVector2Array`, the same code writing into a buffer. Used by the tests and the tuner (section 6) to save WAV files.

**Skips, fast-forward and new lines never overlap.** These rules close the ways a naive voice would pile sounds up:
- **Sounds follow the clock, not the signal.** On a skip, `characters_revealed` reports every remaining character at once. Playing a syllable per character it reports would fire the rest of the line in one burst. Instead, `DialogueVoice` plays each event when the line's clock reaches its start, and drops any event whose start has already passed.
- **A skip stops the voice.** On `reveal_skipped`, the sounding syllable fades out over about 30 ms and the rest of the line's events are dropped. Nothing after the skip point ever sounds.
- **Fast-forward doesn't cram.** Holding the button runs the line's clock at 4×, which would make 12 syllables a second into 48. So the rate cap applies again at play time, in real seconds, and a syllable's length is capped by the real time to the next one.
- **One sound at a time per voice.** A `DialogueVoice` is one generator playing one syllable at a time. A new syllable starts only after the last has ended or faded, a new line fades out the last line's tail first, and a line that finishes or is stopped lets its last syllable fade out. Two boxes with two speakers can talk over each other, which is intended.
- **Tests:** the offline render of a skipped line is silent after the fade. Played through a skip, a fast-forward and a new line, no two syllables ever overlap, and no two start closer than the cap allows in real time.

**Cost:** a GDScript loop per audio frame at 22,050 Hz (lo-fi suits mumble voices and halves the work). One or two voices at once should cost about 1–3% of a core, to be measured once built. Many NPCs talking at once is the job for a C++ `VoiceSynth`. Under rule 8 that makes a twin kept in step, so it waits until it's needed.

### 5.6 Audio buses

**Today:** the project has no bus layout, so everything would play on Godot's `Master` bus.

**What a bus is:** a mixer channel. Sounds play into a bus, which has its own volume, mute and chain of effects, then passes ("sends") its sound to another bus and finally to `Master`. Volume settings and effects for one kind of sound go on its bus, never on each player.

**The layout:**

```
Master   (a limiter: nothing clips, however much plays at once)
├── Music
├── SFX
└── Voice   (a compressor, so voices are evenly loud; a gentle high-pass at about 80 Hz)
```

`Music` and `SFX` cost nothing empty, and adding them now means volume sliders and future sounds have somewhere to go from the start. `Music` gets an optional **ducking** compressor: one whose `sidechain` is `Voice`, so music dips while someone talks. It's off by default and a dial to try.

**How it's made:**
1. The layout lives in `res://default_bus_layout.tres`. That's the path Godot loads by default (project setting `audio/buses/default_bus_layout`), so `project.godot` needn't change.
2. It's written once by a small tool script: it builds the buses through `AudioServer`, then saves them with `ResourceSaver.save(AudioServer.generate_bus_layout(), ...)`. Run headless, with the editor closed. After that it's an ordinary file to edit in the editor's Audio panel, along the bottom.
3. The commit lists the new `.tres` (rule 9). A new `audio/` README lists each bus, what it's for and its effects, since the `.tres` can't hold comments.

**How code uses it:**
- Players name their bus (`bus = &"Voice"`). `VoiceProfile.bus` defaults to `Voice`.
- A bus that doesn't exist falls back to `Master` in Godot without a word. So `DialogueVoice` checks `AudioServer.get_bus_index` when it starts and warns once if the bus is missing, and a typo in a profile is obvious.
- Player volume settings set the bus's volume (`AudioServer.set_bus_volume_db(index, linear_to_db(slider))`), saved with the other player settings. Muting voices mutes the bus.
- Headless tests run on Godot's dummy audio driver, which still loads the buses. The offline render doesn't use buses at all, so test sounds are the raw voice.

## 6. Samples, tools and tests

- **`dialogue_sample`**: a scene with a few speakers (deep, small, fast, and a robot with `consonant_strength` 0) talking through a `DialogueBox`, with lines that exercise every tag and punctuation rule.
- **The voice tuner**, in that sample: sliders for every `VoiceProfile` dial, a text field, "play" and "save WAV" buttons, and "save profile" to write the `.tres`. This lets the owner hear and compare changes, as with the terrain renders.
- **Tests** in `dialogue/tests/`:
  - the markup parser (tags, nesting, unknown tags)
  - the reveal schedule (pauses, speeds, `count_at` at boundaries)
  - the syllable splitter (a word list with expected splits)
  - prosody (the same word gives the same events, and `?` rises)
  - the revealer advancing and skipping with fixed frame times
  - the offline render (the same events give the same samples on every run; no silence where a syllable should be; no clipping).

  One suite joins the `commit` set.

## 7. Build order

0. **Buses:** the bus layout and its tool script (section 5.6).
1. **Text:** `DialogueLine`, `DialogueSpeaker`, `DialogueMarkup`, `RevealSchedule`, with their tests.
2. **The box:** `DialogueTextRevealer`, `DialogueBox`, advancing, the queue, player settings, and `dialogue_sample` with text only.
3. **Syllables:** `SyllableSplitter` and `VoiceScheduler` (prosody), with tests. The sample can print the voice events.
4. **The voice:** `VoiceSynth` with the synthesized carrier, formants, consonant gestures and the offline render, then the live player. The tuner and WAV export join the sample here, so the owner can start listening and tuning.
5. **Recorded tones:** a `VoiceRecording` per character (three held vowels and three beeps), measured on import (pitch, trim, loop, level) by a tool, and two new modes in `VoiceSynth`: held tones looped at the syllable's pitch and crossfaded by vowel (a vowel group glides from one recording to the next), and beeps played whole, picked by the word's hash. Recording guidance goes in the README.
6. **Later, when needed:** a C++ `VoiceSynth`, conversations (section 8), and localisation.

## 8. Open questions

None. Questions 1 to 6 of the first draft were settled on 2026-11-30 and are in section 1.
