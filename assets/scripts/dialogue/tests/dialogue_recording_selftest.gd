# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for dialogue step 5 (docs/dialogue/DIALOGUE_PROPOSAL.md, recorded
# voices). Until the owner's recordings arrive it makes stand-ins: held vowels and beeps as WAV files in every format the importer
# reads (16, 24 and 32-bit, float, mono and stereo, 22.05 to 48 kHz), with silence around them. It checks the import (pitch, trim,
# level, a seamless loop, missing and broken files), then both recorded sources: held tones at the right pitch, beeps picked by the
# word and lasting their own length, the fallback to the synthesizer, and no overlaps in a box.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/dialogue/tests/dialogue_recording_selftest.tscn"
extends SelfTest

const FOLDER := "user://dialogue_recording_selftest"
const RATE := 22050.0
const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"


func _ready() -> void:
	print("--- Dialogue recording self-test ---")
	_make_stand_ins()
	_test_import()
	_test_broken_files()
	var recording := VoiceRecordingImporter.import_character(FOLDER, "tester")
	_test_held_tones(recording)
	_test_beeps(recording)
	_test_fallback()
	_test_in_box(recording)
	await get_tree().process_frame
	OS.delay_msec(150)
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


# A held vowel or a beep: harmonics of `pitch` (weights give the vowel's colour), with silence before and after.
func _tone(pitch: float, rate: float, seconds: float, harmonics: Array, decay := 0.0) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	var silence := roundi(0.15 * rate)
	var count := roundi(seconds * rate)
	samples.resize(silence + count + silence)
	for i in count:
		var t := i / rate
		var value := 0.0
		for h in harmonics.size():
			value += harmonics[h] * sin(TAU * pitch * (h + 1) * t)
		var envelope := minf(1.0, t / 0.02) * (exp(-t * decay) if decay > 0.0 else minf(1.0, (seconds - t) / 0.05))
		samples[silence + i] = value * envelope * 0.4
	return samples


# Writes `samples` as a WAV file: bits 16, 24 or 32, float or not, and as stereo (the same in both channels) if asked.
func _write_wav(path: String, samples: PackedFloat32Array, rate: int, bits: int, is_float := false, stereo := false) -> void:
	var channels := 2 if stereo else 1
	var step := bits / 8
	var data := PackedByteArray()
	data.resize(samples.size() * step * channels)
	for i in samples.size():
		for c in channels:
			var at := (i * channels + c) * step
			var value := clampf(samples[i], -1.0, 1.0)
			if is_float:
				data.encode_float(at, value)
			elif bits == 16:
				data.encode_s16(at, roundi(value * 32767.0))
			elif bits == 24:
				var whole := roundi(value * 8388607.0) & 0xFFFFFF
				data[at] = whole & 0xFF
				data[at + 1] = (whole >> 8) & 0xFF
				data[at + 2] = (whole >> 16) & 0xFF
			else:
				data.encode_s32(at, roundi(value * 2147483647.0))
	var header := PackedByteArray()
	header.resize(44)
	header.encode_u32(0, 0x46464952) # "RIFF"
	header.encode_u32(4, 36 + data.size())
	header.encode_u32(8, 0x45564157) # "WAVE"
	header.encode_u32(12, 0x20746d66) # "fmt "
	header.encode_u32(16, 16)
	header.encode_u16(20, 3 if is_float else 1)
	header.encode_u16(22, channels)
	header.encode_u32(24, rate)
	header.encode_u32(28, rate * channels * step)
	header.encode_u16(32, channels * step)
	header.encode_u16(34, bits)
	header.encode_u32(36, 0x61746164) # "data"
	header.encode_u32(40, data.size())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(header)
	file.store_buffer(data)
	file.close()


func _make_stand_ins() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	_write_wav(FOLDER.path_join("tester_aah.wav"), _tone(200.0, 44100.0, 1.5, [1.0, 0.8, 0.6, 0.3], 0.0), 44100, 16, false, true)
	_write_wav(FOLDER.path_join("tester_eeh.wav"), _tone(200.0, 48000.0, 1.5, [1.0, 0.2, 0.1, 0.5], 0.0), 48000, 24)
	_write_wav(FOLDER.path_join("tester_ooh.wav"), _tone(200.0, 22050.0, 1.5, [1.0, 0.4], 0.0), 22050, 32, true)
	_write_wav(FOLDER.path_join("tester_beep1.wav"), _tone(300.0, 44100.0, 0.15, [1.0, 0.5], 12.0), 44100, 16)
	_write_wav(FOLDER.path_join("tester_beep2.wav"), _tone(320.0, 44100.0, 0.2, [1.0, 0.3, 0.3], 10.0), 44100, 32)
	_write_wav(FOLDER.path_join("tester_beep3.wav"), _tone(280.0, 44100.0, 0.12, [1.0], 14.0), 44100, 16, false, true)


