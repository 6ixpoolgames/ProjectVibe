// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
#include "client_snapshot_decoder.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector3i.hpp>

using namespace godot;

namespace {
constexpr int64_t INT_PATCH_LIMIT = int64_t(1) << 62;
constexpr int64_t INT32_MAX_VALUE = 2147483647;
constexpr int64_t INT32_MIN_VALUE = -2147483647 - 1;
constexpr int64_t INT64_MAX_VALUE = INT64_MAX;
constexpr int64_t INT64_MIN_VALUE = INT64_MIN;
} // namespace

void ClientSnapshotDecoder::setup(int64_t ring_size, int64_t mask_bits) {
	m_ring_size = ring_size > 0 ? ring_size : 1;
	m_mask_bits = mask_bits > 0 && mask_bits <= 62 ? mask_bits : 30;
	m_rings.clear();
}

void ClientSnapshotDecoder::keep_baseline(int64_t entity_id, int64_t tick, const Array &values) {
	if (tick < 0) {
		return;
	}
	Ring &ring = m_rings[entity_id];
	if (ring.ticks.empty()) {
		ring.ticks.assign(size_t(m_ring_size), -1);
		ring.lists.resize(size_t(m_ring_size));
	}
	const size_t slot = size_t(tick % m_ring_size);
	ring.ticks[slot] = tick;
	ring.lists[slot] = values;
}

Variant ClientSnapshotDecoder::baseline_at(int64_t entity_id, int64_t tick) const {
	if (tick < 0) {
		return Variant();
	}
	auto found = m_rings.find(entity_id);
	if (found == m_rings.end()) {
		return Variant();
	}
	const size_t slot = size_t(tick % m_ring_size);
	if (found->second.ticks[slot] != tick) {
		return Variant();
	}
	return found->second.lists[slot];
}

void ClientSnapshotDecoder::forget(int64_t entity_id) {
	m_rings.erase(entity_id);
}

void ClientSnapshotDecoder::clear() {
	m_rings.clear();
}

int64_t ClientSnapshotDecoder::get_entity_count() const {
	return (int64_t)m_rings.size();
}

// NetSnapshotReceiver.rebuild_with_layout.
Variant ClientSnapshotDecoder::rebuild(int64_t entity_id, int64_t size, const Array &encodings, int64_t tick, const Array &delta) {
	const int64_t masks_needed = (size + m_mask_bits - 1) / m_mask_bits;
	if (size <= 0 || delta.size() < 1 + masks_needed) {
		return Variant();
	}
	int64_t from_id = entity_id;
	int64_t back = 0;
	const Variant &first = delta[0];
	if (first.get_type() == Variant::VECTOR2I) {
		const Vector2i like = first;
		back = like.x;
		from_id = like.y;
	} else if (first.get_type() == Variant::INT) {
		back = first;
	} else {
		return Variant();
	}
	const Variant base = baseline_at(from_id, tick - back);
	if (base.get_type() != Variant::ARRAY || Array(base).size() != size) {
		return Variant();
	}
	return apply_changes(base, delta, encodings, true);
}

// NetDeltas.apply_changes, step for step.
Variant ClientSnapshotDecoder::apply_changes(const Array &base, const Array &delta, const Array &encodings, bool allow_patches) {
	const int64_t size = base.size();
	const int64_t masks_needed = (size + m_mask_bits - 1) / m_mask_bits;
	if (size == 0 || delta.size() < 1 + masks_needed) {
		return Variant();
	}
	Array rebuilt = base.duplicate(false); // shallow: an array inside is shared, but nothing changes them
	int64_t next = 1 + masks_needed;
	for (int64_t m = 0; m < masks_needed; m++) {
		const Variant &mask_value = delta[1 + m];
		if (mask_value.get_type() != Variant::INT) {
			return Variant();
		}
		int64_t mask = mask_value;
		int64_t bit = 0;
		while (mask != 0 && bit < m_mask_bits) {
			if (mask & 1) {
				const int64_t i = m * m_mask_bits + bit;
				if (i >= size || next >= delta.size()) {
					return Variant();
				}
				Variant value = delta[next];
				const Variant &was = rebuilt[i];
				// A vector's change from the baseline, in steps of its encoding (a Vector3i where the baseline holds a vector); nothing
				// to change where the baseline holds nothing, so refused.
				if (value.get_type() == Variant::VECTOR3I) {
					if (was.get_type() == Variant::STRING_NAME && StringName(was) == m_missing) {
						return Variant();
					}
					if (was.get_type() == Variant::VECTOR3) {
						const state_encoding::Encoding encoding = i < encodings.size()
								? m_encoding_names.id_of(StringName(encodings[i]))
								: state_encoding::ENC_RAW;
						double step = 0.0;
						if (encoding == state_encoding::ENC_VECTOR3_MM || encoding == state_encoding::ENC_AUTO) {
							step = state_encoding::MM;
						} else if (encoding == state_encoding::ENC_VECTOR3_CM) {
							step = state_encoding::CM;
						}
						if (step <= 0.0) {
							return Variant();
						}
						const Vector3 moved = Vector3(was) + Vector3(Vector3i(value)) * real_t(step);
						// StateEncoding.quantize: snapped to the encoding's step.
						const real_t snap = real_t(encoding == state_encoding::ENC_VECTOR3_CM ? state_encoding::CM : state_encoding::MM);
						value = moved.snapped(Vector3(snap, snap, snap));
					}
				}
				if (is_int_patch(value)) {
					value = apply_int_patch(was, value);
					if (value.get_type() == Variant::NIL) {
						return Variant();
					}
				} else if (value.get_type() == Variant::ARRAY) {
					const Array patch = value;
					if (patch.size() == 4 && patch[0].get_type() == Variant::STRING_NAME && StringName(patch[0]) == m_record_patch_mark) {
						if (!allow_patches) {
							return Variant();
						}
						value = apply_record_patch(was, patch);
						if (value.get_type() == Variant::NIL) {
							return Variant();
						}
					}
				}
				rebuilt[i] = value;
				next++;
			}
			mask >>= 1;
			bit++;
		}
	}
	if (next != delta.size()) {
		return Variant();
	}
	return rebuilt;
}

