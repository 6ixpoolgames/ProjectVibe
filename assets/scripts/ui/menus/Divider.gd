# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## A rule: between a menu's entries, under a title, across a panel. The skin's [member UISkin.divider] art stretched along its
## length (its ends kept) with [member UISkin.divider_emblem] at its middle; without art, a line in the accent fading out at both ends
## with a small diamond. Takes its height from its minimum size (12 pixels unless set).
class_name Divider
extends Control

## Draws the emblem (or diamond) at its middle.
@export var emblem := true:
	set(value):
		emblem = value
		queue_redraw()
## How strong it is, 0 to 1: the lines between menu entries are fainter than the one under a title.
@export_range(0.0, 1.0, 0.05) var strength := 1.0:
	set(value):
		strength = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0, 12)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	var skin := UIManager.preset.skin_in_use()
	var tint := Color(1, 1, 1, strength)
	var middle := Vector2(size.x / 2.0, size.y / 2.0)
	if skin.divider:
		var art := skin.divider
		var scale_by := size.y / art.get_height()
		var cap := minf(skin.divider_cap * scale_by, size.x / 2.0)
		var w := float(art.get_width())
		var h := float(art.get_height())
		var source_cap := cap / scale_by
		draw_texture_rect_region(art, Rect2(0, 0, cap, size.y), Rect2(0, 0, source_cap, h), tint)
		draw_texture_rect_region(art, Rect2(cap, 0, size.x - cap * 2.0, size.y), Rect2(source_cap, 0, w - source_cap * 2.0, h), tint)
		draw_texture_rect_region(art, Rect2(size.x - cap, 0, cap, size.y), Rect2(w - source_cap, 0, source_cap, h), tint)
	else:
		var steps := 24
		for i in steps:
			var t := float(i) / steps
			var fade := (1.0 - absf((t + 0.5 / steps) * 2.0 - 1.0)) * strength
			draw_line(Vector2(size.x * t, middle.y), Vector2(size.x * (t + 1.0 / steps), middle.y), Color(skin.accent_color, fade), 1.0, true)
	if not emblem:
		return
	if skin.divider_emblem:
		var side := size.y
		draw_texture_rect(skin.divider_emblem, Rect2(middle - Vector2(side, side) / 2.0, Vector2(side, side)), false, tint)
	else:
		var r := size.y / 2.0 - 1.0
		draw_colored_polygon(PackedVector2Array([middle + Vector2(0, -r), middle + Vector2(r, 0), middle + Vector2(0, r),
			middle + Vector2(-r, 0)]), Color(skin.accent_color, strength))
