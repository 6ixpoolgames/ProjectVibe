## Written by Claude (claude-opus-5-5), 2026-11-28: headless self-test for AIFactTable and AIFactColumn (step 8b): each column type and
## its defaults, the write rules and their clamping, a rule that doesn't suit its type, fades (delay, held, an alternative fade picked
## by a flag or a number when the column is written), forgetting (faded, dead, freed), rows keyed by entity number, shared tables and
## the AI manager's blackboard. (It also compared today's memory as columns with AIMemoryStoreGD; that store went in step 8d, when
## memory moved onto the table: ai_perception_selftest checks memory's rules now.)
## Claude 2026-11-29 (step 8j): every rule runs against both twins, the C++ AIFactTable (when the library has it) and AIFactTableGD;
## plus floored columns, and a long run of random writes and reads on both, which must agree on every value.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_fact_table_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const Rule := AIFactColumn.WriteRule
const ColumnType := AIFactColumn.Type


## A node that can be dead, for forgetting.
class Mortal extends Node3D:
	var dead := false

	func is_dead() -> bool:
		return dead


var _native := false # which twin _make() makes


## A fade a designer wrote: a subclass overriding value_at, which the C++ table calls instead of working out.
class StepFade extends FadeProfile:
	func value_at(ticks: float) -> float:
		return 1.0 if ticks < 50.0 else (0.5 if ticks < 150.0 else 0.0)

	func ends_after() -> int:
		return 150


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE # fades are checked in exact ticks at 60 a second
	print("--- AI fact table self-test ---")
	var twins: Array[bool] = [false]
	if ClassDB.class_exists(&"AIFactTable"):
		twins.append(true)
	else:
		print("(no C++ AIFactTable in this library: the GDScript twin only)")
	for native in twins:
		_native = native
		print("-- %s --" % ("C++ AIFactTable" if native else "AIFactTableGD"))
		_test_columns_and_rows()
		_test_write_rules()
		_test_fades()
		_test_floored()
		await _test_forgetting()
		_test_shared()
	_native = twins.has(true)
	await _test_blackboard()
	if twins.has(true):
		_test_twins_agree()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _make() -> Object:
	AIFactTables.use_native = _native
	var table: Object = AIFactTables.make()
	AIFactTables.use_native = true
	return table


func _test_floored() -> void:
	var table: Object = _make()
	for name: StringName in [&"gained", &"certainty", &"floor"]:
		table.add_column(AIFactColumn.number(name))
	table.add_column(AIFactColumn.number(&"cap", AIFactColumn.WriteRule.OVERWRITE, 1.0))
	var hostility: int = table.add_floored_column(&"hostility", &"gained", &"certainty", 0.5, &"floor", &"cap")
	_check(hostility >= 0 and table.is_computed(hostility), "a floored column is added and worked out when read")
	_check(table.add_floored_column(&"broken", &"gained", &"nothing", 0.5, &"floor", &"cap") == -1, "one with a missing column isn't")
	var row: int = table.add_row(5)
	table.write_number(row, table.column_index(&"gained"), 0.2, 0)
	table.write_number(row, table.column_index(&"floor"), 0.8, 0)
	_check(is_equal_approx(table.number_at(row, hostility, 0), 0.2), "below the gate: what was gained")
	table.write_number(row, table.column_index(&"certainty"), 0.5, 0)
	_check(is_equal_approx(table.number_at(row, hostility, 0), 0.8), "at the gate: raised to the floor")
	table.write_number(row, table.column_index(&"cap"), 0.6, 0)
	_check(is_equal_approx(table.number_at(row, hostility, 0), 0.6), "within the cap")
	table.set_floored_threshold(hostility, 0.9)
	_check(is_equal_approx(table.number_at(row, hostility, 0), 0.2), "the gate's threshold can change")


