# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The player's own dialogue settings: text speed, instant text, and the mumble voice on or off. Accessibility settings, so they
## belong to the player, not to a line or a speaker. Saved in the user folder; the options menu's Dialogue page sets them.
##
## Every box uses [method shared] unless it's given its own. The voice's volume is the Voice bus's, on the Audio page
## ([AudioPlayerSettings]).
class_name DialoguePlayerSettings
extends Resource

## Where they're saved. Tests point it elsewhere, so they never change the player's own.
static var path := "user://dialogue_settings.cfg"

## How fast text reveals, on top of everything else (2 is twice as fast).
@export_range(0.25, 4.0, 0.05, "or_greater") var text_speed := 1.0
## Every line shows whole at once.
@export var instant_text := false
## The mumble voice on or off.
@export var voice_on := true

static var _shared: DialoguePlayerSettings = null


## The settings every box uses unless it's given its own: the player's, loaded from [member path] the first time.
static func shared() -> DialoguePlayerSettings:
	if _shared == null:
		_shared = load_settings()
	return _shared


## Saves them to [member path].
func save_settings() -> Error:
	var file := ConfigFile.new()
	file.set_value("dialogue", "text_speed", text_speed)
	file.set_value("dialogue", "instant_text", instant_text)
	file.set_value("dialogue", "voice_on", voice_on)
	return file.save(path)


## The settings saved at [member path], or the defaults if there are none.
static func load_settings() -> DialoguePlayerSettings:
	var settings := DialoguePlayerSettings.new()
	var file := ConfigFile.new()
	if file.load(path) == OK:
		settings.text_speed = file.get_value("dialogue", "text_speed", 1.0)
		settings.instant_text = file.get_value("dialogue", "instant_text", false)
		settings.voice_on = file.get_value("dialogue", "voice_on", true)
	return settings
