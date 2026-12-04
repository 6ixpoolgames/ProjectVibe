// Written by Claude (claude-opus-5-5), 2026-12-03. History: native/CHANGELOG.md.
#include "net_snapshot_builder.h"

#include "state_store.h"

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>

#include <cmath>
#include <cstring>
#include <algorithm>
#include <deque>

namespace godot {

void NetSnapshotBuilder::begin(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age,
		bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits) {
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
	m_encoded.clear();
	m_slowest = 1; // send rates off until set_send_rates
	m_unacked_full_ticks = 0; // and deltas against unacknowledged fulls until set_unacked_full_ticks
	m_like_entity_deltas = false; // and deltas from like entities until set_like_entity_deltas
}

void NetSnapshotBuilder::set_like_entity_deltas(bool enabled) {
	m_like_entity_deltas = enabled;
}

int64_t NetSnapshotBuilder::like_entity_baseline(size_t index, int64_t peer, const Dictionary &known, const Dictionary &baselines,
		const Dictionary &view_since, bool simulates_it, int64_t &baseline_out) const {
	const EntityInfo &entity = m_entities[index];
	if (!m_like_entity_deltas || !m_delta_enabled || entity.kind == 0) {
		return -1;
	}
	int64_t best = -1;
	int64_t best_tick = -1;
	for (size_t j = 0; j < m_entities.size(); ++j) {
		const EntityInfo &other = m_entities[j];
		const Variant other_id = other.id;
		if (other.kind != entity.kind || other.id == entity.id || !known.has(other_id)) {
			continue;
		}
		if ((other.predicted || other.owner == peer) != simulates_it) {
			continue;
		}
		const int64_t at = baselines.get(other_id, -1);
		if (at < 0 || at >= m_tick || m_tick - at > m_max_baseline_age || at < int64_t(view_since.get(other_id, -1))) {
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
	m_entities.push_back(info);
}

void NetSnapshotBuilder::register_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, bool replicated,
		const Array &state_encodings, const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side,
		int64_t kind, Object *root) {
	auto found = m_registry_index.find(entity_id);
	if (found == m_registry_index.end()) {
		found = m_registry_index.emplace(entity_id, m_registry.size()).first;
		m_registry.emplace_back();
		m_registry.back().info.side_changed_at = -1; // set by the first snapshot it's in
	}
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
	entry.root_id = root ? root->get_instance_id() : 0;
}

void NetSnapshotBuilder::set_side(int64_t entity_id, const Array &side, int64_t side_changed_at) {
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
	const auto found = m_registry_index.find(entity_id);
	if (found == m_registry_index.end()) {
		return;
	}
	// Erased in place, so the others keep their order (rare: a despawn); the index is rebuilt for the ones after it.
	const size_t at = found->second;
	m_registry.erase(m_registry.begin() + int64_t(at));
	m_registry_index.erase(found);
	for (size_t i = at; i < m_registry.size(); ++i) {
		m_registry_index[m_registry[i].info.id] = i;
	}
}

bool NetSnapshotBuilder::is_registered(int64_t entity_id) const {
	return m_registry_index.count(entity_id) > 0;
}

int64_t NetSnapshotBuilder::get_registered_count() const {
	return int64_t(m_registry.size());
}

void NetSnapshotBuilder::begin_registered(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled,
		int64_t max_baseline_age, bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts,
		int64_t delta_id_bit, int64_t mask_bits) {
	begin(codec, store, tick, delta_enabled, max_baseline_age, skip_unchanged, unchanged_refresh_ticks, part_bytes, max_parts, delta_id_bit,
			mask_bits);
	const StateStore *rows = Object::cast_to<StateStore>(store);
	if (rows == nullptr) {
		return;
	}
	m_entities.reserve(m_registry.size());
	for (Registered &entry : m_registry) {
		if (!entry.replicated || entry.info.handle < 0 || !rows->has_row(entry.info.handle, tick)) {
			continue; // not in this snapshot: a paused entity records nothing (NetworkSession._is_in_snapshot)
		}
		if (entry.info.side_changed_at < 0) {
			entry.info.side_changed_at = tick;
		}
		// Where it is now, as NetworkEntity.get_position_or_null reads it: a 3D root's global position (a 2D one's isn't a Vector3, and
		// send rates treat both as "every snapshot").
		entry.info.position = Variant();
		if (entry.root_id != 0) {
			const Node3D *root = Object::cast_to<Node3D>(ObjectDB::get_instance(entry.root_id));
			if (root) {
				entry.info.position = root->get_global_position();
			}
		}
		m_entities.push_back(entry.info);
	}
}

int64_t NetSnapshotBuilder::get_encoding_count() const {
	return int64_t(m_encoded.size());
}

Dictionary NetSnapshotBuilder::build_for_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, Dictionary simulates,
		Dictionary view_since, const Dictionary &left_out_before, int64_t budget, const PackedByteArray &header, const Variant &viewer,
		bool has_view, double view_yaw, Dictionary last_sent, Dictionary full_sent) {
	Dictionary result;
	int64_t not_due = 0;
	Dictionary in_full; // entity id -> true: going in full, so its full_sent is set once it's in a part
	// Encodings from like entities, this client's only. A deque, so pointers to them stay good as more are added.
	std::deque<Encoded> from_like;
	// The entities this client gets, in snapshot order, then ordered: its own, those the last snapshot had no room for, the rest.
	std::vector<const PackedByteArray *> own, waited, rest;
	std::vector<int32_t> own_ids, waited_ids, rest_ids;
	int64_t skipped = 0;
	for (size_t index = 0; index < m_entities.size(); ++index) {
		const EntityInfo &entity = m_entities[index];
		const Variant id = entity.id;
		if (!known.has(id)) {
			continue; // not told of it yet (NetRelevancy.introduce)
		}
		const bool simulates_it = entity.predicted || entity.owner == peer;
		int64_t baseline = m_delta_enabled ? int64_t(baselines.get(id, -1)) : -1;
		if (baseline >= m_tick || m_tick - baseline > m_max_baseline_age) {
			baseline = -1;
		}
		// After a change of who simulates it, its baselines lack entries it now gets: in full, and none from before the change after.
		if (bool(simulates.get(id, simulates_it)) != simulates_it) {
			view_since[id] = m_tick;
		}
		simulates[id] = simulates_it;
		if (baseline >= 0 && baseline < int64_t(view_since.get(id, -1))) {
			baseline = -1;
		}
		// No acknowledged baseline, but it went in full lately: its changes since that full, which the client has unless it was lost.
		bool unacked = false;
		if (baseline < 0 && m_delta_enabled && full_sent.has(id)) {
			const int64_t full_at = full_sent[id];
			if (full_at < m_tick && m_tick - full_at <= m_unacked_full_ticks && full_at >= int64_t(view_since.get(id, -1))) {
				baseline = full_at;
				unacked = true;
			}
		}
		// Still no baseline: its changes from a like entity's acknowledged state, if there's one.
		int64_t donor_tick = -1;
		const int64_t donor = baseline < 0 ? like_entity_baseline(index, peer, known, baselines, view_since, simulates_it, donor_tick) : -1;
		// Far from the client and sent recently: not due yet (before encoding, so it costs nothing).
		if (!simulates_it && last_sent.has(id)) {
			const int64_t interval = send_interval(entity.position, viewer, has_view, view_yaw);
			if (interval > 1 && m_tick - int64_t(last_sent[id]) < interval * m_snapshot_ticks) {
				not_due++;
				continue;
			}
		}
		// Unchanged since its baseline by the store's own record (StateStore::last_change_tick), the baseline row still held: left out
		// without encoding it, as it would be below once encoded (the encoding would say unchanged too).
		if (baseline >= 0 && !unacked && m_skip_unchanged && !simulates_it && m_tick - baseline < m_refresh_ticks && entity.side_changed_at <= baseline &&
				m_rows != nullptr && m_rows->last_change_tick(entity.handle) <= baseline && m_rows->has_row(entity.handle, baseline)) {
			skipped++;
			continue;
		}
		// Shared between clients: one encoding per entity, baseline and whether the client simulates it. One from a like entity isn't
		// (which like entity a client has differs), so it's kept per client, for this call only.
		const Encoded *made_ptr = nullptr;
		if (donor >= 0) {
			const EntityInfo &from = m_entities[size_t(donor)];
			const Array encoded = m_codec->encode_entity(m_store, entity.handle, m_tick, donor_tick, entity.id, m_delta_id_bit, m_mask_bits,
					simulates_it ? entity.hidden_simulating : entity.hidden_drawing, entity.encodings, entity.side, from.id, from.handle);
			Encoded made;
			if (encoded.size() == 2) {
				made.bytes = encoded[0];
				made.unchanged = encoded[1];
			}
			from_like.push_back(made);
			made_ptr = &from_like.back();
		} else {
			const uint64_t key = (uint64_t(index) << 34) | (uint64_t(baseline + 1) << 1) | (simulates_it ? 1u : 0u);
			auto found = m_encoded.find(key);
			if (found == m_encoded.end()) {
				Encoded made;
				const Array encoded = m_codec->encode_entity(m_store, entity.handle, m_tick, baseline, entity.id, m_delta_id_bit, m_mask_bits,
						simulates_it ? entity.hidden_simulating : entity.hidden_drawing, entity.encodings, entity.side);
				if (encoded.size() == 2) {
					made.bytes = encoded[0];
					made.unchanged = encoded[1];
				}
				found = m_encoded.emplace(key, made).first;
			}
			made_ptr = &found->second;
		}
		const Encoded &made = *made_ptr;
		// Nothing changed since its baseline, which is recent and acknowledged: left out. Its baseline isn't refreshed, so it goes again
		// later. Not against an unacknowledged full: if that was lost, the client has nothing of it.
		if (made.unchanged && !unacked && m_skip_unchanged && !simulates_it && m_tick - baseline < m_refresh_ticks &&
				entity.side_changed_at <= baseline) {
			skipped++;
			continue;
		}
		if (baseline < 0 && donor < 0) { // only a real full: see NetSnapshotSender._build_for_peer_gd for why
			in_full[id] = true;
		}
		if (entity.owner == peer) {
			own.push_back(&made.bytes);
			own_ids.push_back(int32_t(entity.id));
		} else if (left_out_before.has(id)) {
			waited.push_back(&made.bytes);
			waited_ids.push_back(int32_t(entity.id));
		} else {
			rest.push_back(&made.bytes);
			rest_ids.push_back(int32_t(entity.id));
		}
	}
	own.insert(own.end(), waited.begin(), waited.end());
	own.insert(own.end(), rest.begin(), rest.end());
	own_ids.insert(own_ids.end(), waited_ids.begin(), waited_ids.end());
	own_ids.insert(own_ids.end(), rest_ids.begin(), rest_ids.end());

	// Cut into parts, as NetSnapshotSender.cut_into_parts: within the budget (the first always goes), at most part_bytes a part (a
	// bigger entity alone), at most max_parts; whatever doesn't fit is left out for the next snapshot to send first.
	Dictionary left_out;
	std::vector<std::vector<uint8_t>> part_bytes(1);
	std::vector<PackedInt32Array> part_ids(1);
	int64_t total = 0;
	for (size_t i = 0; i < own.size(); ++i) {
		const int64_t size = own[i]->size();
		if (budget > 0 && total > 0 && total + size > budget) {
			for (size_t k = i; k < own.size(); ++k) {
				left_out[own_ids[k]] = true;
			}
			break;
		}
		total += size;
		if (!part_ids.back().is_empty() && int64_t(part_bytes.back().size()) + size > m_part_bytes) {
			if (int64_t(part_bytes.size()) >= m_max_parts) { // the finished parts plus this one, as GDScript counts them
				for (size_t k = i; k < own.size(); ++k) {
					left_out[own_ids[k]] = true;
				}
				break;
			}
			part_bytes.emplace_back();
			part_ids.emplace_back();
		}
		const uint8_t *data = own[i]->ptr();
		part_bytes.back().insert(part_bytes.back().end(), data, data + size);
		part_ids.back().push_back(own_ids[i]);
	}

	// The packets: the client's header, the part's number and count, how many entities, then the entities.
	Array packets;
	Array ids_by_part;
	int64_t entity_bytes = 0;
	const int64_t count = int64_t(part_bytes.size());
	for (int64_t i = 0; i < count; ++i) {
		const std::vector<uint8_t> &bytes = part_bytes[size_t(i)];
		const int64_t entities = part_ids[size_t(i)].size();
		PackedByteArray packet;
		packet.resize(header.size() + 4 + int64_t(bytes.size()));
		uint8_t *out = packet.ptrw();
		if (header.size() > 0) {
			std::memcpy(out, header.ptr(), size_t(header.size()));
		}
		size_t at = size_t(header.size());
		out[at++] = uint8_t(i);
		out[at++] = uint8_t(count);
		out[at++] = uint8_t(entities & 0xFF); // little-endian, as NetPackets' buffers
		out[at++] = uint8_t((entities >> 8) & 0xFF);
		if (!bytes.empty()) {
			std::memcpy(out + at, bytes.data(), bytes.size());
		}
		entity_bytes += int64_t(bytes.size());
		packets.push_back(packet);
		ids_by_part.push_back(part_ids[size_t(i)]);
		const PackedInt32Array &sent = part_ids[size_t(i)];
		for (int64_t k = 0; k < sent.size(); ++k) {
			last_sent[sent[k]] = m_tick;
			if (in_full.has(sent[k])) {
				full_sent[sent[k]] = m_tick;
			}
		}
	}
	result["packets"] = packets;
	result["part_ids"] = ids_by_part;
	result["left_out"] = left_out;
	result["skipped_unchanged"] = skipped;
	result["not_due"] = not_due;
	result["entity_bytes"] = entity_bytes;
	return result;
}

void NetSnapshotBuilder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begin", "codec", "store", "tick", "delta_enabled", "max_baseline_age", "skip_unchanged",
								 "unchanged_refresh_ticks", "part_bytes", "max_parts", "delta_id_bit", "mask_bits"),
			&NetSnapshotBuilder::begin);
	ClassDB::bind_method(D_METHOD("add_entity", "entity_id", "handle", "owner_peer", "predicted", "state_encodings", "hidden_simulating",
								 "hidden_drawing", "side", "side_changed_at", "position", "kind"),
			&NetSnapshotBuilder::add_entity, DEFVAL(Variant()), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("register_entity", "entity_id", "handle", "owner_peer", "predicted", "replicated", "state_encodings",
								 "hidden_simulating", "hidden_drawing", "side", "kind", "root"),
			&NetSnapshotBuilder::register_entity);
	ClassDB::bind_method(D_METHOD("set_side", "entity_id", "side", "side_changed_at"), &NetSnapshotBuilder::set_side);
	ClassDB::bind_method(D_METHOD("unregister_entity", "entity_id"), &NetSnapshotBuilder::unregister_entity);
	ClassDB::bind_method(D_METHOD("is_registered", "entity_id"), &NetSnapshotBuilder::is_registered);
	ClassDB::bind_method(D_METHOD("get_registered_count"), &NetSnapshotBuilder::get_registered_count);
	ClassDB::bind_method(D_METHOD("begin_registered", "codec", "store", "tick", "delta_enabled", "max_baseline_age", "skip_unchanged",
								 "unchanged_refresh_ticks", "part_bytes", "max_parts", "delta_id_bit", "mask_bits"),
			&NetSnapshotBuilder::begin_registered);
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
