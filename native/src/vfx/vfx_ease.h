// Written by Claude (claude-opus-5-5), 2026-12-02. History: native/CHANGELOG.md.
// The effects runtime's eases (addons/maneki_vfx/runtime/values.gd's ease_fn), shared by the VFX classes. Names are read once,
// when a curve is read, and evaluated by number.
#pragma once

#include <godot_cpp/variant/string.hpp>

#include <cmath>

namespace godot {
namespace vfx {

enum Ease { LINEAR, IN, OUT, IN_OUT, HOLD, EXPO_IN, EXPO_OUT, BACK_OUT };

inline Ease ease_of(const String &name) {
	if (name == "in") {
		return IN;
	}
	if (name == "out") {
		return OUT;
	}
	if (name == "in_out") {
		return IN_OUT;
	}
	if (name == "hold") {
		return HOLD;
	}
	if (name == "expo_in") {
		return EXPO_IN;
	}
	if (name == "expo_out") {
		return EXPO_OUT;
	}
	if (name == "back_out") {
		return BACK_OUT;
	}
	return LINEAR; // values.gd: any other name is linear
}

// values.gd's ease_fn.
inline double ease_fn(Ease ease, double x) {
	switch (ease) {
		case IN:
			return x * x;
		case OUT:
			return 1.0 - (1.0 - x) * (1.0 - x);
		case IN_OUT:
			return x * x * (3.0 - 2.0 * x);
		case HOLD:
			return x >= 1.0 ? 1.0 : 0.0;
		case EXPO_IN:
			return x <= 0.0 ? 0.0 : std::pow(2.0, 10.0 * (x - 1.0));
		case EXPO_OUT:
			return x >= 1.0 ? 1.0 : 1.0 - std::pow(2.0, -10.0 * x);
		case BACK_OUT: {
			const double c = 1.70158;
			const double y = x - 1.0;
			return 1.0 + (c + 1.0) * y * y * y + c * y * y;
		}
		default:
			return x;
	}
}

} // namespace vfx
} // namespace godot
