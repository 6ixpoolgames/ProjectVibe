## Written by Claude (claude-opus-5-5), 2026-11-09: headless self-test for AIStateManager and AIStateBase. Checks picking by priority,
## the fixed order, forced states with priorities, running out and releasing, the signal, and the odd cases at the top of
## AIStateManager.gd. Claude 2026-11-09 (scaling spec step 3): and forces asked for during a tick, which wait for the next AI step.
## Claude 2026-11-25 (pawn spec 16.10 step 6b): forcing is gone; the AI manager's request inbox is checked instead.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_state_manager_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"


## A state a test can switch on and off, with a tunable threshold the way real states should have.
class SwitchState extends AIStateBase:
	@export var needed := 1
	var level := 0
	var entered := 0
	var exited := 0

	func prerequisites_met(_context: AIManager) -> bool:
		return level >= needed

	func enter(_context: AIManager) -> void:
		entered += 1

	func exit(_context: AIManager) -> void:
		exited += 1


func _ready() -> void:
	# Claude 2026-11-09 (scaling spec step 6): these checks count exact ticks at the reference rate, 60 a second, so they pin it, even
	# in a run at another rate (-- --tick-rate=30). tick_rate_selftest checks that converted settings last the same time at 30.
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- AI state manager self-test ---")
	await _test_priority_order()
	_test_fixed_order()
	await _test_request_inbox() # Claude 2026-11-25 (pawn spec 16.10 step 6b): forcing is gone; outside requests go through the inbox
	await _test_requests_between_pawns() # Claude 2026-12-08 (AI batcher round 1, rule 2.6)
	_test_odd_cases()
	await _test_cpp_twin() # Claude 2026-12-06 (simulation round 4)
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_priority_order() -> void:
	var combat := _state("Combat", 20)
	var alert := _state("Alert", 10)
	var pawn := _make_pawn([alert, combat]) # added lowest first on purpose
	var states := pawn.ai.state_manager
	var changes := []
	states.state_changed.connect(func(old, new, reason): changes.append([old, new, reason]))
	await _ticks(3) # decisions every tick in this test
	_check(states.get_current_state().name == &"Idle", "nothing fits but Idle: Idle")
	_check(changes.size() == 1 and changes[0][0] == null and changes[0][1].name == &"Idle", "state_changed for the first pick, with no old state")
	alert.level = 1
	await _ticks(2)
	_check(states.get_current_state() == alert and alert.entered == 1, "Alert fits: Alert, and its enter() ran")
	combat.level = 1
	await _ticks(2)
	_check(states.get_current_state() == combat and alert.exited == 1, "Combat fits too: the higher priority wins, and Alert's exit() ran")
	combat.level = 0
	await _ticks(2)
	_check(states.get_current_state() == alert, "Combat stops fitting: back to Alert at once, with no stay rule")
	alert.needed = 2 # a threshold changed in the inspector
	await _ticks(2)
	_check(states.get_current_state().name == &"Idle", "a tunable threshold: raising it drops the pawn to Idle")
	_check(changes.size() == 5, "one signal per change (%d)" % changes.size())
	pawn.free()


func _test_fixed_order() -> void:
	# Two states with the same priority: the name decides, whichever was added first.
	var first := _make_pawn([_state("Bravo", 5, 0), _state("Alpha", 5, 0)])
	var second := _make_pawn([_state("Alpha", 5, 0), _state("Bravo", 5, 0)])
	var a: Array[StringName] = []
	var b: Array[StringName] = []
	for state in first.ai.state_manager.get_states():
		a.append(state.name)
	for state in second.ai.state_manager.get_states():
		b.append(state.name)
	_check(a == b and a[0] == &"Alpha", "the same order whatever order they were added in: %s" % str(a))
	first.ai.state_manager.update_state(0)
	second.ai.state_manager.update_state(0)
	_check(first.ai.state_manager.get_current_state().name == &"Alpha" and second.ai.state_manager.get_current_state().name == &"Alpha", "so both pick the same state")
	first.free()
	second.free()


