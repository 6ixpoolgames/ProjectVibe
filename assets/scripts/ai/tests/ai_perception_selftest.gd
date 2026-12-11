## Written by Claude (claude-opus-5-5), 2026-11-09: headless self-test for AIMemory, AISensingManager, SightSense and AITargetSelector
## (pawn spec 10.4 and 10.5). Checks awareness filling and fading, spotting, forgetting, each part of sight's gain (distance, angle,
## line of sight, detectability, the time factor and its cap), which way the eyes face, teams, sensing on schedule and while
## possessed, and target selection with its bonus, threat and forced targets.
## Claude 2026-11-29: add "-- --gdscript-sensing" to check sight in GDScript where the C++ grid and job are available (was -- --gdscript-store).
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_perception_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NEVER := 100000000

var _floor: StaticBody3D = null


func _ready() -> void:
	# Claude 2026-11-09 (scaling spec step 6): these checks count exact ticks at the reference rate, 60 a second, so they pin it, even
	# in a run at another rate (-- --tick-rate=30). tick_rate_selftest checks that converted settings last the same time at 30.
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- AI perception self-test ---")
	# Claude 2026-11-29 (step 8d): "-- --gdscript-sensing" runs the same checks with sight in GDScript, without the C++ grid and job.
	AISensingManager.use_native = not OS.get_cmdline_user_args().has("--gdscript-sensing")
	print("  sensing: %s" % ("C++ grid and job" if AISensingManager.use_native and ClassDB.class_exists(&"AISensingJob") else "GDScript"))
	_floor = _make_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200))
	await _test_memory()
	await _test_held_in_view()
	await _test_sight()
	await _test_refresh_twins()
	await _test_full_pass_twins()
	await _test_eyes()
	await _test_scheduled_sensing()
	await _test_target_selection()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_memory() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO)
	var a := await _make_pawn(0, Vector3(0, 0, -5))
	var b := await _make_pawn(0, Vector3(3, 0, -3))
	var memory := observer.ai.memory
	var certain := []
	var forgotten := []
	memory.entity_became_certain.connect(func(e): certain.append(e))
	memory.entity_forgotten.connect(func(e): forgotten.append(e))
	observer.ai.clear_decision()
	memory.record_sighting(a, 0.5, 1000, a.global_position)
	var i := memory.find(a)
	_check(i == 0 and is_equal_approx(memory.awareness_at(i, 1000), 0.5), "a first sighting makes an entry with its gain as awareness")
	_check(observer.ai.has_decision_waiting(), "and asks for a decision at once")
	_check(is_equal_approx(memory.awareness_at(i, 1300), 0.5), "uncertain, it holds for 300 ticks (the default)")
	_check(is_equal_approx(memory.awareness_at(i, 1450), 0.25), "then fades in a straight line: half gone 150 ticks after that (%.3f)" % memory.awareness_at(i, 1450))
	memory.record_sighting(a, 0.6, 1450, a.global_position)
	_check(is_equal_approx(memory.awareness_at(i, 1450), 0.85), "a sighting adds to what's left: 0.25 + 0.6")
	observer.ai.clear_decision()
	memory.record_sighting(a, 0.3, 1460, a.global_position)
	_check(memory.is_certain_at(i) and certain == [a], "reaching 1: certain, with entity_became_certain")
	_check(observer.ai.has_decision_waiting(), "and a decision is asked for")
	_check(is_equal_approx(memory.awareness_at(i, 2060), 0.5), "certain, it fades over 1200 ticks instead, with no hold: half gone 600 ticks later")
	memory.record_sighting(a, 0.01, 1760, a.global_position)
	_check(is_equal_approx(memory.awareness_at(i, 1760), 1.0), "seeing a certain entity again refills it to 1, whatever the gain")
	memory.record_sighting(b, 0.2, 1760, b.global_position)
	memory.forget_old(2359)
	_check(memory.entry_count() == 2, "an uncertain entry is kept until its fade ends (599 ticks)")
	memory.forget_old(2360)
	_check(memory.entry_count() == 1 and memory.find(b) < 0 and forgotten == [b], "and forgotten at 600, with entity_forgotten")
	memory.forget_old(2959)
	_check(memory.find(a) >= 0, "a certain entry is kept for 1199 ticks")
	memory.forget_old(2960)
	_check(memory.entry_count() == 0, "and forgotten at 1200")
	memory.record_sighting(a, 0.4, 3000, a.global_position)
	memory.record_sighting(b, 0.4, 3000, b.global_position)
	_check(memory.entity_at(memory.most_aware_index(3000)) == b, "most aware: a tie goes to the nearer last known position")
	memory.record_sighting(a, 0.3, 3000, a.global_position)
	_check(memory.entity_at(memory.most_aware_index(3000)) == a, "and otherwise to the higher awareness")
	memory.add_threat(a, 2.5)
	_check(is_equal_approx(memory.threat_at(memory.find(a)), 2.5), "add_threat adds to its entry")
	b.free()
	memory.forget_old(3001)
	_check(memory.find(a) >= 0 and memory.entry_count() == 1, "a freed entity is forgotten on the next pass")
	observer.free()
	a.free()


