extends RefCounted

const UV_PASSES := ["pixelate", "glitch"]
const RING := [[1.0, 0.0], [-1.0, 0.0], [0.0, 1.0], [0.0, -1.0], [0.7071, 0.7071], [-0.7071, 0.7071], [0.7071, -0.7071], [-0.7071, -0.7071]]
const BURST_FADE := "texture(u_ramp, vec2(clamp(v_age, 0.008, 0.992), 0.5)).a * texture(u_alpha_curve, vec2(clamp(v_age, 0.008, 0.992), 0.5)).r * u_opacity * v_fade"
const BURST_FADE_NAMES := ["u_ramp", "u_alpha_curve", "u_opacity", "v_fade", "v_age"]


static func _f(x) -> String:
	return "%.6f" % float(x)


static func _vec4(c) -> String:
	if c is Color:
		return "vec4(%s, %s, %s, %s)" % [_f(c.r), _f(c.g), _f(c.b), _f(c.a)]
	if c is Array and c.size() >= 3:
		return "vec4(%s, %s, %s, %s)" % [_f(c[0]), _f(c[1]), _f(c[2]), _f(c[3] if c.size() > 3 else 1.0)]
	return "vec4(0.0, 0.0, 0.0, 1.0)"


static func design_height() -> float:
	return maxf(1.0, float(ProjectSettings.get_setting("display/window/size/viewport_height", 648)))


static func is_canvas(target: String) -> bool:
	return target in ["canvas", "burst_2d"]


static func outline_pixels(p: Dictionary) -> float:
	return float(p.get("pixels", 0.0)) if p.get("pass", "") == "outline" else 0.0


static func code(passes: Array, target: String, uv_var: String = "uv", time_var: String = "u_time") -> Dictionary:
	var out := {"pre": "", "post": "", "chroma": "", "vertex": "", "varying": "", "rings": []}
	if passes.is_empty():
		return out
	var canvas := is_canvas(target)
	var pre := PackedStringArray(["\tvec2 mvfx_dx = dFdx(UV);", "\tvec2 mvfx_dy = dFdy(UV);"])
	if canvas:
		pre.append("\tfloat mvfx_gs = max(mvfx_gk * 0.5 / SCREEN_PIXEL_SIZE.x, 0.0001);")
		out.varying = "varying float mvfx_gk;\n"
	else:
		pre.append("\tfloat mvfx_gs = max(VIEWPORT_SIZE.y / %s, 0.0001);" % _f(design_height()))
	pre.append("\tvec2 mvfx_frag = FRAGCOORD.xy / mvfx_gs;")
	var post := PackedStringArray()
	var vertex := PackedStringArray()
	if canvas:
		vertex.append("\tmvfx_gk = length(CANVAS_MATRIX[0].xy) * abs(SCREEN_MATRIX[0][0]);")
	for p in passes:
		match p.get("pass", ""):
			"pixelate":
				var s := _f(p.get("size", 4))
				pre.append("\t%s = mvfx_pixelate(%s, mvfx_dx * mvfx_gs, mvfx_dy * mvfx_gs, mvfx_frag, %s);" % [uv_var, uv_var, s])
				pre.append("\tmvfx_frag = mvfx_pixel_frag(mvfx_frag, %s);" % s)
			"glitch":
				pre.append("\t%s = mvfx_glitch(%s, mvfx_dx * mvfx_gs, mvfx_frag, %s, %s, %s, %s, %s);" % [
					uv_var, uv_var, time_var, _f(p.get("rate", 12)), _f(p.get("band", 6)),
					_f(p.get("amount", 0.15)), _f(p.get("strength", 12)),
				])
			"outline":
				var px := outline_pixels(p)
				if px > 0.0:
					var k: int = out.rings.size()
					out.rings.append(px)
					post.append("\tmvfx_pc = mvfx_outline_px(mvfx_pc, mvfx_cov, mvfx_near%d, %s, %s, mvfx_fade, fwidth(mvfx_cov), fwidth(mvfx_near%d));" % [k, _f(p.get("threshold", 0.5)), _vec4(p.get("color", [0, 0, 0, 1])), k])
				else:
					post.append("\tmvfx_pc = mvfx_outline(mvfx_pc, %s, %s, %s, fwidth(mvfx_pc.a));" % [_f(p.get("threshold", 0.5)), _f(p.get("width", 0.15)), _vec4(p.get("color", [0, 0, 0, 1]))])
			"halftone":
				post.append("\tmvfx_pc.a = mvfx_halftone(mvfx_pc.a, mvfx_frag, %s, %s, %s);" % [_f(p.get("cell", 6)), _f(p.get("angle", 45)), _f(p.get("amount", 1))])
			"dither":
				post.append("\tmvfx_pc = mvfx_dither(mvfx_pc, mvfx_frag, %s, %s, %s, %s, %s);" % [
					_f(p.get("levels", 4)), _f(p.get("size", 1)), _f(p.get("strength", 1)),
					"1.0" if p.get("alpha", true) else "0.0", "1.0" if p.get("color", true) else "0.0",
				])
			"chroma_split":
				var a := deg_to_rad(float(p.get("angle", 0)))
				out.chroma = "(mvfx_dx * %s + mvfx_dy * %s) * %s * mvfx_gs" % [_f(cos(a)), _f(sin(a)), _f(p.get("offset", 2))]
				post.append("\tmvfx_pc = mvfx_chroma_split(mvfx_pc, mvfx_cr, mvfx_cb);")
			"edge_darken":
				post.append("\tmvfx_pc = mvfx_edge_darken(mvfx_pc, %s);" % _f(p.get("amount", 0.5)))
			"grain":
				var boil := float(p.get("boil", 0))
				var seed := "floor(%s * %s)" % [time_var, _f(boil)] if boil > 0.0 else "0.0"
				post.append("\tmvfx_pc.a = mvfx_grain(mvfx_pc.a, mvfx_frag, %s, %s, %s);" % [_f(p.get("scale", 3)), _f(p.get("amount", 0.35)), seed])
			"scanlines":
				post.append("\tmvfx_pc.a = mvfx_scan(mvfx_pc.a, mvfx_frag.y, %s, %s, %s * %s);" % [_f(p.get("amount", 0.85)), _f(p.get("spacing", 4)), time_var, _f(p.get("speed", 0))])
			"alpha_steps":
				post.append("\tmvfx_pc.a = mvfx_alpha_steps(mvfx_pc.a, %s);" % _f(p.get("steps", 3)))
			"vertex_snap":
				var size := _f(p.get("size", 4))
				if not canvas:
					vertex.append("\tPOSITION = mvfx_snap_clip(POSITION, VIEWPORT_SIZE, %s * VIEWPORT_SIZE.y / %s);" % [size, _f(design_height())])
				else:
					vertex.append("\tmat4 mvfx_to_screen = CANVAS_MATRIX * MODEL_MATRIX;")
					vertex.append("\tvec2 mvfx_screen = mvfx_snap_2d((mvfx_to_screen * vec4(VERTEX, 0.0, 1.0)).xy, %s * length(CANVAS_MATRIX[0].xy));" % size)
					vertex.append("\tVERTEX = (inverse(mvfx_to_screen) * vec4(mvfx_screen, 0.0, 1.0)).xy;")
	out.pre = "\n".join(pre) + "\n"
	out.post = "\n".join(post) + ("\n" if not post.is_empty() else "")
	out.vertex = "\n".join(vertex) + ("\n" if not vertex.is_empty() else "")
	return out


