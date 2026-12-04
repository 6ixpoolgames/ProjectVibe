// Written by Claude (claude-opus-5-5), 2026-12-03. History: native/CHANGELOG.md.
#include "net_snapshot_builder.h"
#include "net_pack.h"

#include "state_store.h"

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>

#include <cmath>
#include <limits>
#include <cstring>
#include <algorithm>
#include <deque>

namespace godot {

namespace {

template <typename Map>
int64_t value_or(const Map &map, int64_t key, int64_t fallback) {
	const auto found = map.find(key);
	return found == map.end() ? fallback : int64_t(found->second);
}

} // namespace

void NetSnapshotBuilder::begin(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age,
		bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits) {
	if (m_building) {
		WARN_PRINT("NetSnapshotBuilder.begin: the last snapshot's builds were never collected; their results are dropped");
		finish_kept_builds();
	}
	m_codec = codec;
	m_store = store;
	m_rows = Object::cast_to<StateStore>(store);
	m_tick = tick;
	m_delta_enabled = delta_enabled;
	m_max_baseline_age = max_baseline_age;
	m_skip_unchanged = skip_unchanged;
	m_refresh_ticks = unchanged_refresh_ticks;
	m_part_bytes = part_bytes;
	m_max_parts = max_parts;
	m_delta_id_bit = delta_id_bit;
	m_mask_bits = mask_bits;
	m_entities.clear();
	m_encodings.clear();
	m_slowest = 1; // send rates off until set_send_rates
	m_unacked_full_ticks = 0; // and deltas against unacknowledged fulls until set_unacked_full_ticks
	m_like_entity_deltas = false; // and deltas from like entities until set_like_entity_deltas
}

void NetSnapshotBuilder::set_like_entity_deltas(bool enabled) {
	m_like_entity_deltas = enabled;
}

int64_t NetSnapshotBuilder::like_entity_baseline(size_t index, int64_t peer, const PeerState &records, bool simulates_it,
		int64_t &baseline_out) const {
	const EntityInfo &entity = m_entities[index];
	if (!m_like_entity_deltas || !m_delta_enabled || entity.kind == 0) {
		return -1;
	}
	int64_t best = -1;
	int64_t best_tick = -1;
	for (size_t j = 0; j < m_entities.size(); ++j) {
		const EntityInfo &other = m_entities[j];
		if (other.kind != entity.kind || other.id == entity.id) {
			continue;
		}
		const Slot *record = records.find(other.slot, other.id);
		if (record == nullptr || !record->known) {
			continue;
		}
		if ((other.predicted || other.owner == peer) != simulates_it) {
			continue;
		}
		const int64_t at = record->baseline;
		if (at < 0 || at >= m_tick || m_tick - at > m_max_baseline_age || at < record->view_since) {
			continue;
		}
		if (at > best_tick) {
			best = int64_t(j);
			best_tick = at;
		}
	}
	baseline_out = best_tick;
	return best;
}

void NetSnapshotBuilder::set_unacked_full_ticks(int64_t ticks) {
	m_unacked_full_ticks = ticks;
}

void NetSnapshotBuilder::set_send_rates(double near, double far, int64_t slowest, int64_t snapshot_ticks) {
	m_near = near;
	m_far = far;
	m_slowest = slowest;
	m_snapshot_ticks = std::max<int64_t>(snapshot_ticks, 1);
}

int64_t NetSnapshotBuilder::send_interval(const Variant &position, const Variant &viewer, bool has_view, double view_yaw) const {
	if (m_slowest <= 1 || position.get_type() != Variant::VECTOR3 || viewer.get_type() != Variant::VECTOR3) {
		return 1;
	}
	// In doubles from the vectors' parts, as GDScript works it out (its floats are doubles), so the twins agree to the bit.
	const Vector3 at = position;
	const Vector3 from = viewer;
	const double dx = double(at.x) - double(from.x);
	const double dy = double(at.y) - double(from.y);
	const double dz = double(at.z) - double(from.z);
	double distance = std::sqrt(dx * dx + dy * dy + dz * dz);
	if (has_view) {
		const double flat = std::sqrt(dx * dx + dz * dz);
		const double dot = flat > 0.01 ? (dx * -std::sin(view_yaw) + dz * -std::cos(view_yaw)) / flat : 1.0;
		distance *= 2.0 - dot;
	}
	double t = 0.0;
	if (m_far > m_near) {
		t = std::clamp((distance - m_near) / (m_far - m_near), 0.0, 1.0);
	} else if (distance > m_near) {
		t = 1.0;
	}
	return 1 + int64_t(std::floor(t * double(m_slowest - 1) + 0.5));
}

void NetSnapshotBuilder::add_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, const Array &state_encodings,
		const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side, int64_t side_changed_at,
		const Variant &position, int64_t kind) {
	EntityInfo info;
	info.id = entity_id;
	info.handle = handle;
	info.owner = owner_peer;
	info.predicted = predicted;
	info.encodings = state_encodings;
	info.hidden_simulating = hidden_simulating;
	info.hidden_drawing = hidden_drawing;
	info.side = side;
	info.side_changed_at = side_changed_at;
	info.position = position;
	info.kind = kind;
	info.last_change = m_rows ? m_rows->last_change_tick(handle) : StateStore::NEVER_UNCHANGED;
	info.slot = m_entities.size(); // build_for_peer's records are by place in the snapshot
	m_entities.push_back(info);
}

// --- Kept: entities -------------------------------------------------------------------------------------------------------

void NetSnapshotBuilder::register_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, bool replicated,
		const Array &state_encodings, const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side,
		int64_t kind, Object *root, bool always_relevant) {
	const uint64_t root_id = root ? uint64_t(root->get_instance_id()) : 0; // by id: the node may be gone by the time a queued one runs
	if (defer([=]() { register_entity(entity_id, handle, owner_peer, predicted, replicated, state_encodings, hidden_simulating, hidden_drawing, side,
				kind, root_id ? ObjectDB::get_instance(root_id) : nullptr, always_relevant); })) {
		return;
	}
	auto found = m_registry_index.find(entity_id);
	if (found == m_registry_index.end()) {
		found = m_registry_index.emplace(entity_id, m_registry.size()).first;
		m_registry.emplace_back();
		m_registry.back().info.side_changed_at = -1; // set by the first snapshot it's in
		const size_t slot = take_slot();
		m_registry.back().info.slot = slot;
		// What clients had of it before it had a slot (load_peer, a client told of it first) moves into the slot.
		for (auto &peer : m_peers) {
			PeerState &records = peer.second;
			Slot &record = records.slots[slot];
			record = Slot();
			const auto kept = records.unslotted.find(entity_id);
			if (kept != records.unslotted.end()) {
				record = kept->second;
				records.unslotted.erase(kept);
				if (record.left_out) {
					records.left_out_slots.push_back(slot);
				}
			}
			record.id = entity_id;
		}
	}
	m_registry_version++;
	Registered &entry = m_registry[found->second];
	entry.info.id = entity_id;
	entry.info.handle = handle;
	entry.info.owner = owner_peer;
	entry.info.predicted = predicted;
	entry.info.encodings = state_encodings;
	entry.info.hidden_simulating = hidden_simulating;
	entry.info.hidden_drawing = hidden_drawing;
	entry.info.side = side;
	entry.info.kind = kind;
	entry.replicated = replicated;
	entry.always_relevant = always_relevant;
	entry.root_id = root ? root->get_instance_id() : 0;
}

