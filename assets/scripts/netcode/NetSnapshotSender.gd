# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## The server's side of snapshots: each client's snapshot built from its baselines (deltas, record patches, entries it isn't sent left out),
## cut into parts within the byte budget, sent, and its acknowledgements read back into baselines (netcode spec 19). Its settings and
## the clients' records are [NetworkSessionSingleton]'s, which owns one of these. Split out of the session.
class_name NetSnapshotSender
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null

## Entity id -> its sync and custom lists as last sent.
var extras_sent := {}
## Entity id -> the snapshot tick those last changed: an entity is left out of a snapshot only if they didn't change since its baseline.
var extras_changed_at := {}


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## Server: sends the world to every client, with a note for each on how its input is arriving, for time dilation.
func send(tick: int) -> void:
	# With no welcomed client nothing is gathered or encoded. Recording for rollback and lag compensation is TickStateComponent's and carries on;
	# a client that joins later gets a full snapshot at the next snapshot tick.
	if not session._has_welcomed_peer():
		return
	# Each client gets each entity's changes since its baseline: the newest snapshot whose part holding that entity it acknowledged (_on_ack).
	# An encoding is made once per entity and baseline and shared. Entities are encoded one by one and cut into parts (SNAPSHOT_PART_BYTES), each
	# its own packet with the same tick; which entities went in which part is kept per client, so an ACK can say which arrived.
	var in_snapshot: Array[NetworkEntity] = []
	for entity: NetworkEntity in session.get_entities():
		if session._is_in_snapshot(entity, tick):
			in_snapshot.append(entity)
	var server_features := 0
	for i in session.SERVER_FEATURES.size():
		if session.get(session.SERVER_FEATURES[i]):
			server_features |= 1 << i
	var missed_by_peer: Dictionary = {}
	for entity: NetworkEntity in session.get_entities():
		missed_by_peer[entity.owner_peer] = int(missed_by_peer.get(entity.owner_peer, 0)) + entity.missed_inputs
	# Each entity's server-only values (sync and custom) as sent now, and the tick they last changed: an entity is left out of a
	# client's snapshot only if these didn't change since its baseline either. Its lists beside the state, gathered once a snapshot
	# for every client's encodings of it (entity_bytes).
	var lists_of: Dictionary = {} # entity id -> [sync values, sync encodings, input values, input encodings, custom values]
	for entity: NetworkEntity in in_snapshot:
		var extras := [entity.state.get_sync_values(), entity.state.get_custom_values(tick)]
		var sent: Variant = extras_sent.get(entity.entity_id)
		if sent == null or sent != extras:
			extras_sent[entity.entity_id] = extras
			extras_changed_at[entity.entity_id] = tick
		lists_of[entity.entity_id] = _side_lists(entity, tick, extras[0], extras[1])
	session.stats["snapshots_encoded"] += 1
	# The server's load, the same for every client and part, worked out once.
	var load_byte := clampi(roundi(session._driver.load_average * 100.0), 0, 255)
	# Per snapshot as they really go: every snapshot interval of ticks (30 ticks at a rate of 20 gives every 2 ticks, 15 a second).
	var budget: int = roundi(float(session.snapshot_bytes_per_second) * session.get_snapshot_interval() / session._driver.get_tick_rate()) if session.snapshot_bytes_per_second > 0 else 0
	# Each client's snapshot in one C++ call (NetSnapshotBuilder) when the library and the C++ state store are there; else in GDScript,
	# its twin (_build_for_peer_gd), which gives the same packets.
	var builder: Object = _native_builder(tick, in_snapshot, lists_of)
	# GDScript's encodings, shared between clients. Key: (entity id, baseline tick, whether the client simulates it); baseline -1 is
	# "in full". Holds [bytes, unchanged].
	var encoded: Dictionary = {}
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed:
			continue
		# The header, the same for every part of this client's snapshot; each part adds its number.
		var margins := margins_to_report(info, tick)
		var header := NetPackets.new_buffer()
		header.put_u8(NetPackets.Type.SNAPSHOT)
		header.put_u32(tick)
		header.put_16(margins[0])
		header.put_16(margins[1])
		header.put_u32(missed_by_peer.get(peer, 0))
		header.put_u8(server_features)
		header.put_u8(load_byte) # the server's tick load (percent of the budget) and load step, for clients' diagnostics
		header.put_u8(session._driver.load_step)
		var viewer: Variant = session.relevancy._viewer_of(peer, info)
		# Deltas against an unacknowledged full only once this client has acknowledged a snapshot: one still joining drops snapshots
		# unread (its clock isn't set), so its fulls would be baselines it never had (measured: ~200 deltas a client it couldn't rebuild).
		var full_sent: Dictionary = info.full_sent if info.acknowledged_snapshot >= 0 else {}
		var built: Dictionary = builder.build_for_peer(peer, info.known, info.baselines, info.simulates, info.view_since, info.left_out, budget,
			header.data_array, viewer, info.has_view, info.view_yaw, info.last_sent, full_sent) if builder \
			else _build_for_peer_gd(peer, info, tick, in_snapshot, lists_of, encoded, budget, header.data_array, viewer, full_sent)
		info.left_out = built["left_out"]
		session.stats["entities_left_out"] = int(session.stats.get("entities_left_out", 0)) + int(built["skipped_unchanged"])
		session.stats["entities_not_due"] = int(session.stats.get("entities_not_due", 0)) + int(built["not_due"])
		session.stats["entities_without_room"] = int(session.stats.get("entities_without_room", 0)) + info.left_out.size()
		# Which entities went in which part, for this client's ACKs; older snapshots than a baseline may use are forgotten.
		var sent_parts: Dictionary = info.sent_parts
		sent_parts[tick] = built["part_ids"]
		for old_tick: int in sent_parts.keys():
			if old_tick < tick - session.DELTA_MAX_BASELINE_AGE:
				sent_parts.erase(old_tick)
		session.stats["snapshots_sent"] += 1 # one per client, with the bytes it carries below
		session.stats["snapshot_bytes"] += int(built["entity_bytes"])
		for packet: PackedByteArray in built["packets"]:
			session._send(peer, packet, false)


