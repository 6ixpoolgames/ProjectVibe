## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for AIQuery and AIQueryTerm (step 8f): a query over a shared
## table scores rows by its terms (a column, nearness, distance), leaves out rows under its filter and rows whose entity is gone,
## breaks ties by distance then entity number, keeps the current row unless beaten by the switch margin, takes a game's own score,
## and writes the winner to the blackboard. Claude 2026-11-29 (step 8j): and the C++ query (AIFactTable.run_query) picks the same row
## as the GDScript loop, over many random tables and queries.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_query_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NEVER := 100000000


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- AI query self-test ---")
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.name = "Asker"
	add_child(pawn)
	pawn.ai.decision_interval_ticks = NEVER
	pawn.ai.sensing_manager.sense_interval_ticks = NEVER
	pawn.ai.sensing_manager.refresh_interval_ticks = NEVER
	for i in 2:
		await get_tree().physics_frame
	var table := AIFactTables.make()
	var score_column: int = table.add_column(AIFactColumn.number(&"score"))
	var where: int = table.add_column(AIFactColumn.of_type(AIMemory.LAST_KNOWN, AIFactColumn.Type.POSITION))
	var nodes: Array[Node3D] = []
	# Entity numbers 10, 20, 30, 40 at 4, 8, 12 and 30 m.
	for i in 4:
		var node := Node3D.new()
		add_child(node)
		nodes.append(node)
		var row: int = table.add_row((i + 1) * 10, node)
		table.write_position(row, where, Vector3(0, 0, -[4.0, 8.0, 12.0, 30.0][i]))
		table.write_number(row, score_column, [0.5, 0.9, 0.9, 2.0][i], 0)
	AIFactTables.register_shared(&"points", table)
	var query := AIQuery.new()
	query.source = &"points"
	query.filters = [AIQueryFilter.make(&"score", 0.6)]
	query.terms = [AIQueryTerm.make(&"score", 1.0), AIQueryTerm.make(AIQueryTerm.NEARNESS, 1.0, 20.0)]
	query.switch_margin = 0.0
	query.writes = &"point"
	# 20: 0.9 + 0.6 = 1.5; 30: 0.9 + 0.4 = 1.3; 40: 2.0 + 0 = 2.0; 10 is under the filter.
	var context := pawn.ai
	_check(table.entity_at(query.run(context, 0, -1)) == 40, "the highest score wins, past the filter (%d)" % table.entity_at(query.run(context, 0, -1)))
	nodes[3].free()
	_check(table.entity_at(query.run(context, 0, -1)) == 20, "a row whose entity is gone is left out")
	query.terms = [AIQueryTerm.make(&"score", 1.0)]
	_check(table.entity_at(query.run(context, 0, -1)) == 20, "a tie goes to the nearer (20 at 8 m against 30 at 12 m)")
	table.write_position(table.row_of(30), where, Vector3(0, 0, -8))
	_check(table.entity_at(query.run(context, 0, -1)) == 20, "and at the same distance, to the lower entity number")
	query.switch_margin = 0.3
	table.write_number(table.row_of(20), score_column, 1.1, 0)
	_check(table.entity_at(query.run(context, 0, 30)) == 30, "the current row stays unless beaten by the switch margin (1.1 against 0.9 + 0.3)")
	table.write_number(table.row_of(20), score_column, 1.3, 0)
	_check(table.entity_at(query.run(context, 0, 30)) == 20, "and goes once it is (1.3 against 1.2)")
	var own := func(row: int) -> float: return 10.0 if table.entity_at(row) == 30 else 0.0
	_check(table.entity_at(query.run(context, 0, -1, own)) == 30, "a game's own score is used instead of the terms")
	query.terms = [AIQueryTerm.make(AIQueryTerm.DISTANCE, -1.0)]
	query.switch_margin = 0.0
	query.filters = []
	_check(table.entity_at(query.run(context, 0, -1)) == 10, "distance as a term (weight -1: the nearest), with no filter")
	var row := query.run(context, 0, -1)
	query.write_result(context, row, 0)
	var blackboard := context.blackboard
	_check(blackboard.entity_value_at(AIManager.BLACKBOARD_ROW, blackboard.column_index(&"point")) == 10, "the winner's entity number goes in the blackboard")
	query.write_result(context, -1, 0)
	_check(blackboard.entity_value_at(AIManager.BLACKBOARD_ROW, blackboard.column_index(&"point")) == -1, "and -1 when nothing wins")
	query.source = &"nowhere"
	_check(query.run(context, 0, -1) == -1, "a shared table that isn't there: nothing")
	var target_query := AIQuery.make_target_query()
	_check(target_query.source == &"" and target_query.filters.size() == 2 and target_query.filters[0].column == &"awareness"
		and is_equal_approx(target_query.filters[0].at_least, 0.3) and target_query.filters[1].column == AIMemory.HOSTILITY and target_query.filters[1].or_column == AIMemory.DISPOSITION
		and target_query.terms.size() == 3 and is_equal_approx(target_query.switch_margin, 0.3) and target_query.writes == &"target",
		"the target query has the base's numbers")
	AIFactTables.unregister_shared(&"points")
	if ClassDB.class_exists(&"AIFactTable"):
		_test_twins_agree(context)
	for node in nodes:
		if is_instance_valid(node):
			node.free()
	pawn.free()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


