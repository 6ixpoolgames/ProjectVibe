<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the dialogue system's overview, beside its code. -->

# Dialogue

Lines of dialogue revealed letter by letter (the typewriter effect), with inline tags for pauses, speed, mood, events and a voice made in code from the text.

**Status:** partly built, tier 0: steps 0 to 5 of the build order (the line data, the markup, the reveal schedule, the text box, the sample, the mumble voice, and recorded voices). Not yet: the owner's own recordings (the code is tested on generated stand-ins), a C++ synthesizer for many voices at once, saving the player's settings, branching conversations.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py dialogue`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| [docs/dialogue/DIALOGUE_PROPOSAL.md](../../../docs/dialogue/DIALOGUE_PROPOSAL.md) | The design and the build order |

## The pieces

```
DialogueBox (queue, advancing, name, continue marker)
 └─ DialogueTextRevealer.start(line)
      DialogueLine ──► DialogueMarkup.parse ──► RevealSchedule.build ──► label.visible_characters
       (speaker, text,    (tags out; visible text;   (when each visible      └► signals: characters_revealed,
        mood)              per-character speed,       character appears)        event_reached, reveal_finished
                           mood, voice, pauses)                                 (the voice, steps 3-5, listens)
```

- **`DialogueSpeaker`**: who talks: the name shown, its colour, and how fast they talk (`reveal_speed_scale`). One file per character.
- **`DialogueLine`**: one line: its speaker, its text (BBCode plus the dialogue tags) and its mood.
- **`DialogueMarkup`**: reads a line's text into a `ParsedLine`: the BBCode for a `RichTextLabel`, the visible text, and each visible character's speed, mood, voice and pause, plus the events. Counts characters the way the label's `visible_characters` does.
- **`DialogueRevealSettings`**: how fast text appears and how long punctuation pauses.
- **`RevealSchedule`**: when each visible character appears, in seconds from the line's start, worked out once. The text and the voice both read it. What's showing is `count_at(seconds since the start)`: nothing counts down.
- **`DialogueTextRevealer`**: reveals a line into any `RichTextLabel` from its schedule, with a clock that fast-forwarding speeds up; signals what appeared and which events were reached. The piece to build a custom box around.
- **`DialogueBox`** (`assets/scenes/dialogue/dialogue_box.tscn`): the default box: name, text, a continue marker, and a queue of lines the player advances. It grows to fit its line up to `max_height_share` of the screen (45%); a longer line scrolls, following the reveal. Its look is the UI skin's.
- **`DialogueScreen`** (`dialogue_screen.tscn`; the UI preset's `dialogue`): the box as a UI framework screen: on the HUD layer at the bottom of the screen, pausing with the game, taking the game's input while someone talks (`blocks_game`), closing itself when its lines are done. `DialogueScreen.say(lines)`.
- **`DialoguePlayerSettings`**: the player's text speed, instant text and character voices on or off, saved in `user://dialogue_settings.cfg` and set from Options > Dialogue (`DialogueOptionsPage`). Every box uses `DialoguePlayerSettings.shared()` unless given its own. The voices' volume is the Voice bus's, on Options > Audio.

