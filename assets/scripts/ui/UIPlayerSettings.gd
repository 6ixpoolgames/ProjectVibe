# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The player's own UI settings: how big the UI is, which font it uses, and how see-through its backgrounds are. Accessibility settings, so they belong to the player, not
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
## The HUD scale's limits.
const HUD_SCALE_MIN := 0.5
const HUD_SCALE_MAX := 1.5
## The panel opacity's lower limit: below it, panels would vanish entirely.
const OPACITY_MIN := 0.2

## How big the UI is: 1 is its size at 1280 × 720 scaled to the window, 2 twice that.
@export_range(0.75, 2.0, 0.05) var ui_scale := 1.0:
	set(value):
		if not is_finite(value):
			return # clampf keeps NaN, which would break the UI and be saved back
		var clamped := clampf(value, SCALE_MIN, SCALE_MAX)
		if not is_equal_approx(clamped, ui_scale):
			ui_scale = clamped
			emit_changed()
## How big the HUD's panels are (Health, abilities, objectives), on top of [member ui_scale]: 1 as designed, 0.5 half that.
## Nameplates and floating numbers over the world keep their size.
@export_range(0.5, 1.5, 0.05) var hud_scale := 1.0:
	set(value):
		if not is_finite(value):
			return
		var clamped := clampf(value, HUD_SCALE_MIN, HUD_SCALE_MAX)
		if not is_equal_approx(clamped, hud_scale):
			hud_scale = clamped
			emit_changed()
## How solid the UI's backgrounds are (panels, windows, the dialogue box), from see-through (0.2) to solid (1). Text stays solid.
@export_range(0.2, 1.0, 0.05) var panel_opacity := 1.0:
	set(value):
		if not is_finite(value):
			return
		var clamped := clampf(value, OPACITY_MIN, 1.0)
		if not is_equal_approx(clamped, panel_opacity):
			panel_opacity = clamped
			emit_changed()
## On: the UI scales with the window, keeping its share of the screen at any resolution (then times [member ui_scale]). Off:
## manual scaling: the UI keeps its pixel size at [member ui_scale], so a bigger screen shows more around it.
@export var scale_with_window := true:
	set(value):
		if value != scale_with_window:
			scale_with_window = value
			emit_changed()
## How dark the backdrop behind menus is, as a share of the skin's (0: none, the game shows through clearly; 1: the skin's).
@export_range(0.0, 1.0, 0.05) var backdrop_opacity := 1.0:
	set(value):
		if not is_finite(value):
			return
		var clamped := clampf(value, 0.0, 1.0)
		if not is_equal_approx(clamped, backdrop_opacity):
			backdrop_opacity = clamped
			emit_changed()
## The opacity fades text too: the HUD and windows fade whole, not just their backgrounds. Menus and dialogs stay solid.
@export var fade_text_too := false:
	set(value):
		if value != fade_text_too:
			fade_text_too = value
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
	file.set_value("ui", "hud_scale", hud_scale)
	file.set_value("ui", "font", UIFont.keys()[font])
	file.set_value("ui", "panel_opacity", panel_opacity)
	file.set_value("ui", "fade_text_too", fade_text_too)
	file.set_value("ui", "backdrop_opacity", backdrop_opacity)
	file.set_value("ui", "scale_with_window", scale_with_window)
	return file.save(path)


## The settings saved at [constant PATH] (or [param path]), or the defaults if there are none.
static func load_settings(path := PATH) -> UIPlayerSettings:
	var settings := UIPlayerSettings.new()
	var file := ConfigFile.new()
	if file.load(path) == OK:
		settings.ui_scale = SettingsFileReader.number(file, "ui", "scale", 1.0, SCALE_MIN, SCALE_MAX)
		settings.hud_scale = SettingsFileReader.number(file, "ui", "hud_scale", 1.0, HUD_SCALE_MIN, HUD_SCALE_MAX)
		settings.font = maxi(UIFont.keys().find(SettingsFileReader.text(file, "ui", "font", "SKIN")), 0) as UIFont
		settings.panel_opacity = SettingsFileReader.number(file, "ui", "panel_opacity", 1.0, OPACITY_MIN, 1.0)
		settings.fade_text_too = SettingsFileReader.flag(file, "ui", "fade_text_too", false)
		settings.backdrop_opacity = SettingsFileReader.number(file, "ui", "backdrop_opacity", 1.0, 0.0, 1.0)
		settings.scale_with_window = SettingsFileReader.flag(file, "ui", "scale_with_window", true)
	return settings
