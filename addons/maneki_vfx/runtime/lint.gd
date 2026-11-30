extends RefCounted

const Values := preload("values.gd")
const Spec := preload("spec.gd")

const NEAR := 0.1
const LONG_ONE_SHOT := 3.0
const FRAME := 1.0 / 60.0
const NO_BLOOM := "Color: nothing gets brighter than glow.threshold"


static func lint(spec: Dictionary) -> Array:
	var out := []
	var layers: Array = spec.get("layers", [])
	if layers.is_empty():
		return out
	_layering(layers, out)
	_glow(spec, layers, out)
	_dissipation(layers, out)
	_anatomy(spec, layers, out)
	_palette(layers, out)
	_long(spec, out)
	_impact(spec, layers, out)
	_alpha_color(layers, out)
	_flash_timing(spec, layers, out)
	_loop_seams(spec, layers, out)
	_beam_stacks(layers, out)
	_over_bright(spec, layers, out)
	return out


static func _n(x) -> String:
	var f := float(x)
	return str(int(f)) if f == floorf(f) else String.num(f, 3)


static func _layer_name(l: Dictionary, i: int) -> String:
	return "layers[%d] (\"%s\")" % [i, l.get("id", "")]


static func _layering(layers: Array, out: Array) -> void:
	if layers.size() == 1:
		out.append("Layering: the effect has one layer. Add secondary elements such as sparks (a burst) and tertiary detail such as dust (a slow burst with blend \"mix\") or distortion (a distortion layer).")


static func _glow(spec: Dictionary, layers: Array, out: Array) -> void:
	if float(spec.get("glow", {}).get("intensity", 1.0)) <= 0.0 or not _adds_light(layers):
		return
	var threshold := float(spec.get("glow", {}).get("threshold", 1.0))
	var best := -1.0
	var best_i := -1
	for i in layers.size():
		var l: Dictionary = layers[i]
		var p := -1.0
		if l["type"] == "burst":
			p = Values.peak(l.get("emission", 1.0)) * _color_peak(l.get("color"), spec, [])
			if l.has("color_random"):
				p *= _color_peak(l["color_random"], spec, [])
		elif l.has("material") and l["type"] != "distortion":
			var m: Dictionary = l["material"]
			p = Values.peak(m.get("emission", 1.0)) * _color_peak(m.get("color"), spec, m.get("nodes", []))
		if p > best:
			best = p
			best_i = i
	if best_i >= 0 and best <= threshold:
		out.append(NO_BLOOM + " (%s), so nothing blooms. The brightest, %s, peaks at %s (emission x color). Raise the hot core's emission (2-5 is usual) or use an HDR color such as [3, 2.4, 1.6]." % [_n(threshold), _layer_name(layers[best_i], best_i), _n(best)])


static func _dissipation(layers: Array, out: Array) -> void:
	for l in layers:
		if _intensity_varies(l):
			return
	out.append("Anatomy: nothing changes intensity over its life (every opacity, alpha and emission is constant), so the effect starts and ends at the same intensity. Make it dissipate: an opacity curve such as {\"curve\": [[0, 1], [1, 0]]}, an erode amount that rises to 1, or an emission curve that falls.")


static func _anatomy(spec: Dictionary, layers: Array, out: Array) -> void:
	if spec.get("loop", false):
		return
	var duration := float(spec.get("duration", 1.0))
	var shapes := 0
	for l in layers:
		var start := float(l.get("start", 0.0))
		if start > 0.0001:
			return
		if l["type"] != "burst":
			shapes += 1
			if start + float(l.get("life", 0.0)) < duration - 0.0001:
				return
	if shapes > 0:
		out.append("Timing: every layer starts at 0 and runs to the end, so nothing anticipates or follows the hit. Stagger them: give the main shape a shorter life than the effect (e.g. 0.3 s of 0.5) and start secondary layers at the hit (e.g. start 0.05).")


static func _palette(layers: Array, out: Array) -> void:
	var counts := {"hex": 0, "named": 0}
	_count_colors(layers, counts)
	if counts.hex > 0 and counts.named == 0:
		out.append("Style: every color is a hex literal and none is a palette name, so a style cannot recolor this effect. Put the colors in \"palette\" ({\"core\": \"#ffffff\", \"primary\": ...}) and write \"$core\", \"$primary\" where they are used.")


static func _long(spec: Dictionary, out: Array) -> void:
	if spec.get("loop", false) or spec.has("sustain"):
		return
	for l in spec.get("layers", []):
		if l.get("role") == "ambient" and l.get("enabled", true):
			return
	var d := float(spec.get("duration", 1.0))
	var end := Spec.effect_end(spec)
	if end <= LONG_ONE_SHOT:
		return
	var fix := "a sustain window if it lasts as long as the game holds it (a held beam, a fire that is put out), \"loop\": true or the ambient role on its layers if it is ambience"
	if end > d + 0.001:
		out.append("Timing: this one-shot effect plays for %s s (duration %s s, then its last particles die at %s s); a hit, a cast or a pickup usually reads in 0.2-1.5 s. Shorten duration or the bursts' lifetime if it is one, or give it %s." % [_n(end), _n(d), _n(end), fix])
	else:
		out.append("Timing: a one-shot effect of %s s is long; a hit, a cast or a pickup usually reads in 0.2-1.5 s. Shorten duration if it is one, or give it %s." % [_n(d), fix])


