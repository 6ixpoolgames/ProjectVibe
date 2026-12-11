## Written by Claude (claude-opus-5-5), 2026-11-07: headless self-test for AbilityManager, AbilityBase, Walk, Sprint and Jump. Checks the
## odd cases at the top of AbilityManager.gd, Sprint's charge, Jump's buffer and coyote time, lockouts, and that ability
## state rolls back.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/abilities/tests/ability_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"


## A timed action that roots the pawn: while it runs, nothing in "ability.movement" can start or steer.
class RootingAttack extends AbilityBase:
	var starts := 0
	var stops := 0

	func _init() -> void:
		super()
		kind = Kind.ACTION
		self.trigger_action = &"primary"
		self.category = &"ability.combat.melee"
		self.duration_ticks = 30
		self.cooldown_ticks = 30
		self.locks_out = [&"ability.movement"]

	func start() -> void:
		starts += 1

	func stop() -> void:
		stops += 1


## An action that can be told not to start, to check what happens to a second ability on the same action.
class SometimesAction extends AbilityBase:
	var allowed := true
	var starts := 0

	func _init() -> void:
		super()
		kind = Kind.ACTION
		self.trigger_action = &"secondary"
		self.buffer_window_ticks = 12

	func can_start() -> bool:
		return allowed

	func start() -> void:
		starts += 1


## Claude 2026-11-09: overrides every_tick(), to check the manager finds overrides in scripts like this one and calls only those.
class EveryTickCounter extends AbilityBase:
	var calls := 0

	func every_tick(_dt: float) -> void:
		calls += 1

	# It always has something to do, so the pawn never sleeps while it's there (pawn spec 15.3).
	func can_sleep() -> bool:
		return false


func _ready() -> void:
	# Claude 2026-11-09 (scaling spec step 6): these checks count exact ticks at the reference rate, 60 a second, so they pin it, even
	# in a run at another rate (-- --tick-rate=30). tick_rate_selftest checks that converted settings last the same time at 30.
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- Ability self-test ---")
	await _test_rollback_registration()
	await _test_sprint()
	await _test_jump_buffer()
	await _test_coyote_time()
	await _test_lockouts()
	await _test_one_press_one_ability()
	await _test_no_stats()
	await _test_rollback_restores_ability_state()
	await _test_gates() # Claude 2026-11-09
	await _test_restart_and_first_tick() # Claude 2026-11-16 (wider audit)
	await _test_active_list() # Claude 2026-12-08 (simulation round 8)
	_test_odd_setups()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_rollback_registration() -> void:
	var pawn := _make_pawn()
	await _ticks(3) # so at least one tick has been recorded
	var listed: Array[String] = (pawn.get_node("TickState") as TickStateComponent).state_properties
	# Claude 2026-11-29 (step 10): as fields of each ability's record in the ability section, one state entry.
	_check(["ends_at", "ready_at", "charge_at_switch", "switched_at"].all(func(field: String) -> bool: return SelfTest.ability_rolls_back(pawn, "Sprint", field)),
		"Sprint's time left, readiness and charge roll back")
	_check(SelfTest.ability_rolls_back(pawn, "Jump", "buffer_until") and SelfTest.ability_rolls_back(pawn, "Jump", "left_ground_at"), "and Jump's waiting press and time off the ground")
	var walk := pawn.ability_manager.get_node("Walk") as AbilityBase
	_check(walk._record_fields.is_empty() and not listed.any(func(entry: String) -> bool: return entry.begins_with("AbilityManager/Walk")),
		"Walk keeps nothing between ticks, so its record is empty")
	print("  (a warning about adding state entries too late is expected next)")
	_check(not (pawn.get_node("TickState") as TickStateComponent).add_state_properties(["late:entry"]), "entries can't be added once ticks are recorded")
	pawn.free()