# The C++ builder for this snapshot, with every entity in it added, or null when the library or the C++ state store isn't there.
func _native_builder(tick: int, in_snapshot: Array[NetworkEntity], lists_of: Dictionary) -> Object:
	if session._codec == null or not ClassDB.class_exists(&"NetSnapshotBuilder") or in_snapshot.is_empty() \
			or not ClassDB.is_parent_class(in_snapshot[0].state.get_store().get_class(), &"StateStore"):
		return null
	var builder: Object = ClassDB.instantiate(&"NetSnapshotBuilder")
	builder.begin(session._codec, in_snapshot[0].state.get_store(), tick, session.delta_snapshots_enabled, session.DELTA_MAX_BASELINE_AGE,
		session.skip_unchanged_entities, session.unchanged_refresh_ticks, session.SNAPSHOT_PART_BYTES, session.MAX_SNAPSHOT_PARTS,
		session.DELTA_ID_BIT, session.DELTA_MASK_BITS)
	builder.set_send_rates(session.send_rate_near_distance, session.send_rate_far_distance, session.slowest_send_interval,
		session.get_snapshot_interval())
	builder.set_unacked_full_ticks(session.unacked_full_baseline_ticks)
	builder.set_like_entity_deltas(session.deltas_from_like_entities)
	for entity: NetworkEntity in in_snapshot:
		builder.add_entity(entity.entity_id, entity.state.get_store_handle(), entity.owner_peer, entity.is_predicted or session.default_predicted,
			entity.state.get_state_encodings(), entity.state.get_hidden_entries(true), entity.state.get_hidden_entries(false),
			lists_of[entity.entity_id], int(extras_changed_at.get(entity.entity_id, tick)), entity.get_position_or_null(), entity.kind)
	return builder


