## Written by Claude (claude-opus-5-5), 2026-11-28: headless self-test for AIFactTable and AIFactColumn (step 8b): each column type and
## its defaults, the write rules and their clamping, a rule that doesn't suit its type, fades (delay, held, an alternative fade picked
## by a flag or a number), forgetting (faded, dead, freed), rows keyed by entity number, shared tables, the AI manager's blackboard, and
## today's memory as columns giving the same awareness as AIMemoryStoreGD for the same sightings.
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


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE # fades are checked in exact ticks at 60 a second
	print("--- AI fact table self-test ---")
	_test_columns_and_rows()
	_test_write_rules()
	_test_fades()
	await _test_forgetting()
	_test_shared()
	await _test_blackboard()
	await _test_same_as_todays_memory()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_columns_and_rows() -> void:
	var table := AIFactTable.new()
	var threat := table.add_column(AIFactColumn.number(&"threat", Rule.ADD, 0.5))
	var first := table.add_row(700)
	_check(table.add_row(700) == first and table.row_count() == 1, "a row per entity number: adding it again gives the same row")
	_check(is_equal_approx(table.number_at(first, threat, 0), 0.5), "a new row gets the column's default")
	var seen := table.add_column(AIFactColumn.of_type(&"last_seen", ColumnType.TICKS, Rule.MARK_TICK))
	var where := table.add_column(AIFactColumn.of_type(&"last_known", ColumnType.POSITION))
	var flag := table.add_column(AIFactColumn.of_type(&"certain", ColumnType.FLAG))
	var tags := table.add_column(AIFactColumn.of_type(&"observed", ColumnType.TAGS, Rule.ADD_TAGS))
	var who := table.add_column(AIFactColumn.of_type(&"attacker", ColumnType.ENTITY))
	_check(table.ticks_at(first, seen) == -1 and table.position_at(first, where) == Vector3.ZERO and not table.flag_at(first, flag)
		and table.entity_value_at(first, who) == -1 and table.tags_at(first, tags).count(0) == table.tags_at(first, tags).size(),
		"a column added later gives existing rows its default: never, the origin, false, no entity, no tags")
	_check(table.add_column(AIFactColumn.of_type(&"threat", ColumnType.NUMBER)) == threat and table.column_count() == 6,
		"a column of a name already there isn't added again")
	_check(table.column_index(&"last_known") == where and table.column_index(&"nothing") == -1, "columns are found by name")
	var second := table.add_row(300)
	table.write_position(second, where, Vector3(1, 2, 3))
	table.write_entity(second, who, 42)
	table.write_flag(second, flag, true)
	_check(table.position_at(second, where) == Vector3(1, 2, 3) and table.entity_value_at(second, who) == 42 and table.flag_at(second, flag),
		"positions, entities and flags are written and read back")
	table.remove_row(first)
	_check(table.row_count() == 1 and table.row_of(300) == 0 and table.row_of(700) == -1 and table.entity_at(0) == 300
		and table.position_at(0, where) == Vector3(1, 2, 3), "removing a row moves the later ones up, values and all")
	var version := table.version
	table.write_flag(0, flag, false)
	_check(table.version > version, "every write raises the version")


func _test_write_rules() -> void:
	var table := AIFactTable.new()
	var row := table.add_row(1)
	var capped := table.add_column(AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0))
	table.write_number(row, capped, 0.7, 10)
	table.write_number(row, capped, 0.7, 11)
	_check(is_equal_approx(table.number_at(row, capped, 11), 1.0), "add stops at max_value")
	table.write_number(row, capped, -5.0, 12)
	_check(is_equal_approx(table.number_at(row, capped, 12), 0.0), "and at min_value")
	var larger := table.add_column(AIFactColumn.number(&"peak", Rule.KEEP_LARGER))
	table.write_number(row, larger, 3.0, 10)
	table.write_number(row, larger, 2.0, 11)
	_check(is_equal_approx(table.number_at(row, larger, 11), 3.0), "keep the larger keeps 3 against 2")
	var latest := table.add_column(AIFactColumn.of_type(&"latest", ColumnType.TICKS, Rule.KEEP_LARGER))
	table.write_ticks(row, latest, 50, 0)
	table.write_ticks(row, latest, 20, 0)
	_check(table.ticks_at(row, latest) == 50, "and works on ticks")
	var mark := table.add_column(AIFactColumn.of_type(&"attacked_me_at", ColumnType.TICKS, Rule.MARK_TICK))
	table.write_ticks(row, mark, 999, 77)
	_check(table.ticks_at(row, mark) == 77, "mark the tick writes the current tick, whatever value is given")
	var replaced := table.add_column(AIFactColumn.number(&"morale"))
	table.write_number(row, replaced, 0.4, 0)
	table.write_number(row, replaced, 0.1, 0)
	_check(is_equal_approx(table.number_at(row, replaced, 0), 0.1), "overwrite replaces")
	var added_tags := table.add_column(AIFactColumn.of_type(&"observed", ColumnType.TAGS, Rule.ADD_TAGS))
	var set_tags := table.add_column(AIFactColumn.of_type(&"now", ColumnType.TAGS))
	table.write_tags(row, added_tags, PackedInt64Array([1]))
	table.write_tags(row, added_tags, PackedInt64Array([4]))
	table.write_tags(row, set_tags, PackedInt64Array([1]))
	table.write_tags(row, set_tags, PackedInt64Array([4]))
	_check(table.tags_at(row, added_tags)[0] == 5 and table.tags_at(row, set_tags)[0] == 4, "add tags adds; overwrite replaces")
	var mismatch := AIFactColumn.of_type(&"where", ColumnType.TICKS, Rule.ADD) # add on a ticks column: a mistake
	_check(not mismatch.rule_suits_type(), "add doesn't suit a ticks column")
	var wrong := table.add_column(mismatch)
	table.write_ticks(row, wrong, 5, 0)
	table.write_ticks(row, wrong, 3, 0)
	_check(table.ticks_at(row, wrong) == 3, "a rule that doesn't suit the type overwrites (with a warning)")


