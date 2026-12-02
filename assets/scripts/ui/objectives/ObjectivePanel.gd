# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## Shows the player's objectives ([ObjectiveViewModel]): the heading over a [Divider], then each objective after a diamond, filled
## once it's done. It follows [member UIManagerSingleton.objectives] unless given its own [member view_model], and hides while there's
## nothing to show. The HUD's tracker and the pause menu's corner are both one.
class_name ObjectivePanel
extends VBoxContainer

## Which way its text lines up: the HUD's top-right tracker and the pause menu's corner line up right.
@export var align := HORIZONTAL_ALIGNMENT_CENTER:
	set(value):
		align = value
		_refresh()
## The heading's text size, in pixels. 0: the skin's heading size.
@export_range(0, 96, 1) var title_size := 0:
	set(value):
		title_size = value
		_refresh()
## How wide the rule under the heading is, in pixels.
@export_range(40, 800, 1) var rule_width := 260

## What it shows. Null: [member UIManagerSingleton.objectives].
var view_model: ObjectiveViewModel = null:
	set(value):
		view_model = value
		_bind()

var _title: Label
var _rule: Divider
var _rows: VBoxContainer
var _bound: ObjectiveViewModel = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 4)
	_title = Label.new()
	_title.theme_type_variation = UISkin.HUD_TEXT
	add_child(_title)
	_rule = Divider.new()
	add_child(_rule)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 2)
	add_child(_rows)


func _ready() -> void:
	UIManager.objectives_changed.connect(_bind)
	_bind()


func _exit_tree() -> void:
	if UIManager.objectives_changed.is_connected(_bind):
		UIManager.objectives_changed.disconnect(_bind)
	_unbind()


## The view model it shows now: its own, or [member UIManagerSingleton.objectives].
func shown() -> ObjectiveViewModel:
	return view_model if view_model else UIManager.objectives


func _bind() -> void:
	_unbind()
	_bound = shown()
	if _bound:
		_bound.changed.connect(_on_changed)
	_refresh()


func _unbind() -> void:
	if _bound and _bound.changed.is_connected(_on_changed):
		_bound.changed.disconnect(_on_changed)
	_bound = null


func _on_changed(_what: StringName) -> void:
	_refresh()


func _refresh() -> void:
	if _rows == null:
		return
	var model := _bound
	visible = model != null and not model.is_empty()
	if not visible:
		return
	var skin := UIManager.preset.skin_in_use()
	_title.text = model.title
	_title.visible = model.title != ""
	_title.horizontal_alignment = align
	_title.add_theme_font_size_override(&"font_size", title_size if title_size > 0 else skin.heading_size)
	if skin.heading_font:
		_title.add_theme_font_override(&"font", skin.heading_font)
	_rule.custom_minimum_size = Vector2(rule_width, 12)
	_rule.size_flags_horizontal = {HORIZONTAL_ALIGNMENT_LEFT: Control.SIZE_SHRINK_BEGIN, HORIZONTAL_ALIGNMENT_RIGHT: Control.SIZE_SHRINK_END}.get(align, Control.SIZE_SHRINK_CENTER)
	_rule.visible = _title.visible
	for child in _rows.get_children():
		child.queue_free()
	for i in model.lines.size():
		var row := HBoxContainer.new()
		row.alignment = {HORIZONTAL_ALIGNMENT_LEFT: BoxContainer.ALIGNMENT_BEGIN, HORIZONTAL_ALIGNMENT_RIGHT: BoxContainer.ALIGNMENT_END}.get(align, BoxContainer.ALIGNMENT_CENTER)
		row.add_theme_constant_override(&"separation", 8)
		var mark := _Mark.new()
		mark.done = model.done[i] if i < model.done.size() else false
		mark.custom_minimum_size = Vector2(14, 14)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(mark)
		var line := Label.new()
		line.theme_type_variation = UISkin.HUD_TEXT
		line.text = model.lines[i]
		if mark.done:
			line.modulate = Color(1, 1, 1, 0.6)
		row.add_child(line)
		_rows.add_child(row)


# An objective's diamond: an outline in the accent, filled once it's done.
class _Mark extends Control:
	var done := false

	func _draw() -> void:
		var accent := UIManager.preset.skin_in_use().accent_color
		var c := size / 2.0
		var r := minf(size.x, size.y) / 2.0 - 1.5
		var points := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
		if done:
			draw_colored_polygon(points, accent)
		points.append(points[0])
		draw_polyline(points, Color(0, 0, 0, 0.6), 4.0, true)
		draw_polyline(points, accent, 2.0, true)
