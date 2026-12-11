# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## A client's side of snapshots: each part read (deltas rebuilt from kept baselines, lists checked), what it read acknowledged, its own
## entities reconciled with the server's state, and remote entities placed between snapshots (interpolation) (netcode spec 19). Its
## settings and state are [NetworkSessionSingleton]'s, which owns one of these. Split out of the session.
class_name NetSnapshotReceiver
extends RefCounted

## The slowest and fastest [member snapshot_pace] believed: below, the server is all but stopped (the drawing clock waits at
## the newest snapshot); above, snapshots are catching up after a stall, which the drawing clock's own catch-up handles.
const PACE_SLOWEST := 0.1
const PACE_FASTEST := 2.0

## The session it works for.
var session: NetworkSessionSingleton = null

## The newest snapshot tick any part arrived for; -1 before the first.
var newest_snapshot_tick := -1
## Which parts of the newest snapshot have come (part -> true), so a duplicate is read once.
var parts_got: Dictionary = {}
## The parts read since the last ACK went, tick -> PartsRead, sent at the end of the tick. Parts are acknowledged one by one because a
## large snapshot almost never arrives whole (netcode spec 11.4.1).
var acks_to_send: Dictionary = {}
## The newest tick with any part read, which input packets carry for lag compensation.
var newest_read_tick := -1
## Entity id -> BaselineRing (a slot a tick of the history window, [method NetworkSessionSingleton.get_baseline_ring_size]): what the
## server sent for it, to decode deltas against.
## Separate from the TickStateComponent's history, which a respawn clears. Kept here only when the C++ decoder isn't used
## ([member NetworkSessionSingleton.use_native_encoding]); else the decoder keeps them.
var baselines: Dictionary = {}
## Entity id -> its kind ([member NetworkEntity.kind]), from its spawn: known before it's built.
var kinds: Dictionary = {}
## Kind -> the state encodings of an entity of that kind built here: the layout to rebuild a delta for one not built yet.
var layouts: Dictionary = {}
## Entity id -> {"state", "input", "custom"} from the newest snapshot, for the entities this client predicts ([method reconcile]).
var reconcile_values: Dictionary = {}
## The tick those values are for; -1 with nothing to reconcile.
var reconcile_tick := -1
## When and for which tick the last snapshot arrived, and how unevenly they arrive (a slow average, microseconds).
var last_snapshot_usec := 0
var last_snapshot_tick := -1
var snapshot_jitter_usec := 0.0
## Why deltas couldn't be rebuilt (stats.deltas_without_baseline), reason -> count, for diagnostics: their baseline's snapshot never
## came ("tick_unseen"), came without the part that held it ("part_missed": a full lost on the way, or late), the baseline is
## older than the ring ("too_old"), was forgotten since that tick ("forgotten", or "like_forgotten" for the like entity it was from), is
## another size ("size"), or none of these ("other", "like_other").
var delta_failures: Dictionary = {}
## Snapshot parts that came after a newer snapshot's first part, and were dropped unread.
var late_parts := 0
## How far the newest snapshot tick moves on per tick here, averaged over about half a second: 1 while the server keeps this
## machine's pace, less while it runs slower (an overloaded server). The drawing clock moves on by it ([method move_remote_entities]).
var snapshot_pace := 1.0

# Tick -> [parts read, part count] for the recent snapshots, and entity id -> the tick it was forgotten: only to tell why a delta
# couldn't be rebuilt (delta_failures). Pruned to the history window.
var _parts_seen: Dictionary = {}
var _forgotten_at: Dictionary = {}
# Entity id -> the snapshot tick from which its baselines and kind go, once it's despawned or culled ([method forget_baselines]).
var _forget_due: Dictionary = {}
var _paced_newest := -1 # the newest snapshot tick at the last move_remote_entities, for snapshot_pace

