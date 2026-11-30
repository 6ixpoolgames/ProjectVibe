extends RefCounted

const Spec := preload("spec.gd")
const Values := preload("values.gd")
const Passes := preload("passes.gd")

const ROLE_OWN := ["frame_step", "exaggeration", "edge_hardness"]


static func builtin_names() -> PackedStringArray:
	var names := PackedStringArray()
	var dir := DirAccess.open(Spec.STYLES_DIR)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".json"):
				names.append(f.get_basename())
	names.sort()
	return names


static func load_style(ref: String, base_dir: String = "") -> Dictionary:
	var result := {"ok": false, "errors": [], "warnings": [], "style": defaults()}
	if ref == "":
		result.ok = true
		return result
	var path := ref
	if not ref.ends_with(".json"):
		path = Spec.STYLES_DIR.path_join(ref + ".json")
	else:
		path = Spec.resolve_path(ref, base_dir)
	if not FileAccess.file_exists(path):
		result.errors.append("style: file not found: %s%s. Built-in styles: %s" % [path, Spec._suggest(ref, Array(builtin_names())) if not ref.ends_with(".json") else "", ", ".join(builtin_names())])
		return result
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		result.errors.append("style: %s is not valid JSON" % path)
		return result
	var checked := check(parsed, path)
	checked.warnings = checked.warnings.map(func(w): return "%s: %s" % [path, w])
	return checked


static func _ctx(path: String, raw: Dictionary) -> Dictionary:
	var names := {}
	for n in Spec.catalog().get("builtin_palette", {}):
		names[n] = true
	if raw.get("palette") is Dictionary:
		for n in raw["palette"]:
			names[n] = true
	return {
		"errors": [], "warnings": [], "cat": Spec.catalog(), "space": "3d", "palette_names": names, "node_types": {},
		"assets": {}, "custom_nodes": {}, "godot_only": [], "dir": path.get_base_dir(), "duration": 1.0,
	}


static func defaults() -> Dictionary:
	var ctx := _ctx("", {})
	var s := Spec._fields({}, Spec.catalog()["style"], "style", ctx)
	s["grade"] = Spec._fields({}, Spec.catalog()["grade"], "style.grade", ctx)
	s["palette"] = {}
	s["glow"] = {}
	_fill(s)
	return s


static func check(raw: Dictionary, path: String = "") -> Dictionary:
	var ctx := _ctx(path, raw)
	var upgraded = Spec.Compat.upgrade(raw, "style", ctx, "style")
	if upgraded == null:
		return {"ok": false, "errors": ctx.errors, "warnings": ctx.warnings, "style": defaults()}
	raw = upgraded
	var s := Spec._fields(raw, Spec.catalog()["style"], "style", ctx)
	if not s.has("grade"):
		s["grade"] = Spec._fields({}, Spec.catalog()["grade"], "style.grade", ctx)
	if not s.has("palette"):
		s["palette"] = {}
	if not s.has("glow"):
		s["glow"] = {}
	_fill(s)
	_kit_folder(s, raw, path.get_base_dir(), ctx)
	s["_path"] = path
	return {"ok": ctx.errors.is_empty(), "errors": ctx.errors, "warnings": ctx.warnings, "style": s}


static func _fill(s: Dictionary) -> void:
	for k in ["direction", "rules", "roles", "kit"]:
		if not s.has(k):
			s[k] = {}
	if not s.has("passes"):
		s["passes"] = []
	var drawn := []
	if int(s.get("alpha_steps", 0)) >= 2:
		drawn.append({"pass": "alpha_steps", "steps": int(s["alpha_steps"])})
	if float(s.get("scanlines", 0.0)) > 0.0:
		drawn.append({"pass": "scanlines", "amount": float(s["scanlines"]), "spacing": 4.0, "speed": 0.0})
	drawn.append_array(s["passes"])
	s["_passes"] = drawn


