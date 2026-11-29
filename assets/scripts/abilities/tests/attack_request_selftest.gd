## Written by Claude (claude-opus-5-5), 2026-11-09: headless self-test for presses as requests: when several abilities answer one
## action, the highest priority that can start wins (it was the lowest), priority_jitter varies the choice from tick to tick but never
## within one tick, and the faction arena's attacks: the attack request gives the normal swing, then a follow-up while that cools
## down, and the special request gives the heavy attack. Claude 2026-11-10: the follow-up is now a combo made of boosts (_test_combo).
## Claude 2026-11-16 (pawn spec 8.20): and now a combo counted by position, light and heavy mixed (_test_combo).
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/abilities/tests/attack_request_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const PLAYER_SCENE := "res://assets/scenes/samples/faction_player.tscn"
const ABILITY_PART := "res://assets/scenes/pawn/parts/AbilityManager.tscn"
const NO_AI: Array[StringName] = [&"AISensingManager", &"AIMemory", &"AITargetSelector", &"AIStateManager", &"AIBehaviourManager"]


## A test-only action: runs for a tenth of a second on ability_1, and counts its starts.
class Marker extends AbilityBase:
	var starts := 0
	func _init() -> void:
		super()
		kind = Kind.ACTION
		self.trigger_action = &"ability_1"
		self.duration_ticks = 6
	func start() -> void:
		starts += 1


func _ready() -> void:
	print("--- Attack request self-test ---")
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE # these checks count ticks at 60
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	await _test_higher_priority_wins()
	await _test_jitter()
	await _test_combo() # Claude 2026-11-10: was _test_follow_up
	await _test_special()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_higher_priority_wins() -> void:
	var pawn := _pawn_with_markers([1, 5, 3], [0.0, 0.0, 0.0])
	var markers := _markers(pawn)
	await _ticks(5)
	_ai(pawn).press(&"ability_1")
	await _ticks(2)
	_check(markers[1].starts == 1 and markers[0].starts == 0 and markers[2].starts == 0, "three abilities on one action: the press starts the one with the highest priority (5)")
	await _ticks(10)
	markers[1].make_definition_unique() # Claude 2026-11-21: writing a setting while playing needs its own copy
	markers[1].cooldown_ticks = 600 # the winner can't start for a while
	markers[1].ready_at = TickDriver.tick + 600
	_ai(pawn).press(&"ability_1")
	await _ticks(2)
	_check(markers[2].starts == 1 and markers[0].starts == 0, "while it can't start, the next highest (3) does")
	pawn.free()


func _test_jitter() -> void:
	# Priorities 0 and 0.4 apart, with jitter of 1 each: either can win on a given press.
	var pawn := _pawn_with_markers([0, 0], [1.0, 1.0])
	var markers := _markers(pawn)
	markers[1].priority = 0
	await _ticks(5)
	for i in 40:
		_ai(pawn).press(&"ability_1")
		await _ticks(9) # each run lasts 6 ticks
	_check(markers[0].starts > 5 and markers[1].starts > 5 and markers[0].starts + markers[1].starts == 40, "with jitter, either can win a press (%d and %d of 40)" % [markers[0].starts, markers[1].starts])
	var first: float = pawn.ability_manager._priority_now(markers[0])
	var again: float = pawn.ability_manager._priority_now(markers[0])
	_check(first == again and first != 0.0, "within one tick, an ability's jittered priority is always the same, so a rollback replay picks the same one (%.3f)" % first)
	var plain := _pawn_with_markers([2], [0.0])
	await _ticks(1)
	_check(plain.ability_manager._priority_now(_markers(plain)[0]) == 2.0, "with no jitter (the default), it's exactly its priority")
	pawn.free()
	plain.free()


