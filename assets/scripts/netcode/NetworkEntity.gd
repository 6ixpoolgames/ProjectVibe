# Written by Claude (claude-opus-5-5), 2026-11-04. History: netcode/CHANGELOG.md.
## Makes an entity exist across the network (netcode spec sections 7, 10, 13).
##
## Add it as a child of the entity, after its TickStateComponent. NetworkSession gives it an id (the same on every machine, and what
## anything referring to another entity over the network uses), an owner and a role. Offline it is AUTHORITY and local, nothing is
## sent, and the entity plays as single player. The parent may define optional hooks (see the README, "Hooks on the parent").
## [codeblock]
## # in the entity's scene: TickStateComponent first, then NetworkEntity
## NetworkSession.spawn("pawn", peer_id, Vector3(0, 1, 0))
## [/codeblock]
## Design: netcode spec 7, 10, 13.
extends Node
class_name NetworkEntity

## Sent when its role or owner changes while running (swapping pawns), after its parent hears _on_network_role. A pawn's
## ControllerManager listens, to drop the last owner's input.
signal role_changed(entity: NetworkEntity)
## Despawned with [member lingers] on: it stays, and its holder switches itself off (a pawn hides, stops ticking and stops colliding)
## until it calls [method stop_lingering].
@warning_ignore("unused_signal") # NetworkSession.despawn emits it
signal lingering_started(entity: NetworkEntity)

## What this machine does with the entity: AUTHORITY (server or offline), LOCAL_PREDICTED (your pawn, simulated ahead), REMOTE_FOLLOWING
## (drawn between snapshots), REMOTE_PREDICTED (simulated ahead on its last input) or LOCAL_UNPREDICTED (your pawn, MOBA-style). See the README.
enum Role { AUTHORITY, LOCAL_PREDICTED, REMOTE_FOLLOWING, REMOTE_PREDICTED, LOCAL_UNPREDICTED }

## Off: stays on this machine only, like particles or debris; not spawned anywhere else (not tested yet).
@export var is_replicated: bool = true:
	set(value):
		is_replicated = value
		_tell_snapshots()
## On: other clients simulate this ahead instead of following the server. NetworkSession.default_predicted turns it on everywhere.
@export var is_predicted: bool = false:
	set(value):
		is_predicted = value
		_tell_snapshots()
## On: offline, also keep input history, for a single-player rewind. State is recorded and rounded every tick either way (pawn spec 12.1).
@export var keep_history_offline: bool = false:
	set(value):
		keep_history_offline = value
		refresh_input_saving()

## The node that holds this entity's input, for the server's input hooks (a Pawn's ControllerManager sets itself). Null: the parent.
var input_owner: Node = null
## The same on every machine, given by NetworkSession at spawn. -1 until then.
var entity_id: int = -1
## On: a despawn leaves it lingering, switched off ([signal lingering_started]), until its own code calls [method stop_lingering],
## such as a pawn whose projectiles are still in flight (their hits need it). Off, the default: a despawn frees it at once.
## Server or offline.
@export var lingers := false
## On: every client is told of it wherever it is, as if always in range (relevancy, [member NetworkSession.relevancy_distance]): a
## scoreboard, a game-wide objective. An entity with no position is always relevant anyway.
@export var always_relevant := false
## True while it lingers: despawned, waiting for [method stop_lingering].
var is_lingering := false
## The name it was registered under with NetworkSession.register_type.
var type_name: String = ""
## What kind of entity it is, as a number: its type with a unit's definition and faction. Entities of one kind have the same state
## layout, so a new one can go to a client as its changes from another's (NetworkSession.deltas_from_like_entities). 0: none.
var kind: int = 0
## The peer that sends its input; 0 is the server itself, such as an AI pawn.
var owner_peer: int = 0
## What this machine does with it.
var role: Role = Role.AUTHORITY
## True if this machine provides its input.
var is_local: bool = true
## The NetworkSession that spawned it, or null for an entity made directly.
var session: Node = null
## Its TickStateComponent, a sibling found at configure or ready.
var state: TickStateComponent = null

# Server: how this entity's input is doing, reported in snapshots to its owner.
var last_input_tick: int = -1
var missed_inputs: int = 0

