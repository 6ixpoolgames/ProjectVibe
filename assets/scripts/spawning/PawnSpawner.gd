# Written by Claude (claude-opus-5-5), 2026-11-10. History: spawning/CHANGELOG.md.
## Keeps a number of pawns of one type alive, replacing each that dies after a delay.
##
## Put one in a level and set it in the inspector (pawn spec 8.9). Server or offline only; it spawns through GameMode.spawn_manager,
## which it needs. With [member spawn_group] empty, pawns appear within [member scatter_radius] of the spawner; with a group, at
## SpawnPoints that accept the pawn's team (see the SpawnManager README). It fills up to [member keep_alive] when switched on and
## whenever fewer are alive; a dead pawn's body goes after [member body_ticks] and a fresh replacement is due [member respawn_ticks]
## later (a pawn removed another way counts as a death). All delays count ticks, so pausing the tick driver pauses them.
## [codeblock]
## spawner.active = true          # starts filling; false stops spawning and leaves its pawns where they are
## spawner.refill_now()           # fills up at once, skipping the replacements' wait
## spawner.get_alive()            # its living pawns
## [/codeblock]
class_name PawnSpawner
extends Node3D

## The group every PawnSpawner is in, so a [MatchStarter] can fill them all while loading.
const GROUP := &"pawn_spawners"

## Sent for each pawn it spawns.
signal spawned(pawn: Pawn)
## Sent when one of its pawns dies.
signal pawn_died(pawn: Pawn)

## On: it keeps its pawns topped up. A game that starts its match later (such as after a menu) can leave this off and turn it on.
@export var active := true:
	set(value):
		active = value
		if active and is_inside_tree():
			_update.call_deferred() # deferred, so setting it from _ready or a signal doesn't spawn halfway through
## The NetworkSession type name to spawn (NetworkSession.register_type). Empty, the default: it spawns nothing, and warns once.
@export var pawn_type := ""
## Units instead of a type: what it spawns, by weight ([SpawnList]). Wins over [member pawn_type]; empty with a [member faction], the
## faction's own list.
@export var spawn_list: SpawnList
## The side its units are on ([Faction]): their team, and its dispositions come into play. Empty: the units' body scenes' team.
@export var faction: Faction
## How many living pawns it keeps.
@export_range(0, 1000, 1, "or_greater") var keep_alive := 3
## Ticks at 60 a second from a death to its replacement (300: 5 s).
@export_range(0, 36000, 1, "or_greater") var respawn_ticks := 300
## Ticks at 60 a second a dead pawn's body stays before it's removed (180: 3 s). Below 0: never removed.
@export_range(-1, 36000, 1, "or_greater") var body_ticks := 180
## How many it spawns in all, then stops. 0: no limit.
@export_range(0, 100000, 1, "or_greater") var total_limit := 0
## Spawn points to use, by group. Empty: around the spawner itself.
@export var spawn_group: StringName = &""
## With no group: how far from the spawner, in metres, a pawn may appear.
@export_range(0.0, 100.0, 0.1, "or_greater") var scatter_radius := 3.0
## On: it waits while the ground around it isn't loaded.
@export var only_where_loaded := true
## How much ground around the spawner must be loaded, in metres.
@export var loaded_margin := 2.0

var _alive: Array[int] = [] # instance ids of its living pawns; ids, because a freed pawn can't sit in a typed array
var _waiting: Array[int] = [] # the tick each replacement still waiting is due
var _dead := {} # instance id of a pawn of ours that died -> the tick its replacement is due, so a revive can take it back
var _spawned_total := 0
var _warned := false


func _init() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	var driver := get_node_or_null("/root/TickDriver")
	if driver:
		# Once a tick, not once a frame: a frame that runs two ticks then spawns on the same ticks as two frames of one, so replays
		# and orders-only runs agree. (The driver never sends after_tick for a rollback's replayed ticks.)
		driver.after_tick.connect(func(_dt: float, _tick: int) -> void: _update())
	if active:
		_update.call_deferred()


## Fills up now, without waiting for the replacements' delays, as fast as [member SpawnManager.max_spawns_per_tick] allows.
func refill_now() -> void:
	_waiting.clear()
	_update()


## True when it has nothing to spawn now: switched off, at [member keep_alive] (counting replacements waiting), or at its
## [member total_limit]. A [MatchStarter] waits for this while loading.
func is_filled() -> bool:
	if not active or (total_limit > 0 and _spawned_total >= total_limit):
		return true
	var alive := 0
	for id in _alive:
		if instance_from_id(id) != null:
			alive += 1
	return keep_alive - alive - _waiting.size() <= 0


## Spawns what's missing now, as fast as the spawn manager's budget allows, without waiting for the next tick: for a loading phase,
## where no ticks run.
func update_now() -> void:
	_update()