# Random tables, the same in both twins, and random queries over them: the GDScript loop on AIFactTableGD and the C++ query on the C++
# table must pick the same row every time, ties and the switch margin included (positions on a 1 m grid make ties common).
func _test_twins_agree(context: AIManager) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 21
	var keep: Array[Node3D] = []
	var differ := 0
	var first := ""
	var runs := 0
	for round_number in 60:
		var tables: Array[Object] = []
		for native in [false, true]:
			AIFactTables.use_native = native
			tables.append(AIFactTables.make())
		AIFactTables.use_native = true
		var fade := FadeProfile.new()
		fade.fade_ticks = 200
		for table in tables:
			var awareness := AIFactColumn.number(&"awareness", AIFactColumn.WriteRule.ADD, 0.0, 1.0)
			awareness.fade = fade
			table.add_column(awareness)
			table.add_column(AIFactColumn.number(&"threat", AIFactColumn.WriteRule.ADD))
			table.add_column(AIFactColumn.of_type(AIMemory.LAST_KNOWN, AIFactColumn.Type.POSITION))
			table.add_column(AIFactColumn.of_type(&"seen", AIFactColumn.Type.TICKS, AIFactColumn.WriteRule.MARK_TICK))
		var rows := random.randi_range(0, 12)
		for r in rows:
			var node := Node3D.new()
			add_child(node)
			keep.append(node)
			var entity := random.randi_range(1, 40)
			var where := Vector3(random.randi_range(-10, 10), 0, random.randi_range(-10, 10))
			var awareness := snappedf(random.randf(), 0.1)
			var threat := snappedf(random.randf_range(0.0, 2.0), 0.5)
			var tick := random.randi_range(0, 100)
			var gone := random.randf() < 0.1
			for table in tables:
				var row: int = table.add_row(entity, null if gone else node)
				table.write_position(row, 2, where)
				table.write_number(row, 0, awareness, tick)
				table.write_number(row, 1, threat, tick)
				table.write_ticks(row, 3, tick, tick)
		var query := AIQuery.new()
		var filter_names: Array[StringName] = [&"awareness", &"threat", &"seen", &"missing"]
		for f in random.randi_range(0, 2):
			query.filters.append(AIQueryFilter.make(filter_names[random.randi_range(0, 3)], snappedf(random.randf_range(0.0, 1.0), 0.1)) if random.randf() > 0.1 else null)
		var term_names: Array[StringName] = [&"awareness", &"threat", AIQueryTerm.NEARNESS, AIQueryTerm.DISTANCE, &"seen", &"missing"]
		for t in random.randi_range(0, 3):
			query.terms.append(AIQueryTerm.make(term_names[random.randi_range(0, 5)], snappedf(random.randf_range(-1.0, 1.0), 0.25), 15.0) if random.randf() > 0.1 else null)
		query.switch_margin = [0.0, 0.3, 1.0][random.randi_range(0, 2)]
		for probe in 4:
			var tick := random.randi_range(0, 400)
			var current := random.randi_range(-1, 40)
			var picks: Array[int] = []
			for i in 2:
				AIQuery.use_native = i == 1
				AIFactTables.register_shared(&"twins", tables[i])
				query.source = &"twins"
				var row := query.run(context, tick, current)
				picks.append(tables[i].entity_at(row) if row >= 0 else -1)
			AIQuery.use_native = true
			runs += 1
			if picks[0] != picks[1]:
				differ += 1
				if first == "":
					first = "round %d: GDScript %d, C++ %d" % [round_number, picks[0], picks[1]]
	AIFactTables.unregister_shared(&"twins")
	for node in keep:
		node.free()
	_check(differ == 0, "the C++ query picks the same row as the GDScript one in %d runs%s" % [runs, "" if first == "" else " (first difference: %s)" % first])
