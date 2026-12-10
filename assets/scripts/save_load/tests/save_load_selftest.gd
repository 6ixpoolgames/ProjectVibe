## Written by Claude (claude-opus-5-5), 2026-12-01: headless self-test for SaveGame (save/load proposal, step 1). A mass battle is saved
## mid-fight, played on, then loaded: every entity comes back under its id with the same saved values, and saving again at the same
## tick gives the same entities. Broken, cut-short, newer-format and other-content files are refused. Spawners are switched off for
## the round trip: they're a world system, saved from step 2 on.
##   godot --headless --path . "res://assets/scripts/save_load/tests/save_load_selftest.tscn"
extends SelfTest

const ARENA := "res://assets/scenes/samples/mass_battle_sample.tscn"
const PATH := "user://save_load_selftest/round_trip.sav"

var _arena: Node = null


func _ready() -> void:
	print("--- Save and load self-test ---")
	_test_unsaved_word()
	_arena = load(ARENA).instantiate()
	_arena.team_size = 6
	_arena.spawn_distance = 40.0 # they meet within seconds, so the save is mid-fight
	add_child(_arena)
	await get_tree().physics_frame
	_arena._start_offline()
	await _ticks(300)
	await _test_round_trip()
	await _test_first_think_wait()
	await _test_frozen_and_owned()
	_test_broken_files()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _ticks(count: int) -> void:
	var until := TickDriver.tick + count
	while TickDriver.tick < until:
		await get_tree().physics_frame


func _test_unsaved_word() -> void:
	var state := TickStateComponent.new()
	var plain = state._parse_entry_text("velocity")
	var left_out = state._parse_entry_text("_path_cache unsaved")
	var both = state._parse_entry_text("team pushed unsaved recorded")
	_check(plain.saved and not left_out.saved and left_out.key == "_path_cache", "an entry is saved unless it says unsaved")
	_check(not both.saved and both.pushed and both.recorded and both.key == "team", "and the word goes with the others, in any order")
	state.free()


func _test_round_trip() -> void:
	for spawner: PawnSpawner in _arena.get_spawners():
		spawner.active = false
	await get_tree().physics_frame # between ticks
	var tick := TickDriver.tick
	var before := SaveGame.gather(tick, "mid-fight")
	_check_equal(SaveGame.save_now(PATH, "mid-fight"), OK, "a mid-fight save is written")
	var header := SaveGame.read_header(PATH)
	_check(int(header.get("tick", -1)) == tick and header.get("name") == "mid-fight" and int(header.get("entity_count", 0)) == (before.entities as Array).size(),
		"its header says the tick, the name and how many entities (%d)" % (before.entities as Array).size())
	var units := (before.entities as Array).filter(func(e: Dictionary) -> bool: return int(e.definition) != 0)
	_check(units.size() >= 20, "units are saved by their definition (%d)" % units.size())
	await _ticks(60)
	_check_equal(SaveGame.load_now(PATH), OK, "and loads 60 ticks later")
	_check_equal(TickDriver.tick, tick, "the tick is the save's again")
	var after := SaveGame.gather(tick, "mid-fight")
	var by_id := {}
	for entry: Dictionary in after.entities:
		by_id[int(entry.id)] = entry
	var missing := 0
	var differ: Array[String] = []
	for entry: Dictionary in before.entities:
		var again: Variant = by_id.get(int(entry.id))
		if again == null:
			missing += 1
			continue
		for field in ["type", "owner", "definition", "faction"]:
			if entry[field] != again[field]:
				differ.append("%d.%s" % [entry.id, field])
		for key: String in entry.values:
			if not (again.values as Dictionary).has(key) or not _same(entry.values[key], again.values[key]):
				differ.append("%d.%s" % [entry.id, key])
	_check(missing == 0 and by_id.size() == (before.entities as Array).size(), "every entity is back under its id (%d missing, %d now)" % [missing, by_id.size()])
	_check(differ.is_empty(), "with the same saved values, saved again at the same tick (%d differ%s)" % [differ.size(), (": " + ", ".join(differ.slice(0, 6))) if not differ.is_empty() else ""])
	_check(NetworkSession.get_next_entity_id() >= int(header.get("next_entity_id", 0)), "and new ids carry on after the saved ones")
	await _ticks(60)
	_check(TickDriver.tick == tick + 60, "the game plays on from there")


# Claude 2026-12-10: a pawn spawned in play waits a few ticks before its AI first thinks (SpawnManager.setup_window_ticks); a save made
# in that wait keeps it, and a load restores the same deadline (and the tick it waited from), so the AI doesn't think early.
func _test_first_think_wait() -> void:
	var near: Pawn = null
	for entity: NetworkEntity in NetworkSession.get_entities():
		var unit := entity.get_parent() as Pawn
		if unit and unit.definition and unit.ai and not unit.is_dead():
			near = unit
			break
	var can_spawn := near != null and GameMode.spawn_manager != null and GameMode.spawn_manager.setup_window_ticks > 0
	_check(can_spawn, "(a unit to spawn beside, and a spawn manager with a setup window)")
	if not can_spawn:
		return
	var spawned := GameMode.spawn_manager.spawn_unit_near(near.definition, near.faction, near, 4.0)
	var waits := spawned != null and spawned.ai != null and spawned.ai.first_think_tick > TickDriver.tick
	_check(waits, "(a unit spawned in play waits before it thinks)")
	if not waits:
		return
	var id := spawned.get_network_entity().entity_id
	var first_think := spawned.ai.first_think_tick
	var waited_from: int = spawned.ai._waited_from
	await _ticks(1)
	var still_waiting := TickDriver.tick < first_think and spawned.ai.current_tick == 0
	_check(still_waiting, "(still waiting at tick %d, until %d)" % [TickDriver.tick, first_think])
	if not still_waiting:
		return
	var tick := TickDriver.tick
	_check_equal(SaveGame.save_now(PATH, "waiting"), OK, "a save made while a new pawn waits to think is written")
	await _ticks(first_think - tick + 10)
	_check(spawned.ai.current_tick >= first_think, "(its AI thought after the wait, before the load)")
	_check_equal(SaveGame.load_now(PATH), OK, "and loads after its wait ended")
	var back := NetworkSession.get_entity(id)
	var ai: AIManager = (back.get_parent() as Pawn).ai if back and back.get_parent() is Pawn else null
	_check(ai != null, "(the waiting pawn is back)")
	if ai == null:
		return
	_check(ai.first_think_tick == first_think and ai._waited_from == waited_from,
		"its first-think wait is restored as saved (first think %d, waited from %d; expected %d, %d)" % [ai.first_think_tick, ai._waited_from, first_think, waited_from])
	var thought_early := false
	while TickDriver.tick < first_think - 1:
		await get_tree().physics_frame
		thought_early = thought_early or ai.current_tick != 0
	_check(not thought_early, "its AI doesn't think before then")
	await _ticks(3)
	_check(ai.current_tick >= first_think, "and thinks from then on (tick %d)" % ai.current_tick)


