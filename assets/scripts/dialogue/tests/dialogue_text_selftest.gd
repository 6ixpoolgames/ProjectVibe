# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for dialogue step 1 (docs/dialogue/DIALOGUE_PROPOSAL.md 3.2,
# 3.3): the markup's tags, its visible text matching what a RichTextLabel shows and counts, and the reveal schedule's timing.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/dialogue/tests/dialogue_text_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- Dialogue text self-test ---")
	_test_plain_and_bbcode()
	_test_dialogue_tags()
	_test_bad_tags()
	_test_matches_rich_text_label()
	_test_schedule_rhythm()
	_test_schedule_punctuation()
	_test_schedule_tags_and_speed()
	_test_lines_and_speakers()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _test_plain_and_bbcode() -> void:
	var parsed := DialogueMarkup.parse("Hello there.")
	_check_equal(parsed.text, "Hello there.", "plain text passes through")
	_check_equal(parsed.bbcode, "Hello there.", "plain text is its own BBCode")
	_check_equal(parsed.pauses.size(), parsed.length() + 1, "one pause slot per character, plus the end")
	parsed = DialogueMarkup.parse("A [b]bold[/b] [color=#ff0000]red[/color] word")
	_check_equal(parsed.text, "A bold red word", "style tags add no visible characters")
	_check_equal(parsed.bbcode, "A [b]bold[/b] [color=#ff0000]red[/color] word", "style tags stay in the BBCode")
	parsed = DialogueMarkup.parse("[lb]1[rb] and [char=41]")
	_check_equal(parsed.text, "[1] and A", "[lb], [rb] and [char] are one character each")
	parsed = DialogueMarkup.parse("Say [huh] now")
	_check_equal(parsed.text, "Say [huh] now", "an unknown tag shows as written")
	_check_equal(parsed.bbcode, "Say [huh] now", "and stays in the BBCode")
	parsed = DialogueMarkup.parse("open [ bracket")
	_check_equal(parsed.text, "open [ bracket", "a bracket that never closes shows as written")


func _test_dialogue_tags() -> void:
	var parsed := DialogueMarkup.parse("Wait[pause=0.4] for it[pause]!", &"calm")
	_check_equal(parsed.text, "Wait for it!", "pause tags are taken out")
	_check_equal(parsed.bbcode, "Wait for it!", "and leave nothing in the BBCode")
	_check_near(parsed.pauses[4], 0.4, 0.0001, "[pause=0.4] waits before the next character")
	_check_near(parsed.pauses[11], DialogueMarkup.DEFAULT_PAUSE, 0.0001, "[pause] waits the default")
	_check_equal(parsed.moods[0], &"calm", "characters outside a mood tag have the line's mood")
	parsed = DialogueMarkup.parse("ab[speed=0.5]cd[speed=0.5]e[/speed][/speed]f")
	_check_equal(parsed.text, "abcdef", "speed tags are taken out")
	_check_near(parsed.speed_scales[1], 1.0, 0.0001, "before [speed], speed 1")
	_check_near(parsed.speed_scales[2], 0.5, 0.0001, "inside [speed=0.5], 0.5")
	_check_near(parsed.speed_scales[4], 0.25, 0.0001, "nested speeds multiply")
	_check_near(parsed.speed_scales[5], 1.0, 0.0001, "after both close, speed 1 again")
	parsed = DialogueMarkup.parse("I [mood=angry]said[/mood] no [voice=off]*crash*[/voice]")
	_check_equal(parsed.moods[2], &"angry", "inside [mood=angry], angry")
	_check_equal(parsed.moods[7], &"", "after [/mood], the line's mood")
	_check_equal(parsed.voiced[0], 1, "voiced by default")
	_check_equal(parsed.voiced[parsed.length() - 1], 0, "inside [voice=off], not voiced")
	parsed = DialogueMarkup.parse("Look[event=shake] out[event=end]")
	_check_equal(parsed.events.size(), 2, "two events")
	_check_equal(parsed.events[0], {"index": 4, "name": &"shake"}, "an event is reached when the characters before it show")
	_check_equal(parsed.events[1]["index"], parsed.length(), "an event at the end is reached when the line is done")
	parsed = DialogueMarkup.parse("Oh[face=surprise,1.5] fine.[face=smirk]")
	_check_equal(parsed.text, "Oh fine.", "face tags show nothing")
	_check_equal(parsed.face_cues[0], {"index": 2, "expression": &"surprise", "seconds": 1.5}, "a timed face cue, reached after Oh")
	_check_equal(parsed.face_cues[1], {"index": 8, "expression": &"smirk", "seconds": 0.0}, "a held face cue, at the end")
	_check_equal(DialogueMarkup.parse("a[face=smile,x]b").warnings.size(), 1, "a face cue with bad seconds is a warning")
	_check(DialogueMarkup.parse("a[face=smile,x]b").face_cues.is_empty(), "and isn't used")
	_check(parsed.warnings.is_empty(), "good tags give no warnings")