## Claude 2026-11-09: awareness doesn't fade while the target is in view: between checks that see it, it's held, and it only starts
## to fade (counted from when it was last seen) once a check misses it, or once continuous_sighting_ticks pass with no check at all.
## And an entry held in view isn't forgotten, even with a fade shorter than that. Both stores.
func _test_held_in_view() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO)
	var a := await _make_pawn(0, Vector3(0, 0, -5))
	var memory := observer.ai.memory
	memory.record_sighting(a, 1.0, 8000, a.global_position) # certain at once; a certain entry fades from the next tick
	var i := memory.find(a)
	_check(memory.awareness_at(i, 8004) == 1.0, "a certain target seen 4 ticks ago, with no check since: still exactly 1, not 0.997 (it's in view)")
	memory.record_sighting(a, 0.01, 8005, a.global_position)
	_check(memory.awareness_at(i, 8009) == 1.0 and memory.awareness_at(i, 8035) == 1.0, "seen again: held for up to continuous_sighting_ticks (30)")
	_check(memory.awareness_at(i, 8036) < 1.0, "past that with no check at all, it fades, counted from when it was seen")
	memory.record_check(observer, 8006) # a check of someone else changes nothing for a
	memory.record_check(a, 8010) # a check that missed it
	_check(is_equal_approx(memory.awareness_at(i, 8010), 1.0 - 5.0 / 1200.0), "a check that misses it: it fades from the last sighting, 5 ticks' worth (%.4f)" % memory.awareness_at(i, 8010))
	# Claude 2026-11-29 (step 8d): on memory itself, now that it's a fact table (the C++ store's turn is the port, 8j).
	var short := FadeProfile.new()
	short.mode = FadeProfile.Mode.LINEAR
	short.hold_ticks = 0
	short.fade_ticks = 10
	memory.clear()
	memory.uncertain_fade = short
	memory.certain_fade = short
	memory.uncertain_fade_delay_ticks = 0
	memory.certain_fade_delay_ticks = 0
	memory.record_sighting(a, 1.0, 100, a.global_position)
	memory.forget_old(120)
	var kept: bool = memory.entry_count() == 1
	memory.forget_old(131)
	_check(kept and memory.entry_count() == 0, "a 10-tick fade isn't forgotten while held in view (20 ticks), and is once that ends")
	observer.free()
	a.free()