# Saved values compared as the store compares them: the same type and value (floats exactly: both were rounded the same way).
func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and a == b


# Claude 2026-12-02 (code review): a frozen pawn (recording off: no store row) is saved with its state, not only its sync entries; and an
# owner who isn't here on load (a departed client) gives the entity to nobody.
func _test_frozen_and_owned() -> void:
	var units := NetworkSession.get_entities().filter(func(e: NetworkEntity) -> bool: return e.get_parent() is Pawn and e.state != null)
	var frozen: NetworkEntity = units[0]
	var owned: NetworkEntity = units[1]
	frozen.set_paused(true)
	await _ticks(5)
	var data := SaveGame.gather(TickDriver.tick)
	var entry: Dictionary = (data.entities as Array).filter(func(e: Dictionary) -> bool: return int(e.id) == frozen.entity_id)[0]
	var state_keys := (entry.values as Dictionary).keys().filter(func(k: String) -> bool: return not k.begins_with("sync:"))
	_check(state_keys.size() > 0, "a frozen pawn is saved with its state too, not only its sync entries (%d state entries)" % state_keys.size())
	frozen.set_paused(false)
	var owned_entry: Dictionary = (data.entities as Array).filter(func(e: Dictionary) -> bool: return int(e.id) == owned.entity_id)[0]
	owned_entry.owner = 4242 # a client that has gone
	SaveGame.apply(data)
	await _ticks(2)
	var back := NetworkSession.get_entity(owned_entry.id)
	_check(back != null and back.owner_peer == 0, "an owner who isn't here on load gives the entity to nobody (%s)" % [back.owner_peer if back else "gone"])


func _test_broken_files() -> void:
	var good := FileAccess.get_file_as_bytes(PATH)
	_check(not SaveGame.from_bytes(good).is_empty(), "(the saved file reads back)")
	_check(SaveGame.from_bytes(PackedByteArray([1, 2, 3])).is_empty(), "a file that isn't a save is refused")
	_check(SaveGame.from_bytes(good.slice(0, good.size() / 2)).is_empty(), "so is one cut short")
	var newer := good.duplicate()
	newer.encode_u16(4, SaveGame.FORMAT_VERSION + 1)
	_check(SaveGame.from_bytes(newer).is_empty(), "and one from a newer format")
	var huge := good.duplicate()
	huge.encode_u32(6, SaveGame.MAX_BODY_BYTES + 1)
	_check(SaveGame.from_bytes(huge).is_empty(), "and one claiming a body past the limit")
	var other := SaveGame.gather(TickDriver.tick)
	other.header.content_hash = int(other.header.content_hash) + 1
	var other_path := "user://save_load_selftest/other_content.sav"
	var file := FileAccess.open(other_path, FileAccess.WRITE)
	file.store_buffer(SaveGame.to_bytes(other))
	file.close()
	var tick := TickDriver.tick
	_check(SaveGame.load_now(other_path) == ERR_INVALID_DATA and TickDriver.tick == tick, "one made by other content isn't loaded, and nothing changes")
	# Claude 2026-12-01 (review): another tick rate, an entity missing what loading needs, an id past what packets carry, and the
	# write going to a file beside the slot first.
	var count := NetworkSession.get_entities().size()
	var slower := SaveGame.gather(TickDriver.tick)
	slower.header.tick_rate = TickDriver.get_tick_rate() / 2
	_write(other_path, SaveGame.to_bytes(slower))
	_check(SaveGame.load_now(other_path) == ERR_INVALID_DATA and NetworkSession.get_entities().size() == count,
		"one saved at another tick rate isn't loaded (its timers are tick deadlines)")
	var no_position := SaveGame.gather(TickDriver.tick)
	(no_position.entities[0] as Dictionary).erase("position")
	_check(SaveGame.from_bytes(SaveGame.to_bytes(no_position)).is_empty(), "an entity missing its position makes the file broken, before anything is removed")
	var big_id := SaveGame.gather(TickDriver.tick)
	big_id.entities[0].id = SaveGame.MAX_ENTITY_ID + 1
	_check(SaveGame.from_bytes(SaveGame.to_bytes(big_id)).is_empty(), "so does an id past 32 bits")
	_check(SaveGame.save_now(PATH) == OK and not FileAccess.file_exists(PATH + SaveGame.TEMP_SUFFIX) and not SaveGame.read_header(PATH).is_empty(),
		"saving over a slot goes through a file beside it, which replaces the slot whole")


func _write(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
