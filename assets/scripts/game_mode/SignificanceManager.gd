# Written by Claude (claude-opus-5-5), 2026-11-07. History: game_mode/CHANGELOG.md.
## How much each AI pawn matters now, and so how much work it gets (Unreal's significance manager): switched off where the ground
## around it isn't loaded, run less often the farther it is from the viewers, and every pawn's most (the load ladder) by how loaded the
## ticks are.
##
## A module of GameMode (GameMode.significance_manager), server or offline only. An AI pawn runs only while every chunk within
## [member edge_margin] of it is built; a pawn that keeps the world loaded ([method Pawn.is_keeping_world_loaded]) is always left on,
## and a possession is checked at once. A pawn that's off stops its NetworkEntity and TickState and is left out of snapshots. Pawns
## register with [method add_pawn] and [method remove_pawn] (Pawn does both) and need a [code]set_frozen(frozen)[/code].
## [br]
## It also sets [member Pawn.tick_step] for each running AI pawn: every tick within [member full_rate_within_chunks] chunks of the
## nearest viewer (pawns a player has, and this machine's player's camera), every 2nd up to [member every_4th_tick_beyond_chunks],
## every 4th beyond, and never less often than TickDriver.load_step. Distance is in whole chunk rings, not metres, so pawns in one
## chunk share a rate. A pawn a player has always runs every tick. A game can listen to [signal ai_deactivated] and
## [signal ai_activated] to simulate switched-off pawns more cheaply.
## [br]
## Its AI can sense and decide less often too ([member AIManager.interval_floor_ticks]): at most every
## [member ai_interval_at_step_2_ticks] while it runs every 2nd tick, [member ai_interval_at_step_4_ticks] every 4th, and
## [member distant_ai_interval_ticks] beyond [member distant_beyond_chunks]. All 0 by default: the AI's own intervals. Design: pawn
## spec 8.21, scaling spec 7.1.
class_name SignificanceManager
extends GameModeModule

## Sent when a pawn is switched off, because the ground around it isn't loaded.
signal ai_deactivated(pawn: Node3D)
## Sent when a pawn is switched back on.
signal ai_activated(pawn: Node3D)

## How close a pawn may get to unbuilt ground, in metres. It has to be further than the pawn moves between its checks,
## about 0.5 m for a walking pawn at the default of 6 ticks.
@export var edge_margin := 2.0
## Each pawn is checked once in this many ticks, at 60 a second (converted to the tick rate), so a big horde isn't all checked at once.
@export_range(1, 60, 1) var spread_over_ticks := 6
## The most pawns checked in one tick, however many there are. A very large horde takes longer to get through, so with a lot of fast
## pawns, raise edge_margin too. A removed chunk is always handled at once, so this only delays walking to an edge.
@export_range(1, 100000, 1, "or_greater") var max_checks_per_tick := 500
## On, AI pawns far from every viewer run every 2nd or 4th tick (pawn spec 8.21). Off, distance changes nothing (the load ladder
## still applies).
@export var steps_by_distance := true
## Within this many chunks of the nearest viewer, an AI pawn runs every tick. Counted in whole rings of chunks.
@export_range(0.25, 64.0, 0.25, "or_greater") var full_rate_within_chunks := 2.0
## Beyond this many chunks of the nearest viewer, every 4th tick; between the two, every 2nd.
@export_range(0.25, 64.0, 0.25, "or_greater") var every_4th_tick_beyond_chunks := 4.0

@export_group("AI intervals")
## While an AI pawn runs every 2nd tick, its sensing passes, refreshes and regular decisions come at most this often, in ticks at 60 a
## second (each keeps its own interval when that's longer). 0: their own intervals.
@export_range(0, 600, 1, "or_greater") var ai_interval_at_step_2_ticks := 0
## The same while it runs every 4th tick (far off, or the load ladder at step 4). A run every 4th tick already covers 4 ticks, so an
## interval under about 8 changes little; 0: their own intervals.
@export_range(0, 600, 1, "or_greater") var ai_interval_at_step_4_ticks := 0
## Beyond this many chunks of the nearest viewer, an AI pawn is distant, and [member distant_ai_interval_ticks] applies. Counted in
## whole rings of chunks, as the steps are.
@export_range(0.25, 256.0, 0.25, "or_greater") var distant_beyond_chunks := 8.0
## A distant AI pawn's sensing and regular decisions come at most this often, in ticks at 60 a second (a step's own setting still
## applies if longer). 0: as for its step.
@export_range(0, 600, 1, "or_greater") var distant_ai_interval_ticks := 0
@export_group("")