static func _impact(spec: Dictionary, layers: Array, out: Array) -> void:
	var events: Array = spec.get("events", [])
	for i in events.size():
		var e: Dictionary = events[i]
		if e["type"] != "hit_stop":
			continue
		var at := float(e["at"])
		var paired := false
		for f in events:
			paired = paired or (f["type"] == "shake" and absf(float(f["at"]) - at) <= NEAR)
		for l in layers:
			paired = paired or (l["type"] == "screen_flash" and l.get("mode") != "dim" and absf(float(l.get("start", 0.0)) - at) <= NEAR)
		if not paired:
			out.append("Impact: events[%d] is a hit_stop at %s s with no shake event or screen_flash layer (other than a dim) within %s s of it. Add a shake event at the same time and a short screen_flash (life 0.03-0.05) so the hold reads as a hit." % [i, _n(at), _n(NEAR)])
	for i in layers.size():
		var l: Dictionary = layers[i]
		if l["type"] != "screen_flash" or not (l.get("mode") in ["impact", "invert"]):
			continue
		var start := float(l.get("start", 0.0))
		var held := false
		for e in events:
			held = held or (e["type"] == "hit_stop" and absf(float(e["at"]) - start) <= NEAR)
		if not held:
			out.append("Impact: %s is an %s screen_flash at %s s with no hit_stop within %s s. Add {\"type\": \"hit_stop\", \"at\": %s, \"duration\": 0.05} to events so the frame holds." % [
				_layer_name(l, i), l["mode"], _n(start), _n(NEAR), _n(start),
			])


static func _alpha_color(layers: Array, out: Array) -> void:
	for i in layers.size():
		var m = layers[i].get("material")
		if not (m is Dictionary) or not (m.get("alpha") is String) or m["alpha"].contains("."):
			continue
		for n in m.get("nodes", []):
			if n.get("id") == m["alpha"] and n.get("_out") == "vec4":
				var hint := " (for this gradient_map, the node in its \"in\": %s)" % JSON.stringify(n["in"]) if n.get("op") == "gradient_map" and n.get("in") is String else ""
				out.append("Alpha: %s has material.alpha \"%s\", a node that outputs a color, so alpha reads its red channel. Point alpha at a node that outputs a number%s, or name one channel such as \"%s.a\"." % [_layer_name(layers[i], i), m["alpha"], hint, m["alpha"]])


static func _flash_timing(spec: Dictionary, layers: Array, out: Array) -> void:
	var events: Array = spec.get("events", [])
	for i in layers.size():
		var l: Dictionary = layers[i]
		if l["type"] != "screen_flash":
			continue
		var start := float(l.get("start", 0.0))
		var life := float(l.get("life", 0.0))
		if life < FRAME - 0.0001:
			out.append("Impact: %s is a screen_flash that lasts %s s, under one frame at 60 fps (%s s), so a game may never draw it. Give it at least 0.017 s; 0.03-0.05 is usual." % [
				_layer_name(l, i), _n(life), _n(FRAME),
			])
		if l.get("mode") == "dim":
			continue
		for j in events.size():
			var e: Dictionary = events[j]
			if e["type"] != "hit_stop":
				continue
			var at := float(e["at"])
			if l.get("mode") in ["impact", "invert"] and absf(at - start) <= 0.0001:
				continue
			var on := start <= at + 0.0001 and at < start + life - 0.0001
			if absf(at - (start + life)) <= 0.0001:
				on = Values.f(l.get("amount", 1.0), 1.0) > 0.0
			if on:
				var mode: String = l.get("mode", "flash")
				out.append("Impact: %s, %s %s screen_flash from %s to %s s, is on when events[%d]'s hit_stop holds the effect at %s s, so it stays on for the whole %s s hold. End it before %s s or start it after, unless it should hold." % [_layer_name(l, i), "an" if mode[0] in "aeiou" else "a", mode, _n(start), _n(start + life), j, _n(at), _n(e.get("duration", 0.0)), _n(at)])


