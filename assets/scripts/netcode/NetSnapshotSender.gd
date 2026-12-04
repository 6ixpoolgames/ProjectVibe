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

# The C++ builder kept from snapshot to snapshot (NetSnapshotBuilder's registry), or null before the first snapshot that can use it. Each
# entity is registered with it once, and again only when its registration changes (mark_dirty): no per-entity work per snapshot in
# GDScript, except for the few whose lists are read every snapshot (_polled) and the players' own (_owned, for missed inputs).
var _builder: Object = null
var _dirty := {} # entity id -> NetworkEntity: to register (again) at the next snapshot, in the order they were marked
var _polled := {} # entity id -> NetworkEntity: sync properties, custom state, or predicted (its input goes to other clients)
var _owned := {} # entity id -> NetworkEntity: owned by a player, whose missed inputs each snapshot reports
# WORKERS_OVERLAPPED: the snapshot whose builds are still running on workers, collected and sent at the start of the next tick's
# sending (collect_overlapped): [tick, the peers in build order]; empty with none.
var _overlapped: Array = []
var _last_handoff_usec := 0 # the last _finish_and_send's handing to ENet and flushing, for the profile's send.packets


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## This entity's registration with the kept builder needs doing (again): it's new, or its owner, prediction, replication or layout
## (store handle, encodings, hidden entries) changed. NetworkSession, NetworkEntity and TickStateComponent call it; nothing else need.
func mark_dirty(entity: NetworkEntity) -> void:
	if entity and entity.entity_id > 0:
		_dirty[entity.entity_id] = entity


## Every entity needs registering again (a server feature changed, such as default_predicted).
func mark_all_dirty() -> void:
	for entity: NetworkEntity in session.get_entities():
		mark_dirty(entity)


## An entity is gone: forgotten here and by the kept builder.
func forget(entity_id: int) -> void:
	_dirty.erase(entity_id)
	_polled.erase(entity_id)
	_owned.erase(entity_id)
	extras_sent.erase(entity_id)
	extras_changed_at.erase(entity_id)
	if _builder:
		_builder.unregister_entity(entity_id)


## Forgets every entity and the kept builder (the session ended).
func clear() -> void:
	if _builder and _builder.is_building():
		_builder.finish_kept_builds() # nothing may still read the store when it goes; the results go nowhere
	_overlapped = []
	_builder = null
	_dirty.clear()
	_polled.clear()
	_owned.clear()
	extras_sent.clear()
	extras_changed_at.clear()


# The kept builder, made the first time it can be used (the library and the C++ state store are there) with every entity registered,
# or null to build in GDScript (_build_for_peer_gd).
func _kept_builder() -> Object:
	if _builder:
		return _builder
	var store: Object = session._driver.store if session._driver else null
	if session._codec == null or not ClassDB.class_exists(&"NetSnapshotBuilder") or store == null or not ClassDB.is_parent_class(store.get_class(), &"StateStore"):
		return null
	_builder = ClassDB.instantiate(&"NetSnapshotBuilder")
	var scheduler: Object = TickJobs.get_scheduler() # the clients' builds run on its workers (NetworkSession.snapshot_build_mode)
	if scheduler:
		_builder.set_scheduler(scheduler)
	_dirty.clear()
	mark_all_dirty()
	# Clients already here: their records so far move across (from then on they live in the builder; PeerRecord keeps known).
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if info.welcomed:
			_builder.load_peer(peer, info.known, info.baselines, info.simulates, info.view_since, info.left_out, info.last_sent, info.full_sent)
			if not info.dropping:
				link_peer(peer)
	return _builder


## Server, WORKERS_OVERLAPPED: the last snapshot, built on workers while this tick ran, sent now (NetworkSession calls it at the start of
## a tick's sending, before relevancy and this tick's own snapshot). A client gone meanwhile gets nothing. Nothing when none is pending.
func collect_overlapped() -> void:
	if _overlapped.is_empty() or _builder == null:
		_overlapped = []
		return
	var peers: PackedInt64Array = _overlapped[1]
	_overlapped = []
	var totals := _finish_and_send(peers)
	session.stats["entities_left_out"] = int(session.stats.get("entities_left_out", 0)) + totals[0]
	session.stats["entities_not_due"] = int(session.stats.get("entities_not_due", 0)) + totals[1]
	session.stats["entities_without_room"] = int(session.stats.get("entities_without_room", 0)) + totals[2]
	session.stats["snapshots_sent"] += totals[3]
	session.stats["snapshot_bytes"] += totals[4]