# Remote entities placed from snapshots (followers). Those the C++ RemoteFollower places are by its number in _native_followers;
# the rest, and those waiting to be handed to it, are in _gd_followers and placed one by one (NetworkEntity.follow_server).
var _follower: Object = null # RemoteFollower, or null without the C++ library
var _decoder: Object = null # ClientSnapshotDecoder, or null without the C++ library
var _ring_size := 0 # ticks a baseline ring holds (refresh_history_window); 0 until first set
var _native_followers: Dictionary = {} # RemoteFollower number -> NetworkEntity
var _gd_followers: Dictionary = {} # NetworkEntity -> true


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner
	if ClassDB.class_exists(&"RemoteFollower"):
		_follower = ClassDB.instantiate(&"RemoteFollower")
	if ClassDB.class_exists(&"ClientSnapshotDecoder"):
		_decoder = ClassDB.instantiate(&"ClientSnapshotDecoder")
	refresh_history_window()


## Sizes the baseline rings for the tick rate (the history window, [method NetworkSessionSingleton.get_baseline_ring_size]). The session
## calls it when a client takes the server's rate; a new size forgets the baselines (none are kept before a match starts).
func refresh_history_window() -> void:
	var size: int = session.get_baseline_ring_size()
	if size == _ring_size:
		return
	_ring_size = size
	baselines.clear()
	if _decoder:
		_decoder.setup(size, NetworkSessionSingleton.DELTA_MASK_BITS)


