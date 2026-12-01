# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## How a sound in the world fades with distance (Unreal's Sound Attenuation): one shareable preset, so how far a kind of sound carries
## is tuned in one place. [SoundDefinition]s name one; [SoundManager] applies it to the 3D player each time the sound plays.
## [br][br]
## The base ships four in [code]assets/audio/attenuation/[/code]: voice, sfx_small, sfx_large and ambience.
class_name SoundAttenuation
extends Resource

## How loudness falls with distance: Godot's inverse (natural), inverse square (faster), logarithmic (gentler), or none.
@export var falloff := AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
## The distance, in metres, at which the sound is at its own volume; it fades beyond it.
@export_range(0.1, 50.0, 0.1, "suffix:m") var full_volume_distance := 3.0
## Past this distance, in metres, it can't be heard, and [SoundManager] doesn't play it at all.
@export_range(1.0, 500.0, 1.0, "suffix:m") var max_distance := 40.0
## How much it moves between the speakers as it moves around the listener, 0 to 1.
@export_range(0.0, 1.0, 0.05) var panning := 1.0
## Air: far sounds lose their highs. The frequency (Hz) the muffling starts from, and how much (dB) it takes at a distance. 0 dB:
## none.
@export_range(500.0, 20000.0, 10.0, "suffix:Hz") var air_cutoff_hz := 5000.0
@export_range(-80.0, 0.0, 0.5, "suffix:dB") var air_db := -12.0
## Doppler: its pitch shifts as it moves towards or away from the listener.
@export var doppler := false


## Sets [param player] up to fade this way.
func apply(player: AudioStreamPlayer3D) -> void:
	player.attenuation_model = falloff
	player.unit_size = full_volume_distance
	player.max_distance = max_distance
	player.panning_strength = panning
	player.attenuation_filter_cutoff_hz = air_cutoff_hz
	player.attenuation_filter_db = air_db
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if doppler else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