func _test_columns_and_rows() -> void:
	var table: Object = _make()
	var threat: int = table.add_column(AIFactColumn.number(&"threat", Rule.ADD, 0.5))
	var first: int = table.add_row(700)
	_check(table.add_row(700) == first and table.row_count() == 1, "a row per entity number: adding it again gives the same row")
	_check(is_equal_approx(table.number_at(first, threat, 0), 0.5), "a new row gets the column's default")
	var seen: int = table.add_column(AIFactColumn.of_type(&"last_seen", ColumnType.TICKS, Rule.MARK_TICK))
	var where: int = table.add_column(AIFactColumn.of_type(&"last_known", ColumnType.POSITION))
	var flag: int = table.add_column(AIFactColumn.of_type(&"certain", ColumnType.FLAG))
	var tags: int = table.add_column(AIFactColumn.of_type(&"observed", ColumnType.TAGS, Rule.ADD_TAGS))
	var who: int = table.add_column(AIFactColumn.of_type(&"attacker", ColumnType.ENTITY))
	_check(table.ticks_at(first, seen) == -1 and table.position_at(first, where) == Vector3.ZERO and not table.flag_at(first, flag)
		and table.entity_value_at(first, who) == -1 and table.tags_at(first, tags).count(0) == table.tags_at(first, tags).size(),
		"a column added later gives existing rows its default: never, the origin, false, no entity, no tags")
	_check(table.add_column(AIFactColumn.of_type(&"threat", ColumnType.NUMBER)) == threat and table.column_count() == 6,
		"a column of a name already there isn't added again")
	_check(table.column_index(&"last_known") == where and table.column_index(&"nothing") == -1, "columns are found by name")
	var second: int = table.add_row(300)
	table.write_position(second, where, Vector3(1, 2, 3))
	table.write_entity(second, who, 42)
	table.write_flag(second, flag, true)
	_check(table.position_at(second, where) == Vector3(1, 2, 3) and table.entity_value_at(second, who) == 42 and table.flag_at(second, flag),
		"positions, entities and flags are written and read back")
	table.remove_row(first)
	_check(table.row_count() == 1 and table.row_of(300) == 0 and table.row_of(700) == -1 and table.entity_at(0) == 300
		and table.position_at(0, where) == Vector3(1, 2, 3), "removing a row moves the later ones up, values and all")
	var version: int = table.version
	table.write_flag(0, flag, false)
	_check(table.version > version, "every write raises the version")


func _test_write_rules() -> void:
	var table: Object = _make()
	var row: int = table.add_row(1)
	var capped: int = table.add_column(AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0))
	table.write_number(row, capped, 0.7, 10)
	table.write_number(row, capped, 0.7, 11)
	_check(is_equal_approx(table.number_at(row, capped, 11), 1.0), "add stops at max_value")
	table.write_number(row, capped, -5.0, 12)
	_check(is_equal_approx(table.number_at(row, capped, 12), 0.0), "and at min_value")
	var larger: int = table.add_column(AIFactColumn.number(&"peak", Rule.KEEP_LARGER))
	table.write_number(row, larger, 3.0, 10)
	table.write_number(row, larger, 2.0, 11)
	_check(is_equal_approx(table.number_at(row, larger, 11), 3.0), "keep the larger keeps 3 against 2")
	var latest: int = table.add_column(AIFactColumn.of_type(&"latest", ColumnType.TICKS, Rule.KEEP_LARGER))
	table.write_ticks(row, latest, 50, 0)
	table.write_ticks(row, latest, 20, 0)
	_check(table.ticks_at(row, latest) == 50, "and works on ticks")
	var mark: int = table.add_column(AIFactColumn.of_type(&"attacked_me_at", ColumnType.TICKS, Rule.MARK_TICK))
	table.write_ticks(row, mark, 999, 77)
	_check(table.ticks_at(row, mark) == 77, "mark the tick writes the current tick, whatever value is given")
	var replaced: int = table.add_column(AIFactColumn.number(&"morale"))
	table.write_number(row, replaced, 0.4, 0)
	table.write_number(row, replaced, 0.1, 0)
	_check(is_equal_approx(table.number_at(row, replaced, 0), 0.1), "overwrite replaces")
	var added_tags: int = table.add_column(AIFactColumn.of_type(&"observed", ColumnType.TAGS, Rule.ADD_TAGS))
	var set_tags: int = table.add_column(AIFactColumn.of_type(&"now", ColumnType.TAGS))
	table.write_tags(row, added_tags, PackedInt64Array([1]))
	table.write_tags(row, added_tags, PackedInt64Array([4]))
	table.write_tags(row, set_tags, PackedInt64Array([1]))
	table.write_tags(row, set_tags, PackedInt64Array([4]))
	_check(table.tags_at(row, added_tags)[0] == 5 and table.tags_at(row, set_tags)[0] == 4, "add tags adds; overwrite replaces")
	var mismatch := AIFactColumn.of_type(&"where", ColumnType.TICKS, Rule.ADD) # add on a ticks column: a mistake
	_check(not mismatch.rule_suits_type(), "add doesn't suit a ticks column")
	var wrong: int = table.add_column(mismatch)
	table.write_ticks(row, wrong, 5, 0)
	table.write_ticks(row, wrong, 3, 0)
	_check(table.ticks_at(row, wrong) == 3, "a rule that doesn't suit the type overwrites (with a warning)")


