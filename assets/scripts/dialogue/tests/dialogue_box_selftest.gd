# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for dialogue step 2 (docs/dialogue/DIALOGUE_PROPOSAL.md 3.4):
# the text revealer (its clock, signals, events, skipping, instant text, speaker speed) and the dialogue box (the queue, taps, holds,
# ignoring early presses, auto-advance, names), and that the dialogue sample plays through. Time is moved on by hand, not by frames,
# so every check is exact.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/dialogue/tests/dialogue_box_selftest.tscn"
extends SelfTest

const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"
const SAMPLE_SCENE := "res://assets/scenes/samples/dialogue_sample.tscn"


func _ready() -> void:
	print("--- Dialogue box self-test ---")
	_test_revealer()
	_test_revealer_settings()
	_test_box_taps()
	_test_box_hold_and_auto()
	await _test_sample()
	await _let_audio_settle()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _revealer(per_second := 10.0) -> DialogueTextRevealer:
	var revealer := DialogueTextRevealer.new()
	revealer.drive_itself = false
	revealer.label = RichTextLabel.new()
	revealer.label.bbcode_enabled = true
	revealer.add_child(revealer.label)
	revealer.settings = DialogueRevealSettings.new()
	revealer.settings.characters_per_second = per_second
	revealer.player_settings = DialoguePlayerSettings.new()
	add_child(revealer)
	return revealer


func _test_revealer() -> void:
	var revealer := _revealer()
	var ranges: Array[Vector2i] = []
	var events: Array[StringName] = []
	var finished := [0]
	var skipped := [0]
	revealer.characters_revealed.connect(func(from: int, to: int) -> void: ranges.append(Vector2i(from, to)))
	revealer.event_reached.connect(func(event_name: StringName) -> void: events.append(event_name))
	revealer.reveal_finished.connect(func() -> void: finished[0] += 1)
	revealer.reveal_skipped.connect(func() -> void: skipped[0] += 1)
	revealer.start(DialogueLine.make("[event=start]ab[b]c[/b]d[event=mid]ef"))
	_check_equal(revealer.label.text, "[event=start]ab[b]c[/b]d[event=mid]ef".replace("[event=start]", "").replace("[event=mid]", ""), "the label gets the BBCode, the dialogue tags taken out")
	_check_equal(revealer.shown_count(), 1, "the first character shows at once")
	_check_equal(revealer.label.visible_characters, 1, "and the label shows one")
	_check_equal(events, [&"start"] as Array[StringName], "an event before the first character is reached at once")
	revealer.advance_clock(0.25)
	_check_equal(revealer.shown_count(), 3, "0.25 s at 10 a second: three showing")
	_check_equal(ranges.back(), Vector2i(1, 3), "one signal for the two that appeared together")
	revealer.advance_clock(0.1)
	_check_equal(events, [&"start", &"mid"] as Array[StringName], "the next event is reached when the text gets there")
	_check(revealer.is_revealing() and finished[0] == 0, "still revealing")
	revealer.reveal_all()
	_check_equal(revealer.shown_count(), 6, "reveal_all shows the rest")
	_check(not revealer.is_revealing() and finished[0] == 1 and skipped[0] == 1, "and says it was skipped, then finished")
	_check_equal(revealer.label.visible_characters, -1, "the label shows everything")
	revealer.advance_clock(5.0)
	revealer.reveal_all()
	_check(finished[0] == 1 and skipped[0] == 1, "nothing more once finished")
	revealer.start(DialogueLine.make("Look[event=a] [event=b]out"))
	events.clear()
	revealer.reveal_all()
	_check_equal(events, [&"a", &"b"] as Array[StringName], "skipping reaches the events it passed, in order")
	revealer.start(DialogueLine.make(""))
	_check(not revealer.is_revealing(), "an empty line is done at once")
	# Face cues and mood changes, for the face's own system.
	var faces: Array = []
	var moods: Array[StringName] = []
	revealer.face_cue_reached.connect(func(expression: StringName, seconds: float) -> void: faces.append([expression, seconds]))
	revealer.mood_changed.connect(func(mood: StringName) -> void: moods.append(mood))
	revealer.start(DialogueLine.make("ab[mood=angry][face=callout,0.5]cd[/mood]ef", null, &"calm"))
	_check_equal(moods, [&"calm"] as Array[StringName], "a line starts in its own mood")
	revealer.advance_clock(0.25)
	_check_equal(moods, [&"calm", &"angry"] as Array[StringName], "crossing into a [mood] tag changes it")
	_check_equal(faces, [[&"callout", 0.5]], "the face cue is reached with the text")
	revealer.reveal_all()
	_check_equal(moods.back(), &"calm", "and leaving it changes it back")
	revealer.queue_free()


