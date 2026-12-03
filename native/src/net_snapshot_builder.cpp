// Written by Claude (claude-opus-5-5), 2026-12-03. History: native/CHANGELOG.md.
#include "net_snapshot_builder.h"

#include <godot_cpp/core/class_db.hpp>

#include <cstring>

namespace godot {

void NetSnapshotBuilder::begin(const Ref<NetCodec> &codec, Object *store, int64_t tick, bool delta_enabled, int64_t max_baseline_age,
		bool skip_unchanged, int64_t unchanged_refresh_ticks, int64_t part_bytes, int64_t max_parts, int64_t delta_id_bit, int64_t mask_bits) {
	m_codec = codec;
	m_store = store;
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
}

void NetSnapshotBuilder::add_entity(int64_t entity_id, int64_t handle, int64_t owner_peer, bool predicted, const Array &state_encodings,
		const PackedInt32Array &hidden_simulating, const PackedInt32Array &hidden_drawing, const Array &side, int64_t side_changed_at) {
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
	m_entities.push_back(info);
}

int64_t NetSnapshotBuilder::get_encoding_count() const {
	return int64_t(m_encoded.size());
}

Dictionary NetSnapshotBuilder::build_for_peer(int64_t peer, const Dictionary &known, const Dictionary &baselines, Dictionary simulates,
		Dictionary view_since, const Dictionary &left_out_before, int64_t budget, const PackedByteArray &header) {
	Dictionary result;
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
		// Shared between clients: one encoding per entity, baseline and whether the client simulates it.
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
		const Encoded &made = found->second;
		// Nothing changed since its baseline, which is recent: left out. Its baseline isn't refreshed, so it goes again later.
		if (made.unchanged && m_skip_unchanged && !simulates_it && m_tick - baseline < m_refresh_ticks && entity.side_changed_at <= baseline) {
			skipped++;
			continue;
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
	}
	result["packets"] = packets;
	result["part_ids"] = ids_by_part;
	result["left_out"] = left_out;
	result["skipped_unchanged"] = skipped;
	result["entity_bytes"] = entity_bytes;
	return result;
}

void NetSnapshotBuilder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begin", "codec", "store", "tick", "delta_enabled", "max_baseline_age", "skip_unchanged",
								 "unchanged_refresh_ticks", "part_bytes", "max_parts", "delta_id_bit", "mask_bits"),
			&NetSnapshotBuilder::begin);
	ClassDB::bind_method(D_METHOD("add_entity", "entity_id", "handle", "owner_peer", "predicted", "state_encodings", "hidden_simulating",
								 "hidden_drawing", "side", "side_changed_at"),
			&NetSnapshotBuilder::add_entity);
	ClassDB::bind_method(D_METHOD("build_for_peer", "peer", "known", "baselines", "simulates", "view_since", "left_out_before", "budget",
								 "header"),
			&NetSnapshotBuilder::build_for_peer);
	ClassDB::bind_method(D_METHOD("get_encoding_count"), &NetSnapshotBuilder::get_encoding_count);
}

} // namespace godot
