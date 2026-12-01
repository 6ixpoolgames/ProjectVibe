extends "layers.gd".Base

const Values := preload("values.gd")
const Meshes := preload("meshes.gd")
const Rand := preload("rand.gd")

const SHAPES := ["straight", "sag", "jagged"]

## The C++ VfxStrips (native/src/vfx/), or null without the library: then the GDScript below does the same, step for step (its twin;
## assets/scripts/vfx/tests/vfx_native_selftest compares them). Set use_native off to compare or measure.
static var use_native := true
static var _native = null
static var _native_checked := false


static func _strips():
	if not _native_checked:
		_native_checked = true
		_native = ClassDB.instantiate(&"VfxStrips") if ClassDB.class_exists(&"VfxStrips") else null
	return _native if use_native else null

var mesh: ArrayMesh
## Drawn by its vertex shader from its ends (a ProjectBase fork change): 3D straight and sagging beams. The CPU only passes its ends,
## sag and width when they change. Jagged ones are built as strips (VfxStrips).
var in_shader := false
var _drawn = null
var _flat_along = null
var _point_keys := {} # which end -> its key in the host's points


func build(parent: Node) -> void:
	in_shader = is_3d and def.get("shape", "straight") != "jagged" and ctx.gpu_enabled
	if in_shader:
		var n: int = maxi(int(def.get("segments", 32)), 1)
		_bind({"beam": {"along": {"curve": def.get("width_along", [[0, 1], [1, 1]])}}})
		_mesh_node(_made("beam_strip", func(): return strip_mesh(n)), parent)
		return
	_bind()
	mesh = ArrayMesh.new()
	_mesh_node(mesh, parent)


