## Written by Claude (claude-opus-5-5), 2026-11-07: quick headless checks of NetworkSession that need no real connection. From the audit of
## 6df1464: world messages don't outlive a session, an entity whose only state is save_state() data still goes in snapshots, and the
## named actions are part of the content hash and frozen while online. net_selftest covers real connections.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/netcode/tests/net_session_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const TestActions := preload("res://assets/scripts/controllers/tests/input_actions_for_tests.gd")


## An entity whose only rollback state is what save_state returns: no state list at all.
class CustomOnly extends Node:
	var counter := 0

	func save_state() -> Dictionary:
		return {"counter": counter}

	func load_state(saved: Dictionary) -> void:
		counter = saved.get("counter", 0)

	func _tick_simulate(_dt: float, _tick: int) -> void:
		counter += 1


func _ready() -> void:
	print("--- Network session self-test (no connections) ---")
	_test_world_messages_end_with_the_session()
	await _test_custom_only_entity_is_in_snapshots()
	_test_actions_in_the_content_hash()
	_test_actions_frozen_online()
	await _test_sync_only_entity_is_in_snapshots() # Claude 2026-11-16 (networking T1.0)
	await _test_no_snapshots_without_clients()
	_test_acknowledgements() # Claude 2026-11-16
	await _test_delta_round_trip() # Claude 2026-11-16 (audit double-check)
	await _test_kept_builder() # Claude 2026-12-04 (C5)
	await _test_build_modes() # Claude 2026-12-04 (C5 step D)
	await _test_staggered_snapshots() # Claude 2026-12-05 (N1)
	await _test_empty_until_first_ack() # Claude 2026-12-07 (C11)
	_test_cut_into_parts() # Claude 2026-11-16 (audit double-check)
	_test_unusable_inputs_dont_count()
	_test_snapshot_lists_must_fit() # Claude 2026-11-16 (networking N4)
	_test_redundancy_follows_loss() # Claude 2026-11-30 (netcode GDScript pass)
	_test_flood_disconnects()
	_test_packed_limits() # Claude 2026-12-05 (N1 review)
	await _test_velocity_worked_out_for_followers()
	_test_introductions() # Claude 2026-11-30 (spawns spread out)
	_test_client_builds_capped() # Claude 2026-11-30
	_test_queued_despawn_forgets_baselines() # Claude 2026-12-05 (N1 review)
	_test_like_delta_after_its_despawn() # Claude 2026-12-06 (C7)
	_test_drawing_clock_follows_a_slow_server() # Claude 2026-12-06 (C7)
	_test_snapshots_kept_while_settling() # Claude 2026-12-06 (C7)
	_test_server_needs_library() # Claude 2026-12-05 (C6)
	_test_native_follow_owner_changes() # Claude 2026-12-05 (RemoteFollower)
	_test_native_follow_lost_node() # Claude 2026-12-05 (N1 review)
	_test_relevancy() # Claude 2026-11-30 (relevancy)
	_test_match_start_barrier() # Claude 2026-12-03 (the loading barrier)
	_test_client_held_by_server() # Claude 2026-12-03
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


# Claude 2026-11-16 (wider audit): a port from this run's own range (NetRun.first_port), one further each time. It was a random port,
# which another program, or another test run, might already have.
var _port := NetRun.first_port() + 40
func _next_port() -> int:
	_port += 1
	return _port


func _test_world_messages_end_with_the_session() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	session._mode = NetworkSessionSingleton.Mode.CLIENT # pretend, so the message is accepted the way a client accepts it
	var message := PackedByteArray([NetPackets.Type.WORLD_MESSAGE, 1, 2, 3, 4, 9])
	session.channels.on_world_message(1, message)
	_check(session.channels.world_inbox.size() == 1, "(a world message from the server is waiting)")
	session.leave()
	_check(session.channels.world_inbox.is_empty(), "leaving the session throws away world messages still waiting")
	_check(not session.is_client() and not session.is_server(), "(and the session is offline again)")


func _test_custom_only_entity_is_in_snapshots() -> void:
	var root := CustomOnly.new()
	root.name = "CustomOnly"
	var state := TickStateComponent.new()
	state.name = "TickState"
	root.add_child(state)
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	add_child(root)
	for i in 4:
		await get_tree().physics_frame
	var recorded: int = TickDriver.tick - 1
	_check(state.has_state(recorded) and state.get_state_values(recorded).is_empty(), "(it recorded a tick, with an empty state list)")
	_check(state.get_custom_values(recorded).size() == 1, "(and one piece of save_state data)")
	_check(NetworkSession._is_in_snapshot(entity, recorded), "an entity whose only state is save_state data goes in snapshots")
	_check(not NetworkSession._is_in_snapshot(entity, TickDriver.tick + 100), "a tick it didn't record leaves it out, as for a paused entity")
	entity.is_replicated = false
	_check(not NetworkSession._is_in_snapshot(entity, recorded), "and an entity that isn't replicated is left out")
	root.free()


# Claude 2026-11-16 (networking T1.0): an entity whose only networked value is a sync property (a score, say). N3 in the networking assessment: it used to
# record nothing, so it never went into a snapshot.
class SyncOnly extends Node:
	var score := 0


func _test_sync_only_entity_is_in_snapshots() -> void:
	var root := SyncOnly.new()
	root.name = "SyncOnly"
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.sync_properties = ["score"]
	root.add_child(state)
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	add_child(root)
	for i in 4:
		await get_tree().physics_frame
	var recorded: int = TickDriver.tick - 1
	_check(state.has_state(recorded) and state.get_state_values(recorded).is_empty(), "an entity with only sync properties records its ticks, with an empty state list")
	_check(NetworkSession._is_in_snapshot(entity, recorded), "so it goes in snapshots, carrying its sync values")
	root.free()


# Claude 2026-11-16 (networking T1.0): N1: a host with nobody connected gathers and encodes nothing.
func _test_no_snapshots_without_clients() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var error := session.host(_next_port())
	_check(error == OK, "(hosting, with nobody connected)")
	var before: int = session.stats["snapshots_encoded"]
	for i in 12:
		await get_tree().physics_frame
	_check(session.stats["snapshots_encoded"] == before and not session._has_welcomed_peer(), "a host with no client encodes no snapshots")
	session._peers[999] = session._new_peer(true)
	_check(session._has_welcomed_peer(), "(and one welcomed client is enough to start)")
	session._peers.erase(999)
	session.leave()


# Claude 2026-11-16 (per-part acknowledgements; began as the owner's question about a client with no pawn): a client says which parts of
# a snapshot it read in an ACK of its own. Every entity that was in a part it read gets that tick as its baseline for that client;
# entities in a part it didn't read keep theirs. An older tick never moves a baseline back, a tick from the future is ignored, and a
# broken ACK counts as a bad packet. The lag compensation number moves forward as before.
func _test_acknowledgements() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(_next_port()) == OK, "(hosting, for acknowledgements)")
	var now: int = TickDriver.tick
	session._peers[998] = session._new_peer(true)
	session._peers[998].sent_parts = {now - 4: [PackedInt32Array([7, 8]), PackedInt32Array([9])], now - 10: [PackedInt32Array([7, 8, 9])]}
	session._peers[998].known = {7: true, 8: true, 9: true} # Claude 2026-12-01: an ACK only counts for entities the client knows
	# One tick's entry: the tick, its part count, a bit per part read.
	var ack := func(tick: int, part_count: int, read_bits: int) -> PackedByteArray:
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.ACK)
		buffer.put_u8(1)
		buffer.put_u32(tick)
		buffer.put_u8(part_count)
		buffer.put_u8(read_bits)
		return buffer.data_array
	session.snapshot_sender.on_ack(998, ack.call(now - 4, 2, 0b01))
	var baselines: Dictionary = session._peers[998].baselines
	_check(baselines.get(7) == now - 4 and baselines.get(8) == now - 4 and not baselines.has(9), "an ACK of part 0 gives that part's entities that tick as their baseline, and not the others'")
	_check(session._peers[998].acknowledged_snapshot == now - 4, "and counts for lag compensation")
	session.snapshot_sender.on_ack(998, ack.call(now - 10, 1, 0b1))
	_check(baselines.get(7) == now - 4 and baselines.get(9) == now - 10 and session._peers[998].acknowledged_snapshot == now - 4,
		"an older tick fills in what had none, never moves one back, and doesn't move lag compensation back")
	session.snapshot_sender.on_ack(998, ack.call(now + 500, 1, 0b1))
	_check(session._peers[998].acknowledged_snapshot == now - 4, "a tick from the future is ignored")
	var bad_before: int = session.stats["bad_packets"]
	session.snapshot_sender.on_ack(998, PackedByteArray([NetPackets.Type.ACK, 1, 0, 0]))
	_check(session.stats["bad_packets"] == bad_before + 1, "a broken one counts as a bad packet")
	# Claude 2026-11-16 (audit double-check): the limits on one ACK packet.
	session._peers[998].sent_parts[now - 2] = [PackedInt32Array([20]), PackedInt32Array([21])]
	session._peers[998].known.merge({20: true, 21: true})
	var twice := NetPackets.new_buffer()
	twice.put_u8(NetPackets.Type.ACK)
	twice.put_u8(2)
	for read_bits: int in [0b01, 0b10]: # the same tick two times, a different part each
		twice.put_u32(now - 2)
		twice.put_u8(2)
		twice.put_u8(read_bits)
	session.snapshot_sender.on_ack(998, twice.data_array)
	_check(baselines.get(20) == now - 2 and not baselines.has(21), "a tick named twice in one ACK is read once")
	var too_many := NetPackets.new_buffer()
	too_many.put_u8(NetPackets.Type.ACK)
	too_many.put_u8(NetworkSessionSingleton.MAX_ACK_ENTRIES + 1)
	for i in NetworkSessionSingleton.MAX_ACK_ENTRIES + 1:
		too_many.put_u32(now - 2)
		too_many.put_u8(2)
		too_many.put_u8(0b10)
	bad_before = session.stats["bad_packets"]
	session.snapshot_sender.on_ack(998, too_many.data_array)
	_check(session.stats["bad_packets"] == bad_before + 1 and not baselines.has(21), "an ACK naming more ticks than a client ever sends is refused whole")
	# Claude 2026-11-16 (wider audit): the timing a client is told. One that stopped sending inputs is told nothing, not its last margins.
	var sender := session._new_peer(true)
	sender.margins = [4, 2, 3]
	sender.newest_input = now + 2
	_check(session.snapshot_sender.margins_to_report(sender, now)[0] == 2, "timing report: a client sending inputs is told its worst recent margin")
	_check(session.snapshot_sender.margins_to_report(sender, now + 200) == PackedInt32Array([NetworkSessionSingleton.NO_MARGIN, NetworkSessionSingleton.NO_MARGIN]) and sender.margins.is_empty(),
		"timing report: one whose inputs stopped is told nothing, and its old margins are dropped")
	# The client side: parts read are gathered into one ACK a tick.
	session.snapshot_receiver.acks_to_send.clear()
	session.snapshot_receiver.note_part_read(300, 0, 10)
	session.snapshot_receiver.note_part_read(300, 9, 10)
	var entry: NetworkSessionSingleton.PartsRead = session.snapshot_receiver.acks_to_send.get(300)
	_check(entry != null and entry.part_count == 10 and entry.bits == PackedByteArray([1, 2]), "a client notes each part it read as a bit (%s)" % (str(entry.bits) if entry else "none"))
	session.snapshot_receiver.acks_to_send.clear()
	session._peers.erase(998)
	session.leave()


# Claude 2026-11-16 (audit double-check): the delta encoder and decoder, checked directly (before, only whole networked games used
# them). An entity with 33 values, so its changes need two masks of 30: a change in entry 29 is the first mask's last bit, entry 30
# the second mask's first. v30 is a Vector3, to show a changed value keeps its own entry's encoding.
class ManyValues extends Node3D: # a Node3D so it has a position, for the send-rate cases
	var v00 := 0
	var v01 := 0
	var v02 := 0
	var v03 := 0
	var v04 := 0
	var v05 := 0
	var v06 := 0
	var v07 := 0
	var v08 := 0
	var v09 := 0
	var v10 := 0
	var v11 := 0
	var v12 := 0
	var v13 := 0
	var v14 := 0
	var v15 := 0
	var v16 := 0
	var v17 := 0
	var v18 := 0
	var v19 := 0
	var v20 := 0
	var v21 := 0
	var v22 := 0
	var v23 := 0
	var v24 := 0
	var v25 := 0
	var v26 := 0
	var v27 := 0
	var v28 := 0
	var v29 := 0
	var v31 := 0
	var v32 := 0
	var v30 := Vector3.ZERO


