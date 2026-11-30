extends "layers.gd".Base

const Values := preload("values.gd")
const MaterialBinding := preload("material_binding.gd")

const CANVAS_LAYER := 99

var rect: ColorRect


func build(parent: Node) -> void:
	binding = MaterialBinding.new(_made("material", func(): return MaterialBinding.prepare(def["material"], ctx.spec, ctx.palette, {"space": "2d", "mode": "screen"})))
	binding.apply_style(ctx.style, not ctx.hdr_2d)
	var layer := CanvasLayer.new()
	layer.layer = CANVAS_LAYER
	layer.name = def["id"]
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = binding.material
	layer.add_child(rect)
	parent.add_child(layer)
	node = layer


func covers_screen() -> bool:
	return true


func apply(u: float, time: float, abs_time: float) -> void:
	binding.update(u, _clock(time, abs_time), Values.f(def.get("opacity", 1), u))
	var size: Vector2 = ctx.viewport_size()
	binding.material.set_shader_parameter("u_screen_aspect", size.x / maxf(size.y, 1.0) if def.get("square", false) else 1.0)
	binding.material.set_shader_parameter("u_screen_origin", ctx.screen_center() if def.get("origin", "screen") == "effect" else Vector2(0.5, 0.5))
