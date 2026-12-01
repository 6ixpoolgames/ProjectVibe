# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for the audio bus layout (dialogue proposal 5.6): the buses load
# from default_bus_layout.tres with their sends and effects, and AudioBuses finds them, falls back to Master and sets volumes.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/audio/tests/audio_buses_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- Audio buses self-test ---")
	_test_layout()
	_test_helpers()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _test_layout() -> void:
	_check_equal(AudioServer.bus_count, 8, "eight buses load: Master, Music, SFX, Voice, UI, and the Room, Hall and Cave reverbs")
	_check(AudioServer.get_bus_effect(0, 0) is AudioEffectHardLimiter, "Master has a limiter")
	for bus in [AudioBuses.MUSIC, AudioBuses.SFX, AudioBuses.VOICE, AudioBuses.UI]:
		var index := AudioServer.get_bus_index(bus)
		_check(index > 0 and AudioServer.get_bus_send(index) == AudioBuses.MASTER, "%s exists and sends to Master" % bus)
	var music := AudioServer.get_bus_index(AudioBuses.MUSIC)
	var duck := AudioServer.get_bus_effect(music, 0) as AudioEffectCompressor
	_check(duck != null and duck.sidechain == AudioBuses.VOICE, "Music's compressor is keyed from Voice (ducking)")
	_check(not AudioServer.is_bus_effect_enabled(music, 0), "and is off by default")
	var voice := AudioServer.get_bus_index(AudioBuses.VOICE)
	_check(AudioServer.get_bus_effect(voice, 0) is AudioEffectHighPassFilter, "Voice has a high-pass")
	_check(AudioServer.get_bus_effect(voice, 1) is AudioEffectCompressor, "then a compressor")


func _test_helpers() -> void:
	_check_equal(AudioBuses.index_or_master(AudioBuses.VOICE), AudioServer.get_bus_index(AudioBuses.VOICE), "finds a bus by name")
	_check_equal(AudioBuses.index_or_master(&"Voise"), 0, "a missing bus falls back to Master (with a warning)")
	_check_equal(AudioBuses.name_or_master(&"Voise"), AudioBuses.MASTER, "by name too")
	AudioBuses.set_volume_linear(AudioBuses.SFX, 0.5)
	_check_near(AudioBuses.volume_linear(AudioBuses.SFX), 0.5, 0.001, "a volume set from 0 to 1 reads back")
	_check_near(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(AudioBuses.SFX)), -6.02, 0.01, "half is about -6 dB")
	AudioBuses.set_volume_linear(AudioBuses.SFX, 1.0)
	AudioBuses.set_muted(AudioBuses.VOICE, true)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index(AudioBuses.VOICE)), "muting a bus")
	AudioBuses.set_muted(AudioBuses.VOICE, false)
