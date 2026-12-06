## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for AIQuery and AIQueryTerm (step 8f): a query over a shared
## table scores rows by its terms (a column, nearness, distance), leaves out rows under its filter and rows whose entity is gone,
## breaks ties by distance then entity number, keeps the current row unless beaten by the switch margin, takes a game's own score,
## and writes the winner to the blackboard. Claude 2026-11-29 (step 8j): and the C++ query (AIFactTable.run_query) picks the same row
## as the GDScript loop, over many random tables and queries. Claude 2026-12-06 (simulation round 5): and run_and_write in one C++ call
## (AIFactTable.run_query_and_write) picks the same row and writes the same blackboard values as GDScript's run and write_result, and
## a query reads its filters and terms again after they change; every AIQueryFilter and AIQueryTerm setting sends changed when set.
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
		_test_run_and_write_twins(context)
	_test_settings_send_changed()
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


# run_and_write three ways over the same random memory and query: GDScript's run and write_result on the C++ table, the one C++ call
# (run_query_and_write) on the C++ table, and GDScript on the AIFactTableGD twin; each writes to its own blackboard of the matching
# kind. The chosen entity, the written entity number and the written position (and whether the position column was made) must agree.
# Then the C++ settings follow edits: a term's weight changed in place, a filter appended to the array.
func _test_run_and_write_twins(context: AIManager) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 55
	var keep: Array[Node3D] = []
	var own_blackboard: Object = context.blackboard
	var differ := 0
	var first := ""
	var runs := 0
	var query := AIQuery.make_target_query()
	for round_number in 60:
		var tables: Array[Object] = []
		for native in [true, false]:
			AIFactTables.use_native = native
			tables.append(AIFactTables.make())
		AIFactTables.use_native = true
		for table in tables:
			table.add_column(AIFactColumn.number(&"awareness", AIFactColumn.WriteRule.ADD, 0.0, 1.0))
			table.add_column(AIFactColumn.number(&"threat", AIFactColumn.WriteRule.ADD))
			table.add_column(AIFactColumn.number(AIMemory.HOSTILITY))
			table.add_column(AIFactColumn.number(AIMemory.DISPOSITION))
			table.add_column(AIFactColumn.of_type(AIMemory.LAST_KNOWN, AIFactColumn.Type.POSITION))
		for r in random.randi_range(0, 12):
			var node := Node3D.new()
			add_child(node)
			keep.append(node)
			var entity := random.randi_range(1, 40)
			var values := [snappedf(random.randf(), 0.1), snappedf(random.randf_range(0.0, 2.0), 0.5), snappedf(random.randf(), 0.25), snappedf(random.randf(), 0.25)]
			var where := Vector3(random.randi_range(-10, 10), 0, random.randi_range(-10, 10))
			var gone := random.randf() < 0.1
			for table in tables:
				var row: int = table.add_row(entity, null if gone else node)
				for c in 4:
					table.write_number(row, c, values[c], 0)
				table.write_position(row, 4, where)
		query.writes = [&"target", &"target", &"point", &""][random.randi_range(0, 3)]
		query.switch_margin = [0.0, 0.3][random.randi_range(0, 1)]
		for probe in 3:
			var current := random.randi_range(-1, 40)
			var results: Array[String] = []
			for way in 3: # 0: GDScript on C++, 1: one C++ call, 2: GDScript on the GDScript twin
				AIQuery.use_native = way == 1
				AIFactTables.use_native = way != 2
				var blackboard: Object = AIFactTables.make()
				AIFactTables.use_native = true
				blackboard.add_row(AIManager.BLACKBOARD_ROW)
				context.blackboard = blackboard
				AIFactTables.register_shared(&"twins", tables[0 if way != 2 else 1])
				query.source = &"twins"
				var row := query.run_and_write(context, 0, current)
				var picked: int = tables[0 if way != 2 else 1].entity_at(row) if row >= 0 else -1
				var written := "-"
				var at := "-"
				if query.writes != &"":
					written = str(blackboard.entity_value_at(AIManager.BLACKBOARD_ROW, blackboard.column_index(query.writes)))
					var position_column: int = blackboard.column_index(StringName(String(query.writes) + "_position"))
					at = str(blackboard.position_at(AIManager.BLACKBOARD_ROW, position_column)) if position_column >= 0 else "none"
				results.append("%d %s %s %d" % [picked, written, at, blackboard.column_count()])
			AIQuery.use_native = true
			runs += 1
			if results[0] != results[1] or results[0] != results[2]:
				differ += 1
				if first == "":
					first = "round %d: %s" % [round_number, results]
	context.blackboard = own_blackboard
	_check(differ == 0, "run_and_write in one C++ call picks and writes what GDScript does in %d runs%s" % [runs, "" if first == "" else " (first difference: %s)" % first])
	# The C++ settings are made again after an edit: a term's weight in place, then a filter appended to the array.
	var table: Object = AIFactTables.make()
	table.add_column(AIFactColumn.number(&"score"))
	table.add_column(AIFactColumn.of_type(AIMemory.LAST_KNOWN, AIFactColumn.Type.POSITION))
	for i in 2:
		var node := Node3D.new()
		add_child(node)
		keep.append(node)
		var row: int = table.add_row(i + 1, node)
		table.write_number(row, 0, [1.0, 0.5][i], 0)
	AIFactTables.register_shared(&"twins", table)
	var edited := AIQuery.new()
	edited.source = &"twins"
	edited.switch_margin = 0.0
	edited.terms = [AIQueryTerm.make(&"score", 1.0)]
	_check(table.entity_at(edited.run_and_write(context, 0, -1)) == 1, "run_and_write: the higher score wins")
	edited.terms[0].weight = -1.0
	_check(table.entity_at(edited.run_and_write(context, 0, -1)) == 2, "and a term's weight changed in place is used at the next run")
	edited.filters.append(AIQueryFilter.make(&"score", 0.8))
	_check(table.entity_at(edited.run_and_write(context, 0, -1)) == 1, "and so is a filter appended to the array")
	AIFactTables.unregister_shared(&"twins")
	for node in keep:
		node.free()


