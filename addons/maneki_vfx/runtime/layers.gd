extends RefCounted

const Values := preload("values.gd")
const Meshes := preload("meshes.gd")
const MaterialBinding := preload("material_binding.gd")
const Compiler := preload("shader_compiler.gd")

const PRIORITY_DISTORTION := -128
const PRIORITY_DIM := -96
const PRIORITY_DECAL := -64
const PRIORITY_UNDER_SPAN := 32
const PRIORITY_MAX := 127


class Base extends RefCounted:
	## Slots in [member curves]: the values a layer reads every redraw. A new layer kind adds its own after these.
	const SLOT_POSITION := 0
	const SLOT_ROTATION := 1
	const SLOT_SCALE := 2
	const SLOT_OPACITY := 3
	const SLOT_SIZE := 4
	const SLOT_ENERGY := 5
	const SLOT_RANGE := 6
	const SLOT_COLOR := 7
	## Layers read their values with the C++ library (VfxCurves) when it's there. Off runs the GDScript twin (values.gd), for
	## comparing or measuring; it takes effect for layers set up after it changes.
	static var use_native_curves := true
	static var _curves_known := false
	static var _curves_there := false

	var def: Dictionary
	## Its values over its life, read once from its definition, in C++ (VfxCurves); null without the library.
	var curves = null
	var _has_size := false
	var ctx
	var node: Node
	var binding
	var is_3d := true
	var order := 0
	var span_length := 1.0
	var _still := -1
	## Driven on the GPU (a ProjectBase fork change): its shader works out its own time and curves from the effects clock, so
	## after it's placed once, the core skips it every frame. Set at build for layers that only depend on time.
	var gpu := false
	var gpu_placed := false
	## Its timing, read from the definition once for the core's per-frame loop: when it starts and how long it lives (seconds),
	## and its own style (a Dictionary) when a style rule gave it one, else null.
	var start := 0.0
	var life := 0.0
	var own_style = null
	## What the core's loop treats specially, set by the core on its first visit: -1 not known yet, 0 none, 1 a screen flash,
	## 2 a burst.
	var kind := -1
	var _tail := -1.0

	func setup(layer_def: Dictionary, player) -> void:
		def = layer_def
		ctx = player
		is_3d = player.space == "3d"
		start = float(def.get("start", 0.0))
		life = float(def.get("life", 0.0))
		own_style = def.get("_style")
		_has_size = def.has("size")
		curves = _new_curves()
		if curves != null:
			# The defaults are the ones the GDScript reads use (def.get(key, default)).
			curves.set_slot(SLOT_POSITION, def.get("position", 0))
			curves.set_slot(SLOT_ROTATION, def.get("rotation", 0))
			curves.set_slot(SLOT_SCALE, def.get("scale", 1))
			curves.set_slot(SLOT_OPACITY, def.get("opacity", 1))
			if _has_size:
				curves.set_slot(SLOT_SIZE, def["size"])

	static func _new_curves():
		if not _curves_known:
			_curves_known = true
			_curves_there = ClassDB.class_exists(&"VfxCurves")
		return ClassDB.instantiate(&"VfxCurves") if use_native_curves and _curves_there else null

	# Values.f of def[key] (default fallback) at u, from the C++ curves when there.
	func _f(slot: int, key: String, fallback, u: float) -> float:
		return curves.f(slot, u) if curves != null else Values.f(def.get(key, fallback), u)

	func _v3(slot: int, key: String, fallback, u: float) -> Vector3:
		return curves.v3(slot, u) if curves != null else Values.v3(def.get(key, fallback), u)

	# Its size at u: its "size", or fallback across when it has none.
	func _size(u: float, fallback: float) -> Vector2:
		if curves != null:
			return curves.v2(SLOT_SIZE, u) if _has_size else Vector2(fallback, fallback)
		return Values.v2(def.get("size", fallback), u)

	## [method tail], worked out once: a layer's tail is fixed once it's built.
	func tail_once() -> float:
		if _tail < 0.0:
			_tail = tail()
		return _tail

	func build(_parent: Node) -> void:
		pass

	func tail() -> float:
		return 0.0

	func covers_screen() -> bool:
		return false

	func set_alive(alive: bool) -> void:
		if node != null and node.get("visible") != alive:
			node.set("visible", alive)

	func apply(_u: float, _time: float, _abs_time: float) -> void:
		pass

	func _clock(time: float, abs_time: float) -> float:
		return abs_time if (ctx.looping or ctx.sustained) else time

	func _place(u: float, extra_scale: Vector2 = Vector2.ONE, use_rotation: bool = true, flat_fallback = null) -> void:
		if _still < 0:
			_still = 1 if _is_still() else 0
		elif _still == 1:
			return
		_place_local(u, extra_scale, use_rotation)
		if flat_fallback != null:
			_flat_size(u, flat_fallback)
		if def.has("span"):
			_span(u)

	func _place_local(u: float, extra_scale: Vector2, use_rotation: bool) -> void:
		if is_3d and curves != null:
			curves.place_3d(node, u, _follow(), extra_scale, use_rotation, SLOT_POSITION, SLOT_ROTATION, SLOT_SCALE)
			return
		if is_3d:
			var n: Node3D = node
			n.position = Values.v3(def.get("position", 0), u) + _follow()
			n.rotation_degrees = Values.v3(def.get("rotation", 0), u) if use_rotation else Vector3.ZERO
			var s := Values.v3(def.get("scale", 1), u)
			n.scale = Vector3(max(s.x * extra_scale.x, 0.00001), max(s.y * extra_scale.y, 0.00001), max(s.z, 0.00001))
		else:
			var n2: Node2D = node
			var f := _follow()
			n2.position = Values.v2(def.get("position", 0), u) + Vector2(f.x, f.y)
			n2.rotation_degrees = Values.f(def.get("rotation", 0), u) if use_rotation else 0.0
			var s2 := Values.v2(def.get("scale", 1), u)
			n2.scale = Vector2(max(s2.x * extra_scale.x, 0.00001), max(s2.y * extra_scale.y, 0.00001))

	func _is_still() -> bool:
		if def.has("follow") or def.has("span"):
			return false
		for k in ["position", "rotation", "scale", "size"]:
			if Values.is_curve(def.get(k)):
				return false
		return true

	func _follow() -> Vector3:
		if not def.has("follow"):
			return Vector3.ZERO
		return ctx.named_local(def["follow"])

	func _span(u: float) -> void:
		var span: Dictionary = def["span"]
		var a: Vector3 = ctx.named_local(str(span["from"]))
		var b: Vector3 = ctx.named_local(str(span["to"]))
		var d := b - a
		var length := d.length()
		span_length = length
		var origin := a.lerp(b, Values.f(span.get("at", 0), u))
		var stretch: bool = span.get("stretch", false) and not stretches_itself()
		if is_3d:
			var basis := Basis.IDENTITY
			if span.get("align", true) and length > 0.000001:
				var x := d / length
				var up := Vector3.UP if absf(x.dot(Vector3.UP)) < 0.999 else Vector3.BACK
				var z := x.cross(up).normalized()
				basis = Basis(x, z.cross(x), z)
			if stretch:
				basis = basis * Basis.from_scale(Vector3(maxf(length, 0.00001), 1.0, 1.0))
			var n: Node3D = node
			n.transform = Transform3D(basis, origin) * n.transform
		else:
			var angle := atan2(d.y, d.x) if span.get("align", true) and length > 0.000001 else 0.0
			var frame := Transform2D(angle, Vector2(maxf(length, 0.00001) if stretch else 1.0, 1.0), 0.0, Vector2(origin.x, origin.y))
			var n2: Node2D = node
			n2.transform = frame * n2.transform

	func stretches_itself() -> bool:
		return false

	func _flat_size(u: float, fallback) -> void:
		if not is_3d or def.get("plane", "xy") != "xz" or def.get("billboard", true):
			return
		var size := _size(u, fallback)
		var s := _v3(SLOT_SCALE, "scale", 1, u)
		(node as Node3D).scale = Vector3(max(s.x * size.x, 0.00001), max(s.y, 0.00001), max(s.z * size.y, 0.00001))

	func _bind(options: Dictionary = {}) -> void:
		options["space"] = ctx.space
		var gpu_options: Dictionary = options.get("gpu", {})
		if gpu_options.is_empty():
			options.erase("gpu")
		if not gpu_options.is_empty():
			# One material for every copy of this layer: its clock values are per node (instance uniforms).
			binding = _made("binding_gpu", func():
				var shared_binding = MaterialBinding.new(MaterialBinding.prepare(def["material"], ctx.spec, ctx.palette, options))
				shared_binding.apply_style(ctx.style, false)
				return shared_binding)
			if not binding.has_cpu_curves():
				gpu = true
				return
			options.erase("gpu") # a colour curve still animates on the CPU: this layer is drawn there
		binding = MaterialBinding.new(_made("material", func(): return MaterialBinding.prepare(def["material"], ctx.spec, ctx.palette, options)))
		gpu = false
		binding.apply_style(ctx.style, not is_3d and not ctx.hdr_2d)

	# What the shader needs to drive this layer on the GPU, or {} if it can't: 3D, not following or spanning points, no
	# position curve, every value plain numbers or curves of them (a rotation curve turns it in the shader), and an
	# effect whose time is plain (no hit stop or style time warp; a held effect's clock is in the shader too).
	func _gpu_options(billboard: bool, shape: String, size_default) -> Dictionary:
		if not is_3d or not ctx.gpu_allowed() or def.has("follow") or def.has("span") or def.has("parent") or def.has("_style"):
			return {}
		if Values.is_curve(def.get("position")):
			return {}
		for k in ["opacity", "size", "scale", "rotation", "position"]:
			if def.has(k) and not Compiler.gpu_value_ok(def[k]):
				return {}
		return {"start": float(def.get("start", 0.0)), "life": float(def.get("life", 0.0)), "tail": tail(),
			"looping": ctx.looping, "duration": ctx.duration(), "end": ctx._end, "opacity": def.get("opacity", 1),
			"size": def.get("size", size_default), "scale": def.get("scale", 1), "rotation": def.get("rotation", 0),
			"billboard": billboard, "shape": shape, "sustain": ctx.gpu_sustain()}

	# Placed once: its position and turn are constants, and its size and scale are applied in the shader.
	func _gpu_place() -> void:
		var n: Node3D = node
		n.position = Values.v3(def.get("position", 0), 0.0)
		# A billboard's roll and a rotation curve are applied in the shader; a constant turn stays on the node.
		var turns_in_shader: bool = (self is Sprite and self.billboard) or Values.is_curve(def.get("rotation"))
		n.rotation_degrees = Vector3.ZERO if turns_in_shader else Values.v3(def.get("rotation", 0), 0.0)
		n.scale = Vector3.ONE
		if not binding._constants_set:
			binding.update(0.0, 0.0, 1.0) # the shared material's constants, once for every copy

	## Sets the GPU clock values for this layer: the clock reading its time starts from, the effect's time then, how fast it
	## runs (0 when stopped), and its frame steps.
	func gpu_sync(origin: float, base: float, rate: float, fps: float, phase: float) -> void:
		var n := node as GeometryInstance3D
		n.set_instance_shader_parameter(&"u_clock_origin", origin)
		n.set_instance_shader_parameter(&"u_time_base", base)
		n.set_instance_shader_parameter(&"u_clock_rate", rate)
		n.set_instance_shader_parameter(&"u_clock_fps", fps)
		n.set_instance_shader_parameter(&"u_clock_phase", phase)
		if ctx.sustained:
			n.set_instance_shader_parameter(&"u_sustain_passes", float(ctx.passes))

	func _made(part: String, maker: Callable):
		return ctx.made("%d.%s" % [order, part], maker)

	static func draw_priority(type: String, mode: String, at: int) -> int:
		var i := maxi(at, 0)
		match type:
			"distortion":
				return PRIORITY_DISTORTION + mini(i, PRIORITY_UNDER_SPAN - 1)
			"decal":
				return PRIORITY_DECAL + mini(i, PRIORITY_UNDER_SPAN - 1)
			"screen_flash":
				if mode == "dim":
					return PRIORITY_DIM + mini(i, PRIORITY_UNDER_SPAN - 1)
		return mini(i, PRIORITY_MAX)

	func priority() -> int:
		return draw_priority(str(def.get("type", "")), str(def.get("mode", "")), order)

	func _mesh_node(mesh: Mesh, parent: Node) -> void:
		if is_3d:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = binding.material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 100.0
			binding.material.render_priority = priority()
			node = mi
		else:
			var mi2 := MeshInstance2D.new()
			mi2.mesh = mesh
			mi2.material = binding.material
			node = mi2
		node.name = def["id"]
		parent.add_child(node)


