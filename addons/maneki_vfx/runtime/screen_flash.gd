extends "layers.gd".Base

const Values := preload("values.gd")

const Meshes := preload("meshes.gd")

const MODES := ["flash", "invert", "impact", "chroma", "dim"]
const Settings := preload("settings.gd")

const DIM_3D := """shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 u_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float u_amount = 0.0;
void vertex() { POSITION = vec4(VERTEX.xy, 0.5, 1.0); }
void fragment() { ALBEDO = u_color.rgb; ALPHA = u_amount; }
"""

const DIM_2D := """shader_type canvas_item;
render_mode unshaded, blend_mix;
uniform vec4 u_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float u_amount = 0.0;
void fragment() { COLOR = vec4(u_color.rgb, u_amount); }
"""
const SHADER_PATH := "res://addons/maneki_vfx/runtime/shaders/screen_flash.gdshader"

static var _shader: Shader

var rect: ColorRect
var material: ShaderMaterial
var _light := Color.WHITE
var _dark := Color.BLACK


func _build_dim(parent: Node) -> void:
	material = ShaderMaterial.new()
	material.shader = preload("material_binding.gd").shader_for(DIM_3D if is_3d else DIM_2D)
	if is_3d:
		var mi := MeshInstance3D.new()
		mi.mesh = Meshes.quad(Vector2(2.0, 2.0), true)
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3(-10000, -10000, -10000), Vector3(20000, 20000, 20000))
		material.render_priority = priority()
		node = mi
	else:
		var mi2 := MeshInstance2D.new()
		mi2.mesh = Meshes.quad(Vector2(400000.0, 400000.0), false)
		mi2.material = material
		node = mi2
	node.name = def["id"]
	parent.add_child(node)
	_dark = Values.resolve_color(def.get("color_dark", "#000000"), ctx.palette)


func build(parent: Node) -> void:
	if def.get("mode", "flash") == "dim":
		_build_dim(parent)
		return
	if _shader == null:
		_shader = Shader.new()
		_shader.code = FileAccess.get_file_as_string(SHADER_PATH)
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.name = def["id"]
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = ShaderMaterial.new()
	material.shader = _shader
	rect.material = material
	layer.add_child(rect)
	parent.add_child(layer)
	node = layer
	_light = Values.resolve_color(def.get("color", "$core"), ctx.palette)
	_dark = Values.resolve_color(def.get("color_dark", "#000000"), ctx.palette)
	material.set_shader_parameter("u_mode", float(MODES.find(def.get("mode", "flash"))))
	material.set_shader_parameter("u_threshold", float(def.get("threshold", 0.35)))
	material.set_shader_parameter("u_lines", float(def.get("lines", 0.0)))
	material.set_shader_parameter("u_offset", float(def.get("offset", 0.012)))
	material.set_shader_parameter("u_seed", float(def["id"].hash() % 97))


func covers_screen() -> bool:
	return true


func apply(u: float, _time: float, _abs_time: float) -> void:
	var light := _light if ctx.hdr_2d else _light.linear_to_srgb()
	var dark := _dark if ctx.hdr_2d else _dark.linear_to_srgb()
	material.set_shader_parameter("u_color", Vector4(light.r, light.g, light.b, 1.0))
	material.set_shader_parameter("u_color_dark", Vector4(dark.r, dark.g, dark.b, 1.0))
	var amount := Values.f(def.get("amount", 1), u) * Values.f(def.get("opacity", 1), u) * float(ctx.style.get("flash_scale", 1.0)) * Settings.flash_scale
	material.set_shader_parameter("u_amount", clampf(amount, 0.0, 1.0))
	if def.get("mode", "flash") == "dim":
		var c := _dark if (is_3d or ctx.hdr_2d) else _dark.linear_to_srgb()
		material.set_shader_parameter("u_color", Vector4(c.r, c.g, c.b, 1.0))
		return
	var size: Vector2 = ctx.viewport_size()
	material.set_shader_parameter("u_aspect", size.x / max(size.y, 1.0))
	material.set_shader_parameter("u_center", ctx.screen_center())
