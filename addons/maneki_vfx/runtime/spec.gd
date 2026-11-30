extends RefCounted

const Values := preload("values.gd")
const Motion := preload("motion.gd")
const BurstCheck := preload("burst_check.gd")
const Points := preload("points.gd")
const Sustain := preload("sustain.gd")
const Budget := preload("budget.gd")
const Compat := preload("compat.gd")

const ADDON_DIR := "res://addons/maneki_vfx"
const CATALOG_PATH := ADDON_DIR + "/catalog/catalog.json"
const STYLES_DIR := ADDON_DIR + "/styles"
const FORMAT := "maneki-vfx/0"
const BUILTIN_INPUTS := ["uv", "life", "time"]
const KIT_DIR := STYLES_DIR + "/kit"
const KIT_PREFIX := "kit:"

static var _catalog_cache: Dictionary = {}


static func catalog() -> Dictionary:
	if _catalog_cache.is_empty():
		var text := FileAccess.get_file_as_string(CATALOG_PATH)
		var parsed = JSON.parse_string(text)
		if parsed is Dictionary:
			_catalog_cache = parsed
	return _catalog_cache


static func load_file(path: String, options: Dictionary = {}) -> Dictionary:
	var result := {"ok": false, "errors": [], "warnings": [], "spec": {}, "path": path, "godot_only": []}
	if not FileAccess.file_exists(path):
		result.errors.append("%s: file not found" % path)
		return result
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		result.errors.append("%s: not valid JSON (line %d: %s)" % [path, json.get_error_line() + 1, json.get_error_message()])
		return result
	if not (json.data is Dictionary):
		result.errors.append("%s: the top level must be an object" % path)
		return result
	return check(json.data, path, options)


static func check(raw: Dictionary, source_path: String = "", options: Dictionary = {}) -> Dictionary:
	var cat := catalog()
	var ctx := {
		"errors": [], "warnings": [], "cat": cat, "space": "3d", "godot_only": [],
		"dir": source_path.get_base_dir(), "assets": {}, "custom_nodes": {}, "palette_names": {}, "project_palette": {},
		"node_types": {}, "duration": 1.0,
	}
	var result := {"ok": false, "errors": ctx.errors, "warnings": ctx.warnings, "spec": {}, "path": source_path, "godot_only": ctx.godot_only}
	if cat.is_empty():
		ctx.errors.append("the catalog is missing or unreadable: %s" % CATALOG_PATH)
		return result
	var upgraded = Compat.upgrade(raw, "effect", ctx)
	if upgraded == null:
		return result
	raw = upgraded

	var space = raw.get("space")
	if space in ["2d", "3d"]:
		ctx.space = space
	if raw.get("duration") is float or raw.get("duration") is int:
		ctx.duration = float(raw["duration"])

	for name in cat.get("builtin_palette", {}):
		ctx.palette_names[name] = true
	if raw.get("palette") is Dictionary:
		for name in raw["palette"]:
			ctx.palette_names[name] = true

	_kit_assets(ctx)
	_load_manifest(ctx, options)
	_collect_assets(raw.get("assets"), ctx)
	Motion.collect(raw, ctx)
	Points.collect(raw, ctx)

	var spec := _fields(raw, cat["effect"], "", ctx)
	spec["format"] = FORMAT
	spec["_dir"] = ctx.dir
	spec["_assets"] = ctx.assets
	spec["_custom_nodes"] = ctx.custom_nodes
	spec["_project_palette"] = ctx.project_palette
	if not spec.has("glow"):
		spec["glow"] = _fields({}, cat["glow"], "glow", ctx)
	if not spec.has("events"):
		spec["events"] = []
	if not spec.has("palette"):
		spec["palette"] = {}
	if not spec.has("preview"):
		spec["preview"] = _fields({}, cat["preview"], "preview", ctx)
	_check_times(spec, ctx)
	Motion.check_spec(spec, raw, ctx)
	Points.check_spec(spec, raw, ctx)
	Sustain.check(spec, raw, ctx)
	Budget.check(spec, ctx, 0.0 if spec.get("loop", false) else play_duration(spec))
	result.spec = spec
	result.ok = ctx.errors.is_empty()
	return result


