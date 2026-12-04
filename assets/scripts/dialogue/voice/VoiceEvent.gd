# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## One sound the voice will make: a syllable with its time, pitch and loudness worked out by [VoiceScheduler]. What the synthesizer
## plays.
class_name VoiceEvent
extends RefCounted

## The syllable it voices.
var syllable: VoiceSyllable
## When it starts, in seconds from the line's start: when the syllable's first character appears.
var start := 0.0
## How long it sounds, in seconds.
var duration := 0.0
## Its pitch.
var pitch_hz := 180.0
## How loud, 1 being the voice's usual level.
var loudness := 1.0
## How sharp it sounds, 0 (dull) to 1 (bright); 0.5 is the voice's usual.
var brightness := 0.5
## It runs straight into the next event (legato within a word): no fade at its end, none at the next one's start.
var joins_next := false
## Which recorded beep it plays, for a voice made of beeps: picked from the word, so the same word gets the same beep.
var variant := 0
