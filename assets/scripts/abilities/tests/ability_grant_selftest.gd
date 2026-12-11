## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for granting and revoking abilities in play through the ability
## section (step 10 of docs/pawn/UNITS_PROPOSAL.md): a grant from a definition file shows in the section and can start; a set grants
## by source and revoking the source takes them; a revoked ability is switched off, out of the section, and freed after the history
## depth; loading an earlier section (what a rollback does) takes a grant back and a later one brings it back; another pawn given the
## section (what a snapshot does on a client) builds the ability from its origin; a grant by an existing name replaces it.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/abilities/tests/ability_grant_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const SMASH := "res://assets/scripts/resources/abilities/heavy_smash.tres"
const SWING := "res://assets/scripts/resources/abilities/swing.tres"
const NO_AI: Array[StringName] = [&"AIManager", &"AISensingManager", &"AIMemory", &"AITargetSelector", &"AIStateManager", &"AIBehaviourManager"]


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- Ability grant self-test ---")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100, 1, 100)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	await _test_grant_and_revoke()
	await _test_load_follows_the_section()
	await _test_cue_section_for_followers() # Claude 2026-12-06 (bandwidth R2)
	await _test_indexed_cues() # Claude 2026-12-07 (C11)
	await _test_sets_and_replacing()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_grant_and_revoke() -> void:
	var pawn := await _make_pawn(Vector3(0, 0.1, 0))
	var manager := pawn.ability_manager
	var before: Array = manager.ability_records
	_check(before.size() > 0 and before.all(func(record: Array) -> bool: return record[1] == 0), "the section holds the abilities a pawn is built with, origin 0 (%d)" % before.size())
	var smash := manager.grant_ability(load(SWING), &"pickup")
	await _ticks(1)
	var names: Array = (manager.ability_records as Array).map(func(record: Array) -> String: return record[0])
	_check(smash != null and smash.name == &"Swing" and names.has("Swing") and manager.get_abilities().has(smash),
		"a grant from a definition file is made, named after the file, and in the section (%s)" % str(names))
	var record: Array = (manager.ability_records as Array).filter(func(entry: Array) -> bool: return entry[0] == "Swing")[0]
	_check(record[1] == ResourceLoader.get_resource_uid(SWING) and record[2] == &"pickup", "its record names its origin and who granted it")
	_check(manager.start_ability(smash), "and it can start")
	await _ticks(2)
	manager.revoke(&"pickup")
	await _ticks(1)
	names = (manager.ability_records as Array).map(func(entry: Array) -> String: return entry[0])
	_check(not smash.granted and not names.has("Swing") and not manager.get_abilities().has(smash) and not smash.is_running_timed(),
		"revoking the source switches it off (a run stops) and takes it out of the section")
	_check(is_instance_valid(smash), "its node is kept for a rollback")
	await _ticks(AbilityManager.REVOKED_KEPT_TICKS + 2)
	_check(not is_instance_valid(smash), "then freed once the history has moved past it")
	# Claude 2026-12-02 (code review): a revoked ability with charges takes its has_charges_tag with it.
	var charged: AbilityDefinition = load(SWING).duplicate()
	charged.max_charges = 2
	charged.has_charges_tag = &"status.has_ammo.ranged"
	charged.resource_name = "ChargedSwing"
	var ammo := manager.grant_ability(charged, &"quiver")
	await _ticks(2)
	_check(ammo != null and pawn.owned_tags.has(&"status.has_ammo.ranged"), "a granted ability with charges gives its pawn its ammo tag")
	manager.revoke(&"quiver")
	await _ticks(2)
	_check(not pawn.owned_tags.has(&"status.has_ammo.ranged"), "and revoking it takes the tag away")
	pawn.queue_free()
	await get_tree().physics_frame


