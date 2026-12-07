## Written by Claude (claude-opus-5-5), 2026-11-10: headless check that everything a pawn changes while it plays rolls back, the owner's
## request. The commonest desync is a new variable that changes during play but was never added to the rolled-back list
## (get_rollback_properties() on an ability, state_properties on the pawn): a correction rewinds everything else and leaves it
## behind. This finds them when they're written instead of as a mystery desync later.
##
## How: two pawns walk, sprint, jump, dash, swing and hit each other for a few seconds, and every script variable on the pawn and its
## ability and stat parts is compared tick by tick. One that changes and isn't in the pawn's TickStateComponent lists fails, unless
## it's in NOT_ROLLED_BACK below with the reason it doesn't need to. AI parts aren't checked: the AI runs on the server only, which
## never rolls back.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/pawn/tests/rollback_coverage_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NO_AI: Array[StringName] = [&"AISensingManager", &"AIMemory", &"AITargetSelector", &"AIStateManager", &"AIBehaviourManager"]

## Variables that change during play on purpose without rolling back, as "Script name:variable", each with why. A new variable that
## changes during play belongs in its rolled-back list, unless it's one of these kinds.
const NOT_ROLLED_BACK := {
	# Worked out from the abilities' timers, which roll back: a timer starting or stopping, including a rollback loading it through
	# its setter, marks these to be worked out again before they're next used.
	"AbilityManager:_locked_mask": "worked out from the timers",
	# Claude 2026-11-17: a count of changes for the AI's kept answers (AIInputs.action_ready); it only goes up, and the AI never runs
	# while a rollback replays ticks, so going back would only hide a change.
	"AbilityManager:readiness_version": "a change counter for the AI",
	"AbilityManager:_locks_dirty": "worked out from the timers",
	"AbilityManager:_timed": "worked out from the timers",
	"AbilityManager:_timers_dirty": "worked out from the timers",
	"AbilityManager:_running_actions": "worked out from the timers: ends_at's setter keeps it, a rollback's load included. Claude 2026-12-08 (simulation round 8)",
	"AbilityManager:_work": "this tick's list of actions with work, made again each tick. Claude 2026-12-08 (simulation round 8)",
	# For drawing: the body's place and facing at the last two ticks, so Visual moves smoothly between them. Never read by the
	# simulation, except that a stale one only stops a pawn sleeping for a tick (Pawn._can_sleep), which is safe.
	# Claude 2026-11-19: smoothing moved to VisualSmoother (drawing only); what's left on the pawn is where its last run left it.
	"Pawn:_next_due_tick": "worked out in _prepare_run from the step, the tick and its own number, and used the same tick",
	"Pawn:due_tick": "worked out after each run from the step and _last_run_tick, which roll back, and set to 0 by a load (_on_state_loaded); only tells the driver when to call it",
	# Claude 2026-11-21: replaces _position_after_run; set by a teleport, cleared as a run begins and by a load.
	"Pawn:_moved_since_run": "teleported since its last run began: cleared as each run begins and by a load (_on_state_loaded); only keeps a pawn awake one run longer",
	# Worked out fresh every tick from rolled-back state (Pawn._can_sleep: "nothing remembered"); kept for readouts.
	"Pawn:is_sleeping": "worked out each tick",
	"AbilityManager:_records": "the ability section as last pushed or loaded, which is the rolled-back entry itself (ability_records)",
	"AbilityManager:_cues": "the cue section as last pushed or loaded, made from the ability section; the entry itself (ability_cues). Claude 2026-12-06 (R2)",
	"AbilityManager:_cue_of": "each ability's last cue record, a cache made from its record; a load marks it stale (_cues_stale) and the next flush makes it again. Claude 2026-12-06 (R2 review)",
	"AbilityManager:_record_of": "each ability's last record, built from fields that roll back, to make the section; set again by a load",
	"Pawn:facing": "yaw and pitch, which roll back, read as one direction: it holds no state of its own (Claude 2026-11-29, step 9g)",
	# Claude 2026-11-22: read once from the pawn's collision shape, which doesn't change in play (the crowd mover asks for it).
	"Pawn:_body_radius": "read once from the collision shape, which doesn't change in play",
	"Pawn:_body_shape": "found once: the collision shape node, which doesn't change in play",
	# Claude 2026-11-22 (ability spec 13.3): the swing's hit run, made on first use. Its hit list is the ability's pawns_hit_this_run,
	# which rolls back; its intersect log is for hooks and debugging, and is cleared as each run starts.
	"MeleeAttackAbility:hit_run": "made on first use; its hit list is pawns_hit_this_run, which rolls back, and its log is cleared each run",
	# Walk's and Sprint's copies of their stats, read again whenever the StatusManager's version changes (pawn spec 15.2). Sprint fills
	# them the first time it runs; Walk already has by the time play starts here, but the same holds for it.
	"SprintAbility:_acceleration": "a cache of stats",
	"SprintAbility:_air_control": "a cache of stats",
	"SprintAbility:_deceleration": "a cache of stats",
	"SprintAbility:_speed": "a cache of stats",
	"SprintAbility:_stats_speed_stat": "a cache of stats",
	"SprintAbility:_stats_version": "a cache of stats",
	"SprintAbility:_turn_rate": "a cache of stats",
	"WalkAbility:_acceleration": "a cache of stats",
	"WalkAbility:_air_control": "a cache of stats",
	"WalkAbility:_deceleration": "a cache of stats",
	"WalkAbility:_speed": "a cache of stats",
	"WalkAbility:_stats_speed_stat": "a cache of stats",
	"WalkAbility:_stats_version": "a cache of stats",
	"WalkAbility:_turn_rate": "a cache of stats",
	# Claude 2026-11-10 (pawn spec 8.11): the StatusManager's active list rolls back as active_effects, which is a window onto
	# _entries; the rest is what its held parts add up to, worked out from that list whenever it changes, rollback loads included.
	"StatusManager:_entries": "the storage behind active_effects, which rolls back",
	"StatusManager:_dirty": "worked out from active_effects",
	"StatusManager:_soonest": "the soonest deadline in active_effects, worked out whenever it changes",
	"StatusManager:_stat_changes": "worked out from active_effects",
	"StatusManager:_touched_stats": "worked out from active_effects",
	"StatusManager:_ability_bonuses": "worked out from active_effects",
	"StatusManager:_resistance_bits": "worked out from active_effects",
	# A stat's value, while a held StatModifier changes it: base_value with the parts' changes, worked out the same way.
	"Stat:value": "worked out from active_effects",
	# Claude 2026-11-16 (wider audit): the totals the StatusManager hands a stat (Stat.set_modifiers), which value is worked out from.
	"Stat:_added": "worked out from the effects list, like Stat:value",
	"Stat:_multiplied": "worked out from the effects list, like Stat:value",
	# Goes up whenever a stat's value changes, so abilities that keep stat values read them again (pawn spec 15.2). A rollback that
	# puts a value back changes it again, so it never needs to go back itself.
	"StatusManager:version": "a change counter for caches",
	# Claude 2026-11-21 (ability spec 4): the soonest cooldown, buffer or combo window end, worked out again whenever a deadline is set,
	# a rollback load included.
	"AbilityManager:_next_deadline": "worked out from the deadlines, which roll back",
	# Who this swing has already hit, so each pawn is hit once. Hits are decided on the authority only and never in a replay, and the
	# server never rolls back, so this is never needed on a machine that does. Hidden before 2026-11-10 by the shared keys.
	"MeleeAttackAbility:_hit_this_swing": "on the server only, which never rolls back",
	"MeleeAttackAbility:_warn_query": "the target warning's reused query and sphere, made on first use; set again before every query",
	"MeleeAttackAbility:_warn_excluded": "the body the reused warning query leaves out, its own pawn's; checked before every query",
	# Claude 2026-11-22 (ability spec 8): AbilityBase.pawns_hit_this_run rolls back now, as entity ids, so it's no longer excused.
	# Claude 2026-11-16 (pawn spec 8.21): worked out at the start of each tick from _last_run_tick and tick_step, which roll back, and
	# cleared when a rollback loads state (_on_state_loaded), so a replay works them out again.
	"Pawn:_prepared_tick": "worked out each tick from _last_run_tick, which rolls back",
	"Pawn:_runs_this_tick": "worked out each tick from _last_run_tick, which rolls back",
	"Pawn:ticks_elapsed": "worked out each tick from _last_run_tick, which rolls back",
	# The safeguard's count of step starts this tick: reset from the tick's own number, so a replay counts the same way.
}