func _test_revealer_settings() -> void:
	var revealer := _revealer()
	revealer.player_settings.text_speed = 2.0
	revealer.start(DialogueLine.make("abcde"))
	_check_near(revealer.schedule.duration, 0.2, 0.0001, "the player's text speed 2 halves the time")
	var fast := DialogueSpeaker.make("Pip")
	fast.reveal_speed_scale = 2.0
	revealer.start(DialogueLine.make("abcde", fast))
	_check_near(revealer.schedule.duration, 0.1, 0.0001, "a fast speaker's scale multiplies the player's")
	revealer.player_settings.instant_text = true
	var finished := [0]
	revealer.reveal_finished.connect(func() -> void: finished[0] += 1)
	revealer.start(DialogueLine.make("All at once.[event=x]"))
	_check(not revealer.is_revealing() and finished[0] == 1, "instant text: the line is finished as it starts")
	revealer.player_settings.instant_text = false
	revealer.clock_speed = 3.0
	revealer.start(DialogueLine.make("abc"))
	_check_near(revealer.clock_speed, 1.0, 0.0001, "a new line starts at normal speed")
	revealer.queue_free()


func _box() -> DialogueBox:
	var box: DialogueBox = load(BOX_SCENE).instantiate()
	add_child(box)
	box.set_process(false)
	box.revealer.settings = DialogueRevealSettings.new()
	box.revealer.settings.characters_per_second = 10.0
	box.revealer.player_settings = DialoguePlayerSettings.new()
	return box


func _lines(texts: Array, speaker: DialogueSpeaker = null) -> Array[DialogueLine]:
	var lines: Array[DialogueLine] = []
	for text in texts:
		lines.append(DialogueLine.make(text, speaker))
	return lines


func _test_box_taps() -> void:
	var box := _box()
	box.hold_to_fast_forward = false
	var finished_lines: Array[String] = []
	var done := [0]
	box.line_finished.connect(func(line: DialogueLine) -> void: finished_lines.append(line.text))
	box.queue_finished.connect(func() -> void: done[0] += 1)
	_check(not box.visible and not box.is_active(), "hidden and idle before any line")
	var mira := DialogueSpeaker.make("Mira", Color.RED)
	box.show_lines(_lines(["one two three", "four"], mira))
	_check(box.visible and box.is_active(), "showing a queue shows the box")
	_check(box.portrait_frame != null and not box.portrait_frame.visible, "no portrait for a speaker without one")
	var picture := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	box.set_portrait(mira, picture)
	_check(box.portrait_frame.visible and box.portrait_frame.portrait == picture, "a portrait given at run time shows at once")
	box.set_portrait(mira, null)
	_check(not box.portrait_frame.visible, "and clearing it goes back to the speaker's own (none)")
	# A branching conversation shows its next line from line_finished: the box must play it, not move the old queue on.
	var chained := _box()
	chained.hold_to_fast_forward = false
	var shown_next := [false]
	chained.line_finished.connect(func(line: DialogueLine) -> void:
		if line.text == "first":
			shown_next[0] = true
			chained.show_line(DialogueLine.make("second")), CONNECT_ONE_SHOT)
	chained.show_line(DialogueLine.make("first"))
	chained.revealer.reveal_all()
	chained.advance_time(1.0)
	chained.press_advance()
	chained.release_advance()
	_check(shown_next[0] and chained.is_active() and chained.revealer.line.text == "second" and chained.revealer.is_revealing(),
		"a line shown from line_finished plays (it isn't dropped)")
	chained.queue_free()
	_check(box.name_label.visible and box.name_label.text == "Mira", "the speaker's name shows")
	_check(not box.continue_marker.visible, "no continue marker while revealing")
	box.advance_time(0.05)
	box.press_advance()
	_check(box.revealer.is_revealing(), "a press in the first 0.15 s is ignored")
	box.advance_time(0.15)
	box.press_advance()
	_check(not box.revealer.is_revealing(), "a tap after that shows the line whole")
	box.advance_time(0.01)
	_check(box.continue_marker.visible, "the continue marker shows once it's done")
	_check(finished_lines.is_empty(), "showing it whole doesn't move on")
	box.press_advance()
	_check_equal(finished_lines, ["one two three"] as Array[String], "the next tap moves past it")
	_check_equal(box.current_line().text, "four", "and starts the next")
	box.advance_time(1.0)
	box.press_advance()
	_check(done[0] == 1 and not box.is_active() and not box.visible, "past the last line: the queue finishes and the box hides")
	box.show_line(DialogueLine.make("No name here"))
	_check(not box.name_label.visible, "a line with no speaker shows no name")
	box.stop()
	_check(not box.is_active() and done[0] == 1, "stop ends it without queue_finished")
	box.queue_free()