## Claude 2026-11-25 (pawn spec 16.10 step 6b): forcing a state or a target is gone. Requests from outside the AI go through the AI
## manager's inbox: asked during a tick (here from after_simulate, as another pawn's hit or ability would), they wait for the pawn's
## next AI step and apply in the order asked; on a client they're ignored, with one warning.
func _test_request_inbox() -> void:
	var pawn := _make_pawn([_state("Combat", 20)])
	await _ticks(2)
	var behaviours := pawn.ai.behaviour_manager
	var charge := AIBehaviourModifier.new()
	charge.granted_tags = [Tags.AI.STANCE_MELEE]
	var seen := {}
	TickDriver.after_simulate.connect(func(_dt: float, _tick: int) -> void:
		pawn.ai.add_modifier(charge, &"shout")
		pawn.ai.set_input(&"test_morale", 0.25)
		seen["waiting"] = pawn.ai.waiting_requests()
		seen["applied right away"] = behaviours.get_modifiers().size(), CONNECT_ONE_SHOT)
	await _ticks(1)
	_check(seen.get("waiting", 0) == 2 and seen.get("applied right away", -1) == 0, "requests asked during a tick wait in the inbox")
	await _ticks(2)
	_check(behaviours.get_modifiers().size() == 1 and pawn.owned_tags.has(Tags.AI.STANCE_MELEE) and pawn.ai.waiting_requests() == 0,
			"the pawn's next AI step applies them: the modifier is added, its tag owned")
	_check(is_equal_approx(pawn.ai.inputs.value(AIInputs.slot_of(&"test_morale")), 0.25), "and the game's input is set")
	# In the order asked: a remove then an add leaves the modifier; an add then a remove leaves none.
	pawn.ai.remove_modifiers(&"shout")
	pawn.ai.add_modifier(charge, &"shout")
	pawn.ai.apply_requests()
	_check(behaviours.get_modifiers().size() == 1, "remove, then add: in the order asked, it's there")
	pawn.ai.add_modifier(charge, &"other")
	pawn.ai.remove_modifiers(&"other")
	pawn.ai.remove_modifiers(&"shout")
	pawn.ai.apply_requests()
	_check(behaviours.get_modifiers().is_empty() and not pawn.owned_tags.has(Tags.AI.STANCE_MELEE), "add, then remove: none left")
	# A source asked by object is kept by its id, so one freed before the request applies still matches.
	var shouter := Node.new()
	pawn.ai.add_modifier(charge, shouter)
	pawn.ai.apply_requests()
	pawn.ai.remove_modifiers(shouter)
	shouter.free()
	pawn.ai.apply_requests()
	_check(behaviours.get_modifiers().is_empty(), "a source freed after asking still removes its own")
	# On a client the AI doesn't run, so requests are ignored.
	var real_entity: NetworkEntity = pawn._entity
	var client_entity := NetworkEntity.new()
	client_entity.role = NetworkEntity.Role.REMOTE_FOLLOWING
	pawn._entity = client_entity
	print("  (a warning about a request on a client is expected next, once)")
	pawn.ai.add_modifier(charge, &"client")
	pawn.ai.add_modifier(charge, &"client again")
	_check(pawn.ai.waiting_requests() == 0, "on a client: ignored, with one warning")
	pawn._entity = real_entity
	client_entity.free()
	pawn.free()


## Claude 2026-12-08 (AI batcher round 1, docs/pawn/AI_BATCHER_PROPOSAL.md 2.6): a request one pawn's AI makes of another during its AI
## step applies at the start of the next tick's AI step, whichever pawn runs first: inbox requests, decisions asked for, hits and swings
## noted, behaviour grants. The pawn asked is woken for the next tick, not this one. Its own step's requests of itself still apply now.
func _test_requests_between_pawns() -> void:
	var asker := _make_pawn([_state("Combat", 20)])
	var asked := _make_pawn([_state("Combat", 20)])
	await _ticks(2)
	var tick: int = TickDriver.tick
	asked.ai.clear_decision()
	asked.ai.apply_requests(tick)
	asked.due_tick = tick + 50 # asleep
	var morale := AIInputs.slot_of(&"test_between_morale")
	AIManager.stepping = asker.ai # as if inside the asker's AI step
	asked.ai.set_input(&"test_between_morale", 0.5)
	asked.ai.request_decision(30, false)
	asked.ai.note_incoming_attack(asker, tick, tick + 10)
	asked.ai.behaviour_manager.revoke_set(&"nobody")
	asker.ai.request_decision(5, false) # the asker's own, during its own step: now
	AIManager.stepping = null
	_check(asker.ai.has_decision_waiting(), "a pawn's request of itself in its own step applies at once")
	_check(not asked.ai.has_decision_waiting() and asked.ai.incoming_attacker == null and asked.ai.waiting_requests() == 3,
			"another pawn's requests wait in the inbox, the decision and the swing noted too")
	_check(asked.due_tick == tick + 1, "the pawn asked is woken for the next tick, not this one (due %d at tick %d)" % [asked.due_tick, tick])
	asked.ai.apply_requests(tick)
	asked.ai.behaviour_manager.apply_pending(tick)
	_check(not asked.ai.has_decision_waiting() and asked.ai.waiting_requests() == 3, "a step later in the same tick still doesn't apply them")
	asked.ai.apply_requests(tick + 1)
	asked.ai.behaviour_manager.apply_pending(tick + 1)
	_check(asked.ai.waiting_requests() == 0 and asked.ai.has_decision_waiting() and asked.ai.waiting_event_priority() == 30
			and asked.ai.incoming_attacker == asker and is_equal_approx(asked.ai.inputs.value(morale), 0.5),
			"the next tick's step applies them, in the order asked")
	# Asked from outside any AI step (a hit in simulate, game code): applied at the pawn's next step, as before.
	asked.ai.clear_decision()
	asked.ai.request_decision()
	_check(asked.ai.has_decision_waiting(), "outside an AI step a decision is asked for at once")
	asker.free()
	asked.free()


