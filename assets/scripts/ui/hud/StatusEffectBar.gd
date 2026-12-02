# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## A row of the effects on a pawn (buffs, debuffs, combo windows): a badge each, its time left swept away, its stacks in the corner,
## and the effect's description as its tooltip. Helpful ones are edged in the skin's accent, harmful ones in its warning red. Reads
## [method StatusManager.get_active_effects] each frame, so it works on clients from snapshots too.
## [br][br]
## An effect shows its [code]icon[/code] if it has one (a Texture2D property), else a badge with the first letter of its name.
## [codeblock]
## var effects := StatusEffectBar.new()
## effects.pawn = player_pawn
## [/codeblock]
class_name StatusEffectBar
extends HBoxContainer

## The pawn whose effects it shows. Null: none.
var pawn: Node = null:
	set(value):
		pawn = value
		_rebuild([])
## A badge's size, in pixels.
@export_range(16, 96, 1) var badge_size := 32
## The most badges shown; the newest past it are left out.
@export_range(1, 30, 1) var max_shown := 12
## Instant effects and effects lasting until removed (a parry's stance) show too. Off: only timed ones.
@export var show_untimed := true

var _badges: Array[_Badge] = []
var _shown_keys: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 4)


func _process(_delta: float) -> void:
	var status: Node = pawn.get(&"status_manager") if is_instance_valid(pawn) else null
	var entries: Array = status.call(&"get_active_effects") if status else []
	entries = entries.filter(func(entry: Dictionary) -> bool:
		var effect: Resource = entry["effect"]
		return effect != null and (show_untimed or int(effect.get(&"duration_ticks")) > 0))
	if entries.size() > max_shown:
		entries.resize(max_shown)
	var keys := entries.map(func(entry: Dictionary) -> Object: return entry["effect"])
	if keys != _shown_keys:
		_rebuild(entries)
	for i in _badges.size():
		_badges[i].show_entry(entries[i])


func _rebuild(entries: Array) -> void:
	for badge in _badges:
		badge.queue_free()
	_badges.clear()
	_shown_keys = entries.map(func(entry: Dictionary) -> Object: return entry["effect"])
	for entry in entries:
		var badge := _Badge.new()
		badge.custom_minimum_size = Vector2(badge_size, badge_size)
		add_child(badge)
		_badges.append(badge)


## How many badges show now.
func shown_count() -> int:
	return _badges.size()


# One effect's badge.
class _Badge extends Control:
	var effect: Resource
	var left := 0.0 # the share of its time left, 1 to 0; 1 for untimed
	var stacks := 1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP # for its tooltip

	func show_entry(entry: Dictionary) -> void:
		effect = entry["effect"]
		stacks = int(entry["stacks"])
		var tree := Engine.get_main_loop() as SceneTree
		var driver: Node = tree.root.get_node_or_null(^"TickDriver") if tree else null
		var total := float(driver.call(&"ticks_at_rate", int(effect.get(&"duration_ticks")))) if driver else float(effect.get(&"duration_ticks"))
		left = clampf(float(entry["ticks_left"]) / total, 0.0, 1.0) if total > 0.0 else 1.0
		tooltip_text = String(effect.call(&"describe")) if effect.has_method(&"describe") else String(effect.get(&"effect_name"))
		queue_redraw()

	func _draw() -> void:
		var skin := UIManager.preset.skin_in_use()
		var harmful: bool = effect.get(&"is_harmful") if effect else false
		var edge := Color(0.9, 0.3, 0.3) if harmful else skin.accent_color
		var area := Rect2(Vector2.ZERO, size)
		draw_rect(area, skin.slot_color)
		var icon: Variant = effect.get(&"icon") if effect else null
		if icon is Texture2D:
			draw_texture_rect(icon, area.grow(-2), false)
		else:
			var font := get_theme_default_font()
			var letter := String(effect.get(&"effect_name")).substr(0, 1).to_upper() if effect else "?"
			var font_size := roundi(size.y * 0.55)
			var at := Vector2(0, size.y / 2.0 + font_size * 0.35)
			draw_string(font, at, letter, HORIZONTAL_ALIGNMENT_CENTER, size.x, font_size, edge)
		# Time used, swept clockwise from the top, darkening what's gone.
		if left < 1.0:
			var centre := size / 2.0
			var points := PackedVector2Array([centre])
			for step in 25:
				var angle := -PI / 2.0 + TAU * (1.0 - left) * step / 24.0
				points.append(centre + Vector2(cos(angle), sin(angle)) * size.length())
			var clipped := Geometry2D.intersect_polygons(points, PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]))
			if not clipped.is_empty():
				draw_colored_polygon(clipped[0], Color(0, 0, 0, 0.55))
		draw_rect(area, edge, false, 2.0)
		if stacks > 1:
			var font := get_theme_default_font()
			draw_string_outline(font, Vector2(2, size.y - 3), str(stacks), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 4, 12, 3, Color.BLACK)
			draw_string(font, Vector2(2, size.y - 3), str(stacks), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 4, 12, Color.WHITE)
