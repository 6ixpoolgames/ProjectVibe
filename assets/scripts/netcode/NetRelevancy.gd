# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## Which entities each client is told of, and when (netcode spec 19): its list of known entities and the ones waiting, filled by
## relevancy (distance from its viewer) and emptied a few a tick by introductions (its own first, then nearest, in front of its camera
## before behind); one that stops being relevant is removed on that client. Also a client's side: sending its view. Its settings are
## [NetworkSessionSingleton]'s ([member NetworkSessionSingleton.relevancy_distance] and the rest), which owns one of these.
## Split out of the session.
class_name NetRelevancy
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null
var _last_introduced_peer := -1 # the last client told of something: the next introduce starts with the one after it (turns by peer id)


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


# Server, after each tick: each client is told of up to max_introductions_per_tick of the entities it's waiting for, its own first, then
# the nearest to its own (or in id order when it has none), and from then on they're in its snapshots. A spawn packet is made once for
# every client told of that entity this tick.
func introduce() -> void:
	var packets: Dictionary = {} # entity id -> its spawn packet, made once
	# The clients take turns by peer id (_last_introduced_peer), each up to max_introductions_per_tick, until this tick's total
	# (max_introductions_total_per_tick) is used: a hundred clients joining a crowded game share it, so no tick spends long on joins.
	var budget := session.max_introductions_total_per_tick
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder:
		session.snapshot_sender.register_dirty() # new entities ranked with their positions (introduction_order reads the registry)
	var peers: Array = session._peers.keys()
	peers.sort() # turns by peer id, so a client leaving doesn't move anyone else's turn
	var count := peers.size()
	var first := 0
	while first < count and peers[first] <= _last_introduced_peer:
		first += 1
	var sent_any := false
	var introduced := 0
	for step in count:
		if budget > 0 and introduced >= budget:
			break
		var peer: int = peers[(first + step) % count]
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or info.dropping or info.waiting.is_empty():
			continue
		var limit := session.max_introductions_per_tick
		if budget > 0:
			limit = mini(limit, budget - introduced) if limit > 0 else budget - introduced
		var order: Array = _introduction_order_fast(builder, peer, info, limit) if builder else _introduction_order(peer, info, limit)
		_last_introduced_peer = peer
		for entity_id: int in order:
			var entity: NetworkEntity = session._entities.get(entity_id)
			info.waiting.erase(entity_id)
			if entity == null or not entity.is_replicated:
				continue
			if not packets.has(entity_id):
				packets[entity_id] = session._spawn_packet(entity)
			sent_any = session.send_reliable_queued(peer, packets[entity_id]) or sent_any
			info.known[entity_id] = true
			session.snapshot_sender.peer_knows(peer, entity_id)
			introduced += 1
			session.stats["introductions"] = int(session.stats.get("introductions", 0)) + 1
	if sent_any:
		session.flush_sends()


# The C++ ranking (NetSnapshotBuilder.introduction_order), the twin of _introduction_order: both rank from the registered entities
# (registered just before, so owners and new entities are current) and their positions now. Positions are read once per key: the tick,
# or while the server is held (no ticks), the frame, so both read where entities are.
func _introduction_order_fast(builder: Object, peer: int, info: NetworkSessionSingleton.PeerRecord, limit: int) -> Array:
	var key := -1
	if session._driver:
		key = session._driver.tick if not (session._driver.waiting_to_begin_play or session._driver.is_held()) else (1 << 40) + Engine.get_process_frames()
	return Array(builder.introduction_order(peer, PackedInt64Array(info.waiting.keys()), _viewer_of(peer, info), info.has_view,
		info.view_yaw, limit, key))


# The entities this client is told of this tick, in order: all it waits for when they fit the limit (in id order); else its own, then
# the nearest to its own entities, up to the limit.
func _introduction_order(peer: int, info: NetworkSessionSingleton.PeerRecord, limit: int = -1) -> Array:
	if limit < 0:
		limit = session.max_introductions_per_tick
	var ids: Array = info.waiting.keys()
	ids.sort()
	if limit <= 0 or ids.size() <= limit:
		return ids
	var focus: Variant = _viewer_of(peer, info)
	var facing := Vector2(-sin(info.view_yaw), -cos(info.view_yaw)) # the camera looks along its -z
	var ranked: Array = [] # [own first (0) or not (1), distance weighted by facing, id]
	for entity_id: int in ids:
		var entity: NetworkEntity = session._entities.get(entity_id)
		if entity == null:
			ranked.append([1, 0.0, entity_id]) # gone: dropped from the list as it comes up
			continue
		var own := 0 if entity.owner_peer == peer else 1
		var at: Variant = entity.get_position_or_null()
		var weight := INF
		if focus is Vector3 and at is Vector3:
			var offset: Vector3 = at - focus
			weight = offset.length()
			if info.has_view:
				# In front of the camera counts as it is, to the side twice as far, behind three times (Unreal's net priority does the same).
				var flat := Vector2(offset.x, offset.z)
				var dot := flat.normalized().dot(facing) if flat.length_squared() > 0.0001 else 1.0
				weight *= 2.0 - dot
		ranked.append([own, weight, entity_id])
	# Only the first few are wanted: picked one at a time (k passes over n), rather than sorting all n every tick of a join.
	var order: Array = []
	var taken := {}
	for pick in limit:
		var best := -1
		for i in ranked.size():
			if taken.has(i):
				continue
			if best < 0 or _ranks_before(ranked[i], ranked[best]):
				best = i
		taken[best] = true
		order.append(ranked[best][2])
	return order


