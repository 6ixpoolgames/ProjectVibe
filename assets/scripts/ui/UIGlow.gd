# Written by Claude (claude-opus-5-5), 2026-12-03. History: ui/CHANGELOG.md.
## Bakes a soft glow (bloom) around a piece of UI art: its bright parts light the space around them in their own colours, the way a
## neon tube or a lit edge would. [UISkin] uses it for its glow dials; the result is a bigger image with the art in the middle.
## [codeblock]
## var lit := UIGlow.bake(frame, 8.0, 1.2, 0.35, Color(1, 1, 1, 0))
## box.texture = lit.texture  # lit.pad pixels bigger on every side
## [/codeblock]
class_name UIGlow
extends RefCounted

## The glowing image.
var texture: Texture2D
## How many pixels the image grew by on each side; a nine-slice keeps its art in place by expanding by this much.
var pad := 0


## How far past a piece its glow of [param size] pixels reaches: a scroll area holding glowing pieces leaves this much room.
static func reach(size: float) -> int:
	return ceili(size * 2.5) + 2 if size > 0.0 else 0


## [param art] with a glow of [param size] pixels (as drawn) at [param strength] (1: about as bright as the art), from the parts
## brighter than [param threshold] (0 to 1). [param tint]'s alpha says how far its colour replaces the art's own.
## [param from_outline]: the glow comes evenly from the art's outer edge, in the edge's own hue at full brightness, instead of
## from its bright parts (art whose bright spots are only its corners would otherwise glow only there); the threshold is unused.
static func bake(art: Texture2D, size: float, strength: float, threshold: float, tint: Color, from_outline := false) -> UIGlow:
	var result := UIGlow.new()
	var source := art.get_image().duplicate() as Image
	if source.is_compressed():
		source.decompress()
	source.convert(Image.FORMAT_RGBA8)
	# Room for the whole blur (two box passes reach about 2.4 times the size), so the halo fades out before the image ends.
	result.pad = reach(size)
	var w := source.get_width() + result.pad * 2
	var h := source.get_height() + result.pad * 2
	var canvas := Image.create(w, h, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), Vector2i(result.pad, result.pad))
	# The glow is worked out small (a few pixels of the image per pixel), then stretched back: blurred cheaply, and few pixels for
	# GDScript to touch, so a restyle stays quick.
	var step := maxf(1.0, size / 3.0)
	var sw := maxi(ceili(w / step), 4)
	var sh := maxi(ceili(h / step), 4)
	var small := canvas.duplicate() as Image
	small.resize(sw, sh, Image.INTERPOLATE_BILINEAR)
	var data := small.get_data()
	# What glows, premultiplied: each pixel's colour times how far its brightness is over the threshold.
	var glow := PackedFloat32Array()
	glow.resize(sw * sh * 4)
	var peak := 0.0
	for i in sw * sh:
		var r := data[i * 4] / 255.0
		var g := data[i * 4 + 1] / 255.0
		var b := data[i * 4 + 2] / 255.0
		var a := data[i * 4 + 3] / 255.0
		var lit := 0.0
		if from_outline:
			# The rim: how much more opaque this pixel is than its emptiest neighbour. Lifted to full brightness in its own hue, so a
			# dim edge glows as strongly as a bright corner.
			lit = clampf(a - _least_alpha(data, i % sw, i / sw, sw, sh), 0.0, 1.0)
			var top := maxf(r, maxf(g, b))
			if top > 0.001:
				r /= top
				g /= top
				b /= top
		else:
			lit = a * clampf((maxf(r, maxf(g, b)) - threshold) / maxf(1.0 - threshold, 0.001), 0.0, 1.0)
		glow[i * 4] = r * lit
		glow[i * 4 + 1] = g * lit
		glow[i * 4 + 2] = b * lit
		glow[i * 4 + 3] = lit
		peak = maxf(peak, lit)
	# Widened a pixel each way first: a hairline lights the air around it like a tube, not like a faint thread.
	glow = _widen(glow, sw, sh)
	# Two box blurs, each across then down, come close to a Gaussian.
	for pass_index in 2:
		glow = _box_blur(glow, sw, sh, 2, true)
		glow = _box_blur(glow, sw, sh, 2, false)
	# A thin line blurs out to almost nothing: brought back up so the glow's brightest point is as bright as what lit it, whether a
	# hairline or a broad band (up to 8 times).
	var blurred_peak := 0.0
	for i in sw * sh:
		blurred_peak = maxf(blurred_peak, glow[i * 4 + 3])
	var gain := clampf(peak / maxf(blurred_peak, 0.0001), 1.0, 12.0)
	var out := PackedByteArray()
	out.resize(sw * sh * 4)
	for i in sw * sh:
		var a := glow[i * 4 + 3]
		var colour := Color(tint.r, tint.g, tint.b)
		if a > 0.0001:
			colour = Color(glow[i * 4] / a, glow[i * 4 + 1] / a, glow[i * 4 + 2] / a).lerp(colour, tint.a)
		out[i * 4] = clampi(roundi(colour.r * 255.0), 0, 255)
		out[i * 4 + 1] = clampi(roundi(colour.g * 255.0), 0, 255)
		out[i * 4 + 2] = clampi(roundi(colour.b * 255.0), 0, 255)
		var alpha := clampi(roundi(minf(a * gain * strength, 1.0) * 255.0), 0, 255)
		out[i * 4 + 3] = alpha if alpha > 2 else 0
	var halo := Image.create_from_data(sw, sh, false, Image.FORMAT_RGBA8, out)
	# Bilinear, not cubic: cubic overshoots and leaves a faint wash out to the image's edge, which shows as a box.
	halo.resize(w, h, Image.INTERPOLATE_BILINEAR)
	halo.blend_rect(canvas, Rect2i(0, 0, w, h), Vector2i.ZERO)
	result.texture = ImageTexture.create_from_image(halo)
	return result