static func _kit_folder(s: Dictionary, raw: Dictionary, dir: String, ctx: Dictionary) -> void:
	var kit: Dictionary = s.get("kit", {})
	var raw_kit = raw.get("kit", {})
	var filter: String = kit.get("filter", "linear")
	var folder := ""
	if kit.get("folder") is String:
		folder = Spec.resolve_path(kit["folder"], dir)
		if not DirAccess.dir_exists_absolute(folder) and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(folder)):
			ctx.errors.append("style.kit.folder: folder not found: %s" % folder)
			folder = ""
	for name in Spec.catalog().get("kit", {}):
		var def: Dictionary = Spec.catalog()["kit"][name]
		if def.get("type") != "kit_texture":
			continue
		if kit.has(name):
			if not (raw_kit is Dictionary and raw_kit.get(name) is Dictionary and raw_kit[name].has("filter")):
				kit[name]["filter"] = filter
			continue
		if folder != "" and FileAccess.file_exists(folder.path_join(name + ".png")):
			kit[name] = {"path": folder.path_join(name + ".png"), "kind": "texture", "tiles": def.get("tiles", "both"), "srgb": def.get("srgb", false), "filter": filter}


static func grade_color(c: Color, grade: Dictionary) -> Color:
	var peak: float = max(c.r, max(c.g, c.b))
	var scale: float = max(peak, 1.0)
	var srgb := Color(c.r / scale, c.g / scale, c.b / scale).linear_to_srgb()
	var h := fposmod(srgb.h + float(grade.get("hue_shift", 0.0)) / 360.0, 1.0)
	var s := clampf(srgb.s * float(grade.get("saturation", 1.0)), 0.0, 1.0)
	var wanted := srgb.v * float(grade.get("value", 1.0))
	var v := clampf(wanted, 0.0, 1.0)
	var out := Color.from_hsv(h, s, v).srgb_to_linear()
	if wanted > 1.0:
		scale *= wanted
	var tint = Values.parse_color(grade.get("tint", "#ffffff"))
	if tint == null:
		tint = Color.WHITE
	return Color(out.r * scale * tint.r, out.g * scale * tint.g, out.b * scale * tint.b, c.a)


static func palette(spec: Dictionary, style: Dictionary) -> Dictionary:
	var out := {}
	var base: Dictionary = Spec.catalog().get("builtin_palette", {}).duplicate()
	base.merge(spec.get("_project_palette", {}), true)
	base.merge(spec.get("palette", {}), true)
	var grade: Dictionary = style.get("grade", {})
	for name in base:
		var c = Values.parse_color(base[name])
		if c != null:
			out[name] = grade_color(c, grade)
	for name in style.get("palette", {}):
		var c = Values.parse_color(style["palette"][name])
		if c != null:
			out[name] = c
	return out


static func glow(spec: Dictionary, style: Dictionary) -> Dictionary:
	var g: Dictionary = spec.get("glow", {}).duplicate()
	var scale: Dictionary = style.get("glow", {})
	for k in ["intensity", "strength", "bloom", "threshold"]:
		g[k] = float(g.get(k, Spec.catalog()["glow"][k]["default"])) * float(scale.get(k, 1.0))
	return g


static func warp(u: float, style: Dictionary) -> float:
	var ex := float(style.get("exaggeration", 1.0))
	if ex == 1.0:
		return u
	return 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), ex)


static func step_time(t: float, style: Dictionary) -> float:
	var fps := float(style.get("frame_step", 0.0))
	if fps <= 0.0:
		return t
	return (floor(t * fps + 0.0001) + 0.5) / fps


