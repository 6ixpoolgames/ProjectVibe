extends RefCounted

const Spec := preload("spec.gd")
const Values := preload("values.gd")

const LIB_PATH := "res://addons/maneki_vfx/runtime/shaders/nodes.gdshaderinc"
const SHAPES := ["circle", "ring", "crescent", "star", "diamond", "box", "streak", "rays", "glow"]
const MATH_OPS := ["multiply", "add", "subtract", "min", "max", "pow", "screen"]

static var _lib_cache: String = ""


static func library() -> String:
	if _lib_cache == "":
		_lib_cache = FileAccess.get_file_as_string(LIB_PATH)
	return _lib_cache


static func _lit(x) -> String:
	var s := "%.6f" % float(x)
	return s


static func _lit2(a) -> String:
	if a is Array and a.size() >= 2:
		return "vec2(%s, %s)" % [_lit(a[0]), _lit(a[1])]
	return "vec2(%s)" % _lit(a)


static func _coerce(expr: String, from_type: String, to_type: String) -> String:
	if from_type == to_type:
		return expr
	match [from_type, to_type]:
		["float", "vec2"]:
			return "vec2(%s)" % expr
		["float", "vec4"]:
			return "vec4(vec3(%s), 1.0)" % expr
		["vec2", "float"]:
			return "%s.x" % expr
		["vec2", "vec4"]:
			return "vec4(%s, 0.0, 1.0)" % expr
		["vec4", "float"]:
			return "%s.r" % expr
		["vec4", "vec2"]:
			return "%s.rg" % expr
	return expr


static func _uniform(ctx: Dictionary, name: String, type: String, value) -> String:
	ctx.uniforms[name] = {"type": type, "value": value}
	return name


static func _input(ctx: Dictionary, v, want: String, uniform_name: String) -> String:
	if v is String and not Values.is_palette_ref(v) and not Values.is_hex(v):
		match v:
			"uv":
				return _coerce("uv", "vec2", want)
			"life":
				return _coerce("u_life", "float", want)
			"time":
				return _coerce("u_time", "float", want)
		if v.contains("."):
			var base: String = v.get_slice(".", 0)
			var var_name := "uv" if base == "uv" else "n_" + base
			return _coerce("%s.%s" % [var_name, v.get_slice(".", 1)], "float", want)
		return _coerce("n_" + v, ctx.types.get(v, "float"), want)
	if want == "vec4":
		if v is float or v is int or _is_number_curve(v):
			return "vec4(vec3(%s), 1.0)" % _uniform(ctx, uniform_name, "float", v)
		return _uniform(ctx, uniform_name, "color", v)
	if want == "vec2":
		return _uniform(ctx, uniform_name, "vec2", v)
	return _uniform(ctx, uniform_name, "float", v)


static func _is_number_curve(v) -> bool:
	if not Values.is_curve(v) or not (v["curve"] is Array) or v["curve"].is_empty():
		return false
	var first = v["curve"][0]
	return first is Array and first.size() >= 2 and (first[1] is float or first[1] is int)


static func _texture(ctx: Dictionary, asset: String) -> String:
	for existing in ctx.textures:
		if ctx.textures[existing] == asset:
			return existing
	var name := "u_tex_%d" % ctx.textures.size()
	ctx.textures[name] = asset
	return name


static func _channel(sample: String, channel: String) -> String:
	match channel:
		"rgba":
			return sample
		"luma":
			return "mvfx_luma(%s)" % sample
	return "%s.%s" % [sample, channel]


