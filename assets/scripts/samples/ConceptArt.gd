# Written by Claude (claude-opus-5-5), 2026-11-30: art for the concept mockup (ui_concept_sample), drawn in code so the sample needs
# no image files: ornate gold frames, tab frames, parchment, round skill-node icons, a padlock, rank diamonds. Every texture is made
# once and kept. A test bed: what it does for convenience isn't a rule of the base.
class_name ConceptArt
extends RefCounted

## The palette, read off the concept images.
const NAVY := Color(0.035, 0.055, 0.09)
const PANEL := Color(0.05, 0.075, 0.115, 0.96)
const GOLD := Color(0.86, 0.68, 0.36)
const GOLD_BRIGHT := Color(1.0, 0.84, 0.5)
const GOLD_DARK := Color(0.42, 0.31, 0.15)
const TEAL := Color(0.3, 0.8, 0.85)
const TEXT := Color(0.93, 0.89, 0.8)
const MUTED := Color(0.66, 0.62, 0.55)
const INK := Color(0.23, 0.16, 0.1)
const PARCHMENT := Color(0.86, 0.78, 0.6)
const BONUS := Color(0.45, 0.85, 0.4)

## Where the owner's generated art is, one PNG per piece (cut from sheets by tools/ui/slice_sheet.gd).
const PAINTED := "res://assets/ui/art/fantasy/"

static var _cache := {}


## A piece of the generated art by name ("icon_sword", "compass"), or null when it isn't there, so callers fall back to drawn art.
## Kept once loaded: a texture loaded inside a _draw and dropped at its end is freed before it's drawn (a white box).
static func painted(piece: String) -> Texture2D:
	var key := StringName("painted_" + piece)
	if not _cache.has(key):
		var path := PAINTED + piece + ".png"
		_cache[key] = load(path) if piece != "" and ResourceLoader.exists(path) else null
	return _cache[key]


## A dark panel with a double gold line, corner brackets and small teal gems: a nine-slice, 20 px corners.
static func ornate_frame() -> ImageTexture:
	return _cached(&"ornate", func() -> ImageTexture:
		var size := 72
		var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
		image.fill(PANEL)
		_rect(image, 2, 2, size - 5, size - 5, GOLD_DARK, 1)
		_rect(image, 4, 4, size - 9, size - 9, GOLD, 2)
		_rect(image, 9, 9, size - 19, size - 19, Color(GOLD, 0.45), 1)
		for corner in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			var x := 3 if corner.x == 0 else size - 4
			var y := 3 if corner.y == 0 else size - 4
			var dx := 1 if corner.x == 0 else -1
			var dy := 1 if corner.y == 0 else -1
			for t in 14:
				for w in 3:
					_put(image, x + dx * t, y + dy * w, GOLD_BRIGHT)
					_put(image, x + dx * w, y + dy * t, GOLD_BRIGHT)
			_diamond(image, Vector2(x + dx * 7.5, y + dy * 7.5), 2.6, TEAL)
		return ImageTexture.create_from_image(image))


## A tab: dark slate with a gold edge, or (selected) a warm gold gradient with a bright edge.
static func tab_frame(selected: bool, hover := false) -> ImageTexture:
	return _cached(StringName("tab_%s_%s" % [selected, hover]), func() -> ImageTexture:
		var w := 64
		var h := 40
		var image := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			var t := float(y) / h
			var fill := Color(0.55, 0.38, 0.14).lerp(Color(0.28, 0.17, 0.06), t) if selected else \
				Color(0.12, 0.15, 0.2).lerp(Color(0.06, 0.08, 0.11), t)
			if hover and not selected:
				fill = fill.lightened(0.12)
			for x in w:
				image.set_pixel(x, y, fill)
		var edge := GOLD_BRIGHT if selected else GOLD_DARK.lerp(GOLD, 0.5)
		_rect(image, 0, 0, w - 1, h - 1, edge, 2)
		_rect(image, 4, 4, w - 9, h - 9, Color(edge, 0.35), 1)
		return ImageTexture.create_from_image(image))


## Old paper: warm noise, darker towards the edges. A nine-slice with 24 px margins, or a full page at [param size].
static func parchment(size := Vector2i(128, 128)) -> ImageTexture:
	return _cached(StringName("parchment_%d_%d" % [size.x, size.y]), func() -> ImageTexture:
		var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
		var noise := FastNoiseLite.new()
		noise.seed = 7
		noise.frequency = 0.035
		var fine := FastNoiseLite.new()
		fine.seed = 11
		fine.frequency = 0.4
		for y in size.y:
			for x in size.x:
				var edge := minf(minf(x, size.x - 1 - x), minf(y, size.y - 1 - y)) / 22.0
				var shade := 0.85 + noise.get_noise_2d(x, y) * 0.12 + fine.get_noise_2d(x, y) * 0.04
				shade *= lerpf(0.72, 1.0, clampf(edge, 0.0, 1.0))
				image.set_pixel(x, y, Color(PARCHMENT.r * shade, PARCHMENT.g * shade, PARCHMENT.b * shade))
		return ImageTexture.create_from_image(image))