func _ready() -> void:
	print("--- Rollback coverage self-test ---")
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	var a := _pawn(Vector3(0, 0.1, 0), 1)
	var b := _pawn(Vector3(0, 0.1, -1.4), 2)
	# Claude 2026-11-10 (pawn spec 8.11): a's swing also slows what it hits, and boosts a's own dash for a moment, so over-time
	# effects, a changed stat and a changed ability number are part of the fight.
	_add_test_effects(a)
	var applied_to_a: Array[StringName] = []
	a.status_manager.effect_applied.connect(func(effect: Effect, _application: EffectApplication) -> void: applied_to_a.append(effect.effect_name))
	await _ticks(20) # parts settle: one-off setup and caches filled on the first ticks aren't play
	var watched: Array[Node] = []
	for pawn in [a, b]:
		watched.append_array(_watched_nodes(pawn))
	var registered := {}
	for pawn in [a, b]:
		_add_registered(pawn, registered)
	var before := _snapshot(watched)
	var changed := {} # "Script:variable" -> true
	var hands_a := _ai(a)
	var hands_b := _ai(b)
	for step in 360:
		match step:
			0: hands_a.look_at_point(b.global_position + Vector3.UP)
			10: hands_a.press(&"primary")
			40: hands_b.move_in_direction(Vector3(1, 0, 0))
			50: hands_b.hold(&"sprint")
			80: hands_b.press(&"jump")
			120: hands_b.press(&"dash")
			150:
				hands_b.hold(&"sprint", false)
				hands_b.stop()
			160: hands_b.look_at_point(a.global_position + Vector3.UP)
			170: hands_b.press(&"primary")
			200: hands_a.press(&"dash")
			260: hands_a.press(&"primary")
		await get_tree().physics_frame
		var now := _snapshot(watched)
		for key in now:
			if before.has(key) and not _same(before[key], now[key]):
				changed[key.split("|")[2]] = key.split("|")[1] # Claude 2026-11-10: the key has the pawn first now
		before = now
	var unlisted: Array[String] = []
	var excused: Array[String] = []
	for key in changed:
		var node_path: String = changed[key]
		var variable := String(key).split(":")[1]
		if registered.has("%s:%s" % [node_path, variable]):
			continue
		if NOT_ROLLED_BACK.has(key):
			excused.append(key)
		else:
			unlisted.append("%s (on %s)" % [key, node_path])
	unlisted.sort()
	print("  changed during play: %d variables, %d excused (not rolled back on purpose)" % [changed.size(), excused.size()])
	for line in unlisted:
		print("    not rolled back: " + line)
	_check(unlisted.is_empty(), "every variable that changes during play rolls back or is listed in NOT_ROLLED_BACK with why (%d not)" % unlisted.size())
	var stale: Array[String] = []
	for key in NOT_ROLLED_BACK:
		if not changed.has(key):
			stale.append(key)
	print("    (listed but not seen changing this run: %s)" % ", ".join(stale) if not stale.is_empty() else "    (every listed variable was seen changing)")
	_check(changed.size() > 10, "the run exercised the pawns: %d variables changed" % changed.size())
	_check(applied_to_a.has(&"coverage dash boost"), "a's swing put its on-hit boost on a (%s)" % [applied_to_a])
	_check(changed.has("StatusManager:_entries") and changed.has("Stat:value"), "and over-time effects were on them, changing a stat (Claude 2026-11-10)")
	a.free()
	b.free()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


