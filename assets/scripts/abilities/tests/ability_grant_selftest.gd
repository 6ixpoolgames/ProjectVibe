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


func _make_pawn(at: Vector3) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = at
	pawn.skip_default_parts = NO_AI
	add_child(pawn)
	await _ticks(2)
	return pawn


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
