# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The options menu's Interface page: the UI's and HUD's size and font ([UIPlayerSettings]).
class_name InterfaceOptionsPage
extends OptionsPage

const FONT_NAMES := ["Standard", "Easy to read (Atkinson Hyperlegible)"]

var _dragging := false


func _init() -> void:
	super()
	title = "Interface"


func _build() -> void:
	var settings := UIManager.player_settings
	# While dragging, the scale applies only when the slider is let go: rescaling mid-drag would move the slider under the pointer.
	var apply_unless_dragging := func(value: float) -> void:
		# A press on the track then a drag starts no drag signal until it moves, so a held mouse button counts as dragging too.
		if not _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			settings.ui_scale = value
	var as_percent := func(value: float) -> String: return "%d%%" % roundi(value * 100.0)
	var scale_slider := add_slider("UI scale", "How big menus, windows and text are. 100% fits a 1280 × 720 screen; larger is easier to read.",
		UIPlayerSettings.SCALE_MIN, UIPlayerSettings.SCALE_MAX, 0.05, settings.ui_scale, apply_unless_dragging, as_percent)
	scale_slider.drag_started.connect(func() -> void: _dragging = true)
	scale_slider.drag_ended.connect(func(_changed: bool) -> void:
		_dragging = false
		settings.ui_scale = scale_slider.value)
	add_slider("HUD scale", "How big the HUD is (Health, abilities, objectives), on top of the UI scale. Nameplates over characters keep their size.",
		UIPlayerSettings.HUD_SCALE_MIN, UIPlayerSettings.HUD_SCALE_MAX, 0.05, settings.hud_scale,
		func(value: float) -> void: settings.hud_scale = value, as_percent)
	add_toggle("Scale with window", "On: menus keep their share of the screen at any resolution. Off: they keep their size in pixels at the UI scale above, so a bigger screen shows more around them.",
		settings.scale_with_window, func(on: bool) -> void: settings.scale_with_window = on)
	add_slider("Panel opacity", "How solid the backgrounds of menus, windows and the dialogue box are. Lower lets you see the game through them; text stays solid.",
		UIPlayerSettings.OPACITY_MIN, 1.0, 0.05, settings.panel_opacity, func(value: float) -> void: settings.panel_opacity = value, as_percent)
	add_slider("Menu backdrop", "How dark the game gets behind menus. 0% leaves it as it is.",
		0.0, 1.0, 0.05, settings.backdrop_opacity, func(value: float) -> void: settings.backdrop_opacity = value, as_percent)
	add_toggle("Fade text too", "Off: only backgrounds turn see-through. On: the HUD and windows fade whole, text included. Menus always stay solid.",
		settings.fade_text_too, func(on: bool) -> void: settings.fade_text_too = on)
	add_choice("Font", "The font for all UI text. Atkinson Hyperlegible is designed so letters are hard to mix up.",
		PackedStringArray(FONT_NAMES), settings.font, func(index: int) -> void: settings.font = index as UIPlayerSettings.UIFont)


func save() -> void:
	UIManager.save_player_settings()