## One client's snapshot, in GDScript: the twin of NetSnapshotBuilder.build_for_peer (C++), which gives the same result. Picks each
## entity's baseline for this client, encodes it (sharing encoded between clients), leaves out the unchanged, puts the client's own first,
## then those the last snapshot had no room for, cuts into parts within budget and makes the packets after header. An entity far from
## viewer (the client's, or null) that went recently is left until it's due ([method send_interval]). An entity with no
## acknowledged baseline that went in full lately goes as its changes since that full
## ([member NetworkSessionSingleton.unacked_full_baseline_ticks]). Updates info.simulates, info.view_since, info.last_sent and
## full_sent (info.full_sent when null). Returns {packets, part_ids, left_out, skipped_unchanged, not_due, entity_bytes}.
func _build_for_peer_gd(peer: int, info: NetworkSessionSingleton.PeerRecord, tick: int, in_snapshot: Array[NetworkEntity], lists_of: Dictionary,
		encoded: Dictionary, budget: int, header_bytes: PackedByteArray, viewer: Variant = null, full_sent: Variant = null) -> Dictionary:
	var baselines: Dictionary = info.baselines
	var fulls: Dictionary = info.full_sent if full_sent == null else full_sent
	var chunks: Array[PackedByteArray] = []
	var ids := PackedInt32Array()
	var owners := PackedInt32Array()
	var skipped := 0
	var not_due := 0
	var snapshot_ticks := session.get_snapshot_interval()
	var in_full := {} # entity id -> true: going in full, so its full_sent is set once it's in a part
	for entity: NetworkEntity in in_snapshot:
		if not info.known.has(entity.entity_id):
			continue # not told of it yet (NetRelevancy.introduce)
		# A client that simulates it (its owner, or anyone when it's predicted) gets every entry; one that only draws it, not the
		# owner_only ones. Others predicting it need its input too, so it's never left out for them.
		var predicted := entity.is_predicted or session.default_predicted
		var simulates := predicted or entity.owner_peer == peer
		var baseline: int = baselines.get(entity.entity_id, -1) if session.delta_snapshots_enabled else -1
		if baseline >= tick or tick - baseline > session.DELTA_MAX_BASELINE_AGE:
			baseline = -1
		# Its baseline holds what this client was sent then: after a change of owner it lacks entries it now gets, so in full, and
		# no baseline from before the change is used afterwards, even one acknowledged later (the client's copy of it lacks them).
		if info.simulates.get(entity.entity_id, simulates) != simulates:
			info.view_since[entity.entity_id] = tick
		info.simulates[entity.entity_id] = simulates
		if baseline >= 0 and baseline < int(info.view_since.get(entity.entity_id, -1)):
			baseline = -1
		# No acknowledged baseline, but it went in full lately: its changes since that full, which the client has unless it was lost.
		var unacked := false
		if baseline < 0 and session.delta_snapshots_enabled and fulls.has(entity.entity_id):
			var full_at := int(fulls[entity.entity_id])
			if full_at < tick and tick - full_at <= session.unacked_full_baseline_ticks \
					and full_at >= int(info.view_since.get(entity.entity_id, -1)):
				baseline = full_at
				unacked = true
		# Still no baseline: its changes from a like entity's acknowledged state, if there's one ([method like_entity_baseline]).
		var donor: Array = like_entity_baseline(entity, peer, info, tick, in_snapshot, simulates) if baseline < 0 else []
		# Far from the client and sent recently: not due yet (before encoding, so it costs nothing). Once due, it goes as anything does.
		if not simulates and info.last_sent.has(entity.entity_id):
			var interval := send_interval(entity.get_position_or_null(), viewer, info.has_view, info.view_yaw)
			if interval > 1 and tick - int(info.last_sent[entity.entity_id]) < interval * snapshot_ticks:
				not_due += 1
				continue
		var made: Array
		if not donor.is_empty(): # not shared: which like entity a client has differs
			made = entity_bytes(entity, tick, donor[1], entity.state.get_hidden_entries(simulates), lists_of[entity.entity_id], donor[0])
		else:
			var key := Vector3i(entity.entity_id, baseline, 1 if simulates else 0)
			if not encoded.has(key):
				encoded[key] = entity_bytes(entity, tick, baseline, entity.state.get_hidden_entries(simulates), lists_of[entity.entity_id])
			made = encoded[key]
		# Nothing changed since its baseline, which is recent and acknowledged: left out (B). Its baseline isn't refreshed, so it goes
		# again later. Not against an unacknowledged full: if that was lost, the client has nothing of it.
		if made[1] and not unacked and session.skip_unchanged_entities and not simulates and tick - baseline < session.unchanged_refresh_ticks \
				and int(extras_changed_at.get(entity.entity_id, tick)) <= baseline:
			skipped += 1
			continue
		# Only a real full: a delta from a like entity isn't kept by a client that hasn't built that kind yet (at a match start, none), so
		# deltas against it would fail; until acknowledged, each snapshot sends another, from an acknowledged like entity.
		if baseline < 0 and donor.is_empty():
			in_full[entity.entity_id] = true
		chunks.append(made[0])
		ids.append(entity.entity_id)
		owners.append(entity.owner_peer)
	# In order: the client's own entities, then those the last snapshot had no room for, then the rest, so a snapshot over its
	# budget or its parts never leaves the same ones out twice.
	var own: Array[PackedByteArray] = []
	var own_ids := PackedInt32Array()
	var waited: Array[PackedByteArray] = []
	var waited_ids := PackedInt32Array()
	var rest: Array[PackedByteArray] = []
	var rest_ids := PackedInt32Array()
	for k in ids.size():
		if owners[k] == peer:
			own.append(chunks[k])
			own_ids.append(ids[k])
		elif info.left_out.has(ids[k]):
			waited.append(chunks[k])
			waited_ids.append(ids[k])
		else:
			rest.append(chunks[k])
			rest_ids.append(ids[k])
	own.append_array(waited)
	own.append_array(rest)
	own_ids.append_array(waited_ids)
	own_ids.append_array(rest_ids)
	var left_out := {}
	var parts := cut_into_parts(own, own_ids, left_out, budget)
	var part_ids: Array[PackedInt32Array] = []
	var packets: Array[PackedByteArray] = []
	var entity_byte_count := 0
	for i in parts.size():
		part_ids.append(parts[i].ids)
		for id in parts[i].ids:
			info.last_sent[id] = tick
			if in_full.has(id):
				fulls[id] = tick
		var packet := NetPackets.new_buffer()
		packet.put_data(header_bytes)
		packet.put_u8(i) # which part this is, and how many there are
		packet.put_u8(parts.size())
		packet.put_u16(parts[i].ids.size())
		packet.put_data(parts[i].bytes)
		entity_byte_count += parts[i].bytes.size()
		packets.append(packet.data_array)
	return {"packets": packets, "part_ids": part_ids, "left_out": left_out, "skipped_unchanged": skipped, "not_due": not_due,
		"entity_bytes": entity_byte_count}


