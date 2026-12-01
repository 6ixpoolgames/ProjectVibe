extends RefCounted

const Compiler := preload("shader_compiler.gd")
const Values := preload("values.gd")
const Clock := preload("clock.gd")

static var _shader_cache: Dictionary = {}
static var _texture_cache: Dictionary = {}
static var _texture_dates: Dictionary = {} # path -> [msec it was looked at, its modified time]

var material: ShaderMaterial
var compiled: Dictionary
var _uniforms: Dictionary = {}
var _emission_scale := 1.0
var _last: Dictionary = {}
var _curves: Array = []
var _constants_set := false


func _init(parts: Dictionary) -> void:
	compiled = parts.compiled
	_uniforms = parts.uniforms
	material = ShaderMaterial.new()
	material.shader = parts.shader
	for name in parts.textures:
		material.set_shader_parameter(name, parts.textures[name])


static func prepare(mat_def: Dictionary, spec: Dictionary, palette: Dictionary, options: Dictionary = {}) -> Dictionary:
	var compiled := Compiler.compile(mat_def, spec, options)
	var uniforms := {}
	for name in compiled.uniforms:
		var entry: Dictionary = compiled.uniforms[name]
		var value = entry.value
		if entry.type == "color":
			value = Values.resolve_color(value, palette)
		uniforms[name] = {"type": entry.type, "value": value}
	var textures := {}
	var assets: Dictionary = spec.get("_assets", {})
	for name in compiled.textures:
		textures[name] = load_texture(assets.get(compiled.textures[name], {}))
	for name in compiled.gradients:
		textures[name] = ImageTexture.create_from_image(Values.bake_gradient(compiled.gradients[name], palette))
	return {"compiled": compiled, "shader": shader_for(compiled.code), "uniforms": uniforms, "textures": textures}


static func shader_for(code: String) -> Shader:
	if code.contains("mvfx_clock"):
		Clock.ensure() # the global clock must exist before a shader reading it compiles
	var key := code.hash()
	if _shader_cache.has(key) and (_shader_cache[key] as Shader).code == code:
		return _shader_cache[key]
	var shader := Shader.new()
	shader.code = code
	_shader_cache[key] = shader
	return shader


static func load_texture(entry: Dictionary) -> Texture2D:
	var path: String = entry.get("path", "")
	if path == "":
		return null
	var global := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
	# The file's date is read at most once a second per path (a ProjectBase fork change), so spawning doesn't touch the disk.
	var now := Time.get_ticks_msec()
	var dated: Array = _texture_dates.get(path, [-1000000, 0])
	if now - int(dated[0]) >= 1000:
		dated = [now, FileAccess.get_modified_time(global)]
		_texture_dates[path] = dated
	var key := "%s@%d" % [path, int(dated[1])]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var tex: Texture2D = null
	if path.begins_with("res://") and FileAccess.file_exists(path + ".import") and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	if tex == null:
		var img := Image.new()
		if img.load(global) == OK:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_texture_cache[key] = tex
	return tex


func apply_style(style: Dictionary, to_srgb: bool = false) -> void:
	material.set_shader_parameter("u_edge_soft", clampf(1.0 - float(style.get("edge_hardness", 0.0)), 0.02, 1.0))
	material.set_shader_parameter("u_alpha_steps", float(style.get("alpha_steps", 0)))
	material.set_shader_parameter("u_scanlines", float(style.get("scanlines", 0.0)))
	material.set_shader_parameter("u_to_srgb", 1.0 if to_srgb else 0.0)
	_emission_scale = float(style.get("emission_scale", 1.0))


func put(name: String, value) -> void:
	if _last.has(name) and _last[name] == value:
		return
	_last[name] = value
	material.set_shader_parameter(name, value)


## Whether any material value is still a curve evaluated on the CPU (a colour curve): such a layer can't be GPU-driven.
func has_cpu_curves() -> bool:
	for name in _uniforms:
		if Values.is_curve(_uniforms[name].value):
			return true
	return false


func update(u: float, time: float, opacity: float = 1.0) -> void:
	put("u_time", time)
	put("u_life", u)
	put("u_opacity", opacity)
	if not _constants_set:
		_constants_set = true
		if compiled.get("baked", PackedStringArray()).has("u_emission"):
			put("u_emission_k", _emission_scale) # its curve is in the shader; the style's scale multiplies it there
		for name in _uniforms:
			if Values.is_curve(_uniforms[name].value):
				_curves.append(name)
			else:
				_uniform(name, u)
	for name in _curves:
		_uniform(name, u)


func _uniform(name: String, u: float) -> void:
	var entry: Dictionary = _uniforms[name]
	match entry.type:
		"float":
			var x := Values.f(entry.value, u)
			put(name, x * _emission_scale if name == "u_emission" else x)
		"vec2":
			put(name, Values.v2(entry.value, u))
		"color":
			var c := Values.col(entry.value, u)
			put(name, Vector4(c.r, c.g, c.b, c.a))