static func _sustain_seams(spec: Dictionary, layers: Array, out: Array) -> void:
	var s = spec.get("sustain")
	if not (s is Dictionary):
		return
	var a := float(s.get("start", 0.0))
	var b := float(s.get("end", 0.0))
	var palette := StyleLib.palette(spec, {})
	for i in layers.size():
		var l: Dictionary = layers[i]
		if not l.get("enabled", true):
			continue
		var start := float(l.get("start", 0.0))
		var life := float(l.get("life", 0.0))
		var burst: bool = l["type"] == "burst"
		var stream: bool = burst and float(l.get("rate", 0.0)) > 0.0
		if life > 0.0 and start <= a + 0.0001 and start + life >= b - 0.0001 and (not burst or stream):
			var seams := []
			var ua := clampf((a - start) / life, 0.0, 1.0)
			var ub := clampf((b - start) / life, 0.0, 1.0)
			_seam_curves(l, "", ub, palette, seams, ua)
			for seam in seams:
				out.append("Loops: %s.%s is %s at the sustain window's start (%s s) and %s at its end (%s s), so it jumps every time a held effect goes back to start. Give it the same value at t %s and %s of its life, or keep it flat between them." % [
					_layer_name(l, i), seam[0], _show(seam[1]), _n(a), _show(seam[2]), _n(b), _n(snappedf(ua, 0.001)), _n(snappedf(ub, 0.001)),
				])
		if burst:
			if start >= a - 0.0001 and start < b and (l.get("parent", "") != "" or l.get("emit_shape") == "anchor" or _has_children(layers, l)):
				var lifetime: Array = l.get("lifetime", [0.3, 0.6])
				if start + life + float(lifetime[1]) > b + 0.0001:
					out.append("Loops: %s is a burst inside the sustain window with %s, so each pass's particles are cut when the effect goes back to start (only a burst with no parent, children or anchor keeps last pass's particles alive). Start it before the window, or end its particles by %s s." % [
						_layer_name(l, i), "a parent" if l.get("parent", "") != "" else ("an anchor emitter" if l.get("emit_shape") == "anchor" else "children"), _n(b),
					])
			continue
		if start < a - 0.0001 and start + life > a + 0.0001 and start + life < b - 0.0001:
			out.append("Loops: %s runs from %s to %s s and ends inside the sustain window (%s to %s s), so after every wrap it comes back from the middle of its life. End it by %s s, or run it to %s s or past." % [_layer_name(l, i), _n(start), _n(start + life), _n(a), _n(b), _n(a), _n(b)])
		elif start >= a - 0.0001 and start < b - 0.0001 and start + life > b + 0.0001:
			out.append("Loops: %s starts inside the sustain window (%s to %s s) and runs on to %s s, so every wrap cuts it off at %s s. End it by %s s, or start it at %s s or later." % [_layer_name(l, i), _n(a), _n(b), _n(start + life), _n(b), _n(b), _n(b)])


static func _has_children(layers: Array, l: Dictionary) -> bool:
	for other in layers:
		if other.get("parent", "") == l.get("id", "") and other.get("enabled", true):
			return true
	return false


static func _loop_seams(spec: Dictionary, layers: Array, out: Array) -> void:
	_sustain_seams(spec, layers, out)
	var d := float(spec.get("duration", 1.0))
	if not spec.get("loop", false) or d <= 0.0:
		return
	var palette := StyleLib.palette(spec, {})
	for i in layers.size():
		var l: Dictionary = layers[i]
		var start := float(l.get("start", 0.0))
		var life := float(l.get("life", 0.0))
		if not l.get("enabled", true) or start > 0.0001 or life <= 0.0 or start + life < d - 0.0001:
			continue
		var u_end := clampf((d - start) / life, 0.0, 1.0)
		var seams := []
		_seam_curves(l, "", u_end, palette, seams)
		for seam in seams:
			var msg := "Loops: %s.%s is %s when the loop starts and %s when it ends, so it jumps at every wrap (every %s s)." % [_layer_name(l, i), seam[0], _show(seam[1]), _show(seam[2]), _n(d)]
			if u_end >= 0.9999:
				msg += " End the curve on the value it starts with (a last key [1, %s]), or let it pass through other values between." % _show(seam[1])
			else:
				msg += " Its life (%s s) is longer than the loop, which ends %s of the way along the curve: give the layer the loop's length as its life and end the curve on the value it starts with." % [
					_n(life), _n(snappedf(u_end, 0.001)),
				]
			out.append(msg)


static func _beam_stacks(layers: Array, out: Array) -> void:
	var stacks := {}
	var order := []
	for i in layers.size():
		var l: Dictionary = layers[i]
		if l["type"] != "beam" or not l.get("enabled", true) or l.get("from") is String or l.get("to") is String:
			continue
		var key := "%s|%s" % [_show(l.get("from", 0)), _show(l.get("to", 0))]
		if not stacks.has(key):
			stacks[key] = []
			order.append(key)
		stacks[key].append(i)
	var found := []
	for key in order:
		if stacks[key].size() >= 2:
			found.append(key)
	if found.is_empty():
		return
	var ends := {}
	var parts := PackedStringArray()
	for key in found:
		var first: Dictionary = layers[stacks[key][0]]
		ends[_show(first.get("from", 0))] = true
		ends[_show(first.get("to", 0))] = true
		var names := PackedStringArray()
		for i in stacks[key]:
			names.append(_layer_name(layers[i], i))
		parts.append("%s, from %s to %s" % [", ".join(names), _show(first.get("from", 0)), _show(first.get("to", 0))])
	var riders := PackedStringArray()
	for i in layers.size():
		var l: Dictionary = layers[i]
		if l["type"] in ["beam", "screen_flash", "screen"] or l.has("follow") or l.has("span"):
			continue
		if ends.has(_show(l.get("position", 0))) and _show(l.get("position", 0)) != _show([0, 0, 0]) and _show(l.get("position", 0)) != _show([0, 0]):
			riders.append(_layer_name(l, i))
	var msg := "Points: beams are stacked on the same ends written as numbers in each (%s), so a game can aim or shorten them only one layer at a time. Declare each end once in \"points\" (such as \"points\": {\"from\": %s, \"to\": %s}), write \"from\": \"from\", \"to\": \"to\" on each beam" % [
		"; ".join(parts), _show(layers[stacks[found[0]][0]].get("from", 0)), _show(layers[stacks[found[0]][0]].get("to", 0)),
	]
	if not riders.is_empty():
		msg += ", and \"follow\": \"to\" (or \"from\") in place of the position on the layers that sit on an end (%s)" % ", ".join(riders)
	out.append(msg + ". Then player.set_point(\"to\", target) moves them all at once.")


