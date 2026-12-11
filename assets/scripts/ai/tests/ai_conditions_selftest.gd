## Written by Claude (claude-opus-5-5), 2026-11-17: headless self-test for AI conditions as data (scaling spec 6.2, step 5b): the
## pawn's inputs (AIInputs), the condition kinds (AICompareCondition, AIChanceCondition, AIAnyCondition), score curves (AIScoreCurve),
## a behaviour's score with curves, has_own_code(), and the C++ decider (AIDecider's "conditions" scorer) judging the same
## conditions and curves the same way: live shadow mode over made-up brains fed random inputs, which must agree on every decision.
## Claude 2026-11-18 (step 5c): and C++ driving (the main path) plays the same game as GDScript driving, persistence, a per-pawn
## persistence mask, jitter changes and behaviours finishing included; and where pawns decide (setting, override, special minds).
## Claude 2026-11-25 (pawn spec 16.10 step 6a): persistence is gone; the same game now has behaviours' own start and end modifiers, and
## modifiers changing jitter, interrupt thresholds, cooldowns and minimum runs, which C++ gets as numbers.
## Claude 2026-11-26 (pawn spec 16.10 step 6d): where pawns decide is settled at their next decision, with diagnostics' switch (F10)
## instead of the game mode's override, and each pawn has its own decider sharing brains; special minds are gone: a mixed brain (a
## behaviour with code of its own beside a data one, and one with a condition C++ doesn't read) decides in C++ from GDScript's answers.
## Claude 2026-11-18 (a review's finding): a group point that moves, or is freed, between the lookup's 2-second looks gives C++ and
## GDScript the same answer.
## Claude 2026-11-27 (AI scoring proposal): score curves are gone; the made-up brains' scores follow modifier curves over inputs and
## time instead (the same scores as before for Ant and Cat), which both deciders must work out alike; a baked curve's strengths.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_conditions_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NEVER := 100000000
const TICKS := 500
const Comparison := AICompareCondition.Comparison


## A behaviour with code of its own, which the C++ decider can't read.
class OwnCodeBehaviour extends AIBehaviourBase:
	var open := true

	func is_available(_context: AIManager) -> bool:
		return open

	func score(_context: AIManager) -> float:
		return settings.base_score # code of its own, so C++ can't read it


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- AI conditions self-test ---")
	_test_inputs()
	_test_compare()
	_test_chance()
	_test_any_and_curves()
	_test_own_code()
	await _test_cpp_agrees()
	_test_moving_group_point()
	_finish()


func _test_inputs() -> void:
	var slot := AIInputs.slot_of(&"test_morale")
	_check_equal(AIInputs.slot_of(&"test_morale"), slot, "a name keeps its slot")
	_check(AIInputs.slot_of(AIInputs.TARGET_DISTANCE) != slot, "different names get different slots")
	_check(AIInputs.is_worked_out(AIInputs.slot_of(AIInputs.TARGET_DISTANCE)) and not AIInputs.is_worked_out(slot),
			"built-in inputs are worked out at decisions; other names are kept")
	_check(AIInputs.is_worked_out(AIInputs.slot_of(&"group_distance/test_group")) and AIInputs.is_worked_out(AIInputs.slot_of(&"action_ready/test")),
			"the group_distance/ and action_ready/ names are worked out too")
	_check(AIInputs.is_ticks(AIInputs.slot_of(AIInputs.TICKS_SINCE_UNKNOWN_HIT)) and not AIInputs.is_ticks(slot),
			"names starting ticks_ are times in ticks")
	var inputs := AIInputs.new()
	_check_equal(inputs.value_of(&"test_never_written"), 0.0, "an input never written reads 0")
	inputs.set_input(&"test_morale", 0.4)
	_check_equal(inputs.value_of(&"test_morale"), 0.4, "set_input writes a kept input")
	# Claude 2026-12-06: a state update that changed nothing lets the decision on the same tick keep the worked-out inputs, once.
	inputs.begin_decision(10)
	var decision: int = inputs._decision
	inputs.keep_for_decision(10)
	inputs.begin_decision(10)
	_check_equal(inputs._decision, decision, "a decision after keep_for_decision on its tick keeps the worked-out inputs")
	inputs.begin_decision(10)
	_check_equal(inputs._decision, decision + 1, "the keep is used up by one decision")
	inputs.keep_for_decision(10)
	inputs.begin_decision(11)
	_check_equal(inputs._decision, decision + 2, "a keep from another tick doesn't count")