func _test_sprint() -> void:
	# Claude 2026-11-21, the owner's call: a charge that drains while sprinting and refills at half rate after a delay, in place of a
	# duration and cooldown. Short numbers to keep the test quick: 30 ticks of charge, a 30-tick delay, 15 ticks needed to start.
	var floor_body := _make_floor(400.0)
	var pawn := _make_pawn(Vector3(0, 0.1, 0))
	var sprint: SprintAbility = pawn.ability_manager.get_node("Sprint")
	sprint.make_definition_unique() # Claude 2026-11-21: settings come from a shared definition; this pawn gets its own copy
	sprint.max_charge_ticks = 30
	sprint.recharge_delay_ticks = 30
	sprint.min_start_charge_ticks = 15
	var ai := _ai(pawn)
	await _ticks(20)
	_check(sprint.charge_ticks() == 30, "it starts with a full charge (%d ticks)" % sprint.charge_ticks())
	ai.move_in_direction(Vector3(1, 0, 0))
	ai.hold(&"sprint")
	await _ticks(20)
	_check(sprint.is_running_timed() and pawn.velocity.x > 5.5, "holding sprint runs Sprint instead of Walk (%.2f m/s)" % pawn.velocity.x)
	_check(sprint.charge_ticks() > 5 and sprint.charge_ticks() < 15, "sprinting drains the charge a tick per tick (%d left)" % sprint.charge_ticks())
	for i in 20:
		if not sprint.is_running_timed():
			break
		await _ticks(1)
	var stopped_at := TickDriver.tick
	_check(not sprint.is_running_timed() and sprint.charge_ticks() == 0, "the charge runs out, and it stops though the key is still held")
	_check(not pawn.ability_manager.can_start(&"sprint") and sprint.cooldown_ticks_left() > 0, "so it can't start again yet")
	await _ticks(25)
	_check(absf(pawn.velocity.x - 5.0) < 0.05, "Walk takes over (%.2f m/s)" % pawn.velocity.x)
	_check(sprint.charge_ticks() == 0, "the charge waits recharge_delay before refilling (%d)" % sprint.charge_ticks())
	await _ticks(25)
	var charge := sprint.charge_ticks()
	var refilling := TickDriver.tick - stopped_at - 30
	_check(charge == refilling / 2 and not sprint.is_running_timed(), "then refills at half rate: %d after %d ticks, short of the 15 it needs" % [charge, refilling])
	for i in 20:
		if sprint.is_running_timed():
			break
		await _ticks(1)
	var waited := TickDriver.tick - stopped_at
	_check(sprint.is_running_timed() and waited >= 59 and waited <= 62, "with 15 ticks of charge the held key starts it again (%d ticks after it ran out)" % waited)
	await _ticks(5)
	ai.hold(&"sprint", false)
	await _ticks(1)
	var kept := sprint.charge_ticks()
	_check(not sprint.is_running_timed() and kept > 0 and kept < 15, "letting go stops it early and keeps what's left (%d)" % kept)
	await _ticks(120)
	_check(sprint.charge_ticks() == 30, "left alone it refills to full and no further (%d)" % sprint.charge_ticks())
	ai.hold(&"sprint")
	await _ticks(2)
	_check(sprint.is_running_timed(), "and starts again at once")
	pawn.free()
	floor_body.free()


func _test_jump_buffer() -> void:
	var floor_body := _make_floor(40.0)
	var pawn := _make_pawn(Vector3(0, 0.1, 0))
	var ai := _ai(pawn)
	await _ticks(20)
	ai.press(&"jump")
	await _ticks(1)
	_check(pawn.velocity.y > 0.0, "a press on the ground jumps")
	await _ticks(54) # about 7 ticks before landing, which is about 62 ticks after the jump
	ai.press(&"jump")
	_check(await _jumps_again_within(pawn, 20), "pressed just before landing, it jumps on landing (the press waited)")
	await _until_grounded(pawn)
	await _ticks(5)
	ai.press(&"jump")
	await _ticks(25) # near the top of the jump
	ai.press(&"jump")
	_check(not await _jumps_again_within(pawn, 60), "pressed too early, the press is gone before landing")
	pawn.free()
	floor_body.free()


func _test_coyote_time() -> void:
	for late_ticks: int in [2, 20]:
		var floor_body := _make_floor(10.0)
		var pawn := _make_pawn(Vector3(3.5, 0.1, 0))
		var ai := _ai(pawn)
		await _ticks(20)
		ai.move_in_direction(Vector3(1, 0, 0))
		var left_ground := false
		for i in 120:
			await _ticks(1)
			if not pawn.grounded:
				left_ground = true
				break
		await _ticks(late_ticks - 1)
		ai.press(&"jump")
		await _ticks(1)
		if late_ticks == 2:
			_check(left_ground and pawn.velocity.y > 0.0, "just after walking off an edge, a press still jumps")
		else:
			_check(left_ground and pawn.velocity.y < 0.0, "long after, it doesn't")
		pawn.free()
		floor_body.free()