static func _node(ctx: Dictionary, n: Dictionary) -> void:
	var id: String = n["id"]
	var op: String = n["op"]
	var out_type: String = n.get("_out", "float")
	var u := "u_n%d_" % ctx.types.size()
	var uv: String = "uv"
	if n.has("uv") and n["uv"] != "uv":
		uv = "n_" + str(n["uv"])
	var expr := ""
	match op:
		"noise":
			expr = "mvfx_noise(%s, %s, %s * u_time, %s, %s)" % [uv, _input(ctx, n["scale"], "vec2", u + "scale"), _lit2(n["speed"]), _lit(n["octaves"]), _lit(n["seed"])]
		"voronoi":
			expr = "mvfx_voronoi(%s, %s, %s * u_time, %s, %s)" % [uv, _input(ctx, n["scale"], "vec2", u + "scale"), _lit2(n["speed"]), _lit(n["jitter"]), _lit(n["seed"])]
		"texture":
			expr = _channel("texture(%s, %s)" % [_texture(ctx, n["texture"]), uv], n["channel"])
		"scroll":
			var moved := "mvfx_scroll(%s, %s, %s, u_time)" % [uv, _lit2(n["scale"]), _lit2(n["speed"])]
			if n.has("texture"):
				expr = _channel("texture(%s, %s)" % [_texture(ctx, n["texture"]), moved], n["channel"])
			else:
				expr = moved
		"uv_transform":
			expr = "mvfx_uv_transform(%s, %s, %s, %s, %s)" % [
				uv, _input(ctx, n["scale"], "vec2", u + "scale"),
				_input(ctx, n["offset"], "vec2", u + "offset"),
				_input(ctx, n["rotate"], "float", u + "rotate"), _lit2(n["pivot"]),
			]
		"polar":
			expr = "mvfx_polar(%s, %s, %s, %s)" % [uv, _lit2(n["center"]), _lit(n["radial_scale"]), _lit(n["angular_scale"])]
		"distort":
			expr = "mvfx_distort(%s, %s, %s)" % [uv, _input(ctx, n["by"], "vec2", u + "by"), _input(ctx, n["amount"], "float", u + "amount")]
		"combine":
			expr = "vec2(%s, %s)" % [_input(ctx, n["x"], "float", u + "x"), _input(ctx, n["y"], "float", u + "y")]
		"erode":
			expr = "mvfx_erode(%s, %s, %s * u_edge_soft)" % [_input(ctx, n["in"], "float", u + "in"), _input(ctx, n["amount"], "float", u + "amount"), _input(ctx, n["softness"], "float", u + "softness")]
		"mask":
			var x := uv + ".x"
			if n["axis"] == "v":
				x = uv + ".y"
			elif n["axis"] == "radial":
				x = "length(%s - 0.5) * 2.0" % uv
			expr = "mvfx_mask(%s, %s, %s, %s * u_edge_soft, %s * u_edge_soft)" % [
				x, _input(ctx, n["start"], "float", u + "start"), _input(ctx, n["end"], "float", u + "end"),
				_input(ctx, n["feather_start"], "float", u + "feather_start"),
				_input(ctx, n["feather_end"], "float", u + "feather_end"),
			]
		"shape":
			expr = "mvfx_shape(%s, %s, %s, %s, %s * u_edge_soft, %s, %s, %s)" % [
				uv, _lit(SHAPES.find(n["shape"])), _input(ctx, n["radius"], "float", u + "radius"),
				_input(ctx, n["thickness"], "float", u + "thickness"),
				_input(ctx, n["softness"], "float", u + "softness"), _lit(n["points"]),
				_input(ctx, n["offset"], "vec2", u + "offset"), _lit(n["seed"]),
			]
		"flipbook":
			expr = _channel(_flipbook(ctx, n, uv, u), n["channel"])
		"depth_fade":
			if ctx.space == "3d":
				ctx.depth = true
				expr = "mvfx_depth_fade(mvfx_scene_depth, mvfx_surface_depth, %s, %s)" % [_input(ctx, n["distance"], "float", u + "distance"), _input(ctx, n["near"], "float", u + "near")]
			else:
				expr = "1.0"
		"fresnel":
			var power := _input(ctx, n["power"], "float", u + "power")
			if ctx.space == "3d":
				expr = "mvfx_fresnel(dot(normalize(NORMAL), normalize(VIEW)), %s)" % power
			else:
				expr = "mvfx_fresnel_2d(uv, %s)" % power
		"gradient_map":
			ctx.gradients["u_grad_" + id] = n["gradient"]
			expr = "texture(u_grad_%s, vec2(clamp(%s, 0.008, 0.992), 0.5))" % [id, _input(ctx, n["in"], "float", u + "in")]
		"remap":
			expr = "mvfx_remap(%s, %s, %s, %s, %s)" % [_input(ctx, n["in"], "float", u + "in"), _lit2(n["from"]), _lit2(n["to"]), _input(ctx, n["power"], "float", u + "power"), "1.0" if n["clamp"] else "0.0"]
		"posterize":
			expr = "mvfx_posterize(%s, %s)" % [_input(ctx, n["in"], "float", u + "in"), _lit(n["steps"])]
		"math":
			expr = "mvfx_math(%s, %s, %s)" % [_lit(MATH_OPS.find(n.get("fn", "multiply"))), _input(ctx, n["a"], "float", u + "a"), _input(ctx, n["b"], "float", u + "b")]
		"mix":
			var fn := "mvfx_mix4" if out_type == "vec4" else "mvfx_mix"
			expr = "%s(%s, %s, %s)" % [fn, _input(ctx, n["a"], out_type, u + "a"), _input(ctx, n["b"], out_type, u + "b"), _input(ctx, n["t"], "float", u + "t")]
		_:
			var def: Dictionary = ctx.custom.get(op, {})
			if def.is_empty():
				expr = "0.0"
			else:
				if not (def["include"] in ctx.includes):
					ctx.includes.append(def["include"])
				var args := []
				for name in def["order"]:
					var pdef: Dictionary = def["params"][name]
					if pdef["type"] == "asset":
						args.append(_texture(ctx, n[name]))
						continue
					var want := "float"
					match pdef["type"]:
						"uv", "value2":
							want = "vec2"
						"color_value":
							want = "vec4"
					args.append(_input(ctx, n.get(name, pdef.get("default", 0.0)), want, u + name))
				expr = "%s(%s)" % [def["fn"], ", ".join(args)]
	ctx.lines.append("\t%s n_%s = %s;" % [out_type, id, expr])
	ctx.types[id] = out_type


static func _flipbook(ctx: Dictionary, n: Dictionary, uv: String, u: String) -> String:
	var tiles: Array = n["tiles"]
	var frames := int(n["frames"])
	if frames <= 0:
		frames = maxi(int(tiles[0]), 1) * maxi(int(tiles[1]), 1)
	var start := _input(ctx, n["start"], "float", u + "start")
	var frame := ""
	var wrap := "1.0"
	if float(n["fps"]) > 0.0:
		frame = "%s + u_time * %s" % [start, _lit(n["fps"])]
	else:
		var span := float(frames) * float(n["loops"])
		frame = "%s + min(u_life * %s, %s)" % [start, _lit(span), _lit(span - 0.001)]
		wrap = "1.0" if float(n["loops"]) > 1.0 else "0.0"
	return "mvfx_flipbook(%s, %s, %s, %s, %s, %s, %s)" % [_texture(ctx, n["texture"]), uv, _lit2(tiles), _lit(frames), frame, wrap, "1.0" if n["blend"] else "0.0"]