func _test_sight() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO) # faces -Z
	var sight: SightSense = observer.ai.sensing_manager.get_node("Sight")
	var memory := observer.ai.memory
	var front := await _make_pawn(0, Vector3(0, 0, -5))
	# A real interval, because a first sighting counts this many ticks. Passes below are made by hand, at ticks the test picks.
	# Claude 2026-11-24: set after the ticks that make the second pawn, or the observer's own schedule may make a pass in them, as
	# its entity number decides.
	observer.ai.sensing_manager.sense_interval_ticks = 10
	observer.ai.sensing_manager.full_pass(5000)
	var i := memory.find(front)
	_check(i >= 0 and is_equal_approx(memory.awareness_at(i, 5000), 10.0 / 30.0), "in front at 5 m: a first pass adds 10 ticks' worth, 1/3 (%.3f)" % memory.awareness_at(i, 5000))
	observer.ai.sensing_manager.full_pass(5005)
	_check(is_equal_approx(memory.awareness_at(i, 5005), 0.5), "a pass 5 ticks later adds 5 ticks' worth: the checking rate doesn't matter")
	observer.ai.sensing_manager.full_pass(5020)
	_check(memory.is_certain_at(i), "after 20 ticks in front, close: certain (basically instant)")
	# Claude 2026-12-05: the AI's interval floor (SignificanceManager's AI intervals) widens the passes, refreshes and decisions,
	# and a first sighting counts the wider interval; 0 leaves each its own.
	# These pawns never refresh or decide on schedule (NEVER, set as they're made): a decision interval is lent for the check, with no
	# tick in between to use it.
	observer.ai.interval_floor_ticks = 20
	observer.ai.decision_interval_ticks = 15
	var sensing := observer.ai.sensing_manager
	var widened := [sensing.full_interval_now(), observer.ai.decision_interval_now(), sensing.refresh_interval_now()]
	observer.ai.decision_interval_ticks = NEVER
	_check(widened == [TickDriver.ticks_at_rate(20), TickDriver.ticks_at_rate(20), TickDriver.ticks_at_rate(NEVER)],
			"an interval floor of 20 widens passes (10) and decisions (15) to 20, and a longer interval (refreshes, never) stays (%s)" % str(widened))
	memory.clear()
	sensing.full_pass(5050)
	i = memory.find(front)
	_check(i >= 0 and is_equal_approx(memory.awareness_at(i, 5050), 20.0 / 30.0), "and a first sighting counts the 20 ticks since the last pass (%.3f)" % memory.awareness_at(i, 5050))
	observer.ai.interval_floor_ticks = 5
	_check(sensing.full_interval_now() == TickDriver.ticks_at_rate(10) and observer.ai.decision_interval_now() == TickDriver.ticks_at_rate(observer.ai.decision_interval_ticks),
			"a floor under the own intervals changes nothing")
	observer.ai.interval_floor_ticks = 0
	front.free()
	memory.clear()
	# Claude 2026-11-24: no scheduled passes from here on (the passes below are made by hand): which ticks they'd land on depends on
	# the pawns' entity numbers, so one could see a pawn while the test sets it up.
	observer.ai.sensing_manager.sense_interval_ticks = NEVER

	var behind := await _make_pawn(0, Vector3(0, 0, 5))
	observer.ai.sensing_manager.full_pass(5100)
	_check(memory.find(behind) < 0, "behind it: never seen")
	behind.free()

	var side := await _make_pawn(0, Vector3(5.0 * sin(deg_to_rad(60.0)), 0, -5.0 * cos(deg_to_rad(60.0))))
	_check(is_equal_approx(sight.visibility_of(side), 0.3), "60 degrees off, in the periphery: 0.3 of full strength")
	side.global_position = Vector3(0, 0, -16.5)
	_check(absf(sight.visibility_of(side) - 0.5) < 0.01, "half way between near_range and sight_range: about half (%.3f)" % sight.visibility_of(side))
	side.global_position = Vector3(0, 0, -26)
	_check(sight.visibility_of(side) == 0.0, "beyond sight_range: nothing")
	side.global_position = Vector3(0, 0, -5)
	SelfTest.set_detectability(side, 0.5)
	_check(is_equal_approx(sight.visibility_of(side), 0.5), "detectability 0.5: half")
	SelfTest.set_detectability(side, 0.0)
	observer.ai.sensing_manager.full_pass(5200)
	_check(memory.find(side) < 0, "detectability 0: invisible")
	SelfTest.set_detectability(side, 0.2)
	observer.ai.sensing_manager.full_pass(5300)
	var faded_before := memory.awareness_at(memory.find(side), 5800) # what's left 500 ticks later, before the next pass
	observer.ai.sensing_manager.full_pass(5800)
	var gained := memory.awareness_at(memory.find(side), 5800) - faded_before
	_check(absf(gained - 0.2) < 0.001, "a long gap counts as max_gain_ticks (30) at most: +0.2, not +3.3 (%.3f)" % gained)
	SelfTest.set_detectability(side, 1.0)
	memory.clear()

	var wall := _make_box(Vector3(0, 1, -2.5), Vector3(4, 2, 0.5))
	await _ticks(2)
	_check(not sight.has_line_of_sight(side), "a wall between them blocks the ray")
	observer.ai.sensing_manager.full_pass(6000)
	_check(memory.find(side) < 0, "so nothing behind the wall is seen")
	wall.free()
	await _ticks(2)
	_check(sight.has_line_of_sight(side), "and with the wall gone, it's seen")
	memory.clear() # a scheduled pass may have run during the waits
	side.team = 1
	observer.ai.sensing_manager.full_pass(6100)
	_check(memory.find(side) < 0, "a pawn on its own team never goes into memory")
	# Claude 2026-11-16 (pawn M1): the counts are the TeamRegistry module's now.
	_check(GameMode.team_registry.count_not_on_team(1) == 0, "with everyone on one team, there's no one to look for, so the query is skipped")
	side.team = 0
	_check(GameMode.team_registry.count_not_on_team(1) == 1, "changing team updates the counts")
	side.free()
	observer.free()


