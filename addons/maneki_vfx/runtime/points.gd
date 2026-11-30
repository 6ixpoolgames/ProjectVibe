extends RefCounted

const Motion := preload("motion.gd")

const SCREEN_TYPES := ["screen_flash", "screen"]


static func collect(raw: Dictionary, ctx: Dictionary) -> void:
	ctx["points"] = {}
	var pts = raw.get("points")
	if pts is Dictionary:
		for name in pts:
			ctx.points[str(name)] = true


static func is_point(x, ctx: Dictionary) -> bool:
	return x is String and ctx.get("points", {}).has(x)


static func check_points(x, p: String, ctx: Dictionary):
	if not (x is Dictionary):
		ctx.errors.append("%s: expected {name: position}, such as {\"from\": [0, 1, 0], \"to\": [6, 1, 0]}" % p)
		return null
	var n := 2 if ctx.space == "2d" else 3
	var out := {}
	var anchors: Dictionary = ctx.get("anchor_map", {})
	var tracks: Dictionary = ctx.get("motion", {}).get("tracks", {})
	for name in x:
		var np := "%s.%s" % [p, name]
		if str(name).begins_with("_") or name == "comment":
			continue
		if not _ident(str(name)):
			ctx.errors.append("%s: \"%s\" is not a valid point name: use lowercase letters, digits and _, starting with a letter" % [np, name])
			continue
		if anchors.has(name) or tracks.has(name):
			ctx.errors.append("%s: \"%s\" is also an anchor or a track of the motion: a name means one thing. Rename the point" % [np, name])
			continue
		var v = x[name]
		if not (v is Array) or v.size() != n or not v.all(func(e): return e is float or e is int):
			ctx.errors.append("%s: expected %s, got %s. A point is a constant; the game moves it with set_point" % [np, "[x, y] in pixels" if n == 2 else "[x, y, z] in meters", JSON.stringify(v)])
			continue
		out[name] = v
	return out


static func check_ref(x, p: String, ctx: Dictionary):
	if is_point(x, ctx):
		return x
	return Motion.check_anchor_ref(x, p, ctx)


static func check_span(span, p: String, ctx: Dictionary):
	if span == null:
		return null
	for k in ["from", "to"]:
		if not span.has(k):
			ctx.errors.append("%s.%s: required: a point name (or an anchor name)" % [p, k])
			return null
	return span


static func check_spec(spec: Dictionary, raw: Dictionary, ctx: Dictionary) -> void:
	var declared: Dictionary = spec.get("points", {})
	var used := {}
	var layers = spec.get("layers")
	if not (layers is Array):
		return
	var raw_layers = raw.get("layers", [])
	for l in layers:
		var i: int = l.get("_index", 0)
		var rl: Dictionary = raw_layers[i] if raw_layers is Array and i < raw_layers.size() and raw_layers[i] is Dictionary else {}
		var lp := "layers[%d]" % i
		for k in ["from", "to", "follow"]:
			if l.get(k) is String and declared.has(l[k]):
				used[l[k]] = true
		var span = l.get("span")
		if not (span is Dictionary):
			continue
		for k in ["from", "to"]:
			if span.get(k) is String and declared.has(span[k]):
				used[span[k]] = true
		if l["type"] in SCREEN_TYPES:
			ctx.errors.append("%s.span: a %s covers the screen; it has no place on a segment. Remove span" % [lp, l["type"]])
		if rl.has("follow"):
			ctx.errors.append("%s.span: the layer already rides on follow: give it span or follow, not both" % lp)
		if l.get("parent", "") != "":
			ctx.errors.append("%s.span: a child burst takes its parent's place; put the span on the parent" % lp)
		if l["type"] == "burst" and l.get("emit_shape") == "anchor":
			ctx.errors.append("%s.span: a burst born on an anchor takes its births from the anchor; remove span" % lp)
		if span.get("stretch", false) and l["type"] in ["sprite", "distortion"] and l.get("billboard", true) and ctx.space == "3d":
			ctx.warnings.append("%s.span.stretch: a billboard faces the camera, so stretching it lengthens it across the screen, not along the segment. Set \"billboard\": false (and \"plane\") to lay it along, or leave stretch out" % lp)
	var named: Dictionary = spec.get("anchors", {})
	if not named.is_empty() and not ctx.get("has_motion", false):
		ctx.warnings.append("anchors: the effect has no motion file, so %s sit at its origin (the render shows them there) until a game binds them. Anchors are for effects that ride an animated model. For places a game aims (a beam's ends, a target), declare points instead: \"points\": {%s} gives the render a position, and the game moves them with set_point or bind_point" % [
			", ".join(named.keys().map(func(n): return "\"%s\"" % n)), ", ".join(named.keys().map(func(n): return "\"%s\": [x, y, z]" % n)) if ctx.space == "3d" else ", ".join(named.keys().map(func(n): return "\"%s\": [x, y]" % n)),
		])
	for name in declared:
		if not used.has(name):
			ctx.warnings.append("points.%s: no layer uses it. Name it in a beam's from or to, a layer's follow, or a span" % name)


static func _ident(s: String) -> bool:
	if s == "" or s.length() > 32:
		return false
	var first := s.unicode_at(0)
	if first < 97 or first > 122:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true
