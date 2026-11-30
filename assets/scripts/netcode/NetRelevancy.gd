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


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


# Server, after each tick: each client is told of up to max_introductions_per_tick of the entities it's waiting for, its own first, then
# the nearest to its own (or in id order when it has none), and from then on they're in its snapshots. A spawn packet is made once for
# every client told of that entity this tick.
func introduce() -> void:
	var packets: Dictionary = {} # entity id -> its spawn packet, made once
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or info.dropping or info.waiting.is_empty():
			continue
		for entity_id: int in _introduction_order(peer, info):
			var entity: NetworkEntity = session._entities.get(entity_id)
			info.waiting.erase(entity_id)
			if entity == null or not entity.is_replicated:
				continue
			if not packets.has(entity_id):
				packets[entity_id] = session._spawn_packet(entity)
			session._send(peer, packets[entity_id], true)
			info.known[entity_id] = true
			session.stats["introductions"] = int(session.stats.get("introductions", 0)) + 1


# The entities this client is told of this tick, in order: all it waits for when they fit the limit (in id order); else its own, then
# the nearest to its own entities, up to the limit.
func _introduction_order(peer: int, info: NetworkSessionSingleton.PeerRecord) -> Array:
	var ids: Array = info.waiting.keys()
	ids.sort()
	if session.max_introductions_per_tick <= 0 or ids.size() <= session.max_introductions_per_tick:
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
	ranked.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and (a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]))))
	var order: Array = []
	for i in session.max_introductions_per_tick:
		order.append(ranked[i][2])
	return order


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
	if entity.owner_peer == peer or entity.always_relevant:
		return true
	var distance := get_distance()
	var viewer: Variant = _viewer_of(peer, info)
	var at: Variant = entity.get_position_or_null()
	if distance <= 0.0 or viewer == null or at == null:
		return true # nothing to measure from or to: relevant
	var reach := distance * (1.0 + session.relevancy_leave_margin) if keeping else distance
	return (at as Vector3).distance_squared_to(viewer) <= reach * reach


# Server, every relevancy_interval_ticks: works out each client's relevant entities. One newly relevant waits to be told of
# (_introduce_entities); one no longer relevant is dropped from its waiting list, or, if it was told of it, removed on its machine (a
# DESPAWN) and forgotten for it, so it's told of it again, in full, if it comes back.
# REFACTOR: a scan of every entity for every client; for many players, a range query on the pawn grid (C++) per client. See CHANGELOG.md.
func update() -> void:
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed or info.dropping:
			continue
		for entity: NetworkEntity in session.get_entities():
			if not entity.is_replicated:
				continue
			var entity_id := entity.entity_id
			var known := info.known.has(entity_id)
			var waiting := info.waiting.has(entity_id)
			var relevant := relevant_to(peer, info, entity, known or waiting)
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
	info.simulates.erase(entity_id)
	info.view_since.erase(entity_id)
	info.left_out.erase(entity_id)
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
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.VIEW)
	buffer.put_float((at as Vector3).x)
	buffer.put_float((at as Vector3).y)
	buffer.put_float((at as Vector3).z)
	buffer.put_float(yaw)
	session._send(1, buffer.data_array, false)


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