# Claude 2026-12-06 (bandwidth R2): a client that only draws a pawn gets its cue section instead of its ability section. Loaded on a
# pawn it follows, the abilities match (built from their origin, the same ones granted) with the fields animation, effects and death
# read; on a pawn it simulates, loading cues does nothing. The sections go to the right clients (owner_only, followers_only).
func _test_cue_section_for_followers() -> void:
	var pawn := await _make_pawn(Vector3(15, 0.1, 0))
	var manager := pawn.ability_manager
	manager.grant_ability(load(SMASH), &"pickup")
	await _ticks(1)
	var records: Array = manager.ability_records
	# Claude 2026-12-07 (C11): written out (the starting abilities go by index in the section as sent).
	var cues: Array = manager._written_out((manager.ability_cues as Array).duplicate(true))
	var shaped := cues.size() == records.size()
	var record_of := {} # by name: the cue section is sorted by its names as sent (C11), the ability section by the real ones
	for record: Array in records:
		record_of[record[0]] = record
	for cue: Array in cues:
		var record: Array = record_of.get(cue[0], [])
		shaped = shaped and cue.size() == 6 and record.size() >= 3 and cue[1] == record[1] and cue[2] == record[2]
	_check(shaped and not cues.is_empty(), "the cue section has a cue record per ability: name, origin, source, started_at, ends_at, running steps")
	var state := manager._tick_state
	var records_at: int = state._state_index.get(manager._pushed_keys[&"ability_records"], -1)
	var cues_at: int = state._state_index.get(manager._pushed_keys[&"ability_cues"], -1)
	_check(records_at >= 0 and cues_at >= 0 and state.get_hidden_entries(false).has(records_at) and not state.get_hidden_entries(false).has(cues_at)
		and state.get_hidden_entries(true).has(cues_at) and not state.get_hidden_entries(true).has(records_at),
		"the ability section goes only to clients that simulate the pawn, the cue section only to those that draw it")
	# A pawn this machine only draws, given the cues, with Death running and the smash started.
	var other := await _make_pawn(Vector3(20, 0.1, 0))
	other.ability_manager._tick_state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER
	var now: int = TickDriver.tick
	for cue: Array in cues:
		if cue[0] == "Death":
			cue[3] = now
			cue[4] = now + 1000
		elif cue[0] == "HeavySmash":
			cue[3] = now - 5
	var drawn_starts: Array = []
	other.ability_manager.ability_started_drawn.connect(func(ability: AbilityBase) -> void: drawn_starts.append([String(ability.name), ability.started_at]))
	other.ability_manager.ability_cues = cues
	var built := other.ability_manager.get_node_or_null("HeavySmash") as AbilityBase
	_check(built != null and built.granted and built.definition == load(SMASH) and other.ability_manager.get_abilities().has(built),
		"a pawn it only draws, given the cues, builds the ability from its origin")
	_check(built != null and built.started_at == now - 5, "and takes its cue fields (started_at %d)" % (built.started_at if built else -1))
	_check(other.is_dead(), "and Death's ends_at makes it dead, as the full section did")
	# Claude 2026-12-06 (R2 review): a start on a drawn pawn is told for its sound (ability_started_drawn), once, and again when the
	# same ability starts anew.
	_check(drawn_starts.has(["HeavySmash", now - 5]) and drawn_starts.has(["Death", now]), "the starts are told for their sounds (%s)" % str(drawn_starts))
	drawn_starts.clear()
	other.ability_manager.ability_cues = cues
	_check(drawn_starts.is_empty(), "loading the same cues again tells nothing (%s)" % str(drawn_starts))
	for cue: Array in cues:
		if cue[0] == "HeavySmash":
			cue[3] = now + 3
	other.ability_manager.ability_cues = cues
	_check(drawn_starts == [["HeavySmash", now + 3]], "a new start of it is told (%s)" % str(drawn_starts))
	# On a pawn this machine simulates, the cues are only made from the section: loading them changes nothing.
	var before := manager.ability_records.duplicate(true)
	manager.ability_cues = cues
	_check(manager.ability_records == before and not pawn.is_dead(), "loading cues on a pawn it simulates does nothing")
	# Claude 2026-12-06 (C9): a pawn made before its machine hosts still has its real cues stored (the entry's first value is made
	# whole), and becoming a server makes them all once; so an empty section is never "not made yet", and a follower given one (a
	# server revoked every ability) switches them all off.
	var stored: Variant = state.get_state_values(TickDriver.tick)[cues_at] if state.has_state(TickDriver.tick) else null
	_check(stored is Array and not (stored as Array).is_empty(), # its first value: a grant since, offline, waits for its first flush as a server
		"a pawn made before its machine hosts has a real cue section stored from the start (%d cues; %d abilities now)" % [(stored as Array).size() if stored is Array else -1, records.size()])
	var mode_before := NetworkSession._mode
	NetworkSession._mode = NetworkSessionSingleton.Mode.SERVER
	manager._flush_records()
	var made_as_server := not manager._cues_stale and (manager._cues as Array).size() == records.size()
	NetworkSession._mode = mode_before
	_check(made_as_server, "and becoming a server makes every cue at its first flush")
	other.ability_manager.ability_cues = []
	var left_on := 0
	for ability in other.ability_manager.get_children():
		if ability is AbilityBase and (ability as AbilityBase).granted:
			left_on += 1
	_check(left_on == 0, "an empty cue section on a pawn it draws switches every ability off (%d left on)" % left_on)
	pawn.queue_free()
	other.queue_free()
	await get_tree().physics_frame