func _test_fades() -> void:
	var table := AIFactTable.new()
	var row := table.add_row(1)
	var in_view := table.add_column(AIFactColumn.of_type(&"in_view_until", ColumnType.TICKS))
	var certain := table.add_column(AIFactColumn.of_type(&"certain", ColumnType.FLAG))
	var column := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
	column.fade = _straight_line(300)
	column.fade_delay_ticks = 100
	column.held_by = &"in_view_until"
	column.alternative_when = &"certain"
	column.alternative_fade = _straight_line(1000)
	var awareness := table.add_column(column)
	table.write_number(row, awareness, 0.8, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1100), 0.8), "full through the delay")
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.4), "then linear: halfway through 300 ticks, half")
	_check(table.number_at(row, awareness, 1400) == 0.0, "and nothing at the end")
	table.write_ticks(row, in_view, 1500, 1400)
	_check(is_equal_approx(table.number_at(row, awareness, 1450), 0.8), "held while its held_by deadline lasts")
	_check(table.number_at(row, awareness, 1501) == 0.0, "and fading again after it")
	table.write_flag(row, certain, true)
	_check(is_equal_approx(table.number_at(row, awareness, 1600), 0.8 * 0.4), "a true flag picks the alternative fade: no delay, 1000 ticks")
	column.alternative_when = &"certainty"
	table = _table_with(column, [&"in_view_until", &"certainty"])
	row = table.add_row(1)
	awareness = table.column_index(&"awareness")
	table.write_number(row, awareness, 0.8, 1000)
	table.write_number(row, table.column_index(&"certainty"), 0.5, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.4), "a number under 1 keeps the first fade")
	table.write_number(row, table.column_index(&"certainty"), 1.0, 1000)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.6), "1 or more picks the alternative")
	table.write_number(row, awareness, 0.0, 1250)
	_check(is_equal_approx(table.number_at(row, awareness, 1250), 0.6) and table.written_tick_at(row, awareness) == 1250,
		"a write starts the fade again from the value now")


func _test_forgetting() -> void:
	var table := AIFactTable.new()
	var column := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
	column.fade = _straight_line(100)
	var awareness := table.add_column(column)
	table.forget_when_faded = &"awareness"
	var alive := Mortal.new()
	var dying := Mortal.new()
	var freed := Mortal.new()
	for node in [alive, dying, freed]:
		add_child(node)
	for entry in [[10, alive], [20, dying], [30, freed]]:
		var row := table.add_row(entry[0], entry[1])
		table.write_number(row, awareness, 1.0, 1000)
	table.add_row(40) # never written: no awareness at all
	dying.dead = true
	freed.free()
	var removed := table.forget(1010)
	_check(removed == PackedInt64Array([20, 30, 40]), "dead, freed and faded-out rows go, in row order")
	_check(table.row_count() == 1 and table.row_of(10) == 0 and table.node_at(0) == alive, "the rest stay, with their nodes")
	_check(table.forget(1099).is_empty() and table.forget(1100) == PackedInt64Array([10]), "a row goes once its forget column has faded")
	table.forget_dead = false
	var row := table.add_row(50, dying)
	table.write_number(row, awareness, 1.0, 2000)
	_check(table.forget(2001).is_empty(), "forget_dead off keeps a dead entity's row")
	alive.queue_free()
	dying.queue_free()
	await get_tree().process_frame