## A white glyph for a skill node: [param kind] is sword, shield, flame, leaf, gem, arrow, eye, spiral or star.
static func glyph(kind: String, color := Color.WHITE) -> ImageTexture:
	return _cached(StringName("glyph_%s_%s" % [kind, color.to_html()]), func() -> ImageTexture:
		var s := 48
		var image := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
		var c := Vector2(s, s) / 2.0
		match kind:
			"sword":
				_line(image, Vector2(12, 36), Vector2(36, 12), color, 3.0)
				_line(image, Vector2(14, 28), Vector2(20, 34), color, 2.5)
				_line(image, Vector2(9, 39), Vector2(14, 34), color, 3.5)
			"shield":
				for y in range(10, 40):
					var half := 13.0 if y < 26 else 13.0 * (1.0 - (y - 26) / 14.0)
					for x in range(int(c.x - half), int(c.x + half)):
						image.set_pixel(x, y, color if absf(x - c.x) > half - 3 or y < 13 else Color(color, 0.25))
			"flame":
				for y in s:
					for x in s:
						var p := Vector2(x, y)
						var r := 13.0 * (1.0 - absf(y - 30.0) / 22.0)
						if y > 8 and y < 42 and p.distance_to(Vector2(c.x + sin(y * 0.25) * 3.0, y)) < r:
							image.set_pixel(x, y, color)
			"leaf":
				for y in s:
					for x in s:
						var u := Vector2(x - c.x, y - c.y).rotated(PI / 4.0)
						if (u.x * u.x) / 200.0 + (u.y * u.y) / 40.0 < 1.0:
							image.set_pixel(x, y, color)
				_line(image, Vector2(14, 34), Vector2(34, 14), Color(0, 0, 0, 0.5), 1.5)
			"gem":
				_diamond(image, c, 15.0, color)
				_diamond(image, c, 7.0, Color(1, 1, 1, 0.6))
			"arrow":
				_line(image, Vector2(10, 38), Vector2(36, 12), color, 2.5)
				for t in 8:
					_line(image, Vector2(36, 12), Vector2(36 - t, 22 - t * 0.2), color, 1.5)
					_line(image, Vector2(36, 12), Vector2(26 - t * 0.2, 12 + t), color, 1.5)
			"eye":
				for y in s:
					for x in s:
						var p := Vector2(x, y) - c
						if absf(p.y) < 11.0 * (1.0 - absf(p.x) / 18.0) and absf(p.x) < 18.0:
							image.set_pixel(x, y, color if p.length() > 6.0 else Color(0, 0, 0, 0))
			"spiral":
				for i in 220:
					var a := i * 0.09
					var p := c + Vector2(cos(a), sin(a)) * (2.0 + i * 0.07)
					_disc(image, p, 1.6, color)
			_:
				for i in 5:
					_line(image, c, c + Vector2.UP.rotated(i * TAU / 5.0) * 16.0, color, 3.0)
		return ImageTexture.create_from_image(image))


## A padlock, for locked skills.
static func padlock() -> ImageTexture:
	return _cached(&"padlock", func() -> ImageTexture:
		var s := 48
		var image := Image.create_empty(s, s, false, Image.FORMAT_RGBA8)
		var tone := Color(0.62, 0.64, 0.68)
		for a in range(0, 181, 3):
			var angle := deg_to_rad(180.0 + a)
			_disc(image, Vector2(24, 22) + Vector2(cos(angle), sin(angle)) * 8.0, 1.6, tone)
		_line(image, Vector2(16, 22), Vector2(16, 26), tone, 1.6)
		_line(image, Vector2(32, 22), Vector2(32, 26), tone, 1.6)
		for y in range(25, 39):
			for x in range(13, 36):
				image.set_pixel(x, y, tone)
		_disc(image, Vector2(24, 31), 2.2, Color(0.1, 0.1, 0.12))
		return ImageTexture.create_from_image(image))


## A rank diamond, filled gold or empty.
static func rank_diamond(filled: bool) -> ImageTexture:
	return _cached(StringName("rank_%s" % filled), func() -> ImageTexture:
		var image := Image.create_empty(24, 24, false, Image.FORMAT_RGBA8)
		_diamond(image, Vector2(12, 12), 10.0, GOLD if filled else Color(0.35, 0.33, 0.3))
		_diamond(image, Vector2(12, 12), 7.0, GOLD_BRIGHT if filled else NAVY)
		return ImageTexture.create_from_image(image))


## A round reward icon: a coloured disc with a glyph.
static func reward_icon(color: Color, kind: String) -> ImageTexture:
	return _cached(StringName("reward_%s_%s" % [kind, color.to_html()]), func() -> ImageTexture:
		var image := glyph(kind, color).get_image().duplicate() as Image
		return ImageTexture.create_from_image(image))


static func _cached(key: StringName, make: Callable) -> ImageTexture:
	if not _cache.has(key):
		_cache[key] = make.call()
	return _cache[key]


static func _put(image: Image, x: int, y: int, color: Color) -> void:
	if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height():
		image.set_pixel(x, y, color)


static func _rect(image: Image, x: int, y: int, w: int, h: int, color: Color, width: int) -> void:
	for i in width:
		for t in range(w + 1):
			_put(image, x + t, y + i, color)
			_put(image, x + t, y + h - i, color)
		for t in range(h + 1):
			_put(image, x + i, y + t, color)
			_put(image, x + w - i, y + t, color)


static func _diamond(image: Image, centre: Vector2, radius: float, color: Color) -> void:
	for y in range(int(centre.y - radius), int(centre.y + radius) + 1):
		for x in range(int(centre.x - radius), int(centre.x + radius) + 1):
			if absf(x + 0.5 - centre.x) + absf(y + 0.5 - centre.y) <= radius:
				_put(image, x, y, color)


static func _disc(image: Image, centre: Vector2, radius: float, color: Color) -> void:
	for y in range(int(centre.y - radius), int(centre.y + radius) + 1):
		for x in range(int(centre.x - radius), int(centre.x + radius) + 1):
			if Vector2(x + 0.5, y + 0.5).distance_to(centre) <= radius:
				_put(image, x, y, color)


static func _line(image: Image, from: Vector2, to: Vector2, color: Color, width: float) -> void:
	var steps := int(from.distance_to(to) * 2.0) + 1
	for i in steps + 1:
		_disc(image, from.lerp(to, float(i) / steps), width / 2.0, color)