func _test_odd_cases() -> void:
	var lonely := AIStateManager.new()
	print("  (a warning about a parent that isn't a Pawn is expected next)")
	add_child(lonely)
	lonely.update_state(0)
	_check(lonely.get_current_state() == null, "its parent isn't a Pawn: it never picks a state")
	lonely.free()
	# No state fits, and no Idle: it stays where it was.
	var only := _state("Only", 1)
	var pawn := _make_pawn([only], false)
	only.level = 1
	pawn.ai.state_manager.update_state(0)
	only.level = 0
	print("  (a warning about no state fitting is expected next)")
	pawn.ai.state_manager.update_state(1)
	_check(pawn.ai.state_manager.get_current_state() == only, "no state fits: it keeps the current one")
	pawn.free()
	var automatic := SwitchState.new() # no name set
	var holder := AIStateManager.new()
	holder.name = "AIStateManager"
	holder.add_child(automatic) # GDScript note: a node added with no name gets an automatic one, like "@Node@123"
	var other: Pawn = load(PAWN_SCENE).instantiate()
	AITestPawns.ai_of(other).add_child(holder)
	print("  (a warning about an automatic name is expected next)")
	add_child(other)
	_check(holder.get_states().size() == 1, "a state with an automatic name still works, with a warning")
	other.free()


# --- Helpers ---