class MeshShell extends Base:
	func build(parent: Node) -> void:
		_bind({"gpu": _gpu_options(false, "shell", 1)})
		_mesh_node(_made("mesh", func(): return Meshes.build(def["mesh"], ctx.space, ctx.spec.get("_assets", {}))), parent)

	func apply(u: float, time: float, abs_time: float) -> void:
		if gpu:
			_gpu_place()
			return
		_place(u)
		binding.update(u, _clock(time, abs_time), Values.f(def.get("opacity", 1), u))


class Sprite extends Base:
	var billboard := false

	func build(parent: Node) -> void:
		billboard = is_3d and def.get("billboard", true)
		var flat_xz: bool = is_3d and not billboard and def.get("plane", "xy") == "xz"
		_bind({"billboard": billboard, "gpu": _gpu_options(billboard, "quad_xz" if flat_xz else "quad_xy", 1)})
		_mesh_node(_made("mesh", func(): return Meshes.quad(Vector2.ONE, is_3d, flat_xz)), parent)

	func apply(u: float, time: float, abs_time: float) -> void:
		if gpu:
			_gpu_place()
			return
		_place(u, _size(u, 1), not billboard, 1)
		if billboard:
			binding.put("u_roll", deg_to_rad(_v3(SLOT_ROTATION, "rotation", 0, u).z))
		binding.update(u, _clock(time, abs_time), _f(SLOT_OPACITY, "opacity", 1, u))


