# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A bar for health, mana, stamina or progress: a fill, a trail that shows what was just lost and then catches up, a colour change when
## low, threshold ticks, and an optional readout ("96 / 120"). Set [member value] and [member max_value]; the drawing follows.
## [br][br]
## With the skin's meter art ([member UISkin.meter_track], [member UISkin.meter_fill]) it draws that, at its own height: the track
## stretched along its length with its caps kept, the fill cut to the value inside it (clipped whole when shorter than its two caps,
## hidden at 0), ticks on the side not yet filled. Without it, or with [member use_skin_art] off, a flat bar in its own colours,
## its ends rounded ([member corner_radius]).
class_name StatBar
extends Control

## The bar's value now.
@export var value := 100.0:
	set(new_value):
		var clamped := clampf(new_value, 0.0, max_value)
		if clamped == value:
			return # the same again (a HUD sets it every frame): the trail's wait goes on, so it catches up
		# A loss leaves a trail to show it; a gain moves the trail with the fill.
		if clamped >= _trail:
			_trail = clamped
		if clamped < value:
			_trail_hold_until = _clock + trail_hold
		value = clamped
		_update_readout()
		queue_redraw()
## Its most.
@export var max_value := 100.0:
	set(new_max):
		max_value = maxf(new_max, 0.001)
		value = value
## The fill's colour.
@export var fill_color := Color(0.82, 0.25, 0.25)
## The fill's colour at or below [member low_share] of the most.
@export var low_color := Color(1.0, 0.55, 0.15)
## Below this share of the most, the fill turns [member low_color]. 0: never.
@export_range(0.0, 1.0, 0.01) var low_share := 0.25
## The trail's colour: what was just lost.
@export var trail_color := Color(1.0, 0.92, 0.75, 0.7)
## How long the trail waits before catching up, in seconds.
@export var trail_hold := 0.35
## How fast it catches up, in shares of the bar a second.
@export var trail_speed := 1.5
## Its own fill art, over the skin's (mana blue, say). Empty: the skin's.
@export var fill_texture: Texture2D:
	set(value):
		fill_texture = value
		queue_redraw()
## Thresholds to mark, as shares of the most (0.25 for a quarter): a tick each, shown while the fill is below it.
@export var thresholds: PackedFloat32Array = PackedFloat32Array():
	set(value):
		thresholds = value
		queue_redraw()
## Draws the skin's meter art when it has some. Off: the flat bar, whatever the skin (a slim bar beside a framed one, say).
@export var use_skin_art := true:
	set(on):
		use_skin_art = on
		queue_redraw()
## The flat bar's corner radius, in pixels. -1: half its height (round ends).
@export var corner_radius := -1.0:
	set(value):
		corner_radius = value
		queue_redraw()
## A label inside the bar, before its fill ("HP", "MANA"), in the skin's heading font. Empty: none.
@export var label := "":
	set(value):
		label = value
		queue_redraw()
## An icon inside the bar before its label (a heart, a drop). Empty: none.
@export var label_icon: Texture2D:
	set(value):
		label_icon = value
		queue_redraw()
## Shows "value / max" over the bar.
@export var show_readout := true:
	set(on):
		show_readout = on
		if _readout:
			_readout.visible = on

var _trail := 100.0
var _trail_hold_until := 0.0
var _clock := 0.0
var _readout: Label