# Claude 2026-12-06 (simulation round 4): the state check and the selectors in C++ (AIDecider.pick_state, reading the fact tables)
# against GDScript's (AIStateManager and AIInputs), over memory rows, a target and blackboard values that change each round: the same
# state picked and the same value for every selector, a state that isn't data asked of GDScript on the way.
func _test_cpp_twin() -> void:
	if not ClassDB.class_exists(&"AIDecider"):
		print("  (no C++ library: the C++ state check isn't compared)")
		return
	var at_least := AICompareCondition.Comparison.AT_LEAST
	var combat := AIConditionState.new()
	combat.name = "TwinCombat"
	combat.priority = 20
	combat.conditions = [AIAnyCondition.make([
		AIAllCondition.make([AICompareCondition.make(&"target/certainty", at_least, 1.0),
			AICompareCondition.make(&"target/last_seen", AICompareCondition.Comparison.AT_MOST, 120.0)]),
		AIAllCondition.make([AICompareCondition.make(&"self/morale", AICompareCondition.Comparison.MORE_THAN, 0.5),
			AICompareCondition.make(&"nearest/distance", AICompareCondition.Comparison.LESS_THAN, 20.0)])])]
	var chancy := AIConditionState.new()
	chancy.name = "TwinChance"
	chancy.priority = 15
	chancy.conditions = [AIChanceCondition.make(0.4, 7), AICompareCondition.make(&"count/awareness", at_least, 2.0)]
	var alert := AIConditionState.new()
	alert.name = "TwinAlert"
	alert.priority = 10
	alert.conditions = [AICompareCondition.make(&"max/awareness", at_least, 0.3)]
	var asked_state := _state("TwinSwitch", 30) # not data: C++ asks it
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	var behaviours := AIBehaviourManager.new() # a behaviour, so the pawn decides in C++
	behaviours.name = "AIBehaviourManager"
	var wander := AIWanderBehaviour.new()
	wander.name = "Wander"
	behaviours.add_child(wander)
	AITestPawns.ai_of(pawn).add_child(behaviours)
	pawn = _make_pawn([alert, combat, chancy, asked_state], true, pawn)
	var others: Array[Pawn] = []
	for i in 4:
		var other: Pawn = load(PAWN_SCENE).instantiate()
		other.name = "TwinOther%d" % i
		add_child(other)
		other.global_position = Vector3(6.0 * i - 9.0, 0.1, 12.0)
		others.append(other)
	await _ticks(2)
	var context := pawn.ai
	var bridge: AIDeciderBridge = context.behaviour_manager.placed_decider() if context.behaviour_manager else null
	_check(bridge != null and bridge.has_states(), "the pawn decides in C++, which checks its states too")
	if bridge == null:
		pawn.queue_free()
		for other in others:
			other.queue_free()
		return
	var table: Object = context.memory.table
	var blackboard: Object = context.blackboard
	var morale: int = blackboard.ensure_column(&"morale", AIFactColumn.Type.NUMBER)
	var selectors: Array[StringName] = [&"target/distance", &"target/last_seen", &"target/certainty", &"target/hostility",
		&"target/disposition", &"target/attacked_me_at", &"max/awareness", &"min/last_seen", &"max/certainty", &"count/awareness",
		&"count/last_seen", &"count/distance", &"nearest/distance", &"nearest/certainty", &"self/morale", &"self/missing",
		&"target/missing", &"min/distance"]
	var slots := PackedInt32Array()
	for selector in selectors:
		slots.append(AIInputs.slot_of(selector))
	var random := RandomNumberGenerator.new()
	random.seed = 20261206
	var start: int = TickDriver.tick + 1000
	var differ := 0
	var value_differ := 0
	var picked := {}
	for step in 300:
		var tick := start + step
		# Rows come and go; each a random awareness, certainty, place and sighting.
		for other in others:
			var number := EntityNumber.of(other)
			var row: int = table.row_of(number)
			if random.randf() < 0.15:
				if row >= 0:
					table.remove_row(row)
				continue
			if row < 0:
				row = table.add_row(number, other)
			table.write_number(row, table.column_index(&"awareness"), random.randf(), tick)
			table.write_number(row, table.column_index(&"certainty"), 1.0 if random.randf() < 0.4 else random.randf(), tick)
			table.write_position(row, table.column_index(&"last_known"), Vector3(random.randf_range(-30, 30), 0, random.randf_range(-30, 30)))
			if random.randf() < 0.7:
				table.write_ticks(row, table.column_index(&"last_seen"), tick - random.randi_range(0, 300), tick)
		blackboard.write_number(AIManager.BLACKBOARD_ROW, morale, random.randf(), tick)
		context.current_target = others[random.randi_range(0, others.size() - 1)] if random.randf() < 0.8 else null
		asked_state.level = 1 if random.randf() < 0.1 else 0
		context.current_tick = tick
		context.refresh_shared_inputs()
		context.inputs.begin_decision(tick)
		var gdscript_pick := states_first_fitting(pawn, context)
		var cpp_pick := bridge.pick_state(tick)
		picked[gdscript_pick] = true
		if cpp_pick != gdscript_pick:
			differ += 1
		var cpp_values := bridge.last_inputs()
		for slot in slots:
			if context.inputs.value(slot) != (cpp_values[slot] if slot < cpp_values.size() else 0.0):
				value_differ += 1
	_check(differ == 0 and picked.size() >= 4, "C++ picks the state GDScript picks: %d of 300 differ, %d states picked" % [differ, picked.size()])
	_check(value_differ == 0, "and works out every selector as GDScript does: %d values differ" % value_differ)
	pawn.queue_free()
	for other in others:
		other.queue_free()
	await _ticks(1)


func states_first_fitting(pawn: Pawn, context: AIManager) -> int:
	return pawn.ai.state_manager._first_fitting(context)


func _state(state_name: String, priority: int, needed := 1) -> SwitchState:
	var state := SwitchState.new()
	state.name = state_name
	state.priority = priority
	state.needed = needed
	return state


## A pawn whose state manager holds these states, plus Idle unless with_idle is false. Decides every tick.
func _make_pawn(states: Array, with_idle := true, made: Pawn = null) -> Pawn:
	var pawn: Pawn = made if made else load(PAWN_SCENE).instantiate()
	var manager := AIStateManager.new()
	manager.name = "AIStateManager"
	for state in states:
		manager.add_child(state)
	if with_idle:
		var idle := AIIdleState.new()
		idle.name = "Idle"
		manager.add_child(idle)
	AITestPawns.ai_of(pawn).add_child(manager)
	add_child(pawn)
	pawn.ai.decision_interval_ticks = 1
	return pawn


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
