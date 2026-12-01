// Written by Claude (claude-opus-5-5), 2026-12-02. History: native/CHANGELOG.md.
// VfxStrips: the effects runtime's beam work in C++ (the VFX split: gameplay-net ports to C++ what stays on the CPU once effect curves
// move into shaders). A beam layer (addons/maneki_vfx/runtime/beam.gd) rebuilds its strip whenever its inputs change: in 3D that's
// every frame the camera moves, and a jagged beam re-strikes many times a second. Two static calls do the heavy loops:
// - displace: a jagged line between two points, by midpoint displacement, from the runtime's hash (rand.gd's rand01, bit for bit).
// - build: the camera-facing strip of quads along lines of points, as mesh arrays.
//
// Twin: beam.gd keeps its GDScript versions (_displace_gd, _build_gd) and uses them when the library isn't there; a change goes in
// both, and assets/scripts/vfx/tests/vfx_native_selftest compares them.
// REFACTOR: kept twice, here and in beam.gd (reusable, extensible); see the twins row in native/CHANGELOG.md.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>

namespace godot {

class VfxStrips : public RefCounted {
	GDCLASS(VfxStrips, RefCounted)

public:
	// rand.gd's rand01: a number from 0 up to 1 from three integers, nothing stored.
	static double rand01(int64_t a, int64_t b, int64_t c);
	// A jagged line from a to b: levels rounds of midpoint displacement, amp the first round's reach, each round rough times the last.
	// 2D lines (is_3d off) lie in the XY plane and move across only.
	static PackedVector3Array displace(const Vector3 &a, const Vector3 &b, double amp, int64_t levels, double rough, int64_t seed,
			int64_t strike, bool is_3d);
	// The strip mesh's arrays for these lines: [vertices (PackedVector3Array in 3D, PackedVector2Array in 2D), normals (3D only, else
	// empty), uvs, indices]. Each line is [points (PackedVector3Array), u0, u1, scale, taper]. along: the width-along curve (a
	// {"curve": keys, "ease"} Dictionary) or a number for a flat one. cam_local: the camera in the beam node's space, when facing.
	static Array build(const Array &lines, double width, const Variant &along, const Vector3 &cam_local, bool facing, bool is_3d);
	// A straight or sagging line: n segments from a to b, pushed along down by sag * 4s(1 - s) (beam.gd's straight and sag shapes).
	static PackedVector3Array line(const Vector3 &a, const Vector3 &b, int64_t n, double sag, const Vector3 &down);
	// values.gd's f for a curve: the value at u (a key's value that's a list counts by its first number).
	static double curve_f(const Variant &curve, double u);

protected:
	static void _bind_methods();
};

} // namespace godot