void NetSnapshotBuilder::set_side(int64_t entity_id, const Array &side, int64_t side_changed_at) {
	if (defer([=]() { set_side(entity_id, side, side_changed_at); })) {
		return;
	}
	const auto found = m_registry_index.find(entity_id);
	if (found == m_registry_index.end()) {
		return;
	}
	Registered &entry = m_registry[found->second];
	entry.info.side = side;
	if (side_changed_at >= 0) {
		entry.info.side_changed_at = side_changed_at;
	}
}

void NetSnapshotBuilder::unregister_entity(int64_t entity_id) {
	if (defer([=]() { unregister_entity(entity_id); })) {
		return;
	}
	const auto found = m_registry_index.find(entity_id);
	const size_t slot = found != m_registry_index.end() ? m_registry[found->second].info.slot : SIZE_MAX;
	// Every client forgets it, as NetworkSession._forget_entity does with their PeerRecords: known, baselines, simulates, view_since and
	// full_sent go; last_sent stays (the GDScript records keep it too), unslotted now that the slot is freed. Its left_out goes at the
	// next build anyway (a build replaces them all).
	for (auto &peer : m_peers) {
		PeerState &records = peer.second;
		Slot kept;
		bool had = false;
		if (Slot *record = slot != SIZE_MAX ? records.find(slot, entity_id) : nullptr) {
			kept = *record;
			had = true;
			*record = Slot();
		}
		const auto loose = records.unslotted.find(entity_id);
		if (loose != records.unslotted.end()) {
			kept = loose->second;
			had = true;
			records.unslotted.erase(loose);
		}
		if (had && kept.last_sent != NONE) {
			Slot &left = records.unslotted[entity_id];
			left.id = entity_id;
			left.last_sent = kept.last_sent;
		}
	}
	if (found == m_registry_index.end()) {
		return;
	}
	m_free_slots.push_back(slot);
	// Erased in place, so the others keep their order (rare: a despawn); the index is rebuilt for the ones after it.
	m_registry_version++;
	const size_t at = found->second;
	m_registry.erase(m_registry.begin() + int64_t(at));
	m_registry_index.erase(found);
	for (size_t i = at; i < m_registry.size(); ++i) {
		m_registry_index[m_registry[i].info.id] = i;
	}
}

size_t NetSnapshotBuilder::take_slot() {
	size_t slot;
	if (!m_free_slots.empty()) {
		slot = m_free_slots.back();
		m_free_slots.pop_back();
	} else {
		slot = m_slot_count++;
	}
	grow_slots(slot + 1);
	return slot;
}

void NetSnapshotBuilder::grow_slots(size_t needed) {
	if (needed <= m_slot_capacity) {
		return;
	}
	m_slot_capacity = std::max<size_t>(std::max<size_t>(needed, 64), m_slot_capacity * 2); // with the registry, not per client per tick
	for (auto &peer : m_peers) {
		peer.second.slots.resize(m_slot_capacity);
	}
}

NetSnapshotBuilder::Slot *NetSnapshotBuilder::record_of(PeerState &records, int64_t id, bool make) {
	const auto found = m_registry_index.find(id);
	if (found != m_registry_index.end()) {
		const size_t slot = m_registry[found->second].info.slot;
		return make ? &records.at(slot, id) : records.find(slot, id);
	}
	const auto loose = records.unslotted.find(id);
	if (loose != records.unslotted.end()) {
		return &loose->second;
	}
	if (!make) {
		return nullptr;
	}
	Slot &record = records.unslotted[id];
	record.id = id;
	return &record;
}

bool NetSnapshotBuilder::is_registered(int64_t entity_id) const {
	return m_registry_index.count(entity_id) > 0;
}

int64_t NetSnapshotBuilder::get_entity_slot(int64_t entity_id) const {
	const auto found = m_registry_index.find(entity_id);
	return found != m_registry_index.end() ? int64_t(m_registry[found->second].info.slot) : -1;
}

int64_t NetSnapshotBuilder::get_registered_count() const {
	return int64_t(m_registry.size());
}

Variant NetSnapshotBuilder::root_position(uint64_t root_id) {
	// Where it is now, as NetworkEntity.get_position_or_null reads it: a 3D root's global position (a 2D one's isn't a Vector3, and send
	// rates and relevancy treat both alike: every snapshot, and relevant).
	if (root_id != 0) {
		const Node3D *root = Object::cast_to<Node3D>(ObjectDB::get_instance(root_id));
		if (root) {
			return root->get_global_position();
		}
	}
	return Variant();
}

void NetSnapshotBuilder::begin_registered(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled,
		int64_t max_baseline_age, bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts,
		int64_t delta_id_bit, int64_t mask_bits) {
	begin(codec, store, tick, delta_enabled, max_baseline_age, skip_unchanged, unchanged_refresh_ticks, part_bytes, max_parts, delta_id_bit,
			mask_bits);
	if (m_rows == nullptr) {
		return;
	}
	m_entities.reserve(m_registry.size());
	for (Registered &entry : m_registry) {
		if (!entry.replicated || entry.info.handle < 0 || !m_rows->has_row(entry.info.handle, tick)) {
			continue; // not in this snapshot: a paused entity records nothing (NetworkSession._is_in_snapshot)
		}
		if (entry.info.side_changed_at < 0) {
			entry.info.side_changed_at = tick;
		}
		entry.info.position = root_position(entry.root_id);
		entry.info.last_change = m_rows->last_change_tick(entry.info.handle); // read here: the builds may run while the next tick commits
		m_entities.push_back(entry.info);
	}
}

// --- Kept: clients' records -----------------------------------------------------------------------------------------------

NetSnapshotBuilder::PeerState &NetSnapshotBuilder::peer_state(int64_t peer) {
	const auto found = m_peers.find(peer);
	if (found != m_peers.end()) {
		return found->second;
	}
	PeerState &records = m_peers[peer];
	records.slots.resize(m_slot_capacity);
	// Every slot in use is marked with its entity, so a record found by slot is this entity's (and empty).
	for (const Registered &entry : m_registry) {
		records.slots[entry.info.slot].id = entry.info.id;
	}
	return records;
}

void NetSnapshotBuilder::remove_peer(int64_t peer) {
	m_links.erase(peer); // nothing more goes to it, even a build already running
	if (m_building) { // its build's result is dropped, and its records go once the builds are done
		for (Request &request : m_requests) {
			if (request.peer == peer) {
				request.removed = true;
			}
		}
	}
	if (defer([=]() { remove_peer(peer); })) {
		return;
	}
	m_peers.erase(peer);
}

bool NetSnapshotBuilder::has_peer(int64_t peer) const {
	return m_peers.count(peer) > 0;
}

void NetSnapshotBuilder::load_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, const Dictionary &simulates,
		const Dictionary &view_since, const Dictionary &left_out, const Dictionary &last_sent, const Dictionary &full_sent) {
	if (defer([=]() { load_peer(peer, known, baselines, simulates, view_since, left_out, last_sent, full_sent); })) {
		return;
	}
	m_peers.erase(peer);
	PeerState &records = peer_state(peer);
	const auto each = [](const Dictionary &from, const std::function<void(int64_t, const Variant &)> &apply) {
		const Array keys = from.keys();
		for (int64_t i = 0; i < keys.size(); ++i) {
			apply(int64_t(keys[i]), from[keys[i]]);
		}
	};
	each(known, [&](int64_t id, const Variant &) { record_of(records, id, true)->known = true; });
	each(baselines, [&](int64_t id, const Variant &tick) { record_of(records, id, true)->baseline = int64_t(tick); });
	each(view_since, [&](int64_t id, const Variant &tick) { record_of(records, id, true)->view_since = int64_t(tick); });
	each(last_sent, [&](int64_t id, const Variant &tick) { record_of(records, id, true)->last_sent = int64_t(tick); });
	each(full_sent, [&](int64_t id, const Variant &tick) { record_of(records, id, true)->full_sent = int64_t(tick); });
	each(simulates, [&](int64_t id, const Variant &on) { record_of(records, id, true)->simulates = bool(on) ? 1 : 0; });
	each(left_out, [&](int64_t id, const Variant &) {
		Slot *record = record_of(records, id, true);
		record->left_out = true;
		const auto found = m_registry_index.find(id);
		if (found != m_registry_index.end()) {
			records.left_out_slots.push_back(m_registry[found->second].info.slot);
		}
	});
}