# A rollback loads an earlier section; a snapshot on a client loads the server's. Both go through ability_records.
func _test_load_follows_the_section() -> void:
	var pawn := await _make_pawn(Vector3(5, 0.1, 0))
	var manager := pawn.ability_manager
	var without: Array = manager.ability_records.duplicate(true)
	manager.grant_ability(load(SMASH), &"pickup")
	await _ticks(1)
	var with_it: Array = manager.ability_records.duplicate(true)
	manager.ability_records = without
	var smash := manager.get_node_or_null("HeavySmash") as AbilityBase
	_check(smash != null and not smash.granted and not manager.get_abilities().has(smash), "loading the section from before the grant switches it off")
	manager.ability_records = with_it
	_check(smash.granted and manager.get_abilities().has(smash), "and loading one from after brings the same node back")
	# Another pawn, as a client would be, given this pawn's section.
	var other := await _make_pawn(Vector3(10, 0.1, 0))
	other.ability_manager.ability_records = with_it
	var built := other.ability_manager.get_node_or_null("HeavySmash") as AbilityBase
	_check(built != null and built.granted and built.definition == load(SMASH) and other.ability_manager.get_abilities().has(built),
		"another pawn given the section builds the ability from its origin, as a client does from a snapshot")
	_check((other.ability_manager.ability_records as Array) == with_it, "and its section matches")
	pawn.queue_free()
	other.queue_free()
	await get_tree().physics_frame


func _test_sets_and_replacing() -> void:
	var pawn := await _make_pawn(Vector3(15, 0.1, 0))
	var manager := pawn.ability_manager
	var weapons := AbilitySet.new()
	weapons.abilities = [load(SMASH), load(SWING)]
	manager.grant_set(weapons, &"weapon_rack")
	await _ticks(1)
	_check(manager.get_node_or_null("HeavySmash") != null and manager.get_node_or_null("Swing") != null, "a set grants each of its abilities")
	var first_smash := manager.get_node("HeavySmash") as AbilityBase
	var again := manager.grant_ability(load(SMASH), &"perk")
	await _ticks(1)
	_check(again != first_smash and again.granted and not first_smash.granted and again.grant_source == &"perk", "a grant by a name already there replaces it (the later one wins)")
	manager.revoke_set(&"weapon_rack")
	await _ticks(1)
	_check(not (manager.get_node("Swing") as AbilityBase).granted and again.granted, "revoking the set takes only what it granted")
	pawn.queue_free()
	await get_tree().physics_frame