func _test_fades() -> void:
	var table: Object = _make()
	var row: int = table.add_row(1)
	var in_view: int = table.add_column(AIFactColumn.of_type(&"in_view_until", ColumnType.TICKS))
	var certain: int = table.add_column(AIFactColumn.of_type(&"certain", ColumnType.FLAG))
	var column := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
	column.fade = _straight_line(300)
	column.fade_delay_ticks = 100
	column.held_by = &"in_view_until"
	column.alternative_when = &"certain"
	column.alternative_fade = _straight_line(1000)
	var awareness: int = table.add_column(column)
	table.write_number(row, awareness, 0.8, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1100), 0.8), "full through the delay")
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.4), "then linear: halfway through 300 ticks, half")
	_check(table.number_at(row, awareness, 1400) == 0.0, "and nothing at the end")
	table.write_ticks(row, in_view, 1500, 1400)
	_check(is_equal_approx(table.number_at(row, awareness, 1450), 0.8), "held while its held_by deadline lasts")
	_check(table.number_at(row, awareness, 1501) == 0.0, "and fading again after it")
	# The alternative fade is picked when the column is written, by the other column's value then.
	var flagged: int = table.add_row(2)
	table.write_flag(flagged, certain, true)
	table.write_number(flagged, awareness, 0.8, 1000)
	_check(is_equal_approx(table.number_at(flagged, awareness, 1600), 0.8 * 0.4), "a flag true at the write picks the alternative fade: no delay, 1000 ticks")
	var late: int = table.add_row(3)
	table.write_number(late, awareness, 0.8, 1000)
	table.write_flag(late, certain, true)
	_check(is_equal_approx(table.number_at(late, awareness, 1250), 0.4), "a flag set after the write changes nothing until the next write")
	column.alternative_when = &"certainty"
	table = _table_with(column, [&"in_view_until", &"certainty"])
	var certainty: int = table.column_index(&"certainty")
	awareness = table.column_index(&"awareness")
	row = table.add_row(1)
	table.write_number(row, certainty, 0.5, 1000)
	table.write_number(row, awareness, 0.8, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.4), "a number under 1 at the write keeps the first fade")
	row = table.add_row(2)
	table.write_number(row, certainty, 1.0, 1000)
	table.write_number(row, awareness, 0.8, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.6), "1 or more at the write picks the alternative")
	table.write_number(row, awareness, 0.0, 1250)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.6) and table.written_tick_at(row, awareness) == 1250,
		"a write starts the fade again from the value now")