## The fewest ticks of positions kept for lag compensation. The record is sized from the rewind cap
## ([member NetworkSessionSingleton.rewind_cap_seconds]) at the tick rate when the entity is ready, and never smaller than this.
## An entity whose position is in the state store reads its past positions from there and keeps no record of its own.
const HIT_HISTORY_MIN := 16
## The tick phases this entity leaves out while it has nothing to do in them ([method TickDriverSingleton.phases_changed]): input
## unless it hands over a client's input (or runs its own unpredicted pawn's), record unless it keeps its own record of positions.
## Worked out when its role changes; read it, don't set it.
var tick_phases_off := 0
# Where _position_at reads past positions: the state store when it holds them, else this entity's own record (_tick_record). Set with
# the phases (_refresh_tick_phases), from what the store holds, rather than read back off the record phase's bit: that bit is also
# off on a client, where nothing is recorded, and it flipping says nothing about which record holds this tick.
var _positions_from_store := false
var _driver: Node = null
var _root: Node = null
var _hit_ticks := PackedInt64Array()
var _hit_positions := PackedVector3Array()
var _live_position := Vector3.ZERO
var _paused := false # see set_paused


## Called by NetworkSession before the entity enters the tree, so everything below it sees its role from the start.
func configure(new_id: int, new_type: String, new_owner: int, new_role: Role, local: bool, new_session: Node) -> void:
	entity_id = new_id
	type_name = new_type
	owner_peer = new_owner
	role = new_role
	is_local = local
	session = new_session
	_root = get_parent()
	state = _find_state()
	if state == null:
		push_warning("[NetworkEntity] %s has no TickStateComponent, so it has nothing to send" % _root.name)
	elif not state.layout_changed.is_connected(_tell_snapshots):
		state.layout_changed.connect(_tell_snapshots)
		state.native_follow_ended.connect(_on_native_follow_ended)
	_apply_role_to_state()
	_root.set_meta(&"network_entity", self)
	if _root.has_method(&"_on_network_role"):
		_root._on_network_role(self)


func _enter_tree() -> void:
	_driver = get_node_or_null("/root/TickDriver")
	if _driver:
		_driver.register(self)


func _exit_tree() -> void:
	if _driver:
		_driver.unregister(self)


func _notification(what: int) -> void:
	# However it goes (freed directly, not despawned), the receiver stops placing it.
	if what == NOTIFICATION_PREDELETE and session and session.get(&"snapshot_receiver"):
		session.snapshot_receiver.forget_follower(self)


func _ready() -> void:
	_root = get_parent()
	if state == null:
		state = _find_state()
	# Its TickState joins the store when the root is ready, after this: whether its positions are there is worked out again then.
	if state and not state.layout_changed.is_connected(_refresh_tick_phases):
		state.layout_changed.connect(_refresh_tick_phases)
	var size := _hit_history_size()
	_hit_ticks.resize(size)
	_hit_ticks.fill(-1)
	_hit_positions.resize(size)
	_apply_role_to_driver()


# What the server's snapshots need of this entity changed (replicated, predicted, its state's layout): the sender registers it again.
func _tell_snapshots() -> void:
	if session and entity_id > 0 and session.get(&"snapshot_sender"):
		session.snapshot_sender.mark_dirty(self)


## True if this entity is placed from snapshots rather than simulated here.
func follows_snapshots() -> bool:
	return role == Role.REMOTE_FOLLOWING or role == Role.LOCAL_UNPREDICTED


## Changes who owns this entity while running (swapping pawns). Input queued from the old owner is dropped, and the parent hears its role again.
func change_owner(new_owner: int, local: bool, new_role: Role) -> void:
	owner_peer = new_owner
	is_local = local
	last_input_tick = -1
	missed_inputs = 0
	role = new_role
	if state:
		state.forget_queued_input()
	_apply_role_to_state()
	_apply_role_to_driver()
	if _root and _root.has_method(&"_on_network_role"):
		_root._on_network_role(self)
	role_changed.emit(self)


## Changes role while running, when a feature switch changes (NetworkSession.refresh_entities). History starts again from here.
func set_role(new_role: Role) -> void:
	if new_role == role:
		return
	role = new_role
	_apply_role_to_state()
	_apply_role_to_driver()


