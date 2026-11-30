# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## A client's spawns waiting to be built: the server's spawn packets queue here and are built a few a frame
## ([member NetworkSessionSingleton.max_builds_per_frame]), its own first, then those in its camera's view, then as they came. Until
## one is built, snapshot parts holding it aren't acknowledged, so the server sends its state again. Split out of the session, which
## owns one of these.
class_name NetSpawnQueue
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null
var _queue: Array = [] # oldest first: [entity id, type, owner, position, definition, faction]


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## Queues a spawn to build. False if this id is queued already.
func add(entry: Array) -> bool:
	if index_of(int(entry[0])) >= 0:
		return false
	_queue.append(entry)
	return true


## Drops a queued spawn (a despawn before it was built). True if it was queued.
func remove(entity_id: int) -> bool:
	var at := index_of(entity_id)
	if at >= 0:
		_queue.remove_at(at)
	return at >= 0


## A queued spawn's new owner (a change of owner before it was built). True if it was queued.
func set_owner(entity_id: int, new_owner: int) -> bool:
	var at := index_of(entity_id)
	if at >= 0:
		_queue[at][2] = new_owner
	return at >= 0


## Forgets everything queued (the session ended).
func clear() -> void:
	_queue.clear()


## True with nothing queued.
func is_empty() -> bool:
	return _queue.is_empty()


# Client, once a frame: builds up to max_builds_per_frame of the queued spawns, this machine's own first, then those in its camera's
# view, then the rest in the order they came (the server sends the nearest first).
func build() -> void:
	var limit := session.max_builds_per_frame if session.max_builds_per_frame > 0 else _queue.size()
	var local := session.get_local_peer()
	var camera := session.get_viewport().get_camera_3d() if session.get_viewport() else null
	# 0: its own; 1: in the camera's view; 2: the rest. The client knows its camera exactly, so what's on screen is built first.
	var rank := func(queued: Array) -> int:
		if int(queued[2]) == local:
			return 0
		if camera and camera.is_inside_tree() and queued[3] is Vector3 and camera.is_position_in_frustum(queued[3]):
			return 1
		return 2
	for wanted in 3:
		var i := 0
		while i < _queue.size() and limit > 0:
			var queued: Array = _queue[i]
			if rank.call(queued) != wanted:
				i += 1
				continue
			_queue.remove_at(i)
			limit -= 1
			if not session._entities.has(int(queued[0])):
				session._create_entity(queued[0], queued[1], queued[2], queued[3], queued[4], queued[5])
		if limit <= 0:
			return


# Where a queued spawn is in the queue, or -1.
func index_of(entity_id: int) -> int:
	for i in _queue.size():
		if int(_queue[i][0]) == entity_id:
			return i
	return -1


## Client: how many spawns are waiting to be built ([member NetworkSessionSingleton.max_builds_per_frame]).
func size() -> int:
	return _queue.size()
