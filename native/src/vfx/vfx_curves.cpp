// Written by Claude (claude-opus-5-5), 2026-12-02. History: native/CHANGELOG.md.
// See vfx_curves.h. Each step follows values.gd, layers.gd and light.gd's GDScript in the same order and precision (doubles, then
// single-precision vectors where GDScript builds them), so the two give the same numbers.
#include "vfx_curves.h"
#include "vfx_strips.h"

#include <godot_cpp/classes/light3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include <cmath>

using namespace godot;

namespace {

double number(const Variant &x) {
	switch (x.get_type()) {
		case Variant::FLOAT:
		case Variant::INT:
		case Variant::BOOL:
			return double(x);
		default:
			return 0.0; // values.gd reads numbers; anything else isn't a value the runtime makes
	}
}

VfxCurves::Value read_value(const Variant &x) {
	VfxCurves::Value out;
	if (x.get_type() == Variant::COLOR) {
		const Color c = x;
		out.list = true;
		out.color = true;
		out.n = 4;
		out.v[0] = c.r;
		out.v[1] = c.g;
		out.v[2] = c.b;
		out.v[3] = c.a;
		return out;
	}
	if (x.get_type() == Variant::ARRAY) {
		const Array a = x;
		out.list = true;
		out.n = int(Math::min(a.size(), int64_t(4)));
		for (int i = 0; i < out.n; i++) {
			out.v[i] = number(a[i]);
		}
		return out;
	}
	out.v[0] = number(x);
	return out;
}

// values.gd's _lerp_any: two lists lerp up to the shorter; a number with a list is spread across the list first.
VfxCurves::Value lerp_any(const VfxCurves::Value &a, const VfxCurves::Value &b, double w) {
	VfxCurves::Value out;
	if (!a.list && !b.list) {
		out.v[0] = Math::lerp(a.v[0], b.v[0], w);
		return out;
	}
	out.list = true;
	out.n = a.list && b.list ? Math::min(a.n, b.n) : (a.list ? a.n : b.n);
	for (int i = 0; i < out.n; i++) {
		const double x0 = a.list ? a.v[i] : a.v[0];
		const double x1 = b.list ? b.v[i] : b.v[0];
		out.v[i] = Math::lerp(x0, x1, w);
	}
	return out;
}

// rand.gd's noise1: value noise between whole steps, smoothed.
double noise1(double x, int64_t seed, int64_t channel) {
	const int64_t i = int64_t(std::floor(x));
	const double f = x - double(i);
	const double w = f * f * (3.0 - 2.0 * f);
	return Math::lerp(VfxStrips::rand01(seed, i, channel), VfxStrips::rand01(seed, i + 1, channel), w);
}

} // namespace

void VfxCurves::set_slot(int64_t slot, const Variant &value) {
	ERR_FAIL_COND_MSG(slot < 0 || slot > 255, "VfxCurves.set_slot: slot out of range");
	if (int64_t(_slots.size()) <= slot) {
		_slots.resize(size_t(slot + 1));
	}
	Slot &s = _slots[size_t(slot)];
	s = Slot();
	s.set = true;
	if (value.get_type() == Variant::DICTIONARY) {
		const Dictionary d = value;
		if (d.has("curve")) {
			s.curve = true;
			const Array list = d["curve"];
			const String default_ease = d.get("ease", "linear");
			s.keys.reserve(size_t(list.size()));
			for (int64_t i = 0; i < list.size(); i++) {
				const Array k = list[i];
				Key key;
				key.t = number(k[0]);
				key.value = read_value(k[1]);
				key.ease = vfx::ease_of(k.size() > 2 ? String(k[2]) : default_ease);
				s.keys.push_back(key);
			}
			return;
		}
	}
	s.constant = read_value(value);
}

bool VfxCurves::has_slot(int64_t slot) const {
	return _slot(slot) != nullptr;
}

bool VfxCurves::is_curve(int64_t slot) const {
	const Slot *s = _slot(slot);
	return s != nullptr && s->curve;
}

const VfxCurves::Slot *VfxCurves::_slot(int64_t slot) const {
	if (slot < 0 || slot >= int64_t(_slots.size()) || !_slots[size_t(slot)].set) {
		return nullptr;
	}
	return &_slots[size_t(slot)];
}

// values.gd's eval.
VfxCurves::Value VfxCurves::eval(int64_t slot, double u) const {
	const Slot *s = _slot(slot);
	if (s == nullptr) {
		return Value();
	}
	if (!s->curve) {
		return s->constant;
	}
	const std::vector<Key> &keys = s->keys;
	if (keys.empty()) {
		return Value();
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
			return lerp_any(keys[i].value, keys[i + 1].value, vfx::ease_fn(keys[i].ease, x));
		}
	}
	return keys.back().value;
}

double VfxCurves::f(int64_t slot, double u) const {
	const Value x = eval(slot, u);
	if (x.list) {
		return x.n > 0 ? x.v[0] : 0.0;
	}
	return x.v[0];
}