# Settings that may change without sending changed, each with its reason. Empty: AIQuery.run_and_write's C++ settings are made from
# every filter and term setting, so each must send changed when set.
const NOT_WATCHED := {}


# Every stored or inspector setting of AIQueryFilter and AIQueryTerm sends changed when set, so AIQuery's C++ settings follow it. A
# setting added without a setter that calls emit_changed() fails here by name.
func _test_settings_send_changed() -> void:
	for part: Resource in [AIQueryFilter.new(), AIQueryTerm.new()]:
		var script: Script = part.get_script()
		var class_label := script.get_global_name()
		var seen := 0
		for property in script.get_script_property_list():
			if not (property.usage & (PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR)):
				continue
			var name: StringName = property.name
			if NOT_WATCHED.has("%s.%s" % [class_label, name]):
				continue
			seen += 1
			var before: Variant = part.get(name)
			var other: Variant
			match typeof(before):
				TYPE_STRING_NAME:
					other = StringName(String(before) + "_changed")
				TYPE_STRING:
					other = before + "_changed"
				TYPE_FLOAT:
					other = before + 1.0
				TYPE_INT:
					other = before + 1
				TYPE_BOOL:
					other = not before
				_:
					_check(false, "%s.%s: the test has no other value for its type (%d); add one" % [class_label, name, typeof(before)])
					continue
			var fired := [false]
			var on_changed := func() -> void: fired[0] = true
			part.changed.connect(on_changed)
			part.set(name, other)
			part.changed.disconnect(on_changed)
			_check(part.get(name) == other and fired[0], "%s.%s sends changed when set (AIQuery's C++ settings follow it)" % [class_label, name])
		_check(seen > 0, "%s has settings to check" % class_label)