func _test_delta_round_trip() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var root := ManyValues.new()
	root.name = "ManyValues"
	var state := TickStateComponent.new()
	state.name = "TickState"
	var names: Array[String] = []
	for i in 33:
		names.append("v%02d" % i)
	state.state_properties = names
	root.add_child(state)
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	add_child(root)
	entity.entity_id = 9003
	# Claude 2026-12-04: a second entity of the same kind, for deltas from a like entity (NetworkSession.deltas_from_like_entities).
	var like_root := ManyValues.new()
	like_root.name = "LikeValues"
	var like_state := TickStateComponent.new()
	like_state.name = "TickState"
	like_state.state_properties = names
	like_root.add_child(like_state)
	var like := NetworkEntity.new()
	like.name = "NetworkEntity"
	like_root.add_child(like)
	add_child(like_root)
	like.entity_id = 9004
	like.kind = 77
	entity.kind = 77
	like_root.v05 = 3 # it differs from the first in one value
	for i in 3:
		await get_tree().physics_frame
	var first: int = TickDriver.tick - 1
	root.v02 = 5
	root.v29 = 7
	root.v30 = Vector3(1, 2, 3)
	root.v32 = -4
	for i in 2:
		await get_tree().physics_frame
	var second: int = TickDriver.tick - 1
	for i in 2:
		await get_tree().physics_frame
	var third: int = TickDriver.tick - 1
	_check(state.has_state(first) and state.has_state(second) and state.has_state(third) and state.get_state_values(first).size() == 33, "(delta: three ticks recorded, 33 values each)")

	# The server's side: the changes between two ticks, encoded and read back as a client reads a snapshot.
	var decode := func(bytes: PackedByteArray) -> Array:
		var parsed: Variant = session._codec.read_world(bytes, 0, 1) if session._codec != null else NetPackets.read_world(NetPackets.reader(bytes), 1)
		return parsed[0] if parsed is Array and parsed.size() == 1 else []
	var none := PackedInt32Array()
	var item: Array = decode.call(session.snapshot_sender.entity_bytes(entity, second, first, none)[0]) # Claude 2026-11-30: _entity_bytes, was _delta_entity_bytes
	_check(item.size() > 1 and item[0] & NetworkSessionSingleton.DELTA_ID_BIT and item[0] & ~NetworkSessionSingleton.DELTA_ID_BIT == 9003, "delta: the entity's id carries the delta bit")
	var delta: Array = item[1] if item.size() > 1 else []
	_check(delta.size() == 3 + 4 and delta[0] == second - first, "delta: ticks back, two masks, then the four changed values (%s)" % str(delta))
	_check(delta.size() > 2 and delta[1] == (1 << 2) | (1 << 29) and delta[2] == (1 << 0) | (1 << 2), "delta: entries 2 and 29 in the first mask, 30 and 32 in the second")

	# The client's side: with the baseline it kept, the full list comes back; without it, nothing. Claude 2026-12-05: both with the
	# C++ decoder (ClientSnapshotDecoder) and without it (GDScript, the backup).
	var native_before := session.use_native_encoding
	for native: bool in [true, false]:
		session.use_native_encoding = native
		session.snapshot_receiver.clear_baselines()
		var which := " (C++)" if native else " (GDScript)"
		_check(session.snapshot_receiver.rebuild_from_delta(entity, second, delta) == null, "delta: a client without the baseline can't rebuild it" + which)
		session.snapshot_receiver.keep_baseline(9003, first, state.get_state_values(first))
		var rebuilt: Variant = session.snapshot_receiver.rebuild_from_delta(entity, second, delta)
		_check(rebuilt != null and rebuilt == state.get_state_values(second), "delta: with the baseline, the client rebuilds exactly what the server had" + which)
		var unchanged_made: Array = session.snapshot_sender.entity_bytes(entity, third, second, none)
		var unchanged: Array = decode.call(unchanged_made[0])
		session.snapshot_receiver.keep_baseline(9003, second, state.get_state_values(second))
		_check(unchanged.size() > 1 and unchanged[1].size() == 3 and session.snapshot_receiver.rebuild_from_delta(entity, third, unchanged[1]) == state.get_state_values(third),
			"delta: nothing changed is ticks back and two empty masks, and rebuilds as the baseline" + which)
		_check(unchanged_made[1] and not session.snapshot_sender.entity_bytes(entity, second, first, none)[1], "and is marked unchanged, so a snapshot can leave it out; a real change isn't")

	session.use_native_encoding = native_before
	session.snapshot_receiver.keep_baseline(9003, first, state.get_state_values(first))

	# Claude 2026-11-30 (replication conditions): entries a client isn't sent are never a change, and missing in full.
	var hidden := PackedInt32Array([2, 30])
	var hidden_delta: Array = decode.call(session.snapshot_sender.entity_bytes(entity, second, first, hidden)[0])[1]
	_check(hidden_delta.size() == 3 + 2 and hidden_delta[1] == (1 << 29) and hidden_delta[2] == (1 << 2), "hidden entries: left out of a delta, only 29 and 32 sent (%s)" % str(hidden_delta))
	var hidden_full: Array = decode.call(session.snapshot_sender.entity_bytes(entity, second, -1, hidden)[0])
	_check(hidden_full.size() > 1 and not (hidden_full[0] & NetworkSessionSingleton.DELTA_ID_BIT) and is_same(hidden_full[1][2], TickStateComponent.MISSING)
		and is_same(hidden_full[1][30], TickStateComponent.MISSING) and hidden_full[1][32] == -4, "hidden entries: missing in a full entry, the rest as they are")

	# A delta that doesn't fit is refused, not half applied.
	_check(session.snapshot_receiver.rebuild_from_delta(entity, second, delta.slice(0, delta.size() - 1)) == null, "delta: a value missing: refused")
	_check(session.snapshot_receiver.rebuild_from_delta(entity, second, delta + [1]) == null, "delta: a value too many: refused")
	_check(session.snapshot_receiver.rebuild_from_delta(entity, second, [second - first, 0]) == null, "delta: a mask missing: refused")
	_check(session.snapshot_receiver.rebuild_from_delta(entity, second, [second - first, "x", 0]) == null, "delta: a mask that isn't a number: refused")
	_check(session.snapshot_receiver.rebuild_from_delta(entity, second, [second - first, 0, 1 << 3, 9]) == null, "delta: a change to an entry past the end of the list: refused")
	var gone: Array = decode.call(session.snapshot_sender.entity_bytes(entity, second, first - 5000, none)[0])
	_check(gone.size() > 1 and not (gone[0] & NetworkSessionSingleton.DELTA_ID_BIT), "delta: a baseline tick the server no longer has: sent in full instead")
	# Claude 2026-12-03: the C++ encoding (NetCodec.encode_entity, reading the store's rows in place) gives the same bytes as its
	# GDScript twin, in every case above.
	if session._codec != null:
		var sender := session.snapshot_sender
		var side := sender._side_lists(entity, second)
		var cases := [[second, first, none], [third, second, none], [second, first, hidden], [second, -1, hidden], [second, first - 5000, none],
			[first, -1, none], [third + 100, -1, none]]
		var differing := []
		for c: Array in cases:
			var fast: Array = session._codec.encode_entity(state.get_store(), state.get_store_handle(), c[0], c[1], entity.entity_id,
				NetworkSessionSingleton.DELTA_ID_BIT, NetworkSessionSingleton.DELTA_MASK_BITS, c[2], state.get_state_encodings(), sender._side_lists(entity, c[0]))
			var slow: Array = sender._entity_bytes_gd(entity, c[0], c[1], c[2], sender._side_lists(entity, c[0]))
			if fast.is_empty() or fast != slow:
				differing.append(c)
		_check(differing.is_empty(), "C++ encoding: the same bytes and unchanged flag as GDScript in all %d cases (differing: %s)" % [cases.size(), str(differing)])
		var not_a_store := Node.new()
		_check(not side.is_empty() and session._codec.encode_entity(not_a_store, 0, second, first, 1, 0, 32, none, [], side).is_empty(),
			"C++ encoding: given a store that isn't the C++ one, it declines, and GDScript encodes")
		not_a_store.free()
		_compare_builders(entity, state, first, second, third, like)
	# Claude 2026-12-04: a delta from a like entity's baseline: its ticks back a Vector2i with that entity's id, the same bytes from
	# both encoders, and a client holding that entity's baseline rebuilds this one exactly; one without it can't.
	var from_like_made: Array = session.snapshot_sender.entity_bytes(entity, third, first, none, [], like)
	var from_like: Array = decode.call(from_like_made[0])
	var like_delta: Array = from_like[1] if from_like.size() > 1 else []
	_check(not like_delta.is_empty() and like_delta[0] == Vector2i(third - first, 9004) and not from_like_made[1],
		"like entity: ticks back and its id, never marked unchanged (%s)" % str(like_delta.slice(0, 1)))
	var full_size: int = session.snapshot_sender.entity_bytes(entity, third, -1, none)[0].size()
	_check(from_like_made[0].size() < full_size, "like entity: smaller than in full (%d bytes, %d in full)" % [from_like_made[0].size(), full_size])
	if session._codec != null:
		var slow_like: Array = session.snapshot_sender._entity_bytes_gd(entity, third, first, none, session.snapshot_sender._side_lists(entity, third), like)
		_check(slow_like == from_like_made, "like entity: C++ and GDScript give the same bytes")
	# Kept, then forgotten (Claude 2026-12-05, review: forgetting through the receiver reaches whichever twin holds it).
	session.snapshot_receiver.keep_baseline(9004, first, like_state.get_state_values(first))
	session.snapshot_receiver.forget_baselines(9004)
	# Claude 2026-12-06 (C7): forgotten a history window later (NetSnapshotReceiver.forget_baselines).
	session.snapshot_receiver.forget_due_baselines(session.snapshot_receiver.newest_snapshot_tick + session.snapshot_receiver._ring_size)
	_check(session.snapshot_receiver.rebuild_from_delta(entity, third, like_delta) == null, "like entity: without its baseline, refused")
	session.snapshot_receiver.keep_baseline(9004, first, like_state.get_state_values(first))
	_check(session.snapshot_receiver.rebuild_from_delta(entity, third, like_delta) == state.get_state_values(third),
		"like entity: with its baseline, the client rebuilds exactly what the server had")
	session.snapshot_receiver.forget_baselines(9003)
	session.snapshot_receiver.forget_baselines(9004)
	session.snapshot_receiver.forget_due_baselines(session.snapshot_receiver.newest_snapshot_tick + session.snapshot_receiver._ring_size)
	root.free()
	like_root.free()


# Claude 2026-12-03: a client's whole snapshot built by NetSnapshotBuilder (C++) and by NetSnapshotSender._build_for_peer_gd, its twin:
# the same packets, parts, left-out entities, counts and record updates. A tiny byte budget leaves it out and the next snapshot sends
# it first; a client that draws it, one that owns it, one whose baseline is from before a change of owner, and one whose baseline hasn't
# changed (left out as unchanged). Claude 2026-12-05 (C6): the C++ side is a kept builder holding the entities and the client's records
# (_kept_builder_for), as the game builds; the per-snapshot C++ interface the tests used is gone.
func _compare_builders(entity: NetworkEntity, state: TickStateComponent, first: int, second: int, third: int, like: NetworkEntity) -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var sender := session.snapshot_sender
	var in_snapshot: Array[NetworkEntity] = [entity]
	var lists_of := {entity.entity_id: sender._side_lists(entity, third)}
	sender.extras_changed_at[entity.entity_id] = first
	var header := PackedByteArray([NetPackets.Type.SNAPSHOT, 1, 2, 3])
	var cases := [ # [peer, baseline, simulates before, view since, left out before, budget]
		[5, second, null, -1, {}, 0], [5, third - 1, null, -1, {}, 0], [5, first, false, -1, {}, 1], [entity.owner_peer, second, null, -1, {}, 0],
		[5, second, true, -1, {}, 0], [5, second, null, third, {entity.entity_id: true}, 40], [5, -1, null, -1, {}, 0]]
	# Claude 2026-12-03 (send rates by distance): then a viewer (near, mid-way, far, behind) and when the entity last went to this
	# client (just now, a little before, long ago), so some are left until due; and the owner far away, never held back.
	var at: Vector3 = entity.get_position_or_null() if entity.get_position_or_null() is Vector3 else Vector3.ZERO
	var interval_ticks := session.get_snapshot_interval()
	for viewer: Vector3 in [at + Vector3(3, 0, 0), at + Vector3(0, 0, 30), at + Vector3(0, 2, 90), at + Vector3(0, 0, -50)]:
		for sent_ago: int in [interval_ticks, interval_ticks * 2, 200]:
			cases.append([5, second, null, -1, {}, 0, viewer, third - sent_ago])
	cases.append([entity.owner_peer, second, null, -1, {}, 0, at + Vector3(0, 0, 90), third - interval_ticks])
	# Claude 2026-12-04 (deltas against an unacknowledged full): no acknowledged baseline, and a full sent lately (used), too long ago,
	# before the client's view began, or this very tick (none of those used); and one with an acknowledged baseline as well (that wins).
	var window := session.unacked_full_baseline_ticks
	for full_case: Array in [[-1, third - 4, -1], [-1, third - window - 2, -1], [-1, third - 4, third - 2], [-1, third, -1], [second, third - 4, -1]]:
		cases.append([5, full_case[0], null, full_case[2], {}, 0, null, -1, full_case[1]])
	var unacked_used := 0
	var full_bytes := -1
	var differing := []
	var not_due_cases := 0
	for c: Array in cases:
		var records := []
		for side in 2:
			var info := NetworkSessionSingleton.PeerRecord.new()
			info.known = {entity.entity_id: true}
			info.baselines = {entity.entity_id: c[1]} if c[1] >= 0 else {}
			if c[2] != null:
				info.simulates = {entity.entity_id: c[2]}
			if c[3] >= 0:
				info.view_since = {entity.entity_id: c[3]}
			info.left_out = (c[4] as Dictionary).duplicate()
			var seen_from: Variant = c[6] if c.size() > 6 else null
			info.has_view = seen_from != null
			info.view_position = seen_from if seen_from != null else Vector3.ZERO
			info.view_yaw = 0.4
			if c.size() > 7 and c[7] >= 0:
				info.last_sent = {entity.entity_id: c[7]}
			if c.size() > 8:
				info.full_sent = {entity.entity_id: c[8]}
			records.append(info)
		var view: Variant = c[6] if c.size() > 6 else null
		var builder: Object = _kept_builder_for(third, in_snapshot, lists_of, c[0], records[0])
		var fast: Dictionary = builder.build_for_kept_peer(c[0], c[5], header, view, records[0].has_view, records[0].view_yaw, true)
		var kept: Dictionary = builder.get_peer_records(c[0])
		var slow: Dictionary = sender._build_for_peer_gd(c[0], records[1], third, in_snapshot, lists_of, {}, c[5], header, view)
		if c.size() > 7 and int(slow["not_due"]) > 0:
			not_due_cases += 1
		if c[1] < 0 and c.size() <= 8:
			full_bytes = int(slow["entity_bytes"]) # the plain full case, to compare the unacknowledged ones with
		if c.size() > 8 and c[1] < 0 and full_bytes > 0 and int(slow["entity_bytes"]) < full_bytes:
			unacked_used += 1
		var same: bool = Array(fast["packets"]) == Array(slow["packets"]) and Array((kept["sent_parts"] as Dictionary).get(third, [])) == Array(slow["part_ids"]) \
			and kept["left_out"] == slow["left_out"] and fast["skipped_unchanged"] == slow["skipped_unchanged"] \
			and fast["not_due"] == slow["not_due"] and kept["last_sent"] == records[1].last_sent and kept["full_sent"] == records[1].full_sent \
			and fast["entity_bytes"] == slow["entity_bytes"] and kept["simulates"] == records[1].simulates and kept["view_since"] == records[1].view_since
		if not same:
			differing.append(c)
	_check(differing.is_empty(), "C++ snapshot builder: the same packets, parts, left-out entities and record updates as GDScript in all %d cases (differing: %s)" % [cases.size(), str(differing)])
	_check(not_due_cases >= 3, "send rates: an entity far from a client and sent just now is left until due, in both (%d cases)" % not_due_cases)
	# Only the first of the four cases with no acknowledged baseline is in the window and after the view began.
	_check(unacked_used == 1, "a full sent lately, unacknowledged, is a baseline only within the window and the client's view (%d of 1)" % unacked_used)
	var near := sender.send_interval(at + Vector3(1, 0, 0), at, true, 0.0)
	var far := sender.send_interval(at + Vector3(0, 0, 200), at, true, 0.0)
	var native_far: int = _kept_builder_for(third, in_snapshot, lists_of, -1, null).send_interval(at + Vector3(0, 0, 200), at, true, 0.0)
	_check(near == 1 and far == session.get_slowest_send_interval() and native_far == far,
		"send rates: near goes every snapshot (%d), far every %d (%d, C++ %d)" % [near, session.get_slowest_send_interval(), far, native_far])
	# Claude 2026-12-04 (deltas from a like entity): the entity with no baseline beside a like one this client acknowledged at first
	# (used), whose view began after that (not used), acknowledged too long ago (not used), not known to the client (not used); and
	# with the setting off (not used).
	var pair: Array[NetworkEntity] = [entity, like]
	var pair_lists := {entity.entity_id: sender._side_lists(entity, third), like.entity_id: sender._side_lists(like, third)}
	sender.extras_changed_at[like.entity_id] = first
	var like_cases := [[first, -1, true, true], [first, third - 1, true, true], [third - session.get_baseline_age() - 2, -1, true, true],
		[first, -1, false, true], [first, -1, true, false]] # [the like one's baseline, its view since, known, setting on]
	var like_used := 0
	var like_differing := []
	var was_on := session.deltas_from_like_entities
	for c: Array in like_cases:
		session.deltas_from_like_entities = c[3]
		var records := []
		for side in 2:
			var info := NetworkSessionSingleton.PeerRecord.new()
			info.known = {entity.entity_id: true, like.entity_id: true} if c[2] else {entity.entity_id: true}
			info.baselines = {like.entity_id: c[0]}
			if c[1] >= 0:
				info.view_since = {like.entity_id: c[1]}
			records.append(info)
		var builder: Object = _kept_builder_for(third, pair, pair_lists, 5, records[0])
		var fast: Dictionary = builder.build_for_kept_peer(5, 0, header, null, false, 0.0, true)
		var kept: Dictionary = builder.get_peer_records(5)
		var slow: Dictionary = sender._build_for_peer_gd(5, records[1], third, pair, pair_lists, {}, 0, header, null)
		if Array(fast["packets"]) != Array(slow["packets"]) or fast["entity_bytes"] != slow["entity_bytes"] or kept["full_sent"] != records[1].full_sent:
			like_differing.append(c)
		# Used: the snapshot is smaller than the same one built with the setting off.
		session.deltas_from_like_entities = false
		var off_record := NetworkSessionSingleton.PeerRecord.new()
		off_record.known = records[1].known.duplicate()
		off_record.baselines = {like.entity_id: c[0]}
		if c[1] >= 0:
			off_record.view_since = {like.entity_id: c[1]}
		var off: Dictionary = sender._build_for_peer_gd(5, off_record, third, pair, pair_lists, {}, 0, header, null)
		if int(slow["entity_bytes"]) < int(off["entity_bytes"]):
			like_used += 1
	session.deltas_from_like_entities = was_on
	_check(like_differing.is_empty(), "like entity: the C++ builder gives the same packets as GDScript in all %d cases (differing: %s)" % [like_cases.size(), str(like_differing)])
	_check(like_used == 1, "like entity: used only when known, acknowledged recently, after the client's view of it began, and switched on (%d of 1)" % like_used)
	sender.extras_changed_at.erase(entity.entity_id)
	sender.extras_changed_at.erase(like.entity_id)