var _pawns: Array[Node3D] = []
var _inactive: Dictionary = {} # pawn -> true
var _next_pawn := 0
var _session: Node = null
var _terrains: Array[TerrainGenerator] = []
var _connected_terrains := {} # TerrainGenerator -> true
var _check_everyone := false
var _viewers := PackedVector3Array() # where the viewers are this frame
var _chunk_size := 64.0 # from the first terrain, for the distances
var _driver: Node = null


func _init() -> void:
	# Without the tick driver: after ChunkStreamer's -200, so new ground counts, and before pawns that tick themselves.
	process_physics_priority = -150


## The load ladder's rule: how often every AI pawn may run, from how loaded the ticks are. Empty: the base's numbers.
@export var load_ladder: LoadLadder

## The load ladder on or off: a match option ([member LoadLadder.enabled]).
var load_ladder_enabled: bool:
	get:
		return load_ladder.enabled if load_ladder else true
	set(value):
		if load_ladder == null:
			load_ladder = LoadLadder.new()
		load_ladder.enabled = value


func _on_module_added(game_mode: GameModeSingleton) -> void:
	game_mode.significance_manager = self
	# A Resource export can't default to a new one in the inspector, so the base's numbers are made here when it's empty.
	if load_ladder == null:
		load_ladder = LoadLadder.new()
	_session = get_node_or_null("/root/NetworkSession")
	# With the tick driver, the checks run before each tick, so which pawns are checked when doesn't depend on how many ticks a frame
	# runs (deterministic, as the landing schedule is).
	_driver = get_node_or_null("/root/TickDriver")
	if _driver and not _driver.before_tick.is_connected(_on_before_tick):
		_driver.before_tick.connect(_on_before_tick)
	if _driver:
		_driver.load_ladder = load_ladder # the driver measures; this module's rule decides the step
	# Every pawn once it's ready (its parts set up), and at once every pawn already there (EntityRegistry).
	EntityRegistry.subscribe(self, EntityRegistry.Order.SIGNIFICANCE, true, true)


## [EntityRegistry]: a pawn joined and is ready, so it's watched.
func entity_joined(entity: Node) -> void:
	add_pawn(entity as Node3D)


## [EntityRegistry]: a pawn left.
func entity_left(entity: Node) -> void:
	remove_pawn(entity as Node3D)


func _on_module_removed(game_mode: GameModeSingleton) -> void:
	game_mode.significance_manager = null
	EntityRegistry.unsubscribe(self)
	if _driver and _driver.before_tick.is_connected(_on_before_tick):
		_driver.before_tick.disconnect(_on_before_tick)
	if _driver and _driver.load_ladder == load_ladder:
		_driver.load_ladder = null
	for pawn: Node3D in _inactive.keys():
		if is_instance_valid(pawn):
			_set_active(pawn, true)
	_inactive.clear()
	for pawn: Variant in _pawns: # back to every tick, and the AI's own intervals
		if is_instance_valid(pawn) and &"tick_step" in pawn:
			pawn.tick_step = 1
			var ai: Object = pawn.get(&"ai")
			if ai:
				ai.interval_floor_ticks = 0


## The settings a start menu may offer (GameModeModule.get_match_options).
func get_match_options() -> PackedStringArray:
	return PackedStringArray(["steps_by_distance", "full_rate_within_chunks", "every_4th_tick_beyond_chunks", "load_ladder_enabled"])


## Starts watching a pawn. Adding the same one twice does nothing.
func add_pawn(pawn: Node3D) -> void:
	if pawn != null and not _pawns.has(pawn):
		_pawns.append(pawn)
		# A pawn a player takes or lets go is checked at once (its ControllerManager's signal), rather than at its next turn.
		var controllers: Node = pawn.get(&"controller_manager")
		if controllers and not controllers.possession_changed.is_connected(_on_possession_changed):
			controllers.possession_changed.connect(_on_possession_changed)
		_refresh_terrains()
		_check_pawn(pawn) # at once, so a pawn spawned out where there's no ground never takes a tick there


## Stops watching a pawn, such as one leaving the tree. If it was off, it goes back on.
func remove_pawn(pawn: Node3D) -> void:
	_pawns.erase(pawn)
	var controllers: Node = pawn.get(&"controller_manager") if is_instance_valid(pawn) else null
	if controllers and controllers.possession_changed.is_connected(_on_possession_changed):
		controllers.possession_changed.disconnect(_on_possession_changed)
	if _inactive.has(pawn):
		_inactive.erase(pawn)
		if is_instance_valid(pawn):
			_set_active(pawn, true)


