# Written by Claude (claude-opus-5-5), 2026-11-30: the UI framework sample (docs/ui/UI_V0_PROPOSAL.md), steps 1 and 2: a stand-in game
# screen with the base pause and options menus (Escape), a Skin window that changes the look live (style presets, corners, borders,
# slant, shadow, fonts from the catalog, sizes, colours; Save skin), and a Widgets window to see the changes on. Every control has a
# tooltip. A test bed: what it does for convenience isn't a rule of the base.
extends Control

## The look being tried: the sample's preset uses it, so every screen and window shows changes at once.
var skin := UISkin.new()
var _preset := UIPreset.new()
var _skin_rows: VBoxContainer
var _status: Label

# Style presets: starting points to tune from. Each changes only the shape dials.
const STYLES := {
	"Sharp": {"corner_radius": 2, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 0, "button_skew": 0.0, "shadow_size": 0},
	"Rounded (old default)": {"corner_radius": 8, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 0, "button_border_width": 0, "button_skew": 0.0, "shadow_size": 0},
	"Thin line": {"corner_radius": 0, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 1, "button_skew": 0.0, "shadow_size": 0},
	"Bevelled": {"corner_radius": 10, "corner_style": UISkin.CornerStyle.BEVELLED, "border_width": 2, "button_border_width": 1, "button_skew": 0.0, "shadow_size": 0},
	"Slanted": {"corner_radius": 0, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 0, "button_skew": 0.2, "shadow_size": 8},
}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_preset.skin = skin
	UIManager.apply_preset(_preset)
	var game := ColorRect.new()
	game.color = Color(0.2, 0.32, 0.26)
	game.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(game)
	var hint := Label.new()
	hint.text = "A stand-in game. Escape: the pause menu (Options has the player's settings). The Skin window changes the look live."
	hint.position = Vector2(24, 680)
	add_child(hint)
	var state := Label.new()
	state.name = "State"
	state.theme_type_variation = UISkin.MONO
	state.position = Vector2(24, 650)
	add_child(state)
	# The sample's own labels sit outside the UIManager's layers, so they take its theme here.
	var follow_theme := func() -> void:
		hint.theme = UIManager.theme
		state.theme = UIManager.theme
	follow_theme.call()
	UIManager.player_settings.changed.connect(follow_theme)
	skin.changed.connect(follow_theme)
	_open_skin_window()
	_open_widgets_window()
	# For screenshots: -- --open=pause_menu,options_menu opens those screens in order; --style=Bevelled picks a style.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--open="):
			for screen_name in arg.trim_prefix("--open=").split(","):
				UIManager.open(StringName(screen_name))
		elif arg.begins_with("--style="):
			_apply_style(arg.trim_prefix("--style="))


func _process(_delta: float) -> void:
	var names := PackedStringArray()
	for screen in UIManager.open_screens():
		names.append(String(screen.screen_name))
	$State.text = "paused: %s   game input blocked: %s   open: %s" % [get_tree().paused, UIManager.blocks_game_input(),
		", ".join(names) if not names.is_empty() else "nothing"]


# Restyles everything after a dial changes.
func _restyle() -> void:
	UIManager.restyle()
	skin.emit_changed()


func _apply_style(style: String) -> void:
	if not STYLES.has(style):
		return
	for property in STYLES[style]:
		skin.set(property, STYLES[style][property])
	_restyle()
	_fill_skin_window()


func _open_skin_window() -> void:
	var window := UIWindow.new()
	window.title = "Skin"
	window.default_size = Vector2(380, 600)
	window.placement = UIWindow.Placement.TOP_LEFT
	_skin_rows = VBoxContainer.new()
	_skin_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	window.add_child(_skin_rows)
	UIManager.open_screen(window, null, &"ui_sample_skin")
	_fill_skin_window()