const BRIGHT_BACKGROUND := 0.18
const HEAVY_STACK := 5
const HEAVY_SUM := 6.0


static func _over_bright(spec: Dictionary, layers: Array, out: Array) -> void:
	var adders := []
	for i in layers.size():
		var l: Dictionary = layers[i]
		if not l.get("enabled", true) or l["type"] in ["distortion", "light", "screen_flash"]:
			continue
		var blend: String = l.get("blend", "add") if l["type"] == "burst" else (l["material"].get("blend", "add") if l.get("material") is Dictionary else "")
		var backing := float(l.get("backing", 0.0)) if l["type"] == "burst" else (float(l["material"].get("backing", 0.0)) if l.get("material") is Dictionary else 0.0)
		if blend != "add" or backing > 0.0:
			continue
		var c = l.get("color") if l["type"] == "burst" else l["material"].get("color")
		var nodes: Array = [] if l["type"] == "burst" else l["material"].get("nodes", [])
		var peak := _emission_peak(l) * _color_peak(c, spec, nodes)
		adders.append([i, l, peak, _colored(c, spec, nodes)])
	var bg = Values.parse_color(spec.get("preview", {}).get("background", "#0d0e13"))
	if bg is Color and 0.2126 * bg.r + 0.7152 * bg.g + 0.0722 * bg.b >= BRIGHT_BACKGROUND:
		var named := PackedStringArray()
		for a in adders:
			if a[2] >= 1.0 and a[3]:
				named.append(_layer_name(a[1], a[0]))
		if not named.is_empty():
			out.append("Color: the effect is drawn over a bright background (preview.background %s), and %s add%s light with no backing. Over a background this bright every channel is near the top already, so added light of any color clips to white, and lowering emission does not help. Give %s \"backing\" 0.6 to 1 (in the material, or on a burst) so %s darken what is behind before adding, and \"keep_hue\": true so a color brighter than white keeps its hue; leave a thin white core as it is." % [
				str(spec["preview"].get("background")), ", ".join(named), "s" if named.size() == 1 else "", "it" if named.size() == 1 else "them", "it can" if named.size() == 1 else "they",
			])
		return
	var stacks := {}
	for a in adders:
		var l: Dictionary = a[1]
		if l["type"] != "beam":
			continue
		var key := "%s|%s" % [_show(l.get("from", 0)), _show(l.get("to", 0))]
		if not stacks.has(key):
			stacks[key] = []
		stacks[key].append(a)
	for key in stacks:
		var group: Array = stacks[key]
		var best := []
		for a in group:
			var t0 := float(a[1].get("start", 0.0))
			var at_once := group.filter(func(b): return float(b[1].get("start", 0.0)) <= t0 + 0.0001 and float(b[1].get("start", 0.0)) + float(b[1].get("life", 0.0)) > t0 + 0.0001)
			if at_once.size() > best.size():
				best = at_once
		var total := 0.0
		for a in best:
			total += a[2]
		if best.size() >= HEAVY_STACK and total >= HEAVY_SUM:
			var named := PackedStringArray()
			for a in best:
				named.append(_layer_name(a[1], a[0]))
			out.append("Color: %d beams add their light on the same ends at once (%s; together up to %s, emission x color), so over any bright background (a sky, snow, a lit wall) they sum to flat white. Give the colored ones \"backing\" 0.6 to 1 and \"keep_hue\": true, keep the white to one thin core, and check by setting preview.background to the brightest backdrop the game shows it on." % [best.size(), ", ".join(named), _n(snappedf(total, 0.1))])


static func _colored(c, spec: Dictionary, nodes: Array, depth: int = 0) -> bool:
	if depth > 64 or c == null:
		return false
	if Values.is_curve(c):
		return c["curve"].any(func(k): return k is Array and k.size() > 1 and _colored(k[1], spec, nodes, depth + 1))
	if c is Array and not c.is_empty() and c[0] is Array:
		return c.any(func(stop): return stop is Array and stop.size() > 1 and _colored(stop[1], spec, nodes, depth + 1))
	if Values.is_palette_ref(c):
		var name: String = c.substr(1)
		return _colored(spec.get("palette", {}).get(name, spec.get("_project_palette", {}).get(name, Spec.catalog().get("builtin_palette", {}).get(name, "#ffffff"))), spec, nodes, depth + 1)
	var col = Values.parse_color(c)
	if col != null:
		var top: float = maxf(col.r, maxf(col.g, col.b))
		return top > 0.0 and minf(col.r, minf(col.g, col.b)) / top < 0.7
	if c is String:
		for n in nodes:
			if n.get("id") == c:
				if n.get("op") == "gradient_map":
					return _colored(n.get("gradient"), spec, nodes, depth + 1)
				if n.get("op") == "mix":
					return _colored(n.get("a"), spec, nodes, depth + 1) or _colored(n.get("b"), spec, nodes, depth + 1)
	return false