## False while this pawn is switched off.
func is_active(pawn: Node3D) -> bool:
	return not _inactive.has(pawn)


## How many watched pawns run at each step now, for diagnostics: {1: n, 2: n, 4: n}. Frozen pawns aren't counted.
func get_step_counts() -> Dictionary:
	var counts := {1: 0, 2: 0, 4: 0}
	for pawn: Variant in _pawns:
		if is_instance_valid(pawn) and not _inactive.has(pawn) and &"tick_step" in pawn:
			var step: int = pawn.tick_step
			counts[step] = counts.get(step, 0) + 1
	return counts


## How many pawns are off right now.
func get_inactive_count() -> int:
	return _inactive.size()


## How many pawns are watched, on or off.
func get_watched_count() -> int:
	return _pawns.size()


func _physics_process(_delta: float) -> void:
	if not _on_ticks():
		_timed_check()


func _on_before_tick(_dt: float, _tick: int) -> void:
	if _on_ticks() and not TickDriver.is_resimulating():
		_timed_check()


func _timed_check() -> void:
	var started := PerfScopes.begin() # timed for diagnostics (PerfScopes)
	_check_pawns()
	PerfScopes.end(&"ai.activation", started)


# True while the tick driver runs: the checks are on its ticks then.
func _on_ticks() -> bool:
	return _driver != null and _driver.active


# The work itself, timed by _timed_check.
func _check_pawns() -> void:
	if _pawns.is_empty():
		return
	_refresh_terrains()
	_find_viewers()
	if _check_everyone:
		_check_everyone = false
		for pawn: Variant in _pawns:
			if is_instance_valid(pawn):
				_check_pawn(pawn)
	var count := mini(ceili(float(_pawns.size()) / TickDriver.ticks_at_rate(spread_over_ticks)), max_checks_per_tick)
	for i in count:
		if _pawns.is_empty():
			return
		_next_pawn = (_next_pawn + 1) % _pawns.size()
		var pawn: Node3D = _pawns[_next_pawn]
		if is_instance_valid(pawn):
			_check_pawn(pawn)
		else:
			_pawns.remove_at(_next_pawn)
			_inactive.erase(pawn)


func _check_pawn(pawn: Node3D) -> void:
	if _session != null and _session.is_client():
		return
	if not pawn.is_inside_tree():
		return
	var as_pawn := pawn as Pawn
	# A pawn that keeps the world loaded always has ground.
	var keeps_loaded: bool = as_pawn != null and as_pawn.is_keeping_world_loaded()
	var has_ground := keeps_loaded or _has_ground_around(pawn.global_position)
	if has_ground and _inactive.has(pawn):
		_inactive.erase(pawn)
		_set_active(pawn, true)
		ai_activated.emit(pawn)
	elif not has_ground and not _inactive.has(pawn):
		_inactive[pawn] = true
		_set_active(pawn, false)
		ai_deactivated.emit(pawn)
	# How often it runs, while it runs, and how often its AI senses and decides. A Pawn's members are read as members, and whether it has
	# a player asked once: this runs for a sixth of the pawns every tick.
	if has_ground and as_pawn != null:
		var ring := _nearest_ring(pawn)
		var player := as_pawn.controller_manager != null and as_pawn.controller_manager.has_player()
		var step := _step_for(ring, player)
		as_pawn.tick_step = step
		if as_pawn.ai:
			as_pawn.ai.interval_floor_ticks = _interval_floor_for(step, ring, player)
	elif has_ground and &"tick_step" in pawn:
		var ring := _nearest_ring(pawn)
		var step := _step_at(pawn, ring)
		pawn.tick_step = step
		var ai: Object = pawn.get(&"ai")
		if ai:
			ai.interval_floor_ticks = _interval_floor_at(pawn, step, ring)


## How often this pawn should run now: 1 (every tick), 2 or 4. See the class description.
func step_for(pawn: Node3D) -> int:
	return _step_at(pawn, _nearest_ring(pawn))


## The fewest ticks (at 60 a second) between this pawn's AI sensing passes and decisions now, from its step and distance (the "AI
## intervals" settings): 0 for none. See the class description.
func interval_floor_for(pawn: Node3D) -> int:
	var ring := _nearest_ring(pawn)
	return _interval_floor_at(pawn, _step_at(pawn, ring), ring)