func _rms(samples: PackedFloat32Array, from := 0, to := -1) -> float:
	var end := samples.size() if to < 0 else mini(to, samples.size())
	var total := 0.0
	for i in range(from, end):
		total += samples[i] * samples[i]
	return sqrt(total / maxf(end - from, 1.0))


func _test_import() -> void:
	var raw := VoiceRecordingImporter.read_wav(FOLDER.path_join("tester_aah.wav"), RATE)
	_check_near(raw.size() / RATE, 1.8, 0.01, "a 44.1 kHz stereo 16-bit file reads as mono at 22.05 kHz, its length kept")
	_check_near(VoiceRecordingImporter.measure_pitch(raw, RATE), 200.0, 3.0, "its pitch measures 200 Hz")
	var trimmed := VoiceRecordingImporter.trim(raw)
	_check(trimmed.size() < raw.size() - roundi(0.25 * RATE), "trimming takes off the silence at both ends")
	var recording := VoiceRecordingImporter.import_character(FOLDER, "tester")
	_check(recording != null and recording.vowel_loops.size() == 3 and recording.beeps.size() == 3, "three vowels and three beeps import")
	for key in recording.vowel_loops:
		var loop: PackedFloat32Array = recording.vowel_loops[key]
		_check_near(recording.vowel_pitches[key], 200.0, 3.0, "vowel %s measures 200 Hz (16, 24-bit and float files)" % key)
		_check_near(_rms(loop), VoiceRecordingImporter.TARGET_RMS, 0.03, "vowel %s is levelled" % key)
		# The seam: the jump from the loop's last sample to its first is no bigger than an ordinary step inside it.
		var largest_step := 0.0
		for i in range(1, loop.size()):
			largest_step = maxf(largest_step, absf(loop[i] - loop[i - 1]))
		_check(absf(loop[0] - loop[loop.size() - 1]) <= largest_step * 1.05, "vowel %s loops with no jump at its seam" % key)
	var beep_pitches := [300.0, 320.0, 280.0]
	for i in 3:
		_check_near(recording.beep_pitches[i], beep_pitches[i], 6.0, "beep %d measures %d Hz" % [i + 1, beep_pitches[i]])
		_check(recording.beeps[i].size() < roundi(0.25 * RATE), "beep %d is trimmed" % (i + 1))
	_check_equal(recording.vowel_key_for("o"), &"a", "o plays the aah")
	_check_equal(recording.vowel_key_for("i"), &"e", "i plays the eeh")
	_check_equal(recording.vowel_key_for("u"), &"u", "u plays the ooh")


func _test_broken_files() -> void:
	var file := FileAccess.open(FOLDER.path_join("broken_aah.wav"), FileAccess.WRITE)
	file.store_string("not a wav file at all")
	file.close()
	_write_wav(FOLDER.path_join("broken_beep1.wav"), PackedFloat32Array([0.0, 0.0, 0.0]), 22050, 16)
	_check(VoiceRecordingImporter.import_character(FOLDER, "broken") == null, "a character with only broken files imports as nothing (with warnings)")
	_check(VoiceRecordingImporter.import_character(FOLDER, "nobody") == null, "a character with no files imports as nothing")
	var only_beeps := VoiceRecordingImporter.import_character(FOLDER, "tester")
	_check(only_beeps.has_vowels() and only_beeps.has_beeps(), "the good character still imports beside them")


func _events(text: String, profile: VoiceProfile) -> Array[VoiceEvent]:
	var parsed := DialogueMarkup.parse(text)
	var settings := DialogueRevealSettings.new()
	settings.characters_per_second = 20.0
	return VoiceScheduler.schedule_events(SyllableSplitter.split(parsed), RevealSchedule.build(parsed, settings), profile)


func _profile(recording: VoiceRecording, source: VoiceProfile.Source) -> VoiceProfile:
	var profile := VoiceProfile.new()
	profile.source = source
	profile.recording = recording
	return profile