## For an entity this client has no baseline of: another in this snapshot of the same kind ([member NetworkEntity.kind]) whose state
## the client has acknowledged, as [entity, tick], or empty. That one must be known to the client, simulated by it or not as this one
## is (so the same entries are hidden from it), and its baseline valid (recent, from after the client's view of it began); the newest
## baseline wins, the first in the snapshot on a tie. Twin of NetSnapshotBuilder's like_entity_baseline.
func like_entity_baseline(entity: NetworkEntity, peer: int, info: NetworkSessionSingleton.PeerRecord, tick: int,
		in_snapshot: Array[NetworkEntity], simulates: bool) -> Array:
	if not session.deltas_from_like_entities or not session.delta_snapshots_enabled or entity.kind == 0:
		return []
	var best: NetworkEntity = null
	var best_tick := -1
	for other: NetworkEntity in in_snapshot:
		if other.kind != entity.kind or other.entity_id == entity.entity_id or not info.known.has(other.entity_id):
			continue
		if (other.is_predicted or session.default_predicted or other.owner_peer == peer) != simulates:
			continue
		var at := int(info.baselines.get(other.entity_id, -1))
		if at < 0 or at >= tick or tick - at > session.DELTA_MAX_BASELINE_AGE or at < int(info.view_since.get(other.entity_id, -1)):
			continue
		if at > best_tick:
			best = other
			best_tick = at
	return [best, best_tick] if best else []


