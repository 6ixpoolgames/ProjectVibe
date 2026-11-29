## Written by Claude (claude-opus-5-5), 2026-11-29: headless self-test for the damage sense, hearing, AINoise and AIStimulusSource
## (step 8g): a hit from an unseen foe makes an entry the AI is fully aware of and unsure about, labelled attacked_me, never seen, at
## roughly where the attacker stood, so the pawn turns Alert, and Combat once it's fairly sure of the target that hit it; a friend's hit
## makes nothing; footsteps are heard from moving foes within range (further when sprinting), never from friends or still ones;
## reported noises are heard by their loudness; a stimulus source can make an entity unheard or unseen; and (step 8h) the team attitude
## table: sight notices hostile teams only, an enemy's hostility counts once it's recognised, a neutral that hits turns hostile and
## calms down, a friendly team's hit brings nothing in, and hits leave friendly teams out.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_senses_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const NEVER := 100000000


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	print("--- AI senses self-test ---")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)
	await _test_damage()
	await _test_hearing()
	await _test_sources()
	await _test_attitude()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_damage() -> void:
	var observer := await _make_pawn("Observer", 1, Vector3.ZERO) # faces -Z
	var attacker := await _make_pawn("Attacker", 0, Vector3(0, 0, 6)) # behind it: never seen
	var friend := await _make_pawn("Friend", 1, Vector3(2, 0, 2))
	var memory := observer.ai.memory
	var inputs := observer.ai.inputs
	var tick := 5000
	inputs.begin_decision(tick)
	_check(inputs.value_of(AIInputs.TARGET_ATTACKED_ME) == AIInputs.FAR and memory.table.column_index(&"attacked_me_at") >= 0,
		"before any hit: attacked_me_at is there, and reads as never")
	_hit(observer, friend, tick)
	_check(memory.entry_count() == 0, "a friend's hit makes no entry")
	_hit(observer, attacker, tick)
	var row := memory.find(attacker)
	_check(row >= 0, "a foe's hit makes an entry for the attacker")
	_check(is_equal_approx(memory.awareness_at(row, tick), 1.0) and is_equal_approx(memory.certainty_at(row, tick), 0.3),
		"fully aware, a little certain (%.2f, %.2f)" % [memory.awareness_at(row, tick), memory.certainty_at(row, tick)])
	_check(memory.ticks_since_seen_at(row, tick) > 1000000, "and never seen")
	_check(memory.last_known_position_at(row).distance_to(attacker.global_position) <= 0.5 * 6.0 * (1.0 - 0.9) + 0.01,
		"roughly where the attacker stood (%.2f m off)" % memory.last_known_position_at(row).distance_to(attacker.global_position))
	_decide(observer, tick)
	_check(observer.ai.current_state_name() == &"Alert" and observer.ai.current_target == attacker, "Alert, with the attacker as its target")
	_check(inputs.value_of(AIInputs.TARGET_ATTACKED_ME) == 0.0, "target/attacked_me_at reads 0 ticks since")
	_hit(observer, attacker, tick + 30)
	_decide(observer, tick + 30)
	_check(observer.ai.current_state_name() == &"Combat", "a second hit makes it fairly sure (0.6): Combat, the target having hit it lately")
	_decide(observer, tick + 30 + 121)
	_check(observer.ai.current_state_name() == &"Alert", "120 ticks after the last hit, unseen, back to Alert")
	for pawn in [observer, attacker, friend]:
		pawn.free()
	await get_tree().physics_frame