# The builds finished and sent: straight to ENet from C++ for every linked client (link_peer), unless a packet_filter must see each
# packet; the rest through NetworkSession.send_snapshot_parts. ENet is flushed once after. [skipped unchanged, not due, left out for
# room, snapshots sent, entity bytes].
func _finish_and_send(peers: PackedInt64Array) -> PackedInt64Array:
	_last_handoff_usec = 0
	if session.packet_filter != null: # each packet through the filter (packed there, on the main thread, if packing is on)
		return _send_results(peers, _builder.finish_kept_builds())
	var out: Array = _builder.send_kept_builds()
	_last_handoff_usec = (_builder.get_last_send_timing() as PackedInt64Array)[1]
	var sent_direct: PackedInt64Array = out[0]
	var totals := sent_direct.slice(0, 5)
	if sent_direct[5] > 0:
		session.stats["bytes_sent"] += sent_direct[6]
		session.stats["packets_sent"] += sent_direct[5]
		session.stats["largest_packet_sent"] = maxi(session.stats["largest_packet_sent"], sent_direct[7])
		session.stats["snapshot_parts_direct"] = int(session.stats.get("snapshot_parts_direct", 0)) + sent_direct[5]
		var flush_started := Time.get_ticks_usec()
		session.flush_sends()
		var flush_usec := Time.get_ticks_usec() - flush_started
		_last_handoff_usec += flush_usec
		if session._driver.profile_enabled: # the part of send.packets that's ENet compressing and sending (send.flush)
			session._driver.profile[&"send.flush"] = int(session._driver.profile.get(&"send.flush", 0)) + flush_usec
	for entry: Array in out[1]: # clients not linked (no ENet connection): sent as before
		var one := _send_results(PackedInt64Array([entry[0]]), [entry[1]])
		for k in 5:
			totals[k] += one[k]
	return totals


## Server: a welcomed client's ENet connection, so the kept builder can hand its snapshots to ENet itself (NetworkSession calls it at
## the welcome). Nothing without the kept builder or ENet.
func link_peer(peer: int) -> void:
	if _builder == null:
		return
	var enet_peer: Object = session.enet_peer_of(peer)
	if enet_peer:
		_builder.link_peer(peer, enet_peer)


## Server: nothing more goes to this client from the kept builder (it's being dropped).
func unlink_peer(peer: int) -> void:
	if _builder:
		_builder.unlink_peer(peer)


# The builds' results, in the order of peers, handed to ENet (a client gone has an empty result, or no record): [skipped unchanged,
# not due, left out for room, snapshots sent, entity bytes].
func _send_results(peers: PackedInt64Array, results: Array) -> PackedInt64Array:
	var totals := PackedInt64Array([0, 0, 0, 0, 0])
	for i in mini(peers.size(), results.size()):
		var built: Dictionary = results[i]
		var info: NetworkSessionSingleton.PeerRecord = session._peers.get(peers[i])
		if built.is_empty() or info == null or not info.welcomed:
			continue
		totals[0] += int(built["skipped_unchanged"])
		totals[1] += int(built["not_due"])
		totals[2] += int(built["left_out"])
		totals[3] += 1
		totals[4] += int(built["entity_bytes"])
		session.send_snapshot_parts(peers[i], built["packets"], built.get("packed", []))
	return totals


## The kept builder, or null: one is kept once a snapshot could use it (the library and the C++ state store are there).
func get_kept_builder() -> Object:
	return _builder


## A client was told of an entity (NetRelevancy.introduce): its snapshot records in the kept builder hear of it.
func peer_knows(peer: int, entity_id: int) -> void:
	if _builder:
		_builder.peer_know(peer, entity_id)


## An entity was removed from a client's machine (NetRelevancy._cull_for): its snapshot records in the kept builder forget it.
func peer_culled(peer: int, entity_id: int, tick: int) -> void:
	if _builder:
		_builder.peer_cull(peer, entity_id, tick)


## A client is gone: its snapshot records in the kept builder go too.
func forget_peer(peer: int) -> void:
	if _builder:
		_builder.remove_peer(peer)


