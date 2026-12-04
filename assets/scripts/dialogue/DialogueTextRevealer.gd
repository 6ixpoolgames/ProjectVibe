# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Reveals a line letter by letter in a [RichTextLabel] (the typewriter effect), and says as it goes what has been revealed and which
## events were reached. Works on any label, so a game can build its own box around one.
##
## [method start] parses the line and works out its [RevealSchedule] once. After that the line has a clock (seconds since it started,
## sped up by [member clock_speed]) and what's showing is the schedule read at that clock: nothing counts down. [DialogueBox] uses one;
## so will the voice, which follows [signal characters_revealed] and the same schedule.
class_name DialogueTextRevealer
extends Node

## A line started: nothing of it is showing yet.
signal line_started(line: DialogueLine)
## Characters [param from_index] up to (not including) [param to_index] just appeared. Several at once on a slow frame or a skip.
signal characters_revealed(from_index: int, to_index: int)
## The text reached an [code][event=name][/code] tag.
signal event_reached(event_name: StringName)
## The text reached a [code][face][/code] tag: the speaker's face takes [param expression], for [param seconds] as a reaction, or from
## here on if [param seconds] is 0.
signal face_cue_reached(expression: StringName, seconds: float)
## The mood of the text showing changed: at a line's start (its first character's mood) and where the reveal crosses a
## [code][mood][/code] tag's edge. Empty: the speaker's usual. For the face; the voice reads moods from the schedule itself.
signal mood_changed(mood: StringName)
## The line was shown whole before its time ([method reveal_all]). Comes before [signal reveal_finished].
signal reveal_skipped
## The whole line is showing.
signal reveal_finished

## The label it reveals into. Its text is replaced by each line's.
@export var label: RichTextLabel
## How fast text reveals and how long punctuation pauses. Empty: the defaults.
@export var settings: DialogueRevealSettings
## The player's settings. Empty: [method DialoguePlayerSettings.shared].
@export var player_settings: DialoguePlayerSettings
## Moves its own clock on each frame. Off when something else drives it with [method advance_clock], as [DialogueBox] does.
@export var drive_itself := true

## The line being revealed, or the last one. Null before the first.
var line: DialogueLine = null
## The line's text as parsed, its dialogue tags taken out.
var parsed: DialogueMarkup.ParsedLine = null
## When each character of the line appears.
var schedule: RevealSchedule = null
## Seconds since the line started, at the line's own pace (fast-forwarding moves it faster).
var clock := 0.0
## How fast [member clock] moves: 1 normally, more while fast-forwarding.
var clock_speed := 1.0

var _shown := 0
var _next_event := 0
var _next_face := 0
var _mood_shown := &""
var _revealing := false


func _ready() -> void:
	if settings == null:
		settings = DialogueRevealSettings.new()


func _process(delta: float) -> void:
	if drive_itself and _revealing:
		advance_clock(delta)


## Starts revealing [param new_line] from its first character. With the player's instant text on, it's shown whole at once.
func start(new_line: DialogueLine) -> void:
	line = new_line
	parsed = DialogueMarkup.parse(line.text, line.mood)
	for warning in parsed.warnings:
		push_warning("Dialogue line '%s': %s" % [line.text.left(40), warning])
	var player := player_settings_in_use()
	var speed_scale := player.text_speed * (line.speaker.reveal_speed_scale if line.speaker else 1.0)
	schedule = RevealSchedule.build(parsed, settings if settings else DialogueRevealSettings.new(), speed_scale)
	clock = 0.0
	clock_speed = 1.0
	_shown = 0
	_next_event = 0
	_next_face = 0
	_revealing = true
	if label:
		label.text = parsed.bbcode
		label.visible_characters = 0
	line_started.emit(line)
	_mood_shown = parsed.moods[0] if not parsed.moods.is_empty() else line.mood
	mood_changed.emit(_mood_shown)
	if player.instant_text:
		clock = schedule.duration
	_update()


## Moves the line's clock on by [param seconds] (times [member clock_speed]) and shows what's due.
func advance_clock(seconds: float) -> void:
	if not _revealing:
		return
	clock += seconds * clock_speed
	_update()


## Shows the rest of the line at once, reaching any events it skipped over.
func reveal_all() -> void:
	if not _revealing:
		return
	reveal_skipped.emit()
	clock = maxf(clock, schedule.duration)
	_update()


## True while a line is still being revealed.
func is_revealing() -> bool:
	return _revealing


## How many characters of the line are showing.
func shown_count() -> int:
	return _shown


func _update() -> void:
	var count := schedule.count_at(clock)
	if count > _shown:
		var from := _shown
		_shown = count
		if label:
			label.visible_characters = count
		characters_revealed.emit(from, count)
		var mood: StringName = parsed.moods[count - 1]
		if mood != _mood_shown:
			_mood_shown = mood
			mood_changed.emit(mood)
	while _next_event < parsed.events.size() and int(parsed.events[_next_event]["index"]) <= count:
		var event_name: StringName = parsed.events[_next_event]["name"]
		_next_event += 1
		event_reached.emit(event_name)
	while _next_face < parsed.face_cues.size() and int(parsed.face_cues[_next_face]["index"]) <= count:
		var cue: Dictionary = parsed.face_cues[_next_face]
		_next_face += 1
		face_cue_reached.emit(cue["expression"], cue["seconds"])
	if _revealing and schedule.is_finished_at(clock):
		_revealing = false
		if label:
			label.visible_characters = -1
		reveal_finished.emit()


## The player settings it goes by: its own, or the shared ones.
func player_settings_in_use() -> DialoguePlayerSettings:
	return player_settings if player_settings else DialoguePlayerSettings.shared()