static func compile(material: Dictionary, spec: Dictionary, options: Dictionary = {}) -> Dictionary:
	var space: String = options.get("space", spec.get("space", "3d"))
	var mode: String = options.get("mode", "surface")
	var ctx := {
		"space": space, "lines": [], "types": {}, "uniforms": {}, "textures": {}, "gradients": {},
		"custom": spec.get("_custom_nodes", {}), "includes": [], "depth": false,
	}
	for n in material.get("nodes", []):
		_node(ctx, n)
	var extra := _frame(ctx, mode, space)
	if space == "3d" and mode == "surface" and not (options.get("gpu", {}) as Dictionary).is_empty():
		extra["gpu"] = options["gpu"]
	if space == "3d" and mode == "surface" and options.has("beam"):
		extra["beam"] = options["beam"]
		extra["uniforms"] = str(extra.get("uniforms", "")) + _beam_block(options["beam"])

	var color_expr := _input(ctx, material.get("color", "$primary"), "vec4", "u_color")
	var alpha_expr := _input(ctx, material.get("alpha", 1.0), "float", "u_alpha")
	ctx.uniforms["u_emission"] = {"type": "float", "value": material.get("emission", 1.0)}

	var decl := PackedStringArray()
	# Curves over the layer's life are compiled into the shader as functions of u_life (a ProjectBase fork change): the CPU no
	# longer evaluates and uploads them every frame. A macro keeps the name, so the node code that reads it is unchanged.
	var baked := PackedStringArray()
	for name in ctx.uniforms.keys():
		var entry: Dictionary = ctx.uniforms[name]
		if not _bakeable(entry):
			continue
		baked.append(name)
		if baked.size() == 1 and not extra.has("gpu") and not extra.has("beam"):
			decl.append(CURVE_EASE)
		decl.append(_curve_function(name + "_curve", entry.type, entry.value))
		if name == "u_emission":
			decl.append("uniform float u_emission_k = 1.0;")
			decl.append("#define u_emission (u_emission_curve(u_life) * u_emission_k)")
		else:
			decl.append("#define %s %s_curve(u_life)" % [name, name])
		ctx.uniforms.erase(name)
	for name in ctx.uniforms:
		var t: String = ctx.uniforms[name]["type"]
		decl.append("uniform %s %s;" % ["vec4" if t == "color" else t, name])
	var assets: Dictionary = spec.get("_assets", {})
	for name in ctx.textures:
		var a: Dictionary = assets.get(ctx.textures[name], {})
		var hints := PackedStringArray()
		if a.get("srgb", false):
			hints.append("source_color")
		hints.append("filter_nearest" if a.get("filter", "linear") == "nearest" else "filter_linear_mipmap")
		hints.append("repeat_disable" if a.get("tiles", "both") == "none" else "repeat_enable")
		decl.append("uniform sampler2D %s : %s;" % [name, ", ".join(hints)])
	for name in ctx.gradients:
		decl.append("uniform sampler2D %s : filter_linear, repeat_disable;" % name)

	var custom_code := ""
	for inc in ctx.includes:
		custom_code += "\n%s\n" % FileAccess.get_file_as_string(inc)

	var body := "\n".join(PackedStringArray(ctx.lines))
	var blend: String = material.get("blend", "add")
	var code := ""
	extra["backing"] = float(material.get("backing", 0.0)) if blend == "add" and mode != "distortion" else 0.0
	extra["keep_hue"] = material.get("keep_hue", false) and mode != "distortion"
	if space == "3d":
		code = _spatial(decl, custom_code, body, color_expr, alpha_expr, blend, material.get("depth_test", true), options.get("billboard", false), mode, options.get("wobble", false), extra)
	else:
		code = _canvas(decl, custom_code, body, color_expr, alpha_expr, blend, mode, options.get("wobble", false), extra)
	if mode != "distortion":
		code = with_passes(code, material.get("_passes", []), space, body, color_expr, alpha_expr, extra)
	return {"baked": baked, "code": code, "uniforms": ctx.uniforms, "textures": ctx.textures, "gradients": ctx.gradients, "body": body, "color": color_expr, "alpha": alpha_expr}


const DEPTH_UNIFORM := "uniform sampler2D u_depth : hint_depth_texture, repeat_disable, filter_nearest;\n"
const DEPTH_PROLOGUE := """	float mvfx_raw_depth = textureLod(u_depth, SCREEN_UV, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 mvfx_ndc = vec3(SCREEN_UV, mvfx_raw_depth) * 2.0 - 1.0;
#else
	vec3 mvfx_ndc = vec3(SCREEN_UV * 2.0 - 1.0, mvfx_raw_depth);
#endif
	vec4 mvfx_view = INV_PROJECTION_MATRIX * vec4(mvfx_ndc, 1.0);
	vec3 mvfx_scene_view = mvfx_view.xyz / mvfx_view.w;
	float mvfx_scene_depth = -mvfx_scene_view.z;
	float mvfx_surface_depth = -VERTEX.z;
"""
const DECAL_PROLOGUE := """	vec3 mvfx_world = (INV_VIEW_MATRIX * vec4(mvfx_scene_view, 1.0)).xyz;
	vec3 mvfx_local = (inverse(MODEL_MATRIX) * vec4(mvfx_world, 1.0)).xyz;
	vec3 mvfx_normal = normalize(cross(dFdx(mvfx_world), dFdy(mvfx_world)) + vec3(0.0, 0.000001, 0.0));
	float mvfx_decal = mvfx_decal_mask(mvfx_local, dot(mvfx_normal, normalize(MODEL_MATRIX[1].xyz)), u_decal_fade, u_decal_normal_fade);
	if (mvfx_decal <= 0.0) {
		discard;
	}
	vec2 uv = mvfx_local.xz + 0.5;
"""