func _test_lockouts() -> void:
	var floor_body := _make_floor(400.0)
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = Vector3(0, 0.1, 0)
	var manager := AbilityManager.new()
	manager.name = "AbilityManager" # the same name as the default, so PawnInitializer leaves this one alone
	var walk := WalkAbility.new()
	walk.name = "Walk"
	manager.add_child(walk)
	var jump := JumpAbility.new()
	jump.name = "Jump"
	manager.add_child(jump)
	var attack := RootingAttack.new()
	attack.name = "Attack"
	manager.add_child(attack)
	pawn.add_child(manager)
	add_child(pawn)
	var ai := _ai(pawn)
	await _ticks(20)
	ai.move_in_direction(Vector3(1, 0, 0))
	await _ticks(30)
	_check(pawn.velocity.x > 4.9, "(walking at full speed)")
	ai.press(&"primary")
	await _ticks(1)
	_check(attack.is_running_timed() and attack.starts == 1 and manager.is_busy(), "a press starts a timed action, and the manager is busy")
	ai.press(&"jump")
	await _ticks(20)
	_check(pawn.velocity.x < 0.5, "it locks out movement: Walk stops steering and the pawn slows to a stop (%.2f m/s)" % pawn.velocity.x)
	_check(pawn.grounded, "and Jump, which is movement too, couldn't start")
	await _ticks(15)
	_check(not attack.is_running_timed() and attack.stops == 1 and not manager.is_busy(), "after its duration it stops")
	await _ticks(20)
	_check(pawn.velocity.x > 2.0, "and walking comes back")
	await _ticks(15) # past its 30-tick cooldown
	ai.press(&"primary")
	await _ticks(1)
	_check(attack.starts == 2 and attack.is_running_timed(), "after its cooldown it can start again")
	manager.cancel(&"primary")
	_check(not attack.is_running_timed() and attack.stops == 2 and attack.cooldown_ticks_left() > 0, "cancel() stops it and starts its cooldown")
	_check(manager.has_action(&"primary") and not manager.has_action(&"interact"), "has_action() knows which actions it answers to")
	pawn.free()
	floor_body.free()


func _test_one_press_one_ability() -> void:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	var manager := AbilityManager.new()
	manager.name = "AbilityManager"
	var first := SometimesAction.new()
	first.name = "First"
	first.allowed = false
	manager.add_child(first)
	var second := SometimesAction.new()
	second.name = "Second"
	second.priority = 1
	manager.add_child(second)
	pawn.add_child(manager)
	add_child(pawn)
	var ai := _ai(pawn)
	await _ticks(5)
	ai.press(&"secondary")
	await _ticks(1)
	_check(first.starts == 0 and second.starts == 1, "two abilities on one action: the first that can start does")
	first.allowed = true
	await _ticks(3)
	_check(first.starts == 0, "and the other doesn't keep that press waiting")
	_check(manager.can_start(&"secondary"), "can_start() tells whether a press would start something")
	pawn.free()


func _test_no_stats() -> void:
	var floor_body := _make_floor(400.0)
	var pawn := _make_pawn(Vector3(0, 0.1, 0), [&"StatusManager"])
	var ai := _ai(pawn)
	await _ticks(20)
	ai.move_in_direction(Vector3(1, 0, 0))
	await _ticks(40)
	_check(pawn.status_manager == null and absf(pawn.velocity.x - 5.0) < 0.05, "with no StatusManager, Walk uses its fallback speed (%.2f m/s)" % pawn.velocity.x)
	pawn.free()
	floor_body.free()


func _test_rollback_restores_ability_state() -> void:
	var floor_body := _make_floor(400.0)
	var pawn := _make_pawn(Vector3(0, 0.1, 0))
	var sprint: SprintAbility = pawn.ability_manager.get_node("Sprint")
	var ai := _ai(pawn)
	await _ticks(20)
	ai.move_in_direction(Vector3(1, 0, 0))
	ai.hold(&"sprint")
	await _ticks(30)
	await get_tree().physics_frame
	var real_ticks_left := sprint.ticks_left()
	var real_charge := sprint.charge_ticks()
	var real_position := pawn.position
	var went_back: bool = TickDriver.rollback(TickDriver.tick - 12)
	_check(went_back and sprint.ticks_left() == real_ticks_left, "a replay ends with Sprint's time left exactly as it was (%d ticks)" % sprint.ticks_left())
	_check(sprint.charge_ticks() == real_charge, "and its charge (%d of %d)" % [sprint.charge_ticks(), real_charge])
	_check(pawn.position.distance_to(real_position) < 0.0011, "and the pawn in the same place")
	pawn.free()
	floor_body.free()