func _test_eyes() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO)
	var target := await _make_pawn(0, Vector3(0, 0, 5)) # behind it
	var sight: SightSense = observer.ai.sensing_manager.get_node("Sight")
	var hands: AIController = observer.controller_manager.ai_controller
	_check(sight.visibility_of(target) == 0.0, "eyes face the way the body faces: a pawn behind isn't seen")
	hands.look_at_point(Vector3(0, 1, 10))
	await _ticks(2) # the look reaches the pawn through its input
	_check(sight.visibility_of(target) > 0.9, "looking behind it (look_at_point): now it is")
	hands.stop_looking()
	_check(sight.visibility_of(target) == 0.0, "stop_looking: back to the body's facing")
	observer.controller_manager.set_has_player(true)
	observer.controller_manager.look_yaw = PI # a player looking behind
	_check(sight.visibility_of(target) > 0.9, "while a player has it: where the player looks")
	observer.controller_manager.set_has_player(false)
	observer.free()
	target.free()


func _test_scheduled_sensing() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO, true)
	var target := await _make_pawn(0, Vector3(0, 0, -6))
	var memory := observer.ai.memory
	var ticks := await _until(func() -> bool: return memory.find(target) >= 0 and memory.is_certain_at(memory.find(target)), 120)
	_check(ticks >= 0 and ticks < 60, "on schedule (passes and refreshes): certain in front, close, within a second (%d ticks)" % ticks)
	memory.clear()
	observer.ai.while_possessed = AIManager.WhilePossessed.MEMORY_ONLY
	observer.controller_manager.set_has_player(true)
	observer.controller_manager.look_yaw = 0.0
	ticks = await _until(func() -> bool: return memory.find(target) >= 0, 60)
	_check(ticks >= 0, "while possessed with MEMORY_ONLY, sensing still fills memory")
	observer.controller_manager.set_has_player(false)
	observer.free()
	target.free()