## How many snapshots apart an entity at position goes to a client seeing from viewer (null: every snapshot): every one within
## [member NetworkSessionSingleton.send_rate_near_distance], growing to [member NetworkSessionSingleton.slowest_send_interval] at
## [member NetworkSessionSingleton.send_rate_far_distance], the distance weighted by facing when the client has sent its view (in front
## as it is, to the side twice, behind three times). Worked out in doubles from the vectors' parts, the same as NetSnapshotBuilder's
## send_interval, so the twins agree to the bit. Twin of that.
func send_interval(position: Variant, viewer: Variant, has_view: bool, view_yaw: float) -> int:
	var slowest := session.slowest_send_interval
	if slowest <= 1 or not (position is Vector3) or not (viewer is Vector3):
		return 1
	var dx: float = position.x - viewer.x
	var dy: float = position.y - viewer.y
	var dz: float = position.z - viewer.z
	var distance := sqrt(dx * dx + dy * dy + dz * dz)
	if has_view:
		var flat := sqrt(dx * dx + dz * dz)
		# The camera looks along its -z: (-sin, -cos) of its yaw.
		var dot := (dx * -sin(view_yaw) + dz * -cos(view_yaw)) / flat if flat > 0.01 else 1.0
		distance *= 2.0 - dot
	var near := session.send_rate_near_distance
	var far := session.send_rate_far_distance
	var t := 0.0
	if far > near:
		t = clampf((distance - near) / (far - near), 0.0, 1.0)
	elif distance > near:
		t = 1.0
	return 1 + floori(t * (slowest - 1) + 0.5)


## An entity's lists beside its state, as write_world takes them: [sync values, sync encodings, input values, input encodings, custom
## values]. sync and custom: already read this tick, or null to read them.
func _side_lists(entity: NetworkEntity, tick: int, sync: Variant = null, custom: Variant = null) -> Array:
	return [sync if sync != null else entity.state.get_sync_values(), entity.state.get_sync_encodings(),
		# Other clients predicting this entity need to know what it wants. An empty list keeps it small otherwise.
		entity.state.get_input_values(tick) if (entity.is_predicted or session.default_predicted) else [], entity.state.get_input_encodings(),
		# What save_state returned, so clients can correct it. One byte if there's none.
		custom if custom != null else entity.state.get_custom_values(tick)]


## One entity's lists for the codec, as write_world takes them, with the given id and state list.
func _snapshot_entry(id: int, state_values: Array, state_encodings: Array, side: Array) -> Array:
	return [id, state_values, state_encodings, side[0], side[1], side[2], side[3], side[4]]


func _encode_entities(entries: Array) -> PackedByteArray:
	return session._codec.write_world(entries) if session._codec != null else NetPackets.write_world(entries)