# A kept C++ builder holding just these entities, registered as NetSnapshotSender registers them, and one client (peer) with the
# records in info (none with info null), begun on tick with the session's settings: the C++ side of _compare_builders. Claude 2026-12-05.
func _kept_builder_for(tick: int, entities: Array[NetworkEntity], lists_of: Dictionary, peer: int, info: NetworkSessionSingleton.PeerRecord) -> Object:
	var session: NetworkSessionSingleton = NetworkSession
	var builder: Object = ClassDB.instantiate(&"NetSnapshotBuilder")
	for entity: NetworkEntity in entities:
		var state := entity.state
		builder.register_entity(entity.entity_id, state.get_store_handle(), entity.owner_peer, entity.is_predicted or session.default_predicted, true,
			state.get_state_encodings(), state.get_hidden_entries(true), state.get_hidden_entries(false), lists_of[entity.entity_id], entity.kind,
			entity.get_parent(), false)
		builder.set_side(entity.entity_id, lists_of[entity.entity_id], int(session.snapshot_sender.extras_changed_at.get(entity.entity_id, tick)))
	if info:
		builder.load_peer(peer, info.known, info.baselines, info.simulates, info.view_since, info.left_out, info.last_sent, info.full_sent)
	session.snapshot_sender._begin_kept(builder, tick)
	return builder


# Claude 2026-12-04 (C5): the kept C++ builder (NetSnapshotSender's registry: each entity registered once, again when it changes) against
# the GDScript path, on real entities of a hosted session over several ticks: the same packets, parts and record updates for a client
# that knows them, as plain entities and one with a sync property play; after an entity's layout changes in play (its state list built
# again, a new store handle); after one is despawned and another spawned; and with one no longer replicated.
func _test_kept_builder() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var sender := session.snapshot_sender
	if session._codec == null and not ClassDB.class_exists(&"NetCodec"):
		print("  (kept builder: no C++ library, skipped)")
		return
	var world := Node3D.new()
	world.name = "KeptBuilderWorld"
	add_child(world)
	var world_before: Node = session.world_root
	session.world_root = world
	session.register_type("kept_plain", _plain_entity_scene())
	session.register_type("kept_synced", preload("res://assets/scripts/netcode/tests/net_test_pawn.tscn"))
	_check(session.host(_next_port()) == OK, "(kept builder: hosting)")
	if sender._kept_builder() == null:
		print("  (kept builder: the state store isn't the C++ one, skipped)")
		session.leave()
		session.world_root = world_before
		world.queue_free()
		return
	var a: Node3D = session.spawn("kept_plain", 0, Vector3(1, 0, 0))
	var b: Node3D = session.spawn("kept_synced", 0, Vector3(0, 1, 30))
	var c: Node3D = session.spawn("kept_plain", 0, Vector3(80, 0, 2))
	var ids := func() -> Array: return session.get_entities().map(func(e: NetworkEntity) -> int: return e.entity_id)
	var differing := []
	var compared := [0, 0, 0] # snapshots compared, how many held any entity, entities the store called unchanged (an Array: a lambda captures an int by value)
	var builder: Object = sender._kept_builder()
	# Clients, each with its records twice: in the kept builder (C++) and in a PeerRecord for the GDScript path. They live on from
	# snapshot to snapshot; each snapshot's parts are acknowledged at the next, as a client's ACK arrives between snapshots.
	var clients := {} # peer -> its PeerRecord
	var pending := {} # peer -> [tick, part count]: its last snapshot, acknowledged at the next
	var join := func(peer: int) -> void:
		var info := NetworkSessionSingleton.PeerRecord.new()
		info.has_view = true
		info.view_position = Vector3.ZERO
		info.view_yaw = 0.3
		clients[peer] = info
	var step := func(what: String, ticks: int) -> void:
		for i in ticks:
			a.position.x += 0.25 # one moves every tick; the others mostly don't, so some are left out as unchanged
			await get_tree().physics_frame
		var tick: int = TickDriver.tick
		var header := PackedByteArray([NetPackets.Type.SNAPSHOT, 9])
		sender._prepare_snapshot(tick, builder)
		sender._begin_kept(builder, tick)
		var gd: Array = sender._prepare_snapshot(tick, null)
		for peer: int in clients:
			var info: NetworkSessionSingleton.PeerRecord = clients[peer]
			# Told of every entity there is, as introductions would (pushed to the builder as NetRelevancy.introduce does).
			for id: int in ids.call():
				if not info.known.has(id):
					info.known[id] = true
					builder.peer_know(peer, id)
			# Its last snapshot's ACK arrives: every part read.
			if pending.has(peer):
				var count: int = pending[peer][1]
				var mask := PackedByteArray()
				mask.resize(ceili(count / 8.0))
				mask.fill(255)
				sender.apply_ack(info, pending[peer][0], count, mask)
				builder.peer_ack(peer, pending[peer][0], count, mask)
				info.acknowledged_snapshot = pending[peer][0]
			var fast: Dictionary = builder.build_for_kept_peer(peer, 0, header, info.view_position, true, 0.3, info.acknowledged_snapshot >= 0)
			var slow: Dictionary = sender._build_for_peer_gd(peer, info, tick, gd[0], gd[1], {}, 0, header, info.view_position,
				info.full_sent if info.acknowledged_snapshot >= 0 else {})
			info.left_out = slow["left_out"]
			info.sent_parts[tick] = slow["part_ids"]
			pending[peer] = [tick, (slow["packets"] as Array).size()]
			compared[0] += 1
			compared[1] += 1 if int(fast["entity_bytes"]) > 0 else 0
			var kept: Dictionary = builder.get_peer_records(peer)
			if Array(fast["packets"]) != Array(slow["packets"]) or fast["not_due"] != slow["not_due"] or fast["skipped_unchanged"] != slow["skipped_unchanged"] \
					or fast["entity_bytes"] != slow["entity_bytes"] or kept["last_sent"] != info.last_sent or kept["baselines"] != info.baselines \
					or kept["full_sent"] != (info.full_sent if info.acknowledged_snapshot >= 0 else kept["full_sent"]) or kept["known"] != info.known:
				differing.append("%s (client %d)" % [what, peer])
		# The store's "unchanged since" (last_change_tick), which lets both builders leave an entity out without encoding it, must
		# agree with the encoding: every entity it calls unchanged since a recent tick encodes as unchanged.
		for e: NetworkEntity in session.get_entities():
			var store: Object = e.state.get_store()
			if e.is_replicated and store.last_change_tick(e.state.get_store_handle()) <= tick - 3 and store.has_row(e.state.get_store_handle(), tick - 3):
				compared[2] += 1
				if not sender.entity_bytes(e, tick, tick - 3, e.state.get_hidden_entries(false))[1]:
					differing.append(what + ": store says unchanged, the encoding doesn't")
	join.call(5)
	await step.call("three entities, one with a sync property", 4)
	await step.call("a tick later, the first snapshot acknowledged", 1)
	b.set("health", 42) # its sync property changes
	await step.call("a sync property changed", 2)
	join.call(6)
	await step.call("a second client joins", 2)
	var a_state: TickStateComponent = (a.get_node("NetworkEntity") as NetworkEntity).state
	var handle_before := a_state.get_store_handle()
	a_state._settle() # its state list built again in play: it rejoins the store with a new handle
	_check(a_state.get_store_handle() != handle_before, "(kept builder: a layout change gives the entity a new store handle)")
	await step.call("after a layout change", 4)
	var c_id: int = (c.get_node("NetworkEntity") as NetworkEntity).entity_id
	var c_slot: int = builder.get_entity_slot(c_id)
	var c_baselined: bool = (builder.get_peer_records(5)["baselines"] as Dictionary).has(c_id)
	session.despawn(c_id)
	for info: NetworkSessionSingleton.PeerRecord in clients.values(): # what NetworkSession._forget_entity does for its clients
		for records: Dictionary in [info.baselines, info.simulates, info.view_since, info.known, info.full_sent, info.last_sent]:
			records.erase(c_id)
	await get_tree().physics_frame
	var d: Node3D = session.spawn("kept_plain", 0, Vector3(5, 0, 5))
	# Claude 2026-12-05 (N1, flat records): the new entity takes the gone one's slot, and a client that knew the old one has no record
	# of the new one (no baseline, not known) until it's told of it; the packets after still match GDScript's.
	var d_id: int = (d.get_node("NetworkEntity") as NetworkEntity).entity_id
	sender.register_dirty()
	var records_after: Dictionary = builder.get_peer_records(5)
	var fresh := true
	for key: String in ["known", "baselines", "simulates", "view_since", "full_sent", "last_sent"]:
		fresh = fresh and not (records_after[key] as Dictionary).has(d_id) and (key == "last_sent" or not (records_after[key] as Dictionary).has(c_id))
	_check(c_slot >= 0 and builder.get_entity_slot(d_id) == c_slot and c_baselined and fresh,
		"kept builder: a new entity takes a gone one's slot (%d), and a client that had the old one's baseline has no record of the new one" % c_slot)
	await step.call("after a despawn and a spawn", 4)
	# Claude 2026-12-05 (N1): who simulates two like entities changes in one snapshot. a then has no baseline it may use and goes as a
	# like entity's changes, and its only like entity, d, changed in the same snapshot, so it isn't one: C++ and GDScript must agree.
	session.set_entity_owner((a.get_node("NetworkEntity") as NetworkEntity).entity_id, 5)
	session.set_entity_owner(d_id, 5)
	await step.call("two like entities change who simulates them at once", 2)
	_check(not sender._builder.is_registered(c_id) and sender._builder.is_registered((d.get_node("NetworkEntity") as NetworkEntity).entity_id),
		"kept builder: a despawned entity is unregistered, a new one registered")
	_check_equal(sender._builder.get_registered_count(), session.get_entities().size(), "kept builder: one registration per entity")
	sender.forget_peer(6)
	clients.erase(6)
	_check(not builder.has_peer(6) and builder.has_peer(5), "kept builder: a client that leaves takes its records with it")
	(b.get_node("NetworkEntity") as NetworkEntity).is_replicated = false
	await step.call("one no longer replicated, one client gone", 2)
	_check(differing.is_empty() and compared[0] == 12 and compared[1] == 12 and compared[2] > 0,
		"kept builder: kept records give the same packets, records and acknowledged baselines as GDScript's in all %d client snapshots, %d with entities; %d entities the store called unchanged encode as unchanged (differing: %s)" % [compared[0], compared[1], compared[2], str(differing)])
	(b.get_node("NetworkEntity") as NetworkEntity).is_replicated = true
	_compare_relevancy(a, d)
	_compare_introduction_order()
	session.leave()
	_check(sender._builder == null, "kept builder: leaving the session drops it")
	session.world_root = world_before
	world.queue_free()
	await get_tree().physics_frame


