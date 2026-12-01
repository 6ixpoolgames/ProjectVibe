# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## A client's spawns waiting to be built: the server's spawn packets queue here and are built a few a frame
## ([member NetworkSessionSingleton.max_builds_per_frame]), its own first, then those in its camera's view, then as they came. Until
## one is built, what snapshots say of it is kept here ([method keep_entry]) and applied at the build, so its parts are still
## acknowledged; a delta it can't read yet hurries it to the front. Split out of the session, which owns one of these.
class_name NetSpawnQueue
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null
var _queue: Array = [] # oldest first: [entity id, type, owner, position, definition, faction]
var _ids := {} # entity id -> true, for each queued
var _kept := {} # entity id -> [tick, snapshot entry]: the newest full entry a snapshot had for it
var _hurried := {} # entity id -> true: a snapshot part waits on it (a delta for it couldn't be read)


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## Queues a spawn to build. False if this id is queued already.
func add(entry: Array) -> bool:
	if _ids.has(int(entry[0])):
		return false
	_queue.append(entry)
	_ids[int(entry[0])] = true
	return true


## True if this entity's spawn is queued, not built yet.
func has(entity_id: int) -> bool:
	return _ids.has(entity_id)


## Drops a queued spawn (a despawn before it was built). True if it was queued.
func remove(entity_id: int) -> bool:
	var at := index_of(entity_id)
	if at >= 0:
		_queue.remove_at(at)
		_forget(entity_id)
	return at >= 0


## A queued spawn's new owner (a change of owner before it was built). True if it was queued.
func set_owner(entity_id: int, new_owner: int) -> bool:
	var at := index_of(entity_id)
	if at >= 0:
		_queue[at][2] = new_owner
	return at >= 0


## Keeps the newest full snapshot entry for a queued spawn, applied when it's built.
func keep_entry(entity_id: int, tick: int, item: Array) -> void:
	var kept: Variant = _kept.get(entity_id)
	if kept == null or int(kept[0]) <= tick:
		_kept[entity_id] = [tick, item]


## Builds this queued spawn next, with this machine's own: a snapshot part can't be acknowledged until it's built.
func hurry(entity_id: int) -> void:
	_hurried[entity_id] = true


## Forgets everything queued (the session ended).
func clear() -> void:
	_queue.clear()
	_ids.clear()
	_kept.clear()
	_hurried.clear()


## True with nothing queued.
func is_empty() -> bool:
	return _queue.is_empty()


# Client, once a frame: builds up to max_builds_per_frame of the queued spawns, this machine's own and hurried ones first, then
# those in its camera's view, then the rest in the order they came (the server sends the nearest first). Ranked once a frame.
func build() -> void:
	if _queue.is_empty():
		return
	var limit := session.max_builds_per_frame if session.max_builds_per_frame > 0 else _queue.size()
	var local := session.get_local_peer()
	var camera := session.get_viewport().get_camera_3d() if session.get_viewport() else null
	var camera_ok := camera != null and camera.is_inside_tree()
	# 0: its own, or one a snapshot part waits on; 1: in the camera's view; 2: the rest. The client knows its camera exactly, so what's
	# on screen is built first.
	var picked: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for i in _queue.size():
		var queued: Array = _queue[i]
		var rank := 2
		if int(queued[2]) == local or _hurried.has(int(queued[0])):
			rank = 0
		elif camera_ok and queued[3] is Vector3 and camera.is_position_in_frustum(queued[3]):
			rank = 1
		if picked[rank].size() < limit:
			picked[rank].append(i)
	var chosen := PackedInt32Array()
	for rank in 3:
		for i in picked[rank]:
			if chosen.size() < limit:
				chosen.append(i)
	chosen.sort()
	var entries: Array = []
	for k in range(chosen.size() - 1, -1, -1): # from the back, so earlier indices stay right
		entries.append(_queue[chosen[k]])
		_queue.remove_at(chosen[k])
	entries.reverse()
	for queued: Array in entries:
		var entity_id := int(queued[0])
		var kept: Variant = _kept.get(entity_id)
		_forget(entity_id)
		if session._entities.has(entity_id):
			continue
		var entity: NetworkEntity = session._create_entity(entity_id, queued[1], queued[2], queued[3], queued[4], queued[5])
		if entity and kept != null:
			session.snapshot_receiver.apply_kept_entry(entity, int(kept[0]), kept[1])


func _forget(entity_id: int) -> void:
	_ids.erase(entity_id)
	_kept.erase(entity_id)
	_hurried.erase(entity_id)


# Where a queued spawn is in the queue, or -1.
func index_of(entity_id: int) -> int:
	if not _ids.has(entity_id):
		return -1
	for i in _queue.size():
		if int(_queue[i][0]) == entity_id:
			return i
	return -1


## Client: how many spawns are waiting to be built ([member NetworkSessionSingleton.max_builds_per_frame]).
func size() -> int:
	return _queue.size()
