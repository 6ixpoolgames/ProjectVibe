## Written by Claude (claude-opus-5-5), 2026-12-02 (gameplay-net, the VFX split's C++ side): headless self-test comparing the effects
## runtime's C++ (native/src/vfx/: VfxStrips, VfxCurves) with its GDScript twins (addons/maneki_vfx/runtime/beam.gd, values.gd,
## layers.gd, light.gd): the hash, jagged lines in 3D and 2D, the width curve, the strip mesh's arrays, layer values of every shape,
## and real effects' layers placed and lit both ways, over many random inputs; then how much faster C++ builds a beam's strip.
## Skipped with a note where the C++ library isn't loaded.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/vfx/tests/vfx_native_selftest.tscn"
extends SelfTest

const Beam := preload("res://addons/maneki_vfx/runtime/beam.gd")
const Rand := preload("res://addons/maneki_vfx/runtime/rand.gd")
const Values := preload("res://addons/maneki_vfx/runtime/values.gd")
const TOLERANCE := 0.0001
const ROUNDS := 200


func _ready() -> void:
	print("--- VFX native self-test ---")
	if not ClassDB.class_exists(&"VfxStrips") or not ClassDB.class_exists(&"VfxCurves"):
		print("    (the C++ library isn't loaded: nothing to compare)")
		print("--- ALL PASSED ---")
		get_tree().quit(0)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	_test_rand(rng)
	_test_curve(rng)
	_test_line(rng)
	_test_displace(rng, true)
	_test_displace(rng, false)
	_test_build(rng, true)
	_test_build(rng, false)
	_test_values(rng)
	_test_flicker(rng)
	_test_layers()
	_measure(rng)
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_rand(rng: RandomNumberGenerator) -> void:
	var differ := 0
	for i in 2000:
		var a := rng.randi_range(-1000000, 1000000)
		var b := rng.randi_range(-1000, 100000)
		var c := rng.randi_range(0, 64)
		if VfxStrips.rand01(a, b, c) != Rand.rand01(a, b, c):
			differ += 1
	_check(differ == 0, "rand01: C++ gives the runtime's hash bit for bit (%d of 2000 differ)" % differ)


func _test_curve(rng: RandomNumberGenerator) -> void:
	var worst := 0.0
	for ease_name: String in Values.EASES:
		var curve := {"curve": [[0.0, 0.2], [0.3, [1.5, 9.0], "in_out"], [0.8, 0.6], [1.0, 1.0]], "ease": ease_name}
		for i in 50:
			var u := rng.randf_range(-0.2, 1.2)
			worst = maxf(worst, absf(VfxStrips.curve_f(curve, u) - Values.f(curve, u)))
	_check(worst < 0.000001, "curve_f: every ease and a list value read as Values.f does (worst %.7f)" % worst)


func _test_line(rng: RandomNumberGenerator) -> void:
	var beam := _beam(true)
	var worst := 0.0
	for i in ROUNDS:
		var a := Vector3(rng.randf_range(-5, 5), rng.randf_range(-5, 5), rng.randf_range(-5, 5))
		var b := a + Vector3(rng.randf_range(-8, 8), rng.randf_range(-8, 8), rng.randf_range(-8, 8))
		var n := rng.randi_range(1, 40)
		var sag := rng.randf_range(-1, 1)
		var down := Vector3(rng.randf_range(-1, 1), -1, rng.randf_range(-1, 1)).normalized()
		var native: PackedVector3Array = VfxStrips.line(a, b, n, sag, down)
		var script: Array = beam._line_gd(a, b, n, sag, down)
		for k in native.size():
			worst = maxf(worst, native[k].distance_to(script[k]))
	_check(worst < TOLERANCE, "line: a straight or sagging line is the same in C++ and GDScript (worst %.7f m)" % worst)


func _beam(is_3d: bool) -> Beam:
	var beam := Beam.new()
	beam.is_3d = is_3d
	return beam


func _test_displace(rng: RandomNumberGenerator, is_3d: bool) -> void:
	var beam := _beam(is_3d)
	var worst := 0.0
	var sizes_differ := 0
	for i in ROUNDS:
		var a := Vector3(rng.randf_range(-5, 5), rng.randf_range(-5, 5), rng.randf_range(-5, 5) if is_3d else 0.0)
		var b := a + Vector3(rng.randf_range(-8, 8), rng.randf_range(-8, 8), rng.randf_range(-8, 8) if is_3d else 0.0)
		var levels := rng.randi_range(1, 7)
		var seed := rng.randi_range(-50, 5000)
		var strike := rng.randi_range(0, 400)
		var native: PackedVector3Array = VfxStrips.displace(a, b, 0.6, levels, 0.55, seed, strike, is_3d)
		var script: Array = beam._displace_gd(a, b, 0.6, levels, 0.55, seed, strike)
		if native.size() != script.size():
			sizes_differ += 1
			continue
		for k in native.size():
			worst = maxf(worst, native[k].distance_to(script[k]))
	_check(sizes_differ == 0 and worst < TOLERANCE, "displace (%s): C++ and GDScript make the same jagged line (worst %.7f m)" % ["3D" if is_3d else "2D", worst])