## Client: remote entities store what the snapshot says. Predicted ones keep it aside for _reconcile, newest only.
func on_snapshot(peer: int, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.CLIENT or peer != 1:
		session.stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	var header := read_header(buffer)
	if header.is_empty():
		session.stats["bad_packets"] += 1
		return
	var tick: int = header.tick
	var margin: int = header.margin
	var margin_long: int = header.margin_long
	var missed: int = header.missed
	var server_features: int = header.features
	var load_percent: int = header.load_percent
	var load_step: int = header.load_step
	var part: int = header.part
	var part_count: int = header.part_count
	var count: int = header.count
	var common_back: int = header.common_back
	# A snapshot comes in parts with the same tick, so only an older tick is out of date.
	if tick < newest_snapshot_tick or part >= part_count:
		if part < part_count:
			late_parts += 1
		return # arrived out of order; a newer one already replaced it
	# The header above stays in GDScript, and the entities are read in one call.
	# REFACTOR: each entity then goes through this GDScript loop (rebuild call, size check, apply), about half of reading a snapshot
	# now that rebuilds are in C++ (efficient). One C++ call per part could read, rebuild and fill the rings itself. Parked while a
	# client's frame has room; see CHANGELOG.md.
	var parsed: Variant = session._codec.read_world(bytes, buffer.get_position(), count, common_back) if session._codec != null else NetPackets.read_world(buffer, count, common_back)
	if parsed == null:
		session.stats["bad_packets"] += 1
		return
	if tick > newest_snapshot_tick:
		# The first part of a new snapshot: what the header says applies once per snapshot.
		note_timing(tick)
		newest_snapshot_tick = tick
		session.note_snapshot_tick(tick) # the server's pace (NetClock.add_snapshot_tick)
		if missed > session._missed_inputs:
			session._missed_rose_usec = Time.get_ticks_usec()
		session._missed_inputs = missed
		session.stats["snapshots_received"] += 1
		session._update_dilation(margin, margin_long)
		apply_server_features(server_features)
		session.server_load_percent = load_percent
		session.server_load_step = load_step
		reconcile_values.clear()
		parts_got.clear()
		if not _forget_due.is_empty():
			forget_due_baselines(tick)
	if parts_got.has(part):
		return # a duplicate
	parts_got[part] = true
	_note_part_seen(tick, part_count)
	session.stats["snapshot_parts_received"] += 1
	session.stats["snapshot_bytes_received"] += bytes.size() # snapshots only, for their average size
	reconcile_tick = tick # per part, so a part that comes after this tick's reconcile is still checked
	var all_read := true # every entity in this part read, so it can be acknowledged
	for item: Array in parsed:
		var entity_id: int = item[0] & ~session.DELTA_ID_BIT
		var entity: NetworkEntity = session.get_entity(entity_id)
		if entity == null or entity.state == null:
			# A full entry is kept as a baseline even before this machine has heard of the entity: snapshots are unreliable and
			# spawns reliable, on another channel, so a snapshot can overtake the spawn, and the server sends its next changes against
			# that full without waiting for an acknowledgement (NetworkSession.unacked_full_baseline_ticks). Dropping it cost ~200
			# deltas a client that couldn't be rebuilt, each pawn then waiting for another full. A despawn forgets it. A new entity's
			# changes from a like entity (NetworkSession.deltas_from_like_entities) count as its full: rebuilt with that entity's
			# layout, the same as this one's (dropping those cost ~120 deltas a client).
			var full_list: Variant = null
			if not (item[0] & session.DELTA_ID_BIT):
				full_list = item[1]
			else:
				# A delta for an entity not built yet, rebuilt with its kind's layout (from any entity of that kind built here): the
				# kind of the like entity it's from, or its own from its spawn. A like entity acknowledged may itself still be waiting to
				# be built (builds are paced), so its layout can't come from it (~20 deltas a client were lost that way).
				var from_like: bool = not (item[1] as Array).is_empty() and item[1][0] is Vector2i
				var layout: Variant = layouts.get(kinds.get(item[1][0].y if from_like else entity_id, 0))
				if layout != null:
					full_list = rebuild_with_layout(entity_id, (layout as Array).size(), layout, tick, item[1])
			if full_list != null:
				keep_baseline(entity_id, tick, full_list)
			if session.spawn_queue.has(entity_id):
				# Its spawn is here but waits to be built (max_builds_per_frame). A full entry (or a delta rebuilt into one) is also kept
				# to apply at the build, so the part is still acknowledged: building late mustn't cost resends and lost baselines. A
				# delta that couldn't be rebuilt hurries its build and holds the part back.
				if full_list != null:
					session.spawn_queue.keep_entry(entity_id, tick, [entity_id, full_list, item[2], item[3], item[4]])
					continue
				session.spawn_queue.hurry(entity_id)
			all_read = false # its spawn hasn't arrived yet; the next snapshot covers it, and this part isn't acknowledged
			continue
		# A delta is rebuilt into the full list from the baseline it names.
		if item[0] & session.DELTA_ID_BIT:
			var rebuilt: Variant = rebuild_from_delta(entity, tick, item[1])
			if rebuilt == null:
				all_read = false
				session.stats["deltas_without_baseline"] += 1
				var reason := _why_not_rebuilt(entity, tick, item[1])
				delta_failures[reason] = delta_failures.get(reason, 0) + 1
				continue
			item[1] = rebuilt
		# Lists of the wrong size are refused and reported, rather than read as empty, which would silently stop the entity updating.
		if not lists_fit(entity, item):
			all_read = false
			continue
		var state_list: Array = item[1]
		keep_baseline(entity_id, tick, state_list)
		entity.state.apply_sync_values(item[2])
		# The list as it is, without a dictionary in between (receive_authoritative_values). Kept for all, so a switch takes effect
		# at once. Only entities this client predicts need the dictionary, for reconciling.
		entity.state.receive_authoritative_values(tick, state_list) # an empty list is fine: nothing that tick
		if not entity.follows_snapshots():
			reconcile_values[entity_id] = {"state": entity.state.state_values_to_dictionary(state_list), "input": entity.state.input_values_to_dictionary(item[3]), "custom": item[4]}
	# Every entity in it read: this part goes in the next ACK.
	if all_read:
		note_part_read(tick, part, part_count)


## A snapshot part's header, read from buffer at its start (the type byte included), leaving it at the first entity: {tick, margin,
## margin_long, missed, features, load_percent, load_step, part, part_count, count, common_back}. Empty if it's too short to hold one.
static func read_header(buffer: StreamPeerBuffer) -> Dictionary:
	buffer.get_u8()
	if not NetPackets.has_bytes(buffer, 20): # tick, margins, missed, features, load, step, part, part count, count, common back
		return {}
	var header := {"tick": buffer.get_u32(), "margin": buffer.get_16(), "margin_long": buffer.get_16(), "missed": buffer.get_u32(),
		"features": buffer.get_u8(), "load_percent": buffer.get_u8(), "load_step": buffer.get_u8(), "part": buffer.get_u8(),
		"part_count": buffer.get_u8(), "count": buffer.get_u16()}
	var common_back := NetPackets.get_varint(buffer) # the ticks back its deltas share (NetPackets.frame_part)
	if common_back < 0 or common_back > 0x7FFFFFFF:
		return {}
	header["common_back"] = common_back
	return header


## Client: what a snapshot said of an entity before it was built ([method NetSpawnQueue.keep_entry]), applied once it is: its sync
## values and its state on that tick, so it starts where the server has it even if nothing about it changes again.
func apply_kept_entry(entity: NetworkEntity, tick: int, item: Array) -> void:
	if entity.state == null or not lists_fit(entity, item):
		return
	entity.state.apply_sync_values(item[2])
	entity.state.receive_authoritative_values(tick, item[1])


## Client: the full state list from a delta ([ticks back, masks..., changed values]) and what this
## client kept for that entity at the baseline tick. Null if the baseline isn't here or the delta doesn't fit.
func rebuild_from_delta(entity: NetworkEntity, tick: int, delta: Array) -> Variant:
	return rebuild_with_layout(entity.entity_id, entity.state.get_list_sizes()[0], entity.state.get_state_encodings(), tick, delta)


## [method rebuild_from_delta] for an entity by its id, its state list's size and its encodings, so one not built yet can be rebuilt.
func rebuild_with_layout(entity_id: int, size: int, encodings: Array, tick: int, delta: Array) -> Variant:
	if _decoding_natively():
		return _decoder.rebuild(entity_id, size, encodings, tick, delta) # the same steps in C++
	var masks_needed := ceili(size / float(session.DELTA_MASK_BITS))
	if size == 0 or delta.size() < 1 + masks_needed:
		return null
	# Ticks back as a Vector2i: a delta from another entity's baseline (one of the same kind, NetworkSession.deltas_from_like_entities).
	var from_id := entity_id
	var back := 0
	if delta[0] is Vector2i:
		back = delta[0].x
		from_id = delta[0].y
	elif typeof(delta[0]) == TYPE_INT:
		back = delta[0]
	else:
		return null
	var base: Variant = baseline_at(from_id, tick - back)
	if base == null or (base as Array).size() != size:
		return null
	return NetDeltas.apply_changes(base, delta, encodings)


## Client: keeps what the server sent for an entity on a tick, to decode later deltas against.
func keep_baseline(entity_id: int, tick: int, values: Array) -> void:
	if _decoding_natively():
		_decoder.keep_baseline(entity_id, tick, values)
		return
	var ring: NetworkSessionSingleton.BaselineRing = baselines.get(entity_id)
	if ring == null:
		ring = NetworkSessionSingleton.BaselineRing.new()
		ring.ticks.resize(_ring_size)
		ring.ticks.fill(-1)
		ring.lists.resize(_ring_size)
		baselines[entity_id] = ring
	var slot := tick % _ring_size
	ring.ticks[slot] = tick
	ring.lists[slot] = values


## What was kept for an entity on a tick ([method keep_baseline]), or null.
func baseline_at(entity_id: int, tick: int) -> Variant:
	if _decoding_natively():
		return _decoder.baseline_at(entity_id, tick)
	var ring: NetworkSessionSingleton.BaselineRing = baselines.get(entity_id)
	if ring == null or tick < 0 or ring.ticks[tick % _ring_size] != tick:
		return null
	return ring.lists[tick % _ring_size]


## Forgets an entity's baselines and kind: it's gone (despawned, or culled for this client). Not at once: a snapshot the server built
## just before it went can come after the despawn (that goes reliably, on another channel) with another entity's changes from this
## one's baseline (NetworkSession.deltas_from_like_entities), so they're kept for the history window (Claude 2026-12-06, C7: those
## were the 1-2 deltas a client couldn't rebuild in the 50-client runs). An entity back by then (a cull, then relevant again) keeps them.
## Its slots hold their ticks, so a stale one is never read as a newer tick.
func forget_baselines(entity_id: int) -> void:
	if session._mode != NetworkSessionSingleton.Mode.CLIENT:
		_forget_now(entity_id) # nothing comes later on a server or offline (and the queue would only grow: no snapshots arrive)
		return
	_forgotten_at[entity_id] = newest_snapshot_tick
	_forget_due[entity_id] = newest_snapshot_tick + _ring_size


## Forgets the baselines and kinds of entities gone a history window ago ([method forget_baselines]), at a new snapshot tick, unless
## they're back.
func forget_due_baselines(tick: int) -> void:
	for entity_id: int in _forget_due.keys():
		if tick < _forget_due[entity_id]:
			continue
		_forget_due.erase(entity_id)
		if session.get_entity(entity_id) != null or session.spawn_queue.has(entity_id):
			continue # back: its rings are in use again
		_forget_now(entity_id)


func _forget_now(entity_id: int) -> void:
	baselines.erase(entity_id)
	kinds.erase(entity_id)
	if _decoder:
		_decoder.forget(entity_id)


## Forgets every baseline: the session ended.
func clear_baselines() -> void:
	baselines.clear()
	_parts_seen.clear()
	_forgotten_at.clear()
	_forget_due.clear()
	if _decoder:
		_decoder.clear()


# Counts a part of a snapshot as read for delta_failures, and forgets what's older than the history window.
func _note_part_seen(tick: int, part_count: int) -> void:
	var seen: Array = _parts_seen.get(tick, [0, part_count])
	seen[0] += 1
	_parts_seen[tick] = seen
	if _parts_seen.size() > _ring_size * 2:
		for old: int in _parts_seen.keys():
			if old <= tick - _ring_size:
				_parts_seen.erase(old)
		for id: int in _forgotten_at.keys():
			if _forgotten_at[id] <= tick - _ring_size:
				_forgotten_at.erase(id)


# Why a delta for a built entity couldn't be rebuilt (delta_failures); only runs when one can't, so its cost doesn't matter.
func _why_not_rebuilt(entity: NetworkEntity, tick: int, delta: Array) -> String:
	if delta.is_empty():
		return "other"
	var from_id := entity.entity_id
	var back := 0
	if delta[0] is Vector2i:
		back = delta[0].x
		from_id = delta[0].y
	elif typeof(delta[0]) == TYPE_INT:
		back = delta[0]
	var base_tick := tick - back
	var base: Variant = baseline_at(from_id, base_tick)
	if base != null:
		return "size" if (base as Array).size() != entity.state.get_list_sizes()[0] else "other"
	if back >= _ring_size:
		return "too_old"
	# Forgotten since that tick (a despawn or a cull): a cull and a return in between leave older baselines out.
	if int(_forgotten_at.get(from_id, -1)) >= base_tick:
		return "forgotten" if from_id == entity.entity_id else "like_forgotten"
	var seen: Variant = _parts_seen.get(base_tick)
	if seen == null:
		return "tick_unseen"
	if seen[0] < seen[1]:
		return "part_missed"
	return "other" if from_id == entity.entity_id else "like_other"


func _decoding_natively() -> bool:
	return _decoder != null and session.use_native_encoding


# True if a snapshot's lists for this entity have the sizes its TickStateComponent expects (state, sync, input, custom: item[1] to item[4]). An empty
# list is fine: the server had nothing that tick. Another size means the builds differ (the content hash should have caught it): counted in
# stats.schema_mismatches, warned once per entity type, and the entity is skipped for this snapshot.
func lists_fit(entity: NetworkEntity, item: Array) -> bool:
	var sizes := entity.state.get_list_sizes()
	for i in sizes.size():
		var list: Variant = item[i + 1]
		var size := (list as Array).size() if list is Array else -1
		if size == 0 or size == sizes[i]:
			continue
		session.stats["schema_mismatches"] += 1
		if not session._schema_warned.has(entity.type_name):
			session._schema_warned[entity.type_name] = true
			var which: String = ["state", "sync", "input", "custom"][i]
			push_warning("[NetworkSession] entity type '%s': the server sent %d %s values, this machine declares %d. The two builds differ; its snapshots are ignored." % [entity.type_name, size, which, sizes[i]])
		return false
	return true


## Client: compares predictions with the newest snapshot, and if any are wrong, corrects them and resimulates from there.
func reconcile() -> void:
	if reconcile_tick < 0 or not session.reconciliation_enabled:
		reconcile_tick = -1
		return
	var tick := reconcile_tick
	reconcile_tick = -1
	var corrected := false
	var before: Dictionary = {}
	# In entity order, not the order the snapshot listed them: the result never depends on how a packet was put together.
	var reconciled: Array = reconcile_values.keys()
	reconciled.sort()
	for entity_id: int in reconciled:
		var entity: NetworkEntity = session.get_entity(entity_id)
		if entity == null:
			continue
		var values: Dictionary = reconcile_values[entity_id]["state"]
		var custom: Array = reconcile_values[entity_id]["custom"]
		if entity.role == NetworkEntity.Role.REMOTE_PREDICTED:
			entity.state.hold_input_from(tick, reconcile_values[entity_id]["input"])
		if entity.state.matches_state(tick, values, custom):
			continue
		if not entity.state.has_state(tick) and tick >= session._driver.tick:
			continue # the client has fallen behind the server; the clock check deals with that
		var predicted: Dictionary = entity.state.get_state(tick)
		if predicted.has("position") and values.has("position"):
			var error: float = (predicted["position"] - values["position"]).length()
			session.stats["corrections"] += 1
			session.stats["correction_total"] += error
			session.stats["correction_worst"] = maxf(session.stats["correction_worst"], error)
		before[entity_id] = entity.get_position_or_null()
		if entity.state.correct_state(tick, values, custom):
			corrected = true
	if corrected:
		session._driver.rollback(tick)
	for entity_id: int in before:
		var entity: NetworkEntity = session.get_entity(entity_id)
		var was: Variant = before[entity_id]
		var now: Variant = entity.get_position_or_null() if entity else null
		if was != null and now != null:
			var jump: Variant = was - now
			session.stats["jump_total"] += jump.length()
			session.stats["jump_worst"] = maxf(session.stats["jump_worst"], jump.length())
			if session.correction_smoothing_enabled:
				entity.tell_corrected(jump)
	reconcile_values.clear()


## Client: says which snapshot parts it has read since the last time, one ACK packet a tick at most: type, count u8 (up to 8, newest first),
## then per tick its tick u32, part count u8 and a bit per part (1: read, every entity in it). Unreliable: a lost ACK only keeps older baselines in use.
func send_acks() -> void:
	if acks_to_send.is_empty():
		return
	var packet := ack_packet(acks_to_send)
	acks_to_send.clear()
	session._send(1, packet, false)


## An ACK for the parts read (tick -> [NetworkSessionSingleton.PartsRead]): the newest [constant NetworkSessionSingleton.MAX_ACK_ENTRIES]
## ticks, newest first.
static func ack_packet(reads: Dictionary) -> PackedByteArray:
	var ticks: Array = reads.keys()
	ticks.sort()
	ticks.reverse()
	ticks = ticks.slice(0, NetworkSessionSingleton.MAX_ACK_ENTRIES)
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.ACK)
	buffer.put_u8(ticks.size())
	for tick: int in ticks:
		var entry: NetworkSessionSingleton.PartsRead = reads[tick]
		buffer.put_u32(tick)
		buffer.put_u8(entry.part_count)
		buffer.put_data(entry.bits)
	return buffer.data_array