func _test_target_selection() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO)
	var far := await _make_pawn(0, Vector3(0, 0, -20))
	var near := await _make_pawn(0, Vector3(0, 0, -3))
	var memory := observer.ai.memory
	var selector := observer.ai.target_selector
	var changes := []
	selector.target_changed.connect(func(old, new, reason): changes.append([old, new, reason]))
	_remember(memory, far, 0.9, near, 0.5, 7000)
	selector.update_target(7000)
	# far: 0.9 + 0.5 × (1 - 20/25) = 1.0; near: 0.5 + 0.5 × (1 - 3/25) = 0.94
	_check(selector.get_current_target() == far and observer.ai.current_target == far, "the highest priority is the target, and it goes on the context")
	_check(changes.size() == 1 and changes[0][1] == far, "target_changed, once")
	# Claude 2026-11-29 (step 8f): the target is a query; a challenger must beat the current target by the switch margin (0.3) every time,
	# where the old bonus faded away after 2 s.
	var nearness := selector.query.terms[1]
	nearness.weight = 0.0 # awareness alone, from here, to see the margin clearly
	_remember(memory, far, 0.8, near, 1.0, 7010)
	selector.update_target(7010)
	_check(selector.get_current_target() == far, "the switch margin keeps the current target (0.8 + 0.3) against a higher score (1.0)")
	_remember(memory, far, 0.8, near, 1.0, 7130)
	selector.update_target(7130)
	_check(selector.get_current_target() == far, "still, any time later: the margin doesn't fade")
	_remember(memory, far, 0.6, near, 1.0, 7140)
	selector.update_target(7140)
	_check(selector.get_current_target() == near and changes.size() == 2, "a challenger more than the margin ahead wins (1.0 against 0.6 + 0.3)")
	_check(observer.ai.blackboard.read_as_number(AIManager.BLACKBOARD_ROW, observer.ai.blackboard.column_index(&"target"), 7140) == float(EntityNumber.of(near)),
		"and it's the blackboard's target (self/target)")
	_remember(memory, far, 0.5, near, 0.5, 7300)
	nearness.weight = 0.5
	selector.update_target(7300)
	_check(selector.get_current_target() == near, "with equal awareness, the nearer is the target (nearness)")
	nearness.weight = 0.0
	memory.add_threat(far, 1.0)
	selector.update_target(7300)
	_check(selector.get_current_target() == far, "threat counts: +1 threat puts the far one on top, past the margin")
	nearness.weight = 0.5
	memory.clear()
	memory.record_sighting(near, 0.2, 7200, near.global_position)
	selector.update_target(7200)
	_check(selector.get_current_target() == null, "below min_awareness (0.3): not a target")
	memory.record_sighting(far, 0.9, 7200, far.global_position)
	selector.update_target(7200)
	_check(selector.get_current_target() == far, "the more aware one is the target") # Claude 2026-11-25: forcing is gone (pawn spec 16.10 step 6b)
	# Claude 2026-11-12: a target freed between AI steps (a spawner removing a body) is skipped, not cast. Casting the freed object
	# was a script error that stopped the faction arena; this run's log would show it as a SCRIPT ERROR.
	observer.ai.current_target = near
	near.free()
	var refreshed := 0
	for sense in observer.ai.sensing_manager.get_children():
		if sense is SightSense:
			sense.refresh(TickDriver.tick)
			refreshed += 1
	_check(refreshed > 0 and not observer.ai.has_target(), "a freed target: the sight refresh skips it, and has_target() is false")
	observer.free()
	far.free()


## A fade no mode covers, made by a script: a step from full to nothing at 50 ticks.
class StepFade extends FadeProfile:
	func value_at(ticks: float) -> float:
		return 1.0 if ticks < 50.0 else 0.0

	func ends_after() -> int:
		return 50


# --- Helpers ---


## Sets memory to exactly these two awarenesses at this tick, so the numbers don't drift with fading between steps.
func _remember(memory: AIMemory, first: Pawn, first_awareness: float, second: Pawn, second_awareness: float, tick: int) -> void:
	memory.clear()
	memory.record_sighting(first, first_awareness, tick, first.global_position)
	memory.record_sighting(second, second_awareness, tick, second.global_position)