static func _seam_curves(x, path: String, u_end: float, palette: Dictionary, out: Array, u_start: float = 0.0) -> void:
	if x is Dictionary:
		if Values.is_curve(x):
			var keys: Array = x["curve"] if x["curve"] is Array else []
			if keys.is_empty():
				return
			var color := false
			for k in keys:
				color = color or (k is Array and k.size() > 1 and k[1] is String)
			var cmp = Values.resolve_color(x, palette) if color else x
			var a = Values.eval(cmp, u_start)
			var b = Values.eval(cmp, u_end)
			var angle: bool = path.get_slice(".", path.get_slice_count(".") - 1) in ANGLE_FIELDS
			if _differs(a, b, angle):
				var on_key := u_end >= float(keys[keys.size() - 1][0])
				var first_written: bool = color and u_start <= float(keys[0][0])
				out.append([path, keys[0][1] if first_written else a, keys[keys.size() - 1][1] if color and on_key else b])
			return
		for key in x:
			if not str(key).begins_with("_"):
				_seam_curves(x[key], ("%s.%s" % [path, key]).trim_prefix("."), u_end, palette, out, u_start)
	elif x is Array:
		for i in x.size():
			if x[i] is Dictionary or x[i] is Array:
				_seam_curves(x[i], "%s[%d]" % [path, i], u_end, palette, out, u_start)


const ANGLE_FIELDS := ["rotation", "rotate"]


static func _differs(a, b, angle: bool = false) -> bool:
	if a is Array or b is Array:
		var aa: Array = a if a is Array else [a]
		var bb: Array = b if b is Array else [b]
		for j in maxi(aa.size(), bb.size()):
			if _differs(aa[mini(j, aa.size() - 1)], bb[mini(j, bb.size() - 1)], angle):
				return true
		return false
	var fa := float(a)
	var fb := float(b)
	if angle:
		var off := fposmod(fa - fb, 360.0)
		return minf(off, 360.0 - off) > 0.01
	return absf(fa - fb) > 0.001 * maxf(1.0, maxf(absf(fa), absf(fb)))


static func _show(v) -> String:
	if v is String:
		return "\"%s\"" % v
	if v is Array:
		var parts := PackedStringArray()
		for e in v:
			parts.append(_show(e))
		return "[%s]" % ", ".join(parts)
	if v is float or v is int:
		return _n(v)
	return str(v)


static func _varies(v) -> bool:
	if not Values.is_curve(v) or not (v["curve"] is Array) or v["curve"].is_empty():
		return false
	var first := str(v["curve"][0][1])
	for k in v["curve"]:
		if str(k[1]) != first:
			return true
	return false


static func _points_vary(points) -> bool:
	if not (points is Array) or points.size() < 2:
		return false
	var first := str(points[0][1])
	for k in points:
		if str(k[1]) != first:
			return true
	return false


static func _intensity_varies(l: Dictionary) -> bool:
	if _varies(l.get("opacity")):
		return true
	match l["type"]:
		"burst":
			return _varies(l.get("emission")) or _points_vary(l.get("alpha_over_life")) or _points_vary(l.get("size_over_life"))
		"screen_flash":
			return _varies(l.get("amount"))
		"distortion":
			if _varies(l.get("amount")):
				return true
		"light":
			return _varies(l.get("energy")) or float(l.get("flicker", 0.0)) > 0.0
	var m = l.get("material")
	if not (m is Dictionary):
		return false
	return _varies(m.get("emission")) or _input_varies(m.get("alpha"), m.get("nodes", []), 0)


static func _adds_light(layers: Array) -> bool:
	for l in layers:
		if not l.get("enabled", true) or l["type"] == "distortion":
			continue
		if l["type"] == "burst" and l.get("blend", "add") == "add":
			return true
		if l["type"] != "burst" and l.get("material") is Dictionary and l["material"].get("blend", "add") == "add":
			return true
	return false


static func _input_varies(x, nodes: Array, depth: int) -> bool:
	if depth > 64:
		return false
	if x is String:
		var id: String = x.get_slice(".", 0)
		if id == "life":
			return true
		for n in nodes:
			if n.get("id") == id:
				if n.get("op") == "flipbook" and float(n.get("fps", 0.0)) <= 0.0:
					return true
				for k in n:
					if not str(k).begins_with("_") and k != "id" and k != "op" and _input_varies(n[k], nodes, depth + 1):
						return true
		return false
	return _varies(x)


static func _color_peak(c, spec: Dictionary, nodes: Array, depth: int = 0) -> float:
	if depth > 64 or c == null:
		return 1.0
	if c is float or c is int:
		return float(c)
	if Values.is_curve(c):
		var m := 0.0
		for k in c["curve"]:
			m = max(m, _color_peak(k[1], spec, nodes, depth + 1))
		return m
	if c is Array and not c.is_empty() and c[0] is Array:
		var m := 0.0
		for stop in c:
			m = max(m, _color_peak(stop[1], spec, nodes, depth + 1))
		return m
	if Values.is_palette_ref(c):
		var name: String = c.substr(1)
		var lit = spec.get("palette", {}).get(name, spec.get("_project_palette", {}).get(name, Spec.catalog().get("builtin_palette", {}).get(name, "#ffffff")))
		return _color_peak(lit, spec, nodes, depth + 1)
	var col = Values.parse_color(c)
	if col != null:
		return max(col.r, max(col.g, col.b))
	if c is String:
		for n in nodes:
			if n.get("id") == c:
				if n.get("op") == "gradient_map":
					return _color_peak(n.get("gradient"), spec, nodes, depth + 1)
				if n.get("op") == "mix":
					return max(_color_peak(n.get("a"), spec, nodes, depth + 1), _color_peak(n.get("b"), spec, nodes, depth + 1))
	return 1.0