# Claude 2026-12-04 (C5 step D): the snapshot build modes give the same packets. Two kept builders get the same registrations,
# clients and acknowledgements: one builds on the main thread (build_for_kept_peer), one on workers waited for at once (WORKERS).
# Between snapshots things change: acknowledgements, introductions, a spawn and a despawn, a layout change and a client leaving.
# Claude 2026-12-05 (C6): WORKERS_OVERLAPPED, and the deferred changes it needed, are gone.
func _test_build_modes() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var sender := session.snapshot_sender
	if not ClassDB.class_exists(&"NetSnapshotBuilder"):
		print("  (build modes: no C++ library, skipped)")
		return
	var world := Node3D.new()
	world.name = "BuildModesWorld"
	add_child(world)
	var world_before: Node = session.world_root
	session.world_root = world
	session.register_type("modes_plain", _plain_entity_scene())
	session.register_type("modes_synced", preload("res://assets/scripts/netcode/tests/net_test_pawn.tscn"))
	_check(session.host(_next_port()) == OK, "(build modes: hosting)")
	var main_builder: Object = sender._kept_builder()
	if main_builder == null:
		print("  (build modes: the state store isn't the C++ one, skipped)")
		session.leave()
		session.world_root = world_before
		world.queue_free()
		return
	var workers_before := TickJobs.get_worker_count_setting()
	TickJobs.set_worker_count(3) # fixed, so the builds really run on workers on any machine
	var scheduler: Object = TickJobs.get_scheduler()
	if scheduler:
		scheduler.reset_stats()
	var workers: Object = ClassDB.instantiate(&"NetSnapshotBuilder")
	if scheduler:
		workers.set_scheduler(scheduler)
	var builders: Array = [main_builder, workers]
	var roots: Array = []
	for i in 12: # enough entities that the builds take a while and run on several workers
		roots.append(session.spawn("modes_synced" if i % 4 == 0 else "modes_plain", 0, Vector3(i * 7.0, 0, (i % 3) * 11.0)))
	var entity_of := func(root: Node3D) -> NetworkEntity: return root.get_node("NetworkEntity")
	var peers: Array = [5, 6, 7]
	var acked := {} # peer -> acknowledged a snapshot yet (the same for both builders)
	var pending := {} # peer -> [tick, part count]: its last snapshot, acknowledged at the next step
	var known := {} # peer -> {entity id: true}: what it has been told of
	var differing := []
	var counts := [0, 0] # client snapshots compared, with entities
	var viewer := Vector3(10, 0, 5)
	# Every builder registers every entity again and begins this tick's snapshot, as NetSnapshotSender.send does for its own.
	var prepare := func(x: Object, tick: int) -> void:
		var before: Object = sender._builder
		sender._builder = x
		sender.mark_all_dirty()
		sender._prepare_snapshot(tick, x)
		sender._begin_kept(x, tick)
		sender._builder = before
	var same := func(what: String, a: Dictionary, b: Dictionary) -> void:
		if Array(a["packets"]) != Array(b["packets"]) or a["not_due"] != b["not_due"] or a["skipped_unchanged"] != b["skipped_unchanged"] \
				or a["entity_bytes"] != b["entity_bytes"] or a["left_out"] != b["left_out"]:
			differing.append(what)
	# The changes between snapshots: acknowledgements and introductions, to every builder.
	var tell := func() -> void:
		for peer: int in peers:
			if not known.has(peer):
				known[peer] = {}
			for e: NetworkEntity in session.get_entities():
				if not known[peer].has(e.entity_id):
					known[peer][e.entity_id] = true
					for x: Object in builders:
						x.peer_know(peer, e.entity_id)
			if pending.has(peer):
				var count: int = pending[peer][1]
				var mask := PackedByteArray()
				mask.resize(ceili(count / 8.0))
				mask.fill(255)
				for x: Object in builders:
					x.peer_ack(peer, pending[peer][0], count, mask)
				acked[peer] = true
				pending.erase(peer)
	var step := func(what: String, ticks: int, between: Callable) -> void:
		for i in ticks:
			(roots[0] as Node3D).position.x += 0.25
			(roots[1] as Node3D).rotation.y += 0.05
			await get_tree().physics_frame
		tell.call()
		between.call() # what changes between this snapshot and the last
		var tick: int = TickDriver.tick
		var header := PackedByteArray([NetPackets.Type.SNAPSHOT, 9])
		for x: Object in builders:
			prepare.call(x, tick)
		var requests: Array = []
		var main_results: Array = []
		for peer: int in peers:
			main_results.append(main_builder.build_for_kept_peer(peer, 0, header, viewer, true, 0.3, acked.has(peer)))
			requests.append([peer, 0, header, viewer, true, 0.3, acked.has(peer)])
		workers.start_kept_builds(requests)
		var worker_results: Array = workers.finish_kept_builds()
		for i in peers.size():
			var built: Dictionary = main_results[i]
			counts[0] += 1
			counts[1] += 1 if int(built["entity_bytes"]) > 0 else 0
			same.call("%s, workers, client %d" % [what, peers[i]], worker_results[i], built)
			pending[peers[i]] = [tick, (built["packets"] as Array).size()]
		for peer: int in peers:
			if workers.get_peer_records(peer) != main_builder.get_peer_records(peer):
				differing.append("%s: records of client %d" % [what, peer])
	var nothing := func() -> void: pass
	await step.call("first snapshots", 3, nothing)
	await step.call("acknowledged", 1, nothing)
	await step.call("a sync property changed", 2, func() -> void: (roots[0] as Node3D).set("health", 37))
	peers.append(8)
	await step.call("a client joins", 2, nothing)
	await step.call("a spawn", 2, func() -> void: roots.append(session.spawn("modes_plain", 0, Vector3(3, 0, 3))))
	var a_state: TickStateComponent = (entity_of.call(roots[2]) as NetworkEntity).state
	var handle_before := a_state.get_store_handle()
	await step.call("a layout change", 2, func() -> void: a_state._settle())
	_check(a_state.get_store_handle() != handle_before, "(build modes: the layout change gave a new store handle)")
	var despawned: int = (entity_of.call(roots[5]) as NetworkEntity).entity_id
	var despawn := func() -> void:
		session.despawn(despawned) # the main builder unregisters it (NetworkSession._forget_entity); the other is told here
		workers.unregister_entity(despawned)
		for peer: int in known:
			known[peer].erase(despawned)
	await step.call("a despawn", 2, despawn)
	var leave := func() -> void:
		for x: Object in builders:
			x.remove_peer(6)
		peers.erase(6)
		known.erase(6)
		pending.erase(6)
		acked.erase(6)
	await step.call("a client leaves", 2, leave)
	await step.call("after it all", 3, nothing)
	_check(differing.is_empty() and counts[0] >= 30 and counts[1] == counts[0],
		"build modes: the main thread and the workers give the same packets and records in all %d client snapshots (%d with entities); workers: %d (differing: %s)" \
			% [counts[0], counts[1], scheduler.get_worker_count() if scheduler else 0, str(differing)])
	if scheduler: # the builds were handed to the workers, not run on the main thread at collection (the threads start on the first run)
		var stats: Dictionary = (scheduler.get_stats()["kinds"] as Dictionary).get("snapshot builds", {})
		_check(scheduler.get_worker_count() == 3 and int(stats.get("runs", 0)) >= 8 and int(stats.get("batches", 0)) > int(stats.get("batches_on_main", 0)),
			"build modes: the builds ran on the job system's workers (%d workers; snapshot builds: %s)" % [scheduler.get_worker_count(), str(stats)])
	_check(not main_builder.is_registered(despawned) and not workers.is_registered(despawned)
		and workers.get_registered_count() == session.get_entities().size() and not workers.has_peer(6),
		"build modes: both applied the despawn and the client leaving")
	TickJobs.set_worker_count(workers_before)
	session.leave()
	session.world_root = world_before
	world.queue_free()
	await get_tree().physics_frame



# Claude 2026-12-05 (N1 review): a client's packed packet counts as what it unpacks to, and one claiming more than an input can be, or
# far more than its own size, is refused before anything is decoded.
func _test_packed_limits() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(_next_port()) == OK, "(hosting, for packed limits)")
	var peer := 811
	var info := session._new_peer(true)
	session._peers[peer] = info
	var raw := PackedByteArray([NetPackets.Type.INPUT])
	for i in 300:
		raw.append(i % 3)
	var packed := NetPackets.pack_part(raw)
	var before := int(info.limit_bytes)
	var ok := not packed.is_empty() and session.connections.within_limits(peer, packed) and int(info.limit_bytes) - before == raw.size()
	var claims := PackedByteArray([NetPackets.Type.PACKED, 0x00, 0x20, 0x55]) # 8192 bytes from 4
	var big := PackedByteArray([NetPackets.Type.PACKED, 0x00, 0x10]) # 4096 bytes, over what an input can be
	big.resize(400)
	_check(ok and not session.connections.within_limits(peer, claims) and not session.connections.within_limits(peer, big),
		"packed limits: a packed input counts as its unpacked size; one claiming far more than its size, or more than an input, is refused")
	session._peers.erase(peer)
	session.leave()

# Claude 2026-12-05 (N1): staggered snapshot sends. With a snapshot every 2 ticks, four clients take turns: each gets exactly one
# snapshot every 2 ticks, on its slot's tick, carrying the tick it's sent on; each tick serves half of them; and with nothing
# acknowledged every snapshot is in full, the same entities for a client on either tick. Claude 2026-12-05 (C6): always staggered now,
# at any tick rate; the switch is gone.
func _test_staggered_snapshots() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var world := Node3D.new()
	world.name = "StaggerWorld"
	add_child(world)
	var world_before: Node = session.world_root
	session.world_root = world
	session.register_type("stagger_plain", _plain_entity_scene())
	var interval_before := session.snapshot_interval_ticks
	var filter_before: Object = session.packet_filter
	session.snapshot_interval_ticks = 2
	var catcher := WholeCatcher.new()
	session.packet_filter = catcher
	_check(session.host(_next_port()) == OK, "(hosting, for staggered snapshots)")
	for i in 5:
		session.spawn("stagger_plain", 0, Vector3(i * 2.0, 0, 0))
	var peers := [701, 702, 703, 704]
	for peer: int in peers:
		var info := session._new_peer(true)
		info.welcomed = true
		info.has_view = true
		info.acknowledged_snapshot = TickDriver.tick # Claude 2026-12-07 (C11): past its first ACK, so it's sent its entities
		session._peers[peer] = info
		for entity: NetworkEntity in session.get_entities():
			info.known[entity.entity_id] = true
			session.snapshot_sender.peer_knows(peer, entity.entity_id)
	var run := func() -> Dictionary: # peer -> [[sent on tick, header tick, entities], ...]
		await get_tree().physics_frame
		catcher.caught.clear()
		var got := {}
		for t in 8:
			await get_tree().physics_frame
			var tick: int = TickDriver.tick
			for c: Array in catcher.caught:
				var bytes: PackedByteArray = c[1]
				if bytes[0] == NetPackets.Type.PACKED:
					bytes = NetPackets.unpack_part(bytes)
				if bytes[0] != NetPackets.Type.SNAPSHOT:
					continue
				var header := NetSnapshotReceiver.read_header(NetPackets.reader(bytes))
				got.get_or_add(c[0], []).append([tick, int(header.get("tick", -1)), int(header.get("count", -1))])
			catcher.caught.clear()
		return got
	var staggered: Dictionary = await run.call()
	var turns_ok := true
	var per_tick := {}
	for peer: int in peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		var list: Array = staggered.get(peer, [])
		turns_ok = turns_ok and list.size() == 4
		for entry: Array in list:
			turns_ok = turns_ok and entry[0] == entry[1] and entry[1] % 2 == info.snapshot_slot % 2
			per_tick[entry[1]] = int(per_tick.get(entry[1], 0)) + 1
	var halves := per_tick.values().all(func(n: int) -> bool: return n == 2)
	var counts := {}
	for peer: int in peers:
		for entry: Array in staggered.get(peer, []):
			counts[entry[2]] = true
	_check(turns_ok and halves and counts.size() == 1 and int(counts.keys()[0]) > 0,
		"staggered snapshots: four clients with a snapshot every 2 ticks take turns, one each every 2 ticks on its own tick, half of them a tick, the same entities on either tick (staggered: %s; each tick: %s)" % [str(staggered), str(per_tick)])
	for peer: int in peers:
		session._peers.erase(peer)
	session.leave()
	session.packet_filter = filter_before
	session.snapshot_interval_ticks = interval_before
	session.world_root = world_before
	world.queue_free()
	await get_tree().physics_frame