// NetDeltas.is_int_patch.
bool ClientSnapshotDecoder::is_int_patch(const Variant &value) const {
	if (value.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array patch = value;
	if (patch.size() != 4 || patch[0].get_type() != Variant::STRING_NAME || StringName(patch[0]) != m_int_patch_mark) {
		return false;
	}
	if (patch[1].get_type() != Variant::INT || int64_t(patch[1]) < 0 || int64_t(patch[1]) > 1 || patch[2].get_type() != Variant::INT ||
			int64_t(patch[2]) < 1 || int64_t(patch[2]) > 255) {
		return false;
	}
	if (patch[3].get_type() != Variant::PACKED_INT64_ARRAY) {
		return false;
	}
	const PackedInt64Array changes = patch[3];
	const int64_t size = patch[2];
	if (changes.size() % 2 != 0 || changes.size() / 2 > size) {
		return false;
	}
	for (int64_t k = 0; k < changes.size(); k += 2) {
		if (changes[k] < 0 || changes[k] >= size || changes[k + 1] >= INT_PATCH_LIMIT || changes[k + 1] <= -INT_PATCH_LIMIT) {
			return false;
		}
	}
	return true;
}

// NetDeltas.apply_int_patch.
Variant ClientSnapshotDecoder::apply_int_patch(const Variant &base, const Array &patch) const {
	if (!is_int_patch(patch)) {
		return Variant();
	}
	const int64_t kind = patch[1];
	const int64_t size = patch[2];
	const PackedInt64Array changes = patch[3];
	if (kind == 0 && base.get_type() == Variant::PACKED_INT32_ARRAY) {
		PackedInt32Array out = PackedInt32Array(base).duplicate();
		if (out.size() > 255) {
			return Variant();
		}
		out.resize(size);
		for (int64_t k = 0; k < changes.size(); k += 2) {
			const int64_t at = changes[k];
			const int64_t was = out[at];
			const int64_t change = changes[k + 1];
			if ((change > 0 && was > INT64_MAX_VALUE - change) || (change < 0 && was < INT64_MIN_VALUE - change)) {
				return Variant();
			}
			const int64_t value = was + change;
			if (value > INT32_MAX_VALUE || value < INT32_MIN_VALUE) {
				return Variant();
			}
			out.set(at, int32_t(value));
		}
		return out;
	}
	if (kind == 1 && base.get_type() == Variant::PACKED_INT64_ARRAY) {
		PackedInt64Array out = PackedInt64Array(base).duplicate();
		if (out.size() > 255) {
			return Variant();
		}
		out.resize(size);
		for (int64_t k = 0; k < changes.size(); k += 2) {
			const int64_t at = changes[k];
			const int64_t was = out[at];
			const int64_t change = changes[k + 1];
			if ((change > 0 && was > INT64_MAX_VALUE - change) || (change < 0 && was < INT64_MIN_VALUE - change)) {
				return Variant();
			}
			out.set(at, was + change);
		}
		return out;
	}
	return Variant();
}

// NetDeltas.apply_record_patch: a record section (records sorted by name) rebuilt from the baseline's and a patch,
// ["~p", changed, added, removed]. Everything checked before it's trusted: a patch comes off the wire.
Variant ClientSnapshotDecoder::apply_record_patch(const Variant &base, const Array &patch) const {
	if (base.get_type() != Variant::ARRAY || patch.size() != 4) {
		return Variant();
	}
	for (int64_t k = 1; k < 4; k++) {
		if (patch[k].get_type() != Variant::ARRAY) {
			return Variant();
		}
	}
	const Array changed = patch[1];
	const Array added = patch[2];
	const Array removed = patch[3];
	for (int64_t e = 0; e < changed.size(); e++) {
		const Variant &entry_value = changed[e];
		if (entry_value.get_type() != Variant::ARRAY) {
			return Variant();
		}
		const Array entry = entry_value;
		if (entry.size() < 2 || entry[0].get_type() != Variant::INT || entry[1].get_type() != Variant::INT || int64_t(entry[1]) < 0) {
			return Variant();
		}
	}
	for (int64_t r = 0; r < added.size(); r++) {
		const Variant &record = added[r];
		if (record.get_type() != Variant::ARRAY || Array(record).is_empty() || Array(record)[0].get_type() != Variant::STRING) {
			return Variant();
		}
	}
	const Array listed = base;
	Dictionary by_name;
	for (int64_t r = 0; r < listed.size(); r++) {
		const Variant &record = listed[r];
		if (record.get_type() == Variant::ARRAY && !Array(record).is_empty()) {
			by_name[Array(record)[0]] = Array(record).duplicate(false);
		}
	}
	for (int64_t e = 0; e < changed.size(); e++) {
		const Array entry = changed[e];
		const int64_t at = entry[0];
		if (at < 0 || at >= listed.size() || listed[at].get_type() != Variant::ARRAY || Array(listed[at]).is_empty()) {
			return Variant();
		}
		const Variant found = by_name.get(Array(listed[at])[0], Variant());
		if (found.get_type() == Variant::NIL) {
			return Variant();
		}
		Array record = found; // the copy held in by_name, changed in place
		int64_t mask = entry[1];
		int64_t next = 2;
		int64_t k = 1;
		while (mask != 0) {
			if (mask & 1) {
				if (k >= record.size() || next >= entry.size()) {
					return Variant();
				}
				const Variant &value = entry[next];
				if (is_int_patch(value)) {
					const Variant patched = apply_int_patch(record[k], value);
					if (patched.get_type() == Variant::NIL) {
						return Variant();
					}
					record[k] = patched;
				} else {
					record[k] = value;
				}
				next++;
			}
			mask >>= 1;
			k++;
		}
	}
	for (int64_t r = 0; r < added.size(); r++) {
		const Array record = added[r];
		by_name[record[0]] = record.duplicate(false);
	}
	for (int64_t r = 0; r < removed.size(); r++) {
		const Variant &at_value = removed[r];
		if (at_value.get_type() != Variant::INT || int64_t(at_value) < 0 || int64_t(at_value) >= listed.size()) {
			return Variant();
		}
		const Variant &gone = listed[int64_t(at_value)];
		if (gone.get_type() != Variant::ARRAY || Array(gone).is_empty()) {
			return Variant(); // GDScript stops on a script error here; refused instead, as a broken patch
		}
		by_name.erase(Array(gone)[0]);
	}
	// Sorted by name with Godot's own sort, as GDScript's Array.sort().
	Array names = by_name.keys();
	names.sort();
	Array out;
	out.resize(names.size());
	for (int64_t r = 0; r < names.size(); r++) {
		out[r] = by_name[names[r]];
	}
	return out;
}

void ClientSnapshotDecoder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "ring_size", "mask_bits"), &ClientSnapshotDecoder::setup);
	ClassDB::bind_method(D_METHOD("keep_baseline", "entity_id", "tick", "values"), &ClientSnapshotDecoder::keep_baseline);
	ClassDB::bind_method(D_METHOD("baseline_at", "entity_id", "tick"), &ClientSnapshotDecoder::baseline_at);
	ClassDB::bind_method(D_METHOD("forget", "entity_id"), &ClientSnapshotDecoder::forget);
	ClassDB::bind_method(D_METHOD("clear"), &ClientSnapshotDecoder::clear);
	ClassDB::bind_method(D_METHOD("get_entity_count"), &ClientSnapshotDecoder::get_entity_count);
	ClassDB::bind_method(D_METHOD("rebuild", "entity_id", "size", "encodings", "tick", "delta"), &ClientSnapshotDecoder::rebuild);
	ClassDB::bind_method(D_METHOD("apply_changes", "base", "delta", "encodings", "allow_patches"), &ClientSnapshotDecoder::apply_changes,
			DEFVAL(true));
}