## Registers with the kept builder the entities marked since it last did, in the session's entity order (registration order is snapshot
## order). The snapshot does it first, and relevancy before it asks the builder.
func register_dirty() -> void:
	if _dirty.is_empty() or _builder == null:
		return
	for entity_id: int in _dirty:
		var entity: NetworkEntity = _dirty[entity_id]
		if not is_instance_valid(entity) or session.get_entity(entity_id) != entity:
			continue
		var state := entity.state
		var predicted := entity.is_predicted or session.default_predicted
		if state == null: # never in a snapshot (no store row), but relevancy still counts it
			_builder.register_entity(entity_id, -1, entity.owner_peer, predicted, entity.is_replicated, [], PackedInt32Array(), PackedInt32Array(), [],
				entity.kind, entity.get_parent(), entity.always_relevant)
			_polled.erase(entity_id)
			_owned.erase(entity_id)
			continue
		_builder.register_entity(entity_id, state.get_store_handle(), entity.owner_peer, predicted, entity.is_replicated,
			state.get_state_encodings(), state.get_hidden_entries(true), state.get_hidden_entries(false), _side_lists(entity, session._driver.tick),
			entity.kind, entity.get_parent(), entity.always_relevant)
		if state.has_side_values() or predicted:
			_polled[entity_id] = entity
		else:
			_polled.erase(entity_id)
		if entity.owner_peer != 0:
			_owned[entity_id] = entity
		else:
			_owned.erase(entity_id)
	_dirty.clear()


## Server: sends the world to every client, with a note for each on how its input is arriving, for time dilation.
func send(tick: int) -> void:
	# With no welcomed client nothing is gathered or encoded. Recording for rollback and lag compensation is TickStateComponent's and carries on;
	# a client that joins later gets a full snapshot at the next snapshot tick.
	if not session._has_welcomed_peer():
		return
	var anyone_due := false # staggered, some ticks may have nobody (fewer clients than ticks in the interval)
	for peer: int in session._peers:
		var record: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if record.welcomed and session.snapshot_due(record, tick):
			anyone_due = true
			break
	if not anyone_due:
		return
	var profiling: bool = session._driver.profile_enabled
	var mark := Time.get_ticks_usec() if profiling else 0
	# Each client gets each entity's changes since its baseline: the newest snapshot whose part holding that entity it acknowledged (_on_ack).
	# An encoding is made once per entity and baseline and shared. Entities are encoded one by one and cut into parts (SNAPSHOT_PART_BYTES), each
	# its own packet with the same tick; which entities went in which part is kept per client, so an ACK can say which arrived.
	# With the kept C++ builder (NetSnapshotBuilder), the entities are registered with it and it picks this snapshot's itself; GDScript
	# only reads the lists of those whose lists change (sync properties, custom state, a predicted entity's input).
	var builder: Object = _kept_builder()
	var prepared := _prepare_snapshot(tick, builder)
	var in_snapshot: Array[NetworkEntity] = prepared[0]
	var lists_of: Dictionary = prepared[1]
	var missed_by_peer: Dictionary = prepared[2]
	var server_features := 0
	for i in session.SERVER_FEATURES.size():
		if session.get(session.SERVER_FEATURES[i]):
			server_features |= 1 << i
	session.stats["snapshots_encoded"] += 1
	# The server's load, the same for every client and part, worked out once.
	var load_byte := clampi(roundi(session._driver.load_average * 100.0), 0, 255)
	# Per snapshot as they really go: every snapshot interval of ticks (30 ticks at a rate of 20 gives every 2 ticks, 15 a second).
	var budget: int = roundi(float(session.snapshot_bytes_per_second) * session.get_snapshot_interval() / session._driver.get_tick_rate()) if session.snapshot_bytes_per_second > 0 else 0
	if profiling:
		mark = session._profile_part(&"send.gather", mark)
	# Each client's snapshot in one C++ call (NetSnapshotBuilder) when the library and the C++ state store are there; else in GDScript,
	# its twin (_build_for_peer_gd), which gives the same packets.
	if builder:
		_begin_kept(builder, tick)
	if profiling:
		mark = session._profile_part(&"send.builder", mark)
	var build_usec := 0
	var packets_usec := 0
	var skipped := 0
	var not_due := 0
	var without_room := 0
	var sent := 0
	var entity_bytes := 0
	# With workers (NetworkSession.snapshot_build_mode), each client's build is a request, all started together after the loop.
	var on_workers := builder != null and session.snapshot_build_mode != NetworkSessionSingleton.SnapshotBuildMode.MAIN_THREAD
	var requests: Array = []
	var request_peers := PackedInt64Array()
	# GDScript's encodings, shared between clients. Key: (entity id, baseline tick, whether the client simulates it); baseline -1 is
	# "in full". Holds [bytes, unchanged].
	var encoded: Dictionary = {}
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or not session.snapshot_due(info, tick):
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
		if on_workers:
			requests.append([peer, budget, header.data_array, viewer, info.has_view, info.view_yaw, info.acknowledged_snapshot >= 0])
			request_peers.append(peer)
			continue
		var build_started := Time.get_ticks_usec() if profiling else 0
		var built: Dictionary
		if builder:
			# Its records are the kept builder's (baselines, what went when, which part held what), updated there.
			built = builder.build_for_kept_peer(peer, budget, header.data_array, viewer, info.has_view, info.view_yaw, info.acknowledged_snapshot >= 0)
			without_room += int(built["left_out"])
		else:
			var full_sent: Dictionary = info.full_sent if info.acknowledged_snapshot >= 0 else {}
			built = _build_for_peer_gd(peer, info, tick, in_snapshot, lists_of, encoded, budget, header.data_array, viewer, full_sent)
			info.left_out = built["left_out"]
			without_room += info.left_out.size()
			# Which entities went in which part, for this client's ACKs; older snapshots than a baseline may use are forgotten.
			var sent_parts: Dictionary = info.sent_parts
			sent_parts[tick] = built["part_ids"]
			for old_tick: int in sent_parts.keys():
				if old_tick < tick - session.DELTA_MAX_BASELINE_AGE:
					sent_parts.erase(old_tick)
		if profiling:
			build_usec += Time.get_ticks_usec() - build_started
		skipped += int(built["skipped_unchanged"])
		not_due += int(built["not_due"])
		sent += 1 # one per client, with the bytes it carries below
		entity_bytes += int(built["entity_bytes"])
		var send_started := Time.get_ticks_usec() if profiling else 0
		session.send_snapshot_parts(peer, built["packets"])
		if profiling:
			packets_usec += Time.get_ticks_usec() - send_started
	if on_workers and not requests.is_empty():
		var build_started := Time.get_ticks_usec() if profiling else 0
		builder.start_kept_builds(requests)
		if session.snapshot_build_mode == NetworkSessionSingleton.SnapshotBuildMode.WORKERS_OVERLAPPED:
			_overlapped = [tick, request_peers] # sent at the start of the next tick's sending
		else:
			# The main thread runs what's left, waits, then hands the parts to ENet (one profile part: in C++ they're one call).
			var totals := _finish_and_send(request_peers)
			if profiling:
				build_usec += Time.get_ticks_usec() - build_started - _last_handoff_usec
				packets_usec += _last_handoff_usec
			skipped += totals[0]
			not_due += totals[1]
			without_room += totals[2]
			sent += totals[3]
			entity_bytes += totals[4]
	session.stats["entities_left_out"] = int(session.stats.get("entities_left_out", 0)) + skipped
	session.stats["entities_not_due"] = int(session.stats.get("entities_not_due", 0)) + not_due
	session.stats["entities_without_room"] = int(session.stats.get("entities_without_room", 0)) + without_room
	session.stats["snapshots_sent"] += sent
	session.stats["snapshot_bytes"] += entity_bytes
	# The per-client loop's parts: building (C++ or its twin), handing packets to ENet, and the rest (header, viewer, records).
	if profiling:
		var profile: Dictionary = session._driver.profile
		profile[&"send.build_peers"] = int(profile.get(&"send.build_peers", 0)) + build_usec
		profile[&"send.packets"] = int(profile.get(&"send.packets", 0)) + packets_usec
		profile[&"send.peer_other"] = int(profile.get(&"send.peer_other", 0)) + Time.get_ticks_usec() - mark - build_usec - packets_usec


