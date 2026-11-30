extends RefCounted

const Values := preload("values.gd")


static func build(mesh: Dictionary, space: String, assets: Dictionary = {}) -> Mesh:
	var is_3d := space == "3d"
	match mesh.get("shape", "quad"):
		"arc":
			return _band(float(mesh["angle"]), float(mesh["inner"]), float(mesh["outer"]), float(mesh.get("bow", 0.0)), float(mesh.get("taper", 0.0)), int(mesh["segments"]), is_3d)
		"ring":
			return _band(360.0, float(mesh["inner"]), float(mesh["outer"]), float(mesh.get("bow", 0.0)), 0.0, int(mesh["segments"]), is_3d)
		"disc":
			return _band(360.0, 0.0, float(mesh["radius"]), 0.0, 0.0, int(mesh["segments"]), is_3d)
		"quad":
			var size: Array = mesh.get("size", [1, 1])
			return quad(Vector2(float(size[0]), float(size[1])), is_3d, true)
		"cylinder":
			return _tube(float(mesh["radius_bottom"]), float(mesh["radius_top"]), float(mesh["height"]), int(mesh["segments"]))
		"sphere":
			return _sphere(float(mesh["radius"]), int(mesh["segments"]))
		"strip":
			return strip(mesh, is_3d)
		"asset":
			var entry: Dictionary = assets.get(mesh.get("asset", ""), {})
			var mesh_path: String = entry.get("path", "")
			if mesh_path.get_extension().to_lower() in ["glb", "gltf"] and not FileAccess.file_exists(mesh_path + ".import"):
				var loaded := _load_gltf(mesh_path)
				if loaded != null:
					return loaded
			var res = load(mesh_path) if mesh_path != "" and ResourceLoader.exists(mesh_path) else null
			if res is Mesh:
				return res
			if res is PackedScene:
				var found := _first_mesh(res.instantiate())
				if found != null:
					return found
			push_error("maneki-vfx: mesh asset \"%s\" (%s) did not load as a mesh; drawing a plain quad instead. A mesh file must be imported by the Godot editor once before it can be used." % [
				mesh.get("asset", ""), entry.get("path", ""),
			])
	return quad(Vector2.ONE, is_3d, true)


static func _load_gltf(path: String) -> Mesh:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var global := ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
	if doc.append_from_file(global, state) != OK:
		return null
	var scene := doc.generate_scene(state)
	return _first_mesh(scene) if scene != null else null


static func _first_mesh(node: Node) -> Mesh:
	var found: Mesh = null
	if node is MeshInstance3D and node.mesh != null:
		found = node.mesh
	else:
		for child in node.get_children():
			found = _first_mesh(child)
			if found != null:
				break
	if node.get_parent() == null:
		node.free()
	return found


static func _commit(verts, uvs: PackedVector2Array, indices: PackedInt32Array, normals = null) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if normals != null:
		arrays[Mesh.ARRAY_NORMAL] = normals
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


static func _strip_indices(columns: int) -> PackedInt32Array:
	var idx := PackedInt32Array()
	for i in columns - 1:
		var a := i * 2
		idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	return idx


static func quad(size: Vector2, is_3d: bool, flat_xz: bool = false) -> ArrayMesh:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	var idx := PackedInt32Array([0, 1, 2, 1, 3, 2])
	if not is_3d:
		return _commit(PackedVector2Array([Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(-hx, hy), Vector2(hx, hy)]), uvs, idx)
	if flat_xz:
		var v := PackedVector3Array([Vector3(-hx, 0, -hy), Vector3(hx, 0, -hy), Vector3(-hx, 0, hy), Vector3(hx, 0, hy)])
		return _commit(v, uvs, idx, PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]))
	var v2 := PackedVector3Array([Vector3(-hx, hy, 0), Vector3(hx, hy, 0), Vector3(-hx, -hy, 0), Vector3(hx, -hy, 0)])
	return _commit(v2, uvs, idx, PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK]))


const BAND_ROWS := 4


static func _band(angle_deg: float, inner: float, outer: float, bow: float, taper: float, segments: int, is_3d: bool) -> ArrayMesh:
	var half := deg_to_rad(angle_deg) * 0.5
	var uvs := PackedVector2Array()
	var v3 := PackedVector3Array()
	var n3 := PackedVector3Array()
	var v2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var row := BAND_ROWS + 1
	for i in segments + 1:
		var u := float(i) / float(segments)
		var a := lerpf(-half, half, u)
		var k := 1.0 - taper * pow(abs(u - 0.5) * 2.0, 2.0)
		var r_in := outer - (outer - inner) * k
		for j in row:
			var v := float(j) / float(BAND_ROWS)
			var r := lerpf(r_in, outer, v)
			if is_3d:
				var dir := Vector3(sin(a), 0.0, -cos(a))
				v3.append(dir * r + Vector3(0.0, bow * v, 0.0))
				n3.append(Vector3(-dir.x * bow, outer - r_in, -dir.z * bow).normalized() if bow != 0.0 else Vector3.UP)
			else:
				v2.append(Vector2(cos(a), sin(a)) * r)
			uvs.append(Vector2(u, v))
		if i < segments:
			for j in BAND_ROWS:
				var p := i * row + j
				idx.append_array([p, p + 1, p + row, p + 1, p + row + 1, p + row])
	if is_3d:
		return _commit(v3, uvs, idx, n3)
	return _commit(v2, uvs, idx)


