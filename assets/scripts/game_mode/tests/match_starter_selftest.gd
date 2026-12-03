## Written by Claude (claude-opus-5-5), 2026-12-03: headless self-test for MatchStarter, the loading phase, on the mass battle (a small
## one, offline, as its --offline start does). It checks:
##   - the states go loading, countdown, in progress, and the countdown says 1 then 0
##   - no tick runs while loading or counting down; ticks run after
##   - at begin play every spawner is filled, every pawn has had _begin_play, and there's ground under every pawn
##   - removing the module mid-load begins play, so the game is never left held
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --fixed-fps 60 --path . "res://assets/scripts/game_mode/tests/match_starter_selftest.tscn"
extends SelfTest

const MASS_BATTLE := "res://assets/scenes/samples/mass_battle_sample.tscn"


func _ready() -> void:
	print("--- Match starter self-test ---")
	await _test_mass_battle_start()
	await _test_removed_mid_load()
	_finish()


func _test_mass_battle_start() -> void:
	var arena: Node = load(MASS_BATTLE).instantiate()
	arena.team_size = 8
	add_child(arena)
	await get_tree().physics_frame
	var held_at := TickDriver.tick
	arena._start_offline()
	var starter := GameMode.get_module(MatchStarter) as MatchStarter
	_check(starter != null and starter.get_state() == MatchStarter.MatchState.LOADING, "the mass battle starts offline with a loading phase")
	if starter == null:
		return
	starter.countdown_seconds = 0.5
	var states := []
	var counts := []
	var at_begin := {}
	var on_state := func(state: MatchStarter.MatchState) -> void:
		states.append(state)
		if state == MatchStarter.MatchState.IN_PROGRESS:
			at_begin.merge(_look_at_world(arena)) # merged: a lambda can't reassign a local it captured
	var on_count := func(left: int) -> void: counts.append(left)
	starter.state_changed.connect(on_state)
	starter.countdown_changed.connect(on_count)
	var ticks_while_held := []
	for i in 3000:
		await get_tree().process_frame
		if starter.get_state() == MatchStarter.MatchState.IN_PROGRESS:
			break
		ticks_while_held.append(TickDriver.tick)
	_check(states == [MatchStarter.MatchState.COUNTDOWN, MatchStarter.MatchState.IN_PROGRESS], "loading, then the countdown, then in progress (%s)" % str(states))
	_check(counts == [1, 0], "the countdown says 1, then 0 as play begins (%s)" % str(counts))
	_check(not ticks_while_held.is_empty() and ticks_while_held.max() == held_at, "no tick runs while loading and counting down (%d frames, held at %d)" % [ticks_while_held.size(), held_at])
	_check(at_begin.get("spawners_filled", false), "at begin play every faction spawner is filled (%s)" % str(at_begin.get("unfilled", [])))
	_check(at_begin.get("pawns", 0) >= 8 * 4, "the armies are in before tick play: %d pawns" % at_begin.get("pawns", 0))
	_check(at_begin.get("not_begun", -1) == 0, "every pawn has had _begin_play (%d haven't)" % at_begin.get("not_begun", -1))
	_check(at_begin.get("no_ground", -1) == 0, "there's ground under every pawn (%d without)" % at_begin.get("no_ground", -1))
	for i in 10:
		await get_tree().physics_frame
	_check(TickDriver.tick > held_at, "after begin play, ticks run")
	starter.state_changed.disconnect(on_state)
	starter.countdown_changed.disconnect(on_count)
	arena.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


func _test_removed_mid_load() -> void:
	var starter := GameMode.get_module(MatchStarter) as MatchStarter
	if starter == null:
		starter = MatchStarter.new()
		GameMode.add_module(starter)
	starter.countdown_seconds = 5.0
	starter.start_match()
	_check(TickDriver.waiting_to_begin_play, "start_match holds the ticks")
	GameMode.remove_module(starter)
	_check(not TickDriver.waiting_to_begin_play and EntityRegistry.has_begun_play(), "removing the module mid-load begins play")


func _look_at_world(arena: Node) -> Dictionary:
	var unfilled := []
	for node in get_tree().get_nodes_in_group(PawnSpawner.GROUP):
		var spawner := node as PawnSpawner
		if spawner and spawner.keep_alive > 0 and not spawner.is_filled():
			unfilled.append(spawner.name)
	var pawns := 0
	var not_begun := 0
	var no_ground := 0
	var terrain := arena.get_node_or_null(^"World/Terrain") as TerrainGenerator
	for node in get_tree().get_nodes_in_group(Pawn.GROUP):
		var pawn := node as Pawn
		if pawn == null or not pawn.is_inside_tree():
			continue
		pawns += 1
		if not pawn.has_meta(&"_entity_has_begun_play"):
			not_begun += 1
		if terrain and not terrain.has_chunk(terrain.chunk_of(pawn.global_position)):
			no_ground += 1
	return {"spawners_filled": unfilled.is_empty(), "unfilled": unfilled, "pawns": pawns, "not_begun": not_begun, "no_ground": no_ground}