# What a snapshot needs before any client's: [in_snapshot, lists_of, missed_by_peer]. With the kept builder, the entities marked since
# the last snapshot are registered and the lists that change are read and handed to it (in_snapshot and lists_of stay empty: the builder
# picks the entities itself); without it, every entity in this snapshot and its lists (lists_of: entity id -> [sync values, sync
# encodings, input values, input encodings, custom values]). missed_by_peer: each player's missed inputs, for its header.
func _prepare_snapshot(tick: int, builder: Object) -> Array:
	var in_snapshot: Array[NetworkEntity] = []
	var lists_of: Dictionary = {}
	var missed_by_peer: Dictionary = {}
	if builder:
		register_dirty()
		for entity_id: int in _polled:
			var entity: NetworkEntity = _polled[entity_id]
			if session._is_in_snapshot(entity, tick):
				var side := _side_lists_noting_changes(entity, tick)
				builder.set_side(entity_id, side, int(extras_changed_at.get(entity_id, tick)))
		for entity_id: int in _owned:
			var entity: NetworkEntity = _owned[entity_id]
			missed_by_peer[entity.owner_peer] = int(missed_by_peer.get(entity.owner_peer, 0)) + entity.missed_inputs
		return [in_snapshot, lists_of, missed_by_peer]
	for entity: NetworkEntity in session.get_entities():
		if session._is_in_snapshot(entity, tick):
			in_snapshot.append(entity)
		missed_by_peer[entity.owner_peer] = int(missed_by_peer.get(entity.owner_peer, 0)) + entity.missed_inputs
	# Each entity's server-only values (sync and custom) as sent now, and the tick they last changed, and its lists beside the state,
	# gathered once a snapshot for every client's encodings of it (entity_bytes).
	for entity: NetworkEntity in in_snapshot:
		lists_of[entity.entity_id] = _side_lists_noting_changes(entity, tick)
	return [in_snapshot, lists_of, missed_by_peer]


