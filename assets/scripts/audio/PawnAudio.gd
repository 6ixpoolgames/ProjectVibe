# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## Plays each pawn's sounds ([PawnSounds]) through the [SoundManager]: its abilities as they start, being hit, dying, and footsteps.
## A module of GameMode; it needs a SoundManager too.
## [br][br]
## It only listens and watches. Abilities: [signal AbilityManager.ability_started] on the pawns this machine runs (a client for its own
## pawn's prediction), [signal AbilityManager.ability_started_drawn] on those it only draws (from their snapshots); starts re-run while the tick driver re-simulates after a rollback are
## skipped, and so is a start already heard (the same ability and tick), so a corrected prediction doesn't play twice. Hits and
## deaths: from the pawn's state, which every machine has, since a hit is decided on the server only: Health going down is a hit,
## becoming dead a death. Footsteps: how far a pawn's visual moves on the ground. State and footsteps are watched only for pawns
## within [member watch_range] of the listener.
class_name PawnAudio
extends GameModeModule

## The sounds every pawn makes.
@export var sounds: PawnSounds
## Pawns farther than this from the listener (metres) aren't watched for hits, deaths and footsteps: they'd be culled anyway.
@export_range(5.0, 200.0, 1.0, "suffix:m") var watch_range := 40.0

var _pawns := {} # instance id -> {pawn, last (Vector3), walked, health, dead, heard (ability instance id -> start tick), away}


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Pawn", true, false):
		if node.is_node_ready():
			_watch(node as Pawn)


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	_pawns.clear()


func _on_node_added(node: Node) -> void:
	var pawn := node as Pawn
	if pawn:
		pawn.ready.connect(_watch.bind(pawn), CONNECT_ONE_SHOT)


func _watch(pawn: Pawn) -> void:
	if not is_instance_valid(pawn) or _pawns.has(pawn.get_instance_id()):
		return
	_pawns[pawn.get_instance_id()] = {"pawn": pawn, "last": pawn.global_position, "walked": 0.0, "health": _health(pawn),
		"dead": pawn.is_dead(), "heard": {}, "away": false}
	if pawn.ability_manager:
		pawn.ability_manager.ability_started.connect(_on_ability_started.bind(pawn))
		# A pawn this machine only draws doesn't run its abilities: their starts come from its loaded cues.
		pawn.ability_manager.ability_started_drawn.connect(_on_ability_started.bind(pawn))
	# By id through a bound method, not a lambda holding the pawn: as a game quits, a pawn can say it's leaving while it's being
	# freed, and a lambda's hold on it is gone by then (an error at quit).
	pawn.tree_exiting.connect(_forget.bind(pawn.get_instance_id()))


func _forget(pawn_id: int) -> void:
	_pawns.erase(pawn_id)


func _on_ability_started(ability: AbilityBase, pawn: Pawn) -> void:
	if sounds == null or _resimulating():
		return
	var entry: Dictionary = _pawns.get(pawn.get_instance_id(), {})
	if entry.is_empty():
		return
	var heard: Dictionary = entry["heard"] # kept with the pawn, so it goes when the pawn does
	var key := ability.get_instance_id()
	# An instant ability (no duration) keeps no start tick: the tick now stands for it.
	var stamp: int = ability.started_at if ability.is_running_timed() else _tick()
	if heard.get(key, -2) == stamp:
		return # heard already: a prediction corrected, or a snapshot repeating it
	heard[key] = stamp
	play_for_ability(pawn, ability)


## Plays the sound [param ability] starting on [param pawn] makes, by its name, if it has one.
func play_for_ability(pawn: Node3D, ability: Node) -> int:
	var definition := sounds.for_ability(StringName(ability.name))
	var manager := SoundManager.of(get_tree())
	if definition == null or manager == null:
		return 0
	return manager.play_on(definition, _sound_spot(pawn))


func _process(_delta: float) -> void:
	if sounds == null:
		return
	var manager := SoundManager.of(get_tree())
	var ear := manager.listener() if manager else null
	var reach := watch_range * watch_range
	for entry: Dictionary in _pawns.values():
		var pawn: Pawn = entry["pawn"]
		if not is_instance_valid(pawn):
			continue
		# The range check first, on the pawn itself: the rest is per pawn per frame, and most pawns are out of earshot.
		if ear == null or ear.global_position.distance_squared_to(pawn.global_position) > reach:
			entry["away"] = true
			continue
		var at := _sound_spot(pawn).global_position
		if entry["away"]:
			# Back in range: start from its state now, so what happened while away isn't heard all at once.
			entry["away"] = false
			entry["last"] = at
			entry["walked"] = 0.0
			entry["health"] = _health(pawn)
			entry["dead"] = pawn.is_dead()
			continue
		var moved := Vector2(at.x - entry["last"].x, at.z - entry["last"].z).length()
		entry["last"] = at
		var change := state_sound(entry, _health(pawn), pawn.is_dead())
		if change:
			manager.play_on(change, _sound_spot(pawn))
		if sounds.footstep and step(entry, moved, pawn.grounded and not pawn.is_dead(), _delta):
			manager.play_at(sounds.footstep, at)


## What a pawn's state change sounds like, noting the new state: the death sound as it becomes dead, the hit sound as its Health
## goes down while alive, else null.
func state_sound(entry: Dictionary, health: float, dead: bool) -> SoundDefinition:
	var was_dead: bool = entry["dead"]
	var had: float = entry["health"]
	entry["dead"] = dead
	entry["health"] = health
	if dead and not was_dead:
		return sounds.death
	if not dead and health < had - 0.01:
		return sounds.hit
	return null


static func _health(pawn: Node) -> float:
	var status: Node = pawn.get(&"status_manager")
	return status.call(&"get_health") if status else 0.0


func _tick() -> int:
	var driver := get_tree().root.get_node_or_null(^"TickDriver")
	return driver.get(&"tick") if driver else Engine.get_process_frames()


## Adds [param moved] metres to a pawn's walk; true when it's walked a stride and a footstep is due. Standing still, airborne or
## slower than the footstep speed, it walks nothing (and the next step comes a stride after it moves again).
func step(entry: Dictionary, moved: float, on_ground: bool, delta: float) -> bool:
	if not on_ground or delta <= 0.0 or moved / delta < sounds.footstep_min_speed:
		entry["walked"] = 0.0
		return false
	entry["walked"] += moved
	if entry["walked"] < sounds.stride:
		return false
	entry["walked"] -= sounds.stride
	return true


# Where a pawn's sounds come from: its visual (smooth on clients), else the pawn.
func _sound_spot(pawn: Node3D) -> Node3D:
	var visual: Node3D = pawn.call(&"get_visual") if pawn.has_method(&"get_visual") else null
	return visual if visual else pawn


func _resimulating() -> bool:
	var driver := get_tree().root.get_node_or_null(^"TickDriver")
	return driver != null and driver.call(&"is_resimulating")