## Claude 2026-11-16 (pawn spec 8.20, the owner's design): replaces the combo of boosts. Light and heavy attacks share one combo.
## Claude 2026-11-30 (the owner's design, on the status system): no counter. A hit applies a timed effect to its own pawn that grants a
## window tag (status.combo.1 after a first hit), a follow-up requires it, and starting uses it up. Light and heavy still mix.
func _test_combo() -> void:
	var pawn: Pawn = load(PLAYER_SCENE).instantiate()
	pawn.skip_default_parts = NO_AI
	add_child(pawn)
	var manager := pawn.ability_manager
	var swing: MeleeAttackAbility = manager.get_node("MeleeAttack")
	var second: MeleeAttackAbility = manager.get_node("SecondSwing")
	var finisher: MeleeAttackAbility = manager.get_node("FinisherSwing")
	var heavy: MeleeAttackAbility = manager.get_node("HeavyAttack")
	var smash: MeleeAttackAbility = manager.get_node("HeavySmash")
	var ai := _ai(pawn)
	await _ticks(5)
	_check(_opens(swing) == Tags.STATUS.COMBO_1 and _opens(heavy) == Tags.STATUS.COMBO_1 and _opens(second) == Tags.STATUS.COMBO_2
			and _opens(smash) == Tags.STATUS.COMBO_2 and _opens(finisher) == &"", "the openers' hits open window 1, the second swing's and the smash's window 2, the finisher's none")
	_check(_needs(swing).is_empty() and _needs(second) == [Tags.STATUS.COMBO_1] and _needs(finisher) == [Tags.STATUS.COMBO_2]
			and _needs(smash) == [Tags.STATUS.COMBO_1, Tags.STATUS.COMBO_2], "the follow-ups require a window: second 1, finisher 2, smash 1 or 2")
	_check(second.priority > swing.priority and finisher.priority > swing.priority and smash.priority > heavy.priority, "and follow-ups outrank the opener on their key")

	# Swing, second, finisher.
	ai.press(&"primary")
	await _ticks(2)
	_check(swing.is_running_timed() and _window(pawn) == 0, "the attack request starts the swing, with no window open")
	await _until(func() -> bool: return swing.swing_phase().phase == "recovery", 60)
	_check(_window(pawn) == 1, "its hit opens window 1: an effect on its own pawn")
	_check(pawn.status_manager.has_effect(swing.settings.combo_effect), "(the status manager holds it)")
	await _until(func() -> bool: return not swing.is_running_timed(), 60)
	ai.press(&"primary")
	await _ticks(2)
	_check(second.is_running_timed() and _window(pawn) == 0, "pressed again in the window: the second swing, which used the window up")
	await _until(func() -> bool: return not second.is_running_timed(), 60)
	_check(_window(pawn) == 2, "its hit opens window 2")
	ai.press(&"primary")
	await _ticks(2)
	_check(finisher.is_running_timed() and _window(pawn) == 0, "and again: the finisher")
	await _until(func() -> bool: return not finisher.is_running_timed(), 60)

	# Light then heavy: swing, smash, finisher.
	await _until(func() -> bool: return _window(pawn) == 0 and swing.cooldown_ticks_left() == 0, 120)
	ai.press(&"primary")
	await _ticks(2)
	_check(swing.is_running_timed(), "with no window open, an attack starts a new combo")
	await _until(func() -> bool: return not swing.is_running_timed(), 60)
	ai.press(&"secondary")
	await _ticks(2)
	_check(smash.is_running_timed(), "mixing: the heavy key in window 1 gives the smash")
	await _until(func() -> bool: return not smash.is_running_timed(), 80)
	ai.press(&"primary")
	await _ticks(2)
	_check(finisher.is_running_timed(), "and the light key in the smash's window 2 gives the finisher")
	await _until(func() -> bool: return not finisher.is_running_timed(), 60)

	# Heavy opener: heavy, second, smash.
	await _until(func() -> bool: return _window(pawn) == 0 and heavy.cooldown_ticks_left() == 0, 150)
	ai.press(&"secondary")
	await _ticks(2)
	_check(heavy.is_running_timed(), "a heavy attack opens a combo too")
	await _until(func() -> bool: return not heavy.is_running_timed(), 80)
	ai.press(&"primary")
	await _ticks(2)
	_check(second.is_running_timed(), "the light key after it: the second swing")
	await _until(func() -> bool: return not second.is_running_timed(), 60)
	ai.press(&"secondary")
	await _ticks(2)
	_check(smash.is_running_timed(), "and the heavy key in window 2: the smash")
	await _until(func() -> bool: return not smash.is_running_timed(), 80)

	# Outside a window, a follow-up can't start.
	await _until(func() -> bool: return _window(pawn) == 0, 60)
	swing.ready_at = TickDriver.tick + 600 # the opener can't start either
	ai.press(&"primary")
	await _ticks(2)
	_check(not swing.is_running_timed() and not second.is_running_timed() and not finisher.is_running_timed(), "outside a window, with the opener cooling down, the attack request starts nothing")
	swing.ready_at = 0

	# Cancelled in its windup: no window.
	ai.press(&"primary")
	await _ticks(2)
	manager.cancel(&"primary")
	_check(not swing.is_running_timed() and _window(pawn) == 0, "a swing cancelled in its windup opens no window")
	swing.ready_at = 0

	# Mashing: a press near the end of the swing can't cancel it (10 against 15), so it waits in the buffer, and the second swing starts
	# as soon as the swing ends, in its window.
	ai.press(&"primary")
	await _ticks(2)
	var recovery: AbilityStep = swing.get_node("Recovery")
	await _until(func() -> bool: return recovery.running and recovery.step_ticks >= recovery.length() - 4, 60)
	ai.press(&"primary")
	await _ticks(2)
	_check(swing.is_running_timed() and not second.is_running_timed(), "a press during the swing doesn't cut it short")
	await _until(func() -> bool: return not swing.is_running_timed(), 60)
	await _ticks(1)
	_check(second.is_running_timed(), "it waits, and the second swing starts when the swing ends")
	pawn.free()


