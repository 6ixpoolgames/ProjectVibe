// Written by Claude (claude-opus-5-5), 2026-12-06. History: native/CHANGELOG.md.
// replay_bytes: writing replay bytes exactly as GDScript's StreamPeerBuffer writes them (little-endian, put_half through the engine's
// own rounding), and GDScript's roundi and wrapf, for the replay channels' C++ packers (ReplayMotionPacker, ReplayInputPacker).
#pragma once

#include "state_encoding.h"

#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>
#include <cstdint>
#include <vector>

namespace replay_bytes {

inline void put_u16(std::vector<uint8_t> &out, uint16_t value) {
	out.push_back(uint8_t(value));
	out.push_back(uint8_t(value >> 8));
}

inline void put_u32(std::vector<uint8_t> &out, uint32_t value) {
	for (int shift = 0; shift < 32; shift += 8) {
		out.push_back(uint8_t(value >> shift));
	}
}

inline void put_u64(std::vector<uint8_t> &out, uint64_t value) {
	for (int shift = 0; shift < 64; shift += 8) {
		out.push_back(uint8_t(value >> shift));
	}
}

// StreamPeerBuffer.put_half: the float made into 16 bits by the engine's own rounding.
inline void put_half(std::vector<uint8_t> &out, double value) {
	put_u16(out, godot::Math::make_half_float(float(value)));
}

// GDScript's roundi of metres * 1000: to the nearest whole millimetre, halves away from zero.
inline int64_t whole_mm(real_t metres) {
	return int64_t(std::round(double(metres) * 1000.0));
}

// GDScript's wrapf(angle, -PI, PI), through the engine, so the same double comes out.
inline double wrap_angle(double angle) {
	return godot::UtilityFunctions::wrapf(angle, -state_encoding::PI_VALUE, state_encoding::PI_VALUE);
}

} // namespace replay_bytes