static func _frame(ctx: Dictionary, mode: String, space: String) -> Dictionary:
	var extra := {"uniforms": "", "prologue": "\tvec2 uv = UV;\n", "alpha": "", "cull": "cull_disabled"}
	if space == "3d" and (ctx.depth or mode == "decal"):
		extra.uniforms = DEPTH_UNIFORM
		extra.prologue = DEPTH_PROLOGUE + extra.prologue
	if space == "3d" and mode == "decal":
		extra.uniforms += "uniform float u_decal_fade = 0.3;\nuniform float u_decal_normal_fade = 0.5;\n"
		extra.prologue = DEPTH_PROLOGUE + DECAL_PROLOGUE
		extra.alpha = " * mvfx_decal"
		extra.cull = "cull_front"
	elif space == "2d" and mode == "screen":
		extra.uniforms = "uniform vec2 u_screen_origin = vec2(0.5);\nuniform float u_screen_aspect = 1.0;\n"
		extra.prologue = "\tvec2 uv = (UV - u_screen_origin) * vec2(u_screen_aspect, 1.0) + 0.5;\n"
	return extra


# Easing for compiled curves, matching Values.ease_fn: 0 linear, 1 in, 2 out, 3 in_out, 4 hold, 5 expo_in, 6 expo_out, 7 back_out.
const CURVE_EASE := """float mvfx_curve_ease(int e, float x) {
	if (e == 1) return x * x;
	if (e == 2) return 1.0 - (1.0 - x) * (1.0 - x);
	if (e == 3) return x * x * (3.0 - 2.0 * x);
	if (e == 4) return x >= 1.0 ? 1.0 : 0.0;
	if (e == 5) return x <= 0.0 ? 0.0 : pow(2.0, 10.0 * (x - 1.0));
	if (e == 6) return x >= 1.0 ? 1.0 : 1.0 - pow(2.0, -10.0 * x);
	if (e == 7) { float y = x - 1.0; return 1.0 + 2.70158 * y * y * y + 1.70158 * y * y; }
	return x;
}"""
const EASES := ["linear", "in", "out", "in_out", "hold", "expo_in", "expo_out", "back_out"]


# A float or vec2 curve of plain numbers can be compiled (colours wait for the palette, which is applied later).
static func _bakeable(entry: Dictionary) -> bool:
	if not (entry.type in ["float", "vec2", "vec3"]) or not Values.is_curve(entry.value):
		return false
	var keys: Array = entry.value["curve"]
	if keys.is_empty():
		return false
	for k in keys:
		if not (k is Array) or k.size() < 2 or not (k[0] is float or k[0] is int):
			return false
		var v = k[1]
		if v is Array:
			for e in v:
				if not (e is float or e is int):
					return false
		elif not (v is float or v is int):
			return false
		if k.size() > 2 and not (str(k[2]) in EASES):
			return false
	return str(entry.value.get("ease", "linear")) in EASES


static func _curve_value(type: String, v) -> String:
	if type == "float":
		return _lit(float(v[0]) if v is Array else float(v))
	if type == "vec3":
		var x := float(v[0]) if v is Array else float(v)
		var y := (float(v[1]) if v.size() > 1 else x) if v is Array else x
		var z := (float(v[2]) if v.size() > 2 else (x if v.size() < 2 else 0.0)) if v is Array else x
		return "vec3(%s, %s, %s)" % [_lit(x), _lit(y), _lit(z)]
	var a := float(v[0]) if v is Array else float(v)
	var b := (float(v[1]) if v.size() > 1 else a) if v is Array else a
	return "vec2(%s, %s)" % [_lit(a), _lit(b)]


# A layer value (a number, a vector or a curve of them) as a shader function of u. A plain value is a constant function.
static func _value_function(fn_name: String, type: String, v) -> String:
	if Values.is_curve(v):
		return _curve_function(fn_name, type, v)
	return "%s %s(float u) { return %s; }" % [type, fn_name, _curve_value(type, v)]


## Whether a layer value can go into a shader: a plain number or list of numbers, or a curve of them.
static func gpu_value_ok(v) -> bool:
	if Values.is_curve(v):
		return _bakeable({"type": "float", "value": v})
	if v is Array:
		for e in v:
			if not (e is float or e is int):
				return false
		return true
	return v is float or v is int


# Piecewise, as Values.eval: before the first key its value, after the last key its value, between two keys their ease.
static func _curve_function(fn_name: String, type: String, curve: Dictionary) -> String:
	var keys: Array = curve["curve"]
	var default_ease := EASES.find(str(curve.get("ease", "linear")))
	var code := "%s %s(float u) {
" % [type, fn_name]
	code += "	if (u <= %s) return %s;
