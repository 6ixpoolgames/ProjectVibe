# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## One tab of the options menu: a titled set of rows, one per setting, each with a label and a tooltip that says what it does.
##
## Each system that has player settings gives a page (Interface, Audio, Dialogue...), listed in the preset's
## [member UIPreset.option_pages]; a game adds its own the same way. A page fills itself in [method _build] with [method add_slider],
## [method add_choice] and [method add_toggle], each given the setting's current value and what to do when it changes, so changes
## show at once. [method save] runs when the menu closes.
class_name OptionsPage
extends ScrollContainer

## The tab's title.
var title := "Options"

var _rows: GridContainer


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 160)
	_rows = GridContainer.new()
	_rows.name = "Rows"
	_rows.columns = 3
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override(&"h_separation", 16)
	_rows.add_theme_constant_override(&"v_separation", 10)
	add_child(_rows)


func _ready() -> void:
	name = title
	_build()


## Fills the page with its rows. Each page's own.
func _build() -> void:
	pass


## Saves the page's settings. Called as the options menu closes.
func save() -> void:
	pass


## A slider row. [param on_change] gets the new value as it moves; [param shown] turns a value into the text beside it (by default,
## the value to the slider's step).
func add_slider(label: String, tooltip: String, low: float, high: float, step: float, value: float, on_change: Callable,
		shown := Callable()) -> HSlider:
	if not shown.is_valid():
		shown = func(v: float) -> String: return str(snappedf(v, step))
	_label(label, tooltip)
	var slider := HSlider.new()
	slider.name = label.to_pascal_case()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.tooltip_text = tooltip
	slider.custom_minimum_size = Vector2(180, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rows.add_child(slider)
	var readout := Label.new()
	readout.theme_type_variation = UISkin.MONO
	readout.custom_minimum_size = Vector2(64, 0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.text = shown.call(value)
	_rows.add_child(readout)
	slider.value_changed.connect(func(v: float) -> void:
		readout.text = shown.call(v)
		on_change.call(v))
	return slider


## A drop-down row. [param on_change] gets the chosen item's index.
func add_choice(label: String, tooltip: String, items: PackedStringArray, selected: int, on_change: Callable) -> OptionButton:
	_label(label, tooltip)
	var choice := OptionButton.new()
	choice.name = label.to_pascal_case()
	for item in items:
		choice.add_item(item)
	choice.select(selected)
	choice.tooltip_text = tooltip
	choice.fit_to_longest_item = false
	choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.item_selected.connect(func(index: int) -> void: on_change.call(index))
	_rows.add_child(choice)
	_rows.add_child(Control.new())
	return choice


## An on/off row. [param on_change] gets true or false.
func add_toggle(label: String, tooltip: String, on: bool, on_change: Callable) -> CheckButton:
	_label(label, tooltip)
	var toggle := CheckButton.new()
	toggle.name = label.to_pascal_case()
	toggle.button_pressed = on
	toggle.tooltip_text = tooltip
	toggle.toggled.connect(func(pressed: bool) -> void: on_change.call(pressed))
	_rows.add_child(toggle)
	_rows.add_child(Control.new())
	return toggle


func _label(text: String, tooltip: String) -> void:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tooltip
	# Labels take no mouse by default; a tooltip needs it.
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	_rows.add_child(label)