Vector2 VfxCurves::v2(int64_t slot, double u) const {
	const Value x = eval(slot, u);
	if (x.list) {
		if (x.n >= 2) {
			return Vector2(real_t(x.v[0]), real_t(x.v[1]));
		}
		if (x.n == 1) {
			return Vector2(real_t(x.v[0]), real_t(x.v[0]));
		}
		return Vector2();
	}
	return Vector2(real_t(x.v[0]), real_t(x.v[0]));
}

Vector3 VfxCurves::v3(int64_t slot, double u) const {
	const Value x = eval(slot, u);
	if (x.list) {
		return Vector3(real_t(x.n > 0 ? x.v[0] : 0.0), real_t(x.n > 1 ? x.v[1] : 0.0), real_t(x.n > 2 ? x.v[2] : 0.0));
	}
	return Vector3(real_t(x.v[0]), real_t(x.v[0]), real_t(x.v[0]));
}

Color VfxCurves::col(int64_t slot, double u) const {
	const Value x = eval(slot, u);
	if (x.color) {
		return Color(float(x.v[0]), float(x.v[1]), float(x.v[2]), float(x.v[3]));
	}
	if (x.list && x.n >= 3) {
		return Color(float(x.v[0]), float(x.v[1]), float(x.v[2]), float(x.n > 3 ? x.v[3] : 1.0));
	}
	return Color(1, 1, 1, 1);
}

void VfxCurves::place_3d(Node3D *node, double u, const Vector3 &follow, const Vector2 &extra_scale, bool use_rotation,
		int64_t position_slot, int64_t rotation_slot, int64_t scale_slot) const {
	ERR_FAIL_NULL(node);
	node->set_position(v3(position_slot, u) + follow);
	node->set_rotation_degrees(use_rotation ? v3(rotation_slot, u) : Vector3());
	const Vector3 s = v3(scale_slot, u);
	// GDScript: max(s.x * extra_scale.x, 0.00001) in doubles, then a single-precision Vector3.
	node->set_scale(Vector3(real_t(Math::max(double(s.x) * double(extra_scale.x), 0.00001)),
			real_t(Math::max(double(s.y) * double(extra_scale.y), 0.00001)), real_t(Math::max(double(s.z), 0.00001))));
}

void VfxCurves::light_3d(OmniLight3D *light, double u, double emission_scale, double flicker, int64_t energy_slot,
		int64_t opacity_slot, int64_t color_slot, int64_t range_slot) const {
	ERR_FAIL_NULL(light);
	double energy = f(energy_slot, u) * f(opacity_slot, u) * emission_scale * flicker;
	const Color c = col(color_slot, u);
	const double peak = Math::max(Math::max(double(c.r), double(c.g)), Math::max(double(c.b), 1.0));
	const Color shown = Color(float(double(c.r) / peak), float(double(c.g) / peak), float(double(c.b) / peak)).linear_to_srgb();
	energy *= peak;
	const double reach = f(range_slot, u);
	light->set_param(Light3D::PARAM_ENERGY, float(energy));
	light->set_color(shown);
	// A light's range ignores its node's scale, so a scaled effect scales it here.
	light->set_param(Light3D::PARAM_RANGE, float(reach * (light->is_inside_tree() ? double(light->get_global_basis().get_scale().x) : 1.0)));
}

double VfxCurves::flicker(double clock, double amount, double rate, int64_t seed) {
	if (amount <= 0.0) {
		return 1.0;
	}
	const double n = 0.65 * noise1(clock * rate, seed, 0) + 0.35 * noise1(clock * rate * 2.7, seed, 1);
	return 1.0 - amount * n;
}

void VfxCurves::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_slot", "slot", "value"), &VfxCurves::set_slot);
	ClassDB::bind_method(D_METHOD("has_slot", "slot"), &VfxCurves::has_slot);
	ClassDB::bind_method(D_METHOD("is_curve", "slot"), &VfxCurves::is_curve);
	ClassDB::bind_method(D_METHOD("f", "slot", "u"), &VfxCurves::f);
	ClassDB::bind_method(D_METHOD("v2", "slot", "u"), &VfxCurves::v2);
	ClassDB::bind_method(D_METHOD("v3", "slot", "u"), &VfxCurves::v3);
	ClassDB::bind_method(D_METHOD("col", "slot", "u"), &VfxCurves::col);
	ClassDB::bind_method(D_METHOD("place_3d", "node", "u", "follow", "extra_scale", "use_rotation", "position_slot", "rotation_slot", "scale_slot"),
			&VfxCurves::place_3d);
	ClassDB::bind_method(D_METHOD("light_3d", "light", "u", "emission_scale", "flicker", "energy_slot", "opacity_slot", "color_slot", "range_slot"),
			&VfxCurves::light_3d);
	ClassDB::bind_static_method("VfxCurves", D_METHOD("flicker", "clock", "amount", "rate", "seed"), &VfxCurves::flicker);
}
