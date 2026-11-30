extends RefCounted

const EASES := ["linear", "in", "out", "in_out", "hold", "expo_in", "expo_out", "back_out"]


static func is_curve(v) -> bool:
	return v is Dictionary and v.has("curve")


static func ease_fn(ease_name: String, x: float) -> float:
	match ease_name:
		"in":
			return x * x
		"out":
			return 1.0 - (1.0 - x) * (1.0 - x)
		"in_out":
			return x * x * (3.0 - 2.0 * x)
		"hold":
			return 1.0 if x >= 1.0 else 0.0
		"expo_in":
			return 0.0 if x <= 0.0 else pow(2.0, 10.0 * (x - 1.0))
		"expo_out":
			return 1.0 if x >= 1.0 else 1.0 - pow(2.0, -10.0 * x)
		"back_out":
			var c := 1.70158
			var y := x - 1.0
			return 1.0 + (c + 1.0) * y * y * y + c * y * y
	return x


static func _lerp_any(a, b, w: float):
	if a is Array and b is Array:
		var out := []
		var n: int = min(a.size(), b.size())
		for i in n:
			out.append(lerpf(float(a[i]), float(b[i]), w))
		return out
	if a is Array:
		return _lerp_any(a, _spread(b, a.size()), w)
	if b is Array:
		return _lerp_any(_spread(a, b.size()), b, w)
	return lerpf(float(a), float(b), w)


static func _spread(x, n: int) -> Array:
	var out := []
	for i in n:
		out.append(float(x))
	return out


static func eval(v, u: float):
	if not is_curve(v):
		return v
	var keys: Array = v["curve"]
	if keys.is_empty():
		return 0.0
	if u <= float(keys[0][0]):
		return keys[0][1]
	var last: Array = keys[keys.size() - 1]
	if u >= float(last[0]):
		return last[1]
	var default_ease: String = v.get("ease", "linear")
	for i in range(keys.size() - 1):
		var k0: Array = keys[i]
		var k1: Array = keys[i + 1]
		var t0 := float(k0[0])
		var t1 := float(k1[0])
		if u >= t0 and u < t1:
			var span := t1 - t0
			var x := 0.0 if span <= 0.0 else (u - t0) / span
			var e: String = k0[2] if k0.size() > 2 else default_ease
			return _lerp_any(k0[1], k1[1], ease_fn(e, x))
	return last[1]


static func f(v, u: float) -> float:
	var x = eval(v, u)
	if x is Array:
		return float(x[0]) if x.size() > 0 else 0.0
	return float(x)


static func v2(v, u: float) -> Vector2:
	var x = eval(v, u)
	if x is Array:
		if x.size() >= 2:
			return Vector2(float(x[0]), float(x[1]))
		if x.size() == 1:
			return Vector2(float(x[0]), float(x[0]))
		return Vector2.ZERO
	return Vector2(float(x), float(x))


static func v3(v, u: float, fill: float = NAN) -> Vector3:
	var x = eval(v, u)
	if x is Array:
		var a := float(x[0]) if x.size() > 0 else 0.0
		var b := float(x[1]) if x.size() > 1 else 0.0
		var c := float(x[2]) if x.size() > 2 else 0.0
		return Vector3(a, b, c)
	var s := float(x)
	if is_nan(fill):
		return Vector3(s, s, s)
	return Vector3(s, fill, fill)


static func col(v, u: float) -> Color:
	var x = eval(v, u)
	if x is Color:
		return x
	if x is Array and x.size() >= 3:
		return Color(float(x[0]), float(x[1]), float(x[2]), float(x[3]) if x.size() > 3 else 1.0)
	return Color(1, 1, 1, 1)


static func peak(v) -> float:
	if is_curve(v):
		var m := -INF
		for k in v["curve"]:
			m = max(m, _peak_of(k[1]))
		return m
	return _peak_of(v)


static func _peak_of(x) -> float:
	if x is Array:
		var m := -INF
		for e in x:
			m = max(m, float(e))
		return m
	if x is float or x is int:
		return float(x)
	return 0.0


static func is_palette_ref(x) -> bool:
	return x is String and x.begins_with("$")


static func is_hex(x) -> bool:
	return x is String and x.begins_with("#")


static func parse_color(x):
	if x is Color:
		return x
	if is_hex(x):
		var h: String = x.substr(1)
		if not (h.length() in [3, 4, 6, 8]):
			return null
		for i in h.length():
			if not ("0123456789abcdefABCDEF".contains(h[i])):
				return null
		return Color.html(x).srgb_to_linear()
	if x is Array and (x.size() == 3 or x.size() == 4):
		for e in x:
			if not (e is float or e is int):
				return null
		return Color(float(x[0]), float(x[1]), float(x[2]), float(x[3]) if x.size() == 4 else 1.0)
	return null


static func resolve_color(x, palette: Dictionary):
	if is_curve(x):
		var keys := []
		for k in x["curve"]:
			var c: Color = resolve_color(k[1], palette)
			var key := [k[0], [c.r, c.g, c.b, c.a]]
			if k.size() > 2:
				key.append(k[2])
			keys.append(key)
		var out := {"curve": keys}
		if x.has("ease"):
			out["ease"] = x["ease"]
		return out
	if is_palette_ref(x):
		var name: String = x.substr(1)
		if palette.has(name):
			return palette[name]
		return Color(1, 0, 1, 1)
	var c = parse_color(x)
	return c if c != null else Color(1, 0, 1, 1)


static func bake_gradient(stops: Array, palette: Dictionary, width: int = 64) -> Image:
	var pts := []
	for i in stops.size():
		pts.append([float(stops[i][0]), resolve_color(stops[i][1], palette), i])
	pts.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[2] < b[2]))
	var img := Image.create(width, 1, false, Image.FORMAT_RGBAF)
	for x in width:
		var u := float(x) / float(width - 1)
		img.set_pixel(x, 0, _sample_stops(pts, u))
	return img


static func _sample_stops(pts: Array, u: float) -> Color:
	if pts.is_empty():
		return Color(1, 1, 1, 1)
	if u <= pts[0][0]:
		return pts[0][1]
	if u >= pts[pts.size() - 1][0]:
		return pts[pts.size() - 1][1]
	for i in range(pts.size() - 1):
		if u >= pts[i][0] and u <= pts[i + 1][0]:
			var span: float = pts[i + 1][0] - pts[i][0]
			var w: float = 0.0 if span <= 0.0 else (u - pts[i][0]) / span
			return (pts[i][1] as Color).lerp(pts[i + 1][1], w)
	return pts[pts.size() - 1][1]


static func bake_curve01(points: Array, width: int = 64) -> Image:
	var img := Image.create(width, 1, false, Image.FORMAT_RF)
	var curve := {"curve": points}
	for x in width:
		var u := float(x) / float(width - 1)
		img.set_pixel(x, 0, Color(f(curve, u), 0, 0, 1))
	return img