## Client: notes that it read a part of a snapshot, every entity in it, for the next ACK.
func note_part_read(tick: int, part: int, part_count: int) -> void:
	mark_part_read(acks_to_send, tick, part, part_count)
	newest_read_tick = maxi(newest_read_tick, tick)


## Notes in reads (tick -> [NetworkSessionSingleton.PartsRead]) that this part of that tick's snapshot was read, for [method ack_packet].
static func mark_part_read(reads: Dictionary, tick: int, part: int, part_count: int) -> void:
	if not reads.has(tick):
		var entry := NetworkSessionSingleton.PartsRead.new()
		entry.part_count = part_count
		entry.bits.resize(ceili(part_count / 8.0))
		entry.bits.fill(0)
		reads[tick] = entry
	var read: NetworkSessionSingleton.PartsRead = reads[tick]
	@warning_ignore("integer_division") # whole numbers on purpose: which byte
	read.bits[part / 8] |= 1 << (part % 8)


## Client: the features the server decides are whatever it says. default_predicted changes roles, so this matters in a real game too.
func apply_server_features(mask: int) -> void:
	var changed := false
	for i in session.SERVER_FEATURES.size():
		var on: bool = mask & (1 << i) != 0
		if session.get(session.SERVER_FEATURES[i]) != on:
			session.set(session.SERVER_FEATURES[i], on)
			changed = true
	if changed:
		session.refresh_entities()


