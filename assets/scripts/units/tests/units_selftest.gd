## Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for units (step 10 of docs/pawn/UNITS_PROPOSAL.md): a pawn built
## from a PawnDefinition gets its replacements and leave-outs, its ability and behaviour sets (with the definition as their source), its
## tags, its stats' starting values and its eye height; behaviours granted and revoked in play arrive at the next AI step; the scene cache
## gives the same pawn as building from the body, and is timed against it; a spawn list picks by share, the same every time; a faction's
## dispositions come into play once.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/units/tests/units_selftest.tscn"
extends SelfTest

const SWING := "res://assets/scripts/resources/abilities/swing.tres"
const CHASE := "res://assets/scripts/resources/ai_behaviours/goblin_chase.tres"
const ATTACK := "res://assets/scripts/resources/ai_behaviours/heavy_attack.tres"
const BRAIN := "res://assets/scenes/samples/arena_brain.tscn"
const CACHE_ROUNDS := 30


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- Units self-test ---")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	await _test_built_from_definition()
	await _test_behaviours_in_play()
	await _test_scene_cache()
	_test_spawn_list()
	_test_faction()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _definition() -> PawnDefinition:
	var definition := PawnDefinition.new()
	definition.replacements = [load(BRAIN)] # an AIBehaviourManager scene: a component of the AI part
	definition.leave_out = [&"PawnStreamingSource"]
	var abilities := AbilitySet.new()
	abilities.abilities = [load(SWING)]
	definition.ability_sets = [abilities]
	var behaviours := BehaviourSet.new()
	behaviours.behaviours = [load(CHASE)]
	definition.behaviour_sets = [behaviours]
	definition.tags = [Tags.STATUS.HAS_AMMO]
	definition.starting_values = {&"Health": 250.0}
	definition.eye_height = 2.2
	return definition


func _spawn(definition: PawnDefinition, at: Vector3) -> Pawn:
	var pawn: Pawn = definition.spawn_scene().instantiate()
	pawn.definition = definition
	pawn.position = at
	add_child(pawn)
	return pawn


func _test_built_from_definition() -> void:
	var definition := _definition()
	var pawn := _spawn(definition, Vector3(0, 0.1, 0))
	await _ticks(3)
	var brain := pawn.get_node_or_null(^"AIManager/AIBehaviourManager")
	_check(brain != null and brain.has_node(^"Wander") and brain.has_node(^"Attack"), "the AI's behaviour manager is the definition's replacement (the arena brain's behaviours)")
	_check(not pawn.has_node(^"PawnStreamingSource") and pawn.has_node(^"StatusManager"), "a left-out part is left out, the others are there")
	var swing := pawn.ability_manager.get_node_or_null(^"Swing") as AbilityBase
	_check(swing != null and swing.grant_source == definition.source() and pawn.ability_manager.get_abilities().has(swing), "its ability set's ability is there, granted by the definition")
	_check(brain != null and brain.has_node(^"GoblinChase") and brain.get_node(^"GoblinChase").get_meta(&"grant_source", &"") == definition.source(), "its behaviour set's behaviour is there, by the definition")
	_check(pawn.owned_tags.has(Tags.STATUS.HAS_AMMO) and pawn.owned_tags.loose_count_of(Tags.STATUS.HAS_AMMO) == 1, "it owns its starting tags, as loose tags (rolled back)")
	_check(is_equal_approx(pawn.status_manager.get_value(&"Health"), 250.0) and is_equal_approx(pawn.status_manager.get_current(&"Health"), 250.0), "its stats start from the definition's values (%.0f)" % pawn.status_manager.get_current(&"Health"))
	_check(is_equal_approx(pawn.eye_height, 2.2), "and its eyes are at the definition's height")
	pawn.queue_free()
	await _ticks(1)


func _test_behaviours_in_play() -> void:
	var definition := _definition()
	var pawn := _spawn(definition, Vector3(4, 0.1, 0))
	await _ticks(3)
	var brain: AIBehaviourManager = pawn.get_node(^"AIManager/AIBehaviourManager")
	var extra := BehaviourSet.new()
	extra.behaviours = [load(ATTACK)]
	brain.grant_set(extra, &"pickup")
	_check(not brain.has_node(^"HeavyAttack"), "a grant in play waits for the AI's next step")
	await _until(func() -> bool: return brain.has_node(^"HeavyAttack"), 120)
	_check(brain.has_node(^"HeavyAttack") and brain.get_behaviours().any(func(b: AIBehaviourBase) -> bool: return b.name == &"HeavyAttack"), "and is weighed from then on")
	# The C++ decider gets the new brain: with shadow mode on, GDScript decides each time too, and the two must agree.
	if ClassDB.class_exists(&"AIDecider"):
		AIDecisionChecks.set_all_in_gdscript(false)
		AIDecisionChecks.set_check_against_gdscript(true)
		AIDecisionChecks.reset_counts()
		for i in 6:
			pawn.ai.request_decision()
			await _ticks(10)
		var counts := AIDecisionChecks.get_counts()
		_check(counts["checked"] > 0 and counts["agreed"] == counts["checked"], "after the swap C++ and GDScript decide the same: %d of %d" % [counts["agreed"], counts["checked"]])
	brain.revoke_set(&"pickup")
	await _until(func() -> bool: return not brain.has_node(^"HeavyAttack"), 120)
	_check(not brain.has_node(^"HeavyAttack") and brain.has_node(^"GoblinChase"), "revoking the source takes only its behaviours")
	if ClassDB.class_exists(&"AIDecider"):
		AIDecisionChecks.reset_counts()
		for i in 6:
			pawn.ai.request_decision()
			await _ticks(10)
		var after := AIDecisionChecks.get_counts()
		_check(after["checked"] > 0 and after["agreed"] == after["checked"], "and after the revoke: %d of %d" % [after["agreed"], after["checked"]])
		AIDecisionChecks.set_check_against_gdscript(false)
	pawn.queue_free()
	await _ticks(1)