## A fixed strip of n segments for a beam drawn in its shader: UV.x runs along it (0..1), UV.y across (0 and 1). Its vertices
## are placed by the shader, so its bounds are made large enough to never be culled.
static func strip_mesh(n: int) -> ArrayMesh:
	var v3 := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in n + 1:
		var s := float(i) / float(n)
		v3.append(Vector3(s, 0.0, 0.0))
		v3.append(Vector3(s, 1.0, 0.0))
		uvs.append(Vector2(s, 0.0))
		uvs.append(Vector2(s, 1.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v3
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = Meshes._strip_indices(n + 1)
	var strip := ArrayMesh.new()
	strip.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	strip.custom_aabb = AABB(Vector3(-1000, -1000, -1000), Vector3(2000, 2000, 2000))
	return strip


func apply(u: float, time: float, abs_time: float) -> void:
	_place(u)
	var clock := _clock(time, abs_time)
	binding.update(u, clock, Values.f(def.get("opacity", 1), u))
	# Its ends once a frame: the change check and the shape both need them, and each is a lookup and a change of space.
	var a := end_point("from", u)
	var b := end_point("to", u)
	if in_shader:
		_shader_ends(a, b, u)
		return
	var key := _inputs_between(a, b, u, clock)
	if key == _drawn:
		return
	_drawn = key
	_draw(_shape_between(a, b, u, clock), u)


# A beam drawn in its shader: only its ends, sag and width, set on its node when they change.
func _shader_ends(a: Vector3, b: Vector3, u: float) -> void:
	var sag := Values.f(def.get("sag", 0.5), u) if def.get("shape", "straight") == "sag" else 0.0
	var sag_vec := _world_down() * sag if sag != 0.0 else Vector3.ZERO
	var width := Values.f(def.get("width", 0.15), u)
	var key := [a, b, sag_vec, width]
	if key == _drawn:
		return
	_drawn = key
	var n := node as GeometryInstance3D
	n.set_instance_shader_parameter(&"u_beam_from", a)
	n.set_instance_shader_parameter(&"u_beam_to", b)
	n.set_instance_shader_parameter(&"u_beam_sag", sag_vec)
	n.set_instance_shader_parameter(&"u_beam_width", width)


func _inputs(u: float, clock: float) -> Array:
	return _inputs_between(end_point("from", u), end_point("to", u), u, clock)


# What it's drawn from (its ends, width, place, the camera, a sag or a strike): a new strip only when one of these changes.
func _inputs_between(a: Vector3, b: Vector3, u: float, clock: float) -> Array:
	var key := [a, b, Values.f(def.get("width", 0.15), u), node.get("global_transform") if node != null and node.is_inside_tree() else null]
	if is_3d:
		var cam: Camera3D = ctx.camera_3d()
		key.append(cam.global_position if cam != null else null)
	match def.get("shape", "straight"):
		"sag":
			key.append(Values.f(def.get("sag", 0.5), u))
		"jagged":
			var rate := float(def.get("strike_rate", 12.0))
			key.append(floori(clock * rate + 0.0001) if rate > 0.0 else 0)
			key.append(Values.f(def.get("jitter", 0.15), u))
	return key


func end_point(which: String, u: float) -> Vector3:
	var placed = null
	if ctx.host != null:
		var points = ctx.host.get("points")
		if points is Dictionary:
			if _point_keys.is_empty(): # "<id>.from" and "<id>.to", made once rather than formatted every frame
				_point_keys = {"from": "%s.from" % def["id"], "to": "%s.to" % def["id"]}
			placed = points.get(_point_keys.get(which, "%s.%s" % [def["id"], which]))
	if placed != null and node != null and node.is_inside_tree():
		if is_3d and placed is Vector3:
			return (node as Node3D).to_local(placed)
		if not is_3d and placed is Vector2:
			var local2: Vector2 = (node as Node2D).to_local(placed)
			return Vector3(local2.x, local2.y, 0.0)
	var v = def.get(which, 0)
	if v is String:
		return _anchor_local(v)
	if is_3d:
		return Values.v3(v, u)
	var p := Values.v2(v, u)
	return Vector3(p.x, p.y, 0.0)


func _anchor_local(anchor_name: String) -> Vector3:
	if ctx.anchors == null and not ctx.has_point(anchor_name):
		return Vector3.ZERO
	var p: Vector3 = ctx.named_local(anchor_name)
	if node == null:
		return p
	if is_3d:
		return (node as Node3D).transform.affine_inverse() * p
	var q: Vector2 = (node as Node2D).transform.affine_inverse() * Vector2(p.x, p.y)
	return Vector3(q.x, q.y, 0.0)


func shape_at(u: float, clock: float) -> Array:
	return _shape_between(end_point("from", u), end_point("to", u), u, clock)


func _shape_between(a: Vector3, b: Vector3, u: float, clock: float) -> Array:
	var kind: String = def.get("shape", "straight")
	if kind == "jagged":
		return _jagged(a, b, u, clock)
	var n: int = maxi(int(def.get("segments", 32)), 1)
	var sag := Values.f(def.get("sag", 0.5), u) if kind == "sag" else 0.0
	var down := _world_down()
	var native = _strips()
	var pts: Variant = native.line(a, b, n, sag, down) if native else _line_gd(a, b, n, sag, down)
	return [{"pts": pts, "u0": 0.0, "u1": 1.0, "scale": 1.0, "taper": false}]


## The GDScript twin of VfxStrips.line: n segments from a to b, sagging along down (0 at the ends, most in the middle).
func _line_gd(a: Vector3, b: Vector3, n: int, sag: float, down: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in n + 1:
		var s := float(i) / float(n)
		pts.append(a.lerp(b, s) + down * sag * 4.0 * s * (1.0 - s))
	return pts


func _world_down() -> Vector3:
	var fallback := Vector3.DOWN if is_3d else Vector3(0.0, 1.0, 0.0)
	if node == null or not node.is_inside_tree():
		return fallback
	if is_3d:
		var d := (node as Node3D).global_transform.basis.inverse() * Vector3.DOWN
		return d.normalized() if d.length_squared() > 0.0000001 else fallback
	var d2: Vector2 = (node as Node2D).global_transform.affine_inverse().basis_xform(Vector2(0.0, 1.0))
	return Vector3(d2.x, d2.y, 0.0).normalized() if d2.length_squared() > 0.0000001 else fallback


func _jagged(a: Vector3, b: Vector3, u: float, clock: float) -> Array:
	var rate := float(def.get("strike_rate", 12.0))
	var strike := floori(clock * rate + 0.0001) if rate > 0.0 else 0
	var seed := int(def.get("seed", 1))
	var length := a.distance_to(b)
	var levels := clampi(int(def.get("detail", 5)), 1, 8)
	var rough := float(def.get("roughness", 0.55))
	var jitter := Values.f(def.get("jitter", 0.15), u)
	var main: Variant = _displace(a, b, jitter * length, levels, rough, seed * 2 + 1, strike) # an Array, or packed from C++
	var lines := [{"pts": main, "u0": 0.0, "u1": 1.0, "scale": 1.0, "taper": false}]
	var forks := int(def.get("branches", 0))
	if forks <= 0 or main.size() < 3 or length <= 0.0:
		return lines
	var fork_part := float(def.get("branch_length", 0.35))
	var max_turn := deg_to_rad(float(def.get("branch_angle", 35.0)))
	var fork_width := float(def.get("branch_width", 0.5))
	for k in forks:
		var fseed := seed * 7919 + k * 31 + 5
		var at := clampi(1 + int(Rand.rand01(fseed, strike, 0) * float(main.size() - 2) * 0.85), 1, main.size() - 2)
		var start: Vector3 = main[at]
		var dir: Vector3 = main[at + 1] - main[at - 1]
		dir = dir.normalized() if dir.length_squared() > 0.0000001 else (b - a).normalized()
		var turn := max_turn * (0.35 + 0.65 * Rand.rand01(fseed, strike, 1)) * (1.0 if Rand.rand01(fseed, strike, 2) < 0.5 else -1.0)
		if is_3d:
			var e := _across(dir)
			var spin := Rand.rand01(fseed, strike, 3) * TAU
			dir = dir.rotated((e[0] * cos(spin) + e[1] * sin(spin)).normalized(), turn)
		else:
			var d2 := Vector2(dir.x, dir.y).rotated(turn)
			dir = Vector3(d2.x, d2.y, 0.0)
		var flen := fork_part * length * (0.6 + 0.4 * Rand.rand01(fseed, strike, 4))
		var pts: Variant = _displace(start, start + dir * flen, jitter * flen, maxi(levels - 1, 1), rough, fseed, strike)
		var u0 := float(at) / float(main.size() - 1)
		lines.append({"pts": pts, "u0": u0, "u1": minf(u0 + flen / length, 1.0), "scale": fork_width, "taper": true})
	return lines


func _across(dir: Vector3) -> Array:
	var helper := Vector3.UP if absf(dir.normalized().y) < 0.95 else Vector3.RIGHT
	var e1 := dir.cross(helper).normalized()
	return [e1, dir.cross(e1).normalized()]


func _displace(a: Vector3, b: Vector3, amp: float, levels: int, rough: float, seed: int, strike: int) -> Variant:
	var native = _strips()
	if native:
		return native.displace(a, b, amp, levels, rough, seed, strike, is_3d) # a PackedVector3Array, indexed as the Array is
	return _displace_gd(a, b, amp, levels, rough, seed, strike)


## The GDScript twin of VfxStrips.displace.
func _displace_gd(a: Vector3, b: Vector3, amp: float, levels: int, rough: float, seed: int, strike: int) -> Array[Vector3]:
	var axis := b - a
	var e1 := Vector3.ZERO
	var e2 := Vector3.ZERO
	if axis.length_squared() > 0.0000001:
		if is_3d:
			var e := _across(axis)
			e1 = e[0]
			e2 = e[1]
		else:
			e1 = Vector3(-axis.y, axis.x, 0.0).normalized()
	var pts: Array[Vector3] = [a, b]
	var draw := 0
	var step := amp
	for level in levels:
		var next: Array[Vector3] = []
		for i in pts.size() - 1:
			next.append(pts[i])
			var x := Rand.rand01(seed, strike, draw) * 2.0 - 1.0
			var y := Rand.rand01(seed, strike, draw + 1) * 2.0 - 1.0
			draw += 2
			next.append((pts[i] + pts[i + 1]) * 0.5 + (e1 * x + e2 * y) * step)
		next.append(pts[pts.size() - 1])
		pts = next
		step *= rough
	return pts


func _draw(lines: Array, u: float) -> void:
	var width := Values.f(def.get("width", 0.15), u)
	var along := {"curve": def.get("width_along", [[0, 1], [1, 1]])}
	if _flat_along == null:
		var keys: Array = along["curve"]
		_flat_along = float(keys[0][1]) if keys.all(func(k): return is_equal_approx(float(k[1]), float(keys[0][1]))) else NAN
	var cam_local := Vector3.ZERO
	var facing := false
	if is_3d:
		var cam: Camera3D = ctx.camera_3d()
		if cam != null and node.is_inside_tree():
			cam_local = (node as Node3D).global_transform.affine_inverse() * cam.global_position
			facing = true
	var arrays_out := build_arrays(lines, width, along if is_nan(_flat_along) else _flat_along, cam_local, facing)
	mesh.clear_surfaces()
	if (arrays_out[2] as PackedVector2Array).is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = arrays_out[0]
	arrays[Mesh.ARRAY_TEX_UV] = arrays_out[2]
	arrays[Mesh.ARRAY_INDEX] = arrays_out[3]
	if is_3d:
		arrays[Mesh.ARRAY_NORMAL] = arrays_out[1]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The strip's mesh arrays, [vertices, normals, uvs, indices], for these lines ([points, u0, u1, scale, taper] dictionaries): C++
## (VfxStrips.build) when the library is there, else the GDScript twin. along: the width-along curve, or a number when it's flat.
func build_arrays(lines: Array, width: float, along: Variant, cam_local: Vector3, facing: bool) -> Array:
	var native = _strips()
	if native:
		var packed := []
		for line in lines:
			var pts: Variant = line["pts"]
			packed.append([pts if pts is PackedVector3Array else PackedVector3Array(pts), float(line["u0"]), float(line["u1"]),
				float(line["scale"]), bool(line["taper"])])
		return native.build(packed, width, along, cam_local, facing, is_3d)
	return _build_gd(lines, width, along, cam_local, facing)


## The GDScript twin of VfxStrips.build.
func _build_gd(lines: Array, width: float, along: Variant, cam_local: Vector3, facing: bool) -> Array:
	var flat := not (along is Dictionary)
	var v3 := PackedVector3Array()
	var n3 := PackedVector3Array()
	var v2 := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for line in lines:
		var pts: Array = line["pts"]
		var count := pts.size()
		if count < 2:
			continue
		var dist: Array[float] = [0.0]
		for i in range(1, count):
			dist.append(dist[i - 1] + (pts[i] as Vector3).distance_to(pts[i - 1]))
		var total: float = maxf(dist[count - 1], 0.000001)
		var base := uvs.size()
		var last_side := Vector3.RIGHT
		for i in count:
			var p: Vector3 = pts[i]
			var tangent: Vector3 = pts[mini(i + 1, count - 1)] - pts[maxi(i - 1, 0)]
			var side := last_side
			var to_cam := Vector3.BACK
			if tangent.length_squared() > 0.0000000001:
				tangent = tangent.normalized()
				if not is_3d:
					side = Vector3(-tangent.y, tangent.x, 0.0)
				else:
					to_cam = (cam_local - p) if facing else Vector3.BACK
					side = tangent.cross(to_cam)
				side = side.normalized() if side.length_squared() > 0.0000000001 else last_side
			last_side = side
			var s: float = dist[i] / total
			var gu := lerpf(float(line["u0"]), float(line["u1"]), s)
			var half: float = width * 0.5 * float(line["scale"]) * (float(along) if flat else Values.f(along, gu)) * (lerpf(1.0, 0.25, s) if line["taper"] else 1.0)
			if is_3d:
				v3.append(p - side * half)
				v3.append(p + side * half)
				var n := to_cam.normalized() if to_cam.length_squared() > 0.0 else Vector3.BACK
				n3.append(n)
				n3.append(n)
			else:
				v2.append(Vector2(p.x - side.x * half, p.y - side.y * half))
				v2.append(Vector2(p.x + side.x * half, p.y + side.y * half))
			uvs.append(Vector2(gu, 0.0))
			uvs.append(Vector2(gu, 1.0))
		for k in Meshes._strip_indices(count):
			idx.append(k + base)
	return [v3 if is_3d else v2, n3, uvs, idx]