func _test_forgetting() -> void:
	var table: Object = _make()
	var column := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
	column.fade = _straight_line(100)
	var awareness: int = table.add_column(column)
	table.forget_when_faded = &"awareness"
	var alive := Mortal.new()
	var dying := Mortal.new()
	var freed := Mortal.new()
	for node in [alive, dying, freed]:
		add_child(node)
	for entry in [[10, alive], [20, dying], [30, freed]]:
		var row: int = table.add_row(entry[0], entry[1])
		table.write_number(row, awareness, 1.0, 1000)
	table.add_row(40) # never written: no awareness at all
	dying.dead = true
	freed.free()
	var removed: PackedInt64Array = table.forget(1010)
	_check(removed == PackedInt64Array([20, 30, 40]), "dead, freed and faded-out rows go, in row order")
	_check(table.row_count() == 1 and table.row_of(10) == 0 and table.node_at(0) == alive, "the rest stay, with their nodes")
	_check(table.forget(1099).is_empty() and table.forget(1100) == PackedInt64Array([10]), "a row goes once its forget column has faded")
	table.forget_dead = false
	var row: int = table.add_row(50, dying)
	table.write_number(row, awareness, 1.0, 2000)
	_check(table.forget(2001).is_empty(), "forget_dead off keeps a dead entity's row")
	alive.queue_free()
	dying.queue_free()
	await get_tree().process_frame


func _test_shared() -> void:
	var squad: Object = _make()
	AIFactTables.register_shared(&"squad", squad)
	_check(AIFactTables.shared(&"squad") == squad and AIFactTables.shared(&"world") == null, "shared tables are found by name")
	AIFactTables.unregister_shared(&"squad")
	_check(AIFactTables.shared(&"squad") == null, "and can be unregistered")


func _test_blackboard() -> void:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	add_child(pawn)
	await get_tree().physics_frame
	var blackboard := pawn.ai.blackboard
	_check(blackboard != null and blackboard.row_count() == 1, "the AI manager has a blackboard with one row")
	var morale: int = blackboard.ensure_column(&"morale", ColumnType.NUMBER)
	blackboard.write_number(AIManager.BLACKBOARD_ROW, morale, 0.4, 0)
	_check(blackboard.ensure_column(&"morale", ColumnType.NUMBER) == morale
		and is_equal_approx(blackboard.number_at(AIManager.BLACKBOARD_ROW, morale, 0), 0.4), "a fact's column is made when first written")
	_check(blackboard.forget(100000).is_empty(), "the blackboard's row is never forgotten")
	pawn.queue_free()
	await get_tree().process_frame


# A table with these helper columns (ticks for a name ending _until, else a number or a flag) and then the column itself.
func _table_with(column: AIFactColumn, helpers: Array) -> Object:
	var table: Object = _make()
	for helper: StringName in helpers:
		if String(helper).ends_with("_until"):
			table.add_column(AIFactColumn.of_type(helper, ColumnType.TICKS))
		elif helper == &"certain":
			table.add_column(AIFactColumn.of_type(helper, ColumnType.FLAG))
		else:
			table.add_column(AIFactColumn.number(helper))
	table.add_column(column)
	return table