## A pawn with the default parts, on a team, that never senses or decides on its own unless a test changes that.
## Claude 2026-12-06: sight's refresh writes into memory through its C++ half (AIMemoryWriter.refresh_sight); SightSense._check_all is
## its GDScript twin. The same refreshes, run once each way from the same memory, leave every entry exactly the same: in front, to the
## side, far, half detectable, behind a wall, out of view, on its own team, beyond sight range, and again ticks later.
func _test_refresh_twins() -> void:
	if not ClassDB.class_exists(&"AIMemoryWriter"):
		_check(true, "skipped: no C++ library, so no refresh twin to compare")
		return
	var observer := await _make_pawn(1, Vector3.ZERO) # faces -Z
	var sight: SightSense = observer.ai.sensing_manager.get_node("Sight")
	var memory := observer.ai.memory
	_check(memory.writes_natively(), "memory writes through its C++ half here")
	var target := await _make_pawn(0, Vector3(0, 0, -5))
	var wall := _make_box(Vector3(60, 1, 0), Vector3(4, 2, 0.5)) # out of the way until the step that puts it between them
	await _ticks(2)
	# Each step: where the target is, its detectability and team, the ticks it's refreshed at, and where the wall is.
	var away := Vector3(60, 1, 0)
	var steps := [
		[Vector3(0, 0, -5), 1.0, 0, [7000, 7004, 7010], away],
		[Vector3(5.0 * sin(deg_to_rad(60.0)), 0, -5.0 * cos(deg_to_rad(60.0))), 1.0, 0, [7020, 7023], away], # the periphery
		[Vector3(0, 0, -20), 0.5, 0, [7040, 7041, 7080], away], # far and half detectable, then a long gap (max_gain_ticks)
		[Vector3(0, 0, -6), 1.0, 0, [7100, 7110], Vector3(0, 1, -2.5)], # behind the wall: misses
		[Vector3(0, 0, 6), 1.0, 0, [7120], away], # behind the observer: out of view
		[Vector3(0, 0, -5), 1.0, 1, [7130], away], # on its own team: not a foe
		[Vector3(0, 0, -30), 1.0, 0, [7140], away], # beyond sight_range
	]
	var differ := 0
	var compared := 0
	var runs := []
	for native in [true, false]:
		AIMemory.use_native_writer = native
		memory.clear()
		var snapshots := []
		for step: Array in steps:
			target.teleport(step[0])
			SelfTest.set_detectability(target, step[1])
			target.team = step[2]
			wall.global_position = step[4]
			await _ticks(2) # bodies move in the physics world
			observer.ai.current_target = target
			for tick: int in step[3]:
				sight.refresh(tick)
				snapshots.append(_memory_snapshot(memory, tick))
		runs.append(snapshots)
	AIMemory.use_native_writer = true
	for i in runs[0].size():
		compared += 1
		if runs[0][i] != runs[1][i]:
			differ += 1
			print("        differ at %d: C++ %s, GDScript %s" % [i, str(runs[0][i]), str(runs[1][i])])
	var seen_any: bool = runs[0].any(func(entries: Array) -> bool: return not entries.is_empty())
	_check(seen_any and differ == 0, "a refresh through memory's C++ half remembers exactly what the GDScript twin does (%d of %d differ)" % [differ, compared])
	observer.ai.current_target = null
	target.free()
	observer.free()
	wall.free()
	await _ticks(2)