## Client: moves the drawing clock on by the snapshots' pace ([member snapshot_pace]), keeping it a fixed distance behind the newest
## snapshot, then places every remote entity. It runs slightly fast or slow to catch up rather than jumping, so motion stays smooth.
func move_remote_entities() -> void:
	if newest_snapshot_tick < 0:
		return
	_note_snapshot_pace()
	var target: float = newest_snapshot_tick - interpolation_ticks()
	if not session.interpolation_enabled:
		session.render_tick = float(newest_snapshot_tick)
	elif session.render_tick < 0.0 or absf(session.render_tick - target) > session._driver.ticks_at_rate(30):
		session.render_tick = target # half a second off: a jump, not a catch-up
	else:
		# The snapshots' pace, not one tick: an overloaded server makes fewer ticks than this machine runs (its pace from pongs,
		# NetClock.get_pace, is often stale then, its round trips too slow to count), and a clock a tick a tick, correcting by 10%
		# at most, ran past the newest snapshot and stayed there: 40-60 underruns a second while a 50-client server was overloaded.
		# Then a tenth of the gap a tick at 60 a second, as much a second at any rate; at most 10% faster or slower than that pace.
		var gain: float = 0.1 * TickDriverSingleton.REFERENCE_RATE / session._driver.get_tick_rate()
		session.render_tick += snapshot_pace + clampf((target - session.render_tick) * gain, -0.1, 0.1)
	if session.interpolation_enabled and session.render_tick > newest_snapshot_tick:
		session.stats["interpolation_underruns"] += 1
	var extrapolating: bool = session.extrapolation_enabled
	if _follower and session.use_native_encoding:
		_hand_waiting_to_native()
		var dropped: PackedInt64Array = _follower.follow(session.render_tick, extrapolating, session._driver.get_tick_dt(), newest_snapshot_tick)
		for id in dropped: # a node it wrote was freed: placed here from now on
			var entity: NetworkEntity = _native_followers.get(id)
			_native_followers.erase(id)
			if is_instance_valid(entity):
				entity.state.note_native_dropped()
				_gd_followers[entity] = true
	elif not _native_followers.is_empty():
		for entity: NetworkEntity in _native_followers.values():
			entity.state.end_native_follow() # the switch went off: back to follow_server
	# Over a copy: a hook (_on_network_interpolated) can change who follows, through note_follow_role.
	for entity: Variant in _gd_followers.keys():
		if is_instance_valid(entity) and _gd_followers.has(entity):
			(entity as NetworkEntity).follow_server(session.render_tick, extrapolating, newest_snapshot_tick)