static func ring_offsets(px: float) -> Array:
	var out: Array = []
	for d in RING:
		out.append("(mvfx_dx * %s + mvfx_dy * %s) * %s * mvfx_gs" % [_f(d[0]), _f(d[1]), _f(px)])
	return out


static func near_line(k: int, values: Array) -> String:
	var parts: Array = values.duplicate()
	while parts.size() > 1:
		var next: Array = []
		for i in range(0, parts.size(), 2):
			next.append("max(%s, %s)" % [parts[i], parts[i + 1]] if i + 1 < parts.size() else parts[i])
		parts = next
	return "\tfloat mvfx_near%d = %s;\n" % [k, parts[0]]


static func names(passes: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for p in passes:
		out.append(str(p.get("pass", "")))
	return out


static func inject_burst(source: String, passes: Array, space: String, nearest: bool) -> String:
	var out := source
	if nearest:
		out = out.replace("uniform sampler2D u_tex : filter_linear_mipmap", "uniform sampler2D u_tex : filter_nearest")
	if passes.is_empty():
		return out
	var anchor := "\tvec4 c = mvfx_particle_color(UV, FRAGCOORD.xy);\n"
	if not out.contains(anchor):
		return ""
	var p := code(passes, "burst_3d" if space == "3d" else "burst_2d", "mvfx_uv", "u_t")
	var rep: String = "\tvec2 mvfx_uv = UV;\n" + p.pre + "\tvec4 c = mvfx_particle_color(mvfx_uv, mvfx_frag);\n"
	if p.chroma != "":
		rep += "\tvec2 mvfx_off = %s;\n" % p.chroma
		rep += "\tvec4 mvfx_cr = mvfx_particle_color(mvfx_uv + mvfx_off, mvfx_frag);\n"
		rep += "\tvec4 mvfx_cb = mvfx_particle_color(mvfx_uv - mvfx_off, mvfx_frag);\n"
	if not p.rings.is_empty():
		var fade := BURST_FADE
		for n in BURST_FADE_NAMES:
			if not out.contains(n):
				fade = "1.0"
		rep += "\tfloat mvfx_fade = %s;\n" % fade
		rep += "\tfloat mvfx_cov = clamp(c.a / max(mvfx_fade, 0.0001), 0.0, 1.0);\n"
		for k in p.rings.size():
			var cov: Array = []
			for off in ring_offsets(p.rings[k]):
				cov.append("clamp(mvfx_particle_color(mvfx_uv + %s, mvfx_frag).a / max(mvfx_fade, 0.0001), 0.0, 1.0)" % off)
			rep += near_line(k, cov)
	rep += "\tvec4 mvfx_pc = c;\n" + p.post + "\tc = mvfx_pc;\n"
	out = out.replace(anchor, rep)
	if p.varying != "":
		var at := out.find("void vertex() {")
		if at < 0:
			return ""
		out = out.substr(0, at) + p.varying + "\n" + out.substr(at)
	if p.vertex != "":
		var start := out.find("void vertex() {")
		var end := out.find("\n}\n", start)
		if start < 0 or end < 0:
			return ""
		out = out.substr(0, end + 1) + p.vertex + out.substr(end + 1)
	return out