func _step_at(pawn: Node3D, ring: int) -> int:
	return _step_for(ring, _has_player(pawn))


func _step_for(ring: int, player: bool) -> int:
	if player:
		return 1
	var step := 1
	if ring >= 0:
		if ring >= every_4th_tick_beyond_chunks:
			step = 4
		elif ring >= full_rate_within_chunks:
			step = 2
	return maxi(step, TickDriver.load_step)


func _interval_floor_at(pawn: Node3D, step: int, ring: int) -> int:
	return _interval_floor_for(step, ring, _has_player(pawn))


func _interval_floor_for(step: int, ring: int, player: bool) -> int:
	if player:
		return 0
	var floor_ticks := ai_interval_at_step_4_ticks if step >= 4 else (ai_interval_at_step_2_ticks if step >= 2 else 0)
	if ring >= 0 and ring >= distant_beyond_chunks:
		floor_ticks = maxi(floor_ticks, distant_ai_interval_ticks)
	return floor_ticks


# The nearest viewer's ring of chunks around this pawn, in whole chunks (see the class description); -1 with distance steps off or no
# viewers. The ring is the larger of the two grid steps between the chunks, so a ring is a square of chunks round the viewer's.
func _nearest_ring(pawn: Node3D) -> int:
	if not steps_by_distance or _viewers.is_empty():
		return -1
	var at := _chunk_of(pawn.global_position)
	var nearest := 1 << 30
	for viewer in _viewers:
		var from := _chunk_of(viewer)
		nearest = mini(nearest, maxi(absi(at.x - from.x), absi(at.y - from.y)))
	return nearest


func _has_player(pawn: Node3D) -> bool:
	var controllers: Node = pawn.get(&"controller_manager")
	return controllers != null and controllers.has_player()


# The chunk-sized square a position is in, counted from the world origin (x and z). The same squares as the terrain's chunks when it
# sits at the origin; either way, pawn and viewer are measured on the same squares.
func _chunk_of(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / _chunk_size), floori(at.z / _chunk_size))


# The viewers this frame: pawns a player has, and this machine's player's camera while it's in use.
func _find_viewers() -> void:
	_viewers.clear()
	_chunk_size = 64.0
	for terrain in _terrains:
		if is_instance_valid(terrain):
			_chunk_size = terrain.chunk_size
			break
	# A pawn with a player has its streaming source in the sources' group (PawnStreamingSource), so only those few are looked at.
	for node in get_tree().get_nodes_in_group(StreamingSource.GROUP):
		var source := node as PawnStreamingSource
		var pawn := source.pawn if source else null
		if pawn and pawn.controller_manager and pawn.controller_manager.has_player():
			_viewers.append(pawn.global_position)
	var game_mode: Node = get_node_or_null(^"/root/GameMode")
	var coordinator: PossessionCoordinator = game_mode.possession_coordinator if game_mode else null
	var camera: Camera3D = coordinator.controller.camera if coordinator and coordinator.controller else null
	if camera and camera.is_inside_tree() and camera.current:
		_viewers.append(camera.global_position)


## True if some terrain has all the chunks around this position, or if there are no terrains to ask.
func _has_ground_around(at: Vector3) -> bool:
	return TerrainGenerator.ground_loaded_around(_terrains, at, edge_margin)


## Finds the terrains again, and listens for chunks going away on any new ones.
func _refresh_terrains() -> void:
	_terrains.clear()
	for node in get_tree().get_nodes_in_group(TerrainGenerator.GROUP):
		var terrain := node as TerrainGenerator
		if terrain != null:
			_terrains.append(terrain)
			if not _connected_terrains.has(terrain):
				_connected_terrains[terrain] = true
				terrain.chunk_removed.connect(_on_chunk_removed)


## A pawn could be standing on it, and can't wait for its turn in the staggered checks. During a tick (chunks unload in before_tick,
## at most one a tick) everyone is checked at once, before the tick runs; without the tick driver, at the next check.
func _on_chunk_removed(_key: Vector2i) -> void:
	_check_everyone = true
	if _on_ticks():
		_check_pawns()


func _on_possession_changed(pawn: Node3D, _has_player: bool) -> void:
	if is_instance_valid(pawn) and _pawns.has(pawn):
		_check_pawn(pawn)


func _set_active(pawn: Node3D, active: bool) -> void:
	if pawn.has_method(&"set_frozen"):
		pawn.set_frozen(not active)
