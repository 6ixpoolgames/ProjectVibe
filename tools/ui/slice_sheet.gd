# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
# Cuts a sheet of UI art drawn on a white background (what image generators give) into one transparent PNG per piece.
#   bash tools/godot_run.sh --headless --path . --script res://tools/ui/slice_sheet.gd -- <sheet> <output folder> <name prefix> [reach]
# reach (default 40): how far from the background, in pixels, pale pixels fade. Wide glows need more (120); pale art such as
# parchment wants it short, so its middle stays solid.
# The background is every large patch of near-white, inside pieces too (the hole of a ring, the middle of a frame), so small white
# highlights stay. Near the background, pale pixels turn partly see-through by how pale they are ("colour to alpha" from white), so
# glows and soft edges fade out instead of keeping a white fringe. Pieces are what's left, each cropped with a little room; it prints
# each one's file and its box on the sheet, to name them by. Pieces joined by a glow are split at their solid cores, each faint
# pixel going to the nearest.
extends SceneTree

## A near-white patch at least this big (pixels) is background.
const BACKGROUND_PATCH := 400
## How far from the background (pixels) pale pixels may fade, unless the command line gives another.
const FADE_REACH := 40
## Pieces smaller than this (pixels) are dropped as specks.
const SMALLEST_PIECE := 300
## Room left around each piece when cropped.
const PAD := 3


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: -- <sheet> <output folder> <name prefix>")
		quit(1)
		return
	var image := Image.load_from_file(args[0])
	if image == null:
		push_error("can't load %s" % args[0])
		quit(1)
		return
	image.convert(Image.FORMAT_RGBA8)
	var reach := int(args[3]) if args.size() > 3 else FADE_REACH
	var w := image.get_width()
	var h := image.get_height()
	var data := image.get_data()
	# 1. Near-white pixels, then the large patches of them: the background.
	var white := PackedByteArray()
	white.resize(w * h)
	for i in w * h:
		var r := data[i * 4]
		var g := data[i * 4 + 1]
		var b := data[i * 4 + 2]
		white[i] = 1 if mini(r, mini(g, b)) >= 232 and maxi(r, maxi(g, b)) - mini(r, mini(g, b)) < 24 else 0
	var background := PackedByteArray()
	background.resize(w * h)
	var seen := PackedByteArray()
	seen.resize(w * h)
	for start in w * h:
		if white[start] == 0 or seen[start] == 1:
			continue
		var patch := _flood(white, seen, start, w, h)
		if patch.size() >= BACKGROUND_PATCH:
			for i in patch:
				background[i] = 1
	# 2. Distance to the background, up to the reach (breadth first from every background pixel).
	var distance := PackedInt32Array()
	distance.resize(w * h)
	distance.fill(reach + 1)
	var frontier := PackedInt32Array()
	for i in w * h:
		if background[i] == 1:
			distance[i] = 0
			frontier.append(i)
	var step := 0
	while not frontier.is_empty() and step < reach:
		step += 1
		var next := PackedInt32Array()
		for i in frontier:
			var x := i % w
			var y := i / w
			for n in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
				if n >= 0 and distance[n] > step:
					distance[n] = step
					next.append(n)
		frontier = next
	# 3. Alpha: background clear; pale pixels near it partly clear, by colour to alpha from white.
	for i in w * h:
		if background[i] == 1:
			data[i * 4 + 3] = 0
			continue
		if distance[i] > reach:
			continue
		var c := Color8(data[i * 4], data[i * 4 + 1], data[i * 4 + 2])
		var pale := smoothstep(0.47, 0.8, minf(c.r, minf(c.g, c.b)))
		var weight := pale * (1.0 - float(distance[i]) / (reach + 1))
		if weight <= 0.0:
			continue
		var alpha := maxf(1.0 - c.r, maxf(1.0 - c.g, 1.0 - c.b))
		var keyed := Color.WHITE
		if alpha > 0.001:
			keyed = Color((c.r - (1.0 - alpha)) / alpha, (c.g - (1.0 - alpha)) / alpha, (c.b - (1.0 - alpha)) / alpha)
		var out := c.lerp(keyed, weight)
		data[i * 4] = roundi(clampf(out.r, 0, 1) * 255)
		data[i * 4 + 1] = roundi(clampf(out.g, 0, 1) * 255)
		data[i * 4 + 2] = roundi(clampf(out.b, 0, 1) * 255)
		data[i * 4 + 3] = roundi(lerpf(1.0, alpha, weight) * 255)
	var keyed_image := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	# 4. The pieces: their solid cores (faint glows can join neighbours), then every faint pixel given to the nearest core.
	var label := PackedInt32Array()
	label.resize(w * h)
	label.fill(-1)
	var core := PackedByteArray()
	core.resize(w * h)
	for i in w * h:
		core[i] = 1 if data[i * 4 + 3] > 128 else 0
	seen.fill(0)
	var pieces := 0
	frontier = PackedInt32Array()
	for start in w * h:
		if core[start] == 0 or seen[start] == 1:
			continue
		var found := _flood(core, seen, start, w, h)
		if found.size() < SMALLEST_PIECE:
			continue
		for i in found:
			label[i] = pieces
			frontier.append(i)
		pieces += 1
	while not frontier.is_empty():
		var next := PackedInt32Array()
		for i in frontier:
			var x := i % w
			var y := i / w
			for n in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
				if n >= 0 and label[n] == -1 and data[n * 4 + 3] > 3:
					label[n] = label[i]
					next.append(n)
		frontier = next
	var boxes: Array[Rect2i] = []
	boxes.resize(pieces)
	var first := []
	first.resize(pieces)
	first.fill(true)
	for i in w * h:
		var p := label[i]
		if p < 0:
			continue
		var at := Vector2i(i % w, i / w)
		if first[p]:
			boxes[p] = Rect2i(at, Vector2i.ONE)
			first[p] = false
		else:
			boxes[p] = boxes[p].expand(at).expand(at + Vector2i.ONE)
	DirAccess.make_dir_recursive_absolute(args[1])
	var count := 0
	for p in pieces:
		var box := boxes[p].grow(PAD).intersection(Rect2i(0, 0, w, h))
		var out := Image.create_empty(box.size.x, box.size.y, false, Image.FORMAT_RGBA8)
		for y in box.size.y:
			for x in box.size.x:
				var i := (box.position.y + y) * w + box.position.x + x
				if label[i] == p:
					out.set_pixel(x, y, keyed_image.get_pixel(box.position.x + x, box.position.y + y))
		var path := "%s/%s_%02d.png" % [args[1], args[2], count]
		out.save_png(path)
		print("%s  x %d-%d  y %d-%d  (%d x %d)" % [path.get_file(), box.position.x, box.end.x, box.position.y, box.end.y, box.size.x, box.size.y])
		count += 1
	print("%d pieces" % count)
	quit()


# The pixels connected to start (four ways) that are set in mask, marked in seen.
func _flood(mask: PackedByteArray, seen: PackedByteArray, start: int, w: int, h: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var stack := PackedInt32Array([start])
	seen[start] = 1
	while not stack.is_empty():
		var i := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		out.append(i)
		var x := i % w
		var y := i / w
		for n in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
			if n >= 0 and mask[n] == 1 and seen[n] == 0:
				seen[n] = 1
				stack.append(n)
	return out