# The pawn, and its parts that simulate during a rollback: abilities and stats. Not AI, not visuals. Claude 2026-11-10: and effects.
func _watched_nodes(pawn: Pawn) -> Array[Node]:
	var out: Array[Node] = [pawn]
	if pawn.status_manager:
		out.append(pawn.status_manager)
	for part in [pawn.ability_manager, pawn.status_manager]:
		if part == null:
			continue
		out.append(part)
		for child in part.get_children():
			if child.get_script() != null:
				out.append(child)
	return out


# Every "path:property" the pawn's TickStateComponent rolls back or takes as input, the path relative to the pawn ("" for the pawn).
func _add_registered(pawn: Pawn, out: Dictionary) -> void:
	for child in pawn.get_children():
		if child is TickStateComponent:
			for entry in child.state_properties + child.input_properties:
				var text := String(entry).split(" ")[0] # drops an encoding such as " @angle_u16"
				var parts := text.split(":")
				var path := parts[0] if parts.size() == 2 else ""
				var property := parts[parts.size() - 1]
				out["%s:%s" % [_label(pawn, pawn.get_node_or_null(path) if path != "" else pawn), property]] = true
	# Claude 2026-11-29 (step 10): every ability's state rolls back as fields of its record in the ability section, one state entry.
	if pawn.ability_manager:
		for child in pawn.ability_manager.get_children():
			var ability := child as AbilityBase
			if ability == null:
				continue
			for field in ability._record_fields:
				var slash := field.find("/")
				var node: Node = ability if slash < 0 else ability.get_node_or_null(NodePath(field.substr(0, slash)))
				if node:
					out["%s:%s" % [_label(pawn, node), field.substr(slash + 1) if slash >= 0 else field]] = true