## Its living pawns.
func get_alive() -> Array[Pawn]:
	var out: Array[Pawn] = []
	for id in _alive:
		var pawn := instance_from_id(id) as Pawn
		if pawn:
			out.append(pawn)
	return out


## How many it has spawned in all.
func get_spawned_total() -> int:
	return _spawned_total


var _warned_no_type := false

# Between ticks, and when switched on: drop pawns that are gone, then spawn what's missing and not waiting.
func _update() -> void:
	if not active or not is_inside_tree():
		return
	var session := get_node_or_null("/root/NetworkSession")
	if session and session.is_client():
		return
	var manager := _manager()
	if manager == null:
		return
	var now: int = TickDriver.tick
	# One that died and was brought back (a revive) is ours again, and its replacement is no longer wanted.
	for pawn_id: int in _dead.keys():
		var back := instance_from_id(pawn_id) as Pawn
		if back == null:
			_dead.erase(pawn_id)
		elif not back.is_dead():
			var due: int = _dead[pawn_id]
			_dead.erase(pawn_id)
			_alive.append(pawn_id)
			var at := _waiting.find(due)
			if at >= 0:
				_waiting.remove_at(at) # its replacement isn't wanted now (one already made stays: the revive came late)
	for i in range(_alive.size() - 1, -1, -1):
		if instance_from_id(_alive[i]) == null: # removed without dying: a replacement is due as for a death
			_alive.remove_at(i)
			_waiting.append(now + TickDriver.ticks_at_rate(respawn_ticks))
	# filter() keeps the replacements not due yet.
	_waiting = _waiting.filter(func(due: int) -> bool: return due > now)
	var missing := keep_alive - _alive.size() - _waiting.size()
	if missing <= 0:
		return
	if only_where_loaded and not _ground_loaded():
		return
	var units: SpawnList = spawn_list if spawn_list else (faction.spawn_list if faction else null)
	if units == null and pawn_type == "": # nothing chosen to spawn; said once
		if not _warned_no_type:
			_warned_no_type = true
			push_warning("PawnSpawner '%s' has no spawn_list, faction or pawn_type, so it spawns nothing." % name)
		return
	# The spawn manager's per-tick budget, shared by every spawner: what's left over is spawned on the next ticks.
	for i in mini(missing, manager.spawns_left_this_tick()):
		if total_limit > 0 and _spawned_total >= total_limit:
			return
		var pawn: Pawn = null
		if units:
			# The list's pick for this spawner's nth spawn: the same units in the same order on every run.
			var unit := units.pick(_spawned_total)
			if unit == null:
				return
			if spawn_group != &"":
				pawn = manager.spawn_unit(unit, faction, spawn_group)
			else:
				pawn = manager.spawn_unit_near(unit, faction, self, scatter_radius)
		else:
			pawn = manager.spawn(pawn_type, spawn_group) if spawn_group != &"" else manager.spawn_near(pawn_type, self, scatter_radius)
		if pawn == null:
			return # no point, or the type isn't registered: SpawnManager has warned
		_spawned_total += 1
		_alive.append(pawn.get_instance_id())
		if pawn.ability_manager: # died is the AbilityManager's signal
			pawn.ability_manager.died.connect(_on_died.bind(pawn.get_instance_id()))
		spawned.emit(pawn)


func _on_died(pawn: Pawn, _hit: HitInfo, pawn_id: int) -> void:
	_alive.erase(pawn_id)
	var due: int = TickDriver.tick + TickDriver.ticks_at_rate(respawn_ticks)
	_waiting.append(due)
	_dead[pawn_id] = due
	pawn_died.emit(pawn)
	var manager := _manager()
	if body_ticks >= 0 and manager:
		manager.after_ticks(body_ticks, _remove_body.bind(pawn_id))


func _remove_body(pawn_id: int) -> void:
	var pawn := instance_from_id(pawn_id) as Pawn
	if pawn == null or not pawn.is_dead():
		return # already gone, or brought back by something else
	var entity := pawn.get_network_entity()
	var session := get_node_or_null("/root/NetworkSession")
	if entity and session:
		session.despawn(entity.entity_id)
	else:
		pawn.queue_free()


func _manager() -> SpawnManager:
	var game_mode := get_node_or_null("/root/GameMode")
	var manager: SpawnManager = game_mode.spawn_manager if game_mode else null
	if manager == null and not _warned:
		_warned = true
		push_warning("PawnSpawner '%s': there's no SpawnManager in GameMode, so it can't spawn." % name)
	return manager


# The rule SignificanceManager uses (TerrainGenerator.ground_loaded_around). No terrain: always loaded.
func _ground_loaded() -> bool:
	return TerrainGenerator.ground_loaded_around(get_tree().get_nodes_in_group(TerrainGenerator.GROUP), global_position, loaded_margin)