# Sets the TickStateComponent up for this role: how a rollback treats it, and what it saves.
func _apply_role_to_state() -> void:
	if state == null:
		return
	state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER if follows_snapshots() else TickStateComponent.RollbackMode.RESIMULATE
	state.keep_input_history = is_local
	refresh_input_saving()
	if session and session.get(&"snapshot_receiver"):
		session.snapshot_receiver.note_follow_role(self)


# The C++ follower let go of it: the receiver places it until it's handed over again.
func _on_native_follow_ended(id: int) -> void:
	if session and session.get(&"snapshot_receiver"):
		session.snapshot_receiver.note_native_follow_ended(self, id)


## Works out which inputs the TickStateComponent saves: a server only those a client predicting it needs; offline none unless
## [member keep_history_offline]; a client every tick, for replays. State is recorded every tick everywhere, in the state store.
## [br]An entity NetworkSession never configured (made directly, as tests do) saves everything.
func refresh_input_saving() -> void:
	if state == null:
		return
	var offline: bool = session != null and not session.is_server() and not session.is_client()
	var on_server: bool = role == Role.AUTHORITY and session != null and session.is_server()
	state.skip_input_capture = (on_server and not (is_predicted or session.default_predicted)) or (offline and not keep_history_offline)


## Stops every tick this entity causes (its parent's, its TickState's, its own), or starts them again; state stays as it is.
## [br]While paused it records nothing, so snapshots leave it out. Only for the machine that decides, such as a far-off server AI pawn.
func set_paused(paused: bool) -> void:
	if paused != _paused:
		_paused = paused
		_apply_role_to_driver()


## True while [method set_paused] has stopped it.
func is_paused() -> bool:
	return _paused


# The one place that decides which parts tick. Registers the parent first, since this entity's _tick_input must run after the parent's.
# Something placed from snapshots must not also simulate itself; your own unpredicted pawn still decides its input in _tick_input.
func _apply_role_to_driver() -> void:
	if _driver == null or _root == null or not is_inside_tree():
		return
	if state:
		state.set_recording(not _paused)
	if _paused:
		_driver.unregister(_root)
		_driver.unregister(self)
		if state:
			_driver.unregister(state)
		return
	if follows_snapshots():
		_driver.unregister(_root)
	else:
		_driver.register(_root)
	if state:
		_driver.register(state)
	_driver.register(self)
	_refresh_tick_phases()


# Which tick phases it can leave out now (tick_phases_off): the same tests _tick_input and _tick_record make before doing anything,
# so leaving them out changes nothing but the calls. Most entities (every AI pawn on a server or offline) need neither.
func _refresh_tick_phases() -> void:
	if _root == null:
		return
	var needs_input := (role == Role.LOCAL_UNPREDICTED and _root.has_method(&"_tick_input")) 			or (role == Role.AUTHORITY and not is_local and owner_peer != 0 and state != null)
	_positions_from_store = _positions_in_store()
	var needs_record := role == Role.AUTHORITY and _root is Node3D and not _positions_from_store
	var off := (0 if needs_input else TickDriverSingleton.PHASE_INPUT) | (0 if needs_record else TickDriverSingleton.PHASE_RECORD)
	if off != tick_phases_off:
		tick_phases_off = off
		if _driver:
			_driver.phases_changed(self)


# --- Called by the tick driver -----------------------------------------------------------------

## Server: hands the entity the input its owner sent for this tick. Runs after the parent's own _tick_input.
func _tick_input(dt: float, tick: int) -> void:
	if role == Role.LOCAL_UNPREDICTED and _root.has_method(&"_tick_input"):
		_root._tick_input(dt, tick)
		return
	if role != Role.AUTHORITY or is_local or owner_peer == 0 or state == null:
		return
	if state.apply_input(tick):
		last_input_tick = tick
	else:
		# Only once it has started sending. A client takes a moment to sync its clock after its pawn spawns.
		if last_input_tick >= 0:
			missed_inputs += 1
		var owner_node: Node = input_owner if is_instance_valid(input_owner) else _root
		if owner_node.has_method(&"_network_input_missing"):
			owner_node._network_input_missing()


