# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## A menu: a column of entries ([MenuEntry]) in large text, a [Divider] between them, the chosen one on the skin's selection plate
## ([member UISkin.menu_item_frame]) with an arrow. The pointer and the keyboard choose alike: hovering an entry focuses it, so there's
## only ever one chosen entry. Choosing runs the entry ([method MenuEntry.run]) unless [member runs_entries] is off.
## [codeblock]
## var menu := MenuList.new()
## menu.entries = UIManager.preset.pause_entries_in_use()
## menu.chosen.connect(func(entry: MenuEntry) -> void: print(entry.text))
## [/codeblock]
class_name MenuList
extends VBoxContainer

## An entry was chosen (clicked, or Enter on it), before it runs.
signal chosen(entry: MenuEntry)

## The entries, top to bottom. Setting them rebuilds the list.
var entries: Array[MenuEntry] = []:
	set(value):
		entries = value
		_rebuild()
## Choosing an entry runs it ([method MenuEntry.run]), from the screen the list is in. Off: only [signal chosen].
@export var runs_entries := true
## Dividers between entries.
@export var dividers := true

var _buttons: Array[Button] = []


func _init() -> void:
	add_theme_constant_override(&"separation", 2)


## The entries' buttons, top to bottom.
func buttons() -> Array[Button]:
	return _buttons


## The first entry that can be chosen, to focus when the menu opens. Null: none.
func first_button() -> Button:
	for button in _buttons:
		if not button.disabled:
			return button
	return null


func _rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_buttons.clear()
	for entry in entries:
		if not _buttons.is_empty() and dividers:
			var line := Divider.new()
			line.strength = 0.45
			line.emblem = true
			line.custom_minimum_size = Vector2(0, 8)
			add_child(line)
		var button := Button.new()
		button.text = entry.text
		button.tooltip_text = entry.tooltip
		button.disabled = entry.disabled
		button.theme_type_variation = UISkin.MENU_ITEM
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UITextFit.leave_alone(button) # menu text sizes the entry, never the other way round
		button.mouse_entered.connect(_on_hovered.bind(button))
		button.focus_entered.connect(_restyle)
		button.focus_exited.connect(_restyle)
		button.pressed.connect(_on_pressed.bind(entry))
		button.draw.connect(_draw_arrow.bind(button))
		add_child(button)
		_buttons.append(button)


func _on_hovered(button: Button) -> void:
	if not button.disabled:
		button.grab_focus()


# The focused entry sits on the selection plate; the rest are bare text.
func _restyle() -> void:
	for button in _buttons:
		button.theme_type_variation = UISkin.MENU_ITEM_SELECTED if button.has_focus() else UISkin.MENU_ITEM
		button.queue_redraw()


# The chosen entry's arrow, at its right end, in the accent.
func _draw_arrow(button: Button) -> void:
	if not button.has_focus():
		return
	var accent := UIManager.preset.skin_in_use().accent_color
	var height := button.size.y * 0.22
	var tip := Vector2(button.size.x - button.size.y * 0.45, button.size.y / 2.0)
	button.draw_polyline(PackedVector2Array([tip + Vector2(-height * 0.6, -height), tip, tip + Vector2(-height * 0.6, height)]),
		accent, maxf(button.size.y * 0.06, 2.0), true)


func _on_pressed(entry: MenuEntry) -> void:
	chosen.emit(entry)
	if not runs_entries:
		return
	var node: Node = self
	while node and not node is UIScreen:
		node = node.get_parent()
	entry.run(node as UIScreen)