void NetSnapshotBuilder::peer_know(int64_t peer, int64_t entity_id) {
	if (defer([=]() { peer_know(peer, entity_id); })) {
		return;
	}
	record_of(peer_state(peer), entity_id, true)->known = true;
}

void NetSnapshotBuilder::peer_cull(int64_t peer, int64_t entity_id, int64_t tick) {
	if (defer([=]() { peer_cull(peer, entity_id, tick); })) {
		return;
	}
	// As NetRelevancy._cull_for does with the PeerRecord: forgotten, its older baselines the client's dropped ones.
	Slot *record = record_of(peer_state(peer), entity_id, true);
	record->known = false;
	record->baseline = -1;
	record->full_sent = NONE;
	record->simulates = -1;
	record->view_since = tick;
	record->left_out = false;
}

void NetSnapshotBuilder::peer_ack(int64_t peer, int64_t tick, int64_t part_count, const PackedByteArray &read_bits) {
	if (defer([=]() { peer_ack(peer, tick, part_count, read_bits); })) {
		return;
	}
	// As NetSnapshotSender.on_ack does with the PeerRecord, for one entry of the ACK.
	const auto found_peer = m_peers.find(peer);
	if (found_peer == m_peers.end()) {
		return;
	}
	PeerState &records = found_peer->second;
	const auto found = records.sent_parts.find(tick);
	if (found == records.sent_parts.end() || int64_t(found->second.size()) != part_count) {
		return;
	}
	for (int64_t part = 0; part < part_count; ++part) {
		if (part / 8 >= read_bits.size() || (read_bits[part / 8] & (1 << (part % 8))) == 0) {
			continue;
		}
		for (const int32_t entity_id : found->second[size_t(part)]) {
			// An entity culled since that snapshot went is gone from the client, baselines and all: a late ACK mustn't bring it back.
			Slot *record = record_of(records, entity_id, false);
			if (record != nullptr && record->known && record->baseline < tick) {
				record->baseline = tick;
			}
		}
	}
}

Dictionary NetSnapshotBuilder::build_for_kept_peer(int64_t peer, int64_t budget, const PackedByteArray &header, const Variant &viewer,
		bool has_view, double view_yaw, bool use_full_sent) {
	if (m_building) {
		ERR_PRINT("NetSnapshotBuilder.build_for_kept_peer: builds are running; collect them first (finish_kept_builds)");
		return Dictionary();
	}
	Request request;
	request.peer = peer;
	request.budget = budget;
	request.header = header;
	request.viewer = viewer;
	request.has_view = has_view;
	request.view_yaw = view_yaw;
	request.use_full_sent = use_full_sent;
	request.records = &peer_state(peer);
	build_here(&request, 1);
	return result_of(request.built);
}

void NetSnapshotBuilder::keep_built(PeerState &records, const Built &built) {
	for (const size_t slot : records.left_out_slots) {
		if (slot < records.slots.size()) {
			records.slots[slot].left_out = false;
		}
	}
	records.left_out_slots.clear();
	for (const auto &left : built.left_out_slots) {
		records.at(left.first, left.second).left_out = true;
		records.left_out_slots.push_back(left.first);
	}
	// Which entities went in which part, for this client's ACKs; older snapshots than a baseline may use are forgotten.
	records.sent_parts[m_tick] = built.part_ids;
	while (!records.sent_parts.empty() && records.sent_parts.begin()->first < m_tick - m_max_baseline_age) {
		records.sent_parts.erase(records.sent_parts.begin());
	}
}

Dictionary NetSnapshotBuilder::result_of(const Built &built) {
	Dictionary result;
	result["packets"] = packets_of(built);
	result["left_out"] = int64_t(built.left_out.size());
	result["skipped_unchanged"] = built.skipped;
	result["not_due"] = built.not_due;
	result["entity_bytes"] = built.entity_bytes;
	if (!built.packed.empty()) { // packed in the build job: each part's packed bytes, or empty where packing didn't shrink it
		Array packed;
		for (const std::vector<uint8_t> &part : built.packed) {
			PackedByteArray bytes;
			bytes.resize(int64_t(part.size()));
			std::copy(part.begin(), part.end(), bytes.ptrw());
			packed.push_back(bytes);
		}
		result["packed"] = packed;
	}
	return result;
}

// --- Kept: building on worker threads ----------------------------------------------------------------------------------------

void NetSnapshotBuilder::set_scheduler(const Ref<JobScheduler> &scheduler) {
	m_scheduler = scheduler;
	m_job_kind = scheduler.is_valid() ? scheduler->kind("snapshot builds", 100.0) : -1;
	m_entity_job_kind = scheduler.is_valid() ? scheduler->kind("snapshot entity pass", 20.0) : -1;
}

bool NetSnapshotBuilder::is_building() const {
	return m_building;
}

bool NetSnapshotBuilder::defer(std::function<void()> change) {
	if (!m_building) {
		return false;
	}
	m_deferred.push_back(std::move(change));
	return true;
}

NetCodec *NetSnapshotBuilder::take_codec() {
	std::lock_guard<std::mutex> guard(m_codec_lock);
	if (m_free_codecs.empty()) {
		return nullptr; // the pool is made big enough before the builds start (start_kept_builds)
	}
	NetCodec *codec = m_free_codecs.back();
	m_free_codecs.pop_back();
	return codec;
}

void NetSnapshotBuilder::give_codec(NetCodec *codec) {
	std::lock_guard<std::mutex> guard(m_codec_lock);
	m_free_codecs.push_back(codec);
}