func _fill_skin_window() -> void:
	for child in _skin_rows.get_children():
		child.queue_free()
	_choice(_skin_rows, "Style", "A starting point: it sets the corners, borders, slant and shadow, which you can then tune below.",
		PackedStringArray(STYLES.keys()), -1, func(index: int) -> void: _apply_style(STYLES.keys()[index]))
	_choice(_skin_rows, "Corners", "Rounded arcs, or straight bevels (chamfers) for a harder, more technical look.",
		PackedStringArray(["Rounded", "Bevelled"]), skin.corner_style, func(index: int) -> void:
			skin.corner_style = index as UISkin.CornerStyle
			_restyle())
	_slider(_skin_rows, "Corner size", "How big corners are, in pixels. 0 is square.", 0, 24, 1, skin.corner_radius, &"corner_radius")
	_slider(_skin_rows, "Panel border", "The line around panels and windows, in pixels. 0 for none.", 0, 6, 1, skin.border_width, &"border_width")
	_slider(_skin_rows, "Button border", "The line around buttons, in pixels. 0 for none.", 0, 4, 1, skin.button_border_width, &"button_border_width")
	_slider(_skin_rows, "Button slant", "Slants buttons sideways for an angular, action-game look. 0 is upright.", -0.4, 0.4, 0.01, skin.button_skew, &"button_skew")
	_slider(_skin_rows, "Shadow", "A shadow under panels and windows, in pixels. 0 for none.", 0, 24, 1, skin.shadow_size, &"shadow_size")
	_slider(_skin_rows, "Text size", "Body text's size at 1280 × 720 (the player's UI scale multiplies it).", 10, 32, 1, skin.body_size, &"body_size")
	_slider(_skin_rows, "Heading size", "Titles and headings.", 14, 48, 1, skin.heading_size, &"heading_size")
	_font_choice(_skin_rows, "Text font", "The font for all text.", &"body_font")
	_font_choice(_skin_rows, "Heading font", "The font for titles and headings. Cinzel suits fantasy (it has capitals only).", &"heading_font")
	_font_choice(_skin_rows, "Number font", "The font for numbers and tables (the Mono role).", &"mono_font")
	_color(_skin_rows, "Accent", "Highlights: buttons under the pointer, focus, tooltips' edge.", &"accent_color")
	_color(_skin_rows, "Panels", "Panels' and windows' background (its alpha too).", &"panel_color")
	_color(_skin_rows, "Borders", "The colour of borders.", &"border_color")
	var save := Button.new()
	save.text = "Save skin"
	save.tooltip_text = "Save this look as a UISkin (.tres) in the user folder, to set on a game's UIPreset."
	save.focus_mode = Control.FOCUS_NONE
	save.pressed.connect(func() -> void:
		var path := "user://ui_sample_skin.tres"
		var error := ResourceSaver.save(skin, path)
		_status.text = ("Saved %s" % ProjectSettings.globalize_path(path)) if error == OK else "Couldn't save (error %d)" % error)
	_skin_rows.add_child(save)
	_status = Label.new()
	_status.theme_type_variation = UISkin.SMALL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_skin_rows.add_child(_status)


