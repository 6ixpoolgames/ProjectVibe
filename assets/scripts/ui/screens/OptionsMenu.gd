# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base options menu: the player's UI settings (UI scale and font). Changes show at once and are saved when it closes.
## A game adds its own options by replacing it in its preset, or by adding rows to its [code]Rows[/code] container.
class_name OptionsMenu
extends UIScreen

const FONT_NAMES := {UIPlayerSettings.UIFont.SKIN: "Standard", UIPlayerSettings.UIFont.READABLE: "Easy to read (Atkinson Hyperlegible)"}

var _dragging := false


func _ready() -> void:
	var settings := UIManager.player_settings
	var scale_slider: HSlider = %Scale
	scale_slider.min_value = UIPlayerSettings.SCALE_MIN
	scale_slider.max_value = UIPlayerSettings.SCALE_MAX
	scale_slider.step = 0.05
	scale_slider.value = settings.ui_scale
	_show_scale(settings.ui_scale)
	# While dragging, the scale applies only when the slider is let go: rescaling mid-drag would move the slider under the pointer.
	scale_slider.drag_started.connect(func() -> void: _dragging = true)
	scale_slider.drag_ended.connect(func(_changed: bool) -> void:
		_dragging = false
		settings.ui_scale = scale_slider.value)
	scale_slider.value_changed.connect(func(value: float) -> void:
		_show_scale(value)
		if not _dragging:
			settings.ui_scale = value)
	var font_choice: OptionButton = %Font
	for font in FONT_NAMES:
		font_choice.add_item(FONT_NAMES[font], font)
	font_choice.select(font_choice.get_item_index(settings.font))
	font_choice.item_selected.connect(func(index: int) -> void:
		settings.font = font_choice.get_item_id(index) as UIPlayerSettings.UIFont)
	%Back.pressed.connect(close)


func _on_closed() -> void:
	UIManager.save_player_settings()


func _show_scale(value: float) -> void:
	%ScaleValue.text = "%d%%" % roundi(value * 100.0)
