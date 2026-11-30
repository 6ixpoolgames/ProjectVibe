# Written by Claude (claude-opus-5-5), 2026-11-30: the concept mockup's parchment map, drawn in code: a coastline, hatched sea,
# mountains, forests, a river, a castle, a dotted route, quest markers, waypoint pins and a compass. Zooms (slider or wheel) and pans
# (drag). A test bed for the look, not a map system.
class_name ConceptMap
extends Control

## How far in it's zoomed: 1 fits the frame.
var zoom := 1.0:
	set(value):
		zoom = clampf(value, 1.0, 3.0)
		_offset = _offset.clamp(-size * (zoom - 1.0), Vector2.ZERO)
		queue_redraw()
		zoom_changed.emit(zoom)

signal zoom_changed(zoom: float)

var _offset := Vector2.ZERO
var _dragging := false
var _coast := PackedVector2Array()
var _river := PackedVector2Array()
var _route := PackedVector2Array()
var _mountains: Array[Vector2] = []
var _trees: Array[Vector2] = []


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	var noise := FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 1.6
	# The coast: a wobbly loop, in shares of the map (0 to 1).
	for i in 96:
		var a := TAU * i / 96.0
		var r := 0.36 + noise.get_noise_1d(i * 0.2) * 0.06
		_coast.append(Vector2(0.5, 0.52) + Vector2(cos(a) * 1.15, sin(a)) * r)
	for i in 14:
		var t := i / 13.0
		_river.append(Vector2(lerpf(0.28, 0.62, t), lerpf(0.3, 0.82, t)) + Vector2(sin(t * 9.0) * 0.03, 0))
	_route = PackedVector2Array([Vector2(0.4, 0.56), Vector2(0.5, 0.5), Vector2(0.6, 0.48), Vector2(0.66, 0.42), Vector2(0.74, 0.3)])
	var random := RandomNumberGenerator.new()
	random.seed = 9
	for i in 26:
		_mountains.append(Vector2(random.randf_range(0.2, 0.85), random.randf_range(0.16, 0.36)))
	for i in 70:
		var spot := Vector2(random.randf_range(0.3, 0.8), random.randf_range(0.3, 0.55))
		if spot.distance_to(Vector2(0.64, 0.62)) > 0.12:
			_trees.append(spot)


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP and button.pressed:
			zoom *= 1.1
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN and button.pressed:
			zoom /= 1.1
		elif button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_offset = (_offset + (event as InputEventMouseMotion).relative).clamp(-size * (zoom - 1.0), Vector2.ZERO)
		queue_redraw()


# A share of the map (0 to 1) to pixels, zoomed and panned.
func _at(share: Vector2) -> Vector2:
	return _offset + share * size * zoom


func _draw() -> void:
	draw_texture_rect(ConceptArt.parchment(Vector2i(256, 192)), Rect2(Vector2.ZERO, size), false)
	var ink := ConceptArt.INK
	var faint := Color(ink, 0.35)
	var coast := PackedVector2Array()
	for point in _coast:
		coast.append(_at(point))
	# Sea hatching: short strokes just outside the coast.
	for i in range(0, _coast.size(), 2):
		var point := _coast[i]
		var outward := (point - Vector2(0.5, 0.52)).normalized()
		for k in 3:
			var start := _at(point + outward * (0.015 + k * 0.012))
			draw_line(start, start + Vector2(10, 0) * zoom, faint, 1.0)
	draw_colored_polygon(coast, Color(0.9, 0.83, 0.66, 0.45))
	draw_polyline(coast + PackedVector2Array([coast[0]]), ink, 2.0, true)
	for spot in _mountains:
		var base := _at(spot)
		var h := 26.0 * zoom
		var peak := base + Vector2(0, -h)
		draw_colored_polygon(PackedVector2Array([base + Vector2(-h * 0.6, 0), peak, base + Vector2(h * 0.6, 0)]), Color(0.78, 0.7, 0.52))
		draw_polyline(PackedVector2Array([base + Vector2(-h * 0.6, 0), peak, base + Vector2(h * 0.6, 0)]), ink, 1.5, true)
		for k in 3:
			draw_line(peak + Vector2(2 + k * 3, 4 + k * 5) * zoom, peak + Vector2(-2 + k * 3, 10 + k * 5) * zoom, faint, 1.0)
	for spot in _trees:
		var p := _at(spot)
		var r := 5.0 * zoom
		draw_colored_polygon(PackedVector2Array([p + Vector2(-r, r), p + Vector2(0, -r * 1.6), p + Vector2(r, r)]), Color(0.32, 0.34, 0.24))
	var river := PackedVector2Array()
	for point in _river:
		river.append(_at(point))
	draw_polyline(river, Color(0.36, 0.42, 0.5), 2.5 * zoom, true)
	_draw_castle(_at(Vector2(0.62, 0.64)), zoom)
	for i in _route.size() - 1:
		var from := _at(_route[i])
		var to := _at(_route[i + 1])
		var steps := int(from.distance_to(to) / (9.0 * zoom))
		for s in steps:
			draw_circle(from.lerp(to, float(s) / steps), 2.2 * zoom, ConceptArt.GOLD)
	for marker in [Vector2(0.47, 0.36), Vector2(0.66, 0.42), Vector2(0.44, 0.83)]:
		_draw_marker(_at(marker))
	for pin in [Vector2(0.4, 0.55), Vector2(0.79, 0.25)]:
		_draw_pin(_at(pin))
	_draw_compass(Vector2(size.x - 70, size.y - 80))


