extends RefCounted

const FORMAT := "maneki-motion/0"
const REPLAY_RATE := 60.0
const RING_FPS := 240.0
const MAX_KEEP := 8.0


static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "errors": ["%s: file not found" % path], "motion": {}}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {"ok": false, "errors": ["%s: not valid JSON (line %d: %s)" % [path, json.get_error_line() + 1, json.get_error_message()]], "motion": {}}
	return parse(json.data, path)


static func _num(x) -> bool:
	return x is float or x is int


static func parse(data, where: String = "motion") -> Dictionary:
	var errors := []
	var out := {"ok": false, "errors": errors, "motion": {}}
	if not (data is Dictionary):
		errors.append("%s: the top level must be an object" % where)
		return out
	var allowed := ["format", "model", "clip", "length", "rate", "start", "loop", "space", "dims", "tracks", "groups", "marks", "comment"]
	for k in data:
		if not (k in allowed) and not str(k).begins_with("_"):
			errors.append("%s: unknown field \"%s\". A motion file has %s" % [where, k, ", ".join(allowed.slice(0, allowed.size() - 1))])
	if data.get("format") != FORMAT:
		errors.append("%s: format: expected \"%s\", got %s" % [where, FORMAT, JSON.stringify(data.get("format"))])
	var m := {
		"model": str(data.get("model", "")), "clip": str(data.get("clip", "")), "space": str(data.get("space", "model_root")),
		"start": 0.0, "loop": false, "dims": 3, "length": 0.0, "rate": 60.0, "marks": {}, "tracks": {}, "groups": {},
	}
	for key in ["length", "rate"]:
		if not _num(data.get(key)) or float(data[key]) <= 0.0:
			errors.append("%s: %s: required, a number above 0 (seconds of clip for length, samples per second for rate)" % [where, key])
		else:
			m[key] = float(data[key])
	if data.has("start"):
		if _num(data["start"]) and float(data["start"]) >= 0.0:
			m["start"] = float(data["start"])
		else:
			errors.append("%s: start: the clip time of the first sample, a number at or above 0" % where)
	if data.has("loop"):
		if data["loop"] is bool:
			m["loop"] = data["loop"]
		else:
			errors.append("%s: loop: expected true or false" % where)
	if data.has("dims"):
		if data["dims"] in [2, 3, 2.0, 3.0]:
			m["dims"] = int(data["dims"])
		else:
			errors.append("%s: dims: 3 for a 3D model, 2 for a 2D scene" % where)
	if data.has("marks"):
		if data["marks"] is Dictionary:
			for name in data["marks"]:
				var v = data["marks"][name]
				if _num(v) or (v is Array and v.size() == 2 and _num(v[0]) and _num(v[1])):
					m["marks"][name] = v
				else:
					errors.append("%s: marks.%s: a clip time in seconds, or [from, to]" % [where, name])
		else:
			errors.append("%s: marks: expected {name: seconds}" % where)
	var tracks = data.get("tracks")
	if not (tracks is Dictionary) or tracks.is_empty():
		errors.append("%s: tracks: required, {name: {bone, offset, pos}} with at least one track" % where)
		return out
	var dims: int = m["dims"]
	var count := -1
	for name in tracks:
		var tp := "%s: tracks.%s" % [where, name]
		var t = tracks[name]
		if not (t is Dictionary):
			errors.append("%s: expected {bone, offset, pos}" % tp)
			continue
		for k in t:
			if not (k in ["bone", "offset", "pos", "rot", "comment"]) and not str(k).begins_with("_"):
				errors.append("%s: unknown field \"%s\". A track has bone, offset, pos and rot" % [tp, k])
		var track := {"bone": str(t.get("bone", "")), "offset": Vector3.ZERO, "pos": PackedVector3Array(), "rot": PackedFloat32Array()}
		if t.has("offset"):
			var o = t["offset"]
			if o is Array and o.size() in [2, 3] and o.all(func(e): return _num(e)):
				track["offset"] = Vector3(float(o[0]), float(o[1]), float(o[2]) if o.size() > 2 else 0.0)
			else:
				errors.append("%s.offset: expected [x, y, z] in the bone's frame" % tp)
		var pos = t.get("pos")
		if not (pos is Array) or pos.is_empty() or pos.size() % dims != 0:
			errors.append("%s.pos: expected a flat list of numbers, %d per sample" % [tp, dims])
			continue
		var pts := PackedVector3Array()
		pts.resize(pos.size() / dims)
		var bad := false
		for i in pts.size():
			var x = pos[i * dims]
			var y = pos[i * dims + 1]
			var z = pos[i * dims + 2] if dims == 3 else 0.0
			if not (_num(x) and _num(y) and _num(z)):
				bad = true
				break
			pts[i] = Vector3(float(x), float(y), float(z))
		if bad:
			errors.append("%s.pos: every entry must be a number" % tp)
			continue
		if count >= 0 and pts.size() != count:
			errors.append("%s.pos: %d samples, but the tracks before it have %d: every track is sampled at the same times" % [tp, pts.size(), count])
			continue
		count = pts.size()
		track["pos"] = pts
		if t.has("rot"):
			var r = t["rot"]
			if r is Array and r.size() == pts.size() * 4 and r.all(func(e): return _num(e)):
				track["rot"] = PackedFloat32Array(r)
			else:
				errors.append("%s.rot: expected a flat list of quaternions [x, y, z, w], one per sample (%d numbers)" % [tp, pts.size() * 4])
		m["tracks"][name] = track
	if data.has("groups"):
		var groups = data["groups"]
		if not (groups is Dictionary):
			errors.append("%s: groups: expected {name: [track, ...]}" % where)
		else:
			for g in groups:
				var list = groups[g]
				if not (list is Array) or list.is_empty() or not list.all(func(e): return e is String):
					errors.append("%s: groups.%s: expected a list of track names" % [where, g])
					continue
				if tracks.has(g):
					errors.append("%s: groups.%s: a track has that name too; a group needs a name of its own" % [where, g])
					continue
				var missing: Array = list.filter(func(e): return not tracks.has(e))
				if not missing.is_empty():
					errors.append("%s: groups.%s: no track named %s" % [where, g, ", ".join(missing.map(func(e): return "\"%s\"" % e))])
					continue
				m["groups"][g] = list.duplicate()
	if count >= 0 and float(m["length"]) > 0.0 and float(m["rate"]) > 0.0:
		var needed := int(ceil(float(m["length"]) * float(m["rate"]) - 0.0001)) + 1
		if count < 2:
			errors.append("%s: tracks: %d sample; a motion needs at least 2" % [where, count])
		elif count < needed:
			errors.append("%s: tracks: %d samples cover %.3f s, but length is %.3f s at rate %s (%d samples). Bake it again." % [
				where, count, float(count - 1) / float(m["rate"]), float(m["length"]), str(m["rate"]), needed,
			])
	out.motion = m
	out.ok = errors.is_empty()
	return out


