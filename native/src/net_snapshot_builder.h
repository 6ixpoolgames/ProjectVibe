// Written by Claude (claude-opus-5-5), 2026-12-03. History: native/CHANGELOG.md.
// NetSnapshotBuilder: builds each client's snapshot packets on the server in one call per client, reading entity state in place from
// the C++ StateStore. The twin of NetSnapshotSender._build_for_peer_gd in GDScript, which gives the same packets
// (tests/net_session_selftest compares them). NetSnapshotSender makes one per snapshot when the library and the C++ store are there.
//
// Why this exists: the per-client loop in GDScript (baselines, encodings, ordering, cutting into parts, packets) was most of a snapshot
// send once encoding itself had moved to C++ (netcode changelog, 2026-12-03); it grows with every client.
#pragma once

#include "net_codec.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class NetSnapshotBuilder : public RefCounted {
	GDCLASS(NetSnapshotBuilder, RefCounted)

public:
	// Starts a snapshot: the codec that encodes, the C++ StateStore the rows are in, the tick, and the session's snapshot settings.
	void begin(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age, bool skip_unchanged,
			int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits);
	// One entity in the snapshot, in the order they go: its id, store handle, owner, whether every client simulates it (predicted),
	// its state encodings, the entries hidden from a client that simulates it and from one that only draws it, its lists beside the
	// state ([sync values, sync encodings, input values, input encodings, custom values]) and the tick those last changed.
	void add_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, const Array &state_encodings,
			const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side, int64_t side_changed_at,
			const Variant &position = Variant(), int64_t kind = 0);
	// The persistent way in, for a builder kept from snapshot to snapshot (NetSnapshotSender keeps one): each entity is registered once,
	// and again only when something here changes (its owner, whether it's predicted or replicated, its layout: store handle, encodings,
	// hidden entries), and unregistered when it's gone. Registration order is snapshot order (the session's entity order); registering
	// again keeps an entity's place. root is the entity's root node: its global position is read here for send rates, as
	// NetworkEntity.get_position_or_null reads it. side and side_changed_at as add_entity's; a negative side_changed_at keeps the one it
	// has (unset: the first snapshot it's in, as NetSnapshotSender's extras_changed_at).
	void register_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, bool replicated, const Array &state_encodings,
			const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side, int64_t kind, Object *root);
	// A registered entity's lists beside the state and the tick they last changed, for one whose lists are read every snapshot
	// (sync properties, custom state, inputs of a predicted entity).
	void set_side(int64_t entity_id, const Array &side, int64_t side_changed_at);
	void unregister_entity(int64_t entity_id);
	bool is_registered(int64_t entity_id) const;
	int64_t get_registered_count() const;
	// Starts a snapshot as begin does, with this snapshot's entities taken from the registry: each one replicated whose store holds a
	// row for this tick (as NetworkSession._is_in_snapshot asks), in registration order.
	void begin_registered(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age,
			bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits);
	// Send rates by distance (NetworkSession's Send rates group): within near every snapshot, growing to slowest snapshots apart at far.
	// snapshot_ticks: ticks between snapshots. Off (every entity every snapshot) until set, or with slowest 1.
	void set_send_rates(double near, double far, int64_t slowest, int64_t snapshot_ticks);
	// Deltas against an unacknowledged full send (NetworkSession.unacked_full_baseline_ticks): for up to this many ticks after an
	// entity went to a client in full, with no acknowledged baseline. Off (0) until set.
	void set_unacked_full_ticks(int64_t ticks);
	// An entity new to a client as its changes from a like entity's acknowledged state (NetworkSession.deltas_from_like_entities).
	// Off until set.
	void set_like_entity_deltas(bool enabled);
	// One client's snapshot: as NetSnapshotSender._build_for_peer_gd. known, baselines, simulates, view_since and left_out_before are
	// the client's records (entity id -> ...); simulates and view_since are updated in place. Encodings are shared between the clients of
	// this snapshot. Returns {packets, part_ids, left_out, skipped_unchanged, entity_bytes}.
	// viewer (a Vector3, or nil), has_view and view_yaw: where the client sees from, for send rates; last_sent (entity id -> the tick it
	// last went to this client) is read and updated in place, and so is full_sent (entity id -> the tick it last went in full).
	// Returns {packets, part_ids, left_out, skipped_unchanged, not_due, entity_bytes}.
	Dictionary build_for_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, Dictionary simulates, Dictionary view_since,
			const Dictionary &left_out_before, int64_t budget, const PackedByteArray &header, const Variant &viewer = Variant(),
			bool has_view = false, double view_yaw = 0.0, Dictionary last_sent = Dictionary(), Dictionary full_sent = Dictionary());
	// How many snapshots apart an entity at position goes to a client seeing from viewer: NetSnapshotSender.send_interval's twin.
	int64_t send_interval(const Variant &position, const Variant &viewer, bool has_view, double view_yaw) const;
	// How many encodings this snapshot has made, for diagnostics.
	int64_t get_encoding_count() const;

protected:
	static void _bind_methods();

private:
	struct EntityInfo {
		int64_t id = 0;
		int64_t handle = -1;
		int64_t owner = 0;
		bool predicted = false;
		Array encodings;
		PackedInt32Array hidden_simulating;
		PackedInt32Array hidden_drawing;
		Array side;
		int64_t side_changed_at = 0;
		Variant position;
		int64_t kind = 0;
	};
	// For an entity a client has no baseline of: the index of a like entity whose state it acknowledged, and that tick, or -1.
	// NetSnapshotSender.like_entity_baseline's twin.
	int64_t like_entity_baseline(size_t index, int64_t peer, const Dictionary &known, const Dictionary &baselines,
			const Dictionary &view_since, bool simulates_it, int64_t &baseline_out) const;
	struct Encoded {
		PackedByteArray bytes;
		bool unchanged = false;
	};
	struct Registered {
		EntityInfo info;
		bool replicated = true;
		uint64_t root_id = 0; // the root node's ObjectID; 0 for none
	};

	std::vector<Registered> m_registry;
	std::unordered_map<int64_t, size_t> m_registry_index; // entity id -> its place in m_registry

	Ref<NetCodec> m_codec;
	Object *m_store = nullptr;
	const class StateStore *m_rows = nullptr; // m_store as the C++ StateStore, or null
	int64_t m_tick = 0;
	bool m_delta_enabled = true;
	int64_t m_max_baseline_age = 48;
	bool m_skip_unchanged = true;
	int64_t m_refresh_ticks = 24;
	int64_t m_part_bytes = 1100;
	int64_t m_max_parts = 255;
	int64_t m_delta_id_bit = 0;
	int64_t m_mask_bits = 32;
	double m_near = 0.0;
	double m_far = 0.0;
	int64_t m_slowest = 1;
	int64_t m_snapshot_ticks = 1;
	int64_t m_unacked_full_ticks = 0;
	bool m_like_entity_deltas = false;
	std::vector<EntityInfo> m_entities;
	// (entity index, baseline, simulates) packed in one key -> its encoding.
	std::unordered_map<uint64_t, Encoded> m_encoded;
};

} // namespace godot