void NetSnapshotBuilder::start_kept_builds(const Array &requests) {
	if (m_building) {
		WARN_PRINT("NetSnapshotBuilder.start_kept_builds: the last builds were never collected; their results are dropped");
		finish_kept_builds();
	}
	m_requests.clear();
	m_requests.resize(size_t(requests.size()));
	for (int64_t i = 0; i < requests.size(); ++i) {
		const Array request = requests[i];
		Request &into = m_requests[size_t(i)];
		into.peer = request[0];
		into.budget = request[1];
		into.header = request[2];
		into.viewer = request[3];
		into.has_view = request[4];
		into.view_yaw = request[5];
		into.use_full_sent = request[6];
		into.records = &peer_state(into.peer); // made here, on this thread: no client is added while the builds run
	}
	// A codec for each thread that may build at once (its scratch buffer is its own), made here, on this thread.
	// Planned, not running: the scheduler starts its threads on its first run, which may be this one.
	const int64_t workers = m_scheduler.is_valid() ? m_scheduler->get_planned_worker_count() : 0;
	const int64_t threads = workers + 1;
	while (int64_t(m_codecs.size()) < threads) {
		Ref<NetCodec> codec;
		codec.instantiate();
		m_codecs.push_back(codec);
		m_free_codecs.push_back(codec.ptr());
	}
	for (Request &request : m_requests) {
		request.decisions.assign(m_entities.size(), Decision());
	}
	m_encodings.assign(m_entities.size(), std::deque<std::pair<int64_t, Encoded>>());
	m_building = true;
	m_job = 0;
	m_client_job.store(0);
	m_entities_done.store(0);
	if (workers <= 0 || m_requests.empty()) {
		return; // built in collect_builds, here
	}
	// The client pass: each client's snapshot from the shared encodings, its records kept.
	const auto clients = [this](int32_t begin, int32_t end) {
		// Rows of this tick and older, read while the main thread may commit the next (StateStore::readers_lock).
		std::shared_lock<std::shared_mutex> reading;
		if (m_rows) {
			reading = std::shared_lock<std::shared_mutex>(m_rows->readers_lock());
		}
		NetCodec *codec = take_codec();
		for (int32_t i = begin; i < end; ++i) {
			Request &request = m_requests[size_t(i)];
			assemble(codec, request);
			keep_built(*request.records, request.built);
			if (m_pack_parts) {
				pack_built(request.built);
			}
		}
		give_codec(codec);
	};
	const int32_t entity_count = int32_t(m_entities.size());
	if (entity_count == 0) {
		m_job = m_scheduler->start(m_job_kind, int32_t(m_requests.size()), clients);
		return;
	}
	// The entity pass; its last batch starts the client pass (from whichever thread runs it), so with WORKERS_OVERLAPPED both run
	// while the main thread ticks on. collect_builds waits for one and then the other.
	m_job = m_scheduler->start(m_entity_job_kind, entity_count, [this, clients, entity_count](int32_t begin, int32_t end) {
		{
			std::shared_lock<std::shared_mutex> reading;
			if (m_rows) {
				reading = std::shared_lock<std::shared_mutex>(m_rows->readers_lock());
			}
			NetCodec *codec = take_codec();
			for (int32_t i = begin; i < end; ++i) {
				decide_entity(codec, size_t(i), m_requests.data(), m_requests.size());
			}
			give_codec(codec);
		}
		if (m_entities_done.fetch_add(end - begin) + (end - begin) == entity_count) {
			m_client_job.store(m_scheduler->start(m_job_kind, int32_t(m_requests.size()), clients));
		}
	});
}

void NetSnapshotBuilder::collect_builds() {
	if (m_job != 0) {
		m_scheduler->finish(m_job); // the entity pass (or, with no entities, the client pass)
		m_job = 0;
		const int64_t clients = m_client_job.exchange(0); // started by the entity pass's last batch, before it finished
		if (clients != 0) {
			m_scheduler->finish(clients);
		}
	} else {
		build_here(m_requests.data(), m_requests.size()); // no workers: here
		for (Request &request : m_requests) {
			if (m_pack_parts) {
				pack_built(request.built);
			}
		}
	}
	m_building = false;
}

void NetSnapshotBuilder::build_here(Request *requests, size_t count) {
	for (size_t r = 0; r < count; ++r) {
		requests[r].decisions.assign(m_entities.size(), Decision());
	}
	if (m_encodings.size() != m_entities.size()) { // kept between one-client builds of a snapshot (build_for_kept_peer)
		m_encodings.resize(m_entities.size());
	}
	for (size_t index = 0; index < m_entities.size(); ++index) {
		decide_entity(m_codec.ptr(), index, requests, count);
	}
	for (size_t r = 0; r < count; ++r) {
		assemble(m_codec.ptr(), requests[r]);
		keep_built(*requests[r].records, requests[r].built);
	}
}

void NetSnapshotBuilder::run_deferred() {
	// What came in meanwhile, in the order it came.
	std::vector<std::function<void()>> deferred;
	deferred.swap(m_deferred);
	for (const std::function<void()> &change : deferred) {
		change();
	}
}

Array NetSnapshotBuilder::finish_kept_builds() {
	Array results;
	if (!m_building) {
		return results;
	}
	collect_builds();
	for (const Request &request : m_requests) {
		results.push_back(request.removed ? Dictionary() : result_of(request.built));
	}
	m_requests.clear();
	run_deferred();
	return results;
}

void NetSnapshotBuilder::link_peer(int64_t peer, const Ref<ENetPacketPeer> &enet_peer) {
	if (enet_peer.is_valid()) {
		m_links[peer] = enet_peer;
	} else {
		m_links.erase(peer);
	}
}

void NetSnapshotBuilder::unlink_peer(int64_t peer) {
	m_links.erase(peer);
}

bool NetSnapshotBuilder::is_linked(int64_t peer) const {
	return m_links.count(peer) > 0;
}

Array NetSnapshotBuilder::send_kept_builds() {
	PackedInt64Array totals;
	totals.resize(8);
	totals.fill(0);
	Array unsent;
	// Filled before going in the result: a packed array goes in by value (copy on write), so later writes wouldn't reach it.
	const auto result = [&]() {
		Array out;
		out.push_back(totals);
		out.push_back(unsent);
		return out;
	};
	if (!m_building) {
		return result();
	}
	const uint64_t waiting_from = Time::get_singleton()->get_ticks_usec();
	collect_builds();
	const uint64_t handing_from = Time::get_singleton()->get_ticks_usec();
	m_last_wait_usec = int64_t(handing_from - waiting_from);
	// SceneMultiplayer's NETWORK_COMMAND_RAW: send_bytes puts it before the bytes, and the receiver's SceneMultiplayer strips it.
	constexpr uint8_t RAW_COMMAND = 3;
	constexpr int32_t UNRELIABLE_CHANNEL = 1; // ENetMultiplayerPeer's SYSCH_UNRELIABLE
	const int32_t flags = ENetPacketPeer::FLAG_UNSEQUENCED | ENetPacketPeer::FLAG_UNRELIABLE_FRAGMENT;
	int64_t *t = totals.ptrw();
	PackedByteArray framed;
	for (const Request &request : m_requests) {
		if (request.removed) {
			continue;
		}
		const auto link = m_links.find(request.peer);
		if (link == m_links.end()) {
			Array entry;
			entry.push_back(request.peer);
			entry.push_back(result_of(request.built));
			unsent.push_back(entry);
			continue;
		}
		const Built &built = request.built;
		t[0] += built.skipped;
		t[1] += built.not_due;
		t[2] += int64_t(built.left_out.size());
		t[3] += 1;
		t[4] += built.entity_bytes;
		for (size_t i = 0; i < built.packets.size(); ++i) {
			const std::vector<uint8_t> &part = built.packets[i];
			const bool packed = i < built.packed.size() && !built.packed[i].empty();
			const uint8_t *bytes = packed ? built.packed[i].data() : part.data();
			const int64_t size = packed ? int64_t(built.packed[i].size()) : int64_t(part.size());
			framed.resize(size + 1);
			uint8_t *w = framed.ptrw();
			w[0] = RAW_COMMAND;
			std::memcpy(w + 1, bytes, size_t(size));
			link->second->send(UNRELIABLE_CHANNEL, framed, flags);
			t[5] += 1;
			t[6] += size;
			t[7] = std::max<int64_t>(t[7], size);
		}
	}
	m_last_handoff_usec = int64_t(Time::get_singleton()->get_ticks_usec() - handing_from);
	m_requests.clear();
	run_deferred();
	return result();
}