static func _suggest(word: String, options: Array) -> String:
	var best := ""
	var best_score := 0.0
	for o in options:
		var s := word.similarity(str(o))
		if s > best_score:
			best_score = s
			best = str(o)
	return " (did you mean \"%s\"?)" % best if best_score >= 0.5 else ""


static func collect(raw: Dictionary, ctx: Dictionary) -> void:
	ctx["motion"] = {}
	ctx["motion_errors"] = []
	ctx["anchor_map"] = {}
	ctx["has_motion"] = raw.has("motion")
	var m = raw.get("motion")
	if m is Dictionary and m.get("asset") is String and ctx.assets.has(m["asset"]):
		var entry: Dictionary = ctx.assets[m["asset"]]
		if entry.get("kind") == "motion" and not entry.has("_missing"):
			var r := load_file(entry["path"])
			ctx["motion_errors"] = r.errors
			if r.ok:
				ctx["motion"] = r.motion
	var groups: Dictionary = ctx.motion.get("groups", {})
	var a = raw.get("anchors")
	if a is Dictionary:
		for name in a:
			if a[name] is String:
				ctx.anchor_map[name] = groups.get(a[name], [a[name]])
			elif a[name] is Array:
				ctx.anchor_map[name] = a[name]


static func resolve(name: String, ctx: Dictionary) -> Array:
	return ctx.get("anchor_map", {}).get(name, ctx.get("motion", {}).get("groups", {}).get(name, [name]))