func _lines(rng: RandomNumberGenerator, is_3d: bool, beam: Beam) -> Array:
	var lines := []
	for k in rng.randi_range(1, 4):
		var a := Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3) if is_3d else 0.0)
		var b := a + Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6) if is_3d else 0.0)
		var pts: Array = beam._displace_gd(a, b, 0.4, rng.randi_range(1, 6), 0.55, rng.randi(), 3)
		lines.append({"pts": pts, "u0": 0.0 if k == 0 else rng.randf(), "u1": 1.0, "scale": 1.0 if k == 0 else 0.5, "taper": k > 0})
	return lines


func _test_build(rng: RandomNumberGenerator, is_3d: bool) -> void:
	var beam := _beam(is_3d)
	var worst := 0.0
	var mismatched := 0
	var along := {"curve": [[0, 0.4], [0.5, 1.0, "out"], [1, 0.2]]}
	for i in ROUNDS:
		var lines := _lines(rng, is_3d, beam)
		var cam := Vector3(rng.randf_range(-10, 10), rng.randf_range(1, 6), rng.randf_range(-10, 10))
		var facing := rng.randf() < 0.8
		var curved := rng.randf() < 0.5
		var shape: Variant = along if curved else 0.8
		Beam.use_native = true
		var native: Array = beam.build_arrays(lines, 0.15, shape, cam, facing)
		var script: Array = beam._build_gd(lines, 0.15, shape, cam, facing)
		if native[0].size() != script[0].size() or native[2].size() != script[2].size() or native[3] != script[3]:
			mismatched += 1
			continue
		for k in native[0].size():
			var n_vertex: Variant = native[0][k]
			var s_vertex: Variant = script[0][k]
			worst = maxf(worst, (n_vertex - s_vertex).length())
		for k in native[2].size():
			worst = maxf(worst, (native[2][k] - script[2][k]).length())
		for k in native[1].size():
			worst = maxf(worst, (native[1][k] - script[1][k]).length())
	_check(mismatched == 0 and worst < TOLERANCE, "build (%s): C++ and GDScript make the same strip: vertices, normals, uvs, indices (worst %.7f)" % ["3D" if is_3d else "2D", worst])


# How much faster the strip is built in C++: a jagged beam with forks, as an effect rebuilds it each frame the camera moves.
# A random value as effect files hold them: a number, a list of 1 to 4 numbers, or a curve of either, with eases.
func _random_value(rng: RandomNumberGenerator, depth := 0):
	var kind := rng.randi_range(0, 3 if depth == 0 else 1)
	match kind:
		0:
			return rng.randf_range(-3, 3)
		1:
			var list := []
			for i in rng.randi_range(1, 4):
				list.append(rng.randf_range(-3, 3))
			return list
	var keys := []
	var t := 0.0
	for i in rng.randi_range(1, 5):
		var key := [t, _random_value(rng, 1)]
		if rng.randf() < 0.5:
			key.append(Values.EASES[rng.randi_range(0, Values.EASES.size() - 1)])
		keys.append(key)
		t += rng.randf_range(0.0, 0.4) # a zero-length span now and then
	var curve := {"curve": keys}
	if rng.randf() < 0.5:
		curve["ease"] = Values.EASES[rng.randi_range(0, Values.EASES.size() - 1)]
	return curve


func _test_values(rng: RandomNumberGenerator) -> void:
	var curves = ClassDB.instantiate(&"VfxCurves")
	var worst := 0.0
	for i in ROUNDS:
		var value = _random_value(rng)
		var colour = Values.resolve_color(Color(rng.randf(), rng.randf(), rng.randf()) if rng.randf() < 0.3 else {"curve": [[0.0, "#ff8040"], [rng.randf(), "#2040ff"], [1.0, [0.1, 0.9, 0.3, 0.5]]]}, {})
		curves.set_slot(0, value)
		curves.set_slot(7, colour)
		for k in 8:
			var u := rng.randf_range(-0.2, 1.2)
			worst = maxf(worst, absf(curves.f(0, u) - Values.f(value, u)))
			worst = maxf(worst, (curves.v2(0, u) as Vector2).distance_to(Values.v2(value, u)))
			worst = maxf(worst, (curves.v3(0, u) as Vector3).distance_to(Values.v3(value, u)))
			var a: Color = curves.col(7, u)
			var b: Color = Values.col(colour, u)
			worst = maxf(worst, Vector4(a.r - b.r, a.g - b.g, a.b - b.b, a.a - b.a).length())
	_check(worst < 0.000001, "values: numbers, lists, colours and curves read the same in C++ and GDScript (worst %.8f)" % worst)


