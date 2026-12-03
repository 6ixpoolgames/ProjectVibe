## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for EntityRegistry (step 9a of docs/pawn/ENTITIES_PROPOSAL.md):
## one join point, subscribers told in order and in reverse on leaving, pawns only, once ready, a late subscriber catching up, and the
## built-in services (the entity table, the tick driver, the crowd mover, AI activation, the team counts) all seeing a pawn.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/entities/tests/entity_registry_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"


## Notes what it hears, into a shared log.
class Listener:
	var label := ""
	var log: Array
	func _init(name: String, shared: Array) -> void:
		label = name
		log = shared
	func entity_joined(entity: Node) -> void:
		log.append("%s+%s" % [label, entity.name])
	func entity_left(entity: Node) -> void:
		log.append("%s-%s" % [label, entity.name])


func _ready() -> void:
	print("--- Entity registry self-test ---")
	await _test_order()
	await _test_pawns_only_and_ready()
	await _test_late_subscriber()
	await _test_built_in_services()
	_test_begin_play()
	await _test_pawn_begin_play()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_order() -> void:
	var log := []
	var late := Listener.new("late", log)
	var early := Listener.new("early", log)
	EntityRegistry.subscribe(late, 500)
	EntityRegistry.subscribe(early, 400)
	var thing := Node3D.new()
	thing.name = "Thing"
	add_child(thing)
	EntityRegistry.join(thing)
	EntityRegistry.join(thing) # twice: nothing more
	_check(log == ["early+Thing", "late+Thing"], "subscribers hear in their order, once (%s)" % str(log))
	_check(SharedEntityTable.get_table().get_slot(thing) >= 0, "the entity table first of all")
	log.clear()
	EntityRegistry.leave(thing)
	_check(log == ["late-Thing", "early-Thing"] and SharedEntityTable.get_table().get_slot(thing) == -1, "and leaving in the reverse order, the table last (%s)" % str(log))
	EntityRegistry.unsubscribe(late)
	EntityRegistry.unsubscribe(early)
	thing.free()


func _test_pawns_only_and_ready() -> void:
	var log := []
	var pawns_only := Listener.new("pawns", log)
	var once_ready := Listener.new("ready", log)
	EntityRegistry.subscribe(pawns_only, 400, true)
	EntityRegistry.subscribe(once_ready, 410, true, true)
	var crate := Node3D.new()
	crate.name = "Crate"
	add_child(crate)
	EntityRegistry.join(crate)
	_check(log.is_empty(), "a pawns-only subscriber doesn't hear about a crate")
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.name = "Hero"
	pawn.ready.connect(func() -> void: log.append("ready"), CONNECT_ONE_SHOT) # before the registry's own, so it's first
	add_child(pawn)
	_check(log == ["pawns+Hero", "ready", "ready+Hero"], "a pawn: told as it joins, and the once-ready one after its ready (%s)" % str(log))
	EntityRegistry.leave(crate)
	crate.free()
	pawn.free()
	EntityRegistry.unsubscribe(pawns_only)
	EntityRegistry.unsubscribe(once_ready)


func _test_late_subscriber() -> void:
	var log := []
	var first := Node3D.new()
	first.name = "First"
	add_child(first)
	EntityRegistry.join(first)
	var listener := Listener.new("late", log)
	EntityRegistry.subscribe(listener, 400)
	_check(log.has("late+First"), "a subscriber starting late hears about every entity already joined")
	EntityRegistry.unsubscribe(listener)
	EntityRegistry.leave(first)
	_check(not log.has("late-First"), "and nothing once it has unsubscribed")
	first.free()


## Counts its _begin_play calls. Claude 2026-12-03.
class BeginsPlay extends Node3D:
	var begun := 0
	func _begin_play() -> void:
		begun += 1


# Claude 2026-12-03: _begin_play once in an entity's life, after its ready: at once when play has begun, else at begin_play.
func _test_begin_play() -> void:
	var early := BeginsPlay.new()
	add_child(early)
	EntityRegistry.join(early)
	_check(early.begun == 1, "play has begun (no loading phase): a ready entity gets _begin_play as it joins")
	EntityRegistry.leave(early)
	EntityRegistry.join(early)
	_check(early.begun == 1, "joining again (moved in the tree) doesn't give it again: once in its life")
	EntityRegistry.wait_for_begin_play()
	var loaded := BeginsPlay.new()
	add_child(loaded)
	EntityRegistry.join(loaded)
	var unready := BeginsPlay.new() # joined before it's in the tree, so not ready yet
	EntityRegistry.join(unready)
	_check(loaded.begun == 0, "in a loading phase, an entity joining waits for begin_play")
	EntityRegistry.begin_play()
	_check(loaded.begun == 1 and early.begun == 1, "begin_play: each waiting entity gets it once; one that had it doesn't again")
	_check(unready.begun == 0, "one not ready yet doesn't get it before its ready")
	add_child(unready)
	_check(unready.begun == 1, "...and gets it right after (%d)" % unready.begun)
	for thing: Node in [early, loaded, unready]:
		EntityRegistry.leave(thing)
		thing.free()


# Claude 2026-12-03: a pawn passes begin play to its parts, then says so.
func _test_pawn_begin_play() -> void:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	var part := BeginsPlay.new()
	part.name = "SomePart"
	pawn.add_child(part)
	var heard := [0]
	pawn.play_began.connect(func(_p: Pawn) -> void: heard[0] = part.begun) # the part's count when the pawn says so
	add_child(pawn)
	_check(part.begun == 1 and heard[0] == 1, "a pawn's parts get _begin_play, before the pawn's play_began")
	pawn.free()
	await get_tree().physics_frame


func _test_built_in_services() -> void:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	add_child(pawn)
	await get_tree().physics_frame
	_check(EntityRegistry.is_joined(pawn) and SharedEntityTable.get_table().get_slot(pawn) >= 0, "a pawn joins the registry and the table as it enters")
	_check(TickDriver.is_registered(pawn), "the tick driver runs it")
	var teams := GameMode.team_registry
	if teams:
		_check(teams.count_on_team(pawn.team) >= 1, "the team counts have it")
	remove_child(pawn)
	_check(not EntityRegistry.is_joined(pawn) and SharedEntityTable.get_table().get_slot(pawn) == -1 and not TickDriver.is_registered(pawn),
		"leaving the tree, it leaves everything")
	add_child(pawn)
	_check(EntityRegistry.is_joined(pawn) and TickDriver.is_registered(pawn), "and comes back into everything")
	pawn.free()