static func _count_colors(x, counts: Dictionary) -> void:
	if x is String:
		if Values.is_palette_ref(x):
			counts.named += 1
		elif Values.is_hex(x):
			counts.hex += 1
	elif x is Array:
		for e in x:
			_count_colors(e, counts)
	elif x is Dictionary:
		for k in x:
			if not str(k).begins_with("_"):
				_count_colors(x[k], counts)


const StyleLib := preload("style.gd")
const SOFT_PARAMS := {"erode": ["softness"], "mask": ["feather_start", "feather_end"], "shape": ["softness"]}
const SOFTLESS_SHAPES := ["glow", "streak"]


static func style_rules(spec: Dictionary, style: Dictionary) -> Array:
	var out := []
	var layers: Array = spec.get("layers", [])
	var tag := "Style rule (%s): " % str(style.get("name", "style"))
	var rules: Dictionary = style.get("rules", {})
	var kept := []
	for i in layers.size():
		var l: Dictionary = layers[i]
		if not l.get("enabled", true):
			continue
		var role := StyleLib.role_of(l, spec)
		var rule := StyleLib.role_rule(style, role)
		if rule.get("enabled", true):
			kept.append([i, l, role, rule])
	_style_drawings(kept, style, out)
	_style_outline(spec, kept, style, out)
	if rules.is_empty():
		return out
	if rules.has("max_softness"):
		_rule_softness(kept, style, float(rules["max_softness"]), tag, out)
	if rules.get("hit_stop_flash", false) or rules.has("min_hit_stop"):
		_rule_hits(spec, kept, rules, tag, out)
	for k in kept:
		var i: int = k[0]
		var l: Dictionary = k[1]
		var role: String = k[2]
		var rule: Dictionary = k[3]
		var where := _layer_name(l, i)
		if rules.has("forbid_roles") and role in rules["forbid_roles"]:
			out.append("%s%s has the role %s%s, which this style has no place for. Remove the layer, or give it a role the style draws (\"role\": ...)." % [
				tag, where, role, "" if l.get("role") is String else " (inferred)",
			])
		if l["type"] == "burst":
			var stretch := float(l.get("stretch", 0.0)) * float(rule.get("stretch", 1.0))
			if rules.has("max_stretch") and stretch > float(rules["max_stretch"]) + 0.00001:
				out.append("%s%s.stretch is %s; this style draws at most %s of motion blur. Set stretch to %s and show speed with longer frames of motion instead (more particles along the path, or a trail)." % [
					tag, where, _n(stretch), _n(rules["max_stretch"]), _n(rules["max_stretch"]),
				])
			var shape: String = rule.get("shape", "texture" if rule.has("texture") else l.get("shape", "dot"))
			if rules.has("forbid_shapes") and shape in rules["forbid_shapes"]:
				out.append("%s%s draws shape \"%s\", which this style does not use (it avoids %s). Pick another shape." % [tag, where, shape, ", ".join(rules["forbid_shapes"])])
			if rules.get("spark_gravity", false) and role == "sparks" and _no_gravity(l.get("gravity", 0)):
				out.append("%s%s is a burst of sparks with no gravity; in this style sparks fall. Give it gravity (in 3D -6 to -12, in 2D 400 to 1200)." % [tag, where])
		if rules.has("max_emission"):
			var factor := float(style.get("emission_scale", 1.0)) * float(rule.get("emission", 1.0))
			var own := _emission_peak(l)
			if own * factor > float(rules["max_emission"]) + 0.00001:
				var field := "emission" if l["type"] == "burst" else "material.emission"
				var scaled := not is_equal_approx(factor, 1.0)
				var drawn := ", which this style draws at %s (x%s)" % [_n(snappedf(own * factor, 0.001)), _n(snappedf(factor, 0.001))] if scaled else ""
				var after := " (drawn at %s)" % _n(rules["max_emission"]) if scaled else ""
				out.append("%s%s.%s peaks at %s%s; this style draws emission at %s at most: nothing should glow. Set %s to %s or less%s." % [
					tag, where, field, _n(own), drawn, _n(rules["max_emission"]), field,
					_n(snappedf(float(rules["max_emission"]) / maxf(factor, 0.0001), 0.001)), after,
				])
		if rules.get("no_add", false) and _draws_add(l, rule, style):
			out.append("%s%s draws with the add blend, which only brightens; this style puts color on the scene. Set %s to \"mix\" (or give the style a blend)." % [
				tag, where, "blend" if l["type"] == "burst" else "material.blend",
			])
		if rules.has("max_gradient_stops"):
			for g in _gradients(l):
				var values := _gradient_values(g[1])
				if values > int(rules["max_gradient_stops"]):
					out.append("%s%s.%s has %d values (%d stops); this style keeps %d or fewer. Cut it to %d values: neighboring stops of one color count once, so a hard step of two values is [[0, a], [0.5, a], [0.5, b], [1, b]]." % [tag, where, g[0], values, g[1].size(), int(rules["max_gradient_stops"]), int(rules["max_gradient_stops"])])
		if rules.get("no_hold_ease", false):
			var held := []
			_hold_ease_paths(l, "", held)
			if held.size() == 1:
				out.append("%s%s.%s uses the hold ease; this style moves smoothly. Use out, in_out or linear." % [tag, where, held[0]])
			elif held.size() > 1:
				out.append("%s%s uses the hold ease in %d fields: %s; this style moves smoothly. Use out, in_out or linear in each." % [tag, where, held.size(), ", ".join(held)])
	if rules.has("max_layers") and kept.size() > int(rules["max_layers"]):
		out.append("%sthe effect draws %d layers in this style; it keeps to %d. Merge or remove the least important (dust, extra glows) first." % [tag, kept.size(), int(rules["max_layers"])])
	if rules.has("max_particles"):
		var total := 0
		for k in kept:
			if k[1]["type"] == "burst" and float(k[1].get("rate", 0.0)) <= 0.0:
				total += maxi(1, int(round(float(k[1].get("count", 24)) * float(k[3].get("count", 1.0)))))
		if total > int(rules["max_particles"]):
			out.append("%sthe bursts launch %d particles together; this style keeps to %d. Lower the bursts' count." % [tag, total, int(rules["max_particles"])])
	if rules.has("require_roles") and not spec.get("loop", false):
		var have := {}
		for k in kept:
			have[k[2]] = true
		var missing := []
		for r in rules["require_roles"]:
			if not have.has(r):
				missing.append(r)
		if not missing.is_empty():
			out.append("%sthe effect has no layer with the role %s; this style builds a hit from them. Add one (or set \"role\" on a layer that is one)." % [
				tag, " or ".join(missing) if missing.size() == 1 else ", ".join(missing),
			])
	if rules.has("max_colors"):
		var colors := {}
		for k in kept:
			_collect_layer_colors(k[1], colors)
		if colors.size() > int(rules["max_colors"]):
			var names := colors.keys()
			names.sort()
			out.append("%sthe effect uses %d colors (%s); this style keeps to %d. Reuse palette names instead of new literals, and cut gradients to fewer stops." % [
				tag, colors.size(), ", ".join(names), int(rules["max_colors"]),
			])
	return out