static func infer_role(def: Dictionary, spec: Dictionary = {}) -> String:
	var blend: String = def.get("material", {}).get("blend", "add") if def.get("material") is Dictionary else str(def.get("blend", "add"))
	match def.get("type", ""):
		"trail":
			return "trail"
		"screen_flash":
			return "flash"
		"distortion":
			return "distortion"
		"light":
			return "light"
		"decal":
			return "ground"
		"beam":
			return "core"
		"screen":
			return "ambient" if spec.get("loop", false) else "flash"
		"burst":
			if def.get("shape", "dot") == "smoke" or def.get("blend", "add") == "mix":
				return "smoke"
			if spec.get("loop", false) and float(def.get("rate", 0.0)) > 0.0:
				return "ambient"
			return "sparks"
		"sprite":
			if blend == "mix":
				return "smoke"
			if not def.get("billboard", true) and def.get("plane", "xy") == "xz":
				return "ground"
			return "glow"
		"mesh_shell":
			return "smoke" if blend == "mix" else "core"
	return "core"


static func role_of(def: Dictionary, spec: Dictionary = {}) -> String:
	var r = def.get("role")
	return r if r is String and r != "" else infer_role(def, spec)


static func roles_report(spec: Dictionary) -> String:
	var parts := PackedStringArray()
	for l in spec.get("layers", []):
		var given: bool = l.get("role") is String
		parts.append("%s=%s%s" % [l.get("id", "?"), role_of(l, spec), "" if given else " (inferred)"])
	return ", ".join(parts)


static func role_rule(style: Dictionary, role: String) -> Dictionary:
	var r = style.get("roles", {}).get(role)
	return r if r is Dictionary else {}


static func touches_layers(style: Dictionary) -> bool:
	return not style.get("roles", {}).is_empty() or not style.get("_passes", []).is_empty() or style.has("blend")


static func layer_style(style: Dictionary, rule: Dictionary) -> Dictionary:
	var s := style.duplicate()
	for k in ROLE_OWN:
		if rule.has(k):
			s[k] = rule[k]
	s["emission_scale"] = float(style.get("emission_scale", 1.0)) * float(rule.get("emission", 1.0))
	s["alpha_steps"] = 0
	s["scanlines"] = 0.0
	return s


static func drops_everything(spec: Dictionary, style: Dictionary) -> bool:
	if not touches_layers(style):
		return false
	var any := false
	for def in spec.get("layers", []):
		if not def.get("enabled", true):
			continue
		any = true
		if role_rule(style, role_of(def, spec)).get("enabled", true):
			return false
	return any


static func resolve_layer(def: Dictionary, spec: Dictionary, style: Dictionary, pal: Dictionary, keep_dropped: bool = false) -> Dictionary:
	if not touches_layers(style):
		return def
	var role := role_of(def, spec)
	var rule := role_rule(style, role)
	if not rule.get("enabled", true) and not keep_dropped:
		return {}
	var d := def.duplicate(true)
	d["_role"] = role
	d["_style"] = layer_style(style, rule)
	if float(rule.get("scale", 1.0)) != 1.0:
		d["scale"] = scaled(d.get("scale", 1), float(rule["scale"]))
	if float(rule.get("opacity", 1.0)) != 1.0:
		d["opacity"] = scaled(d.get("opacity", 1), float(rule["opacity"]))
	var blend = rule.get("blend", style.get("blend"))
	var passes: Array = []
	if rule.get("passes", true):
		passes = resolved_passes(rule["own_passes"] if rule.has("own_passes") else style.get("_passes", []), pal)
	if d["type"] == "burst":
		var k := float(rule.get("count", 1.0))
		if k != 1.0:
			d["count"] = maxi(1, int(round(float(d.get("count", 24)) * k)))
			if float(d.get("rate", 0.0)) > 0.0:
				d["rate"] = max(float(d["rate"]) * k, 0.01)
		if float(rule.get("stretch", 1.0)) != 1.0:
			d["stretch"] = float(d.get("stretch", 0.0)) * float(rule["stretch"])
		if float(rule.get("size", 1.0)) != 1.0:
			d["size"] = scaled(d.get("size", [0.05, 0.12]), float(rule["size"]))
		if rule.has("shape"):
			d["shape"] = rule["shape"]
		if rule.has("texture"):
			d["shape"] = "texture"
			d["texture"] = Spec.KIT_PREFIX + str(rule["texture"])
		if blend is String:
			d["blend"] = blend
		d["_passes"] = passes
	elif d.get("material") is Dictionary:
		var m: Dictionary = d["material"]
		if blend is String:
			m["blend"] = blend
		if rule.has("texture"):
			var kit_name: String = Spec.KIT_PREFIX + str(rule["texture"])
			for n in m.get("nodes", []):
				if n.get("texture") is String and str(n["texture"]).begins_with(Spec.KIT_PREFIX):
					n["texture"] = kit_name
		m["_passes"] = passes
	return d