func _test_compare() -> void:
	var inputs := AIInputs.new()
	inputs.set_input(&"test_a", 2.0)
	inputs.set_input(&"test_b", 0.5)
	var expected := {Comparison.AT_MOST: true, Comparison.LESS_THAN: false, Comparison.AT_LEAST: true, Comparison.MORE_THAN: false,
		Comparison.EQUAL: true, Comparison.NOT_EQUAL: false}
	var all_right := true
	for how: int in expected:
		if AICompareCondition.make(&"test_a", how, 2.0).passes(inputs, null, 0) != expected[how]:
			all_right = false
	_check(all_right, "each comparison: 2 against 2")
	_check(AICompareCondition.make(&"test_a", Comparison.AT_MOST, 1.5, &"test_b").passes(inputs, null, 0)
			and not AICompareCondition.make(&"test_a", Comparison.AT_MOST, 1.4, &"test_b").passes(inputs, null, 0),
			"against another input plus a number: 2 <= 0.5 + 1.5, but not 0.5 + 1.4")
	# A time in ticks: 120 written for 60 ticks a second is 60 at 30.
	inputs.set_input(&"ticks_test_wait", 100.0)
	var wait := AICompareCondition.make(&"ticks_test_wait", Comparison.AT_MOST, 120.0)
	var at_60 := wait.passes(inputs, null, 0)
	TickDriver.tick_rate = 30
	var at_30 := wait.passes(inputs, null, 0)
	var described_at_30: float = wait.describe()["value"]
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	_check(at_60 and not at_30 and described_at_30 == 60.0, "a ticks_ input's value is converted to the match's rate (100 <= 120 at 60, not <= 60 at 30)")


func _test_chance() -> void:
	var context := AIManager.new()
	context.random_seed = 99
	var inputs := context.inputs
	var always := AIChanceCondition.make(1.0, 1)
	var never := AIChanceCondition.make(0.0, 1)
	var half := AIChanceCondition.make(0.5, 1)
	var passed := 0
	var always_right := true
	for t in 1000:
		context.current_tick = t
		always_right = always_right and always.passes(inputs, context, 0) and not never.passes(inputs, context, 0)
		passed += 1 if half.passes(inputs, context, 0) else 0
	_check(always_right, "chance 1 always passes, chance 0 never does")
	_check(passed > 420 and passed < 580, "chance 0.5 passes about half the time (%d of 1000)" % passed)
	# Once per input: the roll stays the same while the input does.
	var per_swing := AIChanceCondition.make(0.5, 7, &"test_swing_tick")
	inputs.set_input(&"test_swing_tick", 77.0)
	var first := per_swing.passes(inputs, context, 5)
	var same := true
	for t in 50:
		context.current_tick = 2000 + t
		same = same and per_swing.passes(inputs, context, 5) == first
	_check(same, "with once_per_input, the roll is the same at every decision while the input stays the same")
	_check_equal(per_swing.passes(inputs, context, 5), context.random_unit_at(77, 7 ^ 5) < 0.5,
			"the roll is random_unit_at(the input, salt ^ the behaviour's number)")
	var mixed := AIChanceCondition.make(0.5, 7, &"test_swing_tick", &"test_attacker")
	var differs := false
	for attacker in 40:
		inputs.set_input(&"test_attacker", float(attacker))
		differs = differs or mixed.passes(inputs, context, 5) != first
	_check(differs, "salt_input changes the roll")
	context.free()