" % [_lit(float(keys[0][0])), _curve_value(type, keys[0][1])]
	for i in range(keys.size() - 1):
		var k0: Array = keys[i]
		var k1: Array = keys[i + 1]
		var t0 := float(k0[0])
		var t1 := float(k1[0])
		var e := EASES.find(str(k0[2])) if k0.size() > 2 else default_ease
		var x := "0.0" if t1 - t0 <= 0.0 else "(u - %s) / %s" % [_lit(t0), _lit(t1 - t0)]
		code += "	if (u < %s) return mix(%s, %s, mvfx_curve_ease(%d, %s));
" % [_lit(t1), _curve_value(type, k0[1]), _curve_value(type, k1[1]), e, x]
	code += "	return %s;
}" % _curve_value(type, keys[keys.size() - 1][1])
	return code


# A layer driven on the GPU (a ProjectBase fork change; options.gpu): it works out its own time from the global effects clock
# (clock.gd) and the start set once at play or seek, as core.apply would on the CPU: the effect's time (held on steps with a
# frame rate), the layer's local time, its life 0..1, whether it's alive, and its opacity, size, scale and roll curves.
# The clock values are instance uniforms: each copy of an effect keeps its own on its node, so all copies of a layer share one
# material, set up once.
const GPU_CLOCK := """global uniform float mvfx_clock;
instance uniform float u_clock_origin = 0.0;
instance uniform float u_clock_rate = 0.0;
instance uniform float u_time_base = 0.0;
instance uniform float u_clock_fps = 0.0;
instance uniform float u_clock_phase = 0.0;
float mvfx_t() {
	float t = u_time_base + (mvfx_clock - u_clock_origin) * u_clock_rate;
	if (u_clock_fps > 0.0) t = max((floor(t * u_clock_fps + u_clock_phase) - u_clock_phase) / u_clock_fps, 0.0);
	return t;
}
"""


const GPU_SURFACE_UNIFORMS := """uniform float u_edge_soft = 1.0;
uniform float u_alpha_steps = 0.0;
uniform float u_scanlines = 0.0;
"""


static func _gpu_block(gpu: Dictionary) -> String:
	var code := gpu_time_code(gpu) + GPU_SURFACE_UNIFORMS
	code += _value_function("mvfx_size_at", "vec2", gpu.get("size", 1.0)) + "\n"
	code += _value_function("mvfx_scale_at", "vec3", gpu.get("scale", 1.0)) + "\n"
	code += _value_function("mvfx_rotation_at", "vec3", gpu.get("rotation", 0.0)) + "\n"
	code += "#define u_life mvfx_u()\n"
	code += "#define u_time %s\n" % gpu_clock_expr(gpu)
	code += "#define u_opacity (mvfx_opacity_at(mvfx_u()) * mvfx_alive())\n"
	return code


## The layer's clock (u_time) as the CPU passes it: its local time, or for a looping effect the effect's time since its
## start, or for a held one its time on the held clock if it starts in the outro, else on the effect's own time.
static func gpu_clock_expr(gpu: Dictionary) -> String:
	var start := _lit(float(gpu.start))
	var sustain: Dictionary = gpu.get("sustain", {})
	if not sustain.is_empty():
		return "(%s - %s)" % ["mvfx_tw()" if float(gpu.start) >= float(sustain.end) - 0.000001 else "mvfx_t()", start]
	return "(mvfx_t() - %s)" % start if gpu.looping else "mvfx_local()"


## The shader code a GPU-driven layer keeps its time with (shared by sprites, shells and bursts): the clock values, the effect's
## time, the layer's local time, life and alive window, and its opacity curve (mvfx_opacity_at).
static func gpu_time_code(gpu: Dictionary) -> String:
	var start := _lit(float(gpu.start))
	var life := float(gpu.life)
	var tail := float(gpu.get("tail", 0.0))
	var reach := _lit(life + tail)
	var code := GPU_CLOCK
	var sustain: Dictionary = gpu.get("sustain", {})
	if not sustain.is_empty():
		# A held effect (Sustain.clocks with no hit stops): the intro plays, the window [start, end) loops until it's released
		# after u_sustain_passes passes (-1 while held), then the outro plays on from end.
		var s0 := _lit(float(sustain.start))
		var s1 := _lit(float(sustain.end))
		var sl := _lit(maxf(float(sustain.length), 0.0001))
		code += "instance uniform float u_sustain_passes = -1.0;\n"
		code += ("float mvfx_tw() {\n\tfloat t = mvfx_t();\n\tif (t < %s) return t;\n" % s0) + \
			("\tfloat k = floor((t - %s) / %s);\n" % [s0, sl]) + \
			("\tif (u_sustain_passes > 0.0 && k >= u_sustain_passes) return %s + (t - (%s + u_sustain_passes * %s));\n" % [s1, s0, sl]) + \
			("\treturn %s + (t - %s - k * %s);\n}\n" % [s0, s0, sl])
	elif gpu.looping:
		code += "float mvfx_tw() { return mod(mvfx_t(), %s); }\n" % _lit(maxf(float(gpu.duration), 0.0001))
	else:
		code += "float mvfx_tw() { return mvfx_t(); }\n"
	code += "float mvfx_since() { return mvfx_tw() - %s; }\n" % start
	code += "float mvfx_alive() { float s = mvfx_since(); return (s >= 0.0 && s <= %s && mvfx_tw() <= %s) ? 1.0 : 0.0; }\n" % [reach, _lit(float(gpu.end) + tail)]
	code += "float mvfx_local() { return clamp(mvfx_since(), 0.0, %s); }\n" % reach
	code += "float mvfx_u() { return %s; }\n" % ("1.0" if life <= 0.0 else "clamp(mvfx_local() / %s, 0.0, 1.0)" % _lit(life))
	code += CURVE_EASE + "\n"
	code += _value_function("mvfx_opacity_at", "float", gpu.get("opacity", 1.0)) + "\n"
	return code