void NetSnapshotBuilder::set_pack_parts(bool on) {
	m_pack_parts = on;
}

void NetSnapshotBuilder::pack_built(Built &built) {
	built.packed.resize(built.packets.size());
	for (size_t i = 0; i < built.packets.size(); ++i) {
		netpack::pack(built.packets[i].data(), built.packets[i].size(), built.packed[i]);
	}
}

Array NetSnapshotBuilder::packets_of(const Built &built) {
	Array packets;
	for (const std::vector<uint8_t> &part : built.packets) {
		PackedByteArray bytes;
		bytes.resize(int64_t(part.size()));
		if (!part.empty()) {
			std::memcpy(bytes.ptrw(), part.data(), part.size());
		}
		packets.push_back(bytes);
	}
	return packets;
}

PackedInt64Array NetSnapshotBuilder::get_last_send_timing() const {
	PackedInt64Array timing;
	timing.push_back(m_last_wait_usec);
	timing.push_back(m_last_handoff_usec);
	return timing;
}

Dictionary NetSnapshotBuilder::get_peer_records(int64_t peer) const {
	Dictionary out;
	const auto found_peer = m_peers.find(peer);
	if (found_peer == m_peers.end()) {
		return out;
	}
	const PeerState &records = found_peer->second;
	Dictionary known, baselines, simulates, view_since, left_out, last_sent, full_sent;
	const auto add = [&](const Slot &record) {
		const int64_t id = record.id;
		if (record.known) {
			known[id] = true;
		}
		if (record.baseline >= 0) {
			baselines[id] = record.baseline;
		}
		if (record.simulates >= 0) {
			simulates[id] = record.simulates == 1;
		}
		if (record.view_since >= 0) {
			view_since[id] = record.view_since;
		}
		if (record.left_out) {
			left_out[id] = true;
		}
		if (record.last_sent != NONE) {
			last_sent[id] = record.last_sent;
		}
		if (record.full_sent != NONE) {
			full_sent[id] = record.full_sent;
		}
	};
	for (const Registered &entry : m_registry) {
		if (const Slot *record = records.find(entry.info.slot, entry.info.id)) {
			add(*record);
		}
	}
	for (const auto &entry : records.unslotted) {
		add(entry.second);
	}
	Dictionary sent_parts;
	for (const auto &entry : records.sent_parts) {
		Array parts;
		for (const std::vector<int32_t> &ids : entry.second) {
			PackedInt32Array packed;
			for (const int32_t id : ids) {
				packed.push_back(id);
			}
			parts.push_back(packed);
		}
		sent_parts[entry.first] = parts;
	}
	out["known"] = known;
	out["baselines"] = baselines;
	out["simulates"] = simulates;
	out["view_since"] = view_since;
	out["left_out"] = left_out;
	out["last_sent"] = last_sent;
	out["full_sent"] = full_sent;
	out["sent_parts"] = sent_parts;
	return out;
}

void NetSnapshotBuilder::refresh_positions(int64_t tick) const {
	if (tick < 0 || tick != m_relevancy_tick || m_registry_version != m_relevancy_version || m_relevancy_positions.size() != m_registry.size()) {
		m_relevancy_positions.resize(m_registry.size());
		for (size_t i = 0; i < m_registry.size(); ++i) {
			m_relevancy_positions[i] = root_position(m_registry[i].root_id);
		}
		m_relevancy_tick = tick;
		m_relevancy_version = m_registry_version;
	}
}

PackedInt64Array NetSnapshotBuilder::introduction_order(int64_t peer, const PackedInt64Array &waiting, const Variant &focus, bool has_view,
		double view_yaw, int64_t limit, int64_t tick) const {
	std::vector<int64_t> ids(waiting.ptr(), waiting.ptr() + waiting.size());
	std::sort(ids.begin(), ids.end());
	PackedInt64Array out;
	if (limit <= 0 || int64_t(ids.size()) <= limit) {
		out.resize(int64_t(ids.size()));
		std::copy(ids.begin(), ids.end(), out.ptrw());
		return out;
	}
	refresh_positions(tick);
	struct Rank {
		int own; // 0: the client's own
		double weight;
		int64_t id;
	};
	const bool has_focus = focus.get_type() == Variant::VECTOR3;
	const Vector3 from = has_focus ? Vector3(focus) : Vector3();
	// The camera looks along its -z, as NetRelevancy builds it (a Vector2 of floats).
	const Vector2 facing(real_t(-std::sin(view_yaw)), real_t(-std::cos(view_yaw)));
	std::vector<Rank> ranked;
	ranked.reserve(ids.size());
	for (const int64_t id : ids) {
		const auto found = m_registry_index.find(id);
		if (found == m_registry_index.end()) {
			ranked.push_back({ 1, 0.0, id }); // gone
			continue;
		}
		const Registered &entry = m_registry[found->second];
		const Variant &at = m_relevancy_positions[found->second];
		double weight = std::numeric_limits<double>::infinity();
		if (has_focus && at.get_type() == Variant::VECTOR3) {
			const Vector3 offset = Vector3(at) - from;
			weight = double(offset.length());
			if (has_view) {
				const Vector2 flat(offset.x, offset.z);
				const double dot = flat.length_squared() > real_t(0.0001) ? double(flat.normalized().dot(facing)) : 1.0;
				weight *= 2.0 - dot;
			}
		}
		ranked.push_back({ entry.info.owner == peer ? 0 : 1, weight, id });
	}
	const auto before = [](const Rank &a, const Rank &b) {
		return a.own < b.own || (a.own == b.own && (a.weight < b.weight || (a.weight == b.weight && a.id < b.id)));
	};
	const size_t take = size_t(limit);
	std::partial_sort(ranked.begin(), ranked.begin() + take, ranked.end(), before);
	out.resize(int64_t(take));
	int64_t *w = out.ptrw();
	for (size_t i = 0; i < take; ++i) {
		w[i] = ranked[i].id;
	}
	return out;
}

Array NetSnapshotBuilder::relevancy_changes(int64_t peer, const Dictionary &known, const Dictionary &waiting, const Variant &viewer,
		double distance, double leave_margin, bool waiting_for_view, int64_t tick) const {
	refresh_positions(tick);
	std::vector<int64_t> enter, unwait, cull;
	relevancy_pass(peer, known, waiting, viewer, distance, leave_margin, waiting_for_view, enter, unwait, cull);
	const auto packed = [](const std::vector<int64_t> &ids) {
		PackedInt64Array out;
		out.resize(int64_t(ids.size()));
		std::copy(ids.begin(), ids.end(), out.ptrw());
		return out;
	};
	Array out;
	out.push_back(packed(enter));
	out.push_back(packed(unwait));
	out.push_back(packed(cull));
	return out;
}