static func _ranks_before(a: Array, b: Array) -> bool:
	return a[0] < b[0] or (a[0] == b[0] and (a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])))


## The distance entities are relevant within, in metres ([member NetworkSessionSingleton.relevancy_distance]); 0 when everything is.
func get_distance() -> float:
	if session.relevancy_distance >= 0.0:
		return session.relevancy_distance
	var initializer: Variant = GameMode.pawn_initializer if GameMode else null
	var defaults: PawnDefaultsRes = initializer.defaults if initializer else null
	return defaults.world_load_distance if defaults else 320.0


# Where this client sees from: its camera (its VIEW packets), else its first own entity with a position, else null (not known yet).
func _viewer_of(peer: int, info: NetworkSessionSingleton.PeerRecord) -> Variant:
	if info.has_view:
		return info.view_position
	for own: NetworkEntity in session.get_entities():
		if own.owner_peer == peer:
			var at: Variant = own.get_position_or_null()
			if at != null:
				return at
	return null


# True if this entity is relevant to this client. keeping: it's known or waiting already, so it stays until the leaving distance.
func relevant_to(peer: int, info: NetworkSessionSingleton.PeerRecord, entity: NetworkEntity, keeping: bool) -> bool:
	return _relevant(peer, entity, _viewer_of(peer, info), get_distance(), keeping, _waits_for_view(info))


# The rule, with the client's viewer and the distance worked out once by the caller. waiting_for_view: it has no viewer yet but
# may soon (view_wait_seconds), so only its own and always-relevant entities count until it does.
func _relevant(peer: int, entity: NetworkEntity, viewer: Variant, distance: float, keeping: bool, waiting_for_view: bool) -> bool:
	if entity.owner_peer == peer or entity.always_relevant:
		return true
	if distance <= 0.0:
		return true
	if viewer == null:
		return not waiting_for_view # never a viewer (no camera, no pawn): everything, nearest first can't be told
	var at: Variant = entity.get_position_or_null()
	if at == null:
		return true # nowhere to measure to: relevant
	var reach := distance * (1.0 + session.relevancy_leave_margin) if keeping else distance
	return (at as Vector3).distance_squared_to(viewer) <= reach * reach


# True while a client with no viewer is still given time to send one: offering it everything meanwhile would build entities it
# culls a moment later.
func _waits_for_view(info: NetworkSessionSingleton.PeerRecord) -> bool:
	return not info.has_view and Time.get_ticks_usec() - info.connected_at < int(session.view_wait_seconds * 1000000.0)


## Server, every tick: the relevancy pass ([method update_peer]) of the clients whose turn it is. Each client has its turn every
## relevancy_interval_ticks, on the tick its PeerRecord.relevancy_slot gives, so with many clients the passes spread over the
## interval's ticks instead of all landing on one (at 50 clients that was a ~10 ms tick every 6). A change of relevance waits at most
## one interval, as it did.
func update_due(tick: int) -> void:
	var distance := -1.0
	var due: Array = [] # [peer, its PeerRecord]
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or info.dropping or not is_due(info, tick):
			continue
		if distance < 0.0:
			distance = get_distance()
		due.append([peer, info])
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder == null or due.size() < 2:
		for entry: Array in due:
			update_peer(entry[0], entry[1], distance)
		return
	# Several passes: decided together on the job workers (NetSnapshotBuilder.relevancy_changes_batch), then applied here in order.
	session.snapshot_sender.register_dirty()
	var requests: Array = []
	for entry: Array in due:
		var info: NetworkSessionSingleton.PeerRecord = entry[1]
		requests.append([entry[0], info.known, info.waiting, _viewer_of(entry[0], info), distance, session.relevancy_leave_margin, _waits_for_view(info)])
	var results: Array = builder.relevancy_changes_batch(requests, session._driver.tick if session._driver else -1)
	for i in due.size():
		_apply_changes(due[i][0], due[i][1], results[i])


## True if this tick is the client's turn for its relevancy pass: once in every relevancy_interval_ticks, on the tick its
## relevancy_slot gives.
func is_due(info: NetworkSessionSingleton.PeerRecord, tick: int) -> bool:
	var interval := maxi(TickDriver.ticks_at_rate(session.relevancy_interval_ticks), 1)
	return info.relevancy_slot % interval == tick % interval


# Server: every client's relevancy pass at once (while held, a frame at a time: _introduce_while_held). One newly relevant entity waits
# to be told of (introduce); one no longer relevant is dropped from its waiting list, or, if it was told of it, removed on its machine (a
# DESPAWN) and forgotten for it, so it's told of it again, in full, if it comes back.
func update() -> void:
	var distance := get_distance()
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or info.dropping:
			continue
		update_peer(peer, info, distance)