func _test_bad_tags() -> void:
	var parsed := DialogueMarkup.parse("[speed=fast]a[/mood][speed=2]b")
	_check_equal(parsed.text, "ab", "bad dialogue tags are still taken out")
	_check_equal(parsed.warnings.size(), 3, "a bad value, a stray closing tag and an unclosed tag each warn")
	_check_near(parsed.speed_scales[0], 1.0, 0.0001, "a bad speed changes nothing")


# What the label shows and what visible_characters counts must be what the parser counts, or the reveal would be off by one
# per mismatch.
func _test_matches_rich_text_label() -> void:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	add_child(label)
	var lines := [
		"Hello there.",
		"A [b]bold[/b] [color=#ff0000]red[/color] [wave]wavy[/wave] word",
		"Two\nlines, [i]then[/i] more",
		"[lb]1[rb] and [char=41] and [huh]",
		"[pause=0.2]Tags[speed=2] of [mood=sad]every[/mood] kind[/speed][event=x], [voice=off]*thud*[/voice]",
	]
	for line in lines:
		var parsed := DialogueMarkup.parse(line)
		label.text = parsed.bbcode
		_check_equal(label.get_parsed_text(), parsed.text, "the label shows the parsed text: %s" % line.c_escape())
		_check_equal(label.get_total_character_count(), parsed.length(), "and counts as many characters: %s" % line.c_escape())
	label.queue_free()


func _settings(per_second := 10.0) -> DialogueRevealSettings:
	var settings := DialogueRevealSettings.new()
	settings.characters_per_second = per_second
	settings.comma_pause = 0.2
	settings.sentence_pause = 0.5
	settings.ellipsis_dot_pause = 0.3
	return settings


func _test_schedule_rhythm() -> void:
	var schedule := RevealSchedule.build(DialogueMarkup.parse("ab cd"), _settings())
	_check_near(schedule.time_of(0), 0.0, 0.0001, "the first character shows at once")
	_check_near(schedule.time_of(1), 0.1, 0.0001, "the next after one letter's time")
	_check_near(schedule.time_of(2), 0.2, 0.0001, "a space comes with the letter after the last")
	_check_near(schedule.time_of(3), 0.2, 0.0001, "and takes no time itself")
	_check_near(schedule.duration, 0.3, 0.0001, "the line is done when its last character shows")
	_check_equal(schedule.count_at(-1.0), 0, "nothing before the start")
	_check_equal(schedule.count_at(0.0), 1, "one character at the start")
	_check_equal(schedule.count_at(0.15), 2, "two between their times")
	_check_equal(schedule.count_at(0.2), 4, "the space and the letter after it together")
	_check_equal(schedule.count_at(99.0), 5, "everything long after")
	_check(schedule.is_finished_at(schedule.duration) and not schedule.is_finished_at(0.29), "finished at its duration, not before")
	var fast := RevealSchedule.build(DialogueMarkup.parse("ab cd"), _settings(), 2.0)
	_check_near(fast.duration, 0.15, 0.0001, "the player's speed scale of 2 halves the time")
	var instant := RevealSchedule.build(DialogueMarkup.parse("Hi, there. Bye."), _settings(0.0))
	_check_equal(instant.count_at(0.0), instant.length(), "0 characters a second shows everything at once")
	_check_equal(instant.duration, 0.0, "with no pauses")
	var empty := RevealSchedule.build(DialogueMarkup.parse(""), _settings())
	_check(empty.length() == 0 and empty.duration == 0.0 and empty.is_finished_at(0.0), "an empty line is done at once")


