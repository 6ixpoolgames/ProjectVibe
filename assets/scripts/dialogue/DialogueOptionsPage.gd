# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The options menu's Dialogue page: text speed, instant text, and the mumble voice ([DialoguePlayerSettings]).
class_name DialogueOptionsPage
extends OptionsPage


func _init() -> void:
	super()
	title = "Dialogue"


func _build() -> void:
	var settings := DialoguePlayerSettings.shared()
	add_slider("Text speed", "How fast dialogue text appears, letter by letter. 100% is each character's own pace.", 0.25, 4.0, 0.05,
		settings.text_speed, func(value: float) -> void: settings.text_speed = value,
		func(value: float) -> String: return "%d%%" % roundi(value * 100.0))
	add_toggle("Instant text", "Show every line whole at once, with no letter-by-letter reveal.", settings.instant_text,
		func(on: bool) -> void: settings.instant_text = on)
	add_toggle("Character voices", "The mumble voices characters speak in as their text appears. Their volume is on the Audio page.",
		settings.voice_on, func(on: bool) -> void: settings.voice_on = on)


func save() -> void:
	DialoguePlayerSettings.shared().save_settings()
