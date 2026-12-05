# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## Checks that dialogue drives a face through FaceDialogueLink: moods, [face] cues, the talking flap of an unvoiced line,
## the mouth opened by the voice's syllables, and the face given back after the line. Time is moved on by hand.
extends SelfTest

const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"


func _ready() -> void:
	var face_set := FaceSet.new()
	face_set.eye_shapes = ["open", "closed"]
	face_set.brow_shapes = ["neutral"]
	face_set.mouth_shapes = ["closed", "smile", "small_o", "shout", "frown"]
	face_set.expressions = {
		&"neutral": {&"mouth": &"closed"},
		&"smile": {&"mouth": &"smile"},
		&"angry": {&"mouth": &"frown"},
		&"callout": {&"mouth": &"shout"},
	}
	var face := FaceAnimator.new()
	face.face_set = face_set
	face.blinks = false
	face.mood = &"smile"
	add_child(face)

	var box: DialogueBox = (load(BOX_SCENE) as PackedScene).instantiate()
	add_child(box)
	box.set_process(false)
	box.ignore_input_for = 0.0
	box.revealer.settings = DialogueRevealSettings.new()
	box.revealer.settings.characters_per_second = 10.0
	box.revealer.player_settings = DialoguePlayerSettings.new()
	var link := FaceDialogueLink.new()
	link.box = box
	link.mood_expressions = {&"calm": &"neutral"}
	add_child(link)

	var mira := DialogueSpeaker.make("Mira")
	mira.has_voice = false
	var pip := DialogueSpeaker.make("Pip")
	link.add_face(mira, face, {&"furious": &"angry"})
	_check(link.face_of(mira) == face and link.face_of(pip) == null, "a speaker's face is the one added for them")
	_check_equal(link.expression_for(mira, &"furious"), &"angry", "a mood reads the character's own table first")
	_check_equal(link.expression_for(mira, &"calm"), &"neutral", "then the link's table")
	_check_equal(link.expression_for(mira, &"angry"), &"angry", "then an expression of the mood's own name")
	_check_equal(link.expression_for(mira, &"sleepy"), &"", "and a mood nothing knows changes nothing")

	# An unvoiced line: mood at the start, a mood edge, a held cue, a reaction, the flap, and the face given back.
	var now := TickDriver.tick
	box.show_lines([DialogueLine.make("ab[mood=furious]cd[/mood]ef[face=callout]gh[face=smile,0.5]ij", mira, &"calm"),
		DialogueLine.make("Not her line.", pip)] as Array[DialogueLine])
	_check_equal(face.mood, &"neutral", "the line's mood sets the face at its start")
	_check(face.talking, "a line with no voice flaps the mouth while it reveals")
	box.advance_time(0.25)
	_check_equal(face.mood, &"angry", "crossing a [mood] edge changes the face")
	box.advance_time(0.2)
	_check_equal(face.mood, &"neutral", "and crossing back out returns to the line's mood")
	box.advance_time(0.2)
	_check_equal(face.mood, &"callout", "[face=x] holds the expression")
	face.talking = false # look past the flap at the reaction
	box.advance_time(0.2)
	_check_equal(face.shapes_at(now)[&"mouth"], &"smile", "[face=x,seconds] plays a reaction over it")
	_check_equal(face.shapes_at(now + TickDriver.seconds_to_ticks(0.5))[&"mouth"], &"shout", "for that long")
	face.talking = true
	box.advance_time(1.0)
	_check(not face.talking, "the flap stops when the text is all shown")
	_check_equal(face.mood, &"callout", "the face holds while the line waits for the player")
	box.press_advance()
	box.release_advance()
	_check_equal(face.mood, &"smile", "and goes back to how it was when the player moves on")
	_check_equal(face.shapes_at(now)[&"mouth"], &"smile", "with its reaction cleared")
	box.advance_time(2.0)
	_check_equal(face.mood, &"smile", "another speaker's line leaves the face alone")
	box.stop()

	# A voiced line: the voice's syllables open the mouth, on the voice's clock.
	mira.has_voice = true
	box.show_lines([DialogueLine.make("Hello there", mira)] as Array[DialogueLine])
	_check(not face.talking, "a voiced line doesn't flap")
	now = TickDriver.tick
	var event := VoiceEvent.new()
	var rate := box.voice.mix_rate
	var from := box.voice.synth.frame
	box.voice.syllable_started.emit(event, from + roundi(0.1 * rate), from + roundi(0.3 * rate))
	var starts := now + TickDriver.seconds_to_ticks(0.1)
	_check_equal(face.shapes_at(starts - 1)[&"mouth"], &"smile", "the mouth waits until the syllable is heard")
	_check_equal(face.shapes_at(starts)[&"mouth"], &"small_o", "then opens")
	_check_equal(face.shapes_at(now + TickDriver.seconds_to_ticks(0.3))[&"mouth"], &"smile", "and shuts before the syllable ends")
	event.joins_next = true
	event.loudness = 1.5
	box.voice.syllable_started.emit(event, from + roundi(0.5 * rate), from + roundi(0.7 * rate))
	_check_equal(face.shapes_at(now + TickDriver.seconds_to_ticks(0.7) - 1)[&"mouth"], &"shout",
		"a loud syllable opens wide, and one that joins the next stays open to its end")
	box.revealer.reveal_all()
	_check_equal(face.shapes_at(starts)[&"mouth"], &"smile", "a skip shuts the mouth")
	link.remove_face(mira)
	_check_equal(face.mood, &"smile", "taking a speaking face away gives it back as it was")
	# The audio server lets the freed box's playback go on its own thread in real time; quitting before that can crash Godot.
	link.free()
	box.free()
	await get_tree().process_frame
	OS.delay_msec(150)
	await get_tree().process_frame
	_finish()