## An entity encoded for a client: as its changes since baseline, or in full (no baseline, nothing saved for that tick, or a list too
## long). The entries at hidden are left out (sent as missing in full, never as a change). Returns [bytes, unchanged]: unchanged is
## true for a delta with no changed state entry. side: its lists beside the state ([method _side_lists]), read here if not given.
## With from_entity, the baseline is that entity's state at baseline (one of the same kind: [method like_entity_baseline]), its ticks
## back sent as a Vector2i with that entity's id; never unchanged. In C++ when the library and the C++ state store are there
## ([method NetCodec.encode_entity], reading the rows in place); else [method _entity_bytes_gd], its twin, which gives the same bytes.
func entity_bytes(entity: NetworkEntity, tick: int, baseline: int, hidden: PackedInt32Array, side: Array = [], from_entity: NetworkEntity = null) -> Array:
	if side.is_empty():
		side = _side_lists(entity, tick)
	if session._codec != null:
		var made: Array = session._codec.encode_entity(entity.state.get_store(), entity.state.get_store_handle(), tick, baseline,
			entity.entity_id, session.DELTA_ID_BIT, session.DELTA_MASK_BITS, hidden, entity.state.get_state_encodings(), side,
			from_entity.entity_id if from_entity else -1, from_entity.state.get_store_handle() if from_entity else -1)
		if not made.is_empty():
			return made
	return _entity_bytes_gd(entity, tick, baseline, hidden, side, from_entity)


## The GDScript twin of [method NetCodec.encode_entity]: the same bytes, from the rows copied out of the store.
func _entity_bytes_gd(entity: NetworkEntity, tick: int, baseline: int, hidden: PackedInt32Array, side: Array, from_entity: NetworkEntity = null) -> Array:
	var now := entity.state.get_state_values(tick)
	var base_state := from_entity.state if from_entity else entity.state
	if baseline >= 0 and not now.is_empty() and base_state.has_state(baseline):
		var then := base_state.get_state_values(baseline)
		if then.size() == now.size():
			var encodings := entity.state.get_state_encodings()
			# NetCodec.delta_state in C++ when the library is there, delta_state_lists otherwise. Same lists (tests/net_codec_selftest
			# compares them). Hidden entries are skipped inside, with no copy of the lists.
			var lists: Array = session._codec.delta_state(now, then, encodings, tick - baseline, session.DELTA_MASK_BITS, hidden) if session._codec != null \
				else NetDeltas.delta_state_lists(now, then, encodings, tick - baseline, hidden)
			if not lists.is_empty():
				var unchanged: bool = (lists[0] as Array).size() == 1 + ceili(now.size() / float(session.DELTA_MASK_BITS))
				if from_entity:
					lists[0][0] = Vector2i(tick - baseline, from_entity.entity_id)
					unchanged = false
				return [_encode_entities(_snapshot_entry(entity.entity_id | session.DELTA_ID_BIT, lists[0], lists[1], side)), unchanged]
	return [_encode_entities(_snapshot_entry(entity.entity_id, NetDeltas.without_hidden(now, hidden), entity.state.get_state_encodings(), side)), false]


## Groups encoded entities into parts of at most SNAPSHOT_PART_BYTES (a bigger one goes alone), with each chunk's entity id in ids. Always at
## least one part, so an empty snapshot still arrives; at most [constant NetworkSessionSingleton.MAX_SNAPSHOT_PARTS], and at most max_bytes of entities in all
## (0: no limit; the first always goes). Entities that don't fit are left out, and their ids put in left_out: the next snapshot sends
## them first.
func cut_into_parts(chunks: Array[PackedByteArray], ids: PackedInt32Array, left_out: Dictionary = {}, max_bytes := 0) -> Array[NetworkSessionSingleton.SnapshotPart]:
	var parts: Array[NetworkSessionSingleton.SnapshotPart] = []
	var part := NetworkSessionSingleton.SnapshotPart.new()
	var total := 0
	for i in chunks.size():
		var chunk := chunks[i]
		if max_bytes > 0 and total > 0 and total + chunk.size() > max_bytes:
			for k in range(i, chunks.size()):
				left_out[ids[k]] = true
			break
		total += chunk.size()
		if not part.ids.is_empty() and part.bytes.size() + chunk.size() > session.SNAPSHOT_PART_BYTES:
			if parts.size() + 1 >= session.MAX_SNAPSHOT_PARTS:
				# No part left. Putting the rest in the last one made a packet of hundreds of KB, cut into ENet fragments: one lost
				# fragment lost it all, its entities were never acknowledged, so they went in full again every snapshot and were lost
				# again (a joining client of the 300-pawn mass battle never got about 150 pawns).
				for k in range(i, chunks.size()):
					left_out[ids[k]] = true
				break
			parts.append(part)
			part = NetworkSessionSingleton.SnapshotPart.new()
		part.bytes.append_array(chunk)
		part.ids.append(ids[i])
	parts.append(part)
	return parts