# The vertex step of a GPU-driven layer: the billboard (as BILLBOARD) with the size, scale and roll curves, or a flat quad or
# shell scaled by them.
static func _gpu_vertex(gpu: Dictionary) -> String:
	var v := "\tfloat u = mvfx_u();\n\tvec2 sz = mvfx_size_at(u);\n\tvec3 scl = mvfx_scale_at(u);\n"
	if gpu.billboard:
		v += "\tfloat roll = u_roll + radians(mvfx_rotation_at(u).z);\n"
		v += BILLBOARD.replace("cos(u_roll)", "cos(roll)").replace("sin(u_roll)", "sin(roll)").replace(
			"length(MODEL_MATRIX[2].xyz));", "length(MODEL_MATRIX[2].xyz)) * vec3(sz.x * scl.x, sz.y * scl.y, scl.z);")
		return v
	match str(gpu.shape):
		"quad_xz":
			v += "\tVERTEX *= vec3(sz.x * scl.x, scl.y, sz.y * scl.z);\n"
		"quad_xy":
			v += "\tVERTEX *= vec3(sz.x * scl.x, sz.y * scl.y, scl.z);\n"
		_:
			v += "\tVERTEX *= scl;\n"
	# A turning layer (a rotation curve; the node itself isn't turned): Godot's euler order, YXZ, as Node3D.rotation_degrees.
	if Values.is_curve(gpu.get("rotation", 0.0)):
		v += "\tvec3 r = radians(mvfx_rotation_at(u));\n"
		v += "\tmat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(r.x), sin(r.x)), vec3(0.0, -sin(r.x), cos(r.x)));\n"
		v += "\tmat3 ry = mat3(vec3(cos(r.y), 0.0, -sin(r.y)), vec3(0.0, 1.0, 0.0), vec3(sin(r.y), 0.0, cos(r.y)));\n"
		v += "\tmat3 rz = mat3(vec3(cos(r.z), sin(r.z), 0.0), vec3(-sin(r.z), cos(r.z), 0.0), vec3(0.0, 0.0, 1.0));\n"
		v += "\tVERTEX = ry * rx * rz * VERTEX;\n"
	return v


# A beam drawn in its vertex shader (a ProjectBase fork change; options.beam): a fixed strip whose UV.x runs along it and UV.y
# across, placed each frame from its two ends (instance uniforms, in the node's space, set by the CPU only when they move),
# its sag, its width and the camera, as Beam.build_arrays did on the CPU: a ribbon facing the camera.
static func _beam_block(beam: Dictionary) -> String:
	var code := "instance uniform vec3 u_beam_from = vec3(0.0);\ninstance uniform vec3 u_beam_to = vec3(0.0, 2.0, 0.0);\n"
	code += "instance uniform vec3 u_beam_sag = vec3(0.0);\ninstance uniform float u_beam_width = 0.15;\n"
	code += CURVE_EASE + "\n"
	code += _value_function("mvfx_beam_along", "float", beam.get("along", 1.0)) + "\n"
	return code


const BEAM_VERTEX := """	float s = UV.x;
	vec3 p = mix(u_beam_from, u_beam_to, s) + u_beam_sag * 4.0 * s * (1.0 - s);
	vec3 tangent = (u_beam_to - u_beam_from) + u_beam_sag * 4.0 * (1.0 - 2.0 * s);
	vec3 cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 to_cam = cam - p;
	vec3 side = cross(tangent, to_cam);
	side = dot(side, side) > 1e-10 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	VERTEX = p + side * (UV.y * 2.0 - 1.0) * u_beam_width * 0.5 * mvfx_beam_along(s);
	NORMAL = normalize(to_cam);
"""


const COMMON_UNIFORMS := """uniform float u_time;
uniform float u_life;
uniform float u_opacity = 1.0;
uniform float u_edge_soft = 1.0;
uniform float u_alpha_steps = 0.0;
uniform float u_scanlines = 0.0;
"""

const BILLBOARD := """	mat4 mv = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float c = cos(u_roll);
	float s = sin(u_roll);
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mv = mv * mat4(vec4(c * sc.x, s * sc.x, 0.0, 0.0), vec4(-s * sc.y, c * sc.y, 0.0, 0.0), vec4(0.0, 0.0, sc.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = mv;
	MODELVIEW_NORMAL_MATRIX = mat3(mv);
"""


static func _bend(wobble: bool) -> String:
	if wobble:
		return "\tvec2 g = vec2(dFdx(a), dFdy(a));\n\tvec2 dir = g / (length(g) + 0.00001);\n"
	return "\tvec2 dir = normalize(UV - 0.5 + vec2(0.00001));\n"


