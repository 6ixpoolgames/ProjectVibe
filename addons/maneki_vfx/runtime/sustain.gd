extends RefCounted

const MIN_WINDOW := 0.02
const HELD := -1


static func check(spec: Dictionary, raw: Dictionary, ctx: Dictionary) -> void:
	var preview: Dictionary = raw.get("preview", {}) if raw.get("preview") is Dictionary else {}
	if not spec.has("sustain"):
		if preview.has("loops"):
			ctx.warnings.append("preview.loops: only used by an effect with a sustain window")
		return
	var s = spec["sustain"]
	if not (s is Dictionary) or not s.has("start") or not s.has("end"):
		return
	var start := float(s["start"])
	var end := float(s["end"])
	var duration := float(spec.get("duration", 1.0))
	if spec.get("loop", false):
		ctx.errors.append("sustain: the effect also has \"loop\": true. A sustain window already loops while the effect is held, between an intro and an outro: remove loop")
	if end <= start + MIN_WINDOW - 0.000001:
		ctx.errors.append("sustain.end: %s is not after start (%s) by at least %s s: the loop needs a length" % [_n(end), _n(start), _n(MIN_WINDOW)])
	if end > duration + 0.000001:
		ctx.errors.append("sustain.end: %s is after the effect's end (%s s): the outro runs from end to the duration" % [_n(end), _n(duration)])


static func plan(spec: Dictionary, effect_end: float) -> Dictionary:
	var s = spec.get("sustain")
	if not (s is Dictionary) or not s.has("start") or not s.has("end"):
		return {}
	var start := float(s["start"])
	var end := maxf(float(s["end"]), start + MIN_WINDOW)
	var holds := []
	for e in spec.get("events", []):
		if e["type"] == "hit_stop":
			holds.append([float(e["at"]), float(e.get("duration", 0.0))])
	holds.sort_custom(func(a, b): return a[0] < b[0])
	var intro := []
	var window := []
	var outro := []
	var h_intro := 0.0
	var h_window := 0.0
	var h_outro := 0.0
	for h in holds:
		if h[0] < start:
			intro.append(h)
			h_intro += h[1]
		elif h[0] < end:
			window.append([h[0] - start, h[1]])
			h_window += h[1]
		else:
			outro.append([h[0] - end, h[1]])
			h_outro += h[1]
	return {
		"start": start, "end": end, "length": end - start, "intro": intro, "window": window, "outro": outro,
		"h_intro": h_intro, "h_window": h_window, "h_outro": h_outro,
		"enter": start + h_intro, "pass": end - start + h_window, "effect_end": maxf(effect_end, end),
	}


static func strip(r: float, holds: Array) -> float:
	var shift := 0.0
	for h in holds:
		var begin: float = h[0] + shift
		if r <= begin:
			break
		if r < begin + h[1]:
			return h[0]
		shift += h[1]
	return r - shift


static func outro_at(p: Dictionary, passes: int) -> float:
	return INF if passes <= 0 else p.enter + float(passes) * p.pass


static func play_length(p: Dictionary, passes: int) -> float:
	if passes <= 0:
		return INF
	return outro_at(p, passes) + (p.effect_end - p.end) + p.h_outro


static func pass_at(p: Dictionary, t: float) -> int:
	if t < p.enter:
		return 0
	return int(floor((t - p.enter) / p.pass))


static func clocks(p: Dictionary, passes: int, t: float) -> Array:
	if t < p.enter:
		var tau := strip(t, p.intro)
		return [tau, tau, 0]
	var k := pass_at(p, t)
	if passes > 0 and k >= passes:
		var tau_o: float = p.end + strip(t - outro_at(p, passes), p.outro)
		return [tau_o, tau_o + float(passes - 1) * p.length, passes]
	var tau_w: float = p.start + strip(t - p.enter - float(k) * p.pass, p.window)
	return [tau_w, tau_w + float(k) * p.length, k]


static func occurrences(p: Dictionary, passes: int, at: float) -> Dictionary:
	if at < p.start:
		var before := 0.0
		for h in p.intro:
			if h[0] < at:
				before += h[1]
		return {"base": at + before, "every": 0.0, "count": 1}
	if at < p.end:
		var before_w := 0.0
		for h in p.window:
			if h[0] < at - p.start:
				before_w += h[1]
		return {"base": p.enter + (at - p.start) + before_w, "every": p.pass, "count": passes}
	if passes <= 0:
		return {"base": INF, "every": 0.0, "count": 0}
	var before_o := 0.0
	for h in p.outro:
		if h[0] < at - p.end:
			before_o += h[1]
	return {"base": outro_at(p, passes) + (at - p.end) + before_o, "every": 0.0, "count": 1}


static func fired(o: Dictionary, prev: float, now: float, first: bool) -> int:
	var count: int = o["count"]
	if count == 0 or o["base"] == INF:
		return 0
	var base: float = o["base"]
	var every: float = o["every"]
	if every <= 0.0:
		var hit := (prev < base and base <= now) or (first and is_equal_approx(prev, base))
		return 1 if hit else 0
	var lo := int(floor((prev - base) / every)) + 1
	var hi := int(floor((now - base) / every))
	lo = maxi(lo, 0)
	if count > 0:
		hi = mini(hi, count - 1)
	var n := maxi(hi - lo + 1, 0)
	if first:
		var k := int(round((prev - base) / every))
		if k >= 0 and (count < 0 or k < count) and is_equal_approx(prev, base + float(k) * every):
			n += 1
	return n


static func latest(o: Dictionary, t: float, reach: float) -> Array:
	var out := []
	var count: int = o["count"]
	if count == 0 or o["base"] == INF:
		return out
	var base: float = o["base"]
	var every: float = o["every"]
	if every <= 0.0:
		if t >= base:
			out.append(base)
		return out
	var hi := int(floor((t - base) / every))
	if count > 0:
		hi = mini(hi, count - 1)
	var lo := maxi(int(floor((t - reach - base) / every)), 0)
	for k in range(lo, hi + 1):
		out.append(base + float(k) * every)
	return out


static func burst_mode(def: Dictionary, p: Dictionary, parent_mode: String = "", has_children: bool = false) -> String:
	var start := float(def.get("start", 0.0))
	var life := float(def.get("life", 0.0))
	var continuous := float(def.get("rate", 0.0)) > 0.0
	if def.get("parent", "") != "":
		return "plain" if parent_mode == "passes" else parent_mode
	if start >= p.end - 0.000001:
		return "plain"
	if continuous and start + life >= p.end - 0.000001:
		return "stretched"
	if start < p.start - 0.000001:
		return "unrolled"
	if has_children or def.get("emit_shape") == "anchor":
		return "plain"
	return "passes"


static func generations(def: Dictionary, p: Dictionary) -> int:
	var lifetime: Array = def.get("lifetime", [0.3, 0.6])
	var reach := float(def.get("life", 0.0)) + float(lifetime[1])
	return int(floor(reach / maxf(p.length, 0.0001))) + 1


static func _n(x) -> String:
	var f := float(x)
	return str(int(f)) if f == floorf(f) else String.num(f, 3)
