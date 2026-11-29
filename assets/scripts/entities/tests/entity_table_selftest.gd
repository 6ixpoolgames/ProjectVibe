## Written by Claude (claude-opus-5-5), 2026-11-29 (was pawn_table_selftest, 2026-11-09): headless self-test for the shared entity
## table (EntityTable and its twin EntityTableGD, step 9b of docs/pawn/ENTITIES_PROPOSAL.md) and the AI grid built from it
## (AIPawnGrid). Every rule runs on both twins; then fixed slots and generations, kinds and dead, the grid against a brute-force
## search, a long run of random changes on both twins that must agree, and what each costs.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/entities/tests/entity_table_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NO_AI: Array[StringName] = [&"AIManager", &"AISensingManager", &"AIMemory", &"AITargetSelector", &"AIStateManager", &"AIBehaviourManager"]


func _ready() -> void:
	print("--- Entity table self-test ---")
	var twins: Array[bool] = [false]
	if ClassDB.class_exists(&"EntityTable"):
		twins.append(true)
	else:
		print("  (no C++ library here: the GDScript twin only)")
	for native in twins:
		SharedEntityTable.use_native = native
		SharedEntityTable.reset()
		print("-- %s --" % ("C++ EntityTable" if native else "EntityTableGD"))
		_test_slots_and_keys()
		await _test_reuse_and_generations()
		_test_columns()
		_test_stat_columns()
		_test_once_a_tick()
		_test_kinds_and_dead()
		_test_owned_tags()
	SharedEntityTable.use_native = true
	SharedEntityTable.reset()
	if twins.has(true):
		_test_grid_matches_brute_force()
		_test_twins_agree()
		_measure_costs()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


## Entities take slots in the order they join, keyed by their entity numbers; a slot never moves when another leaves.
func _test_slots_and_keys() -> void:
	var a := _make_pawn(Vector3(0, 0, 0), 9)
	var b := _make_pawn(Vector3(1, 0, 0), 4)
	var c := _make_pawn(Vector3(2, 0, 0))
	var table: Object = SharedEntityTable.get_table()
	var slots := [table.get_slot(a), table.get_slot(b), table.get_slot(c)]
	_check(slots == [0, 1, 2], "slots in the order entities join (%s)" % str(slots))
	var keys: PackedInt64Array = table.get_keys()
	_check(keys[0] == 9 and keys[1] == 4 and keys[2] == EntityNumber.of(c), "keyed by entity number: the network id, or the path's hash without one (%s)" % str(keys))
	remove_child(b)
	_check(table.get_slot(a) == 0 and table.get_slot(c) == 2 and not table.is_slot_live(1) and table.get_count() == 2,
		"one leaving frees its slot; the others don't move")
	add_child(b)
	_check(table.get_slot(b) == 3, "coming back before the reuse delay takes a new slot (%d)" % table.get_slot(b))
	for pawn in [a, b, c]:
		pawn.free()
	_check(table.get_count() == 0, "every entity that left is gone from the table")


## A freed slot is reused once it has waited the reuse delay, the lowest first, with its generation raised (a table of its own, so
## slots freed by other checks don't count).
func _test_reuse_and_generations() -> void:
	var table: Object = ClassDB.instantiate(&"EntityTable") if SharedEntityTable.use_native and ClassDB.class_exists(&"EntityTable") else EntityTableGD.new()
	table.set_reuse_delay(10)
	var things: Array[Node3D] = []
	for i in 4:
		var thing := Node3D.new()
		add_child(thing)
		things.append(thing)
	table.add(things[0], 1, EntityTableGD.Kind.OTHER)
	table.add(things[1], 2, EntityTableGD.Kind.OTHER)
	table.refresh(1000)
	var generation: int = table.get_generation(0)
	table.remove(things[0])
	table.refresh(1005)
	table.add(things[2], 3, EntityTableGD.Kind.OTHER)
	_check(table.get_slot(things[2]) == 2, "not reused before the delay: a new slot (%d)" % table.get_slot(things[2]))
	table.refresh(1010)
	table.add(things[3], 4, EntityTableGD.Kind.OTHER)
	_check(table.get_slot(things[3]) == 0 and table.get_generation(0) == generation + 1, "reused after it, with the next generation")
	for thing in things:
		thing.free()
	await get_tree().process_frame