static func _tube(r_bottom: float, r_top: float, height: float, segments: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var slope: float = (r_bottom - r_top) / max(height, 0.0001)
	for i in segments + 1:
		var u := float(i) / float(segments)
		var a := u * TAU
		var dir := Vector3(sin(a), 0.0, -cos(a))
		verts.append(dir * r_bottom)
		verts.append(dir * r_top + Vector3(0.0, height, 0.0))
		var n := Vector3(dir.x, slope, dir.z).normalized()
		normals.append(n)
		normals.append(n)
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	return _commit(verts, uvs, _strip_indices(segments + 1), normals)


static func _sphere(radius: float, segments: int) -> ArrayMesh:
	var rings: int = max(segments / 2, 3)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for y in rings + 1:
		var v := float(y) / float(rings)
		var phi := (v - 0.5) * PI
		for x in segments + 1:
			var u := float(x) / float(segments)
			var a := u * TAU
			var n := Vector3(sin(a) * cos(phi), sin(phi), -cos(a) * cos(phi))
			verts.append(n * radius)
			normals.append(n)
			uvs.append(Vector2(u, v))
	var row := segments + 1
	for y in rings:
		for x in segments:
			var a := y * row + x
			idx.append_array([a, a + row, a + 1, a + 1, a + row, a + row + 1])
	return _commit(verts, uvs, idx, normals)


static func strip(mesh: Dictionary, is_3d: bool) -> ArrayMesh:
	var path: Dictionary = mesh.get("path", {})
	var n: int = maxi(int(mesh.get("segments", 48)), 2)
	var width := float(mesh.get("width", 1.0))
	var along := {"curve": mesh.get("width_along", [[0, 1], [1, 1]])}
	var tile := float(mesh.get("tile", 0.0))
	var up := Values.v3(mesh.get("normal", [0, 1, 0]), 0.0)
	up = up.normalized() if up.length_squared() > 0.0000001 else Vector3.UP
	var pts: Array[Vector3] = []
	var dist: Array[float] = []
	for i in n + 1:
		pts.append(path_point(path, float(i) / float(n), is_3d))
		dist.append(0.0 if i == 0 else dist[i - 1] + pts[i].distance_to(pts[i - 1]))
	var v3 := PackedVector3Array()
	var n3 := PackedVector3Array()
	var v2 := PackedVector2Array()
	var uvs := PackedVector2Array()
	var last_side := Vector3.RIGHT
	for i in n + 1:
		var tangent := pts[mini(i + 1, n)] - pts[maxi(i - 1, 0)]
		var side := last_side
		if tangent.length_squared() > 0.0000001:
			tangent = tangent.normalized()
			side = tangent.cross(up) if is_3d else Vector3(-tangent.y, tangent.x, 0.0)
			side = side.normalized() if side.length_squared() > 0.0000001 else last_side
		last_side = side
		var f := float(i) / float(n)
		var half := width * 0.5 * Values.f(along, f)
		var u := f if tile <= 0.0 else dist[i] / tile
		if is_3d:
			v3.append(pts[i] - side * half)
			v3.append(pts[i] + side * half)
			var normal := side.cross(tangent)
			normal = normal.normalized() if normal.length_squared() > 0.0000001 else up
			n3.append(normal)
			n3.append(normal)
		else:
			v2.append(Vector2(pts[i].x - side.x * half, pts[i].y - side.y * half))
			v2.append(Vector2(pts[i].x + side.x * half, pts[i].y + side.y * half))
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	if is_3d:
		return _commit(v3, uvs, _strip_indices(n + 1), n3)
	return _commit(v2, uvs, _strip_indices(n + 1))


static func path_point(path: Dictionary, p: float, is_3d: bool) -> Vector3:
	p = clampf(p, 0.0, 1.0)
	if path.get("type", "points") == "arc":
		var a := deg_to_rad(lerpf(float(path.get("from", -90)), float(path.get("to", 90)), p))
		var r := Values.f(path.get("radius", 1), p)
		if not is_3d:
			var c2 := Values.v2(path.get("center", 0), p)
			return Vector3(c2.x + cos(a) * r, c2.y + sin(a) * r, 0.0)
		var c := Values.v3(path.get("center", 0), p)
		var rise := Values.f(path.get("rise", 0), p)
		match path.get("axis", "y"):
			"x":
				return c + Vector3(rise, sin(a) * r, -cos(a) * r)
			"z":
				return c + Vector3(sin(a) * r, cos(a) * r, rise)
		return c + Vector3(sin(a) * r, rise, -cos(a) * r)
	var keys: Array = path.get("points", [])
	if keys.is_empty():
		return Vector3.ZERO
	if p <= float(keys[0][0]):
		return _key(keys, 0)
	for i in range(keys.size() - 1):
		var t0 := float(keys[i][0])
		var t1 := float(keys[i + 1][0])
		if p >= t0 and p <= t1:
			var w := 0.0 if t1 <= t0 else (p - t0) / (t1 - t0)
			return _key(keys, i).cubic_interpolate(_key(keys, i + 1), _key(keys, maxi(i - 1, 0)), _key(keys, mini(i + 2, keys.size() - 1)), w)
	return _key(keys, keys.size() - 1)


static func _key(keys: Array, i: int) -> Vector3:
	var p: Array = keys[i][1]
	return Vector3(float(p[0]), float(p[1]), float(p[2]) if p.size() > 2 else 0.0)
