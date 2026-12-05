// Written by Claude (claude-opus-5-5), 2026-12-03. History: native/CHANGELOG.md.
// NetSnapshotBuilder: builds each client's snapshot packets on the server in one call per client, reading entity state in place from
// the C++ StateStore. The twin of NetSnapshotSender._build_for_peer_gd in GDScript, which gives the same packets
// (tests/net_session_selftest compares them).
//
// Two ways to use it. Kept (what the server does): NetSnapshotSender keeps one for the session, with every entity registered once and
// every client's snapshot records held here (baselines, what went when, which parts of which snapshot held what), told of changes as they
// happen (introductions, culls, acknowledgements) rather than handed them each snapshot. Made for one snapshot (what tests do with cases
// made by hand): begin, add_entity for each entity, and build_for_peer with the client's records as Dictionaries.
//
// Why this exists: the per-client loop in GDScript (baselines, encodings, ordering, cutting into parts, packets) was most of a snapshot
// send once encoding itself had moved to C++ (netcode changelog, 2026-12-03); it grows with every client.
#pragma once

#include "job_scheduler.h"
#include "net_codec.h"
#include "state_store.h"

#include <godot_cpp/classes/e_net_packet_peer.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>

#include <array>
#include <atomic>
#include <climits>
#include <deque>
#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace godot {

