# Written by Claude (claude-opus-5-5), 2026-12-02 (a ProjectBase fork addition; see FORK.md).
## The effects' update pass: every effect player in the tree, updated together once a frame.
## Players join when they enter the tree and leave when they exit; the pass runs on the tree's process_frame, so no effect
## needs its own _process call, the frame's shared work (the camera's frustum) is done once, and a future C++
## pass has one place to take over. A player the game pauses or disables (can_process off) is skipped. To drive one by hand
## (tests, measures), set its [code]process_mode[/code] to disabled and call its [code]_process[/code].
extends RefCounted


static var _players: Array = [] # untyped: a player freed mid-pass must not fail a typed read
static var _tree: SceneTree = null
static var _frame := -1
static var _frustum_frame := -1
static var _frustum_camera: Camera3D = null
static var _frustum: Array[Plane] = []


## Adds a player to the pass (on entering the tree). Its own _process is switched off: the pass drives it.
static func add(player: Node) -> void:
	if not _players.has(player):
		_players.append(player)
	_hook(player.get_tree())


## Takes a player out of the pass (on leaving the tree).
static func remove(player: Node) -> void:
	_players.erase(player)


## Whether the pass drives this player.
static func has(player: Node) -> bool:
	return _players.has(player)


## How many players the pass drives.
static func size() -> int:
	return _players.size()


## Updates every player once for this frame; a second call in the same frame does nothing.
static func update_all(delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _frame:
		return
	_frame = frame
	# The GPU clock isn't advanced here: the first effect that updates does it (core.process), so with every effect paused or
	# driven by hand the clock keeps the time those effects are given.
	# A copy: an effect's finished signal can free other effects, and freeing one changes the list.
	for player in _players.duplicate():
		if is_instance_valid(player) and player.is_inside_tree() and player.can_process():
			player.core.process(delta)


## The camera's frustum planes, worked out once a frame per camera (every effect's off-screen check reads them).
static func frustum(camera: Camera3D) -> Array[Plane]:
	var frame := Engine.get_process_frames()
	if frame != _frustum_frame or camera != _frustum_camera:
		_frustum_frame = frame
		_frustum_camera = camera
		_frustum = camera.get_frustum()
	return _frustum


static func _hook(tree: SceneTree) -> void:
	if tree == null or tree == _tree:
		return
	if _tree != null and is_instance_valid(_tree) and _tree.process_frame.is_connected(_on_process_frame):
		_tree.process_frame.disconnect(_on_process_frame)
	_tree = tree
	tree.process_frame.connect(_on_process_frame)


static func _on_process_frame() -> void:
	if _tree == null or not is_instance_valid(_tree) or _tree.root == null:
		return
	update_all(_tree.root.get_process_delta_time())
