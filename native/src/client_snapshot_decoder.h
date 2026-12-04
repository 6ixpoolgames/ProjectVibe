// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
// ClientSnapshotDecoder: a client's side of delta snapshots in C++. It keeps what the server sent for each entity on recent ticks
// (its baselines, a ring of ring_size ticks per entity) and rebuilds a delta into the full state list from the baseline it names.
// NetSnapshotReceiver owns one and uses it in place of its own baselines and NetDeltas.apply_changes.
//
// Twin: NetSnapshotReceiver's keep_baseline, baseline_at and rebuild_with_layout, and NetDeltas.apply_changes (with apply_int_patch
// and apply_record_patch), in GDScript; they stay the backup. netcode/tests/net_codec_selftest compares the two.
// REFACTOR: kept twice, here and in NetDeltas.gd and NetSnapshotReceiver.gd (reusable, extensible); see the row in native/CHANGELOG.md.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

#include "state_encoding.h"

namespace godot {

class ClientSnapshotDecoder : public RefCounted {
	GDCLASS(ClientSnapshotDecoder, RefCounted)

public:
	// Ticks kept per entity (NetworkSession.BASELINE_RING) and values a change mask covers (NetworkSession.DELTA_MASK_BITS). Set before
	// anything is kept; changing them forgets every baseline.
	void setup(int64_t ring_size, int64_t mask_bits);
	// Keeps what the server sent for an entity on a tick (the list itself, not a copy).
	void keep_baseline(int64_t entity_id, int64_t tick, const Array &values);
	// What was kept for it on that tick, or null.
	Variant baseline_at(int64_t entity_id, int64_t tick) const;
	// Forgets an entity's baselines (it's gone), or everyone's (the session ended).
	void forget(int64_t entity_id);
	void clear();
	// Entities with baselines kept.
	int64_t get_entity_count() const;
	// The full state list from a delta ([ticks back, masks..., changed values]) and the baseline it names, for an entity whose state
	// list has size entries with these encodings. Ticks back as a Vector2i (x ticks back, y the entity) is another entity's baseline
	// (one of the same kind). Null if the baseline isn't here or the delta doesn't fit.
	Variant rebuild(int64_t entity_id, int64_t size, const Array &encodings, int64_t tick, const Array &delta);
	// NetDeltas.apply_changes: base rebuilt with changes laid out as delta_state gives them. Null if they don't fit. allow_patches
	// false refuses a record patch (a client's input never holds one).
	Variant apply_changes(const Array &base, const Array &delta, const Array &encodings, bool allow_patches = true);

protected:
	static void _bind_methods();

private:
	struct Ring {
		std::vector<int64_t> ticks;
		std::vector<Array> lists;
	};

	bool is_int_patch(const Variant &value) const;
	Variant apply_int_patch(const Variant &base, const Array &patch) const;
	Variant apply_record_patch(const Variant &base, const Array &patch) const;

	std::unordered_map<int64_t, Ring> m_rings;
	int64_t m_ring_size = 8;
	int64_t m_mask_bits = 30;

	// Godot's interned names, made once here because they can't exist before the engine has started.
	StringName m_missing = StringName("__tick_state_missing__");
	StringName m_int_patch_mark = StringName("~i");
	StringName m_record_patch_mark = StringName("~p");
	state_encoding::EncodingNames m_encoding_names;
};

} // namespace godot