# Claude 2026-12-04 (C5 step C): relevancy decided in C++ (NetSnapshotBuilder.relevancy_changes, through NetRelevancy.update_peer)
# against its GDScript twin (update_peer_gd), from a viewer near some entities and then far from all: the same entities wait and are
# known and culled. And spread passes (update_due): every client has its pass exactly once in each interval of ticks.
func _compare_relevancy(near: Node3D, far: Node3D) -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var relevancy := session.relevancy
	var distance_before := session.relevancy_distance
	session.relevancy_distance = 20.0
	var infos := []
	for side in 2:
		var info := NetworkSessionSingleton.PeerRecord.new()
		info.welcomed = true
		info.has_view = true
		info.view_position = Vector3(2, 0, 0)
		infos.append(info)
	var differing := []
	var sizes := [] # how many the client knows after each pass
	for at: Vector3 in [Vector3(2, 0, 0), Vector3(2, 0, 21), Vector3(500, 0, 0)]:
		for info: NetworkSessionSingleton.PeerRecord in infos:
			info.view_position = at
		relevancy.update_peer(9, infos[0], relevancy.get_distance()) # the kept builder's, in C++
		relevancy.update_peer_gd(9, infos[1], relevancy.get_distance())
		for info: NetworkSessionSingleton.PeerRecord in infos: # told of what waits, so the next pass has known ones to keep or cull
			for entity_id: int in info.waiting.keys():
				info.known[entity_id] = true
			info.waiting.clear()
		if infos[0].known != infos[1].known:
			differing.append(at)
		sizes.append(infos[0].known.size())
	_check(differing.is_empty() and sizes[0] > 0 and sizes[2] == 0,
		"relevancy: decided in C++ the same as in GDScript, near, at the leaving distance and far (known after each: %s; differing: %s)" % [str(sizes), str(differing)])
	# Claude 2026-12-05 (N1): several clients' passes at once on the job workers decide as one at a time does.
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder:
		var workers_before := TickJobs.get_worker_count_setting()
		TickJobs.set_worker_count(3)
		var requests: Array = []
		var one_at_a_time: Array = []
		for k in 6:
			var known := {}
			var waiting := {}
			for entity: NetworkEntity in session.get_entities():
				if (entity.entity_id + k) % 3 == 0:
					known[entity.entity_id] = true
				elif (entity.entity_id + k) % 3 == 1:
					waiting[entity.entity_id] = true
			var viewer: Variant = Vector3(k * 9.0, 0, k * 4.0) if k != 5 else null
			requests.append([20 + k, known, waiting, viewer, 20.0, 0.1, k == 5])
			one_at_a_time.append(builder.relevancy_changes(20 + k, known, waiting, viewer, 20.0, 0.1, k == 5, TickDriver.tick))
		var together: Array = builder.relevancy_changes_batch(requests, TickDriver.tick)
		_check(together == one_at_a_time, "relevancy: six clients' passes on the job workers decide as one at a time does")
		TickJobs.set_worker_count(workers_before)
	session.relevancy_distance = distance_before
	var interval := maxi(TickDriver.ticks_at_rate(session.relevancy_interval_ticks), 1)
	var uneven := []
	for slot in interval * 2:
		var info := NetworkSessionSingleton.PeerRecord.new()
		info.relevancy_slot = slot
		var passes := 0
		for tick in range(100, 100 + interval):
			passes += 1 if relevancy.is_due(info, tick) else 0
		if passes != 1:
			uneven.append(slot)
	_check(uneven.is_empty(), "relevancy spread over ticks: each client's pass comes once in every %d ticks, so a change waits at most one interval (uneven: %s)" % [interval, str(uneven)])


# Claude 2026-12-05 (N1 step 3): the introduction order ranked in C++ (NetSnapshotBuilder.introduction_order, through
# NetRelevancy._introduction_order_fast) against its GDScript twin (_introduction_order): the same entities in the same order, for
# several viewers, facings and limits, with an id that isn't there (gone) among those waiting, and as the owner of every entity.
func _compare_introduction_order() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var relevancy := session.relevancy
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder == null:
		return
	session.snapshot_sender.register_dirty()
	var waiting := {999999: true} # gone
	for entity: NetworkEntity in session.get_entities():
		waiting[entity.entity_id] = true
	var differing := []
	var cases := 0
	for peer: int in [9, 0]: # 0 owns every entity here
		for setup: Array in [[Vector3(2, 0, 0), true, 0.0], [Vector3(40, 0, 10), true, 2.5], [Vector3(-5, 0, 30), false, 0.0]]:
			for limit: int in [1, 2, 3, 0]:
				var info := NetworkSessionSingleton.PeerRecord.new()
				info.waiting = waiting.duplicate()
				info.view_position = setup[0]
				info.has_view = setup[1]
				info.view_yaw = setup[2]
				var slow: Array = relevancy._introduction_order(peer, info, limit)
				var fast: Array = relevancy._introduction_order_fast(builder, peer, info, limit)
				cases += 1
				if slow != fast:
					differing.append("peer %d, %s, limit %d: %s against %s" % [peer, str(setup), limit, str(fast), str(slow)])
	_check(differing.is_empty(), "introductions: ranked in C++ the same as in GDScript in all %d cases (differing: %s)" % [cases, str(differing)])


# A plain networked entity as a scene: a Node3D with its position and yaw rolled back, no sync properties or custom state (most
# entities, the pawns of a mass battle among them).
func _plain_entity_scene() -> PackedScene:
	var root := Node3D.new()
	root.name = "KeptPlain"
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.state_properties = ["position", ":rotation:y @angle_u16"]
	root.add_child(state)
	state.owner = root
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	entity.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


# Claude 2026-11-16 (audit double-check): a snapshot's entities cut into parts: full parts in order, an entity bigger than a part alone.
# Claude 2026-12-07 (C11): a client that hasn't acknowledged a snapshot gets headers alone (one still joining drops every snapshot, so
# fulls then went again and again); after its first ACK each entity goes in full once, then as changes from that full while the full
# isn't acknowledged (as when the ACK is lost), within unacked_full_baseline_ticks.
func _test_empty_until_first_ack() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var world := Node3D.new()
	world.name = "FirstAckWorld"
	add_child(world)
	var world_before: Node = session.world_root
	session.world_root = world
	session.register_type("first_ack_plain", _plain_entity_scene())
	var filter_before: Object = session.packet_filter
	var catcher := WholeCatcher.new()
	session.packet_filter = catcher
	_check(session.host(_next_port()) == OK, "(hosting, for the first ACK)")
	for i in 3:
		session.spawn("first_ack_plain", 0, Vector3(i * 2.0, 0, 0))
	var peer := 705
	var info := session._new_peer(true)
	info.welcomed = true
	info.has_view = true
	session._peers[peer] = info
	for entity: NetworkEntity in session.get_entities():
		info.known[entity.entity_id] = true
		session.snapshot_sender.peer_knows(peer, entity.entity_id)
	# Its snapshots over some ticks: [header tick, part count, [[entity id, in full], ...]] each part.
	var watch := func(ticks: int) -> Array:
		catcher.caught.clear()
		for t in ticks:
			await get_tree().physics_frame
		var parts: Array = []
		for c: Array in catcher.caught:
			var bytes: PackedByteArray = c[1]
			if c[0] != peer:
				continue
			if bytes[0] == NetPackets.Type.PACKED:
				bytes = NetPackets.unpack_part(bytes)
			if bytes[0] != NetPackets.Type.SNAPSHOT:
				continue
			var reader := NetPackets.reader(bytes)
			var header := NetSnapshotReceiver.read_header(reader)
			var entities: Array = []
			var previous := 0
			for e in int(header.count):
				var parsed: Variant = NetPackets.read_world(reader, 1, header.common_back, previous)
				if not parsed is Array:
					break
				var id: int = parsed[0][0]
				previous = id & ~NetworkSessionSingleton.DELTA_ID_BIT
				entities.append([previous, not id & NetworkSessionSingleton.DELTA_ID_BIT])
			parts.append([int(header.tick), int(header.part_count), entities])
		catcher.caught.clear()
		return parts
	var before_ack: Array = await watch.call(6)
	_check(not before_ack.is_empty() and before_ack.all(func(p: Array) -> bool: return (p[2] as Array).is_empty()),
		"before its first ACK a client gets snapshot headers alone (%d snapshots, none with entities)" % before_ack.size())
	var ack := NetPackets.new_buffer()
	ack.put_u8(NetPackets.Type.ACK)
	ack.put_u8(1)
	ack.put_u32(before_ack[-1][0])
	ack.put_u8(1)
	ack.put_u8(1)
	session.snapshot_sender.on_ack(peer, ack.data_array)
	var after_ack: Array = await watch.call(8) # no ACK for any of these: as if they were all lost
	var fulls := {}
	for p: Array in after_ack:
		for e: Array in p[2]:
			if e[1]:
				fulls[e[0]] = int(fulls.get(e[0], 0)) + 1
	_check(info.acknowledged_snapshot >= 0 and fulls.size() == 3 and fulls.values().all(func(n: int) -> bool: return n == 1),
		"after it, each entity goes in full once (%s), not again while the full waits for its ACK" % str(fulls))
	session._peers.erase(peer)
	session.leave()
	session.packet_filter = filter_before
	session.world_root = world_before
	world.queue_free()


func _test_cut_into_parts() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var small := PackedByteArray()
	small.resize(500)
	var big := PackedByteArray()
	big.resize(NetworkSessionSingleton.SNAPSHOT_PART_BYTES + 900)
	var chunks: Array[PackedByteArray] = [small, small, small, big, small]
	var parts := session.snapshot_sender.cut_into_parts(chunks, PackedInt32Array([1, 2, 3, 4, 5]))
	var ids: Array = []
	for part in parts:
		ids.append(Array(part.ids))
	_check(ids == [[1, 2], [3], [4], [5]], "parts: two of 500 bytes fit a part, and an entity bigger than a part goes alone (%s)" % str(ids))
	_check(parts[0].bytes.size() == 1000 and parts[2].bytes.size() == big.size(), "parts: each part holds its entities' bytes")
	var none: Array[PackedByteArray] = []
	_check(session.snapshot_sender.cut_into_parts(none, PackedInt32Array()).size() == 1, "parts: no entities is still one part, so the snapshot arrives")
	# Claude 2026-11-30: more than 255 parts' worth (a client joining 300 pawns, each in full): no part grows past its size; the rest
	# are left out and named, for the next snapshot to send first.
	var many: Array[PackedByteArray] = []
	var many_ids := PackedInt32Array()
	var kilobyte := PackedByteArray()
	kilobyte.resize(1000)
	for i in 300:
		many.append(kilobyte)
		many_ids.append(i + 1)
	var left_out := {}
	var capped := session.snapshot_sender.cut_into_parts(many, many_ids, left_out)
	var biggest := 0
	for part in capped:
		biggest = maxi(biggest, part.bytes.size())
	_check(capped.size() == NetworkSessionSingleton.MAX_SNAPSHOT_PARTS and biggest <= NetworkSessionSingleton.SNAPSHOT_PART_BYTES,
		"parts: at most %d parts, none past its size (%d parts, biggest %d bytes)" % [NetworkSessionSingleton.MAX_SNAPSHOT_PARTS, capped.size(), biggest])
	_check(left_out.size() == 300 - NetworkSessionSingleton.MAX_SNAPSHOT_PARTS and left_out.has(300) and not left_out.has(1), "parts: the rest are left out, named for the next snapshot (%d)" % left_out.size())
	# And a byte budget (snapshot_bytes_per_second): 20 KB takes 20 of them.
	var budgeted := {}
	var within := session.snapshot_sender.cut_into_parts(many, many_ids, budgeted, 20 * 1000)
	var sent := 0
	for part in within:
		sent += part.ids.size()
	_check(sent == 20 and budgeted.size() == 280 and budgeted.has(21) and not budgeted.has(20), "parts: a budget of 20 KB sends 20 of them, and names the rest (%d sent)" % sent)


# Claude 2026-11-16 (networking T1.0): N2: input that can't be used doesn't count towards a client's timing (time dilation): an empty packet, one claiming a
# newest tick beyond any history, and one with the wrong number of fields. A good one does count.
class InputOnly extends Node:
	var wanted := 0


func _test_unusable_inputs_dont_count() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var root := InputOnly.new()
	root.name = "InputOnly"
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.input_properties = ["wanted"]
	root.add_child(state)
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	add_child(root)
	var peer := 77
	var entity_id := 9001
	entity.configure(entity_id, "test", peer, NetworkEntity.Role.AUTHORITY, false, session)
	session._entities[entity_id] = entity
	session._mode = NetworkSessionSingleton.Mode.SERVER # pretend, so the packets are read the way a server reads them
	session._peers[peer] = session._new_peer(true)
	var tick: int = TickDriver.tick
	var encodings: Array = state.get_input_encodings()
	var packet := func(newest: int, lists: Array) -> PackedByteArray:
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.INPUT)
		buffer.put_u32(entity_id)
		buffer.put_u32(newest)
		buffer.put_32(-1)
		buffer.put_u8(lists.size())
		for values: Array in lists:
			NetPackets.write_list(buffer, values, encodings if values.size() == encodings.size() else [])
		return buffer.data_array
	var rejected: int = session.stats["rejected_inputs"]
	var bad: int = session.stats["bad_packets"]
	session._on_input(peer, packet.call(tick + 2, []), tick)
	_check(session.stats["rejected_inputs"] == rejected + 1 and session._peers[peer].margins.is_empty(), "an empty input packet is rejected, and its timing doesn't count")
	session._on_input(peer, packet.call(tick + 1000000, [[1]]), tick)
	_check(session.stats["rejected_inputs"] == rejected + 2 and session._peers[peer].margins.is_empty(), "so is one claiming a tick beyond any history")
	session._on_input(peer, packet.call(tick + 2, [[1, 2, 3]]), tick)
	_check(session.stats["bad_packets"] == bad + 1 and session._peers[peer].margins.is_empty(), "and one with the wrong number of fields is a bad packet")
	session._on_input(peer, packet.call(tick + 2, [[1]]), tick)
	_check(session._peers[peer].margins.size() == 1, "a good one counts towards the timing")
	session._peers.erase(peer)
	session._entities.erase(entity_id)
	session.leave()
	root.free()


