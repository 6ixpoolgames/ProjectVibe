# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for dialogue step 4 (docs/dialogue/DIALOGUE_PROPOSAL.md 5): the
# synthesizer's sound (repeatable, never clipping, silent between syllables, consonants and vowels changing it), its one note at a
# time and its fade-out; and the dialogue voice in a box, driven by hand, never overlapping through a normal line, a skip,
# fast-forward and a new line. Also prints what the synthesizer costs.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/dialogue/tests/dialogue_synth_selftest.tscn"
extends SelfTest

const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"
const RATE := 22050.0


func _ready() -> void:
	print("--- Dialogue synth self-test ---")
	_test_render()
	_test_flow()
	_test_one_note_at_a_time()
	_test_fade_out()
	_test_voice_in_box()
	_test_reschedule()
	_test_silent_speakers()
	_test_voice_in_the_world()
	_report_cost()
	await _let_audio_settle()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _events(text: String, profile: VoiceProfile, per_second := 40.0) -> Array[VoiceEvent]:
	var parsed := DialogueMarkup.parse(text)
	var settings := DialogueRevealSettings.new()
	settings.characters_per_second = per_second
	return VoiceScheduler.schedule_events(SyllableSplitter.split(parsed), RevealSchedule.build(parsed, settings), profile)


func _peak(frames: PackedVector2Array, from := 0, to := -1) -> float:
	var peak := 0.0
	for i in range(from, frames.size() if to < 0 else mini(to, frames.size())):
		peak = maxf(peak, absf(frames[i].x))
	return peak


func _rms(frames: PackedVector2Array) -> float:
	var total := 0.0
	for frame in frames:
		total += frame.x * frame.x
	return sqrt(total / maxf(frames.size(), 1.0))


func _test_render() -> void:
	var profile := VoiceProfile.new()
	var events := _events("Hello there, how are you today?", profile)
	var frames := VoiceSynth.render_events(events, profile)
	_check(frames.size() > RATE * 0.5, "a line renders to over half a second of sound")
	_check(_peak(frames) > 0.05 and _peak(frames) <= 1.0, "it's audible and never clips (peak %.2f)" % _peak(frames))
	_check_equal(VoiceSynth.render_events(events, profile), frames, "the same line renders the same frames")
	var first_end := roundi((events[0].start + events[0].duration) * RATE)
	var second_start := roundi(events[1].start * RATE)
	if second_start - first_end > 4:
		_check_near(_peak(frames, first_end + 1, second_start), 0.0, 0.00001, "silent between two syllables")
	var loud := VoiceProfile.new()
	loud.volume_db = 12.0
	loud.caps_loudness = 3.0
	_check(_peak(VoiceSynth.render_events(_events("HELLO THERE!", loud), loud)) <= 1.0, "even loud, shouted and +12 dB it doesn't clip")
	for waveform in VoiceProfile.Waveform.values():
		var shaped := VoiceProfile.new()
		shaped.waveform = waveform
		_check(_rms(VoiceSynth.render_events(_events("banana", shaped), shaped)) > 0.005, "waveform %d makes sound" % waveform)
	var beeps := VoiceProfile.new()
	beeps.consonant_strength = 0.0
	beeps.formant_strength = 0.0
	var plain := VoiceSynth.render_events(_events("sister", beeps), beeps)
	var full := VoiceSynth.render_events(_events("sister", profile), profile)
	_check(plain != full, "consonants and vowels change the sound")
	var hissy := VoiceProfile.new()
	hissy.noise_mix = 1.0
	_check(VoiceSynth.render_events(_events("sister", hissy), hissy) != full, "noise mix changes the hiss")
	_check(_rms(VoiceSynth.render_events(_events("hmm", profile), profile)) > 0.002, "a word with no vowel hums")


# Legato: a word's joined syllables sound as one, with no dip to silence where one note hands over to the next; glides and the
# wander stay deterministic.
func _test_flow() -> void:
	var joined := VoiceProfile.new()
	joined.consonant_strength = 0.0
	var events := _events("banana", joined, 10.0)
	var frames := VoiceSynth.render_events(events, joined)
	var lowest := 1.0
	for e in range(1, events.size()):
		var at := roundi(events[e].start * RATE)
		lowest = minf(lowest, _peak(frames, at - 40, at + 40))
	_check(events.size() > 1 and lowest > 0.02, "joined syllables don't dip to silence where they meet (quietest %.3f)" % lowest)
	var apart := joined.duplicate() as VoiceProfile
	apart.legato = 0.0
	apart.stress_length = 1.0
	var apart_events := _events("banana", apart, 10.0)
	var apart_frames := VoiceSynth.render_events(apart_events, apart)
	var at_gap := roundi(apart_events[1].start * RATE)
	_check_near(_peak(apart_frames, at_gap - 30, at_gap - 1), 0.0, 0.00001, "without legato, the same syllables stand apart")
	_check_equal(VoiceSynth.render_events(events, joined), frames, "glide, jitter and shimmer render the same frames every time")
	var steady := joined.duplicate() as VoiceProfile
	steady.jitter = 0.0
	steady.shimmer = 0.0
	_check(VoiceSynth.render_events(events, steady) != frames, "jitter and shimmer change the sound")