class StateStore;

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

	// --- Kept: entities -------------------------------------------------------------------------------------------------------
	// Each entity is registered once, and again only when something here changes (its owner, whether it's predicted, replicated or
	// always relevant, its layout: store handle, encodings, hidden entries), and unregistered when it's gone. Registration order is
	// snapshot order (the session's entity order); registering again keeps an entity's place. root is the entity's root node: its global
	// position is read here for send rates and relevancy, as NetworkEntity.get_position_or_null reads it. side as add_entity's; its
	// changed tick is set by the first snapshot it's in (as NetSnapshotSender's extras_changed_at) and by set_side.
	void register_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, bool replicated, const Array &state_encodings,
			const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side, int64_t kind, Object *root,
			bool always_relevant = false);
	// A registered entity's lists beside the state and the tick they last changed (negative: keep the one it has), for one whose lists
	// are read every snapshot (sync properties, custom state, inputs of a predicted entity).
	void set_side(int64_t entity_id, const Array &side, int64_t side_changed_at);
	// Gone: unregistered, and forgotten in every client's records (as NetworkSession._forget_entity).
	void unregister_entity(int64_t entity_id);
	bool is_registered(int64_t entity_id) const;
	// The slot of a registered entity's records in every client's flat records, or -1: for tests and diagnostics (a freed slot is
	// given to the next entity registered).
	int64_t get_entity_slot(int64_t entity_id) const;
	int64_t get_registered_count() const;
	// Starts a snapshot as begin does, with this snapshot's entities taken from the registry: each one replicated whose store holds a
	// row for this tick (as NetworkSession._is_in_snapshot asks), in registration order.
	void begin_registered(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age,
			bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits);

	// --- Kept: clients' records -----------------------------------------------------------------------------------------------
	// A client's snapshot records live here: which entities it was told of (a copy of NetworkSession's PeerRecord.known, told of each
	// change), its acknowledged baselines, which of them it simulates, when its view of each began, what the last snapshot left out, when
	// each last went to it and last went in full, and which entities went in each part of its recent snapshots. A client's records are
	// made when first needed and dropped by remove_peer.
	void remove_peer(int64_t peer);
	bool has_peer(int64_t peer) const;
	// Replaces a client's records with these (entity id -> ...), as PeerRecord holds them: when the kept builder is made mid-session.
	void load_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, const Dictionary &simulates, const Dictionary &view_since,
			const Dictionary &left_out, const Dictionary &last_sent, const Dictionary &full_sent);
	// The client was told of this entity (NetRelevancy.introduce).
	void peer_know(int64_t peer, int64_t entity_id);
	// The entity was removed from the client's machine (NetRelevancy._cull_for): forgotten, with its view beginning again at tick.
	void peer_cull(int64_t peer, int64_t entity_id, int64_t tick);
	// The client read these parts of that tick's snapshot (one ACK entry, read and checked by NetSnapshotSender.on_ack): each entity in
	// a read part, still known, takes that tick as its baseline if newer. Unknown ticks, or a part count that doesn't match, do nothing.
	void peer_ack(int64_t peer, int64_t tick, int64_t part_count, const PackedByteArray &read_bits);
	// One client's snapshot from its records here, which it updates: as build_for_peer, with the client's own records. use_full_sent off
	// (a client that hasn't acknowledged a snapshot yet): no deltas against unacknowledged fulls, and fulls aren't noted. Returns
	// {packets, skipped_unchanged, not_due, left_out (a count), entity_bytes}.
	Dictionary build_for_kept_peer(int64_t peer, int64_t budget, const PackedByteArray &header, const Variant &viewer, bool has_view,
			double view_yaw, bool use_full_sent);
	// --- Kept: building on worker threads ------------------------------------------------------------------------------------
	// The JobScheduler the clients' builds run on (TickJobs.get_scheduler()); without one, or with no workers, they run on the calling
	// thread in finish_kept_builds.
	void set_scheduler(const Ref<JobScheduler> &scheduler);
	// Starts every requested client's build of this snapshot (after begin_registered), one job per client: each request is
	// [peer, budget, header, viewer, has_view, view_yaw, use_full_sent], as build_for_kept_peer takes them. Until finish_kept_builds
	// returns, the builds read this snapshot's entities, the clients' records and the store's rows of this tick and older, so:
	// whatever would change the builder meanwhile (an ACK, a client gone, an entity registered or gone, an introduction, a cull) is
	// queued and done after, in order; and the store holds back anything that moves or frees its memory (StateStore::readers_lock).
	// The main thread may meanwhile simulate the next tick (NetworkSession's WORKERS_OVERLAPPED).
	void start_kept_builds(const Array &requests);
	bool is_building() const;
	// Waits for the builds (running what's left here), then does what was queued. Returns each request's result, in order, as
	// build_for_kept_peer returns it; a client removed meanwhile gets an empty Dictionary.
	Array finish_kept_builds();
	// --- Kept: sending straight to ENet ------------------------------------------------------------------------------------------
	// A client's ENet connection, for send_kept_builds (NetworkSession links a client when it's welcomed, if the session runs on ENet,
	// and unlinks it when it goes or starts being dropped).
	void link_peer(int64_t peer, const Ref<ENetPacketPeer> &enet_peer);
	void unlink_peer(int64_t peer);
	bool is_linked(int64_t peer) const;
	// finish_kept_builds, then each linked client's parts handed to ENet here, as SceneMultiplayer.send_bytes would put them on the wire
	// (its raw-bytes command byte, then the part; ENet channel 1, unsequenced and unreliable-fragment, as ENetMultiplayerPeer sends
	// TRANSFER_MODE_UNRELIABLE), without send_bytes's flush after every packet: the caller flushes the host once. Returns [totals, unsent]:
	// totals [skipped unchanged, not due, left out for room, snapshots sent, entity bytes, parts, part bytes, largest part] over the
	// clients sent to; unsent, [peer, result] for each client built but not linked, for the caller to send. A client removed meanwhile
	// is in neither.
	Array send_kept_builds();
	// On: each client's parts are packed by the game's own compression (net_pack.h) in its build job, and send_kept_builds sends them
	// packed (NetPackets.Type.PACKED) where that's smaller. Off by default.
	void set_pack_parts(bool on);
	// The last send_kept_builds's time, in microseconds: [waiting for the builds (running what's left here), handing the parts to ENet].
	PackedInt64Array get_last_send_timing() const;

	// A client's records as Dictionaries (and sent_parts: tick -> an Array of each part's PackedInt32Array of ids), for tests and diagnostics.
	Dictionary get_peer_records(int64_t peer) const;
	// The entities a client is told of this tick, in order (NetRelevancy._introduction_order's twin): every waiting id in id order when
	// they fit limit (or limit is 0 or less); else its own first, then the nearest to focus (weighted by facing when has_view: in front as
	// it is, to the side twice as far, behind three times), ties by id, the first limit of them. An unregistered id ranks as gone
	// (not its own, distance 0), so it comes up and is dropped. Positions are the relevancy pass's, read once a tick.
	PackedInt64Array introduction_order(int64_t peer, const PackedInt64Array &waiting, const Variant &focus, bool has_view, double view_yaw,
			int64_t limit, int64_t tick) const;
	// Several clients' relevancy passes at once, on the job workers (as relevancy_changes, positions read here first). Each request is
	// [peer, known, waiting, viewer, distance, leave_margin, waiting_for_view]; returns each one's [enter, unwait, cull] in order. The
	// requests' Dictionaries are only read, and must not change until it returns (it waits for the jobs).
	Array relevancy_changes_batch(const Array &requests, int64_t tick) const;
	// One client's relevancy pass, NetRelevancy.update_peer's decisions for every registered entity: relevant if it's the client's own
	// or always relevant, or distance is 0 or less, or there's no viewer (unless waiting_for_view), or it has no position, or it's within
	// distance of viewer (with leave_margin more for one already known or waiting). known and waiting are the client's (entity id -> true).
	// Returns [newly relevant (to wait), no longer relevant but waiting (to stop waiting), no longer relevant and known (to cull)], ids in
	// registration order. tick: entities' positions are read once for every pass with the same tick (-1: read afresh).
	Array relevancy_changes(int64_t peer, const Dictionary &known, const Dictionary &waiting, const Variant &viewer, double distance,
			double leave_margin, bool waiting_for_view, int64_t tick = -1) const;

	// --- Settings ------------------------------------------------------------------------------------------------------------
	// Send rates by distance (NetworkSession's Send rates group): within near every snapshot, growing to slowest snapshots apart at far.
	// snapshot_ticks: ticks between snapshots. Off (every entity every snapshot) until set, or with slowest 1.
	void set_send_rates(double near, double far, int64_t slowest, int64_t snapshot_ticks);
	// Deltas against an unacknowledged full send (NetworkSession.unacked_full_baseline_ticks): for up to this many ticks after an
	// entity went to a client in full, with no acknowledged baseline. Off (0) until set.
	void set_unacked_full_ticks(int64_t ticks);
	// An entity new to a client as its changes from a like entity's acknowledged state (NetworkSession.deltas_from_like_entities).
	// Off until set.
	void set_like_entity_deltas(bool enabled);

	// One client's snapshot, with its records given as Dictionaries (entity id -> ...): as NetSnapshotSender._build_for_peer_gd. simulates,
	// view_since, last_sent and full_sent are updated in place. viewer (a Vector3, or nil), has_view and view_yaw: where the client sees
	// from, for send rates. Encodings are shared between the clients of this snapshot.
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
		int64_t last_change = StateStore::NEVER_UNCHANGED; // its store row's last_change_tick when the snapshot began
		size_t slot = 0; // its place in each client's flat records (Registered.slot; with add_entity, its place in the snapshot)
	};
	struct Encoded {
		std::vector<uint8_t> bytes; // plain bytes, not a PackedByteArray: made on the workers, where Godot's allocations don't scale
		bool unchanged = false;
	};
	struct Registered {
		EntityInfo info;
		bool replicated = true;
		bool always_relevant = false;
		uint64_t root_id = 0; // the root node's ObjectID; 0 for none
	};
	static constexpr int64_t NONE = INT64_MIN; // a tick not recorded (last_sent, full_sent)
	// One client's record of one entity. Records are flat arrays indexed by the entity's slot, so a build reads them without hashing
	// (a build costs ~2 µs an entity with hash maps keyed by id). A slot is reused by a later entity: id says whose record it is, and
	// one whose id isn't the entity's counts as empty and is reset on first use.
	struct Slot {
		int64_t id = -1;
		bool known = false;
		bool left_out = false; // the last snapshot had no room for it
		int8_t simulates = -1; // whether it simulates it, as last built; -1 never built
		int64_t baseline = -1; // the newest snapshot holding it the client acknowledged; -1 none
		int64_t view_since = -1; // its baselines from before this don't count (culled, or who simulates it changed); -1 none
		int64_t last_sent = NONE;
		int64_t full_sent = NONE;
	};
	// One client's snapshot records (see the kept clients' records above).
	struct PeerState {
		std::vector<Slot> slots; // by entity slot, as long as the builder's slot capacity
		std::unordered_map<int64_t, Slot> unslotted; // records of ids with no slot: not registered yet (load_peer), or gone (last_sent)
		std::vector<size_t> left_out_slots; // the slots flagged left_out, cleared at the next keep_built
		std::map<int64_t, std::vector<std::vector<int32_t>>> sent_parts; // tick -> each part's entity ids
		// This entity's record, or null when the slot holds another's (or none).
		Slot *find(size_t slot, int64_t id) {
			return slot < slots.size() && slots[slot].id == id ? &slots[slot] : nullptr;
		}
		const Slot *find(size_t slot, int64_t id) const {
			return slot < slots.size() && slots[slot].id == id ? &slots[slot] : nullptr;
		}
		// This entity's record, made empty first when the slot held another's.
		Slot &at(size_t slot, int64_t id) {
			Slot &record = slots[slot];
			if (record.id != id) {
				record = Slot();
				record.id = id;
			}
			return record;
		}
	};
	// What one client's snapshot came to.
	struct Built {
		std::vector<std::vector<uint8_t>> packets; // each part's bytes; Godot arrays are made from them on the main thread (packets_of)
		std::vector<std::vector<int32_t>> part_ids;
		std::unordered_set<int64_t> left_out;
		std::vector<int32_t> left_out_order; // left_out in the order they were left out, for the Dictionary form
		std::vector<std::pair<size_t, int64_t>> left_out_slots; // left_out as (slot, id), for keep_built
		std::vector<std::vector<uint8_t>> packed; // each packet packed (net_pack.h), when packing is on; empty where it didn't shrink
		int64_t skipped = 0;
		int64_t not_due = 0;
		int64_t entity_bytes = 0;
	};

	// What a client's snapshot does with one entity, decided in the entity pass.
	enum Action : uint8_t { SKIP_UNKNOWN = 0, SKIP_NOT_DUE = 1, SKIP_STORE_UNCHANGED = 2, ENCODE = 3 };
	struct Decision {
		Action action = SKIP_UNKNOWN;
		bool simulates = false;
		bool unacked = false; // its baseline is a full the client hasn't acknowledged
		int64_t baseline = -1;
		const Encoded *encoded = nullptr; // the shared encoding against baseline (in full when -1)
	};
	struct Request;
	// A snapshot is built in two passes (the one build, as it was, split so the encodings are shared without locks):
	//   - the entity pass, one entity for every client: its records read and noted (simulates, view_since), what each client does
	//     with it decided, and each distinct (baseline, simulates) encoded once. An entity's job writes only its own slot of each
	//     client's records and its own decisions, so entities run at once on the workers.
	//   - the client pass, one client's snapshot: like-entity deltas (encoded for it alone), the shared encodings it was given, the parts
	//     and the packets. A client's job touches only its own records, so clients run at once.
	void decide_entity(NetCodec *codec, size_t index, Request *requests, size_t count);
	void assemble(NetCodec *codec, Request &request);
	// Both passes here, for these requests (no workers; one client: build_for_kept_peer, build_for_peer).
	void build_here(Request *requests, size_t count);
	// After a build: its records' left_out and sent parts (the build's own client's only).
	void keep_built(PeerState &records, const Built &built);
	static Dictionary result_of(const Built &built);
	// A codec for one thread's builds, from the pool (made on the main thread as needed), and back.
	NetCodec *take_codec();
	void give_codec(NetCodec *codec);
	// While builds run: queues what would change the builder, for finish_kept_builds. True if it was queued.
	bool defer(std::function<void()> change);
	struct Request {
		int64_t peer = 0;
		int64_t budget = 0;
		PackedByteArray header;
		Variant viewer;
		bool has_view = false;
		double view_yaw = 0.0;
		bool use_full_sent = false;
		PeerState *records = nullptr;
		Built built;
		std::vector<Decision> decisions; // by entity, from the entity pass
		bool removed = false; // the client went while it was being built: its result is dropped
	};
	// For an entity a client has no baseline of: the index of a like entity whose state it acknowledged, and that tick, or -1.
	// NetSnapshotSender.like_entity_baseline's twin.
	int64_t like_entity_baseline(size_t index, int64_t peer, const PeerState &records, bool simulates_it, int64_t &baseline_out) const;
	static Variant root_position(uint64_t root_id);
	PeerState &peer_state(int64_t peer);
	// The record an id has with this client: in its slot when it's registered, else unslotted. Null when there's none (find).
	Slot *record_of(PeerState &records, int64_t id, bool make);
	// Slots: given at registration (freed ones first), and every client's flat records kept as long as the capacity.
	size_t take_slot();
	void grow_slots(size_t needed);

	Ref<NetCodec> m_codec;
	Object *m_store = nullptr;
	const StateStore *m_rows = nullptr; // m_store as the C++ StateStore, or null
	int64_t m_tick = 0;
	bool m_delta_enabled = true;
	int64_t m_max_baseline_age = 48;
	bool m_skip_unchanged = true;
	int64_t m_refresh_ticks = 24;
	int64_t m_part_bytes = 1100;
	int64_t m_max_parts = 255;
	int64_t m_delta_id_bit = 0;
	int64_t m_mask_bits = 30;
	double m_near = 0.0;
	double m_far = 0.0;
	int64_t m_slowest = 1;
	int64_t m_snapshot_ticks = 1;
	int64_t m_unacked_full_ticks = 0;
	bool m_like_entity_deltas = false;
	std::vector<EntityInfo> m_entities;
	// Each snapshot entity's shared encodings, (baseline + 1) << 1 | simulates -> its bytes: filled by its own entity job, read by the
	// clients' jobs after, so no locks. A deque, so a client's pointer to one stays good as more are added (one client at a time).
	std::vector<std::deque<std::pair<int64_t, Encoded>>> m_encodings;
	std::vector<Registered> m_registry;
	std::vector<size_t> m_free_slots;
	size_t m_slot_count = 0; // slots given out so far (freed ones included)
	size_t m_slot_capacity = 0; // every client's records are this long
	std::unordered_map<int64_t, size_t> m_registry_index; // entity id -> its place in m_registry
	std::unordered_map<int64_t, PeerState> m_peers;
	Ref<JobScheduler> m_scheduler;
	std::unordered_map<int64_t, Ref<ENetPacketPeer>> m_links; // client -> its ENet connection (send_kept_builds); main thread only
	bool m_pack_parts = false;
	static void pack_built(Built &built); // Built.packed from its packets: in the build job, so on a worker
	static Array packets_of(const Built &built); // the parts as PackedByteArrays, for GDScript
	int64_t m_last_wait_usec = 0;
	int64_t m_last_handoff_usec = 0;
	void collect_builds(); // finish_kept_builds's waiting, without the results
	void run_deferred();
	int m_job_kind = -1; // the client pass
	int m_entity_job_kind = -1; // the entity pass
	int64_t m_job = 0; // the builds' first run on the scheduler; 0 for none
	std::atomic<int64_t> m_client_job{ 0 }; // the client pass's run, started by the entity pass's last batch; 0 until then
	std::atomic<int64_t> m_entities_done{ 0 }; // entity pass items done, so its last batch starts the client pass
	bool m_building = false;
	std::vector<Request> m_requests;
	std::vector<std::function<void()>> m_deferred; // what came in while building, done in order after
	std::mutex m_codec_lock;
	std::vector<Ref<NetCodec>> m_codecs; // the pool's codecs, kept alive here
	std::vector<NetCodec *> m_free_codecs;
	// Every registered entity's position, read once a tick for all the clients' relevancy passes in it (many a tick with many
	// clients); read again when the tick or the registry changes.
	void refresh_positions(int64_t tick) const; // m_relevancy_positions for this tick, read once
	// One relevancy pass into plain lists (relevancy_changes's decisions), safe on a worker once refresh_positions ran for the tick.
	void relevancy_pass(int64_t peer, const Dictionary &known, const Dictionary &waiting, const Variant &viewer, double distance,
			double leave_margin, bool waiting_for_view, std::vector<int64_t> &enter, std::vector<int64_t> &unwait,
			std::vector<int64_t> &cull) const;
	int m_relevancy_job_kind = -1;
	mutable std::vector<Variant> m_relevancy_positions;
	mutable int64_t m_relevancy_tick = -1;
	mutable uint64_t m_relevancy_version = ~uint64_t(0);
	uint64_t m_registry_version = 0; // goes up on every register and unregister
};

} // namespace godot