static func check_motion(x, p: String, ctx: Dictionary):
	if not (x is Dictionary):
		return null
	var asset = x.get("asset")
	if not (asset is String) or not ctx.assets.has(asset):
		return null
	var entry: Dictionary = ctx.assets[asset]
	if entry.get("kind") != "motion":
		ctx.errors.append("%s.asset: \"%s\" (%s) is a %s asset, not a motion file: a .motion.json written by tools/bake_motion.gd" % [p, asset, entry.get("path", ""), entry.get("kind", "texture")])
		return null
	if entry.has("_missing"):
		return null
	for e in ctx.get("motion_errors", []):
		ctx.errors.append("%s.asset: %s" % [p, e])
	var motion: Dictionary = ctx.get("motion", {})
	if motion.is_empty():
		return null
	var dims: int = motion["dims"]
	if (dims == 3) != (ctx.space == "3d"):
		ctx.errors.append("%s.asset: \"%s\" holds %dD positions; this is a %s effect" % [p, asset, dims, ctx.space.to_upper()])
		return null
	return x


static func check_anchors(x, p: String, ctx: Dictionary):
	if not (x is Dictionary):
		ctx.errors.append("%s: expected {name: track} or {name: [first track, second track]}" % p)
		return null
	var tracks: Dictionary = ctx.get("motion", {}).get("tracks", {})
	var groups: Dictionary = ctx.get("motion", {}).get("groups", {})
	var out := {}
	for name in x:
		var v = x[name]
		var np := "%s.%s" % [p, name]
		var list := []
		if v is String:
			list = [v]
		elif v is Array and v.size() == 2 and v[0] is String and v[1] is String:
			list = v
		else:
			ctx.errors.append("%s: expected a track name, or [first, second] for a blade (base, tip), got %s" % [np, JSON.stringify(v)])
			continue
		var ok := true
		if not tracks.is_empty():
			for track in list:
				if not tracks.has(track) and not (v is String and groups.has(track)):
					var names: Array = tracks.keys() + groups.keys()
					ctx.errors.append("%s: no track \"%s\" in the motion file%s. Tracks: %s%s" % [
						np, track, _suggest(track, names), ", ".join(tracks.keys()),
						("; groups: " + ", ".join(groups.keys())) if not groups.is_empty() else "",
					])
					ok = false
		if ok:
			out[name] = v
	return out


static func check_anchor_ref(x, p: String, ctx: Dictionary):
	if not (x is String) or x == "":
		ctx.errors.append("%s: expected an anchor name" % p)
		return null
	var map: Dictionary = ctx.get("anchor_map", {})
	var tracks: Dictionary = ctx.get("motion", {}).get("tracks", {})
	var groups: Dictionary = ctx.get("motion", {}).get("groups", {})
	if map.has(x) or tracks.has(x) or groups.has(x):
		return x
	if ctx.get("has_motion", false) and tracks.is_empty():
		return x
	if not map.is_empty() or not tracks.is_empty():
		var names: Array = map.keys() + tracks.keys() + groups.keys()
		ctx.errors.append("%s: no anchor or track named \"%s\"%s. Anchors: %s; tracks of the motion: %s%s" % [
			p, x, _suggest(x, names), ", ".join(map.keys()) if not map.is_empty() else "(none)",
			", ".join(tracks.keys()) if not tracks.is_empty() else "(no motion)",
			("; groups: " + ", ".join(groups.keys())) if not groups.is_empty() else "",
		])
		return null
	if not ctx.get("has_motion", false):
		ctx.warnings.append("%s: \"%s\" is not in anchors and the effect has no motion file: it stays at the effect's origin in the render, and in a game until the game binds it with bind_anchor(\"%s\", node)" % [p, x, x])
	return x


