# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for sound playback: SoundDefinition's picks, SoundManager's
# placing, culling, concurrency (steal the oldest, the farthest, or none), repeat guard, following and pooling, and PawnAudio's
# ability sounds and footsteps with the placeholder set. Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/audio/tests/sound_manager_selftest.tscn"
extends SelfTest

const PAWN_SOUNDS := "res://assets/audio/placeholder/pawn_sounds.tres"
const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn" # Claude 2026-12-06 (R2 review): a drawn pawn's ability sounds

var manager: SoundManager
var camera: Camera3D
var tone: AudioStream


func _ready() -> void:
	print("--- Sound manager self-test ---")
	var world := Node3D.new()
	add_child(world)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	manager = SoundManager.new()
	manager.name = "SoundManager"
	GameMode.add_module(manager)
	tone = _tone()
	_test_definitions()
	_test_placing()
	_test_concurrency()
	_test_repeat_guard()
	await _test_following_and_pool()
	await _test_pawn_audio()
	manager.stop_all()
	GameMode.remove_module(manager)
	# Under --fixed-fps the audio thread needs real time to drop the stopped playbacks, or they're reported leaked at exit.
	OS.delay_msec(100)
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _tone() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(22050 * 2) # a second of silence: long enough to still be playing while checked
	wav.data = data
	return wav


func _definition(fade: SoundAttenuation = null, group := &"", voices := 6) -> SoundDefinition:
	var definition := SoundDefinition.new()
	definition.streams = [tone]
	definition.attenuation = fade
	definition.group = group
	definition.max_voices = voices
	return definition


func _fade(far := 40.0) -> SoundAttenuation:
	var preset := SoundAttenuation.new()
	preset.max_distance = far
	return preset


func _test_definitions() -> void:
	var definition := SoundDefinition.new()
	var other := _tone()
	definition.streams = [tone, other]
	var random := RandomNumberGenerator.new()
	random.seed = 4
	var last := definition.pick(random)
	var repeats := 0
	for i in 40:
		var next := definition.pick(random)
		if next == last:
			repeats += 1
		last = next
	_check_equal(repeats, 0, "a definition with takes to choose from never plays the same one twice running")
	_check(SoundDefinition.new().pick(random) == null, "one with no recordings picks nothing")
	_check(definition.group_name() != _definition().group_name(), "with no group, each definition is its own")


func _test_placing() -> void:
	var definition := _definition(_fade(30.0))
	definition.bus = &"SFX"
	var id := manager.play_at(definition, Vector3(0, 0, -10))
	var player := manager.player_of(id) as AudioStreamPlayer3D
	_check(id > 0 and player != null, "a sound with an attenuation plays in the world")
	_check(player != null and player.global_position.is_equal_approx(Vector3(0, 0, -10)), "where it was asked")
	_check(player != null and is_equal_approx(player.max_distance, 30.0), "fading as its attenuation says")
	_check(player != null and player.bus == &"SFX", "on its bus")
	_check_equal(manager.play_at(definition, Vector3(0, 0, -100)), 0, "out of earshot of the listener it isn't played at all")
	var flat := manager.play(_definition(_fade()))
	_check(manager.player_of(flat) is AudioStreamPlayer, "play() plays flat, attenuation or not")
	_check(manager.player_of(manager.play_at(_definition(), Vector3(0, 0, -100))) is AudioStreamPlayer,
		"a definition with no attenuation plays flat wherever it's asked")
	manager.stop_all()
	_check_equal(manager.playing_count(), 0, "stop_all stops everything")


func _test_concurrency() -> void:
	var oldest := _definition(_fade(), &"steps", 2)
	oldest.steal = SoundDefinition.Steal.OLDEST
	var first := manager.play_at(oldest, Vector3(0, 0, -1))
	OS.delay_msec(2)
	manager.play_at(oldest, Vector3(0, 0, -2))
	OS.delay_msec(2)
	var third := manager.play_at(oldest, Vector3(0, 0, -3))
	_check(manager.playing_count(&"steps") == 2 and third > 0 and not manager.is_playing(first), "past its group's limit the oldest stops")
	manager.stop_all()
	var farthest := _definition(_fade(), &"hits", 2)
	farthest.steal = SoundDefinition.Steal.FARTHEST
	var near := manager.play_at(farthest, Vector3(0, 0, -2))
	var far := manager.play_at(farthest, Vector3(0, 0, -20))
	manager.play_at(farthest, Vector3(0, 0, -3))
	_check(manager.is_playing(near) and not manager.is_playing(far), "or the farthest from the listener")
	manager.stop_all()
	var polite := _definition(_fade(), &"barks", 1)
	polite.steal = SoundDefinition.Steal.NONE
	var kept := manager.play_at(polite, Vector3(0, 0, -2))
	_check(manager.play_at(polite, Vector3(0, 0, -2)) == 0 and manager.is_playing(kept), "or the new one isn't played")
	manager.stop_all()
	manager.max_voices = 3
	for i in 5:
		manager.play_at(_definition(_fade()), Vector3(0, 0, -2))
	_check_equal(manager.playing_count(), 3, "and never more than max_voices in all")
	manager.max_voices = 48
	manager.stop_all()


