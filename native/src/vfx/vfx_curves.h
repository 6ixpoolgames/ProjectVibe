// Written by Claude (claude-opus-5-5), 2026-12-02. History: native/CHANGELOG.md.
// VfxCurves: a layer's values over its life, read once from its definition and evaluated in C++ each redraw (the VFX split's
// part A: what stays on the CPU once effect curves that only depend on time run in shaders).
//
// An effect layer's values (its position, rotation, scale, size, opacity, a light's energy, range and colour, and whatever a
// future layer adds) are each a constant or a curve over the layer's life (addons/maneki_vfx/runtime/values.gd). Reading them
// from a Dictionary and evaluating them in GDScript each redraw cost a lookup and a Variant walk per value. A VfxCurves holds
// them in numbered slots, read once (set_slot), and answers by slot (f, v2, v3, col) with values.gd's exact rules: a list
// spreads a single number across it, two lists lerp up to the shorter one, and f, v2, v3 and col read a result as values.gd's
// f, v2, v3 and col do.
//
// Two calls do a whole step on a node, for the layers that run often: place_3d (layers.gd's _place_local in 3D) and light_3d
// (light.gd's apply in 3D). Which slot means what is the caller's: layers.gd names them (Base.SLOT_*).
//
// Twin: values.gd and layers.gd/light.gd keep the GDScript, used when the library isn't there or Base.use_native is off; a change
// goes in both, and assets/scripts/vfx/tests/vfx_native_selftest compares them.
// REFACTOR: kept twice, here and in values.gd/layers.gd/light.gd (reusable, extensible); see the twins row in native/CHANGELOG.md.
#pragma once

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/omni_light3d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "vfx_ease.h"

#include <cstdint>
#include <vector>

namespace godot {

class VfxCurves : public RefCounted {
	GDCLASS(VfxCurves, RefCounted)

public:
	// A value as values.gd's eval returns it: a number, or a list of up to four numbers (a Color reads as its four channels).
	struct Value {
		bool list = false;
		bool color = false; // a Color constant: col returns it as it is
		int n = 0;
		double v[4] = { 0.0, 0.0, 0.0, 0.0 };
	};
	struct Key {
		double t = 0.0;
		Value value;
		vfx::Ease ease = vfx::LINEAR;
	};
	// A slot: a constant (no keys) or a curve; an empty slot reads as 0.
	struct Slot {
		bool set = false;
		bool curve = false;
		Value constant;
		std::vector<Key> keys;
	};

	// Reads a value into a slot (a number, a list, a Color, or a {"curve": keys, "ease"} Dictionary), once.
	void set_slot(int64_t slot, const Variant &value);
	// Whether a slot was given a value.
	bool has_slot(int64_t slot) const;
	// Whether a slot's value changes over the layer's life (a curve).
	bool is_curve(int64_t slot) const;

	// values.gd's f, v2, v3 and col for a slot at u.
	double f(int64_t slot, double u) const;
	Vector2 v2(int64_t slot, double u) const;
	Vector3 v3(int64_t slot, double u) const;
	Color col(int64_t slot, double u) const;

	// layers.gd's _place_local in 3D: the node's position (the position slot plus follow), rotation in degrees (or none) and scale
	// (the scale slot times extra_scale across, kept above zero).
	void place_3d(Node3D *node, double u, const Vector3 &follow, const Vector2 &extra_scale, bool use_rotation, int64_t position_slot,
			int64_t rotation_slot, int64_t scale_slot) const;
	// light.gd's apply in 3D, after placing: the light's energy (energy x opacity x emission_scale x flicker x its colour's peak),
	// its colour (brought under 1 and into sRGB) and its range (times the node's global scale, which a light's range ignores).
	void light_3d(OmniLight3D *light, double u, double emission_scale, double flicker, int64_t energy_slot, int64_t opacity_slot,
			int64_t color_slot, int64_t range_slot) const;
	// light.gd's flicker_at: 1 less amount x a two-octave value noise of clock x rate (rand.gd's noise1, bit for bit).
	static double flicker(double clock, double amount, double rate, int64_t seed);

	// The raw value at u, as values.gd's eval gives it (for checks).
	Value eval(int64_t slot, double u) const;

protected:
	static void _bind_methods();

private:
	std::vector<Slot> _slots;
	const Slot *_slot(int64_t slot) const;
};

} // namespace godot