static func check_spec(spec: Dictionary, raw: Dictionary, ctx: Dictionary) -> void:
	var motion: Dictionary = ctx.get("motion", {})
	if spec.has("motion") and not motion.is_empty():
		spec["_motion"] = motion
	var preview: Dictionary = spec.get("preview", {})
	if preview.get("model") is String and ctx.assets.has(preview["model"]):
		var entry: Dictionary = ctx.assets[preview["model"]]
		var ext: String = str(entry.get("path", "")).get_extension().to_lower()
		if entry.get("kind") != "mesh" or not (ext in ["glb", "gltf", "tscn", "scn"]):
			ctx.errors.append("preview.model: \"%s\" (%s) is not a model: give a .glb or .gltf file, or a scene (.tscn, .scn)" % [preview["model"], entry.get("path", "")])
	if preview.has("model_hide") and not (preview["model_hide"] is Array and preview["model_hide"].all(func(n): return n is String)):
		ctx.errors.append("preview.model_hide: expected a list of node names, such as [\"1H_Crossbow\", \"Throwable\"]")
	elif preview.has("model_hide") and not preview.has("model"):
		ctx.warnings.append("preview.model_hide: there is no preview.model to hide anything in")
	if preview.get("live", false) and not spec.has("motion"):
		ctx.warnings.append("preview.live: the effect has no motion to replay, so there is nothing live to preview")
	if spec.has("motion") and not motion.is_empty():
		var m: Dictionary = motion
		var off := float(spec["motion"].get("offset", 0.0))
		var end := off + float(spec.get("duration", 1.0))
		if not m["loop"] and off < float(m["start"]) - 0.001:
			ctx.warnings.append("motion.offset: %.3f s is before the motion's first sample (clip time %.3f s, baked with --from): anchors hold that sample until then" % [off, float(m["start"])])
		if not m["loop"] and end > float(m["start"]) + float(m["length"]) + 0.001:
			ctx.warnings.append("motion: the effect reads the clip up to %.3f s, past its end (%.3f s): anchors hold the clip's last pose from there" % [end, float(m["start"]) + float(m["length"])])
	var raw_layers = raw.get("layers", [])
	for l in spec.get("layers", []):
		var i: int = l.get("_index", 0)
		var rl: Dictionary = raw_layers[i] if raw_layers is Array and i < raw_layers.size() and raw_layers[i] is Dictionary else {}
		if l.get("follow") is String and l["type"] == "screen_flash":
			ctx.warnings.append("layers[%d].follow: a screen_flash covers the screen; follow does nothing on it" % i)
		var refs := {"follow": l.get("follow"), "from": l.get("from") if l["type"] == "beam" else null, "to": l.get("to") if l["type"] == "beam" else null}
		if l.get("path") is Dictionary and l["path"].get("type") == "anchor":
			refs["path.anchor"] = l["path"].get("anchor")
		for k in refs:
			if refs[k] is String and resolve(refs[k], ctx).size() > 2:
				ctx.errors.append("layers[%d].%s: \"%s\" is a group of %d points (a surface's scatter); only a burst's emit_anchor can use a group. Name one track or a one- or two-point anchor here" % [
					i, k, refs[k], resolve(refs[k], ctx).size(),
				])
		var path = l.get("path")
		if not (path is Dictionary) or path.get("type") != "anchor" or not (path.get("anchor") is String):
			continue
		var tracks: Array = resolve(path["anchor"], ctx)
		if tracks.size() == 2:
			for k in ["width", "width_along", "facing"]:
				if rl.has(k):
					ctx.warnings.append("layers[%d].%s: does nothing on a two-point anchor (\"%s\"): the ribbon runs from its first point to its second" % [i, k, path["anchor"]])
		for k in ["position", "rotation", "scale", "follow"]:
			if rl.has(k):
				ctx.warnings.append("layers[%d].%s: does nothing on a trail with an anchor path, which lies on the anchor itself" % [i, k])


static func catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, u: float) -> Vector3:
	var t0 := 0.0
	var t1 := t0 + pow(maxf(p0.distance_squared_to(p1), 1e-12), 0.25)
	var t2 := t1 + pow(maxf(p1.distance_squared_to(p2), 1e-12), 0.25)
	var t3 := t2 + pow(maxf(p2.distance_squared_to(p3), 1e-12), 0.25)
	var t := lerpf(t1, t2, u)
	var a1 := p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
	var a2 := p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
	var a3 := p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
	var b1 := a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
	var b2 := a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
	return b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))


static func segment(pts: PackedVector3Array, i: int, u: float) -> Vector3:
	var p1 := pts[i]
	var p2 := pts[i + 1]
	var p0 := pts[i - 1] if i > 0 else p1 * 2.0 - p2
	var p3 := pts[i + 2] if i + 2 < pts.size() else p2 * 2.0 - p1
	return catmull_rom(p0, p1, p2, p3, u)


static func clip_local(motion: Dictionary, clip_t: float) -> float:
	var length: float = motion.get("length", 0.0)
	var t: float = clip_t - float(motion.get("start", 0.0))
	if motion.get("loop", false) and length > 0.0:
		return fposmod(t, length)
	return clampf(t, 0.0, length)


