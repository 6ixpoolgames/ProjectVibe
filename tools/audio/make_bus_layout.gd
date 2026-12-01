# Written by Claude (claude-opus-5-5), 2026-11-30: writes the project's audio bus layout, res://default_bus_layout.tres (dialogue
# proposal 5.6). Run once with the editor closed; after that the file is edited in the editor's Audio panel like any other, and this
# script only rebuilds it from scratch (it overwrites the file, losing edits made in the panel):
#   godot --headless --path . --script res://tools/audio/make_bus_layout.gd
# What each bus is for: assets/scripts/audio/README.md.
extends SceneTree

const LAYOUT_PATH := "res://default_bus_layout.tres"


func _init() -> void:
	# Start from Master alone, with nothing on it.
	while AudioServer.bus_count > 1:
		AudioServer.remove_bus(AudioServer.bus_count - 1)
	while AudioServer.get_bus_effect_count(0) > 0:
		AudioServer.remove_bus_effect(0, 0)
	AudioServer.set_bus_volume_db(0, 0.0)

	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.3
	AudioServer.add_bus_effect(0, limiter)

	var music := _add_bus(&"Music")
	# Ducking: the music dips while the Voice bus is loud. Off until a game wants it.
	var duck := AudioEffectCompressor.new()
	duck.sidechain = &"Voice"
	duck.threshold = -30.0
	duck.ratio = 4.0
	duck.attack_us = 20000.0
	duck.release_ms = 400.0
	AudioServer.add_bus_effect(music, duck)
	AudioServer.set_bus_effect_enabled(music, 0, false)

	_add_bus(&"SFX")

	var voice := _add_bus(&"Voice")
	var high_pass := AudioEffectHighPassFilter.new()
	high_pass.cutoff_hz = 80.0
	AudioServer.add_bus_effect(voice, high_pass)
	var compressor := AudioEffectCompressor.new()
	compressor.threshold = -18.0
	compressor.ratio = 3.0
	compressor.attack_us = 10000.0
	compressor.release_ms = 150.0
	AudioServer.add_bus_effect(voice, compressor)

	_add_bus(&"UI")

	# Reverb: shared buses sounds send a share to inside an AudioVolume (Godot's area reverb), wet only, so the dry sound stays on
	# its own bus and its volume setting. Three spaces: a room, a hall, a cave.
	_add_reverb(&"Room", 0.35, 0.55, 15.0, 0.55)
	_add_reverb(&"Hall", 0.8, 0.35, 45.0, 0.6)
	_add_reverb(&"Cave", 0.92, 0.15, 70.0, 0.65)

	var error := ResourceSaver.save(AudioServer.generate_bus_layout(), LAYOUT_PATH)
	print("make_bus_layout: %s %s (%d buses)" % ["wrote" if error == OK else "FAILED to write", LAYOUT_PATH, AudioServer.bus_count])
	quit(0 if error == OK else 1)


func _add_reverb(bus_name: StringName, room_size: float, damping: float, predelay_ms: float, wet: float) -> void:
	var index := _add_bus(bus_name)
	var reverb := AudioEffectReverb.new()
	reverb.room_size = room_size
	reverb.damping = damping
	reverb.predelay_msec = predelay_ms
	reverb.dry = 0.0
	reverb.wet = wet
	AudioServer.add_bus_effect(index, reverb)


func _add_bus(bus_name: StringName) -> int:
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, &"Master")
	return index
