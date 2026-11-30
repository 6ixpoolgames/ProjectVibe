# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## An inventory's slots in a scrolling grid. Only the slots in view exist (a few rows more than fit), moved and rebound as it scrolls,
## so a 500-slot stash costs about what a 20-slot bag does.
## [codeblock]
## var grid := ItemGrid.new()
## grid.columns = 8
## grid.bind(backpack)   # an InventoryViewModel
## [/codeblock]
class_name ItemGrid
extends ScrollContainer

## Slots a row.
@export var columns := 8:
	set(value):
		columns = maxi(value, 1)
		_layout()
## A slot's size, in pixels.
@export var slot_size := 52.0:
	set(value):
		slot_size = value
		_layout()
## The gap between slots, in pixels.
@export var spacing := 4.0

## The inventory it shows.
var inventory: InventoryViewModel

var _canvas: Control
# Slots in use, by the slot index each shows.
var _shown := {}
var _spare: Array[ItemSlot] = []


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas = Control.new()
	_canvas.name = "Canvas"
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_canvas)
	get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: _place_slots())
	resized.connect(_layout)


## Shows [param shown_inventory], following its changes.
func bind(shown_inventory: InventoryViewModel) -> void:
	if inventory:
		inventory.slot_changed.disconnect(_on_slot_changed)
		inventory.changed.disconnect(_on_changed)
	inventory = shown_inventory
	inventory.slot_changed.connect(_on_slot_changed)
	inventory.changed.connect(_on_changed)
	_layout()


## The slot node showing slot [param index], or null if it's out of view.
func slot_node(index: int) -> ItemSlot:
	return _shown.get(index)


## How many slot nodes exist: the ones in view, a few rows more, and spares.
func slot_node_count() -> int:
	return _shown.size() + _spare.size()


## Scrolls so slot [param index] is in view.
func scroll_to_slot(index: int) -> void:
	scroll_vertical = int(floorf(index / float(columns)) * (slot_size + spacing))
	_place_slots()


func _layout() -> void:
	if _canvas == null:
		return
	var rows := ceili(inventory.size() / float(columns)) if inventory else 0
	_canvas.custom_minimum_size = Vector2(columns * (slot_size + spacing) - spacing, maxf(rows * (slot_size + spacing) - spacing, 0.0))
	_place_slots()


# Binds slot nodes to the rows in view (and one row either side), reusing the ones that scrolled out.
func _place_slots() -> void:
	if inventory == null or _canvas == null:
		return
	var step := slot_size + spacing
	var first_row := maxi(floori(scroll_vertical / step) - 1, 0)
	var visible_rows := ceili(maxf(size.y, slot_size) / step) + 2
	var first := first_row * columns
	var last := mini((first_row + visible_rows) * columns, inventory.size())
	for index in _shown.keys():
		if index < first or index >= last:
			var slot: ItemSlot = _shown[index]
			_shown.erase(index)
			slot.visible = false
			_spare.append(slot)
	for index in range(first, last):
		var slot: ItemSlot = _shown.get(index)
		if slot == null:
			slot = _spare.pop_back() if not _spare.is_empty() else _new_slot()
			slot.visible = true
			_shown[index] = slot
		slot.position = Vector2((index % columns) * step, (index / columns) * step)
		slot.size = Vector2(slot_size, slot_size)
		slot.bind(inventory, index)


func _new_slot() -> ItemSlot:
	var slot := ItemSlot.new()
	slot.custom_minimum_size = Vector2(slot_size, slot_size)
	_canvas.add_child(slot)
	return slot


func _on_slot_changed(index: int) -> void:
	var slot: ItemSlot = _shown.get(index)
	if slot:
		slot.refresh()


func _on_changed(_what: StringName) -> void:
	_layout()