func _test_one_note_at_a_time() -> void:
	var synth := VoiceSynth.new()
	var event := _events("ba", synth.profile)[0]
	var first := synth.add_note(event, 0, 0.1)
	var second := synth.add_note(event, 1000, 0.1)
	_check(second.x >= first.y, "a note asked to start during another waits for it to end")
	synth.render(5000)
	var late := synth.add_note(event, 100, 0.1)
	_check_equal(late.x, 5000, "a note can't start in frames already rendered")


func _test_fade_out() -> void:
	var synth := VoiceSynth.new()
	var event := _events("baaa", synth.profile)[0]
	synth.add_note(event, 0, 0.5)
	synth.add_note(event, roundi(0.6 * RATE), 0.2)
	var before := synth.render(2205)
	_check(_peak(before) > 0.01, "sounding before the fade")
	synth.fade_out()
	var after := synth.render(roundi(1.0 * RATE))
	var fade_frames := roundi(VoiceSynth.FADE_SECONDS * RATE)
	_check_near(_peak(after, fade_frames), 0.0, 0.00001, "silent after the fade, and the waiting note dropped")
	_check(not synth.is_busy(), "nothing left queued")


# A box with its voice, both driven by hand: each step moves the box on, lets the voice queue notes as if the frame being heard were
# the last rendered, and renders that step's frames.
class Rig:
	var box: DialogueBox
	var voice: DialogueVoice
	var spans: Array[Vector2i] = []
	var frames := PackedVector2Array()

	func step(seconds: float) -> void:
		box.advance_time(seconds)
		voice.schedule_notes(seconds, voice.synth.frame)
		frames.append_array(voice.synth.render(roundi(seconds * voice.mix_rate)))

	func run(seconds: float, frame_seconds := 1.0 / 60.0) -> void:
		var elapsed := 0.0
		while elapsed < seconds:
			step(frame_seconds)
			elapsed += frame_seconds


func _rig(profile: VoiceProfile) -> Rig:
	var rig := Rig.new()
	rig.box = load(BOX_SCENE).instantiate()
	add_child(rig.box)
	rig.box.set_process(false)
	rig.voice = rig.box.voice
	rig.voice.set_process(false)
	rig.box.revealer.player_settings = DialoguePlayerSettings.new()
	var speaker := DialogueSpeaker.make("Test")
	speaker.voice = profile
	rig.box.set_meta(&"speaker", speaker)
	rig.voice.syllable_started.connect(func(_event: VoiceEvent, start: int, end: int) -> void: rig.spans.append(Vector2i(start, end)))
	return rig


# The voice from a speaker in the world: a placed player at its mouth, fading with the voice preset, quieter behind; flat again
# with no speaker. Decided as each line starts.
func _test_voice_in_the_world() -> void:
	var rig := _rig(VoiceProfile.new())
	var speaker := Node3D.new()
	add_child(speaker)
	speaker.global_position = Vector3(4, 0, -2)
	rig.box.voice.speaker_node = speaker
	rig.box.show_line(_line(rig, "Over here."))
	var voice := rig.box.voice
	var spatial := voice.player as AudioStreamPlayer3D
	_check(voice.is_placed() and spatial != null, "with a speaker node, the voice plays from the world")
	_check(spatial != null and spatial.global_position.is_equal_approx(Vector3(4, 1.6, -2)), "at the speaker's mouth")
	var preset := load(DialogueVoice.VOICE_ATTENUATION) as SoundAttenuation
	_check(spatial != null and preset != null and is_equal_approx(spatial.max_distance, preset.max_distance), "fading as the voice preset says")
	_check(spatial != null and spatial.emission_angle_enabled, "quieter from behind")
	voice.speaker_node = null
	rig.box.show_line(_line(rig, "And now the narrator."))
	_check(not voice.is_placed() and voice.player is AudioStreamPlayer, "with none, flat again, from the next line")
	speaker.queue_free()
	rig.box.queue_free()


func _line(rig: Rig, text: String) -> DialogueLine:
	return DialogueLine.make(text, rig.box.get_meta(&"speaker"))


func _no_overlaps(spans: Array[Vector2i], min_gap: int, what: String) -> void:
	var bad := 0
	for i in range(1, spans.size()):
		if spans[i].x < spans[i - 1].y or spans[i].x - spans[i - 1].x < min_gap:
			bad += 1
	_check(bad == 0 and spans.size() > 0, "%s: %d syllables, none overlapping or closer than the cap (%d bad)" % [what, spans.size(), bad])