# Random writes and reads on both twins, which must agree on every value: every column type and rule, fades with a delay, held and
# an alternative, a designer's own fade, floored and computed columns, rows added, removed and forgotten.
func _test_twins_agree() -> void:
	var tables: Array[Object] = []
	for native in [false, true]:
		_native = native
		var table: Object = _make()
		var in_view := AIFactColumn.of_type(&"in_view_until", ColumnType.TICKS)
		table.add_column(in_view)
		var certainty := AIFactColumn.number(&"certainty", Rule.ADD, 0.0, 1.0)
		certainty.fade = _straight_line(300)
		certainty.fade_delay_ticks = 30
		certainty.held_by = &"in_view_until"
		table.add_column(certainty)
		var awareness := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
		awareness.fade = _straight_line(200)
		awareness.fade_delay_ticks = 40
		awareness.held_by = &"in_view_until"
		awareness.alternative_when = &"certainty"
		var half := FadeProfile.new()
		half.mode = FadeProfile.Mode.HALF_LIFE
		half.half_life_ticks = 90
		awareness.alternative_fade = half
		awareness.alternative_fade_delay_ticks = 10
		table.add_column(awareness)
		var stepped := AIFactColumn.number(&"stepped", Rule.KEEP_LARGER)
		stepped.fade = StepFade.new()
		table.add_column(stepped)
		table.add_column(AIFactColumn.number(&"floor"))
		table.add_column(AIFactColumn.number(&"cap", Rule.OVERWRITE, 1.0))
		table.add_floored_column(&"hostility", &"awareness", &"certainty", 0.5, &"floor", &"cap")
		# Not reading its own table: a callback holding the table would keep it alive (a reference loop).
		table.add_computed_column(&"later", func(row: int, tick: int) -> float: return row * 0.5 + tick * 0.001)
		table.add_column(AIFactColumn.of_type(&"seen", ColumnType.TICKS, Rule.MARK_TICK))
		table.add_column(AIFactColumn.of_type(&"latest", ColumnType.TICKS, Rule.KEEP_LARGER))
		table.add_column(AIFactColumn.of_type(&"where", ColumnType.POSITION))
		table.add_column(AIFactColumn.of_type(&"flag", ColumnType.FLAG))
		table.add_column(AIFactColumn.of_type(&"tags", ColumnType.TAGS, Rule.ADD_TAGS))
		table.add_column(AIFactColumn.of_type(&"who", ColumnType.ENTITY))
		table.forget_when_faded = &"awareness"
		tables.append(table)
	var random := RandomNumberGenerator.new()
	random.seed = 8
	var differences := 0
	var first := ""
	var tick := 0
	var reads := 0
	for step in 4000:
		tick += random.randi_range(0, 12)
		var action := random.randi_range(0, 9)
		var entity := random.randi_range(1, 25)
		var column := random.randi_range(0, tables[0].column_count() - 1)
		var number := snappedf(random.randf_range(-0.4, 1.2), 0.01)
		var value: Variant = null
		match tables[0].get_column(column).type:
			ColumnType.NUMBER:
				value = number
			ColumnType.TICKS:
				value = tick + random.randi_range(-30, 60)
			ColumnType.POSITION:
				value = Vector3(random.randi_range(-9, 9), 0, random.randi_range(-9, 9))
			ColumnType.FLAG:
				value = random.randf() < 0.5
			ColumnType.TAGS:
				value = PackedInt64Array([random.randi_range(0, 15)])
			ColumnType.ENTITY:
				value = random.randi_range(-1, 25)
		for table in tables:
			match action:
				0, 1, 2, 3, 4, 5:
					table.write(table.add_row(entity), column, value, tick)
				6:
					if table.row_count() > 0:
						table.remove_row(entity % table.row_count())
				7:
					table.forget(tick)
		var probe := tick + random.randi_range(0, 400)
		if tables[0].row_count() != tables[1].row_count():
			differences += 1
			if first == "":
				first = "step %d: %d rows against %d" % [step, tables[0].row_count(), tables[1].row_count()]
			break
		for row in tables[0].row_count():
			for c in tables[0].column_count():
				reads += 1
				var gd: Variant = tables[0].value_at(row, c, probe)
				var cpp: Variant = tables[1].value_at(row, c, probe)
				var number_gd: float = tables[0].read_as_number(row, c, probe)
				var number_cpp: float = tables[1].read_as_number(row, c, probe)
				var same: bool = tables[0].entity_at(row) == tables[1].entity_at(row) and is_equal_approx(number_gd, number_cpp)
				if gd is float:
					same = same and is_equal_approx(gd, cpp)
				else:
					same = same and gd == cpp
				if not same:
					differences += 1
					if first == "":
						first = "step %d, row %d, column %s at tick %d: GDScript %s, C++ %s" % [step, row,
							tables[0].get_column(c).name, probe, gd, cpp]
	_check(differences == 0, "the twins agree on %d reads over 4000 random steps%s" % [reads, "" if first == "" else " (first: %s)" % first])


static func _straight_line(ticks: int) -> FadeProfile:
	var profile := FadeProfile.new()
	profile.mode = FadeProfile.Mode.LINEAR
	profile.fade_ticks = ticks
	return profile