# The packed scene a definition keeps, against building each pawn from its body: the same parts, and how long each takes.
func _test_scene_cache() -> void:
	var definition := _definition()
	PawnDefinition.cache_scenes = true
	var first := definition.spawn_scene()
	_check(first != definition.body_scene() and definition.spawn_scene() == first, "with the cache on, a definition builds its scene once and keeps it")
	var cached_names := _part_names(_spawn(definition, Vector3(0, 0.1, 8)))
	PawnDefinition.cache_scenes = false
	var built_names := _part_names(_spawn(definition, Vector3(2, 0.1, 8)))
	await _ticks(2)
	_check(cached_names == built_names, "and a pawn from it has the same parts and components as one built from the body (%d nodes)" % cached_names.size())
	var times := {}
	for cached: bool in [false, true, false, true]:
		PawnDefinition.cache_scenes = cached
		var pawns: Array[Pawn] = []
		var started := Time.get_ticks_usec()
		for i in CACHE_ROUNDS:
			pawns.append(_spawn(definition, Vector3(i * 1.5 - 20, 0.1, 20 + (4 if cached else 0))))
		times[cached] = times.get(cached, 0) + Time.get_ticks_usec() - started
		await _ticks(1)
		for pawn in pawns:
			pawn.queue_free()
		await _ticks(1)
	PawnDefinition.cache_scenes = false # Claude 2026-11-30: back to the default, off
	var built_ms: float = times[false] / 1000.0 / (CACHE_ROUNDS * 2)
	var cached_ms: float = times[true] / 1000.0 / (CACHE_ROUNDS * 2)
	print("spawn by definition: %.2f ms a pawn built from the body, %.2f ms from the cached scene" % [built_ms, cached_ms])
	for child in get_children():
		if child is Pawn:
			child.queue_free()
	await _ticks(1)


func _part_names(pawn: Pawn) -> Array:
	var names: Array = []
	for part in pawn.get_children():
		names.append(String(part.name))
		for component in part.get_children():
			names.append("%s/%s" % [part.name, component.name])
	names.sort()
	return names


func _test_spawn_list() -> void:
	var list := SpawnList.new()
	var swordsman := PawnDefinition.new()
	var archer := PawnDefinition.new()
	list.units = [swordsman, archer]
	list.weights = [3.0, 1.0]
	var picks: Array = []
	for n in 8:
		picks.append(list.pick(n))
	_check(picks.count(swordsman) == 6 and picks.count(archer) == 2, "a spawn list of 3 to 1 gives 6 and 2 in 8 spawns")
	var again: Array = []
	for n in 8:
		again.append(list.pick(n))
	_check(picks == again and picks[0] == swordsman, "the same picks every time, the heavier first")
	_check(SpawnList.new().pick(0) == null, "an empty list picks nothing")


func _test_faction() -> void:
	TeamRegistry.reset_attitudes()
	var red := Faction.new()
	red.team = 3
	var attitude := TeamAttitude.new()
	attitude.team = 3
	attitude.other_team = 4
	attitude.hostility_floor = 0.0
	attitude.hostility_cap = 0.2
	red.dispositions = [attitude]
	_check(is_equal_approx(TeamRegistry.hostility_cap(3, 4), 1.0), "before a faction is in play, other teams have the default cap")
	var version := TeamRegistry.attitude_version
	TeamRegistry.bring_into_play(red)
	_check(is_equal_approx(TeamRegistry.hostility_cap(3, 4), 0.2) and is_equal_approx(TeamRegistry.hostility_cap(4, 3), 0.2), "bringing it into play puts its dispositions in the table")
	var after := TeamRegistry.attitude_version
	TeamRegistry.bring_into_play(red)
	_check(after > version and TeamRegistry.attitude_version == after and TeamRegistry.get_factions_in_play() == [red], "once: a second time changes nothing")
	# Claude 2026-12-02 (code review): two factions that disagree on a pair give the same table whichever came into play first (a client
	# is shown them in another order than the server spawned them).
	var blue := Faction.new()
	blue.team = 4
	blue.display_name = "zz blue"
	red.display_name = "aa red"
	var other := TeamAttitude.new()
	other.team = 4
	other.other_team = 3
	other.hostility_floor = 0.5
	other.hostility_cap = 0.9
	blue.dispositions = [other]
	TeamRegistry.reset_attitudes()
	TeamRegistry.bring_into_play(red)
	TeamRegistry.bring_into_play(blue)
	var red_first := [TeamRegistry.hostility_cap(3, 4), TeamRegistry.hostility_cap(4, 3)]
	TeamRegistry.reset_attitudes()
	TeamRegistry.bring_into_play(blue)
	TeamRegistry.bring_into_play(red)
	var blue_first := [TeamRegistry.hostility_cap(3, 4), TeamRegistry.hostility_cap(4, 3)]
	_check(red_first == blue_first, "the table is the same whichever faction came first (%s, %s)" % [red_first, blue_first])
	TeamRegistry.reset_attitudes()


func _until(condition: Callable, max_ticks: int) -> void:
	for i in max_ticks:
		if condition.call():
			return
		await get_tree().physics_frame


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