# This snapshot on the kept builder: its settings, and its entities from the registry (those replicated with a row this tick).
func _begin_kept(builder: Object, tick: int) -> void:
	builder.begin_registered(session._codec, session._driver.store, tick, session.delta_snapshots_enabled, session.DELTA_MAX_BASELINE_AGE,
		session.skip_unchanged_entities, session.unchanged_refresh_ticks, session.SNAPSHOT_PART_BYTES, session.MAX_SNAPSHOT_PARTS,
		session.DELTA_ID_BIT, session.DELTA_MASK_BITS)
	builder.set_send_rates(session.send_rate_near_distance, session.send_rate_far_distance, session.slowest_send_interval,
		session.get_snapshot_interval())
	builder.set_unacked_full_ticks(session.unacked_full_baseline_ticks)
	builder.set_like_entity_deltas(session.deltas_from_like_entities)
	builder.set_pack_parts(session.pack_packets and session._codec != null) # packed in the build jobs (send_kept_builds)


# An entity's lists beside its state for this snapshot ([method _side_lists]), noting in extras_changed_at the tick its sync and custom
# values last changed: an entity is left out of a client's snapshot only if these didn't change since its baseline either.
func _side_lists_noting_changes(entity: NetworkEntity, tick: int) -> Array:
	var extras := [entity.state.get_sync_values(), entity.state.get_custom_values(tick)]
	var sent: Variant = extras_sent.get(entity.entity_id)
	if sent == null or sent != extras:
		extras_sent[entity.entity_id] = extras
		extras_changed_at[entity.entity_id] = tick
	return _side_lists(entity, tick, extras[0], extras[1])


# A C++ builder for one snapshot of these entities, added one by one, or null when the library or the C++ state store isn't there. The
# tests compare it with _build_for_peer_gd on cases made by hand (an entity may be added more than once).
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
	# Who simulates each entity is noted for all of them first, as the C++ builder's entity pass does, so a like-entity choice below
	# sees every entity as this snapshot leaves it. Its baseline holds what this client was sent then: after a change of owner it lacks
	# entries it now gets, so in full, and no baseline from before the change is used afterwards, even one acknowledged later.
	for entity: NetworkEntity in in_snapshot:
		if info.known.has(entity.entity_id):
			var simulating: bool = entity.is_predicted or session.default_predicted or entity.owner_peer == peer
			if info.simulates.get(entity.entity_id, simulating) != simulating:
				info.view_since[entity.entity_id] = tick
			info.simulates[entity.entity_id] = simulating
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
		# Unchanged since its baseline by the store's own record (last_change_tick), the baseline row still held: left out without
		# encoding it, as it would be below once encoded. Twin of NetSnapshotBuilder's.
		if baseline >= 0 and not unacked and session.skip_unchanged_entities and not simulates and tick - baseline < session.unchanged_refresh_ticks \
				and int(extras_changed_at.get(entity.entity_id, tick)) <= baseline:
			var store: Object = entity.state.get_store()
			var handle := entity.state.get_store_handle()
			if store and store.last_change_tick(handle) <= baseline and store.has_row(handle, baseline):
				skipped += 1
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
		if _builder:
			_builder.peer_ack(peer, tick, part_count, mask) # its records are there
		else:
			apply_ack(info, tick, part_count, mask)


## One entry of a client's ACK, for its PeerRecord (the GDScript path; the kept builder's peer_ack is its twin): each entity in a part it
## read, still known to it, takes that tick as its baseline if newer. A tick it wasn't sent, or a part count that doesn't match, does
## nothing.
func apply_ack(info: NetworkSessionSingleton.PeerRecord, tick: int, part_count: int, mask: PackedByteArray) -> void:
	var parts: Variant = info.sent_parts.get(tick)
	if parts == null or (parts as Array).size() != part_count:
		return
	var baselines: Dictionary = info.baselines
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
