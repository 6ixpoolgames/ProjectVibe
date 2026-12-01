// Written by Claude (claude-opus-5-5), 2026-12-02. History: native/CHANGELOG.md.
// See vfx_strips.h. Every loop follows beam.gd's GDScript twin step for step, in the same order, so the two give the same numbers.
#include "vfx_strips.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cmath>
#include <vector>

using namespace godot;

namespace {

constexpr uint64_t MASK = 0xffffffffULL;

// values.gd's eases, by number (names are read once, as a curve is read).
enum Ease { LINEAR, IN, OUT, IN_OUT, HOLD, EXPO_IN, EXPO_OUT, BACK_OUT };

Ease ease_of(const String &name) {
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
double ease_fn(Ease ease, double x) {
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

// A key's value as values.gd's f reads it: a list by its first number.
double first_number(const Variant &value) {
	if (value.get_type() == Variant::ARRAY) {
		const Array list = value;
		return list.is_empty() ? 0.0 : double(list[0]);
	}
	return double(value);
}

// A curve read once into plain numbers, for evaluating at many points: what curve_f does, without a Dictionary lookup each time.
struct Curve {
	struct Key {
		double t;
		double value;
		Ease ease;
	};
	std::vector<Key> keys;

	explicit Curve(const Variant &curve) {
		if (curve.get_type() != Variant::DICTIONARY) {
			return;
		}
		const Dictionary dict = curve;
		if (!dict.has("curve")) {
			return;
		}
		const Array list = dict["curve"];
		const String default_ease = dict.get("ease", "linear");
		keys.reserve(size_t(list.size()));
		for (int64_t i = 0; i < list.size(); i++) {
			const Array k = list[i];
			keys.push_back({ double(k[0]), first_number(k[1]), ease_of(k.size() > 2 ? String(k[2]) : default_ease) });
		}
	}

	double at(double u) const {
		if (keys.empty()) {
			return 0.0;
		}
		if (u <= keys.front().t) {
			return keys.front().value;
		}
		if (u >= keys.back().t) {
			return keys.back().value;
		}
		for (size_t i = 0; i + 1 < keys.size(); i++) {
			const double t0 = keys[i].t;
			const double t1 = keys[i + 1].t;
			if (u >= t0 && u < t1) {
				const double span = t1 - t0;
				const double x = span <= 0.0 ? 0.0 : (u - t0) / span;
				return Math::lerp(keys[i].value, keys[i + 1].value, ease_fn(keys[i].ease, x));
			}
		}
		return keys.back().value;
	}
};

// beam.gd's _across: two directions across dir, at right angles to it and each other.
void across(const Vector3 &dir, Vector3 &e1, Vector3 &e2) {
	const Vector3 helper = Math::abs(dir.normalized().y) < 0.95f ? Vector3(0, 1, 0) : Vector3(1, 0, 0);
	e1 = dir.cross(helper).normalized();
	e2 = dir.cross(e1).normalized();
}

} // namespace

double VfxStrips::rand01(int64_t a, int64_t b, int64_t c) {
	// GDScript's ints are 64 bits and wrap; unsigned arithmetic wraps the same, without undefined behaviour.
	uint64_t h = (uint64_t(a) * 73856093ULL ^ uint64_t(b) * 19349663ULL ^ uint64_t(c) * 83492791ULL) & MASK;
	h ^= h >> 16;
	h = (h * 0x7feb352dULL) & MASK;
	h ^= h >> 15;
	h = (h * 0x846ca68bULL) & MASK;
	h ^= h >> 16;
	return double(h) / 4294967296.0;
}

double VfxStrips::curve_f(const Variant &curve, double u) {
	if (curve.get_type() != Variant::DICTIONARY) {
		return first_number(curve);
	}
	return Curve(curve).at(u);
}

PackedVector3Array VfxStrips::displace(const Vector3 &a, const Vector3 &b, double amp, int64_t levels, double rough, int64_t seed,
		int64_t strike, bool is_3d) {
	const Vector3 axis = b - a;
	Vector3 e1;
	Vector3 e2;
	if (axis.length_squared() > 0.0000001f) {
		if (is_3d) {
			across(axis, e1, e2);
		} else {
			e1 = Vector3(-axis.y, axis.x, 0.0f).normalized();
		}
	}
	std::vector<Vector3> pts = { a, b };
	std::vector<Vector3> next;
	int64_t draw = 0;
	double step = amp;
	for (int64_t level = 0; level < levels; level++) {
		next.clear();
		next.reserve(pts.size() * 2);
		for (size_t i = 0; i + 1 < pts.size(); i++) {
			next.push_back(pts[i]);
			const double x = rand01(seed, strike, draw) * 2.0 - 1.0;
			const double y = rand01(seed, strike, draw + 1) * 2.0 - 1.0;
			draw += 2;
			// GDScript: (pts[i] + pts[i + 1]) * 0.5 + (e1 * x + e2 * y) * step, with Vector3 times a float in single precision.
			next.push_back((pts[i] + pts[i + 1]) * 0.5f + (e1 * real_t(x) + e2 * real_t(y)) * real_t(step));
		}
		next.push_back(pts.back());
		pts.swap(next);
		step *= rough;
	}
	PackedVector3Array out;
	out.resize(int64_t(pts.size()));
	for (size_t i = 0; i < pts.size(); i++) {
		out.set(int64_t(i), pts[i]);
	}
	return out;
}

PackedVector3Array VfxStrips::line(const Vector3 &a, const Vector3 &b, int64_t n, double sag, const Vector3 &down) {
	n = Math::max(n, int64_t(1));
	PackedVector3Array out;
	out.resize(n + 1);
	for (int64_t i = 0; i <= n; i++) {
		const double s = double(i) / double(n);
		// GDScript: a.lerp(b, s) + down * sag * 4.0 * s * (1.0 - s), each Vector3 times a float in single precision, left to right.
		out.set(i, a.lerp(b, real_t(s)) + down * real_t(sag) * 4.0f * real_t(s) * real_t(1.0 - s));
	}
	return out;
}

Array VfxStrips::build(const Array &lines, double width, const Variant &along, const Vector3 &cam_local, bool facing, bool is_3d) {
	const bool flat = along.get_type() != Variant::DICTIONARY;
	const double flat_along = flat ? double(along) : 0.0;
	const Curve along_curve(along); // read once for the whole strip
	PackedVector3Array v3;
	PackedVector3Array n3;
	PackedVector2Array v2;
	PackedVector2Array uvs;
	PackedInt32Array idx;
	std::vector<double> dist;
	for (int64_t l = 0; l < lines.size(); l++) {
		const Array line = lines[l];
		const PackedVector3Array pts = line[0];
		const int64_t count = pts.size();
		if (count < 2) {
			continue;
		}
		const double u0 = line[1];
		const double u1 = line[2];
		const double scale = line[3];
		const bool taper = line[4];
		dist.assign(size_t(count), 0.0);
		for (int64_t i = 1; i < count; i++) {
			dist[size_t(i)] = dist[size_t(i - 1)] + double(pts[i].distance_to(pts[i - 1]));
		}
		const double total = Math::max(dist[size_t(count - 1)], 0.000001);
		const int64_t base = uvs.size();
		Vector3 last_side(1, 0, 0);
		for (int64_t i = 0; i < count; i++) {
			const Vector3 p = pts[i];
			Vector3 tangent = pts[Math::min(i + 1, count - 1)] - pts[Math::max(i - 1, int64_t(0))];
			Vector3 side = last_side;
			Vector3 to_cam(0, 0, 1);
			if (tangent.length_squared() > 0.0000000001f) {
				tangent = tangent.normalized();
				if (!is_3d) {
					side = Vector3(-tangent.y, tangent.x, 0.0f);
				} else {
					to_cam = facing ? cam_local - p : Vector3(0, 0, 1);
					side = tangent.cross(to_cam);
				}
				side = side.length_squared() > 0.0000000001f ? side.normalized() : last_side;
			}
			last_side = side;
			const double s = dist[size_t(i)] / total;
			const double gu = Math::lerp(u0, u1, s);
			const double half = width * 0.5 * scale * (flat ? flat_along : along_curve.at(gu)) * (taper ? Math::lerp(1.0, 0.25, s) : 1.0);
			if (is_3d) {
				v3.push_back(p - side * real_t(half));
				v3.push_back(p + side * real_t(half));
				const Vector3 n = to_cam.length_squared() > 0.0f ? to_cam.normalized() : Vector3(0, 0, 1);
				n3.push_back(n);
				n3.push_back(n);
			} else {
				v2.push_back(Vector2(real_t(p.x - side.x * half), real_t(p.y - side.y * half)));
				v2.push_back(Vector2(real_t(p.x + side.x * half), real_t(p.y + side.y * half)));
			}
			uvs.push_back(Vector2(real_t(gu), 0.0f));
			uvs.push_back(Vector2(real_t(gu), 1.0f));
		}
		// meshes.gd's _strip_indices, offset by base.
		for (int64_t i = 0; i < count - 1; i++) {
			const int32_t a = int32_t(i * 2 + base);
			idx.push_back(a);
			idx.push_back(a + 1);
			idx.push_back(a + 2);
			idx.push_back(a + 1);
			idx.push_back(a + 3);
			idx.push_back(a + 2);
		}
	}
	Array out;
	out.append(is_3d ? Variant(v3) : Variant(v2));
	out.append(n3);
	out.append(uvs);
	out.append(idx);
	return out;
}

void VfxStrips::_bind_methods() {
	ClassDB::bind_static_method("VfxStrips", D_METHOD("rand01", "a", "b", "c"), &VfxStrips::rand01);
	ClassDB::bind_static_method("VfxStrips", D_METHOD("displace", "a", "b", "amp", "levels", "rough", "seed", "strike", "is_3d"),
			&VfxStrips::displace);
	ClassDB::bind_static_method("VfxStrips", D_METHOD("build", "lines", "width", "along", "cam_local", "facing", "is_3d"),
			&VfxStrips::build);
	ClassDB::bind_static_method("VfxStrips", D_METHOD("curve_f", "curve", "u"), &VfxStrips::curve_f);
	ClassDB::bind_static_method("VfxStrips", D_METHOD("line", "a", "b", "n", "sag", "down"), &VfxStrips::line);
}