# Claude 2026-11-16 (networking N4): a snapshot whose lists for an entity have the wrong sizes is refused, counted and warned about,
# rather than read as empty. Empty lists are fine (nothing that tick), and the right sizes pass.
func _test_snapshot_lists_must_fit() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var root := InputOnly.new()
	root.name = "SchemaCheck"
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.state_properties = ["wanted"]
	root.add_child(state)
	var entity := NetworkEntity.new()
	entity.name = "NetworkEntity"
	root.add_child(entity)
	add_child(root)
	entity.configure(9002, "schema_test", 1, NetworkEntity.Role.REMOTE_FOLLOWING, false, session)
	_check(entity.state.get_list_sizes() == PackedInt32Array([1, 0, 0, 0]), "get_list_sizes gives state, sync, input and custom (%s)" % str(entity.state.get_list_sizes()))
	var mismatches: int = session.stats["schema_mismatches"]
	_check(session.snapshot_receiver.lists_fit(entity, [9002, [3], [], [], []]), "lists of the declared sizes fit")
	_check(session.snapshot_receiver.lists_fit(entity, [9002, [], [], [], []]), "and so do empty ones (nothing that tick)")
	_check(session.stats["schema_mismatches"] == mismatches, "neither counts as a mismatch")
	_check(not session.snapshot_receiver.lists_fit(entity, [9002, [3, 4], [], [], []]), "two state values where one is declared: refused")
	_check(not session.snapshot_receiver.lists_fit(entity, [9002, [3], [], [7], []]), "an input value where none is declared: refused")
	_check(session.stats["schema_mismatches"] == mismatches + 2, "each counted in stats.schema_mismatches")
	_check(session._schema_warned.has("schema_test"), "and warned about, once for the entity type")
	session.leave()
	_check(not session._schema_warned.has("schema_test"), "a new session warns afresh")
	root.free()


func _test_actions_in_the_content_hash() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	TestActions.use_list([&"jump", &"sprint"])
	session._hash_is_cached = false
	var first := session.content_hash()
	TestActions.use_list([&"sprint", &"jump"])
	session._hash_is_cached = false
	var swapped := session.content_hash()
	_check(first != swapped, "the named actions, in bit order, are part of the content hash")
	TestActions.reset()
	session._hash_is_cached = false


func _test_actions_frozen_online() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	TestActions.use_list([&"jump"])
	print("  (a warning about 'made_up_online' is expected next)")
	session._mode = NetworkSessionSingleton.Mode.SERVER # pretend to be online
	_check(InputActions.mask_of(&"made_up_online") == 0, "online, an action that isn't listed gets no bit")
	_check(InputActions.mask_of(&"jump") == 1, "while listed ones work as before")
	session._mode = NetworkSessionSingleton.Mode.OFFLINE
	print("  (and one about 'made_up_offline')")
	_check(InputActions.mask_of(&"made_up_offline") == 2, "offline, it's still added at the end, with a warning")
	TestActions.reset()


# Claude 2026-11-30 (the GDScript netcode pass, D): a client carries more inputs a packet while the server reports missed inputs.
func _test_redundancy_follows_loss() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var before_rose: int = session._missed_rose_usec
	session._missed_rose_usec = -1
	_check(session.get_input_redundancy() == session.input_redundancy, "redundancy: the usual number on a clean link (%d)" % session.get_input_redundancy())
	session._missed_rose_usec = Time.get_ticks_usec()
	_check(session.get_input_redundancy() == maxi(session.input_redundancy, session.input_redundancy_on_loss), "redundancy: raised just after the server missed an input")
	session._missed_rose_usec = Time.get_ticks_usec() - int((session.loss_redundancy_seconds + 1.0) * 1000000.0)
	_check(session.get_input_redundancy() == session.input_redundancy, "redundancy: and back once the link has been clean a while")
	session._missed_rose_usec = before_rose


# Claude 2026-11-30 (F): a client over the packet limits second after second is disconnected; one bad second only drops packets.
func _test_flood_disconnects() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var limit := session.max_packets_per_second
	var seconds := session.flood_disconnect_seconds
	session.max_packets_per_second = 1
	session.flood_disconnect_seconds = 2
	var peer := 777
	var info := session._new_peer(true)
	session._peers[peer] = info
	var packet := PackedByteArray([NetPackets.Type.INPUT, 0])
	@warning_ignore("integer_division")
	var now_second := Time.get_ticks_msec() / 1000
	info.limit_second = now_second
	info.limit_packets = 0
	_check(session.connections.within_limits(peer, packet) and not session.connections.within_limits(peer, packet), "flood: over the limit, a packet is dropped")
	_check(session._peers.has(peer), "flood: one second over doesn't disconnect")
	# The next second begins: the one before was over, so two in a row once this one goes over too.
	info.limit_second = now_second - 1
	info.over_limit_this_second = true
	info.seconds_over_limit = 1
	var disconnects: int = session.stats["flood_disconnects"]
	session.connections.within_limits(peer, packet)
	session.connections.within_limits(peer, packet)
	# Claude 2026-11-30 (code review H14): its record stays until ENet reports it gone, so it's cleaned up as anyone; its packets are ignored.
	_check(info.dropping and session.stats["flood_disconnects"] == disconnects + 1 and not session.connections.within_limits(peer, packet),
		"flood: over for two seconds in a row, it's disconnected, and its packets are ignored until it's gone")
	session._peers.erase(peer)
	session.max_packets_per_second = limit
	session.flood_disconnect_seconds = seconds


# Claude 2026-11-30 (A): a client that isn't sent an entity's velocity (owner_only) works it out from the positions it draws between.
func _test_velocity_worked_out_for_followers() -> void:
	var body := CharacterBody3D.new()
	body.name = "Follower"
	var state := TickStateComponent.new()
	state.name = "TickStateComponent"
	state.state_properties = ["position", "velocity owner_only"]
	body.add_child(state)
	add_child(body)
	for i in 3:
		await get_tree().physics_frame
	_check(state.get_hidden_entries(false) == PackedInt32Array([1]) and state.get_hidden_entries(true).is_empty(), "owner_only: hidden from a client that only draws it, not from one that simulates it")
	var t: int = TickDriver.tick + 10
	state.receive_authoritative_values(t, [Vector3(0, 0, 0), TickStateComponent.MISSING])
	state.receive_authoritative_values(t + 2, [Vector3(1, 0, 0), TickStateComponent.MISSING])
	state.follow_server_at(t + 1.0)
	var expected := 1.0 / (2.0 * TickDriver.get_tick_dt())
	_check(absf(body.velocity.x - expected) < 0.01 and absf(body.position.x - 0.5) < 0.01, "a follower's velocity comes from the two positions (%.2f m/s, %.2f expected)" % [body.velocity.x, expected])
	body.free()


# Claude 2026-11-30 (the owner's call: spawns spread out, with a cap a frame): a client is told of at most max_introductions_per_tick
# entities a tick, its own first, then the nearest to its own; it hears nothing about the rest (despawns, owner changes) until it's
# told of them; one spawned later waits its turn the same way. Packets to the fake client are caught by a packet filter.
class Catcher extends RefCounted:
	var caught: Array = [] # [type, entity id]
	func hold_outgoing(_peer: int, bytes: PackedByteArray, _reliable: bool) -> bool:
		caught.append([int(bytes[0]), bytes.decode_u32(1) if bytes.size() >= 5 else -1])
		return true


## Keeps every packet sent, whole. Claude 2026-12-03.
class WholeCatcher extends RefCounted:
	var caught: Array = [] # [peer, bytes]
	func hold_outgoing(peer: int, bytes: PackedByteArray, _reliable: bool) -> bool:
		caught.append([peer, bytes])
		return true
	func hold_incoming(_peer: int, _bytes: PackedByteArray) -> bool:
		return false
	func release_due(_now_usec: int) -> void: # the session's frame asks; nothing is held back to release
		pass
	func clear() -> void:
		caught.clear()


# Claude 2026-12-03: the server's side of the loading barrier: the match state goes to every client, a client counts as loading until it
# says it has built everything it was told of (LOADED), and while held, clients are told of entities a frame at a time.
func _test_match_start_barrier() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(_next_port()) == OK, "(hosting, for the loading barrier)")
	var catcher := WholeCatcher.new()
	var filter_before: Object = session.packet_filter
	session.packet_filter = catcher
	var peer := 600
	var info := session._new_peer(true)
	session._peers[peer] = info
	session.send_match_state(NetPackets.MatchStatus.LOADING)
	var sent: Array = catcher.caught.filter(func(c: Array) -> bool: return c[1][0] == NetPackets.Type.MATCH_STATE)
	_check(sent.size() == 1 and sent[0][0] == peer and sent[0][1][1] == NetPackets.MatchStatus.LOADING, "the match state goes to each client (%s)" % str(sent))
	_check(not session.peers_loaded() and session.get_loading_peers() == [peer], "a client that hasn't said it's loaded is loading")
	session.handle_packet(peer, PackedByteArray([NetPackets.Type.LOADED, 0, 0, 0, 0]), true)
	_check(session.peers_loaded(), "LOADED with everything it was told of (none): loaded")
	info.known[77] = true
	_check(not session.peers_loaded(), "told of one more entity: loading again until it says so")
	session.handle_packet(peer, PackedByteArray([NetPackets.Type.LOADED, 1, 0, 0, 0]), true)
	_check(session.peers_loaded(), "LOADED 1: loaded")
	info.waiting[78] = true
	_check(not session.peers_loaded(), "an entity it's still waiting to be told of: loading")
	info.waiting.clear()
	# Held: the entities go out a frame at a time. It has sent its view, so relevancy doesn't wait for one (view_wait_seconds).
	info.has_view = true
	var probe := Node3D.new()
	var net := NetworkEntity.new()
	net.name = "NetworkEntity"
	probe.add_child(net)
	net.owner = probe
	var scene := PackedScene.new()
	scene.pack(probe)
	probe.free()
	session.register_type("barrier_probe", scene)
	TickDriver.wait_to_begin_play()
	var root: Node = session.spawn("barrier_probe", 0, Vector3.ZERO)
	var entity_id := (root.get_node("NetworkEntity") as NetworkEntity).entity_id
	catcher.caught.clear()
	session._process(0.0)
	var spawns: Array = catcher.caught.filter(func(c: Array) -> bool: return c[1][0] == NetPackets.Type.SPAWN)
	_check(spawns.size() == 1 and session.peer_knows(peer, entity_id), "held, a frame tells clients of entities, with no tick (%d spawns)" % spawns.size())
	TickDriver.begin_play()
	session._peers.erase(peer)
	session.packet_filter = filter_before
	session.leave()


# Claude 2026-12-03: the client's side: held, it stops ticking and waits to begin play; begun, its clock settles again from fresh pings
# (it ticks once they're in); leaving while held lets it play on its own.
func _test_client_held_by_server() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	session._mode = NetworkSessionSingleton.Mode.CLIENT # pretend, as the world messages test does
	var heard := []
	var listen := func(status: int, left: float) -> void: heard.append([status, left])
	session.match_state_received.connect(listen)
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.LOADING, 0, 0]), true)
	_check(session.is_server_held() and not TickDriver.active and TickDriver.waiting_to_begin_play, "held by its server: no ticking, waiting to begin play")
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.COUNTDOWN, 0xB8, 0x0B]), true)
	_check(heard.size() == 2 and heard[1][0] == NetPackets.MatchStatus.COUNTDOWN and is_equal_approx(heard[1][1], 3.0), "the countdown arrives with its seconds left (%s)" % str(heard))
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.BEGUN, 0, 0]), true)
	_check(not session.is_server_held() and not TickDriver.active and TickDriver.waiting_to_begin_play, "begun: no longer held, but it ticks only once its clock has settled again")
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.LOADING, 0, 0]), true)
	session.leave()
	_check(TickDriver.active and not TickDriver.waiting_to_begin_play and EntityRegistry.has_begun_play(), "leaving while held: it plays on its own")
	session.match_state_received.disconnect(listen)


