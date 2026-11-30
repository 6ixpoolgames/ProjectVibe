# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A scrolling list of rows (a quest log, chat, a crafting list) where only the rows in view exist, so a thousand entries cost about
## what twenty do. Each row is made by [member make_row] and filled by [member fill_row]; by default a label showing the entry as text.
## Clicking a row selects it.
## [codeblock]
## var quests := ListView.new()
## quests.fill_row = func(row: Control, quest: Variant, _index: int) -> void: (row as Label).text = quest.title
## quests.set_items(all_quests)
## [/codeblock]
class_name ListView
extends ScrollContainer

## A row was clicked.
signal item_selected(index: int)

## A row's height, in pixels.
@export var row_height := 30.0
## Makes an empty row: a function taking nothing and giving a Control. Default: a [Label].
var make_row := Callable()
## Fills a row with an entry: a function taking (row, entry, index). Default: the entry as text.
var fill_row := Callable()
## The entries shown.
var items: Array = []
## The selected entry's index, or -1.
var selected := -1

var _canvas: Control
var _shown := {}
var _spare: Array[Control] = []


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas = Control.new()
	_canvas.name = "Canvas"
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_canvas)
	get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _place_rows())
	resized.connect(_place_rows)


## Shows [param entries] (from the top, selection cleared).
func set_items(entries: Array) -> void:
	items = entries
	selected = -1
	for index in _shown.keys():
		_release(index)
	_canvas.custom_minimum_size = Vector2(0, items.size() * row_height)
	_place_rows()


## Fills the rows in view again, after their entries changed.
func refresh() -> void:
	for index in _shown:
		_fill(_shown[index], index)


## The row showing entry [param index], or null if it's out of view.
func row_node(index: int) -> Control:
	return _shown.get(index)


## How many row nodes exist.
func row_node_count() -> int:
	return _shown.size() + _spare.size()


## Selects entry [param index] (-1: none), scrolls it into view, and says so.
func select(index: int) -> void:
	selected = index
	if index >= 0:
		var top := index * row_height
		if top < scroll_vertical or top + row_height > scroll_vertical + size.y:
			scroll_vertical = int(top)
	_place_rows()
	refresh()
	if index >= 0:
		item_selected.emit(index)


func _place_rows() -> void:
	if _canvas == null:
		return
	_canvas.custom_minimum_size.x = maxf(size.x - get_v_scroll_bar().size.x, 0.0)
	var first := maxi(floori(scroll_vertical / row_height) - 1, 0)
	var last := mini(first + ceili(maxf(size.y, row_height) / row_height) + 3, items.size())
	for index in _shown.keys():
		if index < first or index >= last:
			_release(index)
	for index in range(first, last):
		var row: Control = _shown.get(index)
		if row == null:
			row = _spare.pop_back() if not _spare.is_empty() else _new_row()
			row.visible = true
			_shown[index] = row
		row.position = Vector2(0, index * row_height)
		row.size = Vector2(_canvas.custom_minimum_size.x, row_height)
		_fill(row, index)


func _fill(row: Control, index: int) -> void:
	if fill_row.is_valid():
		fill_row.call(row, items[index], index)
	elif row is Label:
		(row as Label).text = str(items[index])
	row.set_meta(&"list_index", index)
	row.modulate = Color(1.25, 1.25, 1.4) if index == selected else Color.WHITE


func _release(index: int) -> void:
	var row: Control = _shown[index]
	_shown.erase(index)
	row.visible = false
	_spare.append(row)


func _new_row() -> Control:
	var row: Control = make_row.call() if make_row.is_valid() else Label.new()
	if row is Label:
		(row as Label).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		(row as Label).clip_text = true
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			select(row.get_meta(&"list_index", -1)))
	_canvas.add_child(row)
	return row
