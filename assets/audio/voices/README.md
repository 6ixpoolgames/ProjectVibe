<!-- Written by Claude (claude-opus-5-5), 2026-11-30: where characters' voice recordings go, and how to record them. -->

# Voice recordings

Each character's own recordings for the mumble voice (dialogue proposal, step 5). Each character gets their own set, recorded at their own speaking pitch.

## What to record, per character

| File | What |
|---|---|
| `<name>_aah.wav` | A held "aah", 1 to 2 s |
| `<name>_eeh.wav` | A held "eeh", 1 to 2 s |
| `<name>_ooh.wav` | A held "ooh", 1 to 2 s |
| `<name>_beep1.wav`, `_beep2.wav`, `_beep3.wav` | Three short beeps ("bip", "bup", "mm": whatever suits the character) |

`<name>` is the character's name in lower case, with no spaces (`mira`, `old_bram`). Any file may be missing: the voice uses what's there.

- **The same pitch** for the three vowels, near the character's speaking pitch. Hold it steady: no slides or wobble.
- **Mono WAV, 44.1 or 48 kHz** (16 or 24-bit, or 32-bit float). Stereo works too, mixed to mono.
- **A quiet room, no effects or reverb.** A little silence at either end is fine; it's trimmed.
- Moving a recording more than about 5 semitones from its own pitch sounds sped up or slowed down, which is why each character has their own.

## Importing

```
bash tools/godot_run.sh --headless --path . --script res://tools/audio/import_voices.gd
```

For each character it writes `<name>_voice.res` here: the recordings trimmed, levelled, their pitches measured, the vowels made into seamless loops. It prints each one's pitch and length, so a file that measured oddly stands out. Run it again after re-recording.

Then, on the character's `VoiceProfile`: set **Recording** to `<name>_voice.res` and **Source** to **Held Tones** (the vowels, looped and blended by vowel, with the consonants on top) or **Beeps** (one beep per syllable, picked by the word). Set **Pitch** near the recording's own (the import prints it).