static func scaled(v, k: float):
	if v is float or v is int:
		return float(v) * k
	if v is Array:
		return v.map(func(e): return float(e) * k)
	if Values.is_curve(v):
		var out: Dictionary = v.duplicate(true)
		for key in out["curve"]:
			key[1] = scaled(key[1], k)
		return out
	return v


static func resolved_passes(passes: Array, pal: Dictionary) -> Array:
	var out := []
	var kinds: Dictionary = Spec.catalog().get("passes", {})
	for p in passes:
		var q: Dictionary = p.duplicate()
		var fields: Dictionary = kinds.get(q.get("pass", ""), {}).get("fields", {})
		for k in q:
			if fields.get(k, {}).get("type") == "color":
				var c = Values.resolve_color(q[k], pal)
				if c is Color:
					q[k] = [c.r, c.g, c.b, c.a]
		out.append(q)
	return out


static func apply_kit(spec: Dictionary, style: Dictionary) -> Dictionary:
	var kit: Dictionary = style.get("kit", {})
	if kit.is_empty():
		return spec
	var assets: Dictionary = spec.get("_assets", {}).duplicate()
	for name in kit:
		if kit[name] is Dictionary and assets.has(Spec.KIT_PREFIX + name):
			var e: Dictionary = kit[name].duplicate()
			e["_kit"] = name
			assets[Spec.KIT_PREFIX + name] = e
	var out := spec.duplicate()
	out["_assets"] = assets
	return out


static func brief(style: Dictionary) -> String:
	var lines := PackedStringArray()
	lines.append("%s: %s" % [style.get("name", "style"), style.get("summary", "")])
	var cat: Dictionary = Spec.catalog()
	var direction: Dictionary = style.get("direction", {})
	if not direction.is_empty():
		lines.append("")
		lines.append("Direction")
		for k in cat["direction"]:
			if direction.has(k):
				lines.append("  %s: %s" % [k, direction[k]])
	var rules: Dictionary = style.get("rules", {})
	if not rules.is_empty():
		lines.append("")
		lines.append("Rules the validator checks")
		for k in cat["style_rules"]:
			if rules.has(k):
				lines.append("  %s: %s  (%s)" % [k, JSON.stringify(rules[k]), cat["style_rules"][k].get("doc", "")])
	var roles: Dictionary = style.get("roles", {})
	if not roles.is_empty():
		lines.append("")
		lines.append("Roles")
		for role in roles:
			var r: Dictionary = roles[role]
			var changes := PackedStringArray()
			for k in r:
				var d = cat["role_rule"][k].get("default")
				if d == null or r[k] != d:
					changes.append("%s %s" % [k, JSON.stringify(r[k])])
			lines.append("  %s: %s" % [role, ", ".join(changes) if not changes.is_empty() else "as written"])
	var drawn: Array = style.get("_passes", [])
	if not drawn.is_empty():
		lines.append("")
		lines.append("Passes over every material: %s" % ", ".join(Passes.names(drawn)))
	var timing := "frame_step %s, exaggeration %s, edge_hardness %s" % [str(style.get("frame_step", 0)), str(style.get("exaggeration", 1)), str(style.get("edge_hardness", 0))]
	lines.append("")
	lines.append("Clock and edges: " + timing + (", blend %s" % style["blend"] if style.has("blend") else ""))
	return "\n".join(lines)
