## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for the steps that use the AI's memory (step 8i): a step's
## settings from selectors (selected_values: a position, a node, a number; nothing to read leaves it), RunQueryStep writing the winner
## and its position to the blackboard (and failing on none when asked), GrantTagStep owning its tags while it runs, and
## AIInputs.selector_value's kinds.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/steps/tests/memory_steps_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NEVER := 100000000


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- Memory steps self-test ---")
	var asker := await _make_pawn("Asker", 1, Vector3.ZERO)
	var enemy := await _make_pawn("Enemy", 0, Vector3(3, 0, -5))
	var memory := asker.ai.memory
	var tick := 9000
	asker.ai.current_tick = tick
	memory.record_sighting(enemy, 0.6, tick, enemy.global_position)
	asker.ai.target_selector.update_target(tick)
	_check(asker.ai.current_target == enemy, "the enemy is the target")
	var inputs := asker.ai.inputs
	inputs.begin_decision(tick)
	_check(inputs.selector_value(&"target/last_known") == enemy.global_position, "selector_value: a position column as a Vector3")
	_check(is_equal_approx(float(inputs.selector_value(&"target/awareness")), 0.6), "a number as a float")
	_check(inputs.selector_value(&"self/target") == enemy, "an entity column as the entity's node")
	_check(inputs.selector_value(&"target/nothing_here") == null and inputs.selector_value(&"not a selector") == null, "nothing to read: null")

	var walk := MoveToStep.new()
	walk.pawn = asker
	walk.goal = Vector3(9, 0, 9)
	walk.selected_values = {"goal": "target/last_known"}
	walk.read_selected_values()
	_check(walk.goal == enemy.global_position, "a MoveTo's goal from target/last_known")
	walk.selected_values = {"goal": "self/not_written"}
	walk.goal = Vector3(1, 2, 3)
	walk.read_selected_values()
	_check(walk.goal == Vector3(1, 2, 3), "a selector with nothing to read leaves the setting as it was")
	walk.free()
	var look := LookAtStep.new()
	look.pawn = asker
	look.selected_values = {"target": "self/target"}
	look.read_selected_values()
	_check(look.target == enemy, "a LookAt's target from self/target, as a node")
	look.free()

	var table := AIFactTables.make()
	var where: int = table.add_column(AIFactColumn.of_type(AIMemory.LAST_KNOWN, AIFactColumn.Type.POSITION))
	var cover := Node3D.new()
	add_child(cover)
	var row: int = table.add_row(77, cover)
	table.write_position(row, where, Vector3(4, 0, 4))
	AIFactTables.register_shared(&"cover", table)
	var query := AIQuery.new()
	query.source = &"cover"
	query.terms = [AIQueryTerm.make(AIQueryTerm.NEARNESS, 1.0, 20.0)]
	query.writes = &"cover"
	var run := RunQueryStep.new()
	run.pawn = asker
	run.query = query
	run.enter()
	var blackboard := asker.ai.blackboard
	_check(run.tick(0.0) == Step.Status.DONE and run.result_row == row, "RunQuery runs its query and is done")
	_check(blackboard.entity_value_at(AIManager.BLACKBOARD_ROW, blackboard.column_index(&"cover")) == 77
		and blackboard.position_at(AIManager.BLACKBOARD_ROW, blackboard.column_index(&"cover_position")) == Vector3(4, 0, 4),
		"and writes the winner and its position to the blackboard")
	_check(inputs.selector_value(&"self/cover_position") == Vector3(4, 0, 4), "which a following step reads as self/cover_position")
	table.clear()
	run.fails_when_none = true
	run.enter()
	_check(run.tick(0.0) == Step.Status.FAILED and run.result_row == -1, "with nothing to win and fails_when_none: failed")
	run.free()
	AIFactTables.unregister_shared(&"cover")
	cover.free()

	var grant := GrantTagStep.new()
	grant.pawn = asker
	grant.tags = [Tags.STATUS.HIT_IMMUNE]
	_check(not grant.keeps_owner_running, "GrantTag only goes along by default")
	_check(not asker.owned_tags.has(Tags.STATUS.HIT_IMMUNE), "before it runs, the pawn hasn't the tag")
	grant.enter()
	_check(asker.owned_tags.has(Tags.STATUS.HIT_IMMUNE) and grant.tick(0.0) == Step.Status.RUNNING, "while it runs, it has")
	grant.exit("done")
	_check(not asker.owned_tags.has(Tags.STATUS.HIT_IMMUNE), "and once it stops, it hasn't")
	grant.free()

	asker.free()
	enemy.free()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


## A pawn with the default parts, on a team, that never senses or decides on its own.
func _make_pawn(pawn_name: String, team: int, at: Vector3) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.name = pawn_name
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	pawn.ai.decision_interval_ticks = NEVER
	pawn.ai.sensing_manager.sense_interval_ticks = NEVER
	pawn.ai.sensing_manager.refresh_interval_ticks = NEVER
	for i in 2:
		await get_tree().physics_frame
	return pawn