class Distortion extends Base:
	var billboard := false

	func build(parent: Node) -> void:
		billboard = is_3d and def.get("billboard", true)
		_bind({"billboard": billboard, "mode": "distortion", "wobble": def.get("mode", "radial") == "wobble"})
		_mesh_node(_made("mesh", func(): return Meshes.quad(Vector2.ONE, is_3d, is_3d and not billboard and def.get("plane", "xy") == "xz")), parent)
		if not is_3d:
			(node as Node2D).z_index = -1

	func apply(u: float, time: float, abs_time: float) -> void:
		_place(u, _size(u, 2), not billboard, 2)
		if billboard:
			binding.put("u_roll", deg_to_rad(_v3(SLOT_ROTATION, "rotation", 0, u).z))
		binding.put("u_amount", Values.f(def.get("amount", 0.03), u))
		binding.update(u, _clock(time, abs_time), _f(SLOT_OPACITY, "opacity", 1, u))


class Trail extends Base:
	var mesh: ArrayMesh
	var path: Dictionary
	var segments := 24

	func build(parent: Node) -> void:
		_bind()
		mesh = ArrayMesh.new()
		path = def["path"]
		segments = int(def.get("segments", 24))
		_mesh_node(mesh, parent)

	func point_at(p: float) -> Vector3:
		var e := Values.ease_fn(path.get("ease", "linear"), clampf(p, 0.0, 1.0))
		if path["type"] == "arc":
			var a := deg_to_rad(lerpf(float(path.get("from", -90)), float(path.get("to", 90)), e))
			var r := Values.f(path.get("radius", 1), e)
			if not is_3d:
				var c2 := Values.v2(path.get("center", 0), e)
				return Vector3(c2.x + cos(a) * r, c2.y + sin(a) * r, 0.0)
			var c := Values.v3(path.get("center", 0), e)
			var rise := Values.f(path.get("rise", 0), e)
			match path.get("axis", "y"):
				"x":
					return c + Vector3(rise, sin(a) * r, -cos(a) * r)
				"z":
					return c + Vector3(sin(a) * r, cos(a) * r, rise)
			return c + Vector3(sin(a) * r, rise, -cos(a) * r)
		var keys: Array = path.get("points", [])
		if keys.is_empty():
			return Vector3.ZERO
		if e <= float(keys[0][0]):
			return _key(keys, 0)
		for i in range(keys.size() - 1):
			var t0 := float(keys[i][0])
			var t1 := float(keys[i + 1][0])
			if e >= t0 and e <= t1:
				var w := 0.0 if t1 <= t0 else (e - t0) / (t1 - t0)
				return _key(keys, i).cubic_interpolate(_key(keys, i + 1), _key(keys, max(i - 1, 0)), _key(keys, min(i + 2, keys.size() - 1)), w)
		return _key(keys, keys.size() - 1)

	func _key(keys: Array, i: int) -> Vector3:
		var p: Array = keys[i][1]
		return Vector3(float(p[0]), float(p[1]), float(p[2]) if p.size() > 2 else 0.0)

	func _plane_normal() -> Vector3:
		if path["type"] == "arc":
			match path.get("axis", "y"):
				"x":
					return Vector3.RIGHT
				"z":
					return Vector3.BACK
		return Vector3.UP

	func apply(u_warped: float, time: float, abs_time: float) -> void:
		_place(u_warped)
		binding.update(u_warped, _clock(time, abs_time), Values.f(def.get("opacity", 1), u_warped))
		if path["type"] == "anchor":
			_apply_anchor(u_warped, time, abs_time)
			return
		var life: float = max(float(def.get("life", 1.0)), 0.0001)
		var span := float(def.get("length", 0.12)) / life
		var pts: Array[Vector3] = []
		for i in segments + 1:
			pts.append(point_at(max(u_warped - span * float(i) / float(segments), 0.0)))
		_ribbon(pts, u_warped)

	func _apply_anchor(u_warped: float, time: float, abs_time: float) -> void:
		var tracks: Array = ctx.anchors.tracks_of(path["anchor"])
		var head := float(def.get("start", 0.0)) + abs_time
		var reach := minf(float(def.get("length", 0.12)), maxf(time, 0.0))
		var rails: Array = [[], []]
		for i in segments + 1:
			var t := head - reach * float(i) / float(segments)
			for r in mini(tracks.size(), 2):
				rails[r].append(_local(ctx.anchors.point(tracks[r], t)))
		if tracks.size() >= 2:
			_rails(rails[0], rails[1])
		else:
			var pts: Array[Vector3] = []
			pts.assign(rails[0])
			_ribbon(pts, u_warped)

	func _local(p: Vector3) -> Vector3:
		if is_3d:
			return (node as Node3D).transform.affine_inverse() * p
		var q: Vector2 = (node as Node2D).transform.affine_inverse() * Vector2(p.x, p.y)
		return Vector3(q.x, q.y, 0.0)

	func _rails(a: Array, b: Array) -> void:
		var v3 := PackedVector3Array()
		var v2 := PackedVector2Array()
		var uvs := PackedVector2Array()
		for i in segments + 1:
			var f := float(i) / float(segments)
			var pa: Vector3 = a[i]
			var pb: Vector3 = b[i]
			if is_3d:
				v3.append(pa)
				v3.append(pb)
			else:
				v2.append(Vector2(pa.x, pa.y))
				v2.append(Vector2(pb.x, pb.y))
			uvs.append(Vector2(f, 0.0))
			uvs.append(Vector2(f, 1.0))
		_commit_strip(v3, v2, uvs)

	func _ribbon(pts: Array[Vector3], u_warped: float) -> void:
		var width := Values.f(def.get("width", 0.2), u_warped)
		var along := {"curve": def.get("width_along", [[0, 1], [1, 0]])}
		var cam_local := Vector3.ZERO
		var facing_camera: bool = is_3d and def.get("facing", "camera") == "camera"
		if facing_camera:
			var cam: Camera3D = ctx.camera_3d()
			if cam != null:
				cam_local = (node as Node3D).global_transform.affine_inverse() * cam.global_position
			else:
				facing_camera = false
		var v3 := PackedVector3Array()
		var v2 := PackedVector2Array()
		var uvs := PackedVector2Array()
		var last_side := Vector3.RIGHT
		for i in segments + 1:
			var a: Vector3 = pts[max(i - 1, 0)]
			var b: Vector3 = pts[min(i + 1, segments)]
			var tangent := a - b
			var side := last_side
			if tangent.length_squared() > 0.0000001:
				tangent = tangent.normalized()
				if not is_3d:
					side = Vector3(-tangent.y, tangent.x, 0.0)
				elif facing_camera:
					side = tangent.cross(cam_local - pts[i])
				else:
					side = tangent.cross(_plane_normal())
				if side.length_squared() > 0.0000001:
					side = side.normalized()
				else:
					side = last_side
			last_side = side
			var f := float(i) / float(segments)
			var half := width * 0.5 * Values.f(along, f)
			if is_3d:
				v3.append(pts[i] - side * half)
				v3.append(pts[i] + side * half)
			else:
				v2.append(Vector2(pts[i].x - side.x * half, pts[i].y - side.y * half))
				v2.append(Vector2(pts[i].x + side.x * half, pts[i].y + side.y * half))
			uvs.append(Vector2(f, 0.0))
			uvs.append(Vector2(f, 1.0))
		_commit_strip(v3, v2, uvs)

	func _commit_strip(v3: PackedVector3Array, v2: PackedVector2Array, uvs: PackedVector2Array) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v3 if is_3d else v2
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = Meshes._strip_indices(segments + 1)
		if is_3d:
			var normals := PackedVector3Array()
			normals.resize(v3.size())
			normals.fill(Vector3.UP)
			arrays[Mesh.ARRAY_NORMAL] = normals
		mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