## Columns are off until switched on, by hand or by a system that requires them, and a game can add its own.
func _test_columns() -> void:
	var pawn := _make_pawn(Vector3(1, 0, 2))
	pawn.velocity = Vector3(3, 0, 4)
	var table: Object = SharedEntityTable.get_table()
	table.refresh(50)
	var row: Dictionary = table.get_row(table.get_slot(pawn))
	_check(not table.is_column_on(&"velocity") and not row.has("velocity") and row.has("position") and row.has("team") and row.has("kind")
		and row.has("dead"), "optional columns start off; key, kind, position, team and dead are always there (%s)" % str(row.keys()))
	_check(table.enable_column(&"velocity") and table.is_column_on(&"velocity"), "switched on by hand")
	table.refresh(50)
	_check(table.get_row(table.get_slot(pawn)).get("velocity") == Vector3(3, 0, 4), "and the next refresh fills it, even in the same tick")
	table.disable_column(&"velocity")
	_check(not table.get_row(table.get_slot(pawn)).has("velocity"), "switched off by hand: gone")
	table.require_column(&"grounded")
	table.disable_column(&"grounded") # warns: a system needs it
	_check(table.is_column_on(&"grounded"), "a column a system requires stays on when switched off by hand (with a warning)")
	if not table.has_column(&"rest_ticks"):
		_check(table.add_column(&"rest_ticks", TYPE_INT, &"sleep_check_ticks", 0), "a game's own column, read from a property")
	table.refresh(51)
	var slot: int = table.get_slot(pawn)
	_check(table.get_row(slot).get("rest_ticks") == pawn.sleep_check_ticks and (table.get_column(&"rest_ticks") as PackedInt64Array)[slot] == pawn.sleep_check_ticks,
		"its values, in a row and as a whole column")
	_check(not table.add_column(&"rest_ticks", TYPE_INT, &"x", 0) and not table.enable_column(&"no_such_column"), "a name that's taken, or one that doesn't exist, is refused with an error")
	pawn.free()


## Pushed columns: Detectability is a stat, copied into the table when it changes, and taken at the next tick's refresh.
func _test_stat_columns() -> void:
	var pawn := _make_pawn(Vector3(2, 0, 2))
	var table: Object = SharedEntityTable.get_table()
	table.enable_column(&"detectability")
	table.refresh(200)
	var stat: Stat = pawn.status_manager.get_stat(StatusManager.DETECTABILITY) if pawn.status_manager else null
	_check(stat != null and is_equal_approx(table.get_row(table.get_slot(pawn))["detectability"], 1.0), "the Detectability stat is mirrored, starting at 1")
	SelfTest.set_detectability(pawn, 0.5)
	table.refresh(200)
	_check(is_equal_approx(table.get_row(table.get_slot(pawn))["detectability"], 1.0), "the table takes the change at its next tick, not mid-tick")
	table.refresh(201)
	_check(is_equal_approx(table.get_row(table.get_slot(pawn))["detectability"], 0.5), "and has it then")
	SelfTest.set_detectability(pawn, 1.0)
	if not table.has_column(&"armour"):
		table.add_pushed_column(&"armour", TYPE_FLOAT, &"no_such_property", 0.0)
	_check(table.set_value(pawn, &"armour", 3.0), "a game's own pushed column takes a value")
	table.refresh(203)
	_check(is_equal_approx(table.get_row(table.get_slot(pawn))["armour"], 3.0), "which is there after the next refresh")
	_check(not table.set_value(pawn, &"velocity", Vector3.ONE), "set_value refuses a column that's read from the entity (with an error)")
	table.disable_column(&"armour")
	pawn.free()


## Rows are read once a tick: a second refresh in the same tick changes nothing; the next tick sees the move.
func _test_once_a_tick() -> void:
	var pawn := _make_pawn(Vector3(5, 0, 7))
	pawn.team = 3
	var table: Object = SharedEntityTable.get_table()
	_check(table.refresh(100), "the first refresh of a tick reads")
	var row: Dictionary = table.get_row(table.get_slot(pawn))
	_check(row["position"] == pawn.global_position and row["team"] == 3, "its row holds the entity's values (%s)" % str(row))
	pawn.global_position = Vector3(50, 0, 50)
	_check(not table.refresh(100) and table.get_row(table.get_slot(pawn))["position"] == Vector3(5, 0, 7), "a second refresh in the same tick reads nothing")
	_check(table.refresh(101) and table.get_row(table.get_slot(pawn))["position"] == Vector3(50, 0, 50), "the next tick reads the move")
	pawn.free()