## Server: one client's relevancy pass ([method update], [method update_due]; also right after its handshake). The viewer and distance
## are worked out once for it. With the kept snapshot builder, its registry decides in C++ (NetSnapshotBuilder.relevancy_changes) and
## only the changes come back; else [method update_peer_gd], its twin, which decides the same.
func update_peer(peer: int, info: NetworkSessionSingleton.PeerRecord, distance: float) -> void:
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder == null:
		update_peer_gd(peer, info, distance)
		return
	session.snapshot_sender.register_dirty() # this tick's new entities too
	var changes: Array = builder.relevancy_changes(peer, info.known, info.waiting, _viewer_of(peer, info), distance, session.relevancy_leave_margin,
		_waits_for_view(info), session._driver.tick if session._driver else -1) # positions read once a tick for every client's pass
	_apply_changes(peer, info, changes)


# A pass's decisions applied: [newly relevant (to wait), no longer relevant but waiting, no longer relevant and known (to cull)].
func _apply_changes(peer: int, info: NetworkSessionSingleton.PeerRecord, changes: Array) -> void:
	for entity_id: int in changes[0]:
		info.waiting[entity_id] = true
	for entity_id: int in changes[1]:
		info.waiting.erase(entity_id)
	for entity_id: int in changes[2]:
		_cull_for(peer, info, entity_id)


## [method update_peer] in GDScript, every entity against the client: the twin of NetSnapshotBuilder.relevancy_changes.
# REFACTOR: a scan of every entity for every client; for many players, a range query on the pawn grid (C++) per client. See CHANGELOG.md.
func update_peer_gd(peer: int, info: NetworkSessionSingleton.PeerRecord, distance: float) -> void:
	var viewer: Variant = _viewer_of(peer, info)
	var waiting_for_view := _waits_for_view(info)
	for entity: NetworkEntity in session.get_entities():
		if not entity.is_replicated:
			continue
		var entity_id := entity.entity_id
		var known := info.known.has(entity_id)
		var waiting := info.waiting.has(entity_id)
		var relevant := _relevant(peer, entity, viewer, distance, known or waiting, waiting_for_view)
		if relevant and not known and not waiting:
			info.waiting[entity_id] = true
		elif not relevant and waiting:
			info.waiting.erase(entity_id)
		elif not relevant and known:
			_cull_for(peer, info, entity_id)


# Removes an entity from one client's machine, as a despawn does there, and forgets what was sent it about that entity.
func _cull_for(peer: int, info: NetworkSessionSingleton.PeerRecord, entity_id: int) -> void:
	info.known.erase(entity_id)
	info.baselines.erase(entity_id)
	info.full_sent.erase(entity_id)
	info.simulates.erase(entity_id)
	info.view_since[entity_id] = session._driver.tick if session._driver else 0 # older baselines are the client's dropped ones
	info.left_out.erase(entity_id)
	session.snapshot_sender.peer_culled(peer, entity_id, session._driver.tick if session._driver else 0)
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.DESPAWN)
	buffer.put_u32(entity_id)
	session._send(peer, buffer.data_array, true)
	session.stats["culls"] = int(session.stats.get("culls", 0)) + 1


# Client, every view_interval_ticks: its camera's position and facing, for the server's relevancy and priority (VIEW: x, y, z, yaw,
# as floats). With no camera, its own first pawn's; with neither, nothing (the server goes by its pawn).
func send_view() -> void:
	var at: Variant = null
	var yaw := 0.0
	var camera := session.get_viewport().get_camera_3d() if session.get_viewport() else null
	if camera and camera.is_inside_tree():
		at = camera.global_position
		var forward := -camera.global_basis.z
		yaw = atan2(-forward.x, -forward.z)
	else:
		var local := session.get_local_peer()
		for own: NetworkEntity in session.get_entities():
			var root := own.get_parent() as Node3D
			if own.owner_peer == local and root:
				at = root.global_position
				yaw = root.global_rotation.y
				break
	if at == null:
		return
	session._send(1, view_packet(at, yaw), false)


## A client's VIEW: where its camera is and its yaw (the camera looks along its -z), as floats.
static func view_packet(at: Vector3, yaw: float) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.VIEW)
	buffer.put_float(at.x)
	buffer.put_float(at.y)
	buffer.put_float(at.z)
	buffer.put_float(yaw)
	return buffer.data_array


# Server: a client's view. Checked before it's trusted, as everything from a client is.
func on_view(peer: int, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.SERVER or bytes.size() != 17 or not session._peers.has(peer) or not (session._peers[peer] as NetworkSessionSingleton.PeerRecord).welcomed:
		session.stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var at := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
	var yaw := buffer.get_float()
	if not at.is_finite() or not is_finite(yaw):
		session.stats["bad_packets"] += 1
		return
	var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
	info.has_view = true
	info.view_position = at
	info.view_yaw = yaw


# The welcomed clients that were told of this entity.
func peers_knowing(entity_id: int) -> Array[int]:
	var out: Array[int] = []
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if info.welcomed and info.known.has(entity_id):
			out.append(peer)
	return out