func _test_shared() -> void:
	var squad := AIFactTable.new()
	AIFactTable.register_shared(&"squad", squad)
	_check(AIFactTable.shared(&"squad") == squad and AIFactTable.shared(&"world") == null, "shared tables are found by name")
	AIFactTable.unregister_shared(&"squad")
	_check(AIFactTable.shared(&"squad") == null, "and can be unregistered")


func _test_blackboard() -> void:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	add_child(pawn)
	await get_tree().physics_frame
	var blackboard := pawn.ai.blackboard
	_check(blackboard != null and blackboard.row_count() == 1, "the AI manager has a blackboard with one row")
	var morale := blackboard.ensure_column(&"morale", ColumnType.NUMBER)
	blackboard.write_number(AIManager.BLACKBOARD_ROW, morale, 0.4, 0)
	_check(blackboard.ensure_column(&"morale", ColumnType.NUMBER) == morale
		and is_equal_approx(blackboard.number_at(AIManager.BLACKBOARD_ROW, morale, 0), 0.4), "a fact's column is made when first written")
	_check(blackboard.forget(100000).is_empty(), "the blackboard's row is never forgotten")
	pawn.queue_free()
	await get_tree().process_frame


# Today's memory (AIMemoryStoreGD) and a table set up as today's memory, given the same sightings and checks: the same awareness.
# The table's columns: awareness (add up to 1; uncertain 300 + 300, certain 0 + 1200 by the certain flag; held while in view),
# certain (a flag), in_view_until (a deadline: a sighting holds it for the continuous-sighting time, a check that misses ends it).
func _test_same_as_todays_memory() -> void:
	var store := AIMemoryStoreGD.new()
	store.configure_fades(_straight_line(300), 300, false, _straight_line(1200), 0, false, 30)
	var column := AIFactColumn.number(&"awareness", Rule.ADD, 0.0, 1.0)
	column.fade = _straight_line(300)
	column.fade_delay_ticks = 300
	column.held_by = &"in_view_until"
	column.alternative_when = &"certain"
	column.alternative_fade = _straight_line(1200)
	var table := _table_with(column, [&"in_view_until", &"certain"])
	var awareness := table.column_index(&"awareness")
	var certain := table.column_index(&"certain")
	var in_view := table.column_index(&"in_view_until")
	var entity := Node3D.new()
	add_child(entity)
	var row := table.add_row(EntityNumber.of(entity), entity)
	# [tick, "see" with a gain, or "miss"], then the ticks to compare at.
	var events := [[1000, 0.4], [1010, 0.3], [1015, "miss"], [1400, 0.2], [1405, "miss"], [1800, 0.9], [1820, 0.5], [1830, "miss"]]
	var compare_at := [1012, 1020, 1300, 1450, 1600, 1700, 1801, 1825, 1900, 2500, 3100]
	var differences := PackedStringArray()
	for tick in range(1000, 3101):
		for event: Array in events:
			if event[0] != tick:
				continue
			if event[1] is String:
				store.record_check(entity, tick)
				table.write_ticks(row, in_view, -1, tick)
			else:
				store.record_sighting(entity, event[1], tick, Vector3.ZERO)
				var gain: float = 1.0 if table.flag_at(row, certain) else event[1] # today's rule: a certain entry refills
				table.write_number(row, awareness, gain, tick)
				table.write_ticks(row, in_view, tick + 30, tick)
				if table.number_at(row, awareness, tick) >= 1.0:
					table.write_flag(row, certain, true)
		if compare_at.has(tick):
			var today: float = store.awareness_at(store.find(entity), tick)
			var as_columns := table.number_at(row, awareness, tick)
			if not is_equal_approx(today, as_columns):
				differences.append("%d: %.3f against %.3f" % [tick, today, as_columns])
	_check(differences.is_empty(), "today's memory as columns gives the same awareness at %d ticks%s" % [compare_at.size(),
		"" if differences.is_empty() else ": " + ", ".join(differences)])
	_check(table.flag_at(row, certain) == store.is_certain_at(store.find(entity)), "and the same certain flag")
	entity.queue_free()
	await get_tree().process_frame


# A table with these helper columns (ticks for a name ending _until, else a number or a flag) and then the column itself.
func _table_with(column: AIFactColumn, helpers: Array) -> AIFactTable:
	var table := AIFactTable.new()
	for helper: StringName in helpers:
		if String(helper).ends_with("_until"):
			table.add_column(AIFactColumn.of_type(helper, ColumnType.TICKS))
		elif helper == &"certain":
			table.add_column(AIFactColumn.of_type(helper, ColumnType.FLAG))
		else:
			table.add_column(AIFactColumn.number(helper))
	table.add_column(column)
	return table


static func _straight_line(ticks: int) -> FadeProfile:
	var profile := FadeProfile.new()
	profile.mode = FadeProfile.Mode.LINEAR
	profile.fade_ticks = ticks
	return profile