## Any entity joins: its kind says what it is, and a pawn's dead flag is a column.
func _test_kinds_and_dead() -> void:
	var table: Object = SharedEntityTable.get_table()
	var pawn := _make_pawn(Vector3.ZERO)
	var prop := Node3D.new()
	prop.name = "Crate"
	add_child(prop)
	EntityRegistry.join(prop) # anything that matters to gameplay can join
	table.refresh(300)
	_check(table.get_row(table.get_slot(pawn))["kind"] == EntityTableGD.Kind.PAWN and table.get_row(table.get_slot(prop))["kind"] == EntityTableGD.Kind.OTHER,
		"a pawn's kind and a prop's")
	pawn.dead = true
	table.refresh(301)
	_check(table.get_row(table.get_slot(pawn))["dead"] == true and table.get_row(table.get_slot(prop))["dead"] == false, "dead is read each refresh")
	EntityRegistry.leave(prop)
	_check(table.get_slot(prop) == -1, "it leaves through the registry too")
	prop.free()
	pawn.free()


## Owned tags on any entity, a crate as well as a pawn, reach the table's owned_tags column at the next refresh.
func _test_owned_tags() -> void:
	var table: Object = SharedEntityTable.get_table()
	var crate := Node3D.new()
	crate.name = "TaggedCrate"
	var tags := OwnedTags.new()
	tags.name = "OwnedTags"
	crate.add_child(tags)
	add_child(crate)
	EntityRegistry.join(crate)
	_check(tags.entity == crate and tags.pawn == null, "OwnedTags works under an entity that isn't a pawn")
	tags.add(Tags.STATUS.DEAD)
	table.refresh(400)
	var words: PackedInt64Array = table.get_row(table.get_slot(crate))[SharedEntityTable.OWNED_TAGS]
	_check(words == tags.get_words(), "its words reach the owned_tags column (%s)" % str(words))
	tags.remove(Tags.STATUS.DEAD)
	table.refresh(401)
	words = table.get_row(table.get_slot(crate))[SharedEntityTable.OWNED_TAGS]
	_check(words == tags.get_words() and words.count(0) == words.size(), "and leave it when no longer owned")
	EntityRegistry.leave(crate)
	crate.free()


## The grid's answers equal a brute-force search: pawns in range on other teams, nearest first, ties by entity number; other kinds
## of entity are never found.
func _test_grid_matches_brute_force() -> void:
	var pick := RandomNumberGenerator.new()
	pick.seed = 7
	var pawns: Array[Pawn] = []
	var id := 100
	for i in 60:
		pawns.append(_make_pawn(Vector3(pick.randi_range(-20, 20), 0, pick.randi_range(-20, 20)), id))
		pawns[-1].team = i % 3
		id += 1
	for angle in [0.0, PI * 0.5, PI, PI * 1.5]: # four exactly 6 m from the middle, for ties
		pawns.append(_make_pawn(Vector3(cos(angle) * 6.0, 0, sin(angle) * 6.0).round(), id))
		pawns[-1].team = 1
		id += 1
	# Some pawns leave and others join in their slots' places, so slot order isn't key order.
	for i in 8:
		pawns[i * 7].free()
		pawns[i * 7] = _make_pawn(Vector3(pick.randi_range(-20, 20), 0, pick.randi_range(-20, 20)), 10 + i)
		pawns[i * 7].team = i % 3
	var crate := Node3D.new()
	add_child(crate)
	EntityRegistry.join(crate)
	var grid: Object = SharedEntityTable.get_grid()
	var mismatches := 0
	var asked := 0
	for tick in range(2000, 2030):
		for seeker in pawns:
			asked += 1
			var got: Array = grid.query(seeker.global_position, 9.0, seeker.team, seeker, 8, tick)
			if got != _brute_force(pawns, seeker, 9.0, 8):
				mismatches += 1
	_check(mismatches == 0, "the grid matches a brute-force search, nearest first, ties by entity number, pawns only (%d queries, %d differ)" % [asked, mismatches])
	EntityRegistry.leave(crate)
	crate.free()
	for pawn in pawns:
		pawn.free()