func _test_held_tones(recording: VoiceRecording) -> void:
	var profile := _profile(recording, VoiceProfile.Source.HELD_TONES)
	_check_equal(profile.source_in_use(), VoiceProfile.Source.HELD_TONES, "a profile with held vowels plays them")
	var frames := VoiceSynth.render_events(_events("Hello there, how are you?", profile), profile)
	var peak := 0.0
	for frame in frames:
		peak = maxf(peak, absf(frame.x))
	_check(peak > 0.05 and peak <= 1.0, "held tones make sound and don't clip (peak %.2f)" % peak)
	_check_equal(VoiceSynth.render_events(_events("Hello there, how are you?", profile), profile), frames, "the same line renders the same frames")
	# A plain held "aah" at 250 Hz, no consonants or filters: what comes out should be at 250 Hz.
	var plain := _profile(recording, VoiceProfile.Source.HELD_TONES)
	plain.consonant_strength = 0.0
	plain.formant_strength = 0.0
	plain.vibrato_depth = 0.0
	plain.syllable_fall = 0.0
	plain.jitter = 0.0
	var event := VoiceEvent.new()
	event.syllable = SyllableSplitter.split(DialogueMarkup.parse("ah"))[0]
	event.duration = 0.5
	event.pitch_hz = 250.0
	var tone := VoiceSynth.render_events([event] as Array[VoiceEvent], plain)
	var mono := PackedFloat32Array()
	for frame in tone:
		mono.append(frame.x)
	_check_near(VoiceRecordingImporter.measure_pitch(mono, RATE), 250.0, 4.0, "a 200 Hz recording plays at the event's 250 Hz")
	var hissing := VoiceSynth.render_events(_events("sister", profile), profile)
	var bare := _profile(recording, VoiceProfile.Source.HELD_TONES)
	bare.consonant_strength = 0.0
	_check(hissing != VoiceSynth.render_events(_events("sister", bare), bare), "consonant gestures shape the recorded tone too")


func _test_beeps(recording: VoiceRecording) -> void:
	var profile := _profile(recording, VoiceProfile.Source.BEEPS)
	var events := _events("Hello there hello", profile)
	_check_equal(events[0].variant, events[3].variant, "the same word gets the same beep")
	var variants := {}
	for event in _events("one two three four five six seven eight nine ten", profile):
		variants[event.variant] = true
	_check(variants.size() >= 2, "different words get different beeps (%d of 3 used)" % variants.size())
	var event := events[0]
	var beep: PackedFloat32Array = recording.beeps[event.variant]
	var natural := beep.size() / RATE / (event.pitch_hz / recording.beep_pitches[event.variant])
	_check(event.duration <= natural + 0.001, "a beep lasts no longer than its own length at its pitch")
	var frames := VoiceSynth.render_events(events, profile)
	var peak := 0.0
	for frame in frames:
		peak = maxf(peak, absf(frame.x))
	_check(peak > 0.05 and peak <= 1.0, "beeps make sound and don't clip (peak %.2f)" % peak)


func _test_fallback() -> void:
	var held := _profile(null, VoiceProfile.Source.HELD_TONES)
	_check_equal(held.source_in_use(), VoiceProfile.Source.SYNTH, "held tones with no recording fall back to the synthesizer (with a warning)")
	var empty := VoiceRecording.new()
	var beeps := _profile(empty, VoiceProfile.Source.BEEPS)
	_check_equal(beeps.source_in_use(), VoiceProfile.Source.SYNTH, "beeps with a recording that has none fall back too")
	var frames := VoiceSynth.render_events(_events("still talking", beeps), beeps)
	_check(frames.size() > 0, "and still speak")


func _test_in_box(recording: VoiceRecording) -> void:
	for source in [VoiceProfile.Source.HELD_TONES, VoiceProfile.Source.BEEPS]:
		var box: DialogueBox = load(BOX_SCENE).instantiate()
		add_child(box)
		box.set_process(false)
		box.voice.set_process(false)
		box.revealer.player_settings = DialoguePlayerSettings.new()
		var speaker := DialogueSpeaker.make("Tester")
		speaker.voice = _profile(recording, source)
		var spans: Array[Vector2i] = []
		box.voice.syllable_started.connect(func(_event: VoiceEvent, start: int, end: int) -> void: spans.append(Vector2i(start, end)))
		box.show_line(DialogueLine.make("Well hello there, my friend. Shall we walk by the river today, or not?", speaker))
		for i in 240:
			box.advance_time(1.0 / 60.0)
			box.voice.schedule_notes(1.0 / 60.0, box.voice.synth.frame)
			box.voice.synth.render(roundi(RATE / 60.0))
			if i == 60:
				box.press_advance()
		var bad := 0
		for i in range(1, spans.size()):
			if spans[i].x < spans[i - 1].y:
				bad += 1
		_check(spans.size() >= 3 and bad == 0, "%s in a box, held to fast-forward: %d syllables, none overlapping" % [
			VoiceProfile.Source.keys()[source], spans.size()])
		box.queue_free()