# "path|Script:variable" -> value, for every script variable on these nodes. Objects are compared by identity, the rest by value.
# Claude 2026-11-10: "pawn|path|Script:variable": with the pawn's instance id first. Both pawns' parts shared one key before, so the
# second pawn's value hid any change on the first.
func _snapshot(nodes: Array[Node]) -> Dictionary:
	var out := {}
	for node in nodes:
		if not is_instance_valid(node):
			continue
		var script: Script = node.get_script()
		var script_name: String = script.get_global_name() if script.get_global_name() != &"" else script.resource_path.get_file().get_basename()
		var path := _label(_pawn_of(node), node)
		for property in node.get_property_list():
			if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
				continue
			var value: Variant = node.get(property["name"])
			if value is Object:
				value = value.get_instance_id() if is_instance_valid(value) else 0
			elif value is Array or value is Dictionary:
				value = value.duplicate(true)
			elif typeof(value) >= TYPE_PACKED_BYTE_ARRAY and typeof(value) < TYPE_MAX:
				value = value.duplicate() # Claude 2026-11-10: packed arrays are shared too, so without a copy a change never shows
			out["%d|%s|%s:%s" % [_pawn_of(node).get_instance_id(), path, script_name, property["name"]]] = value
	return out


# The pawn a watched node belongs to: itself, or the nearest Pawn above it.
func _pawn_of(node: Node) -> Node:
	var at := node
	while at and not at is Pawn:
		at = at.get_parent()
	return at


# The node's path from its pawn, without the pawn's own name, so both pawns' parts share one key.
func _label(pawn: Node, node: Node) -> String:
	return "" if node == pawn or node == null else String(pawn.get_path_to(node))


# Claude 2026-11-10: on a's swing, an on-hit slow for the target and an on-hit boost to its own dash. Added before the pawn's first
# tick. Claude 2026-11-24: as a hit definition of its own (its swing's effects plus these), now that effects live in definitions.
func _add_test_effects(pawn: Pawn) -> void:
	var melee: AbilityBase = pawn.ability_manager.get_node("MeleeAttack")
	var slow := Effect.new()
	slow.effect_name = &"coverage slow"
	slow.duration_ticks = 60
	var slower := StatModifier.new()
	slower.stat = &"MoveSpeed"
	slower.multiply = 0.5
	slow.modifiers = [slower]
	var boost := Effect.new()
	boost.effect_name = &"coverage dash boost"
	boost.is_harmful = false
	boost.duration_ticks = 60
	var stronger := AbilityModifier.new()
	stronger.ability_tag = Tags.ABILITY.MOVEMENT_DASH
	stronger.number = AbilityModifier.Number.INTERRUPT_PRIORITY
	stronger.amount = 5
	boost.modifiers = [stronger]
	var hit: HitDefinition = melee.hit_definition().duplicate()
	var target_effects: Array[Effect] = melee.hit_definition().target_effects.duplicate()
	target_effects.append(slow)
	hit.target_effects = target_effects
	hit.attacker_effects = [boost]
	slow.register()
	boost.register()
	melee.use_hit_definition(hit)


func _same(x: Variant, y: Variant) -> bool:
	return typeof(x) == typeof(y) and x == y


func _pawn(at: Vector3, team: int) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.skip_default_parts = NO_AI
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	return pawn


func _ai(pawn: Pawn) -> AIController:
	return pawn.controller_manager.ai_controller as AIController


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