func _open_widgets_window() -> void:
	var window := UIWindow.new()
	window.title = "Widgets"
	window.default_size = Vector2(420, 420)
	window.placement = UIWindow.Placement.TOP_RIGHT
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	window.add_child(rows)
	var heading := Label.new()
	heading.theme_type_variation = UISkin.HEADING
	heading.text = "Inventory"
	rows.add_child(heading)
	var body := Label.new()
	body.text = "Body text: the quick brown fox jumps over the lazy dog."
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(body)
	var small := Label.new()
	small.theme_type_variation = UISkin.SMALL
	small.text = "Small text: a hint or a secondary note."
	rows.add_child(small)
	var numbers := Label.new()
	numbers.theme_type_variation = UISkin.MONO
	numbers.text = "Gold 1,280   HP 96/120   12:04"
	rows.add_child(numbers)
	var buttons := HBoxContainer.new()
	rows.add_child(buttons)
	for text in ["Equip", "Drop", "Sell"]:
		var button := Button.new()
		button.text = text
		button.tooltip_text = "A sample button: it does nothing."
		buttons.add_child(button)
	var disabled := Button.new()
	disabled.text = "Locked"
	disabled.disabled = true
	disabled.tooltip_text = "A disabled button."
	buttons.add_child(disabled)
	var toggle := CheckButton.new()
	toggle.text = "A toggle"
	toggle.tooltip_text = "A sample on/off switch."
	rows.add_child(toggle)
	var slider := HSlider.new()
	slider.value = 40
	slider.tooltip_text = "A sample slider."
	rows.add_child(slider)
	var choice := OptionButton.new()
	for item in ["A dropdown", "Second item", "Third item"]:
		choice.add_item(item)
	choice.tooltip_text = "A sample dropdown."
	rows.add_child(choice)
	var field := LineEdit.new()
	field.placeholder_text = "A text field"
	field.tooltip_text = "A sample text field."
	rows.add_child(field)
	var open_options := Button.new()
	open_options.text = "Open Options"
	open_options.tooltip_text = "The game's options menu, in this skin."
	open_options.pressed.connect(func() -> void: UIManager.open(&"options_menu"))
	rows.add_child(open_options)
	UIManager.open_screen(window, null, &"ui_sample_widgets")


func _label(parent: Control, text: String, tooltip: String) -> void:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tooltip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(label)


func _slider(parent: Control, text: String, tooltip: String, low: float, high: float, step: float, value: float, property: StringName) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, text, tooltip)
	row.get_child(0).custom_minimum_size = Vector2(120, 0)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.tooltip_text = tooltip
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	row.add_child(slider)
	var readout := Label.new()
	readout.theme_type_variation = UISkin.MONO
	readout.custom_minimum_size = Vector2(48, 0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.text = _shown(value, step)
	row.add_child(readout)
	slider.value_changed.connect(func(v: float) -> void:
		readout.text = _shown(v, step)
		skin.set(property, roundi(v) if step >= 1.0 else v)
		_restyle())


func _choice(parent: Control, text: String, tooltip: String, items: PackedStringArray, selected: int, on_pick: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, text, tooltip)
	row.get_child(0).custom_minimum_size = Vector2(120, 0)
	var choice := OptionButton.new()
	for item in items:
		choice.add_item(item)
	choice.selected = selected
	choice.tooltip_text = tooltip
	choice.focus_mode = Control.FOCUS_NONE
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.fit_to_longest_item = false
	choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choice.item_selected.connect(func(index: int) -> void: on_pick.call(index))
	row.add_child(choice)
	return choice


func _font_choice(parent: Control, text: String, tooltip: String, property: StringName) -> void:
	var ids := UIFonts.ids()
	var names := PackedStringArray()
	for id in ids:
		names.append(UIFonts.display_name(id))
	var current := ids.find(UIFonts.id_of(skin.get(property)))
	var choice := _choice(parent, text, tooltip, names, current, func(index: int) -> void:
		skin.set(property, UIFonts.font(ids[index]))
		_restyle())
	for i in ids.size():
		choice.set_item_tooltip(i, UIFonts.description(ids[i]))


func _color(parent: Control, text: String, tooltip: String, property: StringName) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, text, tooltip)
	row.get_child(0).custom_minimum_size = Vector2(120, 0)
	var picker := ColorPickerButton.new()
	picker.color = skin.get(property)
	picker.tooltip_text = tooltip
	picker.custom_minimum_size = Vector2(80, 28)
	picker.focus_mode = Control.FOCUS_NONE
	picker.color_changed.connect(func(color: Color) -> void:
		skin.set(property, color)
		_restyle())
	row.add_child(picker)


func _shown(value: float, step: float) -> String:
	return str(roundi(value)) if step >= 1.0 else str(snappedf(value, step))