func _test_introductions() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(_next_port()) == OK, "(hosting, for introductions)")
	var probe := Node3D.new()
	var state := TickStateComponent.new()
	state.name = "TickState"
	probe.add_child(state)
	state.owner = probe
	var net := NetworkEntity.new()
	net.name = "NetworkEntity"
	probe.add_child(net)
	net.owner = probe
	var scene := PackedScene.new()
	scene.pack(probe)
	probe.free()
	session.register_type("intro_probe", scene)
	var catcher := Catcher.new()
	var filter_before: Object = session.packet_filter
	session.packet_filter = catcher
	var cap_before := session.max_introductions_per_tick
	session.max_introductions_per_tick = 4
	var peer := 500
	var ids: Array[int] = []
	for i in 10: # along x, 10 m apart; the last is the client's own
		var root: Node = session.spawn("intro_probe", peer if i == 9 else 0, Vector3(i * 10.0, 0.0, 0.0))
		ids.append((root.get_node("NetworkEntity") as NetworkEntity).entity_id)
	var info := session._new_peer(true)
	session._peers[peer] = info
	for id in ids:
		info.waiting[id] = true # as the welcome does
	var spawned := func() -> Array:
		var out: Array = []
		for c: Array in catcher.caught:
			if c[0] == NetPackets.Type.SPAWN:
				out.append(c[1])
		return out
	session.relevancy.introduce()
	_check(spawned.call() == [ids[9], ids[8], ids[7], ids[6]], "introductions: four a tick, its own first, then the nearest to it (%s)" % [spawned.call()])
	_check(session.peer_knows(peer, ids[8]) and not session.peer_knows(peer, ids[0]) and session.peer_waiting_count(peer) == 6, "and it knows those, the rest waiting")
	catcher.caught.clear()
	session.despawn(ids[0])
	session.set_entity_owner(ids[1], peer)
	_check(catcher.caught.is_empty(), "a despawn or a change of owner of one it isn't told of yet isn't sent to it")
	session.despawn(ids[8])
	_check(catcher.caught.size() == 1 and catcher.caught[0] == [NetPackets.Type.DESPAWN, ids[8]], "a despawn of one it knows is")
	catcher.caught.clear()
	var late: Node = session.spawn("intro_probe", 0, Vector3(85.0, 0.0, 0.0))
	var late_id := (late.get_node("NetworkEntity") as NetworkEntity).entity_id
	_check(catcher.caught.is_empty() and info.waiting.has(late_id), "one spawned later waits its turn too")
	session.relevancy.introduce()
	_check(spawned.call().size() == 4 and spawned.call()[0] == ids[1], "the next tick: four more, the one it now owns first (%s)" % [spawned.call()])
	session.relevancy.introduce()
	_check(session.peer_waiting_count(peer) == 0 and session.peer_knows(peer, late_id), "until it knows them all")
	# Claude 2026-12-05 (N1 step 3): many clients joining share a total a tick (max_introductions_total_per_tick), taking turns.
	var budget_before := session.max_introductions_total_per_tick
	session.max_introductions_total_per_tick = 5
	var joiners := [601, 602, 603]
	for joiner: int in joiners:
		var joining := session._new_peer(true)
		session._peers[joiner] = joining
		for entity: NetworkEntity in session.get_entities():
			joining.waiting[entity.entity_id] = true
	var waiting_total := func() -> int: return joiners.reduce(func(sum: int, j: int) -> int: return sum + session.peer_waiting_count(j), 0)
	var per_tick := []
	var first_served := []
	while waiting_total.call() > 0 and per_tick.size() < 50:
		var before: Array = joiners.map(func(j: int) -> int: return session.peer_waiting_count(j))
		var total_before: int = waiting_total.call()
		session.relevancy.introduce()
		per_tick.append(total_before - waiting_total.call())
		for k in joiners.size():
			if session.peer_waiting_count(joiners[k]) < before[k]:
				first_served.append(joiners[k])
				break
	_check(per_tick.all(func(n: int) -> bool: return n <= 5) and waiting_total.call() == 0 and first_served.slice(0, 3) != [601, 601, 601],
		"many joining share 5 introductions a tick, in turns, until all know everything (a tick each: %s)" % str(per_tick))
	for joiner: int in joiners:
		session._peers.erase(joiner)
	session.max_introductions_total_per_tick = budget_before
	session._peers.erase(peer)
	session.packet_filter = filter_before
	session.max_introductions_per_tick = cap_before
	session.leave()


# Claude 2026-11-30: a client builds at most max_builds_per_frame queued spawns a frame, its own first; a despawn of one still queued
# drops it, and a change of owner while queued is built with it. Fed spawn packets as from the server, in client mode.
func _test_client_builds_capped() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var mode_before := session._mode
	var cap_before := session.max_builds_per_frame
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	session.max_builds_per_frame = 4
	var local := session.get_local_peer()
	var packet := func(id: int, owner: int) -> PackedByteArray:
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.SPAWN)
		buffer.put_u32(id)
		buffer.put_u32(owner)
		NetPackets.write_value(buffer, "intro_probe", StateEncoding.RAW)
		NetPackets.write_value(buffer, Vector3(id, 0.0, 0.0), StateEncoding.AUTO)
		NetPackets.write_value(buffer, 0, StateEncoding.RAW)
		NetPackets.write_value(buffer, 0, StateEncoding.RAW)
		return buffer.data_array
	for id in range(9001, 9011):
		session._on_spawn(1, packet.call(id, local if id == 9008 else 0))
	_check(session.get_queued_spawn_count() == 10 and session.get_entity(9001) == null, "client: spawns are queued, not built as they arrive")
	var despawn := NetPackets.new_buffer()
	despawn.put_u8(NetPackets.Type.DESPAWN)
	despawn.put_u32(9002)
	session._on_despawn(1, despawn.data_array)
	var owner := NetPackets.new_buffer()
	owner.put_u8(NetPackets.Type.OWNER_CHANGED)
	owner.put_u32(9003)
	owner.put_u32(77)
	session._on_owner_changed(1, owner.data_array)
	_check(session.get_queued_spawn_count() == 9, "a despawn of one still queued drops it")
	session.spawn_queue.build()
	_check(session.get_queued_spawn_count() == 5 and session.get_entity(9008) != null and session.get_entity(9001) != null
			and session.get_entity(9003) != null and session.get_entity(9004) != null and session.get_entity(9005) == null,
		"four built a frame, its own first, then in the order they came")
	_check(session.get_entity(9003).owner_peer == 77, "and one whose owner changed while queued is built with the new owner")
	# Claude 2026-12-01 (review): one a snapshot part waits on (a delta for it that can't be read yet) is built next, with its own.
	session.spawn_queue.hurry(9010)
	session.spawn_queue.build()
	_check(session.get_entity(9010) != null and session.get_entity(9009) == null, "one a snapshot part waits on is built first")
	session.spawn_queue.build()
	_check(session.get_queued_spawn_count() == 0 and session.get_entity(9010) != null and session.get_entity(9002) == null, "until all are built, the despawned one never")
	for id in range(9001, 9011):
		if session.get_entity(id):
			session._remove_entity(id)
	session.max_builds_per_frame = cap_before
	session._mode = mode_before


# Claude 2026-12-05 (N1 review): a node the C++ follower writes is freed while it places the entity. Its write finds the node gone,
# follow() returns the entity, the receiver tells its state (note_native_dropped) and places it with GDScript from then on.
func _test_native_follow_lost_node() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var receiver := session.snapshot_receiver
	if receiver._follower == null:
		return
	var probe := Node3D.new()
	var extra := Node3D.new()
	extra.name = "Extra"
	probe.add_child(extra)
	extra.owner = probe
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.state_properties = ["position", "Extra:position"]
	probe.add_child(state)
	state.owner = probe
	var net := NetworkEntity.new()
	net.name = "NetworkEntity"
	probe.add_child(net)
	net.owner = probe
	var scene := PackedScene.new()
	scene.pack(probe)
	probe.free()
	session.register_type("drop_probe", scene)
	var mode_before := session._mode
	var newest_before := receiver.newest_snapshot_tick
	var render_before := session.render_tick
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	var spawn := NetPackets.new_buffer()
	spawn.put_u8(NetPackets.Type.SPAWN)
	spawn.put_u32(9301)
	spawn.put_u32(0)
	NetPackets.write_value(spawn, "drop_probe", StateEncoding.RAW)
	NetPackets.write_value(spawn, Vector3.ZERO, StateEncoding.AUTO)
	NetPackets.write_value(spawn, 0, StateEncoding.RAW)
	NetPackets.write_value(spawn, 0, StateEncoding.RAW)
	session._on_spawn(1, spawn.data_array)
	session.spawn_queue.build()
	var entity := session.get_entity(9301)
	var root := entity.get_parent() as Node3D
	var tick: Array[int] = [TickDriver.tick + 200]
	var step := func() -> void:
		tick[0] += 1
		entity.state.receive_authoritative_values(tick[0], [Vector3(tick[0], 0, 0), Vector3(0, tick[0], 0)])
		receiver.newest_snapshot_tick = tick[0]
		receiver.move_remote_entities()
	for i in 12: # past the interpolation delay, so it moves between snapshots and writes every tick
		step.call()
	_check(entity.state.is_native_following() and not receiver._gd_followers.has(entity), "lost node: (the follower places it)")
	root.get_node("Extra").free() # a node it writes, gone
	step.call()
	_check(not entity.state.is_native_following() and receiver._gd_followers.has(entity) and receiver.get_native_follower_count() == 0
			and receiver._follower.get_count() == 0, "lost node: the follower lets go of it, and the receiver places it with GDScript")
	var before := root.position
	step.call()
	_check(root.position != before, "lost node: and GDScript goes on placing it")
	session._remove_entity(9301)
	receiver.newest_snapshot_tick = newest_before
	session.render_tick = render_before
	session._mode = mode_before


# Claude 2026-12-05 (C6): a server set to need the C++ library refuses to host without a usable one (none, or built for another packet
# format: the codec null), with a message that says so; with one, or with the GDScript paths asked for, or not required, it may.
func _test_server_needs_library() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var required_before := session.require_native_library
	var native_before := session.use_native_encoding
	session.require_native_library = true
	var refused := session.host_refusal(null)
	var with_codec := session.host_refusal(ClassDB.instantiate(&"NetCodec") if ClassDB.class_exists(&"NetCodec") else RefCounted.new())
	session.use_native_encoding = false
	var gdscript_on_purpose := session.host_refusal(null)
	session.use_native_encoding = native_before
	session.require_native_library = false
	var not_required := session.host_refusal(null) if not OS.has_feature("dedicated_server") else ""
	session.require_native_library = required_before
	_check(refused.contains("can't host") and with_codec == "" and gdscript_on_purpose == "" and not_required == "",
		"a server needing the C++ library refuses to host without it (%s), and hosts with it, with the GDScript paths asked for, or when it isn't needed" % refused)


# Claude 2026-12-05 (N1 review): a spawn still waiting to be built keeps the baselines snapshots bring for it; despawned while it waits,
# they're forgotten, in whichever twin keeps them (the C++ ClientSnapshotDecoder or the GDScript rings).
func _test_queued_despawn_forgets_baselines() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var receiver := session.snapshot_receiver
	var mode_before := session._mode
	var native_before := session.use_native_encoding
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	for native: bool in [true, false]:
		session.use_native_encoding = native
		var which := " (C++)" if native else " (GDScript)"
		var spawn := NetPackets.new_buffer()
		spawn.put_u8(NetPackets.Type.SPAWN)
		spawn.put_u32(9201)
		spawn.put_u32(0)
		NetPackets.write_value(spawn, "intro_probe", StateEncoding.RAW)
		NetPackets.write_value(spawn, Vector3.ZERO, StateEncoding.AUTO)
		NetPackets.write_value(spawn, 0, StateEncoding.RAW)
		NetPackets.write_value(spawn, 0, StateEncoding.RAW)
		session._on_spawn(1, spawn.data_array)
		receiver.keep_baseline(9201, 500, [Vector3.ONE])
		var kept: bool = session.get_queued_spawn_count() > 0 and receiver.baseline_at(9201, 500) != null
		var despawn := NetPackets.new_buffer()
		despawn.put_u8(NetPackets.Type.DESPAWN)
		despawn.put_u32(9201)
		receiver.newest_snapshot_tick = 500
		session._on_despawn(1, despawn.data_array)
		# Claude 2026-12-06 (C7): a history window later (NetSnapshotReceiver.forget_baselines), not at once.
		var still: bool = receiver.baseline_at(9201, 500) != null
		receiver.forget_due_baselines(500 + receiver._ring_size)
		var gone: bool = receiver.baseline_at(9201, 500) == null and not receiver.baselines.has(9201) and not receiver.kinds.has(9201) \
				and (receiver._decoder == null or receiver._decoder.baseline_at(9201, 500) == null)
		_check(kept and still and gone, "a queued spawn despawned: the baselines kept for it are forgotten a history window later%s" % which)
	receiver.clear_baselines()
	receiver.newest_snapshot_tick = -1
	session.use_native_encoding = native_before
	session._mode = mode_before


# Claude 2026-12-06 (C7): after a hold, a client settles its clock again from fresh pings before ticking, and the snapshots that came
# meanwhile were dropped; the server, which had its ACKs, sent changes from fulls among them, and a client couldn't rebuild 10-300
# deltas. A client that has joined keeps them now (up to MAX_SETTLING_PARTS), read once it ticks; one that hasn't still drops them.
func _test_snapshots_kept_while_settling() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var mode_before := session._mode
	var joined_before := session._has_joined
	var active_before := TickDriver.active
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	TickDriver.active = false
	session._inbox.clear()
	var part := PackedByteArray([NetPackets.Type.SNAPSHOT, 1, 2, 3])
	session._has_joined = false
	session.handle_packet(1, part, false)
	_check(session._inbox.is_empty(), "settling: a client that hasn't joined yet drops snapshots (no tick to put them on)")
	session._has_joined = true
	session.handle_packet(1, part, false)
	_check(session._inbox.size() == 1, "settling: one that has joined (settling again after a hold) keeps them for its first tick")
	for i in NetworkSessionSingleton.MAX_SETTLING_PARTS + 10:
		session.handle_packet(1, part, false)
	_check(session._inbox.size() == NetworkSessionSingleton.MAX_SETTLING_PARTS, "settling: at most MAX_SETTLING_PARTS (%d)" % session._inbox.size())
	session._inbox.clear()
	TickDriver.active = active_before
	session._has_joined = joined_before
	session._mode = mode_before


# Claude 2026-12-06 (C7): the start-of-match underruns. A 50-client server is overloaded for the first half minute (load step 4,
# 30-50 ticks a second), and the client, whose pace from pongs was stale, kept ticking near 60: the drawing clock, moving a tick a
# tick and correcting 10% at most, ran past the newest snapshot and stayed there (40-60 underruns a second). It moves by the
# snapshots' own pace now. Here the server makes three ticks for every four on the client; once settled, never an underrun.
func _test_drawing_clock_follows_a_slow_server() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var receiver := session.snapshot_receiver
	var mode_before := session._mode
	var interpolation_before := session.interpolation_enabled
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	session.interpolation_enabled = true
	receiver.snapshot_jitter_usec = 0.0
	session.render_tick = -1.0
	var served := 1000.0
	var late := 0
	var jumps := 0
	var last_render := -1.0
	for i in 1200:
		served += 0.75
		receiver.newest_snapshot_tick = int(served)
		receiver.move_remote_entities()
		if i >= 300:
			if session.render_tick > receiver.newest_snapshot_tick:
				late += 1
			if absf(session.render_tick - last_render) > 2.0:
				jumps += 1
		last_render = session.render_tick
	_check(late == 0 and jumps == 0, "drawing clock: a server at three quarters of this machine's pace: no underruns, no jumps once settled (%d late, %d jumps)" % [late, jumps])
	_check(absf(receiver.snapshot_pace - 0.75) < 0.05, "drawing clock: it moves on at the snapshots' pace (%.3f)" % receiver.snapshot_pace)
	receiver.newest_snapshot_tick = -1
	session.render_tick = -1.0
	session.interpolation_enabled = interpolation_before
	session._mode = mode_before