static func resolve_path(p: String, base_dir: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	if base_dir == "":
		return p
	return base_dir.path_join(p).simplify_path()


static func find_manifest(dir: String) -> String:
	var d := dir
	for i in 6:
		if d == "" or d == "/":
			break
		var candidate := d.path_join("assets.json")
		if FileAccess.file_exists(candidate):
			return candidate
		if d == "res://" or d == "res:":
			break
		var up := d.get_base_dir()
		if up == d:
			break
		d = up
	return ""


static func _load_manifest(ctx: Dictionary, options: Dictionary) -> void:
	var path: String = options.get("manifest", "")
	if path == "":
		path = find_manifest(ctx.dir)
	if path == "":
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		ctx.errors.append("%s: the asset manifest is not valid JSON" % path)
		return
	parsed = Compat.upgrade(parsed, "manifest", ctx, path + ":")
	if parsed == null:
		return
	var mdir := path.get_base_dir()
	var defs: Dictionary = ctx.cat["asset_manifest"]
	for key in parsed:
		if not (key in ["assets", "nodes", "palette", "comment"]):
			ctx.errors.append("%s: unknown field \"%s\"%s. A manifest has assets, nodes and palette." % [path, key, _suggest(key, ["assets", "nodes", "palette"])])
	var project_palette = parsed.get("palette", {})
	if project_palette is Dictionary:
		for name in project_palette:
			if Values.parse_color(project_palette[name]) == null:
				ctx.errors.append("%s: palette.%s: expected a color literal (\"#rrggbb\" or [r, g, b]), got %s" % [path, name, JSON.stringify(project_palette[name])])
				ctx.palette_names[name] = true
			else:
				ctx.project_palette[name] = project_palette[name]
				ctx.palette_names[name] = true
	var assets = parsed.get("assets", {})
	if assets is Dictionary:
		for name in assets:
			var entry = assets[name]
			if entry is String:
				entry = {"path": entry}
			if _reserved_asset(name, "%s: assets.%s" % [path, name], ctx):
				continue
			if not (entry is Dictionary):
				ctx.errors.append("%s: assets.%s must be an object or a path" % [path, name])
				continue
			var e := _fields(entry, defs["asset"], "%s: assets.%s" % [path, name], ctx)
			if e.has("path"):
				e["path"] = resolve_path(e["path"], mdir)
				_register_asset(name, e, ctx, "%s: assets.%s" % [path, name], true)
	var nodes = parsed.get("nodes", {})
	if nodes is Dictionary:
		for name in nodes:
			if ctx.cat["nodes"].has(name):
				ctx.errors.append("%s: nodes.%s: the catalog already has a node with this name" % [path, name])
				continue
			if not (nodes[name] is Dictionary):
				ctx.errors.append("%s: nodes.%s must be an object" % [path, name])
				continue
			var n := _fields(nodes[name], defs["node"], "%s: nodes.%s" % [path, name], ctx)
			if n.has("include"):
				n["include"] = resolve_path(n["include"], mdir)
				if not FileAccess.file_exists(n["include"]):
					ctx.errors.append("%s: nodes.%s.include: file not found: %s" % [path, name, n["include"]])
			var params := {}
			var order := []
			if n.get("args") is Array:
				for a in n["args"]:
					if not (a is Dictionary) or not a.has("name") or not a.has("type"):
						ctx.errors.append("%s: nodes.%s.args: each arg needs a name and a type" % [path, name])
						continue
					if not (a["type"] in ["uv", "input", "value", "value2", "color_value", "texture"]):
						ctx.errors.append("%s: nodes.%s.args.%s: type must be uv, input, value, value2, color_value or texture" % [path, name, a["name"]])
						continue
					var def := {"type": "asset" if a["type"] == "texture" else a["type"]}
					if a.has("default") and a["type"] != "texture":
						ctx.node_types = {}
						if _typed(a["default"], def, "%s: nodes.%s.args.%s.default" % [path, name, a["name"]], ctx) != null:
							def["default"] = a["default"]
					elif a.has("default"):
						if not (a["default"] is String) or not ctx.assets.has(a["default"]):
							ctx.errors.append("%s: nodes.%s.args.%s.default: no asset named %s in this manifest's assets" % [path, name, a["name"], JSON.stringify(a["default"])])
						else:
							def["default"] = a["default"]
					elif a["type"] == "uv":
						def["default"] = "uv"
					else:
						def["required"] = true
					params[a["name"]] = def
					order.append(a["name"])
			n["params"] = params
			n["order"] = order
			ctx.custom_nodes[name] = n


static func _collect_assets(assets, ctx: Dictionary) -> void:
	if assets == null:
		return
	if not (assets is Dictionary):
		return
	for name in assets:
		var entry = assets[name]
		if entry is String:
			entry = {"path": entry}
		if _reserved_asset(name, "assets.%s" % name, ctx):
			continue
		if not (entry is Dictionary) or not (entry.get("path") is String):
			ctx.errors.append("assets.%s: expected a file path" % name)
			continue
		var e := _fields(entry, ctx.cat["asset_manifest"]["asset"], "assets.%s" % name, ctx)
		e["_given"] = e["path"]
		e["path"] = resolve_path(e["path"], ctx.dir)
		if ctx.assets.has(name):
			ctx.warnings.append("assets.%s: replaces the entry of the same name in the project's assets.json, and with it that entry's tiling and color settings" % name)
		if not e.has("kind") or not entry.has("kind"):
			e["kind"] = "mesh" if e["path"].get_extension().to_lower() in ["obj", "glb", "gltf", "mesh", "res", "tres"] else "texture"
		_register_asset(name, e, ctx, "assets.%s" % name)


static func _register_asset(name: String, e: Dictionary, ctx: Dictionary, where: String, from_manifest: bool = false) -> void:
	var p: String = e["path"]
	if p.ends_with(".motion.json"):
		e["kind"] = "motion"
	elif p.get_extension().to_lower() in ["tscn", "scn"]:
		e["kind"] = "mesh"
	if not FileAccess.file_exists(p) and not ResourceLoader.exists(p):
		var given := str(e.get("_given", ""))
		var hint := ""
		if given != "" and not (given.begins_with("res://") or given.begins_with("user://") or given.is_absolute_path()):
			hint = " (\"%s\" is relative to this file's folder; a copied example keeps working with a res:// path, such as res://addons/maneki_vfx/textures/...)" % given
		if from_manifest:
			e["_missing"] = "%s: file not found: %s%s" % [where, p, hint]
		else:
			ctx.errors.append("%s: file not found: %s%s" % [where, p, hint])
	ctx.assets[name] = e


static func _join(path: String, key: String) -> String:
	return key if path == "" else path + "." + key


static func _suggest_ease(word: String) -> String:
	var w := word.to_snake_case().trim_prefix("ease_").trim_prefix("ease")
	if w in Values.EASES:
		return " (did you mean \"%s\"?)" % w
	if w in ["quad_out", "cubic_out", "sine_out"]:
		return " (did you mean \"out\"?)"
	if w in ["quad_in", "cubic_in", "sine_in"]:
		return " (did you mean \"in\"?)"
	return _suggest(word, Values.EASES)


static func _suggest(word: String, options: Array) -> String:
	var best := ""
	var best_score := 0.0
	for o in options:
		var s := word.similarity(str(o))
		if s > best_score:
			best_score = s
			best = str(o)
	if best_score >= 0.5:
		return " (did you mean \"%s\"?)" % best
	return ""


static func _fields(obj: Dictionary, defs: Dictionary, path: String, ctx: Dictionary, skip: Array = []) -> Dictionary:
	var out := {}
	for key in obj:
		if key in skip:
			continue
		if str(key).begins_with("_") or key == "comment" or key == "$schema":
			continue
		if not defs.has(key):
			ctx.errors.append("%s: unknown field%s. Allowed: %s" % [_join(path, key), _suggest(key, defs.keys()), ", ".join(defs.keys())])
	for key in defs:
		var def: Dictionary = defs[key]
		var p := _join(path, key)
		if obj.has(key):
			if def.has("space") and def["space"] != ctx.space:
				ctx.errors.append("%s: only valid in a %s effect; remove it" % [p, def["space"]])
				continue
			var v = _typed(obj[key], def, p, ctx)
			if v != null:
				out[key] = v
		elif def.get("required", false):
			ctx.errors.append("%s: required" % p)
		elif def.has("default"):
			if def.has("space") and def["space"] != ctx.space:
				continue
			out[key] = default_of(def, ctx.space)
	return out


static func default_of(def: Dictionary, space: String):
	var d = def["default_2d"] if (space == "2d" and def.has("default_2d")) else def["default"]
	return d.duplicate(true) if (d is Array or d is Dictionary) else d


static func _is_num(x) -> bool:
	return x is float or x is int


static func _range_ok(x: float, def: Dictionary, p: String, ctx: Dictionary) -> void:
	if def.has("min") and x < float(def["min"]):
		ctx.errors.append("%s: %s is below the minimum %s" % [p, str(x), str(def["min"])])
	if def.has("max") and x > float(def["max"]):
		ctx.errors.append("%s: %s is above the maximum %s" % [p, str(x), str(def["max"])])


static func _num_array(x, sizes: Array) -> bool:
	if not (x is Array) or not (x.size() in sizes):
		return false
	for e in x:
		if not _is_num(e):
			return false
	return true


static func _curve(x, p: String, ctx: Dictionary, ok_value: Callable, what: String) -> bool:
	if not (x is Dictionary) or not x.has("curve"):
		return false
	for k in x:
		if not (k in ["curve", "ease"]):
			ctx.errors.append("%s.%s: a curve has only \"curve\" and \"ease\"" % [p, k])
	var keys = x["curve"]
	if not (keys is Array) or keys.is_empty():
		ctx.errors.append("%s.curve: expected [[t, v], ...] with at least one key" % p)
		return true
	var prev := -INF
	for i in keys.size():
		var k = keys[i]
		var kp := "%s.curve[%d]" % [p, i]
		if not (k is Array) or k.size() < 2 or k.size() > 3 or not _is_num(k[0]):
			ctx.errors.append("%s: expected [t, v] or [t, v, ease]" % kp)
			continue
		var t := float(k[0])
		if t < 0.0 or t > 1.0:
			ctx.errors.append("%s: t is %s; curve times run 0..1 across the layer's life, not seconds" % [kp, str(t)])
		if t < prev:
			ctx.errors.append("%s: keys must be in time order" % kp)
		prev = t
		if not ok_value.call(k[1]):
			ctx.errors.append("%s: the value must be %s, got %s" % [kp, what, JSON.stringify(k[1])])
		if k.size() == 3 and not (k[2] in Values.EASES):
			ctx.errors.append("%s: unknown ease \"%s\"%s. Eases: %s" % [kp, str(k[2]), _suggest_ease(str(k[2])), ", ".join(Values.EASES)])
	if x.has("ease") and not (x["ease"] in Values.EASES):
		ctx.errors.append("%s.ease: unknown ease \"%s\"%s. Eases: %s" % [p, str(x["ease"]), _suggest_ease(str(x["ease"])), ", ".join(Values.EASES)])
	return true


static func _each_number(x, cb: Callable) -> void:
	if _is_num(x):
		cb.call(float(x))
	elif x is Array:
		for e in x:
			_each_number(e, cb)
	elif x is Dictionary and x.has("curve") and x["curve"] is Array:
		for k in x["curve"]:
			if k is Array and k.size() >= 2:
				_each_number(k[1], cb)


static func _value(x, sizes: Array, def: Dictionary, p: String, ctx: Dictionary, what: String):
	var ok := func(v): return _is_num(v) or (not sizes.is_empty() and _num_array(v, sizes))
	if ok.call(x):
		_each_number(x, func(n): _range_ok(n, def, p, ctx))
		return x
	if _curve(x, p, ctx, ok, what):
		if x["curve"] is Array:
			for i in x["curve"].size():
				var k = x["curve"][i]
				if k is Array and k.size() >= 2:
					_each_number(k[1], func(n): _range_ok(n, def, "%s.curve[%d]" % [p, i], ctx))
		return x
	ctx.errors.append("%s: expected %s, or a curve of them: {\"curve\": [[t, v], ...]}" % [p, what])
	return null


static func _color_ok(x, ctx: Dictionary) -> bool:
	if Values.is_palette_ref(x):
		return ctx.palette_names.has(x.substr(1))
	return Values.parse_color(x) != null


static func _color(x, p: String, ctx: Dictionary):
	if Values.is_palette_ref(x) and not ctx.palette_names.has(x.substr(1)):
		ctx.errors.append("%s: no color named \"%s\"%s. Names: %s. Add it to the effect's palette to use it." % [
			p, x, _suggest(x.substr(1), ctx.palette_names.keys()),
			", ".join(ctx.palette_names.keys().map(func(n): return "$" + n)),
		])
		return null
	if Values.is_palette_ref(x) or Values.parse_color(x) != null:
		return x
	if x is Dictionary and x.has("curve"):
		ctx.errors.append("%s: this color cannot be a curve: write one color" % p)
		return null
	ctx.errors.append("%s: expected a color: \"#rrggbb\", [r, g, b], [r, g, b, a] or a palette name such as \"$core\", got %s" % [p, JSON.stringify(x)])
	return null


static func _color_value(x, p: String, ctx: Dictionary):
	if x is Dictionary:
		if _curve(x, p, ctx, func(v): return _color_ok(v, ctx), "a color"):
			return x
	return _color(x, p, ctx)


static func _gradient(x, p: String, ctx: Dictionary):
	if not (x is Array) or x.is_empty():
		ctx.errors.append("%s: expected a ramp [[position, color], ...]" % p)
		return null
	for i in x.size():
		var s = x[i]
		if not (s is Array) or s.size() != 2 or not _is_num(s[0]):
			ctx.errors.append("%s[%d]: expected [position, color]" % [p, i])
			continue
		if float(s[0]) < 0.0 or float(s[0]) > 1.0:
			ctx.errors.append("%s[%d]: position %s is outside 0..1" % [p, i, str(s[0])])
		_color(s[1], "%s[%d][1]" % [p, i], ctx)
	return x


static func _curve01(x, p: String, ctx: Dictionary, def: Dictionary):
	if not (x is Array) or x.is_empty():
		ctx.errors.append("%s: expected points over the particle's life [[t, v], ...]" % p)
		return null
	var prev := -INF
	for i in x.size():
		var k = x[i]
		var kp := "%s[%d]" % [p, i]
		if not (k is Array) or k.size() != 2 or not _is_num(k[0]) or not _is_num(k[1]):
			ctx.errors.append("%s: expected [t, v], got %s" % [kp, JSON.stringify(k)])
			continue
		if float(k[0]) < 0.0 or float(k[0]) > 1.0:
			ctx.errors.append("%s: t is %s; times run 0..1 across the particle's life, not seconds" % [kp, str(k[0])])
		if float(k[0]) < prev:
			ctx.errors.append("%s: points must be in time order" % kp)
		prev = float(k[0])
	return x


static func _input(x, p: String, ctx: Dictionary, def: Dictionary):
	if x is String:
		if x in BUILTIN_INPUTS or ctx.node_types.has(x):
			return x
		var known: Array = BUILTIN_INPUTS + ctx.node_types.keys()
		if x.contains("."):
			var base: String = x.get_slice(".", 0)
			var part: String = x.get_slice(".", 1)
			var base_type: String = "vec2" if base == "uv" else ctx.node_types.get(base, "")
			if base_type == "" or x.get_slice_count(".") != 2:
				ctx.errors.append("%s: \"%s\": \"%s\" is not a node above this one%s. Available here: %s" % [p, x, base, _suggest(base, known), ", ".join(known)])
				return null
			if not (part in part_names(base_type)):
				var why := "\"%s\" outputs one number and has no parts" % base if base_type == "float" else "\"%s\" has no part \"%s\"" % [base, part]
				var fix := "\"%s\"" % base if base_type == "float" else " or ".join(part_names(base_type).map(func(n): return "\"%s.%s\"" % [base, n]))
				ctx.errors.append("%s: \"%s\": %s. Write %s" % [p, x, why, fix])
				return null
			return x
		if x == ctx.get("current_node_id", ""):
			ctx.errors.append("%s: node \"%s\" cannot read itself. Available here: %s" % [p, x, ", ".join(known)])
			return null
		if ctx.get("all_node_ids", {}).has(x):
			ctx.errors.append("%s: node \"%s\" is defined below this one; a node reads only nodes above it, so move \"%s\" up" % [p, x, x])
			return null
		var hint := ""
		if def.get("type") == "color_input":
			hint = " A color is written \"#rrggbb\", [r, g, b] or a palette name such as \"$core\"."
		ctx.errors.append("%s: \"%s\" is not a node above this one%s. Available here: %s.%s" % [p, x, _suggest(x, known), ", ".join(known), hint])
		return null
	return _value(x, [], def, p, ctx, "a node id or a number")


static func part_names(type: String) -> Array:
	match type:
		"vec2":
			return ["x", "y"]
		"vec4":
			return ["r", "g", "b", "a"]
	return []


static func _lone_number(x) -> bool:
	if _is_num(x):
		return float(x) != 0.0
	if x is Dictionary and x.get("curve") is Array:
		for k in x["curve"]:
			if k is Array and k.size() >= 2 and _is_num(k[1]) and float(k[1]) != 0.0:
				return true
	return false


static func _typed(x, def: Dictionary, p: String, ctx: Dictionary):
	var t: String = def["type"]
	match t:
		"any":
			return x
		"number":
			if not _is_num(x):
				ctx.errors.append("%s: expected a number (this field cannot be a curve)" % p if x is Dictionary else "%s: expected a number, got %s" % [p, JSON.stringify(x)])
				return null
			_range_ok(float(x), def, p, ctx)
			return float(x)
		"int":
			if not _is_num(x) or float(x) != floor(float(x)):
				ctx.errors.append("%s: expected a whole number" % p)
				return null
			_range_ok(float(x), def, p, ctx)
			return int(x)
		"bool":
			if not (x is bool):
				ctx.errors.append("%s: expected true or false" % p)
				return null
			return x
		"string":
			if not (x is String):
				ctx.errors.append("%s: expected text" % p)
				return null
			return x
		"enum":
			if not (x in def["options"]):
				ctx.errors.append("%s: \"%s\" is not an option%s. Options: %s" % [p, str(x), _suggest(str(x), def["options"]), ", ".join(def["options"])])
				return null
			return x
		"ease":
			if not (x in Values.EASES):
				ctx.errors.append("%s: unknown ease \"%s\"%s. Eases: %s" % [p, str(x), _suggest_ease(str(x)), ", ".join(Values.EASES)])
				return null
			return x
		"value":
			return _value(x, [], def, p, ctx, "a number")
		"value2":
			return _value(x, [2], def, p, ctx, "a number or [x, y]")
		"value3":
			return _value(x, [3], def, p, ctx, "a number or [x, y, z]")
		"vec2":
			if _is_num(x):
				return [float(x), float(x)]
			if not _num_array(x, [2]):
				ctx.errors.append("%s: expected [x, y]" % p)
				return null
			return x
		"vec3":
			if not _num_array(x, [2, 3]):
				ctx.errors.append("%s: expected [x, y, z]" % p)
				return null
			return x if x.size() == 3 else [x[0], x[1], 0.0]
		"gravity":
			if _is_num(x):
				return float(x)
			if not _num_array(x, [2, 3]):
				ctx.errors.append("%s: expected a number or a vector" % p)
				return null
			return x if x.size() == 3 else [x[0], x[1], 0.0]
		"range":
			if _is_num(x):
				_range_ok(float(x), def, p, ctx)
				return [float(x), float(x)]
			if not _num_array(x, [2]):
				ctx.errors.append("%s: expected [min, max] or one number" % p)
				return null
			_range_ok(float(x[0]), def, p, ctx)
			_range_ok(float(x[1]), def, p, ctx)
			if float(x[0]) > float(x[1]):
				ctx.errors.append("%s: min %s is above max %s: write [min, max]" % [p, str(x[0]), str(x[1])])
			return x
		"color":
			return _color(x, p, ctx)
		"color_value":
			return _color_value(x, p, ctx)
		"gradient":
			return _gradient(x, p, ctx)
		"gradient_or_color":
			if x is Array and not x.is_empty() and x[0] is Array:
				return _gradient(x, p, ctx)
			return _color(x, p, ctx)
		"curve01":
			return _curve01(x, p, ctx, def)
		"input":
			return _input(x, p, ctx, def)
		"color_input":
			if x is String and not Values.is_palette_ref(x) and not Values.is_hex(x):
				return _input(x, p, ctx, def)
			if _is_num(x):
				return float(x)
			if x is Dictionary and x.get("curve") is Array and not x["curve"].is_empty() and x["curve"][0] is Array and x["curve"][0].size() >= 2 and _is_num(x["curve"][0][1]):
				return _value(x, [], def, p, ctx, "a number")
			return _color_value(x, p, ctx)
		"uv":
			if x is String and x == "uv":
				return x
			if x is String and ctx.node_types.has(x):
				if ctx.node_types[x] != "vec2":
					ctx.errors.append("%s: node \"%s\" outputs %s, not UVs. Use a node that outputs UVs (scroll without a texture, uv_transform, polar, distort) or \"uv\"." % [
						p, x, "color" if ctx.node_types[x] == "vec4" else "a number",
					])
					return null
				return x
			if x is String and x == ctx.get("current_node_id", ""):
				ctx.errors.append("%s: node \"%s\" cannot read itself; write \"uv\" or a node above it" % [p, x])
				return null
			if x is String and ctx.get("all_node_ids", {}).has(x):
				ctx.errors.append("%s: node \"%s\" is defined below this one; a node reads only nodes above it, so move \"%s\" up" % [p, x, x])
				return null
			ctx.errors.append("%s: expected \"uv\" or the id of a node above this one that outputs UVs, got %s" % [p, JSON.stringify(x)])
			return null
		"asset":
			if not (x is String) or not ctx.assets.has(x):
				ctx.errors.append("%s: no asset named \"%s\"%s. Assets: %s" % [
					p, str(x), _suggest(str(x), ctx.assets.keys()),
					", ".join(ctx.assets.keys()) if not ctx.assets.is_empty() else "(none: add it to the spec's assets or to assets.json)",
				])
				return null
			if ctx.assets[x].has("_missing"):
				var missing: String = ctx.assets[x]["_missing"]
				if not (missing in ctx.errors):
					ctx.errors.append(missing)
				return null
			return x
		"position":
			if _lone_number(x):
				ctx.errors.append("%s: write every axis: %s" % [p, "[x, y] in pixels" if ctx.space == "2d" else "[x, y, z] in meters"])
				return null
			if ctx.space == "2d":
				return _value(x, [2], def, p, ctx, "[x, y] in pixels (this is a 2D effect)")
			return _value(x, [3], def, p, ctx, "[x, y, z] in meters (this is a 3D effect)")
		"rotation":
			if ctx.space == "2d":
				return _value(x, [], def, p, ctx, "degrees (one number: this is a 2D effect)")
			if _lone_number(x):
				ctx.errors.append("%s: a 3D rotation is [x, y, z] in degrees; one number does not say which axis" % p)
				return null
			return _value(x, [3], def, p, ctx, "degrees as [x, y, z]")
		"scale":
			return _value(x, [2] if ctx.space == "2d" else [3], def, p, ctx, "a number or [x, y] (this is a 2D effect)" if ctx.space == "2d" else "a number or [x, y, z] (this is a 3D effect)")
		"palette":
			if not (x is Dictionary):
				ctx.errors.append("%s: expected {name: color}" % p)
				return null
			for name in x:
				if Values.parse_color(x[name]) == null:
					ctx.errors.append("%s.%s: expected a color literal (\"#rrggbb\" or [r, g, b])" % [p, name])
			return x
		"assets":
			if not (x is Dictionary):
				ctx.errors.append("%s: expected {name: path}" % p)
				return null
			return x
		"glow":
			return _dict_fields(x, ctx.cat["glow"], p, ctx)
		"glow_scale":
			if not (x is Dictionary):
				ctx.errors.append("%s: expected an object" % p)
				return null
			for k in x:
				if not (k in ["intensity", "strength", "bloom", "threshold"]) or not _is_num(x[k]):
					ctx.errors.append("%s.%s: expected a number for intensity, strength, bloom or threshold" % [p, k])
			return x
		"grade":
			return _dict_fields(x, ctx.cat["grade"], p, ctx)
		"preview":
			return _dict_fields(x, ctx.cat["preview"], p, ctx)
		"events":
			return _events(x, p, ctx)
		"layers":
			return _layers(x, p, ctx)
		"mesh":
			return _mesh(x, p, ctx)
		"material":
			return _material(x, p, ctx)
		"nodes":
			return _nodes(x, p, ctx)
		"path":
			return _path(x, p, ctx)
		"motion":
			return Motion.check_motion(_dict_fields(x, ctx.cat["motion"], p, ctx), p, ctx)
		"anchors":
			return Motion.check_anchors(x, p, ctx)
		"anchor":
			return Motion.check_anchor_ref(x, p, ctx)
		"position_or_anchor":
			if x is String:
				return Points.check_ref(x, p, ctx)
			return _typed(x, {"type": "position"}, p, ctx)
		"point":
			return Points.check_ref(x, p, ctx)
		"points":
			return Points.check_points(x, p, ctx)
		"span":
			return Points.check_span(_dict_fields(x, ctx.cat["span"], p, ctx), p, ctx)
		"sustain":
			return _dict_fields(x, ctx.cat["sustain"], p, ctx)
		"path_points":
			if not (x is Array) or x.size() < 2:
				ctx.errors.append("%s: expected at least two [t, position] keys" % p)
				return null
			var n := 2 if ctx.space == "2d" else 3
			for i in x.size():
				var k = x[i]
				if not (k is Array) or k.size() != 2 or not _is_num(k[0]) or not _num_array(k[1], [n]):
					ctx.errors.append("%s[%d]: expected [t, %s]" % [p, i, "[x, y]" if n == 2 else "[x, y, z]"])
			return x
		"direction":
			return _dict_fields(x, ctx.cat["direction"], p, ctx)
		"style_rules":
			return _dict_fields(x, ctx.cat["style_rules"], p, ctx)
		"roles":
			return _dict_fields(x, ctx.cat["roles"], p, ctx)
		"role_rule":
			return _dict_fields(x, ctx.cat["role_rule"], p, ctx)
		"kit":
			return _dict_fields(x, ctx.cat["kit"], p, ctx)
		"passes":
			return _kind_list(x, p, ctx, "passes", "pass")
		"kit_texture":
			return _kit_texture(x, p, ctx)
		"enum_list":
			if not (x is Array):
				ctx.errors.append("%s: expected a list of %s" % [p, ", ".join(def.get("options", []))])
				return null
			for i in x.size():
				if not (x[i] in def.get("options", [])):
					ctx.errors.append("%s[%d]: \"%s\" is not an option%s. Options: %s" % [p, i, str(x[i]), _suggest(str(x[i]), def.get("options", [])), ", ".join(def.get("options", []))])
			return x
	ctx.errors.append("%s: the catalog names an unknown type \"%s\"" % [p, t])
	return null


static func _dict_fields(x, defs: Dictionary, p: String, ctx: Dictionary):
	if not (x is Dictionary):
		ctx.errors.append("%s: expected an object" % p)
		return null
	return _fields(x, defs, p, ctx)


static func _kind_list(x, p: String, ctx: Dictionary, section: String, key: String):
	if not (x is Array):
		ctx.errors.append("%s: expected a list" % p)
		return null
	var out := []
	var kinds: Dictionary = ctx.cat[section]
	for i in x.size():
		var e = x[i]
		var ep := "%s[%d]" % [p, i]
		if not (e is Dictionary) or not (e.get(key) is String):
			ctx.errors.append("%s: expected an object with a \"%s\" (%s)" % [ep, key, ", ".join(kinds.keys())])
			continue
		if not kinds.has(e[key]):
			ctx.errors.append("%s.%s: unknown %s \"%s\"%s. Options: %s" % [ep, key, key, e[key], _suggest(e[key], kinds.keys()), ", ".join(kinds.keys())])
			continue
		var n := _fields(e, kinds[e[key]]["fields"], ep, ctx, [key])
		n[key] = e[key]
		out.append(n)
	return out


static func _kit_texture(x, p: String, ctx: Dictionary):
	var entry = {"path": x} if x is String else x
	if not (entry is Dictionary) or not (entry.get("path") is String):
		ctx.errors.append("%s: expected a path to an image, or {\"path\": ..., \"tiles\", \"srgb\", \"filter\"}" % p)
		return null
	var name: String = p.get_slice(".", p.get_slice_count(".") - 1)
	var kit_def: Dictionary = ctx.cat.get("kit", {}).get(name, {})
	var e := _fields(entry, ctx.cat["asset_manifest"]["asset"], p, ctx)
	if not entry.has("tiles"):
		e["tiles"] = kit_def.get("tiles", "both")
	if not entry.has("srgb"):
		e["srgb"] = kit_def.get("srgb", false)
	e["kind"] = "texture"
	e["path"] = resolve_path(e.get("path", ""), ctx.dir)
	if not FileAccess.file_exists(e["path"]) and not ResourceLoader.exists(e["path"]):
		ctx.errors.append("%s: file not found: %s" % [p, e["path"]])
	return e


static func _kit_assets(ctx: Dictionary) -> void:
	var kit: Dictionary = ctx.cat.get("kit", {})
	for name in kit:
		if kit[name].get("type") != "kit_texture":
			continue
		ctx.assets[KIT_PREFIX + name] = {
			"path": KIT_DIR.path_join(name + ".png"), "kind": "texture", "tiles": kit[name].get("tiles", "both"),
			"srgb": kit[name].get("srgb", false), "filter": "linear", "_kit": name,
		}


static func _reserved_asset(name, where: String, ctx: Dictionary) -> bool:
	if str(name).begins_with(KIT_PREFIX):
		ctx.errors.append("%s: names that start with \"%s\" are kit textures, which the style picks; give this asset another name" % [where, KIT_PREFIX])
		return true
	return false


static func _events(x, p: String, ctx: Dictionary):
	if not (x is Array):
		ctx.errors.append("%s: expected a list" % p)
		return null
	var out := []
	var kinds: Dictionary = ctx.cat["events"]
	for i in x.size():
		var e = x[i]
		var ep := "%s[%d]" % [p, i]
		if not (e is Dictionary) or not (e.get("type") is String):
			ctx.errors.append("%s: expected an object with a type (%s)" % [ep, ", ".join(kinds.keys())])
			continue
		if not kinds.has(e["type"]):
			ctx.errors.append("%s.type: unknown event \"%s\"%s. Events: %s" % [ep, e["type"], _suggest(e["type"], kinds.keys()), ", ".join(kinds.keys())])
			continue
		var n := _fields(e, kinds[e["type"]]["fields"], ep, ctx, ["type"])
		n["type"] = e["type"]
		n["_index"] = i
		out.append(n)
	return out


static func _layers(x, p: String, ctx: Dictionary):
	if not (x is Array) or x.is_empty():
		ctx.errors.append("%s: expected a list with at least one layer" % p)
		return null
	if Budget.too_many(x, p, ctx):
		return null
	var out := []
	var kinds: Dictionary = ctx.cat["layers"]
	var seen_ids := {}
	for i in x.size():
		var l = x[i]
		var lp := "%s[%d]" % [p, i]
		if not (l is Dictionary) or not (l.get("type") is String):
			ctx.errors.append("%s: expected an object with a type (%s)" % [lp, ", ".join(kinds.keys())])
			continue
		if not kinds.has(l["type"]):
			ctx.errors.append("%s.type: unknown layer type \"%s\"%s. Layer types: %s" % [lp, l["type"], _suggest(l["type"], kinds.keys()), ", ".join(kinds.keys())])
			continue
		if kinds[l["type"]].get("space", ctx.space) != ctx.space:
			ctx.errors.append("%s.type: a %s layer needs a %s effect" % [lp, l["type"], kinds[l["type"]]["space"]])
			continue
		var defs: Dictionary = ctx.cat["layer_common"].duplicate()
		defs.merge(kinds[l["type"]]["fields"])
		ctx.node_types = {}
		ctx["material_space"] = kinds[l["type"]].get("material_space", ctx.space)
		var n := _fields(l, defs, lp, ctx)
		ctx.erase("material_space")
		n["type"] = l["type"]
		n["_index"] = i
		if not n.has("id"):
			n["id"] = "%s_%d" % [l["type"], i]
		if seen_ids.has(n["id"]):
			ctx.errors.append("%s.id: \"%s\" is used by another layer" % [lp, n["id"]])
		seen_ids[n["id"]] = true
		if not n.has("life"):
			var one_shot: bool = l["type"] == "burst" and float(n.get("rate", 0.0)) <= 0.0
			n["life"] = 0.0 if one_shot else max(ctx.duration - float(n.get("start", 0.0)), 0.0)
		if l["type"] == "burst" and n.get("shape") == "texture" and not n.has("texture"):
			ctx.errors.append("%s.texture: required when shape is \"texture\"" % lp)
		out.append(n)
	BurstCheck.check(x, out, p, ctx)
	return out


static func _mesh(x, p: String, ctx: Dictionary):
	var kinds: Dictionary = ctx.cat["meshes"]
	var m := {}
	if x is String:
		var s: String = x
		if s.begins_with("arc_") and s.substr(4).is_valid_float():
			m = {"shape": "arc", "angle": s.substr(4).to_float()}
		elif s == "cone":
			m = {"shape": "cylinder", "radius_top": 0.0}
		elif kinds.has(s) and s != "asset":
			m = {"shape": s}
		elif ctx.assets.has(s):
			m = {"shape": "asset", "asset": s}
		else:
			ctx.errors.append("%s: unknown mesh \"%s\"%s. Meshes: %s, \"arc_<degrees>\", \"cone\", or an asset name. For options write {\"shape\": \"arc\", \"angle\": 140, ...}" % [
				p, s, _suggest(s, kinds.keys()), ", ".join(kinds.keys()),
			])
			return null
	elif x is Dictionary and x.get("shape") is String:
		m = x
		if m["shape"] == "cone":
			m = m.duplicate()
			m["shape"] = "cylinder"
			if not m.has("radius_top"):
				m["radius_top"] = 0.0
	else:
		ctx.errors.append("%s: expected a mesh name or {\"shape\": ...}" % p)
		return null
	if not kinds.has(m["shape"]):
		ctx.errors.append("%s.shape: unknown mesh \"%s\"%s. Meshes: %s" % [p, m["shape"], _suggest(m["shape"], kinds.keys()), ", ".join(kinds.keys())])
		return null
	var kind: Dictionary = kinds[m["shape"]]
	if kind.has("space") and kind["space"] != ctx.space:
		ctx.errors.append("%s: a %s mesh needs a %s effect" % [p, m["shape"], kind["space"]])
		return null
	var out := _fields(m, kind["fields"], p, ctx, ["shape"])
	out["shape"] = m["shape"]
	if out["shape"] in ["arc", "ring"] and float(out.get("inner", 0.0)) >= float(out.get("outer", 1.0)):
		ctx.errors.append("%s: inner must be smaller than outer" % p)
	if out["shape"] == "asset" and out.has("asset") and ctx.assets.get(out["asset"], {}).get("kind") != "mesh":
		ctx.errors.append("%s.asset: \"%s\" is not a mesh asset" % [p, out["asset"]])
	elif out["shape"] == "asset" and out.has("asset"):
		var mesh_path: String = ctx.assets[out["asset"]].get("path", "")
		var ext := mesh_path.get_extension().to_lower()
		if not (ext in ["glb", "gltf", "tres", "res", "mesh"]) and not FileAccess.file_exists(mesh_path + ".import"):
			ctx.errors.append("%s.asset: \"%s\" (%s) cannot be loaded as it is: a .%s mesh must be imported by the Godot editor first. A .glb or .gltf file loads directly." % [p, out["asset"], mesh_path, ext])
	return out


static func _path(x, p: String, ctx: Dictionary):
	var kinds: Dictionary = ctx.cat["paths"]
	if not (x is Dictionary) or not (x.get("type") is String) or not kinds.has(x["type"]):
		var got := "got %s" % JSON.stringify(x)
		if x is Dictionary and x.has("type"):
			got = "\"type\" is %s%s" % [JSON.stringify(x["type"]), _suggest(str(x["type"]), kinds.keys())]
		ctx.errors.append("%s: expected {\"type\": %s, ...}; %s" % [p, " | ".join(kinds.keys().map(func(k): return "\"" + k + "\"")), got.left(160)])
		return null
	var out := _fields(x, kinds[x["type"]]["fields"], p, ctx, ["type"])
	out["type"] = x["type"]
	return out


static func _material(x, p: String, ctx: Dictionary):
	if not (x is Dictionary):
		ctx.errors.append("%s: expected an object" % p)
		return null
	ctx.node_types = {}
	var defs: Dictionary = ctx.cat["material"]
	var out := {}
	for key in x:
		if not defs.has(key) and not str(key).begins_with("_") and key != "comment":
			ctx.errors.append("%s: unknown field%s. Allowed: %s" % [_join(p, key), _suggest(key, defs.keys()), ", ".join(defs.keys())])
	out["nodes"] = _nodes(x.get("nodes", []), _join(p, "nodes"), ctx)
	if out["nodes"] == null:
		out["nodes"] = []
	for key in defs:
		if key == "nodes":
			continue
		var def: Dictionary = defs[key]
		var kp := _join(p, key)
		if x.has(key):
			if def.has("space") and def["space"] != ctx.space:
				ctx.errors.append("%s: only valid in a %s effect" % [kp, def["space"]])
				continue
			var v = _typed(x[key], def, kp, ctx)
			if v != null:
				out[key] = v
		elif def.has("default") and not (def.has("space") and def["space"] != ctx.space):
			out[key] = default_of(def, ctx.space)
	if not out.has("alpha"):
		out["alpha"] = 1.0
		for i in range(out["nodes"].size() - 1, -1, -1):
			if out["nodes"][i]["_out"] == "float":
				out["alpha"] = out["nodes"][i]["id"]
				break
	return out


static func node_def(op: String, ctx_or_spec: Dictionary) -> Dictionary:
	var cat := catalog()
	if cat["nodes"].has(op):
		return cat["nodes"][op]
	var custom: Dictionary = ctx_or_spec.get("custom_nodes", ctx_or_spec.get("_custom_nodes", {}))
	return custom.get(op, {})


static func _nodes(x, p: String, ctx: Dictionary):
	if not (x is Array):
		ctx.errors.append("%s: expected a list of nodes" % p)
		return null
	var out := []
	var ops: Array = ctx.cat["nodes"].keys() + ctx.custom_nodes.keys()
	var all_ids := {}
	for i in x.size():
		if x[i] is Dictionary:
			all_ids[x[i].get("id", "n%d" % i)] = true
	ctx["all_node_ids"] = all_ids
	for i in x.size():
		var n = x[i]
		var np := "%s[%d]" % [p, i]
		if not (n is Dictionary) or not (n.get("op") is String):
			ctx.errors.append("%s: expected an object with an op (%s)" % [np, ", ".join(ops)])
			continue
		var op: String = n["op"]
		if not (op in ops):
			ctx.errors.append("%s.op: unknown node \"%s\"%s. Nodes: %s" % [np, op, _suggest(op, ops), ", ".join(ops)])
			continue
		var def := node_def(op, ctx)
		var drawn_in: String = ctx.get("material_space", ctx.space)
		if def.get("space", drawn_in) != drawn_in:
			ctx.errors.append("%s.op: \"%s\" works only in a %s material%s" % [np, op, def["space"], " (a screen layer's material is drawn in 2D)" if drawn_in != ctx.space else ""])
		var id = n.get("id", "n%d" % i)
		if not (id is String) or not _is_ident(id):
			ctx.errors.append("%s.id: %s is not a valid id: use lowercase letters, digits and _, starting with a letter, 32 characters at most" % [np, JSON.stringify(id)])
			id = "n%d" % i
		if id in BUILTIN_INPUTS or ctx.node_types.has(id):
			ctx.errors.append("%s.id: \"%s\" is already taken" % [np, id])
		ctx["current_node_id"] = id
		var norm := _fields(n, def["params"], np, ctx, ["op", "id"])
		ctx["current_node_id"] = ""
		norm["op"] = op
		norm["id"] = id
		norm["_out"] = _node_out(op, def, norm, ctx)
		if ctx.custom_nodes.has(op):
			var reason := "%s uses the project's own shader node \"%s\"" % [np, op]
			if not (reason in ctx.godot_only):
				ctx.godot_only.append(reason)
		ctx.node_types[id] = norm["_out"]
		out.append(norm)
	return out


static func _is_ident(s: String) -> bool:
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


static func _is_colorish(v, ctx: Dictionary) -> bool:
	if v is String:
		if Values.is_palette_ref(v) or Values.is_hex(v):
			return true
		return ctx.node_types.get(v, "float") == "vec4"
	if v is Array:
		return true
	if v is Dictionary and v.has("curve") and v["curve"] is Array and not v["curve"].is_empty():
		var first = v["curve"][0]
		return first is Array and first.size() >= 2 and not _is_num(first[1])
	return false


static func _node_out(op: String, def: Dictionary, n: Dictionary, ctx: Dictionary) -> String:
	var o: String = def.get("out", "float")
	match o:
		"by_channel":
			return "vec4" if n.get("channel") == "rgba" else "float"
		"scroll":
			if n.has("texture"):
				return "vec4" if n.get("channel") == "rgba" else "float"
			return "vec2"
		"mix":
			return "vec4" if _is_colorish(n.get("a"), ctx) or _is_colorish(n.get("b"), ctx) else "float"
	return o


static func _check_times(spec: Dictionary, ctx: Dictionary) -> void:
	var duration := float(spec.get("duration", 1.0))
	var layers = spec.get("layers")
	if layers is Array:
		for l in layers:
			var i: int = l.get("_index", 0)
			var start := float(l.get("start", 0.0))
			var life := float(l.get("life", 0.0))
			if start >= duration:
				ctx.errors.append("layers[%d].start: %s is at or after the effect's end (%s s): the layer would never show" % [i, str(start), str(duration)])
				continue
			if l["type"] != "burst" and start + life > duration + 0.0001:
				ctx.warnings.append("layers[%d]: start + life = %s s runs past the effect's end (%s s) and is cut there" % [i, str(start + life), str(duration)])
			if l["type"] != "burst" and life <= 0.0:
				ctx.errors.append("layers[%d].life: must be above 0" % i)
			if l["type"] == "burst" and float(l.get("rate", 0.0)) > 0.0 and life <= 0.0:
				ctx.errors.append("layers[%d].life: a burst with a rate needs a life (the time it emits for)" % i)
	for e in spec.get("events", []):
		if float(e.get("at", 0.0)) > duration:
			ctx.errors.append("events[%d].at: %s is after the effect's end (%s s)" % [e.get("_index", 0), str(e["at"]), str(duration)])


static func play_duration(spec: Dictionary) -> float:
	var d := effect_end(spec)
	for e in spec.get("events", []):
		if e["type"] == "hit_stop":
			d += float(e.get("duration", 0.0))
	return d


static func effect_end(spec: Dictionary) -> float:
	var end := float(spec.get("duration", 1.0))
	if spec.get("loop", false):
		return end
	var duration := end
	for l in spec.get("layers", []):
		if l["type"] != "burst" or not l.get("enabled", true):
			continue
		var lifetime = l.get("lifetime", [0.0, 0.0])
		var longest: float = (float(lifetime[1]) if (lifetime is Array and lifetime.size() > 1) else 0.0) + float(l.get("_parent_life", 0.0))
		var last_birth: float = min(float(l.get("start", 0.0)) + float(l.get("life", 0.0)), duration)
		end = max(end, last_birth + longest)
	return end


static func effect_time(spec: Dictionary, play_t: float) -> float:
	var holds := []
	for e in spec.get("events", []):
		if e["type"] == "hit_stop":
			holds.append([float(e["at"]), float(e.get("duration", 0.0))])
	holds.sort_custom(func(a, b): return a[0] < b[0])
	var t := play_t
	var shift := 0.0
	for h in holds:
		var begin: float = h[0] + shift
		if t <= begin:
			break
		if t < begin + h[1]:
			return h[0]
		shift += h[1]
	return t - shift