func _test_special() -> void:
	var pawn: Pawn = load(PLAYER_SCENE).instantiate()
	pawn.skip_default_parts = NO_AI
	add_child(pawn)
	var heavy: MeleeAttackAbility = pawn.ability_manager.get_node("HeavyAttack")
	var smash: MeleeAttackAbility = pawn.ability_manager.get_node("HeavySmash")
	await _ticks(5)
	_ai(pawn).press(&"secondary")
	await _ticks(2)
	# Claude 2026-11-16 (pawn spec 8.20, the owner's numbers): a longer windup and reach than before (22 ticks, 2.7 m; were 18, 2.4).
	var recovery: AbilityStep = heavy.get_node("Recovery")
	_check(heavy.is_running_timed() and heavy.windup_length() == 22 and heavy.hit_length() == 5 and recovery.length() == 18 and is_equal_approx(heavy.attack_range, 2.7),
			"the special request starts the heavy attack: 22, 5 and 18 ticks, 2.7 m reach")
	await _until(func() -> bool: return not heavy.is_running_timed(), 80)
	_check(heavy.cooldown_ticks_left() > 100 and heavy.cooldown_ticks_left() <= 114, "then its cooldown, 1.9 s (%d ticks left)" % heavy.cooldown_ticks_left())
	_check(smash.attack_range > heavy.attack_range and smash.hit_offset_at(0.0, pawn.yaw).y > smash.hit_offset_at(1.0, pawn.yaw).y + 1.5,
			"the smash reaches further (%.1f m) and comes down from high to low" % smash.attack_range)
	pawn.free()


func _pawn_with_markers(priorities: Array, jitters: Array) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.skip_default_parts = NO_AI
	var manager: Node = load(ABILITY_PART).instantiate()
	for i in priorities.size():
		var marker := Marker.new()
		marker.name = "Marker%d" % i
		marker.priority = priorities[i]
		marker.priority_jitter = jitters[i]
		manager.add_child(marker)
	pawn.add_child(manager)
	add_child(pawn)
	return pawn


func _markers(pawn: Pawn) -> Array:
	var out := []
	for child in pawn.ability_manager.get_children():
		if child is Marker:
			out.append(child)
	return out


func _ai(pawn: Pawn) -> AIController:
	return pawn.controller_manager.ai_controller as AIController


func _until(condition: Callable, max_ticks: int) -> void:
	for i in max_ticks:
		if condition.call():
			return
		await get_tree().physics_frame


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# The combo window open on the pawn: 3, 2, 1, or 0 for none.
func _window(pawn: Pawn) -> int:
	for n: int in [3, 2, 1]:
		if pawn.owned_tags.has(StringName("status.combo.%d" % n)):
			return n
	return 0


# The window tag an attack's hit opens, or &"" for none.
func _opens(ability: MeleeAttackAbility) -> StringName:
	var effect: Effect = ability.settings.combo_effect
	return effect.granted_tags[0] if effect and not effect.granted_tags.is_empty() else &""


# The windows a follow-up may start in.
func _needs(ability: MeleeAttackAbility) -> Array[StringName]:
	var query: TagQuery = ability.settings.start_requirements
	return query.any_of if query else ([] as Array[StringName])