## Claude 2026-11-09 (pawn spec 15.2): the manager only runs what has a reason to: every_tick() only where a script overrides it, the
## counters of running timers (including one written from outside, as a rollback does), and Walk reads its stats again when one changes.
func _test_gates() -> void:
	var floor_body := _make_floor(400.0)
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = Vector3(0, 0.1, 0)
	var manager: AbilityManager = load("res://assets/scenes/pawn/parts/AbilityManager.tscn").instantiate()
	var counter := EveryTickCounter.new()
	counter.name = "Counter"
	manager.add_child(counter)
	pawn.add_child(manager)
	add_child(pawn)
	await _ticks(20)
	var calls_before := counter.calls
	await _ticks(10)
	var with_every_tick: Array = manager._every_tick_abilities.map(func(a): return String(a.name))
	_check(counter.calls - calls_before == 10 and with_every_tick.has("Counter") and with_every_tick.has("Jump") and not with_every_tick.has("Walk"), "every_tick() runs only on abilities that override it, every tick (%s)" % str(with_every_tick))
	var sprint: SprintAbility = manager.get_node("Sprint")
	sprint.ready_at = TickDriver.tick + 30 # as a rollback loading saved values would
	await _ticks(10)
	_check(sprint.cooldown_ticks_left() == 20, "a timer written from outside starts counting down at once (%d left after 10 ticks)" % sprint.cooldown_ticks_left())
	var ai := _ai(pawn)
	ai.move_in_direction(Vector3(1, 0, 0))
	await _ticks(40)
	var normal_speed := pawn.velocity.x
	(pawn.status_manager.get_stat(&"MoveSpeed") as Stat).value = 2.0
	await _ticks(40)
	_check(absf(normal_speed - 5.0) < 0.05 and absf(pawn.velocity.x - 2.0) < 0.05, "Walk keeps its stats, and picks up a changed one (%.2f, then %.2f m/s)" % [normal_speed, pawn.velocity.x])
	pawn.free()
	floor_body.free()


# Claude 2026-11-16 (wider audit): a timed action that counts its ticks, for the two checks below.
class CountedAction extends AbilityBase:
	var starts := 0
	var stops := 0
	var ticked := 0

	func _init() -> void:
		super()
		kind = Kind.ACTION
		self.category = &"ability.combat.melee"
		self.duration_ticks = 30

	func start() -> void:
		starts += 1
		ticked = 0

	func stop() -> void:
		stops += 1

	func tick(_dt: float) -> void:
		ticked += 1


func _test_restart_and_first_tick() -> void:
	var floor_body := _make_floor(400.0)
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = Vector3(0, 0.1, 0)
	var manager := AbilityManager.new()
	manager.name = "AbilityManager"
	# Two abilities on one action. The second has the higher priority, so a press handled at the first one's place starts it.
	var weak := CountedAction.new()
	weak.name = "Weak"
	weak.trigger_action = &"primary"
	manager.add_child(weak)
	var strong := CountedAction.new()
	strong.name = "Strong"
	strong.trigger_action = &"primary"
	strong.priority = 10
	manager.add_child(strong)
	# One started by code, with no action.
	var coded := CountedAction.new()
	coded.name = "Coded"
	coded.category = &"ability.movement.knockback"
	manager.add_child(coded)
	pawn.add_child(manager)
	add_child(pawn)
	var finished: Array = []
	manager.ability_finished.connect(func(ability: AbilityBase) -> void: finished.append(ability.name))
	await _ticks(20)

	# Starting a running ability again ends the run it has first.
	_check(manager.start_ability(coded) and coded.starts == 1, "(an ability started by code)")
	await _ticks(5)
	_check(manager.start_ability(coded), "restart: a running ability can be started again")
	_check(coded.starts == 2 and coded.stops == 1 and finished == [&"Coded"], "restart: the run it had is stopped and reported finished first (%d starts, %d stops, finished %s)" % [coded.starts, coded.stops, str(finished)])
	_check(coded.ticks_left() == coded.run_length_ticks() and coded.cooldown_ticks_left() == 0, "restart: and it runs its whole length again, with no cooldown in between")

	# An ability a press starts gets its first tick on the next tick, wherever it is in the list.
	_ai(pawn).press(&"primary")
	await _ticks(1)
	_check(strong.starts == 1 and weak.starts == 0, "(the press starts the one with the higher priority, later in the list)")
	_check(strong.ticked == 0 and strong.ticks_left() == strong.run_length_ticks(), "first tick: an ability started in place of an earlier one isn't also ticked on that tick (%d ticks, %d of %d left)" % [strong.ticked, strong.ticks_left(), strong.run_length_ticks()])
	await _ticks(1)
	_check(strong.ticked == 1, "first tick: its first tick is the next one")
	pawn.free()
	floor_body.free()