static func _style_drawings(kept: Array, style: Dictionary, out: Array) -> void:
	for k in kept:
		var l: Dictionary = k[1]
		if l["type"] in ["screen_flash", "burst"]:
			continue
		var fps := float(k[3].get("frame_step", style.get("frame_step", 0.0)))
		var life := float(l.get("life", 0.0))
		if fps > 0.0 and life > 0.0 and life < 1.0 / fps - 0.0001:
			var what := "its energy, color and range are" if l["type"] == "light" else "its curves are"
			var instead := ", or make it a screen_flash (flashes keep the smooth clock)" if l["type"] in ["sprite", "mesh_shell", "screen"] else ""
			out.append("Style: %s lives %s s, under one drawing at this style's frame_step %s (%s s), so %s read at one or two drawings: it shows their first values, at most jumping to their last, and nothing between. Give it a life of at least %s s%s." % [_layer_name(l, k[0]), _n(life), _n(fps), _n(1.0 / fps), what, _n(snappedf(1.0 / fps, 0.001)), instead])


const OUTLINE_SKIP := ["screen_flash", "distortion", "light", "decal"]


static func _style_outline(spec: Dictionary, kept: Array, style: Dictionary, out: Array) -> void:
	var pal := {}
	for k in kept:
		var l: Dictionary = k[1]
		var rule: Dictionary = k[3]
		if l["type"] in OUTLINE_SKIP or not rule.get("passes", true):
			continue
		var passes: Array = rule["own_passes"] if rule.has("own_passes") else style.get("_passes", [])
		for p in passes:
			if p.get("pass", "") != "outline":
				continue
			var where := _layer_name(l, k[0])
			var hard := float(rule.get("edge_hardness", style.get("edge_hardness", 0.0)))
			if float(p.get("pixels", 0.0)) <= 0.0 and float(p.get("width", 0.15)) > 0.0 and hard >= 0.9:
				out.append("Style: %s gets the outline pass, which draws its line in the alpha of a soft edge, but the style draws its edges at edge_hardness %s, so no line shows. Give the outline pass \"pixels\" (a line that many game pixels wide, drawn on hard edges too), or lower edge_hardness." % [where, _n(hard)])
			if pal.is_empty():
				pal = StyleLib.palette(spec, style)
			var ink = Values.resolve_color(p.get("color", "$dark"), pal)
			if ink is Color and (ink as Color).get_luminance() < 0.5 and _draws_add(l, rule, style):
				out.append("Style: %s draws with the add blend, so the outline pass's dark line does not show (add only brightens). Set the role's or the style's blend to \"mix\"." % where)


static func _rule_softness(kept: Array, style: Dictionary, limit: float, tag: String, out: Array) -> void:
	for k in kept:
		var l: Dictionary = k[1]
		var m = l.get("material")
		if not (m is Dictionary) or l["type"] == "distortion":
			continue
		var factor := clampf(1.0 - float(k[3].get("edge_hardness", style.get("edge_hardness", 0.0))), 0.02, 1.0)
		var found := []
		var worst := 0.0
		var nodes: Array = m.get("nodes", [])
		for j in nodes.size():
			var n: Dictionary = nodes[j]
			if not SOFT_PARAMS.has(n.get("op", "")) or (n.get("op") == "shape" and n.get("shape") in SOFTLESS_SHAPES):
				continue
			for param in SOFT_PARAMS[n["op"]]:
				var v = n.get(param)
				if v is String:
					continue
				var drawn: float = Values.peak(v) * factor
				if drawn > limit + 0.00001:
					found.append("nodes[%d].%s %s" % [j, param, _n(Values.peak(v))])
					worst = max(worst, Values.peak(v))
		if not found.is_empty():
			out.append("%s%s material: %s, drawn at up to %s after the style's edge hardness, above %s; this style keeps edges hard. Lower each to %s or less (or let a harder shape carry the edge)." % [
				tag, _layer_name(l, k[0]), ", ".join(found), _n(snappedf(worst * factor, 0.001)), _n(limit),
				_n(snappedf(limit / factor, 0.001)),
			])