static func _spatial(
		decl: PackedStringArray, custom: String, body: String, color_expr: String, alpha_expr: String, blend: String,
		depth_test: bool, billboard: bool, mode: String, wobble: bool, extra: Dictionary = {}) -> String:
	var modes := PackedStringArray(["unshaded", extra.get("cull", "cull_disabled"), "depth_draw_never", "shadows_disabled", "fog_disabled"])
	modes.append("blend_mix" if (mode == "distortion" or blend == "mix") else ("blend_premul_alpha" if float(extra.get("backing", 0.0)) > 0.0 else "blend_add"))
	if not depth_test or mode == "decal":
		modes.append("depth_test_disabled")
	var code := "shader_type spatial;\nrender_mode %s;\n\n" % ", ".join(modes)
	var gpu: Dictionary = extra.get("gpu", {})
	code += (_gpu_block(gpu) if not gpu.is_empty() else COMMON_UNIFORMS) + extra.get("uniforms", "")
	code += "uniform float u_roll = 0.0;\n"
	if mode == "distortion":
		code += "uniform sampler2D u_screen : hint_screen_texture, repeat_disable, filter_linear;\nuniform float u_amount = 0.03;\n"
	code += "\n".join(decl) + "\n\n" + library() + custom + "\n"
	if extra.has("beam"):
		code += "void vertex() {\n" + BEAM_VERTEX + "}\n\n"
	elif not gpu.is_empty():
		code += "void vertex() {\n" + _gpu_vertex(gpu) + "}\n\n"
	elif billboard:
		code += "void vertex() {\n" + BILLBOARD + "}\n\n"
	code += "void fragment() {\n" + extra.get("prologue", "\tvec2 uv = UV;\n") + body + "\n"
	if mode == "distortion":
		code += "\tfloat a = clamp(%s, 0.0, 1.0) * u_opacity%s;\n" % [alpha_expr, extra.get("alpha", "")]
		code += _bend(wobble)
		code += "\tALBEDO = texture(u_screen, SCREEN_UV + dir * a * u_amount).rgb;\n\tALPHA = smoothstep(0.0, 0.02, a);\n}\n"
	else:
		code += "\tvec4 col = %s;\n" % color_expr
		code += "\tfloat a = clamp(%s, 0.0, 1.0) * col.a * u_opacity%s;\n" % [alpha_expr, extra.get("alpha", "")]
		code += "\ta = mvfx_alpha_steps(a, u_alpha_steps);\n\ta = mvfx_scanlines(a, FRAGCOORD.y, u_scanlines);\n"
		code += "\tALBEDO = col.rgb * u_emission;\n\tALPHA = a;\n"
		code += over_bright("ALBEDO", "ALPHA", extra)
		code += "}\n"
	return code


const KEEP_HUE := "\t%s /= max(1.0, max(%s.r, max(%s.g, %s.b)));\n"


static func over_bright(rgb: String, alpha: String, extra: Dictionary) -> String:
	var out := ""
	if extra.get("keep_hue", false):
		out += KEEP_HUE % [rgb, rgb, rgb, rgb]
	var backing := float(extra.get("backing", 0.0))
	if backing > 0.0:
		out += "\t%s *= %s;\n\t%s *= %s;\n" % [rgb, alpha, alpha, _lit(backing)]
	return out


static func _canvas(
		decl: PackedStringArray, custom: String, body: String, color_expr: String, alpha_expr: String, blend: String,
		mode: String, wobble: bool, extra: Dictionary = {}) -> String:
	var modes := PackedStringArray(["unshaded"])
	modes.append("blend_mix" if (mode == "distortion" or blend == "mix") else ("blend_premul_alpha" if float(extra.get("backing", 0.0)) > 0.0 else "blend_add"))
	var code := "shader_type canvas_item;\nrender_mode %s;\n\n" % ", ".join(modes)
	code += COMMON_UNIFORMS + extra.get("uniforms", "")
	code += "uniform float u_to_srgb = 0.0;\n"
	if mode == "distortion":
		code += "uniform sampler2D u_screen : hint_screen_texture, repeat_disable, filter_linear;\nuniform float u_amount = 0.03;\n"
	code += "\n".join(decl) + "\n\n" + library() + custom + "\n"
	code += "void fragment() {\n" + extra.get("prologue", "\tvec2 uv = UV;\n") + body + "\n"
	if mode == "distortion":
		code += "\tfloat a = clamp(%s, 0.0, 1.0) * u_opacity;\n" % alpha_expr
		code += _bend(wobble)
		code += "\tCOLOR = vec4(texture(u_screen, SCREEN_UV + dir * a * u_amount).rgb, smoothstep(0.0, 0.02, a));\n}\n"
	else:
		code += "\tvec4 col = %s;\n" % color_expr
		code += "\tfloat a = clamp(%s, 0.0, 1.0) * col.a * u_opacity;\n" % alpha_expr
		code += "\ta = mvfx_alpha_steps(a, u_alpha_steps);\n\ta = mvfx_scanlines(a, FRAGCOORD.y, u_scanlines);\n"
		code += "\tvec3 rgb = col.rgb * u_emission;\n"
		if extra.get("keep_hue", false):
			code += KEEP_HUE % ["rgb", "rgb", "rgb", "rgb"]
		code += "\trgb = mix(rgb, pow(max(rgb, vec3(0.0)), vec3(1.0 / 2.2)), u_to_srgb);\n"
		if float(extra.get("backing", 0.0)) > 0.0:
			code += "\tCOLOR = vec4(rgb * a, a * %s);\n}\n" % _lit(extra["backing"])
		else:
			code += "\tCOLOR = vec4(rgb, a);\n}\n"
	return code