func _draw_castle(at: Vector2, scale_by: float) -> void:
	var ink := ConceptArt.INK
	var w := 46.0 * scale_by
	var h := 30.0 * scale_by
	draw_rect(Rect2(at - Vector2(w / 2, h), Vector2(w, h)), Color(0.8, 0.72, 0.54))
	draw_rect(Rect2(at - Vector2(w / 2, h), Vector2(w, h)), ink, false, 1.5)
	for k in 3:
		var tower := at + Vector2(-w / 2 + k * w / 2, -h)
		draw_rect(Rect2(tower - Vector2(6, 18) * scale_by, Vector2(12, 18) * scale_by), Color(0.8, 0.72, 0.54))
		draw_rect(Rect2(tower - Vector2(6, 18) * scale_by, Vector2(12, 18) * scale_by), ink, false, 1.5)
		draw_colored_polygon(PackedVector2Array([tower + Vector2(-8, -18) * scale_by, tower + Vector2(0, -32) * scale_by, tower + Vector2(8, -18) * scale_by]), ink)


func _draw_marker(at: Vector2) -> void:
	var art := ConceptArt.painted("map_marker_lit")
	if art:
		draw_texture_rect(art, Rect2(at - Vector2(17, 20), Vector2(34, 40)), false)
		return
	draw_circle(at, 16.0, Color(ConceptArt.GOLD_BRIGHT, 0.18))
	var r := 11.0
	var diamond := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
	draw_colored_polygon(diamond, ConceptArt.GOLD)
	draw_polyline(diamond + PackedVector2Array([diamond[0]]), ConceptArt.INK, 1.5, true)
	draw_colored_polygon(PackedVector2Array([at + Vector2(0, -5), at + Vector2(5, 0), at + Vector2(0, 5), at + Vector2(-5, 0)]), ConceptArt.GOLD_BRIGHT)


func _draw_pin(at: Vector2) -> void:
	var art := ConceptArt.painted("map_pin_lit")
	if art:
		draw_texture_rect(art, Rect2(at - Vector2(13, 40), Vector2(26, 40)), false)
		return
	var blue := Color(0.3, 0.6, 1.0)
	draw_circle(at + Vector2(0, -18), 16.0, Color(blue, 0.2))
	draw_colored_polygon(PackedVector2Array([at + Vector2(-8, -18), at, at + Vector2(8, -18)]), blue)
	draw_circle(at + Vector2(0, -20), 9.0, blue)
	draw_circle(at + Vector2(0, -20), 4.0, Color(0.85, 0.95, 1.0))


func _draw_compass(at: Vector2) -> void:
	var art := ConceptArt.painted("compass")
	if art:
		draw_texture_rect(art, Rect2(at - Vector2(60, 68), Vector2(120, 133)), false)
		return
	var ink := ConceptArt.INK
	draw_arc(at, 34.0, 0.0, TAU, 48, ink, 1.5, true)
	draw_arc(at, 28.0, 0.0, TAU, 48, Color(ink, 0.5), 1.0, true)
	for i in 8:
		var length := 44.0 if i % 2 == 0 else 26.0
		var dir := Vector2.UP.rotated(i * TAU / 8.0)
		var side := dir.orthogonal() * (6.0 if i % 2 == 0 else 4.0)
		draw_colored_polygon(PackedVector2Array([at + side, at + dir * length, at - side]), Color(0.55, 0.38, 0.22) if i % 2 == 0 else Color(0.7, 0.55, 0.35))
	var font := get_theme_default_font()
	for letter in [["N", Vector2(0, -52)], ["E", Vector2(52, 6)], ["S", Vector2(0, 64)], ["W", Vector2(-58, 6)]]:
		draw_string(font, at + letter[1] - Vector2(6, 0), letter[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ink)