static func sample(motion: Dictionary, track: Dictionary, clip_t: float) -> Vector3:
	var pts: PackedVector3Array = track["pos"]
	var n := pts.size()
	if n == 0:
		return Vector3.ZERO
	if n == 1:
		return pts[0]
	var x: float = clip_local(motion, clip_t) * float(motion["rate"])
	var i := clampi(int(floor(x)), 0, n - 2)
	return segment(pts, i, clampf(x - float(i), 0.0, 1.0))


static func max_step(motion: Dictionary) -> float:
	var out := 0.0
	for name in motion.get("tracks", {}):
		var pts: PackedVector3Array = motion["tracks"][name]["pos"]
		for i in range(1, pts.size()):
			out = maxf(out, pts[i - 1].distance_to(pts[i]))
	return out


static func sample_times(motion: Dictionary) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var n := 0
	for name in motion.get("tracks", {}):
		n = (motion["tracks"][name]["pos"] as PackedVector3Array).size()
		break
	for i in n:
		out.append(float(motion["start"]) + float(i) / float(motion["rate"]))
	return out


class Ring extends RefCounted:
	var times := PackedFloat64Array()
	var pts := PackedVector3Array()
	var head := 0
	var count := 0
	var capacity := 0
	var clears := 0

	func _init(cap: int = 64) -> void:
		capacity = maxi(cap, 4)
		times.resize(capacity)
		pts.resize(capacity)

	func clear() -> void:
		head = 0
		count = 0
		clears += 1

	func _at(k: int) -> int:
		return (head + k) % capacity

	func time_at(k: int) -> float:
		return times[_at(k)]

	func point_at(k: int) -> Vector3:
		return pts[_at(k)]

	func push(t: float, p: Vector3) -> void:
		if count > 0:
			var last := time_at(count - 1)
			if t < last - 1e-7:
				clear()
			elif t <= last + 1e-7:
				pts[_at(count - 1)] = p
				return
			elif count >= 2 and t - time_at(count - 2) < 1.0 / Motion.RING_FPS:
				times[_at(count - 1)] = t
				pts[_at(count - 1)] = p
				return
		if count == capacity:
			head = (head + 1) % capacity
			count -= 1
		var k := _at(count)
		times[k] = t
		pts[k] = p
		count += 1

	func sample(t: float) -> Vector3:
		if count == 0:
			return Vector3.ZERO
		if count == 1 or t <= time_at(0):
			return point_at(0)
		if t >= time_at(count - 1):
			return point_at(count - 1)
		var lo := 0
		var hi := count - 1
		while hi - lo > 1:
			var mid := (lo + hi) >> 1
			if time_at(mid) <= t:
				lo = mid
			else:
				hi = mid
		var t0 := time_at(lo)
		var t1 := time_at(lo + 1)
		var u := 0.0 if t1 <= t0 else (t - t0) / (t1 - t0)
		var p1 := point_at(lo)
		var p2 := point_at(lo + 1)
		var p0 := point_at(lo - 1) if lo > 0 else p1 * 2.0 - p2
		var p3 := point_at(lo + 2) if lo + 2 < count else p2 * 2.0 - p1
		return Motion.catmull_rom(p0, p1, p2, p3, u)


const Motion := preload("motion.gd")