const Passes := preload("passes.gd")
const _FRAGMENT_START := "void fragment() {\n\tvec2 uv = UV;\n"
const _SPATIAL_OUT := "\tALBEDO = col.rgb * u_emission;\n\tALPHA = a;\n"
const _CANVAS_OUT := "\tvec3 rgb = col.rgb * u_emission;\n"


static func with_passes(code: String, passes: Array, space: String, body: String, color_expr: String, alpha_expr: String, extra: Dictionary = {}) -> String:
	if passes.is_empty():
		return code
	var target := "spatial" if space == "3d" else "canvas"
	var p := Passes.code(passes, target, "uv", "u_time")
	var start: String = "void fragment() {\n" + extra.get("prologue", "\tvec2 uv = UV;\n")
	var end: String = _SPATIAL_OUT if target == "spatial" else _CANVAS_OUT
	for hook in [start, end]:
		if not code.contains(hook):
			push_warning("maneki-vfx: the style's passes could not be added to a material: its shader has no line \"%s\"; it is drawn without them" % hook.strip_edges().get_slice("\n", 0))
			return code
	var pre: String = p.pre
	if start != _FRAGMENT_START:
		pre = pre.replace("dFdx(UV)", "dFdx(uv)").replace("dFdy(UV)", "dFdy(uv)")
	var out := code.replace(start, start + pre)
	var mask: String = extra.get("alpha", "") if target == "spatial" else ""
	var mid := "\tvec4 mvfx_pc = vec4(col.rgb * u_emission, a);\n"
	if p.chroma != "":
		mid += "\tvec2 mvfx_off = %s;\n" % p.chroma
		mid += _shifted(body, color_expr, alpha_expr, "r", "uv + mvfx_off", mask)
		mid += _shifted(body, color_expr, alpha_expr, "b", "uv - mvfx_off", mask)
	if not p.rings.is_empty():
		mid += "\tfloat mvfx_fade = u_opacity%s;\n" % mask
		mid += "\tfloat mvfx_cov = clamp(%s, 0.0, 1.0) * col.a;\n" % alpha_expr
		for k in p.rings.size():
			var cov: Array = []
			var offs := Passes.ring_offsets(p.rings[k])
			for j in offs.size():
				var suffix := "o%d_%d" % [k, j]
				mid += _coverage_at(body, color_expr, alpha_expr, suffix, "uv + " + offs[j])
				cov.append("mvfx_cv" + suffix)
			mid += Passes.near_line(k, cov)
	mid += p.post
	if target == "spatial":
		out = out.replace(_SPATIAL_OUT, mid + "\tALBEDO = mvfx_pc.rgb;\n\tALPHA = mvfx_pc.a;\n")
	else:
		out = out.replace(_CANVAS_OUT, mid + "\tvec3 rgb = mvfx_pc.rgb;\n\ta = mvfx_pc.a;\n")
	if p.vertex != "":
		if target == "spatial":
			var snap: String = "\tPOSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);\n" + p.vertex
			if out.contains("void vertex() {\n" + BILLBOARD + "}\n"):
				out = out.replace("void vertex() {\n" + BILLBOARD + "}\n", "void vertex() {\n" + BILLBOARD + snap + "}\n")
			else:
				out = out.replace("void fragment() {", "void vertex() {\n" + snap + "}\n\nvoid fragment() {")
		else:
			out = out.replace("void fragment() {", "void vertex() {\n" + p.vertex + "}\n\nvoid fragment() {")
	if p.varying != "":
		var at := out.find("void vertex() {")
		if at < 0:
			at = out.find("void fragment() {")
		out = out.substr(0, at) + p.varying + "\n" + out.substr(at)
	return out


static func _coverage_at(body: String, color_expr: String, alpha_expr: String, suffix: String, uv_expr: String) -> String:
	var re_node := RegEx.create_from_string("\\bn_")
	var re_uv := RegEx.create_from_string("\\buv\\b")
	var uv_name := "mvfx_uv" + suffix
	var rename := func(s: String) -> String: return re_uv.sub(re_node.sub(s, "n%s_" % suffix, true), uv_name, true)
	var out := "\tvec2 %s = %s;\n" % [uv_name, uv_expr]
	out += rename.call(body) + "\n"
	out += "\tfloat mvfx_cv%s = clamp(%s, 0.0, 1.0) * (%s).a;\n" % [suffix, rename.call(alpha_expr), rename.call(color_expr)]
	return out


static func _shifted(body: String, color_expr: String, alpha_expr: String, suffix: String, uv_expr: String, mask: String = "") -> String:
	var re_node := RegEx.create_from_string("\\bn_")
	var re_uv := RegEx.create_from_string("\\buv\\b")
	var uv_name := "mvfx_uv" + suffix
	var rename := func(s: String) -> String: return re_uv.sub(re_node.sub(s, "n%s_" % suffix, true), uv_name, true)
	var out := "\tvec2 %s = %s;\n" % [uv_name, uv_expr]
	out += rename.call(body) + "\n"
	out += "\tvec4 mvfx_col%s = %s;\n" % [suffix, rename.call(color_expr)]
	out += "\tvec4 mvfx_c%s = vec4(mvfx_col%s.rgb * u_emission, clamp(%s, 0.0, 1.0) * mvfx_col%s.a * u_opacity%s);\n" % [suffix, suffix, rename.call(alpha_expr), suffix, mask]
	return out