func _test_any_and_curves() -> void:
	var inputs := AIInputs.new()
	inputs.set_input(&"test_c", 5.0)
	var yes := AICompareCondition.make(&"test_c", Comparison.EQUAL, 5.0)
	var no := AICompareCondition.make(&"test_c", Comparison.EQUAL, 6.0)
	var none: Array[AICondition] = []
	var no_yes: Array[AICondition] = [no, yes]
	var no_no: Array[AICondition] = [no, no]
	_check(not AIAnyCondition.make(none).passes(inputs, null, 0), "any of nothing never passes")
	_check(AIAnyCondition.make(no_yes).passes(inputs, null, 0) and not AIAnyCondition.make(no_no).passes(inputs, null, 0),
			"any passes when one of its conditions does")
	# Claude 2026-11-27: a modifier's curve, baked into strengths over its domain, read as a straight line between them.
	var curve := Curve.new()
	curve.min_domain = 0.0
	curve.max_domain = 10.0
	curve.min_value = -1.0
	curve.max_value = 1.0
	curve.add_point(Vector2(0.0, -1.0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	curve.add_point(Vector2(10.0, 1.0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	var modifier := AIBehaviourModifier.new()
	modifier.curve = curve
	var table := modifier.strength_table()
	_check(table.size() == AIBehaviourModifier.CURVE_POINTS and table[0] == -1.0 and table[table.size() - 1] == 1.0,
			"a curve is baked into %d strengths over its domain, -1 to 1 here" % AIBehaviourModifier.CURVE_POINTS)
	_check_near(AIBehaviourModifier.strength_in(table, 0.0, 10.0, 7.5), 0.5, 0.000001, "read between the points: 0.5 at 7.5")
	_check(AIBehaviourModifier.strength_in(table, 0.0, 10.0, -4.0) == -1.0 and AIBehaviourModifier.strength_in(table, 0.0, 10.0, 99.0) == 1.0,
			"beyond the domain, the end values hold")
	curve.set_point_value(1, 5.0)
	_check(modifier.strength_table()[table.size() - 1] <= 1.0, "strengths stay within -1 to 1")


func _test_own_code() -> void:
	var own := OwnCodeBehaviour.new()
	var plain := AIBehaviourBase.new()
	var attack := AIAttackBehaviour.new()
	var parry := AIParryBehaviour.new()
	var wander := AIWanderBehaviour.new()
	var keep_distance := AIKeepDistanceBehaviour.new()
	_check(own.has_own_code() and not plain.has_own_code() and not attack.has_own_code() and not parry.has_own_code()
			and not wander.has_own_code() and not keep_distance.has_own_code(), "has_own_code: true only for a behaviour overriding is_available or score; no built-in one does")
	for behaviour: Node in [own, plain, attack, parry, wander, keep_distance]:
		behaviour.free()


# Made-up brains judged by conditions and curves, fed random kept inputs. First decided by GDScript with shadow mode on: C++ must
# agree on every decision. Then the same game with C++ driving must make the same changes of behaviour.
func _test_cpp_agrees() -> void:
	if not _cpp_can_decide():
		print("  skip C++ judging conditions the same as GDScript, deciding by default and the mixed brain (memory is in GDScript until step 8j)")
		return
	if not ClassDB.class_exists(&"AIDecider"):
		_check(false, "the navcore library has AIDecider (rebuild native/ with the editor closed)")
		return
	AIDecisionChecks.set_all_in_gdscript(false)
	AIDecisionChecks.set_check_against_gdscript(true)
	AIDecisionChecks.reset_counts()
	var shadow_game := _play_conditions()
	var counts := AIDecisionChecks.get_counts()
	print("  conditions, live shadow: %s, chosen %s" % [str(counts), str(shadow_game["chosen"].keys())])
	_check(counts["checked"] == TICKS * 3 and counts["agreed"] == counts["checked"],
			"C++ judges conditions and curves the same as GDScript: %d of %d decisions agree" % [counts["agreed"], counts["checked"]])
	_check_equal(counts["stale_facts"], 0, "no written-through fact was out of date at any decision")
	_check(shadow_game["chosen"].size() >= 5, "and the made-up brains chose most of their behaviours (%d of 6)" % shadow_game["chosen"].size())
	# The same game with C++ driving.
	AIDecisionChecks.set_check_against_gdscript(false)
	AIDecisionChecks.reset_counts()
	var cpp_game := _play_conditions()
	counts = AIDecisionChecks.get_counts()
	_check(counts["cpp"] == TICKS * 3, "C++ makes every decision when it drives (%d)" % counts["cpp"])
	_check(cpp_game["changes"] == shadow_game["changes"] and not shadow_game["changes"].is_empty(),
			"C++ driving plays the same game as GDScript driving: %d changes of behaviour, the same in order" % shadow_game["changes"].size())
	# Where pawns decide, settled at the next decision.
	var pawn := _make_pawn(_made_up_behaviours())
	_decide(pawn, 1)
	var manager := pawn.ai.behaviour_manager
	_check(manager.cpp_decider != null, "a pawn decides in C++ by default")
	manager.decides_in = AIBehaviourManager.DecidesIn.GDSCRIPT
	_decide(pawn, 2)
	_check(manager.cpp_decider == null, "its own setting moves it to GDScript")
	manager.decides_in = AIBehaviourManager.DecidesIn.CPP
	AIDecisionChecks.set_all_in_gdscript(true)
	_decide(pawn, 3)
	_check(manager.cpp_decider == null, "diagnostics' switch (F10) moves every pawn to GDScript")
	AIDecisionChecks.set_all_in_gdscript(false)
	_decide(pawn, 4)
	_check(manager.cpp_decider != null, "...and back")
	var first := manager.cpp_decider
	_decide(pawn, 5)
	_check(manager.cpp_decider == first, "and it keeps its decider while nothing changes")
	var brains_before: int = first.decider.get_brain_count()
	var twin := _make_pawn(_made_up_behaviours())
	_decide(twin, 6)
	_check(twin.ai.behaviour_manager.cpp_decider.decider != first.decider and first.decider.get_brain_count() == brains_before,
			"each pawn has a decider of its own, and one built the same way shares the brain already compiled")
	twin.free()
	pawn.free()
	_test_mixed_brain()


# Claude 2026-11-26 (pawn spec 16.10 step 6d): a behaviour with code of its own beside one judged by data. The pawn decides in C++, and
# GDScript answers for that behaviour only; shadow mode must agree at every decision, and C++ driving must follow its answers.
func _test_mixed_brain() -> void:
	var own := OwnCodeBehaviour.new()
	own.name = "OwnCode"
	own.base_score = 0.6
	var plain := _behaviour("Plain", 0.3)
	var mixed := _make_pawn([own, plain])
	_decide(mixed, 1)
	var manager := mixed.ai.behaviour_manager
	_check(manager.cpp_decider != null and own.judged_in_gdscript() and not plain.judged_in_gdscript(),
			"a behaviour with code of its own no longer moves its pawn to GDScript: the pawn decides in C++")
	AIDecisionChecks.set_check_against_gdscript(true)
	AIDecisionChecks.reset_counts()
	var changes := [0]
	manager.behaviour_changed.connect(func(_o: AIBehaviourBase, _n: AIBehaviourBase, _r: String) -> void: changes[0] += 1)
	for t in 30:
		own.open = t % 3 != 0
		_decide(mixed, 8000 + t)
	var counts := AIDecisionChecks.get_counts()
	_check(counts["checked"] == 30 and counts["agreed"] == 30 and counts["gdscript_answers"] >= 30 and changes[0] > 10,
			"shadow mode: C++, with GDScript's answers for that one behaviour, agrees at every decision (%d of %d, %d answers, %d changes)" % [counts["agreed"], counts["checked"], counts["gdscript_answers"], changes[0]])
	AIDecisionChecks.set_check_against_gdscript(false)
	own.open = true
	_decide(mixed, 9000)
	var chose_own := manager.get_running_behaviour() == own
	own.open = false
	_decide(mixed, 9001)
	_check(chose_own and manager.get_running_behaviour() == plain and AIDecisionChecks.get_counts()["cpp"] >= 2,
			"C++ driving follows GDScript's answers: the behaviour while it says available, the other once it says not")
	var odd := _behaviour("OddCondition", 0.5)
	odd.conditions = [UnknownKindCondition.new()]
	var odd_pawn := _make_pawn([odd, _behaviour("Fallback", 0.2)])
	_decide(odd_pawn, 1)
	_check(odd.judged_in_gdscript() and odd_pawn.ai.behaviour_manager.cpp_decider != null and odd_pawn.ai.behaviour_manager.get_running_behaviour() == odd,
			"a condition of a kind C++ doesn't read: GDScript answers for that behaviour, and the pawn still decides in C++")
	odd_pawn.free()
	mixed.free()


## A condition C++ has no kind for: GDScript answers for any behaviour that has one.
class UnknownKindCondition extends AICondition:
	func describe() -> Dictionary:
		return {"kind": "made_up"}


# A pawn whose behaviour needs to be more than 5 m from the nearest node in a group, with the node moving near and far every tick and
# then freed: shadow mode must agree at every decision.
func _test_moving_group_point() -> void:
	if not _cpp_can_decide():
		print("  skip C++ agreeing about a moving group point (memory is in GDScript until step 8j)")
		return
	AIDecisionChecks.set_check_against_gdscript(true)
	AIDecisionChecks.reset_counts()
	var point := Node3D.new()
	add_child(point)
	point.add_to_group(&"test_moving_point")
	var away := _behaviour("Away", 0.6)
	away.conditions = [AICompareCondition.make(&"group_found/test_moving_point", Comparison.EQUAL, 1.0),
		AICompareCondition.make(&"group_distance/test_moving_point", Comparison.MORE_THAN, 5.0)]
	var stay := _behaviour("Stay", 0.3)
	var pawn := _make_pawn([away, stay])
	var changes := [0] # GDScript note: a lambda captures plain locals by value, so the count lives in an array it can change
	pawn.ai.behaviour_manager.behaviour_changed.connect(func(_o: AIBehaviourBase, _n: AIBehaviourBase, _r: String) -> void: changes[0] += 1)
	for t in 60:
		if point:
			point.global_position = pawn.global_position + Vector3(2.0 if t % 2 == 0 else 20.0, 0.0, 0.0)
		if t == 40:
			point.free() # freed between looks
			point = null
		_decide(pawn, 7000 + t)
	var counts := AIDecisionChecks.get_counts()
	_check(counts["checked"] == 60 and counts["agreed"] == 60 and changes[0] > 20,
			"a group point that moves every tick, then is freed: C++ agrees at every decision (%d of %d, %d changes)" % [counts["agreed"], counts["checked"], changes[0]])
	pawn.free()
	AIDecisionChecks.set_check_against_gdscript(false)


# One game of the made-up brains: 3 pawns, TICKS ticks of random inputs, with modifiers coming and going. Returns the
# changes of behaviour in order and which behaviours were chosen.
func _play_conditions() -> Dictionary:
	var pawns: Array[Pawn] = []
	var chosen := {}
	var changes: Array[String] = []
	for n in 3:
		var pawn := _make_pawn(_made_up_behaviours())
		pawn.name = "Conditions%d" % n
		pawn.ai.random_seed = 1000 + n
		pawn.ai.behaviour_manager.default_score_jitter = 0.05 * n
		pawn.ai.behaviour_manager.behaviour_changed.connect(func(_old: AIBehaviourBase, new: AIBehaviourBase, reason: String) -> void:
			changes.append("%d:%s:%s" % [n, String(new.name) if new else "", reason])
			if new:
				chosen[String(new.name)] = true)
		pawns.append(pawn)
	# Modifiers on the numbers C++ gets as numbers: Ant's minimum run, Cat's cooldown and threshold, everyone's jitter.
	var rush := _modifier(AIBehaviourModifier.Number.MIN_RUN_TICKS, 1.0, 9.0, [Tags.AI.STANCE_MELEE])
	var lazy := _modifier(AIBehaviourModifier.Number.COOLDOWN_TICKS, 2.0, 3.0, [Tags.AI.STANCE_RANGED])
	var firm := _modifier(AIBehaviourModifier.Number.INTERRUPT_THRESHOLD, 1.0, 4.0, [Tags.AI.STANCE_RANGED])
	var shaky := _modifier(AIBehaviourModifier.Number.SCORE_JITTER, 1.5, 0.02, [])
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	for t in TICKS:
		var tick := 9000 + t
		for pawn in pawns:
			var inputs := pawn.ai.inputs
			inputs.set_input(&"test_x", rng.randf())
			inputs.set_input(&"test_y", rng.randf())
			inputs.set_input(&"test_key", float(t / 10))
			inputs.set_input(&"ticks_test_since", float(rng.randi_range(0, 60)))
			_decide(pawn, tick)
			var manager := pawn.ai.behaviour_manager
			# Events C++'s copy of the state must follow: modifiers coming and going, a behaviour finishing on its own.
			if t % 37 == 5:
				manager.add_modifier(rush, &"rush")
			elif t % 37 == 25:
				manager.remove_modifiers(&"rush")
			if t % 53 == 11:
				manager.add_modifier(lazy, &"cat")
				manager.add_modifier(firm, &"cat")
			elif t % 53 == 40:
				manager.remove_modifiers(&"cat")
			if t % 71 == 3:
				manager.add_modifier(shaky, &"shaky")
			elif t % 71 == 50:
				manager.remove_modifiers(&"shaky")
			if t % 29 == 17 and manager.get_running_behaviour():
				manager.stop_running("finished")
	for pawn in pawns:
		pawn.free()
	return {"chosen": chosen, "changes": changes}


func _made_up_behaviours() -> Array:
	# Claude 2026-11-27: Ant scores 0.1 to 0.6 with test_y, as its score curve gave, and Cat 0.7 x (1 - test_x), times test_y while it runs;
	# now through modifier curves over the inputs. Elk steps aside after it ends, easing back over 40 ticks; Fox's x1.5 reverses to x0.5 over 30.
	var ant := _behaviour("Ant", 0.1)
	ant.tags = [Tags.AI.STANCE_MELEE]
	ant.modifier_on_start = _modifier(AIBehaviourModifier.Number.SCORE, 1.0, 0.2, [], 30) # Claude 2026-11-25: was persistence
	ant.modifier_always = _curved(_modifier(AIBehaviourModifier.Number.SCORE, 1.0, 0.5, []), "test_y", 0.0, 0.0, 1.0, 1.0)
	ant.conditions = [AICompareCondition.make(&"test_x", Comparison.AT_MOST, 0.5)]
	var bee := _behaviour("Bee", 0.55)
	var either: Array[AICondition] = [AICompareCondition.make(&"test_x", Comparison.MORE_THAN, 0.7), AIChanceCondition.make(0.4, 3)]
	bee.conditions = [AIAnyCondition.make(either)]
	var cat := _behaviour("Cat", 0.7)
	cat.tags = [Tags.AI.STANCE_RANGED]
	cat.modifier_on_end = _modifier(AIBehaviourModifier.Number.SCORE, 1.0, -0.15, [], 20) # Claude 2026-11-25: was persistence
	cat.modifier_always = _curved(_modifier(AIBehaviourModifier.Number.SCORE, 0.0, 0.0, []), "test_x", 0.0, 0.0, 1.0, 1.0) # x (1 - x)
	cat.modifier_on_start = _curved(_modifier(AIBehaviourModifier.Number.SCORE, 0.0, 0.0, []), "test_y", 0.0, 1.0, 1.0, 0.0) # x y
	cat.cooldown_ticks = 9
	cat.conditions = [AICompareCondition.make(&"test_y", Comparison.AT_LEAST, 0.0, &"test_x")] # y >= x
	var dog := _behaviour("Dog", 0.5)
	dog.conditions = [AIChanceCondition.make(0.5, 9, &"test_key", &"test_key")]
	var elk := _behaviour("Elk", 0.3) # no conditions: always there
	elk.modifier_on_end = _curved(_modifier(AIBehaviourModifier.Number.SCORE, 1.0, -0.4, [], 60), "", 0.0, 1.0, 40.0, 0.0)
	var fox := _behaviour("Fox", 0.65)
	fox.conditions = [AICompareCondition.make(&"ticks_test_since", Comparison.AT_MOST, 20.0), AICompareCondition.make(&"test_x", Comparison.NOT_EQUAL, 0.25)]
	fox.modifier_on_start = _curved(_modifier(AIBehaviourModifier.Number.SCORE, 1.5, 0.0, []), "", 0.0, 1.0, 30.0, -1.0)
	return [ant, bee, cat, dog, elk, fox]


# Claude 2026-11-27: gives a modifier a straight-line curve from (x0, y0) to (x1, y1) over an input ("" for the ticks since added).
func _curved(modifier: AIBehaviourModifier, input: String, x0: float, y0: float, x1: float, y1: float) -> AIBehaviourModifier:
	var curve := Curve.new()
	curve.min_domain = x0
	curve.max_domain = x1
	curve.min_value = -1.0
	curve.max_value = 1.0
	curve.add_point(Vector2(x0, y0), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	curve.add_point(Vector2(x1, y1), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	modifier.curve = curve
	modifier.curve_input = input
	return modifier


# Claude 2026-11-25 (pawn spec 16.10 step 6a): a behaviour modifier on one number, for the behaviours with any of these tags (none:
# every behaviour, or only the one giving it to itself), lasting this many ticks (0: until removed).
func _modifier(number: AIBehaviourModifier.Number, multiply: float, add: float, any_of: Array[StringName], duration := 0) -> AIBehaviourModifier:
	var modifier := AIBehaviourModifier.new()
	modifier.number = number
	modifier.multiply = multiply
	modifier.add = add
	modifier.duration_ticks = duration
	if not any_of.is_empty():
		modifier.applies_to = TagQuery.make([], any_of)
	return modifier


# --- Helpers ---


func _fade(mode: FadeProfile.Mode, hold: int, fade: int, half_life := 30) -> FadeProfile:
	var profile := FadeProfile.new()
	profile.mode = mode
	profile.hold_ticks = hold
	profile.fade_ticks = fade
	profile.half_life_ticks = half_life
	return profile


func _behaviour(behaviour_name: String, base_score: float) -> AIBehaviourBase:
	var behaviour := AIBehaviourBase.new()
	behaviour.name = behaviour_name
	behaviour.base_score = base_score
	return behaviour


func _make_pawn(behaviours: Array) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = Vector3(0, 1000, 0)
	var manager := AIBehaviourManager.new()
	manager.name = "AIBehaviourManager"
	for behaviour in behaviours:
		manager.add_child(behaviour)
	AITestPawns.ai_of(pawn).add_child(manager)
	add_child(pawn)
	pawn.ai.decision_interval_ticks = NEVER
	return pawn


func _decide(pawn: Pawn, tick: int) -> void:
	var context := pawn.ai
	context.current_tick = tick
	context.request_decision()
	context.state_manager.update_state(tick)
	context.behaviour_manager.decide(tick)

# Claude 2026-11-29 (step 8d): no pawn decided in C++ while memory was in GDScript, so checks comparing C++ decisions with GDScript's
# were skipped. Step 8j: C++ decides again, asking GDScript for selectors, so they run wherever the library has the decider.
static func _cpp_can_decide() -> bool:
	return ClassDB.class_exists(&"AIDecider")


func _check_cpp(condition: bool, message: String) -> void:
	if _cpp_can_decide():
		_check(condition, message)
	else:
		print("  skip %s (memory is in GDScript until step 8j)" % message)