func _test_hearing() -> void:
	var listener := await _make_pawn("Listener", 1, Vector3.ZERO)
	var walker := await _make_pawn("Walker", 0, Vector3(6, 0, 0))
	var still := await _make_pawn("Still", 0, Vector3(-6, 0, 0))
	var friend := await _make_pawn("WalkingFriend", 1, Vector3(0, 0, 6))
	var sprinter := await _make_pawn("Sprinter", 0, Vector3(0, 0, -20))
	var far_walker := await _make_pawn("FarWalker", 0, Vector3(20, 0, 3))
	var hearing: HearingSense = listener.ai.sensing_manager.get_node("Hearing")
	var memory := listener.ai.memory
	walker.velocity = Vector3(5, 0, 0)
	friend.velocity = Vector3(5, 0, 0)
	sprinter.velocity = Vector3(9, 0, 0)
	far_walker.velocity = Vector3(5, 0, 0)
	var everyone: Array[Pawn] = [walker, still, friend, sprinter, far_walker]
	hearing.full_pass(everyone, 6000) # opens the window
	memory.clear()
	hearing.full_pass(everyone, 6030) # 30 ticks: every walker and sprinter took exactly one step
	var walked := memory.find(walker)
	_check(walked >= 0 and memory.awareness_at(walked, 6030) > 0.0 and memory.awareness_at(walked, 6030) < 0.25,
		"a walking foe 6 m off is heard: some awareness, less than at the listener's feet (%.3f)" % (memory.awareness_at(walked, 6030) if walked >= 0 else -1.0))
	_check(walked >= 0 and memory.ticks_since_seen_at(walked, 6030) > 1000000, "heard, not seen")
	_check(memory.find(still) < 0, "a foe standing still makes no footsteps")
	_check(memory.find(friend) < 0, "a friend's footsteps are never heard")
	_check(memory.find(sprinter) >= 0, "a sprinting foe is heard from 20 m (22.5 m at loudness 1.5)")
	_check(memory.find(far_walker) < 0, "a walking one 20 m off isn't (15 m at loudness 1)")
	var shouter := await _make_pawn("Shouter", 0, Vector3(-40, 0, 0))
	AINoise.clear()
	hearing._heard_until = TickDriver.tick - 1 # noises are noted on the driver's tick: listen from just before it
	AINoise.report(shouter, shouter.global_position, 3.0)
	var no_one: Array[Pawn] = []
	hearing.full_pass(no_one, TickDriver.tick)
	_check(memory.find(shouter) >= 0, "a reported noise is heard by its loudness: 3 reaches 45 m")
	AINoise.clear()
	for pawn in [listener, walker, still, friend, sprinter, far_walker, shouter]:
		pawn.free()
	await get_tree().physics_frame


func _test_sources() -> void:
	var observer := await _make_pawn("Watcher", 1, Vector3.ZERO) # faces -Z
	var ghost := await _make_pawn("Ghost", 0, Vector3(0, 0, -4)) # in front, close
	var quiet := await _make_pawn("Quiet", 0, Vector3(4, 0, 0))
	var unseen := AIStimulusSource.new()
	unseen.name = "AIStimulusSource"
	unseen.seen = false
	ghost.add_child(unseen)
	var unheard := AIStimulusSource.new()
	unheard.name = "AIStimulusSource"
	unheard.heard = false
	quiet.add_child(unheard)
	quiet.velocity = Vector3(5, 0, 0)
	var sight: SightSense = observer.ai.sensing_manager.get_node("Sight")
	var hearing: HearingSense = observer.ai.sensing_manager.get_node("Hearing")
	var both: Array[Pawn] = [ghost, quiet]
	sight.full_pass(both, 7000)
	sight.full_pass(both, 7010)
	hearing.full_pass(both, 7000)
	hearing.full_pass(both, 7030)
	_check(observer.ai.memory.find(ghost) < 0, "a source that can't be seen isn't, even close in front")
	_check(observer.ai.memory.find(quiet) < 0, "one that can't be heard isn't, walking 4 m off")
	_check(AIStimulusSource.can_be_seen(observer) and AIStimulusSource.can_be_heard(observer), "a pawn without one is seen and heard")
	for pawn in [observer, ghost, quiet]:
		pawn.free()
	await get_tree().physics_frame