func _init() -> void:
	custom_minimum_size = Vector2(200, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout = Label.new()
	_readout.theme_type_variation = UISkin.SMALL
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_readout.set_anchors_preset(Control.PRESET_FULL_RECT)
	_readout.add_theme_constant_override(&"outline_size", 4)
	_readout.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	_readout.add_theme_color_override(&"font_color", Color.WHITE)
	add_child(_readout)
	_update_readout()


func _ready() -> void:
	snap()


## Moves the trail to the value at once: no loss shown. Done as it enters the screen, so values set before then show no trail; call it
## after a jump that isn't a loss (a respawn, a new target).
func snap() -> void:
	_trail = value
	queue_redraw()


## The trail's value: where the bar was before the latest loss, catching up.
func trail() -> float:
	return _trail


## The colour the fill is drawn in now.
func current_fill_color() -> Color:
	return low_color if low_share > 0.0 and value <= max_value * low_share else fill_color


## Moves time on by [param seconds]: what each frame does. The trail catches up once its wait is over.
func advance(seconds: float) -> void:
	_clock += seconds
	if _trail > value and _clock >= _trail_hold_until:
		_trail = maxf(value, _trail - trail_speed * max_value * seconds)
		queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func _draw() -> void:
	var skin := UIManager.preset.skin_in_use()
	if skin.meter_track and use_skin_art:
		_draw_art(skin)
		return
	var area := Rect2(Vector2.ZERO, size)
	var radius := size.y / 2.0 if corner_radius < 0.0 else corner_radius
	_draw_box(area, Color(skin.slot_color, maxf(skin.slot_color.a, 0.75)), radius, skin.border_color)
	var inner := area.grow(-1.0)
	var label_room := _draw_label(radius, skin)
	if label_room > 0.0:
		inner = Rect2(inner.position + Vector2(label_room + radius, 0), Vector2(maxf(inner.size.x - label_room - radius, 0.0), inner.size.y))
	var share := clampf(value / max_value, 0.0, 1.0)
	var trail_share := clampf(_trail / max_value, 0.0, 1.0)
	var inner_radius := maxf(radius - 1.0, 0.0)
	if trail_share > share:
		_draw_box(Rect2(inner.position, Vector2(inner.size.x * trail_share, inner.size.y)), trail_color, inner_radius)
	if share > 0.0:
		_draw_box(Rect2(inner.position, Vector2(maxf(inner.size.x * share, minf(inner_radius * 2.0, inner.size.x)), inner.size.y)),
			current_fill_color(), inner_radius)


# A filled box with rounded corners, and an edge if [param edge] isn't clear.
func _draw_box(area: Rect2, colour: Color, radius: float, edge := Color(0, 0, 0, 0)) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_corner_radius_all(roundi(radius))
	box.anti_aliasing = true
	if edge.a > 0.0:
		box.set_border_width_all(1)
		box.border_color = edge
	draw_style_box(box, area)


# The meter art at the bar's height: track, trail, fill, ticks.
func _draw_art(skin: UISkin) -> void:
	var track_art := skin.meter_track
	var scale_by := size.y / track_art.get_height()
	var cap := skin.meter_cap * scale_by
	_draw_stretched(skin.scaled_art(track_art, scale_by), Rect2(Vector2.ZERO, size), cap, Color.WHITE)
	var start := skin.meter_fill_left * scale_by
	start += _draw_label(start, skin)
	var room := maxf(size.x - start - skin.meter_fill_right * scale_by, 0.0)
	var fill_art: Texture2D = fill_texture if fill_texture else skin.meter_fill
	if fill_art:
		var art := skin.scaled_art(fill_art, size.y / fill_art.get_height())
		var trail_width := room * _trail / max_value
		var width := room * value / max_value
		if trail_width > width:
			# The fill art brightened and paler: what was just lost reads lighter than what's left, never darker.
			_draw_fill(art, start, trail_width, cap, Color(1.7, 1.6, 1.5, trail_color.a))
		if width > 0.0:
			var low := low_share > 0.0 and value <= max_value * low_share
			_draw_fill(art, start, width, cap, Color.WHITE.lerp(low_color, 0.5) if low else Color.WHITE)
	var share := value / max_value
	for threshold in thresholds:
		if threshold <= share or threshold >= 1.0:
			continue
		var x := start + room * threshold
		if skin.meter_tick:
			var side := size.y
			draw_texture_rect(skin.scaled_art(skin.meter_tick, side / skin.meter_tick.get_height()), Rect2(x - side / 2.0, 0, side, side), false)
		else:
			draw_line(Vector2(x, size.y * 0.2), Vector2(x, size.y * 0.8), Color(1, 1, 1, 0.6), 1.0)


# The icon and label at [param x], centred on the bar's height; the room they take (the fill starts after it), 0 with neither.
func _draw_label(x: float, skin: UISkin) -> float:
	if label == "" and label_icon == null:
		return 0.0
	var at := x + size.y * 0.15
	if label_icon:
		var side := size.y * 0.55
		draw_texture_rect(label_icon, Rect2(at, (size.y - side) / 2.0, side, side), false)
		at += side + size.y * 0.15
	if label != "":
		var font: Font = skin.heading_font if skin.heading_font else get_theme_default_font()
		var font_size := maxi(roundi(size.y * 0.46), 8)
		var baseline := (size.y + font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
		draw_string(font, Vector2(at, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, skin.text_color)
		at += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return at + size.y * 0.3 - x


# The fill from the track's start, [param width] wide: stretched with its caps kept, or, shorter than its two caps, cut from its
# left end whole.
func _draw_fill(art: Texture2D, start: float, width: float, cap: float, tint: Color) -> void:
	if width >= cap * 2.0:
		_draw_stretched(art, Rect2(start, 0, width, size.y), cap, tint)
	else:
		draw_texture_rect_region(art, Rect2(start, 0, width, size.y), Rect2(0, 0, width, art.get_height()), tint)


# Art drawn into [param area], its left and right [param cap] kept and the middle stretched.
func _draw_stretched(art: Texture2D, area: Rect2, cap: float, tint: Color) -> void:
	var w := float(art.get_width())
	var h := float(art.get_height())
	cap = minf(cap, area.size.x / 2.0)
	draw_texture_rect_region(art, Rect2(area.position, Vector2(cap, area.size.y)), Rect2(0, 0, cap, h), tint)
	draw_texture_rect_region(art, Rect2(area.position + Vector2(cap, 0), Vector2(area.size.x - cap * 2.0, area.size.y)), Rect2(cap, 0, w - cap * 2.0, h), tint)
	draw_texture_rect_region(art, Rect2(area.end.x - cap, area.position.y, cap, area.size.y), Rect2(w - cap, 0, cap, h), tint)


func _update_readout() -> void:
	if _readout:
		_readout.text = "%d / %d" % [roundi(value), roundi(max_value)]
