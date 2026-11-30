# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## The options menu's Audio page: a volume per bus ([AudioPlayerSettings]).
class_name AudioOptionsPage
extends OptionsPage

const TOOLTIPS := {
	AudioBuses.MASTER: "Everything's volume.",
	AudioBuses.MUSIC: "Music's volume.",
	AudioBuses.SFX: "Sound effects' volume.",
	AudioBuses.VOICE: "Spoken dialogue's volume, the characters' mumble voices included.",
	AudioBuses.UI: "The interface's own sounds: hovering, clicking, menus opening.",
}
const NAMES := {AudioBuses.MASTER: "Master volume", AudioBuses.MUSIC: "Music", AudioBuses.SFX: "Sound effects", AudioBuses.VOICE: "Voices", AudioBuses.UI: "Interface sounds"}


func _init() -> void:
	super()
	title = "Audio"


func _build() -> void:
	var settings := AudioPlayerSettings.shared()
	for bus in AudioPlayerSettings.BUSES:
		add_slider(NAMES[bus], TOOLTIPS[bus], 0.0, 1.0, 0.01, settings.volume(bus),
			func(value: float) -> void: settings.set_volume(bus, value),
			func(value: float) -> String: return "%d%%" % roundi(value * 100.0))


func save() -> void:
	AudioPlayerSettings.shared().save_settings()