# The lowest alpha among a pixel's neighbours (3 by 3) in RGBA8 data; outside the image counts as empty.
static func _least_alpha(data: PackedByteArray, x: int, y: int, w: int, h: int) -> float:
	var least := 1.0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				return 0.0
			least = minf(least, data[(ny * w + nx) * 4 + 3] / 255.0)
	return least


# Each pixel takes its brightest neighbour (3 by 3), premultiplied RGBA floats.
static func _widen(src: PackedFloat32Array, w: int, h: int) -> PackedFloat32Array:
	var dst := src.duplicate()
	for y in h:
		for x in w:
			var best := y * w + x
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx := x + dx
					var ny := y + dy
					if nx >= 0 and ny >= 0 and nx < w and ny < h and src[(ny * w + nx) * 4 + 3] > src[best * 4 + 3]:
						best = ny * w + nx
			for c in 4:
				dst[(y * w + x) * 4 + c] = src[best * 4 + c]
	return dst


# One box blur of radius r along rows (across) or columns, over premultiplied RGBA floats.
static func _box_blur(src: PackedFloat32Array, w: int, h: int, r: int, across: bool) -> PackedFloat32Array:
	var dst := PackedFloat32Array()
	dst.resize(src.size())
	var lines := h if across else w
	var length := w if across else h
	var span := float(r * 2 + 1)
	for line in lines:
		for c in 4:
			var total := 0.0
			for k in range(-r, r + 1):
				total += src[_at(line, clampi(k, 0, length - 1), w, across) * 4 + c]
			for pos in length:
				dst[_at(line, pos, w, across) * 4 + c] = total / span
				total += src[_at(line, mini(pos + r + 1, length - 1), w, across) * 4 + c]
				total -= src[_at(line, maxi(pos - r, 0), w, across) * 4 + c]
	return dst


static func _at(line: int, pos: int, w: int, across: bool) -> int:
	return line * w + pos if across else pos * w + line