func _test_box_hold_and_auto() -> void:
	var box := _box()
	box.show_lines(_lines(["abcdefghijklmnopqrstuvwxyz", "next"]))
	box.advance_time(0.2)
	box.press_advance()
	box.advance_time(0.1)
	_check(box.revealer.is_revealing() and box.revealer.clock_speed == 1.0, "a press not yet past the tap time: still normal speed")
	box.release_advance()
	_check(not box.revealer.is_revealing(), "let go quickly: a tap, the line shows whole")
	box.show_lines(_lines(["abcdefghijklmnopqrstuvwxyz", "next"]))
	# Times between letters (0.17 s, then 1.17 and 1.57 on the line's clock), so no count lands on a boundary.
	box.advance_time(0.17)
	box.press_advance()
	box.advance_time(0.25)
	_check_near(box.revealer.clock_speed, 4.0, 0.0001, "held past the tap time: fast-forward")
	var before := box.revealer.shown_count()
	box.advance_time(0.1)
	_check_equal(box.revealer.shown_count() - before, 4, "four times as many letters in the same time")
	box.release_advance()
	_check(box.revealer.is_revealing() and box.revealer.clock_speed == 1.0, "let go after a hold: back to normal speed, not skipped")
	box.auto_advance_after = 0.5
	box.revealer.reveal_all()
	box.advance_time(0.4)
	_check_equal(box.current_line().text, "abcdefghijklmnopqrstuvwxyz", "auto-advance waits its time")
	box.advance_time(0.2)
	_check_equal(box.current_line().text, "next", "then moves on by itself")
	box.queue_free()


func _test_sample() -> void:
	# The sample's windows remember where they were left: keep that out of the player's own layout file.
	UIManager.window_layout_path = "user://dialogue_box_selftest_layout.cfg"
	UIManager.forget_window_placements()
	var player := DialoguePlayerSettings.shared()
	var was_instant := player.instant_text
	player.instant_text = true
	var sample: Control = load(SAMPLE_SCENE).instantiate()
	add_child(sample)
	await get_tree().process_frame
	var screen: DialogueScreen = sample.get(&"screen")
	_check(screen != null and UIManager.is_open(&"dialogue"), "the sample's dialogue is a screen opened through the UI manager")
	_check(UIManager.is_open(&"dialogue_sample_reveal") and UIManager.is_open(&"dialogue_sample_tuner"), "its Reveal and Voice tuner windows are open")
	var box := screen.box
	box.set_process(false)
	var done := [0]
	var events: Array[StringName] = []
	box.queue_finished.connect(func() -> void: done[0] += 1)
	box.event_reached.connect(func(event_name: StringName) -> void: events.append(event_name))
	sample.call(&"play")
	var lines := 0
	while box.is_active() and lines < 20:
		box.advance_time(0.2)
		box.press_advance()
		lines += 1
	_check(done[0] == 1 and lines == 8, "the sample plays its eight lines through (%d presses)" % lines)
	_check(events.has(&"crash"), "and reaches its event")
	_check(not UIManager.is_open(&"dialogue"), "the dialogue screen closes itself when its lines are done")
	UIManager.close(&"dialogue_sample_reveal")
	UIManager.close(&"dialogue_sample_tuner")
	sample.queue_free()
	player.instant_text = was_instant
	DirAccess.remove_absolute(UIManager.window_layout_path)
	UIManager.window_layout_path = "user://ui_layout.cfg"
	UIManager.forget_window_placements()


# The audio server lets a stopped stream's playback go on its next mix, on its own thread in real time. With --fixed-fps, frames
# pass far faster than that, so the boxes freed above need real time, or their playbacks are reported leaked at exit.
func _let_audio_settle() -> void:
	await get_tree().process_frame
	OS.delay_msec(150)
	await get_tree().process_frame