**The voice** (`voice/`):
- **`VoiceProfile`**: one character's voice: base pitch, how pitch spreads and drifts, emphasis, moods, syllable timing. Set on the speaker (`DialogueSpeaker.voice`); none set means the default voice, and `has_voice` off means silence.
- **`SyllableSplitter`**: splits a parsed line into `VoiceSyllable`s by the usual English spelling rules of thumb ("hel-lo", "ba-na-na", "ta-ble", silent e), one per digit, one per character in other scripts; skips `[voice=off]`; marks sentence ends.
- **`VoiceSynth`**: makes the sound, one syllable at a time, from one tone: the profile's waveform at the syllable's pitch, shaped into its vowel by two formant filters, with consonants as gestures on the same tone (`VoiceGesture`, kept per kind in `VoiceConsonants`): a gap for p/t/k, deep frequency modulation that hisses for s/f/sh, a low-pass hum for m/n, a tremolo for r, a slide for w/y/l. Renders live or offline (`render_events`, `to_wav`).
- **`VoiceRecording`** and **`VoiceRecordingImporter`**: a character's own recordings (three held vowels, three beeps), trimmed, levelled, pitch-measured and the vowels looped by `tools/audio/import_voices.gd`. A profile's `source` picks the synthesizer, **held tones** (the vowels looped at each syllable's pitch, crossfaded by vowel, the consonant gestures on top) or **beeps** (one played whole per syllable, picked by the word). How to record: [assets/audio/voices/README.md](../../audio/voices/README.md).
- **`DialogueVoice`** (in the world: set `speaker_node`, or `DialogueScreen.say(lines, character)`, and the voice comes from that character, fading with distance and quieter from behind) (the `Voice` node in `dialogue_box.tscn`; `reschedule()` re-plans the rest of a line after its profile changes, so a voice tuner is heard live): speaks the revealer's line on the Voice bus, a little ahead of the audio. It follows the line's clock, not the reveal signals, so a skip fades it out and drops the rest, fast-forward never crams (the rate cap holds in real seconds), one syllable sounds at a time, and a new line fades the last one's tail. `syllable_started` is there for mouth movement.
- **`VoiceScheduler`**: turns syllables into `VoiceEvent`s: each starts when its first letter appears, with a pitch picked from its word's hash (the same word always sounds the same), drifting down over a sentence, rising at a question, louder for `!` and CAPITALS, changed by moods (`VoiceMood`), and capped at so many syllables a second.

**How fast text appears**, all multiplied together: the box's `characters_per_second`, the speaker's `reveal_speed_scale`, the player's `text_speed`, and any `[speed]` tag.

## How to use it

**Write a line.** Styling is Godot's BBCode; the dialogue tags work the same way:

| Tag | Does |
|---|---|
| `[pause=0.5]` | Waits half a second there (`[pause]` alone: 0.5 s) |
| `[speed=0.5]…[/speed]` | Reveals the text inside at half speed (2 is double; nested speeds multiply) |
| `[mood=angry]…[/mood]` | A mood change partway through, for the voice |
| `[voice=off]…[/voice]` | Text the voice skips, such as `*crash*` |
| `[event=shake]` | Reached when the text gets there, for the game to hook |

```gdscript
var mira: DialogueSpeaker = load("res://characters/mira_speaker.tres")
var line := DialogueLine.make("Well...[pause] I [mood=angry]told[/mood] you. [event=door_slam]", mira)
```

A tag that's misspelled shows on screen as written, so it's seen. A dialogue tag with a bad value (`[speed=fast]`) is taken out and listed in the parsed line's `warnings`.

**Show a conversation.**
```gdscript
var screen := DialogueScreen.say([DialogueLine.make("Hello.", mira), DialogueLine.make("Bye!", mira)] as Array[DialogueLine])
await screen.box.queue_finished
```
Or put `dialogue_box.tscn` in your own UI and call `box.show_lines(...)`.
A tap (Space, Enter, a click) shows the rest of a line, the next tap moves on; holding fast-forwards. Hook tags with `box.event_reached`.

**Build your own box.** Give a `DialogueTextRevealer` your `RichTextLabel`, call `revealer.start(line)`, and `reveal_all()` on a skip.

**Work out a line's timing** by hand (what the revealer does):
```gdscript
var parsed := DialogueMarkup.parse(line.text, line.mood)
var schedule := RevealSchedule.build(parsed, settings, player_text_speed)
label.text = parsed.bbcode
label.visible_characters = schedule.count_at(seconds_since_line_started)
```

## Settings worth knowing

| Setting | Where | Default | What it does |
|---|---|---|---|
| `characters_per_second` | `DialogueRevealSettings` | 40 | Letters a second; spaces take no time. 0 shows the whole line at once |
| `comma_pause` | `DialogueRevealSettings` | 0.15 s | After `,` `;` `:` followed by a space, and after a dash |
| `sentence_pause` | `DialogueRevealSettings` | 0.35 s | After `.` `!` `?` followed by a space (or a closing quote, then a space). Not inside `3.5`, and only after the last of `?!` |
| `ellipsis_dot_pause` | `DialogueRevealSettings` | 0.15 s | After each dot of `...`, three times for `…`; replaces the sentence pause |
| `reveal_speed_scale` | `DialogueSpeaker` | 1 | A fast or slow talker: multiplies the reveal speed for all their lines |
| `text_speed`, `instant_text` | `DialoguePlayerSettings` | 1, off | The player's own reveal speed, or every line whole at once |
| `hold_to_fast_forward`, `fast_forward_scale` | `DialogueBox` | on, 4 | Holding the button reveals 4 times faster; a press under `tap_seconds` (0.2 s) still shows the line whole |
| `auto_advance_after` | `DialogueBox` | 0 (off) | Seconds after a line is done before moving on by itself |
| `base_pitch_hz`, `pitch_range` | `VoiceProfile` | 180 Hz, 4 st | The voice's pitch, and how widely syllables spread around it |
| `declination`, `question_rise` | `VoiceProfile` | 2 st, 4 st | Pitch drift down over a sentence; a question's rise at its end |
| `waveform`, `formant_shift`, `formant_strength` | `VoiceProfile` | triangle, 1, 0.8 | The tone's shape; a bigger (below 1) or smaller (above 1) creature's vowels; plain beep (0) to full vowels (1) |
| `consonant_strength`, `noise_mix` | `VoiceProfile` | 1, 0 | Plain beeps (0) to full consonants (1); real noise added to s/f/sh |
| `consonants` | `VoiceProfile` | the defaults | Each kind of consonant's gesture (`VoiceConsonants`), to tune by kind |
| `source`, `recording` | `VoiceProfile` | synthesizer, none | What the voice is made from; a recorded source with nothing recorded falls back to the synthesizer, with a warning |
| `max_syllables_per_second` | `VoiceProfile` | 12 | At the default 40 letters a second, about 3 in 5 syllables sound; raise it for more |
| `ignore_input_for` | `DialogueBox` | 0.15 s | A new line ignores presses this long, so a press for the last line doesn't skip it |

## Tests

`dialogue_sample` (`assets/scenes/samples/`), built on the UI framework: a conversation using every tag, through the `DialogueScreen`; a Reveal window (the designer's speeds and pauses, the events log); a Voice tuner window (every voice dial for the chosen speaker, heard live as sliders move, Repeat to keep a line going, a line to type and hear, Save WAV and Save profile, the syllables and their pitches). Every control has a tooltip. The player's own settings are in Escape > Options.

- `tests/dialogue_text_selftest`: the tags (pauses, nested speeds, moods, voice, events), bad tags and their warnings, the parsed text matching what a `RichTextLabel` shows and counts, and the schedule's rhythm, punctuation pauses, tags and speed scales.
- `tests/dialogue_box_selftest`: the revealer (its clock, signals, events, skipping, instant text, speaker speed), the box (the queue, taps, holds, ignored early presses, auto-advance, names), and the sample playing through. Time is moved on by hand, so the checks are exact.
- `tests/dialogue_synth_selftest`: the sound (repeatable, never clipping, silent between syllables, every waveform, consonants and vowels changing it), one note at a time, the fade-out, and the voice in a box never overlapping through a line, a skip, fast-forward, 10 frames a second and a new line; silent speakers. Prints the synthesizer's cost.
- `tests/dialogue_recording_selftest`: the importer on generated stand-ins in every WAV format it reads (pitch, trim, level, seamless loops, broken and missing files), held tones at the event's pitch, beeps picked by the word and lasting their own length, the fallback, and no overlaps in a box.
- `tests/dialogue_voice_selftest`: syllable splits against a word list, digits, other scripts, skipped text, sentence ends; the voice events' timing, the rate cap, and every speech-melody rule.