func _test_voice_in_box() -> void:
	var profile := VoiceProfile.new()
	var min_gap := roundi(RATE / profile.max_syllables_per_second)
	var text := "Well hello there, my friend. It is a fine day for a long walk by the river, is it not?"

	var normal := _rig(profile)
	normal.box.show_line(_line(normal, text))
	normal.run(4.0)
	_no_overlaps(normal.spans, min_gap, "a line played through")
	_check(normal.spans.size() >= 12, "most of its syllables sound (%d of %d events)" % [normal.spans.size(), normal.voice.events.size()])

	var skipped := _rig(profile)
	skipped.box.show_line(_line(skipped, text))
	skipped.run(0.5)
	var spans_before := skipped.spans.size()
	skipped.box.press_advance()
	skipped.box.release_advance()
	var skip_frame := skipped.voice.synth.frame
	skipped.run(1.5)
	_check(not skipped.box.revealer.is_revealing(), "the tap skipped to the end of the line")
	_check_equal(skipped.spans.size(), spans_before, "no syllable starts after a skip")
	var fade := roundi(VoiceSynth.FADE_SECONDS * RATE)
	_check_near(_peak(skipped.frames, skip_frame + fade + 1), 0.0, 0.00001, "and the voice is silent once the fade is done")

	var forwarded := _rig(profile)
	forwarded.box.show_line(_line(forwarded, text))
	forwarded.run(0.2)
	forwarded.box.press_advance()
	forwarded.run(1.5)
	_check(forwarded.box.revealer.clock_speed > 1.0 or not forwarded.box.revealer.is_revealing(), "holding fast-forwards")
	_no_overlaps(forwarded.spans, min_gap, "fast-forwarded")
	forwarded.box.release_advance()

	var slow_frames := _rig(profile)
	slow_frames.box.show_line(_line(slow_frames, text))
	slow_frames.run(4.0, 0.1)
	_no_overlaps(slow_frames.spans, min_gap, "at 10 frames a second")

	var next_line := _rig(profile)
	next_line.box.show_lines([_line(next_line, "Ah."), _line(next_line, "Oh, hello again there.")] as Array[DialogueLine])
	next_line.box.auto_advance_after = 0.01
	var finished := [0]
	next_line.box.line_finished.connect(func(_line: DialogueLine) -> void: finished[0] += 1)
	next_line.run(2.0)
	_check_equal(finished[0], 2, "the box played both lines")
	_no_overlaps(next_line.spans, min_gap, "across two lines")
	for rig in [normal, skipped, forwarded, slow_frames, next_line]:
		rig.box.queue_free()


func _test_reschedule() -> void:
	var profile := VoiceProfile.new()
	var rig := _rig(profile)
	rig.box.show_line(_line(rig, "Well hello there, my friend. It is a fine day for a long walk by the river."))
	rig.run(0.5)
	var clock := rig.box.revealer.clock
	var before := rig.voice.events.duplicate()
	profile.base_pitch_hz *= 2.0
	rig.voice.reschedule()
	var later: Array[VoiceEvent] = []
	for event in rig.voice.events:
		if event.start > clock:
			later.append(event)
	var old_pitch := 0.0
	for event in before:
		if event.start > clock:
			old_pitch = event.pitch_hz
			break
	_check(not later.is_empty() and later[0].pitch_hz > old_pitch * 1.9, "a profile change mid-line re-plans the rest of the line (%d Hz to %d Hz)" % [old_pitch, later[0].pitch_hz if not later.is_empty() else 0])
	var spans_before := rig.spans.size()
	rig.run(3.0)
	_check(rig.spans.size() > spans_before, "and the line goes on in the new voice")
	_no_overlaps(rig.spans, roundi(RATE / profile.max_syllables_per_second), "re-planned mid-line")
	rig.box.queue_free()


func _test_silent_speakers() -> void:
	var rig := _rig(VoiceProfile.new())
	var speaker: DialogueSpeaker = rig.box.get_meta(&"speaker")
	speaker.has_voice = false
	rig.box.show_line(_line(rig, "Nothing to hear here."))
	rig.run(1.0)
	_check(rig.spans.is_empty(), "a speaker with the voice off is silent")
	speaker.has_voice = true
	rig.box.revealer.player_settings.voice_on = false
	rig.box.show_line(_line(rig, "Nor here."))
	rig.run(1.0)
	_check(rig.spans.is_empty(), "so is any speaker with the player's voice setting off")
	rig.box.revealer.player_settings.voice_on = true
	rig.box.show_line(DialogueLine.make("No speaker, no voice."))
	rig.run(1.0)
	_check(rig.spans.is_empty(), "and a line with no speaker")
	rig.box.queue_free()


func _report_cost() -> void:
	var profile := VoiceProfile.new()
	var events := _events("Testing, testing: one two three. She sells sea shells by the sea shore!", profile)
	var started := Time.get_ticks_usec()
	var frames := VoiceSynth.render_events(events, profile)
	var spent := Time.get_ticks_usec() - started
	var seconds := frames.size() / RATE
	print("  note: rendering %.2f s of voice took %.1f ms: %.1f%% of one core while speaking" % [seconds, spent / 1000.0,
		spent / 10000.0 / seconds])


# The audio server lets a stopped stream's playback go on its next mix, on its own thread in real time. With --fixed-fps, frames
# pass far faster than that, so the boxes freed above need real time, or their playbacks are reported leaked at exit.
func _let_audio_settle() -> void:
	await get_tree().process_frame
	OS.delay_msec(150)
	await get_tree().process_frame