# Claude 2026-11-29 (step 8h): the team attitude table and hostility.
func _test_attitude() -> void:
	_check(TeamRegistry.is_hostile(0, 1) and TeamRegistry.is_friendly(1, 1) and not TeamRegistry.is_friendly(0, 1),
		"by default the same team is friendly, other teams hostile")
	TeamRegistry.set_attitude(1, 2, 0.0, 1.0) # team 2 is neutral to team 1, both ways
	TeamRegistry.set_attitude(1, 3, 0.0, 0.0) # team 3 is friendly to team 1
	var observer := await _make_pawn("Guard", 1, Vector3.ZERO) # faces -Z
	var neutral := await _make_pawn("Merchant", 2, Vector3(0, 0, -4)) # in front, close
	var enemy := await _make_pawn("Raider", 0, Vector3(2, 0, -6))
	var ally := await _make_pawn("Militia", 3, Vector3(-2, 0, -4))
	var memory := observer.ai.memory
	var sight: SightSense = observer.ai.sensing_manager.get_node("Sight")
	var everyone: Array[Pawn] = [neutral, enemy, ally]
	sight.full_pass(everyone, 8000)
	sight.full_pass(everyone, 8010)
	_check(memory.find(neutral) < 0 and memory.find(ally) < 0 and memory.find(enemy) >= 0, "sight notices the hostile team only")
	memory.clear()
	memory.record_sighting(enemy, 0.3, 8010, enemy.global_position)
	var row := memory.find(enemy)
	# Claude 2026-11-29 (step 10, the owner): a faction's disposition and what the pawn found by sensing are kept apart.
	_check(memory.disposition_at(row, 8010) == 0.0, "a dimly seen enemy (certainty 0.3) isn't recognised yet: disposition 0")
	memory.record_sighting(enemy, 0.3, 8011, enemy.global_position)
	_check(memory.disposition_at(row, 8011) == 1.0 and memory.hostility_at(row, 8011) == 0.0, "recognised (certainty 0.6): its faction is hostile, though it did nothing itself (hostility 0)")
	_hit(observer, neutral, 8020)
	var merchant := memory.find(neutral)
	_check(merchant >= 0 and is_equal_approx(memory.hostility_at(merchant, 8020), 1.0) and memory.disposition_at(merchant, 8020) == 0.0,
		"a neutral that hits it is noticed, and hostile to it by what it did, its faction neutral")
	_check(memory.hostility_at(merchant, 8020 + 300 + 450) < 1.0 and memory.hostility_at(merchant, 8020 + 300 + 450) > 0.3,
		"its hostility fades back towards suspicious (%.2f)" % memory.hostility_at(merchant, 8020 + 300 + 450))
	_hit(observer, ally, 8020)
	_check(memory.find(ally) < 0, "a friendly team's hit brings nothing in")
	var definition := HitDefinition.new()
	_check(not definition.allows(observer, ally, observer.team) and definition.allows(observer, neutral, observer.team)
		and definition.allows(observer, enemy, observer.team), "hits leave out friendly teams only (hits_allies off)")
	TeamRegistry.reset_attitudes()
	_check(TeamRegistry.is_hostile(1, 2), "reset: back to the defaults")
	for pawn in [observer, neutral, enemy, ally]:
		pawn.free()
	await get_tree().physics_frame


func _hit(target: Pawn, attacker: Pawn, tick: int) -> void:
	var hit := HitInfo.new()
	hit.attacker = attacker
	hit.target = target
	hit.tick = tick
	target.ability_manager.hit_arrived.emit(hit)


func _decide(pawn: Pawn, tick: int) -> void:
	pawn.ai.current_tick = tick
	pawn.ai.target_selector.update_target(tick)
	pawn.ai.state_manager.update_state(tick)
	pawn.ai.inputs.begin_decision(tick)


## A pawn with the default parts, on a team, that never senses or decides on its own.
func _make_pawn(pawn_name: String, team: int, at: Vector3) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.name = pawn_name
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	pawn.ai.decision_interval_ticks = NEVER
	pawn.ai.sensing_manager.sense_interval_ticks = NEVER
	pawn.ai.sensing_manager.refresh_interval_ticks = NEVER
	for i in 2:
		await get_tree().physics_frame
	return pawn