func _test_repeat_guard() -> void:
	var definition := _definition(_fade())
	definition.min_interval = 0.5
	_check(manager.play_at(definition, Vector3(0, 0, -2)) > 0, "a sound with a repeat guard plays")
	_check_equal(manager.play_at(definition, Vector3(0, 0, -2)), 0, "but not again within its interval")
	manager.stop_all()


func _test_following_and_pool() -> void:
	var walker := Node3D.new()
	add_child(walker)
	walker.global_position = Vector3(0, 0, -4)
	var id := manager.play_on(_definition(_fade()), walker)
	walker.global_position = Vector3(3, 0, -4)
	# Two frames: process_frame is sent before the frame's _process calls, so one wait resumes before the manager has moved it.
	await get_tree().process_frame
	await get_tree().process_frame
	var player := manager.player_of(id) as AudioStreamPlayer3D
	_check(player != null and player.global_position.is_equal_approx(Vector3(3, 0, -4)), "a sound played on a node follows it")
	manager.stop_all()
	var nodes := manager.get_child_count()
	for i in 3:
		manager.play_at(_definition(_fade()), Vector3(0, 0, -2))
		manager.stop_all()
	_check_equal(manager.get_child_count(), nodes, "stopped players are used again, not new ones made")
	manager.stop_all()
	walker.queue_free()


func _test_pawn_audio() -> void:
	var sounds := load(PAWN_SOUNDS) as PawnSounds
	_check(sounds != null and sounds.for_ability(&"MeleeAttack") != null and sounds.hit and sounds.death and sounds.footstep,
		"the placeholder set has swings, hits, a death and footsteps")
	if sounds == null:
		return
	var audio := PawnAudio.new()
	audio.sounds = sounds
	GameMode.add_module(audio)
	var body := Node3D.new()
	add_child(body)
	body.global_position = Vector3(0, 0, -3)
	var swing := Node.new()
	swing.name = "MeleeAttack"
	var played: Array = []
	manager.played.connect(func(_id: int, definition: SoundDefinition) -> void: played.append(definition))
	audio.play_for_ability(body, swing)
	var silent := Node.new()
	silent.name = "Walk"
	_check_equal(audio.play_for_ability(body, silent), 0, "an ability with no sound is silent")
	_check(played == [sounds.for_ability(&"MeleeAttack")], "an ability plays its sound by name")
	# Hits and deaths from state, which every machine has.
	var state := {"health": 100.0, "dead": false}
	_check(audio.state_sound(state, 80.0, false) == sounds.hit, "Health going down is a hit")
	_check(audio.state_sound(state, 80.0, false) == null, "steady Health is nothing")
	_check(audio.state_sound(state, 90.0, false) == null, "a heal isn't a hit")
	_check(audio.state_sound(state, 0.0, true) == sounds.death, "becoming dead is a death, not a hit")
	_check(audio.state_sound(state, 0.0, true) == null, "once")
	# Footsteps: a stride of ground covered at walking speed; nothing standing still or in the air.
	var entry := {"walked": 0.0}
	var steps := 0
	for i in 60:
		if audio.step(entry, 4.0 / 60.0, true, 1.0 / 60.0): # 4 m/s for a second
			steps += 1
	_check_equal(steps, int(4.0 / sounds.stride), "a footstep every stride walked")
	_check(not audio.step(entry, 0.0, true, 1.0 / 60.0) and not audio.step(entry, 1.0, false, 1.0 / 60.0), "none standing or airborne")
	# Claude 2026-12-06 (R2 review): a pawn this machine only draws doesn't run its abilities; their starts come from its loaded cues
	# (AbilityManager.ability_started_drawn), and play their sound once.
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	add_child(pawn)
	await get_tree().physics_frame
	var drawn_swing := pawn.ability_manager.get_node_or_null("MeleeAttack") as AbilityBase if pawn.ability_manager else null
	if drawn_swing:
		played.clear()
		drawn_swing.started_at = TickDriver.tick
		drawn_swing.ends_at = TickDriver.tick + 30
		pawn.ability_manager.ability_started_drawn.emit(drawn_swing)
		pawn.ability_manager.ability_started_drawn.emit(drawn_swing)
		_check(played == [sounds.for_ability(&"MeleeAttack")], "a drawn pawn's ability start plays its sound, once (%d)" % played.size())
	else:
		_check(false, "(the pawn has a MeleeAttack to start)")
	pawn.queue_free()
	for node in [swing, silent]:
		node.free()
	body.queue_free()
	manager.stop_all()
	GameMode.remove_module(audio)