class Anchors extends RefCounted:
	signal moved(t: float)

	var motion: Dictionary = {}
	var offset := 0.0
	var map: Dictionary = {}
	var groups: Dictionary = {}
	var host: Node = null
	var is_3d := true
	var keep := 0.5
	var replay := false
	var now := 0.0
	var on_recorded := Callable()

	var _rings: Dictionary = {}
	var _sources: Dictionary = {}
	var _skeleton: Node = null
	var _clock := Callable()
	var _binds := 0

	func setup(spec: Dictionary, host_node: Node, clock: Callable) -> void:
		host = host_node
		_clock = clock
		is_3d = spec.get("space", "3d") == "3d"
		motion = spec.get("_motion", {})
		offset = float(spec.get("motion", {}).get("offset", 0.0))
		groups = motion.get("groups", {})
		map = {}
		var anchors: Dictionary = spec.get("anchors", {})
		for name in anchors:
			map[name] = anchors[name] if anchors[name] is Array else groups.get(anchors[name], [anchors[name]])
		keep = history_needed(spec)
		_rings.clear()

	static func history_needed(spec: Dictionary) -> float:
		var longest := 0.0
		for l in spec.get("layers", []):
			if l.get("type") == "trail":
				longest = maxf(longest, float(l.get("length", 0.12)))
			elif l.get("type") == "burst" and l.get("emit_shape") == "anchor":
				longest = maxf(longest, float(l.get("lifetime", [0.3, 0.6])[1]) + 0.05)
		return minf(longest + 0.1, Motion.MAX_KEEP)

	func tracks_of(name: String) -> Array:
		return map.get(name, groups.get(name, [name]))

	func clip_time(t: float) -> float:
		if motion.is_empty():
			return offset + t
		return float(motion["start"]) + Motion.clip_local(motion, offset + t)

	func is_live(track: String) -> bool:
		return _rings.has(track)

	func point(track: String, t: float) -> Vector3:
		var ring: Ring = _rings.get(track)
		if ring != null and ring.count > 0:
			return _to_local(ring.sample(t))
		var tr: Dictionary = motion.get("tracks", {}).get(track, {})
		if not tr.is_empty():
			return Motion.sample(motion, tr, offset + t)
		return Vector3.ZERO

	func raw_point(track: String, t: float) -> Vector4:
		var ring: Ring = _rings.get(track)
		if ring != null and ring.count > 0:
			var w := ring.sample(t)
			return Vector4(w.x, w.y, w.z, 1.0)
		var tr: Dictionary = motion.get("tracks", {}).get(track, {})
		var p := Motion.sample(motion, tr, offset + t) if not tr.is_empty() else Vector3.ZERO
		return Vector4(p.x, p.y, p.z, 0.0)

	func settled_until(track: String) -> float:
		var ring: Ring = _rings.get(track)
		if ring == null or ring.count == 0:
			return INF
		return ring.time_at(ring.count - 3) if ring.count >= 3 else -INF

	func revision() -> int:
		var r := _binds * 1000003
		for track in _rings:
			r += (_rings[track] as Ring).clears
		return r

	func points(name: String, t: float) -> Array[Vector3]:
		var out: Array[Vector3] = []
		for track in tracks_of(name):
			out.append(point(track, t))
		return out

	func follow_point(name: String) -> Vector3:
		var tracks := tracks_of(name)
		return point(tracks[0], now) if not tracks.is_empty() else Vector3.ZERO

	func begin(t_read: float, t_smooth: float) -> void:
		now = t_read
		if replay:
			_replay(t_smooth)
		moved.emit(t_read)

	func _ring() -> Ring:
		return Ring.new(int(ceil(keep * Motion.RING_FPS)) + 8)

	func _tracks_in_use() -> Array:
		var out := []
		for name in map:
			for track in map[name]:
				if not (track in out):
					out.append(track)
		for track in motion.get("tracks", {}):
			if not (track in out):
				out.append(track)
		return out

	func bind_skeleton(skeleton: Node) -> void:
		unbind()
		_binds += 1
		if skeleton == null:
			return
		if motion.is_empty():
			push_warning("maneki-vfx: bind_skeleton: this effect has no motion file, so no track names a bone. Bind each anchor with bind_anchor(name, node) instead.")
			return
		for track in motion["tracks"]:
			var tr: Dictionary = motion["tracks"][track]
			var bone: String = tr["bone"]
			if skeleton is Skeleton3D:
				var bi: int = (skeleton as Skeleton3D).find_bone(bone)
				if bi < 0:
					push_warning("maneki-vfx: bind_skeleton: the skeleton has no bone \"%s\" (track \"%s\"); that track stays baked" % [bone, track])
					continue
				_sources[track] = {"node": skeleton, "bone": bi, "offset": tr["offset"]}
			else:
				var b := skeleton.find_child(bone, true, false)
				if b == null:
					push_warning("maneki-vfx: bind_skeleton: no node named \"%s\" under %s (track \"%s\"); that track stays baked" % [bone, skeleton.name, track])
					continue
				_sources[track] = {"node": b, "bone": -1, "offset": tr["offset"]}
			_rings[track] = _ring()
		if skeleton is Skeleton3D:
			_skeleton = skeleton
			skeleton.skeleton_updated.connect(_on_skeleton_updated)
		_backfill(_clock.call())
		record(_clock.call())

	func bind_node(name: String, node: Node, point_offset = null) -> void:
		if node == null:
			return
		_binds += 1
		if tracks_of(name).size() > 1 and (point_offset != null or motion.is_empty()):
			push_warning("maneki-vfx: bind_anchor(\"%s\"): one offset for both points of a two-point anchor puts them on one point; bind each track by its own name instead" % name)
		for track in tracks_of(name):
			var o: Vector3 = Vector3.ZERO
			if point_offset is Vector3:
				o = point_offset
			elif point_offset is Vector2:
				o = Vector3(point_offset.x, point_offset.y, 0.0)
			else:
				o = motion.get("tracks", {}).get(track, {}).get("offset", Vector3.ZERO)
			_sources[track] = {"node": node, "bone": -1, "offset": o}
			if not _rings.has(track):
				_rings[track] = _ring()
		_backfill(_clock.call())
		record(_clock.call())

	func unbind() -> void:
		if _skeleton != null and is_instance_valid(_skeleton) and _skeleton.skeleton_updated.is_connected(_on_skeleton_updated):
			_skeleton.skeleton_updated.disconnect(_on_skeleton_updated)
		_binds += 1
		_skeleton = null
		_sources.clear()
		_rings.clear()

	func has_node_sources() -> bool:
		for track in _sources:
			if _sources[track]["bone"] < 0:
				return true
		return false

	func _backfill(t: float) -> void:
		if motion.is_empty():
			return
		for track in _rings:
			var ring: Ring = _rings[track]
			if ring.count > 0 or not motion["tracks"].has(track):
				continue
			var tr: Dictionary = motion["tracks"][track]
			var k0 := maxi(int(floor((t - keep) * Motion.REPLAY_RATE)), 0)
			var k := k0
			while float(k) / Motion.REPLAY_RATE < t - 0.0005:
				var tk := float(k) / Motion.REPLAY_RATE
				ring.push(tk, _to_world(Motion.sample(motion, tr, offset + tk)))
				k += 1

	func record(t: float) -> void:
		for track in _sources:
			var s: Dictionary = _sources[track]
			var n = s["node"]
			if not is_instance_valid(n) or not n.is_inside_tree():
				continue
			var p := Vector3.ZERO
			if n is Skeleton3D and int(s["bone"]) >= 0:
				p = (n.global_transform * n.get_bone_global_pose(int(s["bone"]))) * (s["offset"] as Vector3)
			elif n is Node3D:
				p = n.global_transform * (s["offset"] as Vector3)
			elif n is Node2D:
				var o: Vector3 = s["offset"]
				var q: Vector2 = n.global_transform * Vector2(o.x, o.y)
				p = Vector3(q.x, q.y, 0.0)
			(_rings[track] as Ring).push(t, p)

	func record_nodes(t: float) -> void:
		if _skeleton == null:
			record(t)

	func _on_skeleton_updated() -> void:
		record(_clock.call())
		if on_recorded.is_valid():
			on_recorded.call()

	func _replay(t: float) -> void:
		if motion.is_empty():
			return
		for track in motion["tracks"]:
			if not _rings.has(track):
				_rings[track] = _ring()
			var ring: Ring = _rings[track]
			ring.clear()
			var tr: Dictionary = motion["tracks"][track]
			var k0 := maxi(int(floor((t - keep) * Motion.REPLAY_RATE)), 0)
			var k1 := int(floor(t * Motion.REPLAY_RATE + 1e-6))
			for k in range(k0, k1 + 1):
				var tk := float(k) / Motion.REPLAY_RATE
				ring.push(tk, _to_world(Motion.sample(motion, tr, offset + tk)))
			ring.push(t, _to_world(Motion.sample(motion, tr, offset + t)))

	func set_replay(on: bool) -> void:
		replay = on
		_binds += 1
		if not on and _sources.is_empty():
			_rings.clear()

	func _to_world(p: Vector3) -> Vector3:
		if host == null or not host.is_inside_tree():
			return p
		if is_3d:
			return (host as Node3D).global_transform * p
		var q: Vector2 = (host as Node2D).global_transform * Vector2(p.x, p.y)
		return Vector3(q.x, q.y, 0.0)

	func _to_local(p: Vector3) -> Vector3:
		if host == null or not host.is_inside_tree():
			return p
		if is_3d:
			return (host as Node3D).global_transform.affine_inverse() * p
		var q: Vector2 = (host as Node2D).global_transform.affine_inverse() * Vector2(p.x, p.y)
		return Vector3(q.x, q.y, 0.0)
