# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The player's own UI settings: how big the UI is and which font it uses. Accessibility settings, so they belong to the player, not
## to a game's skin. Saved in the user folder.
##
## [UIManagerSingleton] applies them to every screen at once, and again whenever one changes (the resource's own
## [signal Resource.changed]).
class_name UIPlayerSettings
extends Resource

## Which font the UI's text uses.
enum UIFont {
	SKIN, ## The skin's own.
	READABLE, ## Atkinson Hyperlegible, a font made to be easy to read.
}

## Where they're saved.
const PATH := "user://ui_settings.cfg"
## The UI scale's limits.
const SCALE_MIN := 0.75
const SCALE_MAX := 2.0

## How big the UI is: 1 is its size at 1280 × 720 scaled to the window, 2 twice that.
@export_range(0.75, 2.0, 0.05) var ui_scale := 1.0:
	set(value):
		var clamped := clampf(value, SCALE_MIN, SCALE_MAX)
		if not is_equal_approx(clamped, ui_scale):
			ui_scale = clamped
			emit_changed()
## Which font the UI's text uses.
@export var font := UIFont.SKIN:
	set(value):
		if value != font:
			font = value
			emit_changed()


## Saves them to [constant PATH] (or [param path]).
func save_settings(path := PATH) -> Error:
	var file := ConfigFile.new()
	file.set_value("ui", "scale", ui_scale)
	file.set_value("ui", "font", UIFont.keys()[font])
	return file.save(path)


## The settings saved at [constant PATH] (or [param path]), or the defaults if there are none.
static func load_settings(path := PATH) -> UIPlayerSettings:
	var settings := UIPlayerSettings.new()
	var file := ConfigFile.new()
	if file.load(path) == OK:
		settings.ui_scale = file.get_value("ui", "scale", 1.0)
		settings.font = maxi(UIFont.keys().find(file.get_value("ui", "font", "SKIN")), 0) as UIFont
	return settings
