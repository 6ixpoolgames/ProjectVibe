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
var _cover: Control # draws the cooldown over the icon


## The chosen slot (the hotbar's active one, an item picked out): drawn in the skin's selected slot style.
var selected := false:
	set(value):
		selected = value
		_restyle()

## How a cooldown shows.
enum CooldownStyle {
	SWEEP,  ## a shade swept clockwise over what's left
	RING,   ## the slot dimmed, a ring around it filling as it comes back, and the seconds left ([member ItemView.cooldown_seconds])
}

## How a cooldown shows.
@export var cooldown_style := CooldownStyle.SWEEP:
	set(value):
		cooldown_style = value
		queue_redraw()
## Edges the slot in its item's rarity colour ([member UISkin.rarity_colors]). Off for slots where rarity means nothing (abilities).
@export var show_rarity := true:
	set(on):
		show_rarity = on
		queue_redraw()
## The ring's colour ([enum CooldownStyle] RING).
@export var cooldown_color := Color("#4DCCD9")

var _hovered := false


func _init() -> void:
	theme_type_variation = UISkin.ITEM_SLOT
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void:
		_hovered = true
		_restyle())
	mouse_exited.connect(func() -> void:
		_hovered = false
		_restyle())
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_cover = Control.new()
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.draw.connect(_draw_cooldown)
	add_child(_cover)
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


func _restyle() -> void:
	theme_type_variation = UISkin.ITEM_SLOT_SELECTED if selected else (UISkin.ITEM_SLOT_HOVER if _hovered else UISkin.ITEM_SLOT)


## The item it shows, or null.
func item() -> ItemView:
	return inventory.item(index) if inventory else null


func _draw() -> void:
	var held := item()
	if held and show_rarity:
		draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), UIManager.preset.skin_in_use().rarity_color(held.rarity), false, 2.0)
	_cover.queue_redraw()


# The cooldown, on a layer over the icon (a slot's own drawing goes under its children).
func _draw_cooldown() -> void:
	var held := item()
	if held == null or held.cooldown <= 0.0:
		return
	var skin := UIManager.preset.skin_in_use()
	if cooldown_style == CooldownStyle.RING:
		_draw_ring(held, skin)
		return
	# A sweep, clockwise from the top, over what's left of the cooldown.
	var centre := _cover.size / 2.0
	var radius := _cover.size.length() / 2.0
	var points := PackedVector2Array([centre])
	var steps := 24
	for step in steps + 1:
		var angle := -PI / 2.0 + TAU * held.cooldown * step / steps
		points.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	_cover.draw_colored_polygon(_clip(points), Color(0, 0, 0, 0.55))


# The RING style: the slot dimmed, a faint full ring with what's come back drawn bright over it (clockwise from the top), the
# seconds left in the middle.
func _draw_ring(held: ItemView, skin: UISkin) -> void:
	var centre := _cover.size / 2.0
	var width := maxf(_cover.size.x * 0.06, 2.0)
	var radius := minf(_cover.size.x, _cover.size.y) / 2.0 - width * 1.5
	_cover.draw_circle(centre, radius + width / 2.0, Color(0, 0, 0, 0.55), true, -1.0, true) # dimmed inside the ring, clear of the frame
	_cover.draw_arc(centre, radius, 0.0, TAU, 48, Color(cooldown_color, 0.25), width, true)
	var back := 1.0 - held.cooldown
	if back > 0.0:
		_cover.draw_arc(centre, radius, -PI / 2.0, -PI / 2.0 + TAU * back, maxi(int(48 * back), 2), cooldown_color, width, true)
	if held.cooldown_seconds > 0.0:
		var font := skin.heading_font if skin.heading_font else get_theme_default_font()
		var font_size := roundi(_cover.size.y * 0.3)
		var text := "%ds" % ceili(held.cooldown_seconds) if held.cooldown_seconds >= 1.0 else "%.1f" % held.cooldown_seconds
		var at := Vector2(0, centre.y + font_size * 0.35)
		_cover.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, _cover.size.x, font_size, 4, Color(0, 0, 0, 0.8))
		_cover.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, _cover.size.x, font_size, skin.text_color)


# The sweep's polygon kept inside the slot.
func _clip(points: PackedVector2Array) -> PackedVector2Array:
	var clipped := Geometry2D.intersect_polygons(points, PackedVector2Array([Vector2.ZERO, Vector2(_cover.size.x, 0), _cover.size, Vector2(0, _cover.size.y)]))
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
