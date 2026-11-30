# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## One slot of an inventory: an item's icon, its stack count, an edge in its rarity's colour, a cooldown sweep, and its rich tooltip.
## Items drag between slots (of any grid, any window); a drop the inventory refuses plays the skin's error sound. Right-click lists
## the item's actions; a double-click does the first.
##
## [ItemGrid] makes and reuses these; it binds each to an inventory and an index with [method bind]. The look is the skin's
## ([constant UISkin.ITEM_SLOT], [member UISkin.rarity_colors]).
class_name ItemSlot
extends PanelContainer

## The inventory it shows a slot of, and which slot.
var inventory: InventoryViewModel
var index := -1

var _icon: TextureRect
var _count: Label


func _init() -> void:
	theme_type_variation = UISkin.ITEM_SLOT
	mouse_filter = Control.MOUSE_FILTER_STOP
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_count = Label.new()
	_count.theme_type_variation = UISkin.SMALL
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_count)


## Shows slot [param slot_index] of [param shown_inventory], and follows its changes (so a slot on its own, an equipment slot say,
## stays up to date).
func bind(shown_inventory: InventoryViewModel, slot_index: int) -> void:
	if inventory != shown_inventory:
		if inventory and inventory.slot_changed.is_connected(_on_slot_changed):
			inventory.slot_changed.disconnect(_on_slot_changed)
		inventory = shown_inventory
		if inventory:
			inventory.slot_changed.connect(_on_slot_changed)
	index = slot_index
	refresh()


func _on_slot_changed(changed_index: int) -> void:
	if changed_index == index:
		refresh()


## Shows the slot's item as it is now.
func refresh() -> void:
	var held := item()
	_icon.texture = held.icon if held else null
	_count.text = str(held.count) if held and held.max_stack > 1 else ""
	UITooltipData.set_for(self, held.tooltip(UIManager.preset.skin_in_use()) if held else null)
	queue_redraw()


## The item it shows, or null.
func item() -> ItemView:
	return inventory.item(index) if inventory else null


func _draw() -> void:
	var held := item()
	if held == null:
		return
	var skin := UIManager.preset.skin_in_use()
	draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), skin.rarity_color(held.rarity), false, 2.0)
	if held.cooldown > 0.0:
		# A sweep, clockwise from the top, over what's left of the cooldown.
		var centre := size / 2.0
		var radius := size.length() / 2.0
		var points := PackedVector2Array([centre])
		var steps := 24
		for step in steps + 1:
			var angle := -PI / 2.0 + TAU * held.cooldown * step / steps
			points.append(centre + Vector2(cos(angle), sin(angle)) * radius)
		var shade := Color(0, 0, 0, 0.55)
		draw_colored_polygon(_clip(points), shade)


# The sweep's polygon kept inside the slot.
func _clip(points: PackedVector2Array) -> PackedVector2Array:
	var clipped := Geometry2D.intersect_polygons(points, PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]))
	return clipped[0] if not clipped.is_empty() else PackedVector2Array()


## What dragging this slot carries ([code]{"inventory", "index"}[/code]), or null if it's empty: what a drop target receives. A
## keyboard or gamepad move can use it too.
func drag_data() -> Variant:
	return {"inventory": inventory, "index": index} if item() else null


func _get_drag_data(_at: Vector2) -> Variant:
	var held := item()
	if held == null:
		return null
	var preview := TextureRect.new()
	preview.texture = held.icon
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.size = size * 0.9
	preview.modulate.a = 0.8
	set_drag_preview(preview)
	return drag_data()


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	if not data is Dictionary or inventory == null:
		return false
	var drag: Dictionary = data
	return drag.get("inventory") is InventoryViewModel and inventory.can_move(drag["inventory"], drag["index"], index)


func _drop_data(_at: Vector2, data: Variant) -> void:
	var drag: Dictionary = data
	if not inventory.move(drag["inventory"], drag["index"], index):
		UIManager.play_sound(&"error")


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or item() == null:
		return
	var actions := inventory.actions(index)
	if actions.is_empty():
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		var menu := UIManager.context_menu(actions)
		menu.index_pressed.connect(func(chosen: int) -> void: inventory.request_action(index, actions[chosen]))
		accept_event()
	elif click.button_index == MOUSE_BUTTON_LEFT and click.double_click:
		inventory.request_action(index, actions[0])
		accept_event()
