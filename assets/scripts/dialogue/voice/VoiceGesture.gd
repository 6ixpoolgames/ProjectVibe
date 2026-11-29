# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## How one kind of consonant shapes the voice's tone: a short movement at a syllable's start (or, reversed and shorter, its end) that
## eases into the vowel. [VoiceConsonants] keeps one per kind.
##
## Everything is done to the one tone: a gap in its loudness for a stop, a deep fast frequency modulation (FM) that smears it into a
## hiss for s or f, a low-pass for a hum, a tremolo for a rolled r, a slide of the vowel shaping for w or y.
class_name VoiceGesture
extends Resource

## How long it lasts before the vowel, in seconds.
@export_range(0.0, 0.2, 0.001, "suffix:s") var length := 0.04
## Silence at its start (a stop's closure), in seconds, within [member length].
@export_range(0.0, 0.1, 0.001, "suffix:s") var silence := 0.0
## How loud it is, compared to the vowel.
@export_range(0.0, 2.0, 0.01) var loudness := 1.0
## How hissy: the depth of the frequency modulation. 0 is the plain tone; 4 and up is a hiss.
@export_range(0.0, 20.0, 0.1) var hiss := 0.0
## Where the hiss is centred, in Hz: high for s and sh, low for f and h. 0 keeps the vowel's shaping.
@export_range(0.0, 10000.0, 10.0, "suffix:Hz") var hiss_hz := 0.0
## How much of the plain tone stays under the hiss (z and v are voiced; s and f aren't).
@export_range(0.0, 1.0, 0.01) var voicing := 1.0
## A low-pass, in Hz, for a muffled hum (m, n). 0 is off.
@export_range(0.0, 5000.0, 10.0, "suffix:Hz") var lowpass_hz := 0.0
## A tremolo's speed, in Hz (a rolled r). 0 is off.
@export_range(0.0, 60.0, 0.5, "suffix:Hz") var tremolo_hz := 0.0
## The tremolo's depth, 0 to 1.
@export_range(0.0, 1.0, 0.01) var tremolo_depth := 0.0
## Pitch starts this many semitones higher and falls to the vowel's over the gesture (the burst after a stop).
@export_range(-12.0, 12.0, 0.5, "suffix:st") var pitch_drop := 0.0
## The vowel shaping it slides from, as the first two resonances (F1, F2) in Hz: about (300, 800) for w, (300, 2300) for y. Zero:
## none.
@export var slide_from := Vector2.ZERO


## A gesture made in code. Every value not given keeps its default.
static func make(values: Dictionary) -> VoiceGesture:
	var gesture := VoiceGesture.new()
	for key in values:
		gesture.set(key, values[key])
	return gesture
