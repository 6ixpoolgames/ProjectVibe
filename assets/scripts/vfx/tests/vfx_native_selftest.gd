## Written by Claude (claude-opus-5-5), 2026-12-02 (gameplay-net, the VFX split's C++ side): headless self-test comparing the effects
## runtime's C++ (native/src/vfx/: VfxStrips) with its GDScript twin (addons/maneki_vfx/runtime/beam.gd): the hash, jagged lines in
## 3D and 2D, the width curve, and the strip mesh's arrays, over many random inputs; then how much faster C++ builds a beam's strip.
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
	if not ClassDB.class_exists(&"VfxStrips"):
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