## Server: remembers where this entity was, so lag compensation can look back. Only for an entity whose position isn't in the state
## store: the store's history is the record otherwise, and the driver leaves this phase out (tick_phases_off).
func _tick_record(tick: int) -> void:
	if role != Role.AUTHORITY or not (_root is Node3D):
		return
	var slot := tick % _hit_ticks.size()
	_hit_ticks[slot] = tick
	_hit_positions[slot] = _root.global_position


# --- Called by NetworkSession ------------------------------------------------------------------

## Client: places a snapshot-driven entity between snapshots for this render tick. newest_snapshot_tick: the newest snapshot this
## client has (see [method TickStateComponent.follow_server_at]).
func follow_server(render_tick: float, allow_extrapolation: bool = true, newest_snapshot_tick: int = -1) -> void:
	if state == null:
		return
	state.follow_server_at(render_tick, allow_extrapolation, newest_snapshot_tick)
	if _root.has_method(&"_on_network_interpolated"):
		_root._on_network_interpolated()


## The server's cleaned-up version of a client's input.
func clean_input(values: Dictionary) -> Dictionary:
	var owner_node: Node = input_owner if is_instance_valid(input_owner) else _root
	if owner_node.has_method(&"sanitize_network_input"):
		return owner_node.sanitize_network_input(values)
	return values


## Client: tells the parent a correction moved it by this much, so it can hide the jump on its visible model.
func tell_corrected(jump: Variant) -> void:
	if _root.has_method(&"_on_network_corrected"):
		_root._on_network_corrected(jump)


## The parent's global position, or null if it has none.
func get_position_or_null() -> Variant:
	if _root is Node3D or _root is Node2D:
		return _root.global_position
	return null


# --- Lag compensation --------------------------------------------------------------------------

## Server: moves this entity to where it was on a past tick, in the collision world too. False if it has no record of then.
func rewind_to(view_tick: float) -> bool:
	if not (_root is Node3D):
		return false
	var before := floori(view_tick)
	var found_before: Variant = _position_at(before)
	if found_before == null:
		return false
	var position: Vector3 = found_before
	var found_after: Variant = _position_at(before + 1)
	if found_after != null:
		position = position.lerp(found_after, view_tick - before)
	_live_position = _root.global_position
	_root.global_position = position
	if state:
		state.sync_collision()
	return true


## Server: back to the present after a rewind.
func restore_after_rewind() -> void:
	_root.global_position = _live_position
	if state:
		state.sync_collision()


# Ticks of positions to keep: the rewind cap at the tick rate, two over for interpolating past the cap's edge. A cap of a second
# at 60 ticks is 62. Sized once, at ready: the server sets its tick rate before entities spawn.
func _hit_history_size() -> int:
	var session := get_node_or_null("/root/NetworkSession") as NetworkSessionSingleton
	if session == null or _driver == null:
		return HIT_HISTORY_MIN
	return maxi(HIT_HISTORY_MIN, ceili(session.rewind_cap_seconds * float(_driver.get_tick_rate())) + 2)


# True if the state store holds this entity's positions as far back as a rewind can go, so it needs no record of its own.
func _positions_in_store() -> bool:
	return state != null and state.has_position_history(_hit_ticks.size() if not _hit_ticks.is_empty() else _hit_history_size())


# Where it was at the end of a tick, in world space, or null if nothing is kept for that tick: from the store when it holds the
# positions, else from its own record.
func _position_at(tick: int) -> Variant:
	if _positions_from_store:
		return state.get_position_at(tick) if state else null
	return _hit_position_at(tick)


func _hit_position_at(tick: int) -> Variant:
	if tick < 0 or _hit_ticks.is_empty():
		return null
	var slot := tick % _hit_ticks.size()
	if _hit_ticks[slot] == tick:
		return _hit_positions[slot]
	return null


func _find_state() -> TickStateComponent:
	for child in _root.get_children():
		if child is TickStateComponent:
			return child
	return null


## Ends a linger: the entity is freed now, everywhere. Its own code calls this when nothing needs it any more; callable at any time,
## a game's or a test's way to force it. Nothing happens if it isn't lingering.
func stop_lingering() -> void:
	if is_lingering and is_instance_valid(session):
		session.end_linger(entity_id)