Array NetSnapshotBuilder::relevancy_changes_batch(const Array &requests, int64_t tick) const {
	refresh_positions(tick);
	struct Pass {
		int64_t peer = 0;
		Dictionary known;
		Dictionary waiting;
		Variant viewer;
		double distance = 0.0;
		double leave_margin = 0.0;
		bool waiting_for_view = false;
		std::vector<int64_t> enter, unwait, cull;
	};
	std::vector<Pass> passes(size_t(requests.size()));
	for (int64_t i = 0; i < requests.size(); ++i) { // Godot values copied here, on this thread; the workers only read them
		const Array request = requests[i];
		Pass &pass = passes[size_t(i)];
		pass.peer = request[0];
		pass.known = request[1];
		pass.waiting = request[2];
		pass.viewer = request[3];
		pass.distance = request[4];
		pass.leave_margin = request[5];
		pass.waiting_for_view = request[6];
	}
	const auto run = [this, &passes](int32_t begin, int32_t end) {
		for (int32_t i = begin; i < end; ++i) {
			Pass &p = passes[size_t(i)];
			relevancy_pass(p.peer, p.known, p.waiting, p.viewer, p.distance, p.leave_margin, p.waiting_for_view, p.enter, p.unwait, p.cull);
		}
	};
	const int64_t workers = m_scheduler.is_valid() ? m_scheduler->get_planned_worker_count() : 0;
	if (workers > 0 && passes.size() > 1) {
		NetSnapshotBuilder *self = const_cast<NetSnapshotBuilder *>(this); // the job kind is made on first use
		if (self->m_relevancy_job_kind < 0) {
			self->m_relevancy_job_kind = m_scheduler->kind("relevancy passes", 30.0);
		}
		m_scheduler->finish(m_scheduler->start(m_relevancy_job_kind, int32_t(passes.size()), run));
	} else {
		run(0, int32_t(passes.size()));
	}
	const auto packed = [](const std::vector<int64_t> &ids) {
		PackedInt64Array out;
		out.resize(int64_t(ids.size()));
		std::copy(ids.begin(), ids.end(), out.ptrw());
		return out;
	};
	Array results;
	for (const Pass &p : passes) {
		Array one;
		one.push_back(packed(p.enter));
		one.push_back(packed(p.unwait));
		one.push_back(packed(p.cull));
		results.push_back(one);
	}
	return results;
}

void NetSnapshotBuilder::relevancy_pass(int64_t peer, const Dictionary &known, const Dictionary &waiting, const Variant &viewer,
		double distance, double leave_margin, bool waiting_for_view, std::vector<int64_t> &enter, std::vector<int64_t> &unwait,
		std::vector<int64_t> &cull) const {
	const bool has_viewer = viewer.get_type() == Variant::VECTOR3;
	const Vector3 from = has_viewer ? Vector3(viewer) : Vector3();
	for (size_t index = 0; index < m_registry.size(); ++index) {
		const Registered &entry = m_registry[index];
		if (!entry.replicated) {
			continue;
		}
		const int64_t id = entry.info.id;
		const bool is_known = known.has(id);
		const bool is_waiting = waiting.has(id);
		// NetRelevancy._relevant, with keeping (already known or waiting: the leaving distance) as it passes it.
		bool relevant = true;
		if (!(entry.info.owner == peer || entry.always_relevant) && distance > 0.0) {
			if (!has_viewer) {
				relevant = !waiting_for_view;
			} else {
				const Variant &at = m_relevancy_positions[index];
				if (at.get_type() == Variant::VECTOR3) {
					const double reach = (is_known || is_waiting) ? distance * (1.0 + leave_margin) : distance;
					relevant = double(Vector3(at).distance_squared_to(from)) <= reach * reach;
				}
			}
		}
		if (relevant && !is_known && !is_waiting) {
			enter.push_back(id);
		} else if (!relevant && is_waiting) {
			unwait.push_back(id);
		} else if (!relevant && is_known) {
			cull.push_back(id);
		}
	}
}

// --- Building ----------------------------------------------------------------------------------------------------------

int64_t NetSnapshotBuilder::get_encoding_count() const {
	int64_t count = 0;
	for (const auto &entity : m_encodings) {
		count += int64_t(entity.size());
	}
	return count;
}

Dictionary NetSnapshotBuilder::build_for_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, Dictionary simulates,
		Dictionary view_since, const Dictionary &left_out_before, int64_t budget, const PackedByteArray &header, const Variant &viewer,
		bool has_view, double view_yaw, Dictionary last_sent, Dictionary full_sent) {
	// The client's records copied in (by each entity's place in this snapshot), built on as kept records are, and the ones the build
	// changes written back to the Dictionaries.
	PeerState records;
	records.slots.resize(m_entities.size());
	for (size_t i = 0; i < m_entities.size(); ++i) {
		const int64_t id = m_entities[i].id;
		Slot &record = records.slots[i];
		record.id = id;
		record.known = known.has(id);
		record.baseline = baselines.has(id) ? int64_t(baselines[id]) : -1;
		record.simulates = simulates.has(id) ? (bool(simulates[id]) ? 1 : 0) : -1;
		record.view_since = view_since.has(id) ? int64_t(view_since[id]) : -1;
		record.last_sent = last_sent.has(id) ? int64_t(last_sent[id]) : NONE;
		record.full_sent = full_sent.has(id) ? int64_t(full_sent[id]) : NONE;
		record.left_out = left_out_before.has(id);
		if (record.left_out) {
			records.left_out_slots.push_back(i);
		}
	}
	Request request;
	request.peer = peer;
	request.budget = budget;
	request.header = header;
	request.viewer = viewer;
	request.has_view = has_view;
	request.view_yaw = view_yaw;
	request.use_full_sent = true;
	request.records = &records;
	build_here(&request, 1);
	const Built &built = request.built;
	for (const Slot &record : records.slots) {
		if (record.simulates >= 0) {
			simulates[record.id] = record.simulates == 1;
		}
		if (record.view_since >= 0) {
			view_since[record.id] = record.view_since;
		}
		if (record.last_sent != NONE) {
			last_sent[record.id] = record.last_sent;
		}
		if (record.full_sent != NONE) {
			full_sent[record.id] = record.full_sent;
		}
	}
	Dictionary left_out;
	for (const int32_t id : built.left_out_order) {
		left_out[id] = true;
	}
	Array ids_by_part;
	for (const std::vector<int32_t> &ids : built.part_ids) {
		PackedInt32Array packed;
		for (const int32_t id : ids) {
			packed.push_back(id);
		}
		ids_by_part.push_back(packed);
	}
	Dictionary result;
	result["packets"] = packets_of(built);
	result["part_ids"] = ids_by_part;
	result["left_out"] = left_out;
	result["skipped_unchanged"] = built.skipped;
	result["not_due"] = built.not_due;
	result["entity_bytes"] = built.entity_bytes;
	return result;
}

