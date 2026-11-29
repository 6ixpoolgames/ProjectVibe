# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## How a mood changes a voice: offsets on its pitch, range, loudness and brightness. A [VoiceProfile] keeps one per mood name.
class_name VoiceMood
extends Resource

## Semitones up (or down, negative) from the voice's usual pitch.
@export_range(-12.0, 12.0, 0.5, "suffix:st") var pitch_semitones := 0.0
## How much wider the pitch moves between syllables (2 is twice as lively, 0.5 flatter).
@export_range(0.0, 4.0, 0.05) var range_scale := 1.0
## How much louder (1.3) or quieter (0.7).
@export_range(0.0, 3.0, 0.05) var loudness_scale := 1.0
## Added to brightness (0 to 1): above 0 is sharper, below is duller.
@export_range(-1.0, 1.0, 0.05) var brightness_offset := 0.0


## A mood made in code.
static func make(pitch := 0.0, range_scale_value := 1.0, loudness := 1.0, brightness := 0.0) -> VoiceMood:
	var mood := VoiceMood.new()
	mood.pitch_semitones = pitch
	mood.range_scale = range_scale_value
	mood.loudness_scale = loudness
	mood.brightness_offset = brightness
	return mood