func _brute_force(pawns: Array[Pawn], seeker: Pawn, radius: float, cap: int) -> Array:
	var found := []
	for other in pawns:
		if other == seeker or other.team == seeker.team:
			continue
		var d := seeker.global_position.distance_squared_to(other.global_position)
		if d <= radius * radius:
			found.append([d, EntityNumber.of(other), other])
	found.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	return found.slice(0, cap).map(func(e): return e[2])


## Random joins, leaves, refreshes, pushes and column switches on a C++ table and a GDScript one side by side: every row the same.
func _test_twins_agree() -> void:
	var tables: Array[Object] = [EntityTableGD.new(), ClassDB.instantiate(&"EntityTable")]
	for table in tables:
		table.set_reuse_delay(5)
		table.add_pushed_column(&"armour", TYPE_FLOAT, &"no_such_property", 0.0)
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var nodes: Array[Node3D] = []
	for i in 30:
		var node := Node3D.new()
		node.name = "Thing%d" % i
		add_child(node)
		nodes.append(node)
	var differences := 0
	var first := ""
	var tick := 0
	for step in 3000:
		var node := nodes[random.randi_range(0, nodes.size() - 1)]
		var action := random.randi_range(0, 7)
		if action == 5:
			node.position = Vector3(random.randi_range(-9, 9), 0, random.randi_range(-9, 9))
		for table in tables:
			match action:
				0, 1:
					table.add(node, nodes.find(node) * 3, nodes.find(node) % 3)
				2:
					table.remove(node)
				3:
					table.set_value(node, &"armour", float(step % 7))
				4:
					table.enable_column(&"velocity") if step % 2 == 0 else table.disable_column(&"velocity")
		if action >= 6:
			tick += 1
			for table in tables:
				table.refresh(tick)
		var gd: Object = tables[0]
		var cpp: Object = tables[1]
		var same: bool = gd.get_slot_count() == cpp.get_slot_count() and gd.get_count() == cpp.get_count() and gd.get_keys() == cpp.get_keys()
		for slot in mini(gd.get_slot_count(), cpp.get_slot_count()):
			if not same:
				break
			same = gd.get_row(slot) == cpp.get_row(slot) and gd.get_generation(slot) == cpp.get_generation(slot)
		if not same:
			differences += 1
			if first == "":
				first = "step %d: GDScript %s, C++ %s" % [step, str(gd.get_keys()), str(cpp.get_keys())]
	_check(differences == 0, "the twins agree on every row over 3000 random steps%s" % ("" if first == "" else " (first: %s)" % first))
	for node in nodes:
		node.free()


## What each twin costs: a refresh per entity, and an entity joining and leaving.
func _measure_costs() -> void:
	var nodes: Array[Node3D] = []
	for i in 300:
		var node := Node3D.new()
		node.position = Vector3(i, 0, 0)
		add_child(node)
		nodes.append(node)
	for native in [false, true]:
		var table: Object = ClassDB.instantiate(&"EntityTable") if native else EntityTableGD.new()
		table.enable_column(&"velocity")
		var started := Time.get_ticks_usec()
		for i in nodes.size():
			table.add(nodes[i], i, EntityTableGD.Kind.OTHER)
		var add_us := float(Time.get_ticks_usec() - started) / nodes.size()
		started = Time.get_ticks_usec()
		for tick in range(1, 101):
			table.refresh(tick)
		var refresh_us := float(Time.get_ticks_usec() - started) / 100.0 / nodes.size()
		started = Time.get_ticks_usec()
		for node in nodes:
			table.remove(node)
		var remove_us := float(Time.get_ticks_usec() - started) / nodes.size()
		print("        %s: a refresh %.2f µs per entity; joining %.1f µs, leaving %.1f µs" % ["C++ EntityTable" if native else "EntityTableGD", refresh_us, add_us, remove_us])
		if native:
			_check(refresh_us < 1.0, "the C++ table's refresh costs under 1 µs per entity (%.2f)" % refresh_us)
	for node in nodes:
		node.free()


# A pawn placed directly, not simulated (no ticks run here). With an entity id, its NetworkEntity gets that id before it enters the
# tree, the way NetworkSession configures one.
func _make_pawn(at: Vector3, entity_id := -1) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = at
	pawn.skip_default_parts = NO_AI
	if entity_id >= 0:
		for child in pawn.get_children():
			if child is NetworkEntity:
				child.entity_id = entity_id
	add_child(pawn)
	return pawn