func _test_schedule_punctuation() -> void:
	# Each letter takes 0.1 s; the gap after a mark minus 0.1 is its pause.
	var settings := _settings()
	var schedule := RevealSchedule.build(DialogueMarkup.parse("a, b. c? d"), settings)
	_check_near(schedule.time_of(3) - schedule.time_of(1), 0.1 + 0.2, 0.0001, "a comma then a space pauses")
	_check_near(schedule.time_of(6) - schedule.time_of(4), 0.1 + 0.5, 0.0001, "a full stop ending a sentence pauses")
	_check_near(schedule.time_of(9) - schedule.time_of(7), 0.1 + 0.5, 0.0001, "so does a question mark")
	schedule = RevealSchedule.build(DialogueMarkup.parse("3.5x"), settings)
	_check_near(schedule.time_of(2) - schedule.time_of(1), 0.1, 0.0001, "a full stop inside a number doesn't pause")
	schedule = RevealSchedule.build(DialogueMarkup.parse("no?! ok"), settings)
	_check_near(schedule.time_of(3) - schedule.time_of(2), 0.1, 0.0001, "the first of ?! doesn't pause")
	_check_near(schedule.time_of(5) - schedule.time_of(3), 0.1 + 0.5, 0.0001, "the last does")
	schedule = RevealSchedule.build(DialogueMarkup.parse("\"Go.\" ok"), settings)
	_check_near(schedule.time_of(4) - schedule.time_of(3), 0.1, 0.0001, "a full stop before a closing quote waits for the quote")
	_check_near(schedule.time_of(6) - schedule.time_of(4), 0.1 + 0.5, 0.0001, "and the quote takes the sentence pause")
	schedule = RevealSchedule.build(DialogueMarkup.parse("so... ok"), settings)
	_check_near(schedule.time_of(3) - schedule.time_of(2), 0.1 + 0.3, 0.0001, "each dot of an ellipsis takes the dot pause")
	_check_near(schedule.time_of(6) - schedule.time_of(4), 0.1 + 0.3, 0.0001, "the last dot too, with no sentence pause on top")
	schedule = RevealSchedule.build(DialogueMarkup.parse("so… ok"), settings)
	_check_near(schedule.time_of(4) - schedule.time_of(2), 0.1 + 0.9, 0.0001, "… takes three dots' pause")
	schedule = RevealSchedule.build(DialogueMarkup.parse("end."), settings)
	_check_near(schedule.duration, 0.3, 0.0001, "punctuation at the end of a line doesn't lengthen it")


func _test_schedule_tags_and_speed() -> void:
	var schedule := RevealSchedule.build(DialogueMarkup.parse("ab[pause=1]c[pause=0.5]"), _settings())
	_check_near(schedule.time_of(2), 0.1 + 0.1 + 1.0, 0.0001, "[pause=1] adds a second before the next character")
	_check_near(schedule.duration, 1.2 + 0.5, 0.0001, "a pause at the end lengthens the line")
	_check_equal(schedule.count_at(1.5), 3, "everything shows during the last pause")
	_check(not schedule.is_finished_at(1.5), "but the line isn't done until it ends")
	schedule = RevealSchedule.build(DialogueMarkup.parse("a[speed=0.5]b[/speed]c"), _settings())
	_check_near(schedule.time_of(2) - schedule.time_of(1), 0.2, 0.0001, "a character at half speed takes twice as long before the next")


func _test_lines_and_speakers() -> void:
	var speaker := DialogueSpeaker.make("Mira")
	var line := DialogueLine.make("Hi[pause] there", speaker, &"happy")
	_check(line.speaker == speaker and line.mood == &"happy", "a line made in code keeps its speaker and mood")
	_check_equal(DialogueMarkup.parse(line.text, line.mood).moods[0], &"happy", "the line's mood reaches its characters")