## Claude 2026-12-08 (simulation round 6): a full pass from the sensing job through memory's C++ half (sight's
## AIMemoryWriter.apply_sight, hearing's apply_hearing_from_job) remembers exactly what the GDScript twins remember from the same job
## result (SightSense.full_pass_prepared's own loop, HearingSense's pass over AISensingManager.job_candidates): foes near, far, to the
## side and behind, walking, sprinting and standing, one behind a wall, a friend, and a noise, over several passes.
func _test_full_pass_twins() -> void:
	var observer := await _make_pawn(1, Vector3.ZERO) # faces -Z
	var sensing := observer.ai.sensing_manager
	var job: Object = AISensingManager._shared_job()
	if not ClassDB.class_exists(&"AIMemoryWriter") or job == null or not sensing._use_job:
		_check(true, "skipped: no C++ library or sensing job, so no full-pass twin to compare")
		observer.free()
		return
	var sight: SightSense = sensing.get_node("Sight")
	var hearing: HearingSense = sensing.get_node("Hearing")
	var memory := observer.ai.memory
	var others: Array[Pawn] = []
	for spot: Array in [[0, Vector3(0, 0, -5)], [0, Vector3(4, 0, -9)], [0, Vector3(-12, 0, -3)], [0, Vector3(0, 0, 8)],
			[0, Vector3(3, 0, -21)], [0, Vector3(0, 0, -14)], [1, Vector3(2, 0, -4)]]:
		others.append(await _make_pawn(spot[0], spot[1]))
	var wall := _make_box(Vector3(0, 1, -12), Vector3(4, 2, 0.5)) # hides the one 14 m ahead
	await _ticks(3) # the table and the physics world have everyone where they stand
	var first := TickDriver.tick
	var ticks := [first, first + 10, first + 20, first + 35, first + 50, first + 90]
	var runs := []
	for native in [true, false]:
		AIMemory.use_native_writer = native
		memory.clear()
		AINoise.clear()
		AINoise.report(others[2], others[2].global_position, 2.0) # on the driver's tick, heard on the first pass
		hearing._heard_until = first - 1
		var snapshots := []
		for i in ticks.size():
			# Walking, sprinting or standing, changing from pass to pass the same way in both runs.
			for o in others.size():
				var speed: float = [0.0, 4.0, 9.0][(o + i) % 3]
				others[o].velocity = Vector3(speed, 0, 0)
			sight.ask_job(job, sensing.get_range(), sensing.max_candidates)
			job.start(ticks[i] - 1) # the job's answer is for the tick after
			sensing.full_pass(ticks[i])
			snapshots.append(_memory_snapshot(memory, ticks[i]))
		runs.append(snapshots)
	AIMemory.use_native_writer = true
	AINoise.clear()
	var differ := 0
	for i in runs[0].size():
		if runs[0][i] != runs[1][i]:
			differ += 1
			print("        differ at pass %d: C++ %s, GDScript %s" % [i, str(runs[0][i]), str(runs[1][i])])
	var seen := 0
	for entries: Array in runs[0]:
		seen = maxi(seen, entries.size())
	_check(seen >= 3 and differ == 0, "a full pass through memory's C++ half remembers exactly what the GDScript twins do (%d of %d passes differ, up to %d entries)" % [differ, runs[0].size(), seen])
	for other in others:
		other.free()
	observer.free()
	wall.free()
	await _ticks(2)


# Every entry in memory now, exactly: who, awareness, certainty, last known position, last seen, last checked, in view.
func _memory_snapshot(memory: AIMemory, tick: int) -> Array:
	var entries := []
	var table := memory.table
	for e in memory.entry_count():
		entries.append([memory.entity_at(e).name, memory.awareness_at(e, tick), memory.is_certain_at(e, tick), memory.last_known_position_at(e),
			memory.ticks_since_seen_at(e, tick), table.ticks_at(e, table.column_index(AIMemory.LAST_CHECKED)),
			table.ticks_at(e, table.column_index(AIMemory.IN_VIEW_UNTIL))])
	return entries


func _make_pawn(team: int, at: Vector3, schedule := false) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	if not schedule:
		pawn.ai.decision_interval_ticks = NEVER
		pawn.ai.sensing_manager.sense_interval_ticks = NEVER
		pawn.ai.sensing_manager.refresh_interval_ticks = NEVER
	await _ticks(2)
	return pawn


func _make_box(centre: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = centre
	add_child(body)
	return body


## Waits until the condition holds, up to max_ticks. Returns how many ticks it took, or -1.
func _until(condition: Callable, max_ticks: int) -> int:
	for i in max_ticks:
		if condition.call():
			return i
		await get_tree().physics_frame
	return -1


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