# Claude 2026-12-08 (simulation round 8): starts another ability from its own start(), as an event or an effect could.
class StarterAction extends CountedAction:
	var then_start: AbilityBase = null

	func start() -> void:
		super()
		if then_start:
			manager.start_ability(then_start)


# Claude 2026-12-08 (simulation round 8): the manager visits only the actions with work each tick (its active list). Checks it still
# does what a scan of every action did: an action started during the pass, later in the run order, is ticked in that same pass; and
# the running list matches the abilities' own state through starts, ends, a restart and a rollback.
func _test_active_list() -> void:
	var floor_body := _make_floor(400.0)
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = Vector3(0, 0.1, 0)
	var manager := AbilityManager.new()
	manager.name = "AbilityManager"
	var starter := StarterAction.new()
	starter.name = "Starter"
	starter.trigger_action = &"primary"
	starter.priority = 10 # first in the run order
	starter.duration_ticks = 20
	manager.add_child(starter)
	var chained := CountedAction.new()
	chained.name = "Chained"
	chained.category = &"ability.movement.knockback" # no lockout between the two
	chained.duration_ticks = 10
	manager.add_child(chained)
	starter.then_start = chained
	pawn.add_child(manager)
	add_child(pawn)
	await _ticks(20)
	_check(starter.action_order < chained.action_order, "(the starter comes first in the run order)")
	_check(_running_list_matches(manager), "active list: nothing running, nothing listed")
	_ai(pawn).press(&"primary")
	await _ticks(1)
	_check(starter.starts == 1 and chained.starts == 1, "(the press starts the starter, which starts the chained one)")
	_check(starter.ticked == 0 and chained.ticked == 1, "active list: an action started during the pass, later in the order, is ticked in that pass as a full scan did (%d, %d)" % [starter.ticked, chained.ticked])
	_check(_running_list_matches(manager), "active list: both listed as running")
	await _ticks(12)
	_check(not chained.is_running_timed() and starter.is_running_timed() and _running_list_matches(manager), "active list: one that ended leaves the list")
	var tick_before := TickDriver.tick
	await _ticks(10)
	_check(not starter.is_running_timed() and _running_list_matches(manager), "active list: empty again once both ended")
	var went_back: bool = TickDriver.rollback(tick_before)
	_check(went_back and starter.is_running_timed() == (starter.ends_at >= 0) and _running_list_matches(manager), "active list: a rollback that loads a run back lists it again (starter running: %s)" % starter.is_running_timed())
	pawn.free()
	floor_body.free()


func _running_list_matches(manager: AbilityManager) -> bool:
	var scanned := PackedInt32Array()
	for i in manager._actions.size():
		if manager._actions[i].is_running_timed():
			scanned.append(i)
	return scanned == manager._running_actions


func _test_odd_setups() -> void:
	var loose := AbilityManager.new()
	print("  (a warning about an AbilityManager outside a pawn is expected next)")
	add_child(loose)
	loose.tick_abilities(1.0 / 60.0) # does nothing, and nothing breaks
	_check(loose.pawn == null and not loose.is_busy(), "outside a pawn, it does nothing")
	loose.free()


# --- Helpers ---


func _jumps_again_within(pawn: Pawn, ticks: int) -> bool:
	var landed := false
	for i in ticks:
		await _ticks(1)
		if pawn.grounded:
			landed = true
		elif landed and pawn.velocity.y > 0.0:
			return true
	return false


func _until_grounded(pawn: Pawn) -> void:
	for i in 200:
		if pawn.grounded:
			return
		await _ticks(1)


func _ai(pawn: Pawn) -> AIController:
	return pawn.controller_manager.ai_controller as AIController


func _make_pawn(at := Vector3.ZERO, skip: Array[StringName] = []) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.position = at
	pawn.skip_default_parts = skip
	add_child(pawn)
	return pawn


func _make_floor(size: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size, 1.0, size)
	shape.shape = box
	shape.position.y = -0.5
	body.add_child(shape)
	add_child(body)
	return body


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
