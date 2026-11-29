# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The player's own dialogue settings: text speed, instant text, and the voice's volume. Accessibility settings, so they belong to
## the player, not to a line or a speaker.
##
## Every box uses [method shared] unless it's given its own. Saving them with the player's other settings waits for a settings menu.
class_name DialoguePlayerSettings
extends Resource

## How fast text reveals, on top of everything else (2 is twice as fast).
@export_range(0.25, 4.0, 0.05, "or_greater") var text_speed := 1.0
## Every line shows whole at once.
@export var instant_text := false
## The voice's volume, from 0 (silent) to 1 (as mixed). Applied to the Voice bus by [method apply_audio].
@export_range(0.0, 1.0, 0.01) var voice_volume := 1.0
## The voice on or off. Off mutes the Voice bus.
@export var voice_on := true

static var _shared: DialoguePlayerSettings = null


## The settings every box uses unless it's given its own.
static func shared() -> DialoguePlayerSettings:
	if _shared == null:
		_shared = DialoguePlayerSettings.new()
	return _shared


## Sets the Voice bus's volume and mute from [member voice_volume] and [member voice_on]. Call after changing either.
func apply_audio() -> void:
	AudioBuses.set_volume_linear(AudioBuses.VOICE, voice_volume)
	AudioBuses.set_muted(AudioBuses.VOICE, not voice_on)