# Claude 2026-12-07 (C11): the abilities a unit starts with (its body's and its definition's) go in its cue section by their index in
# that list, with a check of their name; a drawn copy writes them out again, and a record whose check doesn't fit is left out, never
# read as another ability.
func _test_indexed_cues() -> void:
	var archer: PawnDefinition = load("res://assets/scripts/resources/units/archer.tres")
	var pawn := await _make_pawn(Vector3(25, 0.1, 0), archer)
	var manager := pawn.ability_manager
	manager.grant_ability(load(SMASH), &"pickup")
	await _ticks(1)
	var cues: Array = (manager._cues_of_section() as Array).duplicate(true)
	var indexed := 0
	var named_smash := false
	for cue: Array in cues:
		if AbilityManager.indexed_cue_index(cue) >= 0:
			indexed += 1
		elif cue[0] == "HeavySmash":
			named_smash = cue[2] == &"pickup" and cue[1] == ResourceLoader.get_resource_uid(SMASH)
	var own: int = manager._starting.size()
	var from_definition: bool = manager._starting.any(func(s: Array) -> bool: return StringName(s[2]) == archer.source())
	_check(own > 1 and from_definition and indexed == own and named_smash,
		"the %d abilities it started with (its definition's too) go by index, a picked-up one keeps its name, origin and source (%d indexed)" % [own, indexed])
	var other := await _make_pawn(Vector3(30, 0.1, 0), archer)
	other.ability_manager._tick_state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER
	var first: Array = manager._starting[0]
	var now: int = TickDriver.tick
	for cue: Array in cues:
		if AbilityManager.indexed_cue_index(cue) == 0:
			cue[3] = now
	other.ability_manager.ability_cues = cues
	var drawn := other.ability_manager.get_node_or_null(NodePath(String(first[0]))) as AbilityBase
	var smash := other.ability_manager.get_node_or_null(^"HeavySmash") as AbilityBase
	_check(drawn != null and drawn.granted and drawn.started_at == now and drawn.grant_source == StringName(first[2]) and smash != null and smash.granted,
		"a drawn copy writes them out again: %s started where the cue says, with its own source" % first[0])
	# A section patch (how a delta carries it) matches records by name: each indexed record has its own, so one start patches one record.
	var later: Array = cues.duplicate(true)
	for cue: Array in later:
		if AbilityManager.indexed_cue_index(cue) == 1:
			cue[3] = now + 5
	var patch: Array = NetDeltas.record_patch(later, cues)
	var rebuilt: Variant = NetDeltas.apply_record_patch(cues, patch)
	_check((patch[1] as Array).size() == 1 and (patch[2] as Array).is_empty() and (patch[3] as Array).is_empty() and rebuilt == later,
		"a section patch over indexed records changes only the one that started, and rebuilds the section exactly")
	var refused_before := int(NetworkSession.stats.get("cue_records_refused", 0))
	var tampered: Array = cues.duplicate(true)
	for cue: Array in tampered:
		if AbilityManager.indexed_cue_index(cue) == 0:
			cue[1] = int(cue[1]) ^ 1 # its name check no longer fits
	other.ability_manager.ability_cues = tampered
	_check(int(NetworkSession.stats.get("cue_records_refused", 0)) == refused_before + 1 and not drawn.granted,
		"a record whose name check doesn't fit is left out (that ability goes off), never read as another")
	pawn.queue_free()
	other.queue_free()
	await _ticks(1)


func _make_pawn(at: Vector3, definition: PawnDefinition = null) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = at
	pawn.definition = definition
	pawn.skip_default_parts = NO_AI
	add_child(pawn)
	await _ticks(2)
	return pawn


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
