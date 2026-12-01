# Written by Claude (claude-opus-5-5), 2026-12-01: headless self-test for rooms (audio spec 3.3): AudioVolume's reverb setup and
# layer, which volume a point is in (priority where they overlap), interior settings both ways and in neither, a sound's muffling
# coming and going on its player, its player handed back clean, ambience fading in and out, and the reverb buses.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/audio/tests/audio_volume_selftest.tscn"
extends SelfTest

var manager: AudioVolumeManager
var sounds: SoundManager
var camera: Camera3D
var house: AudioVolume
var field: AudioVolume


func _ready() -> void:
	print("--- Audio volume self-test ---")
	var world := Node3D.new()
	add_child(world)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	manager = AudioVolumeManager.new()
	GameMode.add_module(manager)
	sounds = SoundManager.new()
	GameMode.add_module(sounds)
	house = _volume(world, "House", Vector3.ZERO, Vector3(8, 4, 8), 1, true)
	house.ambience = _silence(0.5)
	field = _volume(world, "Field", Vector3.ZERO, Vector3(100, 20, 100), 0, false)
	house.add_to_group(AudioVolume.AMBIENCE_GROUP) # its ambience was set after it was ready: the test adds what _ready would have
	_add_ambience_player(house)
	# Areas join the physics world on the next physics frame.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_test_setup()
	_test_volume_at()
	_test_muffling_rules()
	await _test_muffling_a_sound()
	await _test_ambience()
	_test_buses()
	sounds.stop_all()
	GameMode.remove_module(sounds)
	GameMode.remove_module(manager)
	OS.delay_msec(100) # under --fixed-fps the audio thread needs real time to drop stopped playbacks
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _volume(parent: Node, volume_name: String, at: Vector3, size: Vector3, volume_priority: int, muffles: bool) -> AudioVolume:
	var volume := AudioVolume.new()
	volume.name = volume_name
	volume.priority = volume_priority
	volume.interior = muffles
	volume.reverb = AudioVolume.Reverb.ROOM if muffles else AudioVolume.Reverb.NONE
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	volume.add_child(shape)
	volume.position = at
	parent.add_child(volume)
	return volume


func _add_ambience_player(volume: AudioVolume) -> void:
	volume.ambience_player = AudioStreamPlayer.new()
	volume.ambience_player.stream = volume.ambience
	volume.ambience_player.volume_db = -80.0
	volume.add_child(volume.ambience_player)


func _silence(seconds: float) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(int(22050 * seconds) * 2)
	wav.data = data
	return wav


func _test_setup() -> void:
	_check(house.reverb_bus_enabled and house.reverb_bus_name == AudioBuses.ROOM, "a volume with Room reverb sends to the Room bus")
	_check(not field.reverb_bus_enabled, "one with none sends nowhere")
	_check(house.collision_layer == 1 << (AudioVolume.LAYER - 1) and house.collision_mask == 0 and not house.monitoring,
		"volumes sit on their own layer, watching nothing")


func _test_volume_at() -> void:
	_check(manager.volume_at(Vector3(0, 1, 0)) == house, "inside both, the higher priority counts")
	_check(manager.volume_at(Vector3(20, 1, 0)) == field, "outside the house, the field")
	_check(manager.volume_at(Vector3(500, 1, 0)) == null, "outside every volume, none")


func _test_muffling_rules() -> void:
	var out_from_in := AudioVolumeManager.muffling(field, house)
	_check(out_from_in == Vector2(house.outside_heard_inside_db, house.outside_heard_inside_cutoff_hz), "a sound outside heard from inside: the house's outside settings")
	var in_from_out := AudioVolumeManager.muffling(house, field)
	_check(in_from_out == Vector2(house.inside_heard_outside_db, house.inside_heard_outside_cutoff_hz), "a sound inside heard from outside: its inside settings")
	_check(AudioVolumeManager.muffling(house, house) == Vector2.ZERO, "the same place: clear")
	_check(AudioVolumeManager.muffling(field, null) == Vector2.ZERO, "an open space muffles nothing")


func _test_muffling_a_sound() -> void:
	camera.global_position = Vector3(0, 1.5, 0) # inside the house
	var sound := _definition()
	var id := sounds.play_at(sound, Vector3(20, 1, 0)) # outside it
	var player := sounds.player_of(id) as AudioStreamPlayer3D
	var dry_cutoff := player.attenuation_filter_cutoff_hz
	var dry_volume := player.volume_db
	for i in 40:
		await get_tree().physics_frame
	_check(manager.listener_volume == house, "the listener is found in the house")
	_check_near(player.volume_db, dry_volume + house.outside_heard_inside_db, 0.05, "a sound outside, heard from inside, is quieter")
	_check(player.attenuation_filter_cutoff_hz <= house.outside_heard_inside_cutoff_hz + 0.5, "and muffled")
	camera.global_position = Vector3(20, 1.5, 0) # step outside, beside it
	for i in 40:
		await get_tree().physics_frame
	_check_near(player.volume_db, dry_volume, 0.05, "outside with it: its own volume again")
	_check_near(player.attenuation_filter_cutoff_hz, dry_cutoff, 0.5, "and its own filter")
	sounds.stop(id)
	_check(not player.has_meta(&"_audio_volume_db"), "a player handed back is clean for its next sound")
	# A game's own player that heeds volumes and plays again: its volume comes back each time, not lower and lower.
	var own := AudioStreamPlayer3D.new()
	own.stream = _silence(0.15)
	own.volume_db = -3.0
	camera.get_parent().add_child(own)
	AudioVolume.heed(own)
	own.global_position = Vector3(20, 1, 0)
	camera.global_position = Vector3(0, 1.5, 0) # inside: it's muffled
	var while_playing: Array[float] = []
	for round in 3:
		own.play()
		for i in 30:
			await get_tree().physics_frame
		while_playing.append(own.volume_db)
		# Until it's done: the audio runs in real time, faster than the test's frames.
		while own.playing:
			OS.delay_msec(20)
			await get_tree().physics_frame
		await get_tree().physics_frame
	_check(while_playing.all(func(db: float) -> bool: return is_equal_approx(snappedf(db, 0.01), -11.0)),
		"a game's own player muffled each time it plays is muffled once, not more each time (%s)" % [while_playing])
	_check_near(own.volume_db, -3.0, 0.05, "and between plays it's back to its own volume")
	own.queue_free()


func _test_ambience() -> void:
	camera.global_position = Vector3(0, 1.5, 0)
	house.ambience_fade_seconds = 0.2
	for i in 30:
		await get_tree().physics_frame
	_check(house.ambience_player.playing and house.ambience_player.volume_db > house.ambience_volume_db - 1.0, "inside, the ambience fades in")
	camera.global_position = Vector3(20, 1.5, 0)
	for i in 30:
		await get_tree().physics_frame
	_check(not house.ambience_player.playing, "outside, it fades out and stops")


func _test_buses() -> void:
	for bus in [AudioBuses.ROOM, AudioBuses.HALL, AudioBuses.CAVE]:
		var index := AudioServer.get_bus_index(bus)
		_check(index >= 0 and AudioServer.get_bus_effect(index, 0) is AudioEffectReverb and is_zero_approx((AudioServer.get_bus_effect(index, 0) as AudioEffectReverb).dry),
			"the %s bus is a wet-only reverb" % bus)


func _definition() -> SoundDefinition:
	var definition := SoundDefinition.new()
	definition.streams = [_silence(3.0)]
	definition.attenuation = SoundAttenuation.new()
	definition.attenuation.max_distance = 100.0
	definition.volume_jitter_db = 0.0
	return definition