# A slow average of how far the newest snapshot tick moved on since the last tick (snapshot_pace), over about half a second, so
# snapshots arriving in bunches (a server running two ticks a frame) average out. Starts at 1 with each drawing clock.
func _note_snapshot_pace() -> void:
	if session.render_tick < 0.0 or _paced_newest < 0 or newest_snapshot_tick < _paced_newest:
		snapshot_pace = 1.0
	else:
		var moved := float(newest_snapshot_tick - _paced_newest)
		snapshot_pace = clampf(lerpf(snapshot_pace, moved, 1.0 / session._driver.ticks_at_rate(30)), PACE_SLOWEST, PACE_FASTEST)
	_paced_newest = newest_snapshot_tick


## An entity's role or owner changed (or it was made): it's placed from snapshots, or not, from now on. Possessing a pawn, a
## reset of its role or its owner taking it back all come here, and the C++ follower lets go of it at once. It's handed to the C++
## follower again only once it's REMOTE_FOLLOWING and ready (_hand_waiting_to_native).
func note_follow_role(entity: NetworkEntity) -> void:
	if entity.state and entity.state.is_native_following():
		entity.state.end_native_follow() # note_native_follow_ended takes it off the list
	if entity.follows_snapshots():
		_gd_followers[entity] = true
	else:
		_gd_followers.erase(entity)


