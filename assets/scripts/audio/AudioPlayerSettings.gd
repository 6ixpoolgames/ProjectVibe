# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## The player's volumes, one per bus (Master, Music, SFX, Voice), from 0 (silent) to 1 (as mixed). Saved in the user folder and set
## on the buses; the options menu's Audio page changes them.
class_name AudioPlayerSettings
extends Resource

## The buses a player sets the volume of, in the order the Audio page shows them.
const BUSES: Array[StringName] = [AudioBuses.MASTER, AudioBuses.MUSIC, AudioBuses.SFX, AudioBuses.VOICE, AudioBuses.UI]

## Where they're saved. Tests point it elsewhere, so they never change the player's own.
static var path := "user://audio_settings.cfg"

## Each bus's volume, 0 to 1, by bus name. A bus not listed is at 1.
@export var volumes: Dictionary[StringName, float] = {}

static var _shared: AudioPlayerSettings = null


## The player's settings, loaded from [member path] and applied to the buses the first time.
static func shared() -> AudioPlayerSettings:
	if _shared == null:
		_shared = load_settings()
		_shared.apply()
	return _shared


## A bus's volume, 0 to 1.
func volume(bus: StringName) -> float:
	return volumes.get(bus, 1.0)


## Sets a bus's volume, 0 to 1, and applies it at once.
func set_volume(bus: StringName, value: float) -> void:
	volumes[bus] = clampf(value, 0.0, 1.0) if is_finite(value) else volumes.get(bus, 1.0)
	AudioBuses.set_volume_linear(bus, volumes[bus])


## Sets every listed bus's volume.
func apply() -> void:
	for bus in volumes:
		AudioBuses.set_volume_linear(bus, volumes[bus])


## Saves them to [member path].
func save_settings() -> Error:
	var file := ConfigFile.new()
	for bus in volumes:
		file.set_value("volumes", String(bus), volumes[bus])
	return file.save(path)


## The settings saved at [member path], or every bus at 1 if there are none.
static func load_settings() -> AudioPlayerSettings:
	var settings := AudioPlayerSettings.new()
	var file := ConfigFile.new()
	if file.load(path) == OK and file.has_section("volumes"):
		for key in file.get_section_keys("volumes"):
			settings.volumes[StringName(key)] = SettingsFileReader.number(file, "volumes", key, 1.0, 0.0, 1.0)
	return settings
