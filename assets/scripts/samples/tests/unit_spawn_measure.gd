# Written by Claude (claude-opus-5-5), 2026-11-30. History: units/CHANGELOG.md.
## Measures what a unit costs to spawn inside a running mass battle (units step 11): the swordsman and the archer, with each
## definition's packed scene cache on and off in turns (PawnDefinition.cache_scenes), so both see the same battle. Not pass/fail: it
## prints the cost of a whole spawn (SpawnManager.spawn_unit) for each, and of building its scene alone.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --path . "res://assets/scripts/samples/tests/unit_spawn_measure.tscn" -- --size=50 --spawns=60
## Settings, after "--": --size=N pawns a faction already fighting (50); --spawns=N units timed for each case (60); --warmup=N ticks
## the battle runs first (300).
##
## Test code: it reaches into the sample (_start_offline) the way mass_battle_measure does (docs/TEST_AND_DEBUG_CODE.md).
extends Node

const SWORDSMAN := preload("res://assets/scripts/resources/units/swordsman.tres")
const ARCHER := preload("res://assets/scripts/resources/units/archer.tres")
const RED := preload("res://assets/scripts/resources/units/red_goblins.tres")

var _size := 50
var _spawns := 60
var _warmup := 300
var _breakdown := false # --breakdown: each node's _ready in a spawn, added up by its path in the pawn
var _timing := false
var _last_usec := 0
var _by_node := {} # path in the pawn -> microseconds
var _pawn_root: Node = null


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--size="):
			_size = int(argument.trim_prefix("--size="))
		elif argument.begins_with("--spawns="):
			_spawns = int(argument.trim_prefix("--spawns="))
		elif argument.begins_with("--warmup="):
			_warmup = int(argument.trim_prefix("--warmup="))
		elif argument == "--breakdown":
			_breakdown = true
	if _breakdown:
		get_tree().node_added.connect(_on_node_added)
	if GameMode.replay_recorder:
		GameMode.replay_recorder.enabled = false
	var arena: Node = load("res://assets/scenes/samples/mass_battle_sample.tscn").instantiate()
	arena.team_size = _size
	add_child(arena)
	await get_tree().physics_frame
	arena._start_offline()
	var until := TickDriver.tick + _warmup
	while TickDriver.tick < until:
		await get_tree().physics_frame
	var pawns := get_tree().get_nodes_in_group(Pawn.GROUP).size()
	print("--- Unit spawns in the mass battle: %d a faction, %d pawns fighting, %d units a case ---" % [_size, pawns, _spawns])
	# First spawns of each kind build their caches; they're done here, outside the timing.
	for definition in [SWORDSMAN, ARCHER]:
		for cached in [true, false]:
			PawnDefinition.cache_scenes = cached
			var first := GameMode.spawn_manager.spawn_unit(definition, RED, &"", {"position": Vector3(0, 1, 0), "yaw": 0.0})
			if first:
				NetworkSession.despawn(first.get_network_entity().entity_id)
	var results := {}
	for i in _spawns:
		for definition in [SWORDSMAN, ARCHER]:
			for cached in [true, false]: # in turns, so both see the same battle
				PawnDefinition.cache_scenes = cached
				var key := "%s, %s" % [definition.resource_path.get_file().get_basename(), "cached" if cached else "from the body"]
				var spent: Array = results.get(key, [0, 0, 0])
				# Building alone, then the whole spawn as the game does it (SpawnManager, NetworkSession, entering the tree).
				var started := Time.get_ticks_usec()
				definition.spawn_scene().instantiate().free()
				var built := Time.get_ticks_usec()
				_timing = _breakdown and cached
				_last_usec = Time.get_ticks_usec()
				var pawn := GameMode.spawn_manager.spawn_unit(definition, RED, &"", {"position": Vector3(0, 1, 0), "yaw": 0.0})
				var whole := Time.get_ticks_usec()
				if _timing:
					_by_node["(after the last ready)"] = _by_node.get("(after the last ready)", 0) + whole - _last_usec
				_timing = false
				_pawn_root = null
				spent[0] += built - started
				spent[1] += whole - built
				spent[2] += 1
				results[key] = spent
				if pawn:
					NetworkSession.despawn(pawn.get_network_entity().entity_id)
		await get_tree().physics_frame # the battle goes on between rounds
	PawnDefinition.cache_scenes = false # the default
	if _breakdown:
		# The sample's own spawn handler (ArenaSample._on_entity_spawned), step by step: it's off while the base spawns, then each
		# step is timed on its own.
		NetworkSession.entity_spawned.disconnect(arena._on_entity_spawned)
		var steps := {"base spawn (no sample handler)": 0, "watch (debug draw)": 0, "cooldowns: definitions made unique": 0, "cooldowns: set": 0, "cooldowns: abilities gathered again": 0, "scale health": 0,
			"readout label": 0}
		for i in _spawns:
			var at := Time.get_ticks_usec()
			var pawn := GameMode.spawn_manager.spawn_unit(SWORDSMAN, RED, &"", {"position": Vector3(0, 1, 0), "yaw": 0.0})
			var t := [at, Time.get_ticks_usec()]
			arena._debug_draw.watch(pawn)
			t.append(Time.get_ticks_usec())
			# arena._lengthen_cooldowns(pawn), in its three parts
			var manager := pawn.ability_manager
			manager.begin_settings_change()
			var cooldowns: Dictionary = arena._debug_cooldowns()
			var picked: Array[AbilityBase] = []
			for ability in manager.get_abilities():
				if cooldowns.has(String(ability.name)):
					picked.append(ability)
			for ability in picked:
				ability.make_definition_unique()
			t.append(Time.get_ticks_usec())
			for ability in picked:
				ability.cooldown_ticks = cooldowns[String(ability.name)]
			t.append(Time.get_ticks_usec())
			manager.end_settings_change()
			t.append(Time.get_ticks_usec())
			arena._scale_health(pawn)
			t.append(Time.get_ticks_usec())
			arena._make_readout(pawn)
			t.append(Time.get_ticks_usec())
			var keys := steps.keys()
			for k in keys.size():
				steps[keys[k]] += t[k + 1] - t[k]
			NetworkSession.despawn(pawn.get_network_entity().entity_id)
			await get_tree().physics_frame
		NetworkSession.entity_spawned.connect(arena._on_entity_spawned)
		# Gathering the abilities, by part: each ability's settings, steps, record and effects, as _collect_abilities does them.
		var parts := {"prepare_settings": 0, "collect_steps": 0, "prepare_record": 0, "_collect_effects": 0}
		var one := GameMode.spawn_manager.spawn_unit(SWORDSMAN, RED, &"", {"position": Vector3(0, 1, 0), "yaw": 0.0})
		for i in _spawns:
			for child in one.ability_manager.get_children():
				var ability := child as AbilityBase
				if ability == null or not ability.granted:
					continue
				var t0 := Time.get_ticks_usec()
				ability.prepare_settings()
				var t1 := Time.get_ticks_usec()
				ability.collect_steps()
				var t2 := Time.get_ticks_usec()
				ability.prepare_record()
				var t3 := Time.get_ticks_usec()
				one.ability_manager._collect_effects(ability)
				var t4 := Time.get_ticks_usec()
				parts.prepare_settings += t1 - t0
				parts.collect_steps += t2 - t1
				parts.prepare_record += t3 - t2
				parts._collect_effects += t4 - t3
		print("  gathering a swordsman's abilities, by part (ms a gathering):")
		for k: String in parts:
			print("    %6.3f  %s" % [parts[k] / 1000.0 / _spawns, k])
		print("  a swordsman's spawn, step by step (ms):")
		for k: String in steps:
			print("    %6.3f  %s" % [steps[k] / 1000.0 / _spawns, k])
	for key: String in results:
		var r: Array = results[key]
		print("  %-30s a spawn %.2f ms (of it, building the scene %.2f ms)" % [key, r[1] / 1000.0 / r[2], r[0] / 1000.0 / r[2]])
	if _breakdown:
		var names := _by_node.keys()
		names.sort_custom(func(a: String, b: String) -> bool: return _by_node[a] > _by_node[b])
		var count := float(_spawns * 2)
		print("  cached spawns, time between ready signals, ms a spawn (a node's own _ready, its children's before it):")
		var total := 0
		var groups := {} # by the first part of the path
		for n: String in names:
			total += _by_node[n]
			var group := n.get_slice("/", 0) + ("/" + n.get_slice("/", 1) if n.get_slice_count("/") > 2 else "")
			groups[group] = groups.get(group, 0) + _by_node[n]
		for n in names.slice(0, 12):
			print("    %6.3f  %s" % [_by_node[n] / 1000.0 / count, n])
		print("  by group (%d nodes, %.2f ms a spawn in all):" % [names.size(), total / 1000.0 / count])
		var group_names := groups.keys()
		group_names.sort_custom(func(a: String, b: String) -> bool: return groups[a] > groups[b])
		for n in group_names.slice(0, 15):
			print("    %6.3f  %s" % [groups[n] / 1000.0 / count, n])
		var visual := names.filter(func(n: String) -> bool: return n.begins_with("Visual"))
		print("  Visual's own (%d nodes):" % visual.size())
		for n in visual.slice(0, 12):
			print("    %6.3f  %s" % [_by_node[n] / 1000.0 / count, n])
	print("ALL PASSED")
	get_tree().quit()


func _on_node_added(node: Node) -> void:
	if not _timing:
		return
	if _pawn_root == null and node is Pawn:
		_pawn_root = node
	node.ready.connect(_on_node_ready.bind(node), CONNECT_ONE_SHOT)


func _on_node_ready(node: Node) -> void:
	if not _timing:
		return
	var now := Time.get_ticks_usec()
	var key := String(_pawn_root.get_path_to(node)) if _pawn_root and (_pawn_root == node or _pawn_root.is_ancestor_of(node)) else "(outside) " + node.get_class()
	_by_node[key] = _by_node.get(key, 0) + now - _last_usec
	_last_usec = Time.get_ticks_usec()
