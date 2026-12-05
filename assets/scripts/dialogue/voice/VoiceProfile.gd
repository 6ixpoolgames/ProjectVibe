# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## One character's voice: the dials the dialogue voice reads to turn their lines into sound. One per character, on their
## [DialogueSpeaker].
##
## Two kinds of dial: the tone (its waveform, how strongly it's shaped into vowels, the consonants, vibrato) and the speech melody, or
## prosody (pitch, how it moves over a sentence, how loud punctuation and capitals make it). The defaults make a pleasant mid voice,
## so a new speaker sounds right with nothing set.
class_name VoiceProfile
extends Resource

## The shape of the tone every syllable is made from: sine is soft and pure, triangle a little fuller, saw buzzy and bright, pulse
## reedy (its width set by [member pulse_width]).
enum Waveform { SINE, TRIANGLE, SAW, PULSE }
## What the voice is made from: the synthesizer's tone, the character's recorded held vowels (looped, blended by vowel, with the
## consonants on top), or their recorded beeps (one played whole per syllable, at its pitch).
enum Source { SYNTH, HELD_TONES, BEEPS }

@export_group("Source")
## What the voice is made from. A recorded source with nothing recorded for it falls back to the synthesizer, with a warning.
@export var source := Source.SYNTH
## The character's recordings ([VoiceRecordingImporter] makes them), for [constant Source.HELD_TONES] and [constant Source.BEEPS].
@export var recording: VoiceRecording

@export_group("Tone")
## The shape of the tone.
@export var waveform := Waveform.TRIANGLE
## For [constant Waveform.PULSE]: the share of each cycle spent high. 0.5 is hollow, 0.1 thin and nasal.
@export_range(0.05, 0.95, 0.01) var pulse_width := 0.3
## Scales every vowel's resonances: below 1 for a big creature, above for a small one. Separate from pitch, so a small character can
## have a deep voice.
@export_range(0.5, 2.0, 0.01) var formant_shift := 1.0
## How strongly the tone is shaped into vowels: 0 is the plain tone (a beep), 1 full vowels.
@export_range(0.0, 1.0, 0.01) var formant_strength := 0.8
## How strongly consonants shape each syllable: 0 gives plain beeps, 1 full consonants.
@export_range(0.0, 1.0, 0.01) var consonant_strength := 1.0
## Real noise mixed into hissing consonants (s, f, sh) on top of the tone's own hiss. 0 keeps the voice to the one tone.
@export_range(0.0, 1.0, 0.01) var noise_mix := 0.0
## Vibrato: how fast the pitch wobbles, in wobbles a second.
@export_range(0.0, 12.0, 0.1, "suffix:Hz") var vibrato_rate := 5.5
## Vibrato: how far, in semitones either way.
@export_range(0.0, 2.0, 0.01, "suffix:st") var vibrato_depth := 0.15
## How fast a syllable fades in.
@export_range(0.001, 0.1, 0.001, "suffix:s") var attack := 0.008
## How fast a syllable fades out at its end.
@export_range(0.005, 0.2, 0.001, "suffix:s") var release := 0.035
## The consonants' gestures. Empty: the defaults ([VoiceConsonants]).
@export var consonants: VoiceConsonants
## The voice's volume.
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var volume_db := 0.0
## The audio bus it plays on.
@export var bus := &"Voice"

static var _warned_sources := {}

@export_group("Pitch")
## The voice's usual pitch. About 110 Hz is a low male voice, 200 a high one, 220 to 300 a female or young voice.
@export_range(40.0, 1000.0, 1.0, "suffix:Hz") var base_pitch_hz := 180.0
## How far syllables' pitches spread around it, in semitones: each syllable is somewhere in this span, the same place every time
## the same word comes up.
@export_range(0.0, 24.0, 0.5, "suffix:st") var pitch_range := 4.0
## How far pitch drifts down over a sentence, in semitones by its last syllable. Resets at the next sentence.
@export_range(0.0, 12.0, 0.5, "suffix:st") var declination := 2.0
## How far a question's last syllable rises, in semitones (the one before rises half as far).
@export_range(0.0, 12.0, 0.5, "suffix:st") var question_rise := 4.0
## Mixed into every word's sound: two voices with the same settings and a different seed say the same word differently.
@export var voice_seed := 0

@export_group("Emphasis")
## How much louder a sentence ending in ! is. Its pitch also moves half as much again.
@export_range(1.0, 3.0, 0.05) var exclaim_loudness := 1.25
## How much louder a word in CAPITALS is.
@export_range(1.0, 3.0, 0.05) var caps_loudness := 1.3
## How much higher a word in CAPITALS is, in semitones.
@export_range(0.0, 12.0, 0.5, "suffix:st") var caps_pitch := 2.0
## Moods by name ([code][mood=angry][/code], or a line's mood) and how each changes the voice. A mood not listed changes nothing.
@export var moods: Dictionary[StringName, VoiceMood] = {}

@export_group("Flow")
## How long each syllable takes to slide from the last one's pitch into its own (portamento). 0: the pitch steps. Only between
## syllables close together; after a pause the pitch starts fresh.
@export_range(0.0, 0.2, 0.005, "suffix:s") var pitch_glide := 0.05
## Within a word, how far each syllable stretches across the gap to the next (legato): 1 joins them into one sound, with no fade
## between; 0 leaves each its own short note. Words stay apart. Not for beeps, which are each played whole.
@export_range(0.0, 1.0, 0.05) var legato := 1.0
## How far the pitch falls over each syllable, in semitones, so no note sounds held flat.
@export_range(0.0, 6.0, 0.1, "suffix:st") var syllable_fall := 0.8
## How much higher a word's stressed syllable is (taken as the first of a word with two or more), in semitones.
@export_range(0.0, 6.0, 0.1, "suffix:st") var stress_lift := 1.0
## How much longer stressed and phrase-final syllables (before a pause or the end) may last than [member syllable_length_max].
@export_range(1.0, 2.5, 0.05) var stress_length := 1.3
## A small, ever-changing wander in pitch, in semitones (jitter): a real voice is never perfectly steady.
@export_range(0.0, 2.0, 0.05, "suffix:st") var jitter := 0.25
## The same in loudness, as a share of it (shimmer).
@export_range(0.0, 0.5, 0.01) var shimmer := 0.1

@export_group("Timing")
## The longest a syllable sounds, however long the gap to the next.
@export_range(0.02, 1.0, 0.01, "suffix:s") var syllable_length_max := 0.18
## Syllables with less time than this before the next aren't voiced (fast reveals, skips).
@export_range(0.0, 0.2, 0.005, "suffix:s") var syllable_length_min := 0.03
## At most this many syllables a second: at high text speeds, syllables are skipped evenly rather than crammed in.
@export_range(1.0, 40.0, 0.5, "suffix:/s") var max_syllables_per_second := 12.0


## The source it really plays from: [member source], or the synthesizer if the recording it needs is missing (warning once per
## profile).
func source_in_use() -> Source:
	var usable := source == Source.SYNTH or (recording != null and (recording.has_vowels() if source == Source.HELD_TONES
		else recording.has_beeps()))
	if usable:
		return source
	var key := get_instance_id()
	if not _warned_sources.has(key):
		_warned_sources[key] = true
		push_warning("VoiceProfile %s: its source needs a recording with %s, so it uses the synthesizer" % [resource_path,
			"held vowels" if source == Source.HELD_TONES else "beeps"])
	return Source.SYNTH