void NetSnapshotBuilder::decide_entity(NetCodec *codec, size_t index, Request *requests, size_t count) {
	const EntityInfo &entity = m_entities[index];
	const int64_t id = entity.id;
	std::deque<std::pair<int64_t, Encoded>> &encodings = m_encodings[index];
	for (size_t r = 0; r < count; ++r) {
		Request &request = requests[r];
		Decision &decision = request.decisions[index];
		Slot *record = request.records->find(entity.slot, id);
		if (record == nullptr || !record->known) {
			continue; // not told of it yet (NetRelevancy.introduce)
		}
		const int64_t peer = request.peer;
		const bool simulates_it = entity.predicted || entity.owner == peer;
		int64_t baseline = m_delta_enabled ? record->baseline : -1;
		if (baseline >= m_tick || m_tick - baseline > m_max_baseline_age) {
			baseline = -1;
		}
		// After a change of who simulates it, its baselines lack entries it now gets: in full, and none from before the change after.
		if (record->simulates >= 0 && (record->simulates == 1) != simulates_it) {
			record->view_since = m_tick;
		}
		record->simulates = simulates_it ? 1 : 0;
		if (baseline >= 0 && baseline < record->view_since) {
			baseline = -1;
		}
		// No acknowledged baseline, but it went in full lately: its changes since that full, which the client has unless it was lost.
		// A client that hasn't acknowledged a snapshot yet has no such fulls (use_full_sent off).
		bool unacked = false;
		if (baseline < 0 && m_delta_enabled && request.use_full_sent && record->full_sent != NONE) {
			const int64_t full_at = record->full_sent;
			if (full_at < m_tick && m_tick - full_at <= m_unacked_full_ticks && full_at >= record->view_since) {
				baseline = full_at;
				unacked = true;
			}
		}
		decision.simulates = simulates_it;
		decision.unacked = unacked;
		decision.baseline = baseline;
		// Far from the client and sent recently: not due yet (before encoding, so it costs nothing).
		if (!simulates_it && record->last_sent != NONE) {
			const int64_t interval = send_interval(entity.position, request.viewer, request.has_view, request.view_yaw);
			if (interval > 1 && m_tick - record->last_sent < interval * m_snapshot_ticks) {
				decision.action = SKIP_NOT_DUE;
				continue;
			}
		}
		// Unchanged since its baseline by the store's own record (StateStore::last_change_tick), the baseline row still held: left out
		// without encoding it, as it would be below once encoded (the encoding would say unchanged too).
		if (baseline >= 0 && !unacked && m_skip_unchanged && !simulates_it && m_tick - baseline < m_refresh_ticks &&
				entity.side_changed_at <= baseline && entity.last_change <= baseline && m_rows != nullptr && m_rows->has_row(entity.handle, baseline)) {
			decision.action = SKIP_STORE_UNCHANGED;
			continue;
		}
		decision.action = ENCODE;
		// Shared between clients: one encoding per baseline and whether the client simulates it, made the first time one needs it. (One
		// with no baseline may go as a like entity's changes instead: the client pass decides, as which like entity differs by client.)
		const int64_t key = ((baseline + 1) << 1) | (simulates_it ? 1 : 0);
		const Encoded *made = nullptr;
		for (const auto &kept : encodings) {
			if (kept.first == key) {
				made = &kept.second;
				break;
			}
		}
		if (made == nullptr) {
			encodings.emplace_back(key, Encoded());
			Encoded &fresh = encodings.back().second;
			codec->encode_entity_into(m_store, entity.handle, m_tick, baseline, id, m_delta_id_bit, m_mask_bits,
					simulates_it ? entity.hidden_simulating : entity.hidden_drawing, entity.encodings, entity.side, -1, -1, fresh.bytes,
					fresh.unchanged);
			made = &fresh;
		}
		decision.encoded = made;
	}
}

void NetSnapshotBuilder::assemble(NetCodec *codec, Request &request) {
	Built &out = request.built;
	out = Built();
	PeerState &records = *request.records;
	const int64_t peer = request.peer;
	std::unordered_set<int64_t> in_full; // going in full, so its full_sent is set once it's in a part
	// Encodings from like entities, this client's only. A deque, so pointers to them stay good as more are added.
	std::deque<Encoded> from_like;
	// The entities this client gets, in snapshot order, then ordered: its own, those the last snapshot had no room for, the rest.
	std::vector<const std::vector<uint8_t> *> own, waited, rest;
	std::vector<size_t> own_at, waited_at, rest_at; // their places in the snapshot
	for (size_t index = 0; index < m_entities.size(); ++index) {
		const Decision &decision = request.decisions[index];
		if (decision.action == SKIP_UNKNOWN) {
			continue;
		}
		if (decision.action == SKIP_NOT_DUE) {
			out.not_due++;
			continue;
		}
		if (decision.action == SKIP_STORE_UNCHANGED) {
			out.skipped++;
			continue;
		}
		const EntityInfo &entity = m_entities[index];
		const bool simulates_it = decision.simulates;
		const int64_t baseline = decision.baseline;
		// No baseline: its changes from a like entity's acknowledged state, if there's one (this client's alone).
		int64_t donor_tick = -1;
		const int64_t donor = baseline < 0 ? like_entity_baseline(index, peer, records, simulates_it, donor_tick) : -1;
		const Encoded *made_ptr = decision.encoded;
		if (donor >= 0) {
			const EntityInfo &from = m_entities[size_t(donor)];
			from_like.emplace_back();
			Encoded &made = from_like.back();
			codec->encode_entity_into(m_store, entity.handle, m_tick, donor_tick, entity.id, m_delta_id_bit, m_mask_bits,
					simulates_it ? entity.hidden_simulating : entity.hidden_drawing, entity.encodings, entity.side, from.id, from.handle,
					made.bytes, made.unchanged);
			made_ptr = &made;
		}
		const Encoded &made = *made_ptr;
		// Nothing changed since its baseline, which is recent and acknowledged: left out. Its baseline isn't refreshed, so it goes again
		// later. Not against an unacknowledged full: if that was lost, the client has nothing of it.
		if (made.unchanged && !decision.unacked && m_skip_unchanged && !simulates_it && m_tick - baseline < m_refresh_ticks &&
				entity.side_changed_at <= baseline) {
			out.skipped++;
			continue;
		}
		if (baseline < 0 && donor < 0) { // only a real full: see NetSnapshotSender._build_for_peer_gd for why
			in_full.insert(entity.id);
		}
		const Slot *record = records.find(entity.slot, entity.id);
		if (entity.owner == peer) {
			own.push_back(&made.bytes);
			own_at.push_back(index);
		} else if (record != nullptr && record->left_out) {
			waited.push_back(&made.bytes);
			waited_at.push_back(index);
		} else {
			rest.push_back(&made.bytes);
			rest_at.push_back(index);
		}
	}
	own.insert(own.end(), waited.begin(), waited.end());
	own.insert(own.end(), rest.begin(), rest.end());
	own_at.insert(own_at.end(), waited_at.begin(), waited_at.end());
	own_at.insert(own_at.end(), rest_at.begin(), rest_at.end());

	// Cut into parts, as NetSnapshotSender.cut_into_parts: within the budget (the first always goes), at most part_bytes a part (a
	// bigger entity alone), at most max_parts; whatever doesn't fit is left out for the next snapshot to send first.
	std::vector<std::vector<uint8_t>> part_bytes(1);
	std::vector<std::vector<size_t>> part_at(1);
	out.part_ids.assign(1, std::vector<int32_t>());
	int64_t total = 0;
	const auto leave_out_from = [&](size_t from) {
		for (size_t k = from; k < own.size(); ++k) {
			const EntityInfo &left = m_entities[own_at[k]];
			if (out.left_out.insert(left.id).second) {
				out.left_out_order.push_back(int32_t(left.id));
				out.left_out_slots.emplace_back(left.slot, left.id);
			}
		}
	};
	for (size_t i = 0; i < own.size(); ++i) {
		const int64_t size = int64_t(own[i]->size());
		if (request.budget > 0 && total > 0 && total + size > request.budget) {
			leave_out_from(i);
			break;
		}
		total += size;
		if (!out.part_ids.back().empty() && int64_t(part_bytes.back().size()) + size > m_part_bytes) {
			if (int64_t(part_bytes.size()) >= m_max_parts) { // the finished parts plus this one, as GDScript counts them
				leave_out_from(i);
				break;
			}
			part_bytes.emplace_back();
			part_at.emplace_back();
			out.part_ids.emplace_back();
		}
		const uint8_t *data = own[i]->data();
		part_bytes.back().insert(part_bytes.back().end(), data, data + size);
		out.part_ids.back().push_back(int32_t(m_entities[own_at[i]].id));
		part_at.back().push_back(own_at[i]);
	}

	// The packets: the client's header, the part's number and count, how many entities, then the entities.
	const PackedByteArray &header = request.header;
	const int64_t count = int64_t(part_bytes.size());
	for (int64_t i = 0; i < count; ++i) {
		const std::vector<uint8_t> &bytes = part_bytes[size_t(i)];
		const int64_t entities = int64_t(out.part_ids[size_t(i)].size());
		std::vector<uint8_t> packet(size_t(header.size()) + 4 + bytes.size());
		uint8_t *write = packet.data();
		if (header.size() > 0) {
			std::memcpy(write, header.ptr(), size_t(header.size()));
		}
		size_t at = size_t(header.size());
		write[at++] = uint8_t(i);
		write[at++] = uint8_t(count);
		write[at++] = uint8_t(entities & 0xFF); // little-endian, as NetPackets' buffers
		write[at++] = uint8_t((entities >> 8) & 0xFF);
		if (!bytes.empty()) {
			std::memcpy(write + at, bytes.data(), bytes.size());
		}
		out.entity_bytes += int64_t(bytes.size());
		out.packets.push_back(std::move(packet));
		for (const size_t index : part_at[size_t(i)]) {
			const EntityInfo &sent = m_entities[index];
			Slot &record = records.at(sent.slot, sent.id);
			record.last_sent = m_tick;
			if (request.use_full_sent && in_full.count(sent.id) > 0) {
				record.full_sent = m_tick;
			}
		}
	}
}