static func _rule_hits(spec: Dictionary, kept: Array, rules: Dictionary, tag: String, out: Array) -> void:
	var events: Array = spec.get("events", [])
	for i in events.size():
		var e: Dictionary = events[i]
		if e["type"] != "hit_stop":
			continue
		var at := float(e["at"])
		if rules.has("min_hit_stop") and float(e.get("duration", 0.06)) < float(rules["min_hit_stop"]) - 0.00001:
			out.append("%sevents[%d] holds %s s; this style holds a hit at least %s s. Set its duration to %s." % [tag, i, _n(e.get("duration", 0.06)), _n(rules["min_hit_stop"]), _n(rules["min_hit_stop"])])
		if not rules.get("hit_stop_flash", false):
			continue
		var flashed := false
		for k in kept:
			var l: Dictionary = k[1]
			flashed = flashed or (l["type"] == "screen_flash" and l.get("mode", "flash") in ["impact", "invert", "flash"] and absf(float(l.get("start", 0.0)) - at) <= NEAR)
		if not flashed:
			out.append("%sevents[%d] is a hit_stop at %s s with no impact frame; this style gives every hit one. Add a layer {\"type\": \"screen_flash\", \"start\": %s, \"life\": 0.05, \"mode\": \"impact\", \"color\": \"$core\", \"color_dark\": \"$dark\"}." % [tag, i, _n(at), _n(at)])


static func _no_gravity(g) -> bool:
	if g is Array:
		for x in g:
			if absf(float(x)) > 0.0001:
				return false
		return true
	return absf(float(g)) <= 0.0001


static func _emission_peak(l: Dictionary) -> float:
	if l["type"] == "burst":
		return Values.peak(l.get("emission", 2))
	if l.get("material") is Dictionary and l["type"] != "distortion":
		return Values.peak(l["material"].get("emission", 1))
	return 0.0


static func _draws_add(l: Dictionary, rule: Dictionary, style: Dictionary) -> bool:
	var own: String = l.get("blend", "add") if l["type"] == "burst" else (l["material"].get("blend", "add") if l.get("material") is Dictionary else "")
	if own == "" or l["type"] == "distortion":
		return false
	return rule.get("blend", style.get("blend", own)) == "add"


static func _gradients(l: Dictionary) -> Array:
	var out := []
	var c = l.get("color")
	if l["type"] == "burst" and c is Array and not c.is_empty() and c[0] is Array:
		out.append(["color", c])
	if l.get("material") is Dictionary:
		var nodes: Array = l["material"].get("nodes", [])
		for j in nodes.size():
			if nodes[j].get("op") == "gradient_map" and nodes[j].get("gradient") is Array:
				out.append(["material.nodes[%d].gradient" % j, nodes[j]["gradient"]])
	return out


static func _hold_ease_paths(x, path: String, out: Array) -> void:
	if x is Dictionary:
		if Values.is_curve(x):
			var held: bool = x.get("ease") == "hold"
			for k in x["curve"]:
				held = held or (k is Array and k.size() > 2 and k[2] == "hold")
			if held:
				out.append(path)
			return
		for key in x:
			if str(key).begins_with("_"):
				continue
			_hold_ease_paths(x[key], ("%s.%s" % [path, key]).trim_prefix("."), out)
	elif x is Array:
		for i in x.size():
			_hold_ease_paths(x[i], "%s[%d]" % [path, i], out)


static func _gradient_values(stops: Array) -> int:
	var values := 0
	var last = null
	for stop in stops:
		var c = stop[1] if stop is Array and stop.size() > 1 else null
		if values == 0 or not _same_color(c, last):
			values += 1
		last = c
	return values


static func _same_color(a, b) -> bool:
	if str(a) == str(b):
		return true
	var ca = Values.parse_color(a)
	var cb = Values.parse_color(b)
	return ca != null and cb != null and (ca as Color).is_equal_approx(cb)


const FLASH_COLORS := {"flash": ["color"], "impact": ["color", "color_dark"], "dim": ["color_dark"], "invert": [], "chroma": []}


static func _collect_layer_colors(l: Dictionary, out: Dictionary) -> void:
	if l.get("type") != "screen_flash":
		_collect_colors(l, out)
		return
	for field in FLASH_COLORS.get(l.get("mode", "flash"), ["color", "color_dark"]):
		if l.has(field):
			_collect_colors(l[field], out)


static func _collect_colors(x, out: Dictionary) -> void:
	if x is String:
		if Values.is_palette_ref(x) or Values.is_hex(x):
			out[x] = true
	elif x is Array:
		for e in x:
			_collect_colors(e, out)
	elif x is Dictionary:
		for k in x:
			if not str(k).begins_with("_") and k != "id":
				_collect_colors(x[k], out)