## Server: a client says which parts of which snapshots it read. Each entity in a read part gets that tick as its baseline for this client
## if newer. Unknown parts and future ticks are ignored. It also counts for lag compensation (only moves forward).
func on_ack(peer: int, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.SERVER or not session._peers.has(peer) or not session._peers[peer].welcomed or bytes.size() < 2:
		session.stats["bad_packets"] += 1
		return
	var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
	var sent_parts: Dictionary = info.sent_parts
	var baselines: Dictionary = info.baselines
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var entries := buffer.get_u8()
	# No more entries than a real client sends, and each tick once. Without these, one packet
	# could name the same snapshot over and over and have the server go through all its entities each time.
	if entries > session.MAX_ACK_ENTRIES:
		session.stats["bad_packets"] += 1
		return
	var ticks_done := PackedInt64Array()
	for e in entries:
		if not NetPackets.has_bytes(buffer, 5):
			session.stats["bad_packets"] += 1
			return
		var tick := buffer.get_u32()
		var part_count := buffer.get_u8()
		var mask_size := ceili(part_count / 8.0)
		if not NetPackets.has_bytes(buffer, mask_size):
			session.stats["bad_packets"] += 1
			return
		var mask: PackedByteArray = buffer.get_data(mask_size)[1]
		if tick > session._driver.tick or ticks_done.has(tick):
			continue
		ticks_done.append(tick)
		info.acknowledged_snapshot = maxi(int(info.acknowledged_snapshot), tick)
		var parts: Variant = sent_parts.get(tick)
		if parts == null or (parts as Array).size() != part_count:
			continue
		for part in part_count:
			@warning_ignore("integer_division") # whole numbers on purpose: which byte
			if mask[part / 8] & (1 << (part % 8)) == 0:
				continue
			for entity_id in (parts[part] as PackedInt32Array):
				# An entity culled since that snapshot went is gone from the client, baselines and all: a late ACK mustn't bring its
				# baseline back, or the server would send a delta the client can't rebuild if it comes back into range.
				if info.known.has(entity_id) and int(baselines.get(entity_id, -1)) < tick:
					baselines[entity_id] = tick


## Server: the two timing reports for a client's next snapshot: its worst margin over the last half second and over the last 5; NO_MARGIN if
## unknown. A client silent for the short window (spectating, dead pawn) gets NO_MARGIN for both and its margins are dropped.
func margins_to_report(info: NetworkSessionSingleton.PeerRecord, tick: int) -> PackedInt32Array:
	var margins: Array = info.margins
	if not margins.is_empty() and tick - int(info.newest_input) > session._driver.ticks_at_rate(session.MARGIN_SHORT_WINDOW):
		margins.clear()
	if margins.is_empty():
		return PackedInt32Array([session.NO_MARGIN, session.NO_MARGIN])
	# The long check only counts once it covers the whole 5 seconds. A few calm packets prove nothing.
	return PackedInt32Array([margins.slice(-session.MARGIN_SHORT_WINDOW).min(), margins.min() if margins.size() >= session.MARGIN_LONG_WINDOW else session.NO_MARGIN])