void NetSnapshotBuilder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begin", "codec", "store", "tick", "delta_enabled", "max_baseline_age", "skip_unchanged",
								 "unchanged_refresh_ticks", "part_bytes", "max_parts", "delta_id_bit", "mask_bits"),
			&NetSnapshotBuilder::begin);
	ClassDB::bind_method(D_METHOD("add_entity", "entity_id", "handle", "owner_peer", "predicted", "state_encodings", "hidden_simulating",
								 "hidden_drawing", "side", "side_changed_at", "position", "kind"),
			&NetSnapshotBuilder::add_entity, DEFVAL(Variant()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("register_entity", "entity_id", "handle", "owner_peer", "predicted", "replicated", "state_encodings",
								 "hidden_simulating", "hidden_drawing", "side", "kind", "root", "always_relevant"),
			&NetSnapshotBuilder::register_entity, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("set_side", "entity_id", "side", "side_changed_at"), &NetSnapshotBuilder::set_side);
	ClassDB::bind_method(D_METHOD("unregister_entity", "entity_id"), &NetSnapshotBuilder::unregister_entity);
	ClassDB::bind_method(D_METHOD("is_registered", "entity_id"), &NetSnapshotBuilder::is_registered);
	ClassDB::bind_method(D_METHOD("get_registered_count"), &NetSnapshotBuilder::get_registered_count);
	ClassDB::bind_method(D_METHOD("get_entity_slot", "entity_id"), &NetSnapshotBuilder::get_entity_slot);
	ClassDB::bind_method(D_METHOD("begin_registered", "codec", "store", "tick", "delta_enabled", "max_baseline_age", "skip_unchanged",
								 "unchanged_refresh_ticks", "part_bytes", "max_parts", "delta_id_bit", "mask_bits"),
			&NetSnapshotBuilder::begin_registered);
	ClassDB::bind_method(D_METHOD("remove_peer", "peer"), &NetSnapshotBuilder::remove_peer);
	ClassDB::bind_method(D_METHOD("has_peer", "peer"), &NetSnapshotBuilder::has_peer);
	ClassDB::bind_method(D_METHOD("load_peer", "peer", "known", "baselines", "simulates", "view_since", "left_out", "last_sent", "full_sent"),
			&NetSnapshotBuilder::load_peer);
	ClassDB::bind_method(D_METHOD("peer_know", "peer", "entity_id"), &NetSnapshotBuilder::peer_know);
	ClassDB::bind_method(D_METHOD("peer_cull", "peer", "entity_id", "tick"), &NetSnapshotBuilder::peer_cull);
	ClassDB::bind_method(D_METHOD("peer_ack", "peer", "tick", "part_count", "read_bits"), &NetSnapshotBuilder::peer_ack);
	ClassDB::bind_method(D_METHOD("build_for_kept_peer", "peer", "budget", "header", "viewer", "has_view", "view_yaw", "use_full_sent"),
			&NetSnapshotBuilder::build_for_kept_peer);
	ClassDB::bind_method(D_METHOD("get_peer_records", "peer"), &NetSnapshotBuilder::get_peer_records);
	ClassDB::bind_method(D_METHOD("set_scheduler", "scheduler"), &NetSnapshotBuilder::set_scheduler);
	ClassDB::bind_method(D_METHOD("start_kept_builds", "requests"), &NetSnapshotBuilder::start_kept_builds);
	ClassDB::bind_method(D_METHOD("is_building"), &NetSnapshotBuilder::is_building);
	ClassDB::bind_method(D_METHOD("finish_kept_builds"), &NetSnapshotBuilder::finish_kept_builds);
	ClassDB::bind_method(D_METHOD("link_peer", "peer", "enet_peer"), &NetSnapshotBuilder::link_peer);
	ClassDB::bind_method(D_METHOD("unlink_peer", "peer"), &NetSnapshotBuilder::unlink_peer);
	ClassDB::bind_method(D_METHOD("is_linked", "peer"), &NetSnapshotBuilder::is_linked);
	ClassDB::bind_method(D_METHOD("send_kept_builds"), &NetSnapshotBuilder::send_kept_builds);
	ClassDB::bind_method(D_METHOD("relevancy_changes_batch", "requests", "tick"), &NetSnapshotBuilder::relevancy_changes_batch);
	ClassDB::bind_method(D_METHOD("introduction_order", "peer", "waiting", "focus", "has_view", "view_yaw", "limit", "tick"),
			&NetSnapshotBuilder::introduction_order);
	ClassDB::bind_method(D_METHOD("get_last_send_timing"), &NetSnapshotBuilder::get_last_send_timing);
	ClassDB::bind_method(D_METHOD("set_pack_parts", "on"), &NetSnapshotBuilder::set_pack_parts);
	ClassDB::bind_method(D_METHOD("relevancy_changes", "peer", "known", "waiting", "viewer", "distance", "leave_margin", "waiting_for_view", "tick"),
			&NetSnapshotBuilder::relevancy_changes, DEFVAL(-1));
	ClassDB::bind_method(D_METHOD("set_like_entity_deltas", "enabled"), &NetSnapshotBuilder::set_like_entity_deltas);
	ClassDB::bind_method(D_METHOD("set_send_rates", "near", "far", "slowest", "snapshot_ticks"), &NetSnapshotBuilder::set_send_rates);
	ClassDB::bind_method(D_METHOD("set_unacked_full_ticks", "ticks"), &NetSnapshotBuilder::set_unacked_full_ticks);
	ClassDB::bind_method(D_METHOD("send_interval", "position", "viewer", "has_view", "view_yaw"), &NetSnapshotBuilder::send_interval);
	ClassDB::bind_method(D_METHOD("build_for_peer", "peer", "known", "baselines", "simulates", "view_since", "left_out_before", "budget",
								 "header", "viewer", "has_view", "view_yaw", "last_sent", "full_sent"),
			&NetSnapshotBuilder::build_for_peer, DEFVAL(Variant()), DEFVAL(false), DEFVAL(0.0), DEFVAL(Dictionary()), DEFVAL(Dictionary()));
	ClassDB::bind_method(D_METHOD("get_encoding_count"), &NetSnapshotBuilder::get_encoding_count);
}

} // namespace godot