# Claude 2026-12-06 (C7): the 1-2 deltas each client couldn't rebuild in the 50-client runs. The server built a snapshot with an
# entity's changes from a like entity's baseline (deltas_from_like_entities), then removed that like entity and sent its despawn,
# reliably, on another channel; the despawn came first and the client forgot the baseline the snapshot needed. Kept for the history
# window now, so the delta rebuilds; an entity that's back by then keeps its baselines.
func _test_like_delta_after_its_despawn() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var receiver := session.snapshot_receiver
	var mode_before := session._mode
	var native_before := session.use_native_encoding
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	var encodings: Array = [StateEncoding.AUTO, StateEncoding.AUTO]
	var donor_list: Array = [Vector3(1, 2, 3), 7]
	for native: bool in [true, false]:
		session.use_native_encoding = native
		var which := " (C++)" if native else " (GDScript)"
		receiver.clear_baselines()
		receiver.newest_snapshot_tick = 600
		for id: int in [9211, 9212]: # the like entity, then one that comes back
			var spawn := NetPackets.new_buffer()
			spawn.put_u8(NetPackets.Type.SPAWN)
			spawn.put_u32(id)
			spawn.put_u32(0)
			NetPackets.write_value(spawn, "intro_probe", StateEncoding.RAW)
			NetPackets.write_value(spawn, Vector3.ZERO, StateEncoding.AUTO)
			NetPackets.write_value(spawn, 0, StateEncoding.RAW)
			NetPackets.write_value(spawn, 0, StateEncoding.RAW)
			session._on_spawn(1, spawn.data_array)
			receiver.keep_baseline(id, 598, donor_list)
			var despawn := NetPackets.new_buffer()
			despawn.put_u8(NetPackets.Type.DESPAWN)
			despawn.put_u32(id)
			session._on_despawn(1, despawn.data_array)
		# The snapshot of tick 600 comes after the despawn: entity 9213's changes from 9211's state on tick 598 (nothing changed).
		var rebuilt: Variant = receiver.rebuild_with_layout(9213, 2, encodings, 600, [Vector2i(2, 9211), 0])
		_check(rebuilt == donor_list, "a like entity's delta after that entity's despawn: still rebuilt%s (%s)" % [which, str(rebuilt)])
		# 9212 comes back before the window ends (relevant again): its baselines stay.
		var again := NetPackets.new_buffer()
		again.put_u8(NetPackets.Type.SPAWN)
		again.put_u32(9212)
		again.put_u32(0)
		NetPackets.write_value(again, "intro_probe", StateEncoding.RAW)
		NetPackets.write_value(again, Vector3.ZERO, StateEncoding.AUTO)
		NetPackets.write_value(again, 0, StateEncoding.RAW)
		NetPackets.write_value(again, 0, StateEncoding.RAW)
		session._on_spawn(1, again.data_array)
		receiver.forget_due_baselines(600 + receiver._ring_size)
		_check(receiver.baseline_at(9211, 598) == null, "and a history window later, its baselines are gone%s" % which)
		_check(receiver.baseline_at(9212, 598) != null, "but one that came back in the meantime keeps them%s" % which)
		var leave := NetPackets.new_buffer()
		leave.put_u8(NetPackets.Type.DESPAWN)
		leave.put_u32(9212)
		session._on_despawn(1, leave.data_array)
	receiver.clear_baselines()
	receiver.newest_snapshot_tick = -1
	session.use_native_encoding = native_before
	session._mode = mode_before


# Claude 2026-12-05 (RemoteFollower, the lead's condition): possession is core to the first game, so the C++ follower lets go of an
# entity the moment its owner or role changes, and takes it again only once it's remote again; both directions mid-stream, through
# the session's own owner-change packets. Whoever places it, it stands where follow_server_at would put it.
func _test_native_follow_owner_changes() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var receiver := session.snapshot_receiver
	if receiver._follower == null:
		_check(false, "the navcore library has RemoteFollower")
		return
	var mode_before := session._mode
	var prediction_before := session.prediction_enabled
	var newest_before := receiver.newest_snapshot_tick
	var render_before := session.render_tick
	session._mode = NetworkSessionSingleton.Mode.CLIENT
	var local := session.get_local_peer()
	var spawn := NetPackets.new_buffer()
	spawn.put_u8(NetPackets.Type.SPAWN)
	spawn.put_u32(9101)
	spawn.put_u32(0)
	NetPackets.write_value(spawn, "intro_probe", StateEncoding.RAW)
	NetPackets.write_value(spawn, Vector3.ZERO, StateEncoding.AUTO)
	NetPackets.write_value(spawn, 0, StateEncoding.RAW)
	NetPackets.write_value(spawn, 0, StateEncoding.RAW)
	session._on_spawn(1, spawn.data_array)
	session.spawn_queue.build()
	var entity := session.get_entity(9101)
	var root := entity.get_parent() as Node3D
	var owner_to := func(peer: int) -> void:
		var packet := NetPackets.new_buffer()
		packet.put_u8(NetPackets.Type.OWNER_CHANGED)
		packet.put_u32(9101)
		packet.put_u32(peer)
		session._on_owner_changed(1, packet.data_array)
	# Snapshots every tick, the probe moving 1 m a tick; each tick placed as the session does it.
	var tick: Array[int] = [TickDriver.tick + 100]
	var step := func() -> void:
		tick[0] += 1
		entity.state.receive_authoritative_values(tick[0], [Vector3(tick[0], 0, 0)])
		receiver.newest_snapshot_tick = tick[0]
		receiver.move_remote_entities()
	# Whether it stands where follow_server_at puts it at this render tick (the GDScript reference, on the same ring).
	var where_reference := func() -> bool:
		var drawn := root.position
		entity.state._forget_follow()
		entity.state.follow_server_at(session.render_tick, session.extrapolation_enabled)
		return drawn == root.position
	for i in 4:
		step.call()
	_check(entity.role == NetworkEntity.Role.REMOTE_FOLLOWING and entity.state.is_native_following() and receiver.get_native_follower_count() == 1,
			"native follow: a remote entity is placed by the C++ follower")
	_check(where_reference.call(), "native follow: where follow_server_at would put it")
	owner_to.call(local) # possessed: this client's own now
	_check(entity.role == NetworkEntity.Role.LOCAL_PREDICTED and not entity.state.is_native_following() and receiver.get_native_follower_count() == 0,
			"native follow: possessed, the follower lets go at once")
	root.position = Vector3(-50, 0, 0) # where its own simulation would have it
	for i in 3:
		step.call()
	_check(root.position == Vector3(-50, 0, 0), "native follow: and doesn't place it while it's simulated here")
	owner_to.call(0) # let go of: an AI drives it again, on the server
	_check(entity.role == NetworkEntity.Role.REMOTE_FOLLOWING and not entity.state.is_native_following(),
			"native follow: remote again, it isn't taken until the next placement")
	step.call()
	_check(entity.state.is_native_following() and receiver.get_native_follower_count() == 1 and where_reference.call(),
			"native follow: then taken again, standing where follow_server_at would put it (no jump from the reference)")
	# Your own pawn without prediction is drawn from snapshots too, but by GDScript.
	session.prediction_enabled = false
	owner_to.call(local)
	step.call()
	_check(entity.role == NetworkEntity.Role.LOCAL_UNPREDICTED and not entity.state.is_native_following() and where_reference.call(),
			"native follow: your own unpredicted pawn is placed by follow_server_at")
	session.prediction_enabled = prediction_before
	owner_to.call(0)
	step.call()
	_check(entity.state.is_native_following(), "native follow: (remote again)")
	entity.state.clear_authoritative_state() # a respawn
	root.position = Vector3(7, 0, 0)
	receiver.move_remote_entities()
	_check(root.position == Vector3(7, 0, 0), "native follow: a reset forgets what the server said, in both rings")
	step.call()
	_check(where_reference.call(), "native follow: and places it from the next snapshot")
	session.use_native_encoding = false
	step.call()
	_check(receiver.get_native_follower_count() == 0 and where_reference.call(), "native follow: switched off, GDScript places it")
	session.use_native_encoding = true
	step.call()
	_check(entity.state.is_native_following(), "native follow: switched on, the follower has it again")
	session._remove_entity(9101)
	_check(receiver.get_native_follower_count() == 0 and receiver._follower.get_count() == 0 and receiver._gd_followers.is_empty(),
			"native follow: despawned, it's followed by neither")
	receiver.newest_snapshot_tick = newest_before
	session.render_tick = render_before
	session._mode = mode_before


# Claude 2026-11-30 (relevancy, the owner's call): a client is told only of entities within relevancy_distance of its viewer (its
# own always), nearest in front of its camera first; one that leaves the range (past its 10% margin) is removed on its machine; and
# a broken VIEW packet is refused.
func _test_relevancy() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(_next_port()) == OK, "(hosting, for relevancy)")
	var catcher := Catcher.new()
	var filter_before: Object = session.packet_filter
	session.packet_filter = catcher
	var distance_before := session.relevancy_distance
	var cap_before := session.max_introductions_per_tick
	session.relevancy_distance = 100.0
	session.max_introductions_per_tick = 2
	var peer := 600
	var info := session._new_peer(true)
	session._peers[peer] = info
	info.has_view = true
	info.view_position = Vector3.ZERO
	info.view_yaw = 0.0 # looking along -z
	var made := func(at: Vector3, owner: int) -> int:
		return (session.spawn("intro_probe", owner, at).get_node("NetworkEntity") as NetworkEntity).entity_id
	var front: int = made.call(Vector3(0, 0, -50), 0)
	var behind: int = made.call(Vector3(0, 0, 40), 0)
	var far: int = made.call(Vector3(0, 0, -200), 0)
	var own: int = made.call(Vector3(0, 0, -500), peer)
	_check(info.waiting.has(front) and info.waiting.has(behind) and info.waiting.has(own) and not info.waiting.has(far),
		"relevancy: only entities in range wait to be told of, and its own wherever it is")
	var spawned := func() -> Array:
		var out: Array = []
		for c: Array in catcher.caught:
			if c[0] == NetPackets.Type.SPAWN:
				out.append(c[1])
		return out
	session.relevancy.introduce()
	_check(spawned.call() == [own, front], "its own first, then one 50 m in front before one 40 m behind (%s)" % [spawned.call()])
	session.relevancy.introduce()
	catcher.caught.clear()
	info.view_position = Vector3(0, 0, -105) # front 55 m away, behind 145 m, far 95 m
	session.relevancy.update()
	_check(info.waiting.has(far) and session.peer_knows(peer, front) and not session.peer_knows(peer, behind),
		"the view moved: one now in range waits, one past the margin is no longer known")
	_check(catcher.caught.has([NetPackets.Type.DESPAWN, behind]) and catcher.caught.size() == 1, "and is removed on its machine")
	# Claude 2026-12-01 (review): an ACK arriving late, for a snapshot sent before the cull, doesn't bring back the culled entity's
	# baseline (the client dropped its own, so a delta against it couldn't be rebuilt when it comes back).
	var acked_tick: int = TickDriver.tick
	info.sent_parts[acked_tick] = [PackedInt32Array([behind, front])]
	var ack := NetPackets.new_buffer()
	ack.put_u8(NetPackets.Type.ACK)
	ack.put_u8(1)
	ack.put_u32(acked_tick)
	ack.put_u8(1)
	ack.put_u8(1)
	session.snapshot_sender.on_ack(peer, ack.data_array)
	_check(int(info.baselines.get(front, -1)) == acked_tick and not info.baselines.has(behind),
		"a late ACK gives a known entity its baseline, and a culled one none")
	info.sent_parts.erase(acked_tick)
	info.baselines.clear()
	# A client with no viewer yet (no view sent, nothing of its own) is told only of its own until it sends one, for view_wait_seconds;
	# then of everything, since nearest first can't be told.
	var newcomer := 601
	var fresh := session._new_peer(true)
	fresh.connected_at = Time.get_ticks_usec()
	session._peers[newcomer] = fresh
	session.relevancy.update()
	_check(fresh.waiting.is_empty(), "a client with no viewer yet is told of nothing near while it may still send one")
	fresh.connected_at = Time.get_ticks_usec() - int((session.view_wait_seconds + 1.0) * 1000000.0)
	session.relevancy.update()
	_check(fresh.waiting.has(front) and fresh.waiting.has(far), "and of everything once that wait is over")
	session._peers.erase(newcomer)
	catcher.caught.clear()
	info.view_position = Vector3(0, 0, -155) # front 105 m away: past 100, within the 10% margin
	session.relevancy.update()
	_check(session.peer_knows(peer, front), "one just past the range, within the margin, stays")
	var edge: int = made.call(Vector3(0, 0, -50), 0) # 105 m away too, but new
	_check(not info.waiting.has(edge), "while a new one as far isn't told of")
	var bad: int = session.stats["bad_packets"]
	session.relevancy.on_view(peer, PackedByteArray([NetPackets.Type.VIEW, 1, 2]))
	var nan_view := NetPackets.new_buffer()
	nan_view.put_u8(NetPackets.Type.VIEW)
	for v in [NAN, 0.0, 0.0, 0.0]:
		nan_view.put_float(v)
	session.relevancy.on_view(peer, nan_view.data_array)
	_check(session.stats["bad_packets"] == bad + 2 and info.view_position == Vector3(0, 0, -155), "a broken or NaN view is refused")
	session._peers.erase(peer)
	session.packet_filter = filter_before
	session.relevancy_distance = distance_before
	session.max_introductions_per_tick = cap_before
	session.leave()