func _test_flicker(rng: RandomNumberGenerator) -> void:
	var curves = ClassDB.instantiate(&"VfxCurves")
	var worst := 0.0
	for i in ROUNDS:
		var clock := rng.randf_range(-5, 50)
		var amount := rng.randf_range(0, 1)
		var rate := rng.randf_range(1, 30)
		var seed := rng.randi_range(-1000, 1000)
		var script := 1.0 - amount * (0.65 * Rand.noise1(clock * rate, seed, 0) + 0.35 * Rand.noise1(clock * rate * 2.7, seed, 1))
		worst = maxf(worst, absf(curves.flicker(clock, amount, rate, seed) - script))
	_check(worst < 0.000001, "flicker: a light's flicker is the same in C++ and GDScript (worst %.8f)" % worst)


# Real effects' CPU layers, placed and lit with their C++ curves and again with the GDScript: the same node values.
func _test_layers() -> void:
	const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 2, 8)
	var worst := 0.0
	var compared := {}
	for path in ["res://assets/vfx/eldritch/eldritch_blast_bolt.vfx.json", "res://assets/vfx/eldritch/eldritch_blast_cast.vfx.json",
			"res://assets/vfx/courier/courier_missile_dart.vfx.json", "res://assets/vfx/courier/courier_shield.vfx.json"]:
		var p: Node3D = Vfx.create(path, {"seed": 7})
		add_child(p)
		p.process_mode = Node.PROCESS_MODE_DISABLED
		p.global_transform = Transform3D(Basis(Vector3.UP, 0.4).scaled(Vector3.ONE * 1.3), Vector3(1, 0.5, -2))
		if p.spec().get("points", {}).has("head"):
			p.set_point("head", Vector3(2, 1.2, -2))
			p.set_point("tail", Vector3(1.4, 1.1, -2.2))
			p.set_point("tail_far", Vector3(0.6, 1.0, -2.4))
		for layer in p.core.layers:
			if layer.gpu or layer.curves == null or not (layer.node is Node3D):
				continue
			var kind := String(layer.def.get("type", ""))
			if not (kind in ["sprite", "mesh_shell", "distortion", "light"]):
				continue
			compared[kind] = true
			for k in 6:
				var u := float(k) / 5.0
				layer.apply(u, u * 0.5, u * 0.5)
				var native := _node_values(layer.node)
				var keep = layer.curves
				layer.curves = null
				layer.apply(u, u * 0.5, u * 0.5)
				layer.curves = keep
				var script := _node_values(layer.node)
				for i in native.size():
					worst = maxf(worst, absf(native[i] - script[i]))
		p.free()
	cam.free()
	_check(compared.has("light") and compared.has("sprite") and worst < 0.0001, "layers: real effects' %s placed and lit the same in C++ and GDScript (worst %.7f)" % [compared.keys(), worst])


# What a layer's redraw sets on its node, as numbers.
func _node_values(node: Node3D) -> Array:
	var out := []
	for v in [node.position, node.rotation_degrees, node.scale]:
		out.append_array([v.x, v.y, v.z])
	if node is OmniLight3D:
		var l := node as OmniLight3D
		out.append_array([l.light_energy, l.light_color.r, l.light_color.g, l.light_color.b, l.omni_range])
	return out


func _measure(rng: RandomNumberGenerator) -> void:
	var beam := _beam(true)
	var lines := []
	var main: Array = beam._displace_gd(Vector3.ZERO, Vector3(0, 0, -12), 1.0, 6, 0.55, 7, 3)
	lines.append({"pts": main, "u0": 0.0, "u1": 1.0, "scale": 1.0, "taper": false})
	for k in 3:
		lines.append({"pts": beam._displace_gd(main[10 + k * 12], main[10 + k * 12] + Vector3(2, 1, -2), 0.3, 5, 0.55, k, 3),
			"u0": 0.2 * k, "u1": 0.2 * k + 0.3, "scale": 0.5, "taper": true})
	var along := {"curve": [[0, 0.4], [0.5, 1.0], [1, 0.2]]}
	var cam := Vector3(3, 2, 4)
	var times := {}
	# In the game, a jagged beam's lines come from C++ already packed; GDScript's are Arrays. Each timed as it really runs.
	var packed_lines := lines.map(func(line: Dictionary) -> Dictionary:
		var copy := line.duplicate()
		copy.pts = PackedVector3Array(line.pts)
		return copy)
	for use_native: bool in [false, true]:
		Beam.use_native = use_native
		var started := Time.get_ticks_usec()
		for i in 200:
			beam.build_arrays(packed_lines if use_native else lines, 0.15, along, cam, true)
			beam._displace(Vector3.ZERO, Vector3(0, 0, -12), 1.0, 6, 0.55, 7, i)
		times[use_native] = (Time.get_ticks_usec() - started) / 200.0
	Beam.use_native = true
	print("        a forked jagged beam (%d points): %.1f us a frame in GDScript, %.1f us in C++ (%.0fx)" % [
		lines.reduce(func(n: int, line: Dictionary) -> int: return n + (line.pts as Array).size(), 0), times[false], times[true],
		times[false] / maxf(times[true], 0.001)])
	_check(times[true] < times[false], "and C++ is faster")
