# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## One character's recorded voice, ready to play: three held vowels as seamless loops and up to three beeps, each with its measured
## pitch. A [VoiceProfile] whose [member VoiceProfile.source] isn't the synthesizer plays from one.
##
## Made by [VoiceRecordingImporter] from the character's WAV files (trimmed, levelled, measured, the vowels looped), and saved as a
## binary resource. The samples are mono, at [member sample_rate].
class_name VoiceRecording
extends Resource

## The vowels a recording has: "aah", "eeh" and "ooh".
const VOWEL_KEYS: Array[StringName] = [&"a", &"e", &"u"]

## The rate its samples are at, in frames a second.
@export var sample_rate := 22050.0
## Each held vowel's seamless loop, by key ([code]a[/code] for "aah", [code]e[/code] for "eeh", [code]u[/code] for "ooh").
@export var vowel_loops: Dictionary[StringName, PackedFloat32Array] = {}
## Each held vowel's pitch, in Hz, by the same keys.
@export var vowel_pitches: Dictionary[StringName, float] = {}
## The beeps, trimmed and levelled.
@export var beeps: Array[PackedFloat32Array] = []
## Each beep's pitch, in Hz.
@export var beep_pitches := PackedFloat32Array()


## True if it has at least one held vowel.
func has_vowels() -> bool:
	return not vowel_loops.is_empty()


## True if it has at least one beep.
func has_beeps() -> bool:
	return not beeps.is_empty()


## The held vowel to play for a vowel letter: a and o use "aah", e, i and y "eeh", u "ooh". Falls back to whichever it has.
func vowel_key_for(letter: String) -> StringName:
	var wanted := &"u" if letter == "u" else (&"e" if letter in ["e", "i", "y"] else &"a")
	if vowel_loops.has(wanted):
		return wanted
	for key in VOWEL_KEYS:
		if vowel_loops.has(key):
			return key
	return &""