## The C++ follower let go of this entity (its role changed, its list was rebuilt, it left the tree): placed here until it takes it again.
func note_native_follow_ended(entity: NetworkEntity, id: int) -> void:
	if _native_followers.get(id) == entity:
		_native_followers.erase(id)
	if entity.follows_snapshots():
		_gd_followers[entity] = true


## The entity is gone (despawned or freed): no longer placed.
func forget_follower(entity: NetworkEntity) -> void:
	if is_instance_valid(entity.state) and entity.state.is_native_following():
		entity.state.end_native_follow()
	_gd_followers.erase(entity)


## Remote entities placed by the C++ follower, for tests and readouts.
func get_native_follower_count() -> int:
	return _native_followers.size()


# Followers waiting for the C++ follower that can go to it now: drawn from snapshots (REMOTE_FOLLOWING; your own unpredicted pawn
# stays here), in the tree and ready, and every state entry bound.
func _hand_waiting_to_native() -> void:
	var handed: Array[NetworkEntity] = []
	for key: Variant in _gd_followers.keys():
		if not is_instance_valid(key):
			_gd_followers.erase(key)
			continue
		var entity := key as NetworkEntity
		if entity.role != NetworkEntity.Role.REMOTE_FOLLOWING or entity.state == null or not entity.is_inside_tree():
			continue
		var root := entity.get_parent()
		if not root.is_node_ready():
			continue
		var hook := 0 # HOOK_NONE
		var placement: Object = null
		var slot := -1
		if root.has_method(&"_on_network_interpolated"):
			hook = 2 # HOOK_CALL
			if root.has_method(&"get_visual_placement"):
				placement = root.get_visual_placement()
				slot = root.get_visual_slot()
				if placement and slot >= 0:
					hook = 1 # HOOK_PLACEMENT: note_moved(slot, global position, yaw), as Pawn._on_network_interpolated does
		if entity.state.begin_native_follow(_follower, hook, placement, slot, &"yaw"):
			_native_followers[entity.state._native_follow_id] = entity
			handed.append(entity)
	for entity in handed:
		_gd_followers.erase(entity)


## How far behind the newest snapshot to draw. With jitter, snapshots arrive unevenly, so it draws further back to keep having two
## to blend between.
func interpolation_ticks() -> float:
	var rate: float = session._driver.get_tick_rate()
	var base := session.interpolation_seconds * rate
	if not session.adaptive_interpolation_enabled:
		return base
	var jitter_ticks := snapshot_jitter_usec / session._tick_usec()
	return clampf(base + 2.0 * jitter_ticks, base, maxf(base, session.max_interpolation_seconds * rate))


## How unevenly snapshots are arriving, as a slow average of how far each is from when it was expected.
func note_timing(tick: int) -> void:
	var now := Time.get_ticks_usec()
	if last_snapshot_usec > 0 and tick > last_snapshot_tick:
		var expected := (tick - last_snapshot_tick) * session._tick_usec()
		snapshot_jitter_usec = lerpf(snapshot_jitter_usec, absf((now - last_snapshot_usec) - expected), 0.05)
	last_snapshot_usec = now
	last_snapshot_tick = tick
