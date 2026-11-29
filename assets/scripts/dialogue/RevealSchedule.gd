# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## When each visible character of a line appears, in seconds from the line's start, worked out once when the line starts.
##
## The text and the voice both read it, so they never drift apart, and the voice knows ahead how long each syllable has. Nothing
## counts down: what's showing at any moment is [method count_at] of the seconds since the line started.[br]
## A character appears, then the next waits one letter's time ([code]1 / characters_per_second[/code], scaled by its
## [code][speed][/code] and the player's text speed) plus any pause. Spaces and line breaks take no time; punctuation adds the
## settings' pauses after it; [code][pause][/code] tags add theirs where they are.
class_name RevealSchedule
extends RefCounted

# Marks that end a sentence, and what may follow one and still end it (closing quotes and brackets).
const SENTENCE_ENDS := ".!?"
const CLOSERS := "\"')]»”’"
# Marks that take the comma pause when a space follows; dashes pause wherever they are.
const COMMA_MARKS := ",;:"
const DASHES := "–—"
const ELLIPSIS := "…"

## Each visible character's reveal time, in seconds from the line's start. Never decreasing.
var times := PackedFloat64Array()
## Seconds until the line is fully shown, its last [code][pause][/code] included.
var duration := 0.0


## Works out the schedule for [param parsed] from [param settings], with the player's [param speed_scale] (2 is twice as fast).
static func build(parsed: DialogueMarkup.ParsedLine, settings: DialogueRevealSettings, speed_scale := 1.0) -> RevealSchedule:
	var schedule := RevealSchedule.new()
	var text := parsed.text
	var size := text.length()
	schedule.times.resize(size)
	var per_second := settings.characters_per_second * speed_scale
	if per_second <= 0.0:
		# The whole line at once: every time stays 0, pauses and all.
		return schedule
	var clock := 0.0
	for i in size:
		clock += parsed.pauses[i]
		schedule.times[i] = clock
		var character := text[i]
		if _is_space(character):
			continue
		clock += 1.0 / (per_second * parsed.speed_scales[i]) + _pause_after(text, i, settings)
	schedule.duration = (schedule.times[size - 1] if size > 0 else 0.0) + parsed.pauses[size]
	return schedule


## How many characters are showing [param seconds] after the line started.
func count_at(seconds: float) -> int:
	return times.bsearch(seconds, false)


## When the character at [param index] appears; [method length] gives [member duration].
func time_of(index: int) -> float:
	return times[index] if index < times.size() else duration


## True once the whole line is showing, [param seconds] after it started.
func is_finished_at(seconds: float) -> bool:
	return seconds >= duration


## How many characters it schedules.
func length() -> int:
	return times.size()


static func _pause_after(text: String, i: int, settings: DialogueRevealSettings) -> float:
	var character := text[i]
	var last := i == text.length() - 1
	if last:
		return 0.0
	var next := text[i + 1]
	if character == ELLIPSIS:
		return settings.ellipsis_dot_pause * 3.0
	if character == ".":
		var in_ellipsis := next == "." or (i > 0 and text[i - 1] == ".")
		if in_ellipsis:
			return settings.ellipsis_dot_pause
	if SENTENCE_ENDS.contains(character):
		# Only where the sentence ends: a space next. So only the last of "?!" pauses, "3.5" doesn't, and before a closing quote the
		# pause waits for the quote (the branch below).
		return settings.sentence_pause if _is_space(next) else 0.0
	if CLOSERS.contains(character) and i > 0 and SENTENCE_ENDS.contains(text[i - 1]) and _is_space(next):
		return settings.sentence_pause
	if COMMA_MARKS.contains(character) and _is_space(next):
		return settings.comma_pause
	if DASHES.contains(character):
		return settings.comma_pause
	return 0.0


static func _is_space(character: String) -> bool:
	return character == " " or character == "\n" or character == "\t"
