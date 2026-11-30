extends "layers.gd".Base

const Values := preload("values.gd")

var box: BoxMesh


func build(parent: Node) -> void:
	_bind({"mode": "decal"})
	box = BoxMesh.new()
	_mesh_node(box, parent)
	binding.material.set_shader_parameter("u_decal_fade", float(def.get("fade", 0.3)))
	binding.material.set_shader_parameter("u_decal_normal_fade", float(def.get("normal_fade", 0.5)))


func apply(u: float, time: float, abs_time: float) -> void:
	_place(u)
	var size := Values.v3(def.get("size", [2, 1, 2]), u)
	var s := Values.v3(def.get("scale", 1), u)
	(node as Node3D).scale = Vector3(maxf(s.x * size.x, 0.00001), maxf(s.y * size.y, 0.00001), maxf(s.z * size.z, 0.00001))
	binding.update(u, _clock(time, abs_time), Values.f(def.get("opacity", 1), u))
