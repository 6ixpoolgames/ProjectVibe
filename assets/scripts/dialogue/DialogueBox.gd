# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The default dialogue box: the speaker's name, the line revealed letter by letter, and a marker once it's done. Plays a queue of
## lines, advanced by the player.
##
## Advancing works as most games do: a tap while a line reveals shows the rest of it at once, and a tap once it's done moves to the
## next. Holding the button fast-forwards instead ([member hold_to_fast_forward]). The box drives its [DialogueTextRevealer]'s clock
## itself, so the two always move together. Its look is a plain panel, built to be restyled (dialogue_box.tscn); a game wanting a
## different layout can make its own box around a [DialogueTextRevealer].
class_name DialogueBox
extends PanelContainer

## The player moved past [param line] (it was showing whole, and they advanced, or it auto-advanced).
signal line_finished(line: DialogueLine)
## The last line of the queue was moved past.
signal queue_finished
## The text reached an [code][event=name][/code] tag (passed on from the revealer).
signal event_reached(event_name: StringName)
## The text reached a [code][face][/code] tag ([signal DialogueTextRevealer.face_cue_reached]).
signal face_cue_reached(expression: StringName, seconds: float)
## The mood of the text showing changed ([signal DialogueTextRevealer.mood_changed]).
signal mood_changed(mood: StringName)

## The input action that advances. Clicking the box does too, with [member click_to_advance].
@export var advance_action := &"ui_accept"
## A left click on the box advances.
@export var click_to_advance := true
## Holding the button fast-forwards the line instead of showing it whole. A press shorter than [member tap_seconds] is still a tap.
@export var hold_to_fast_forward := true
## How long a press can be and still count as a tap.
@export_range(0.05, 1.0, 0.01, "suffix:s") var tap_seconds := 0.2
## How much faster a held button reveals.
@export_range(1.0, 20.0, 0.5) var fast_forward_scale := 4.0
## Seconds after a line is done before moving on by itself. 0: wait for the player.
@export_range(0.0, 10.0, 0.1, "suffix:s") var auto_advance_after := 0.0
## How long a new line ignores presses, so a press meant for the last line doesn't skip this one.
@export_range(0.0, 1.0, 0.01, "suffix:s") var ignore_input_for := 0.15
## Hide the box when the queue is done.
@export var hide_when_done := true
## The tallest the box grows, as a share of the screen's height. A line longer than that scrolls, following the reveal.
@export_range(0.15, 1.0, 0.05) var max_height_share := 0.45

@onready var revealer: DialogueTextRevealer = $Revealer
@onready var name_label: Label = %NameLabel
@onready var text_label: RichTextLabel = %TextLabel
@onready var continue_marker: Control = %ContinueMarker
## Where the speaker's portrait shows, if the box has one: hidden for a speaker with none.
@onready var portrait_frame: PortraitFrame = get_node_or_null(^"%Portrait") as PortraitFrame
## Its voice, if it has one (a [DialogueVoice] child named Voice).
@onready var voice: DialogueVoice = get_node_or_null(^"Voice") as DialogueVoice

var _queue: Array[DialogueLine] = []
# Counts the queues started, so a line finishing can tell whether a listener started a new one meanwhile.
var _queue_started := 0
# Portraits given at run time, by speaker: over their own [member DialogueSpeaker.portrait].
var _portraits: Dictionary[DialogueSpeaker, Texture2D] = {}
var _active := false
# The box's own clock, in seconds; the deadlines below are times on it.
var _clock := 0.0
var _accept_input_at := 0.0
var _auto_advance_at := INF
# When the press being held started, or -1 with none held.
var _pressed_at := -1.0


func _ready() -> void:
	revealer.line_started.connect(func(_line: DialogueLine) -> void: fit_height.call_deferred())
	revealer.line_started.connect(_show_portrait)
	revealer.characters_revealed.connect(_follow_reveal)
	get_viewport().size_changed.connect(fit_height)
	revealer.drive_itself = false
	if revealer.label == null:
		revealer.label = text_label
	revealer.event_reached.connect(event_reached.emit)
	revealer.face_cue_reached.connect(face_cue_reached.emit)
	revealer.mood_changed.connect(mood_changed.emit)
	revealer.reveal_finished.connect(_on_reveal_finished)
	continue_marker.visible = false
	if hide_when_done:
		hide()


func _process(delta: float) -> void:
	advance_time(delta)


## Plays [param lines] in order, from the first. Replaces any queue already playing.
func show_lines(lines: Array[DialogueLine]) -> void:
	_queue_started += 1
	_queue = lines.duplicate()
	_active = true
	show()
	_start_next()


## Plays one line.
func show_line(line: DialogueLine) -> void:
	show_lines([line] as Array[DialogueLine])


## Shows [param picture] beside [param speaker]'s lines from now on, over their own [member DialogueSpeaker.portrait]: a live
## portrait's texture ([LivePortrait]), or a picture chosen at run time. Null goes back to their own.
func set_portrait(speaker: DialogueSpeaker, picture: Texture2D) -> void:
	if picture:
		_portraits[speaker] = picture
	else:
		_portraits.erase(speaker)
	if revealer.line and revealer.line.speaker == speaker:
		_show_portrait(revealer.line)


## The picture shown beside [param speaker]'s lines: one given with [method set_portrait], or their own. Null: none.
func portrait_for(speaker: DialogueSpeaker) -> Texture2D:
	if speaker == null:
		return null
	return _portraits.get(speaker, speaker.portrait)


func _show_portrait(line: DialogueLine) -> void:
	if portrait_frame == null:
		return
	var picture := portrait_for(line.speaker)
	portrait_frame.portrait = picture
	portrait_frame.visible = picture != null


## Stops at once, dropping the rest of the queue, without [signal queue_finished].
func stop() -> void:
	_queue.clear()
	_active = false
	continue_marker.visible = false
	if voice:
		voice.stop_voice()
	if hide_when_done:
		hide()


## True while there's a line on show.
func is_active() -> bool:
	return _active


## The line on show, or null.
func current_line() -> DialogueLine:
	return revealer.line if _active else null


## Moves the box and its line on by [param seconds]: what each frame does.
func advance_time(seconds: float) -> void:
	_clock += seconds
	if not _active:
		return
	if _pressed_at >= 0.0 and revealer.is_revealing() and _clock - _pressed_at >= tap_seconds:
		revealer.clock_speed = fast_forward_scale
	revealer.advance_clock(seconds)
	continue_marker.visible = not revealer.is_revealing()
	if not revealer.is_revealing() and _clock >= _auto_advance_at:
		_next()


## What pressing the advance button does: while revealing, shows the rest (or, with [member hold_to_fast_forward], waits to see if
## it's a tap or a hold); once done, moves to the next line. For a game's own input, call this and [method release_advance].
func press_advance() -> void:
	if not _active or _clock < _accept_input_at:
		return
	if revealer.is_revealing():
		if hold_to_fast_forward:
			_pressed_at = _clock
		else:
			revealer.reveal_all()
	else:
		_next()


## What letting go of the advance button does: a tap shows the rest of the line; a hold stops fast-forwarding.
func release_advance() -> void:
	if _pressed_at < 0.0:
		return
	var was_tap := _clock - _pressed_at < tap_seconds
	_pressed_at = -1.0
	revealer.clock_speed = 1.0
	if was_tap and _active and revealer.is_revealing():
		revealer.reveal_all()


func _unhandled_input(event: InputEvent) -> void:
	if not _active or event.is_echo() or not event.is_action(advance_action):
		return
	if event.is_pressed():
		press_advance()
	else:
		release_advance()
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if not click_to_advance or click == null or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if click.pressed:
		press_advance()
	else:
		release_advance()
	accept_event()


func _start_next() -> void:
	if _queue.is_empty():
		_active = false
		continue_marker.visible = false
		if hide_when_done:
			hide()
		queue_finished.emit()
		return
	var line: DialogueLine = _queue.pop_front()
	var speaker := line.speaker
	name_label.visible = speaker != null and not speaker.display_name.is_empty()
	if name_label.visible:
		name_label.text = speaker.display_name
		name_label.add_theme_color_override(&"font_color", speaker.name_color)
	continue_marker.visible = false
	_accept_input_at = _clock + ignore_input_for
	_auto_advance_at = INF
	_pressed_at = -1.0
	revealer.start(line)


func _next() -> void:
	var finished := revealer.line
	var queue_before := _queue_started
	line_finished.emit(finished)
	# Something listening may have started new lines from the signal (a branching conversation showing its next line): that
	# queue is playing now, so the old one isn't moved on.
	if _queue_started == queue_before:
		_start_next()


# A deadline only: acting here would start the next line from inside the revealer's own update.
func _on_reveal_finished() -> void:
	continue_marker.visible = true
	_auto_advance_at = _clock + auto_advance_after if auto_advance_after > 0.0 else INF


## Grows the box to fit its line, up to [member max_height_share] of the screen; past that the text scrolls. Runs as each line starts
## and when the screen's size changes.
func fit_height() -> void:
	if not is_inside_tree():
		return
	var limit := get_viewport_rect().size.y * max_height_share
	# The room the text may have: the limit, less what the name, the marker and the margins take.
	var others := size.y - text_label.size.y
	var room := maxf(limit - others, text_label.get_theme_font_size(&"normal_font_size") * 2.0)
	var needed := float(text_label.get_content_height())
	var too_tall := needed > room
	text_label.fit_content = not too_tall
	text_label.scroll_active = too_tall
	text_label.custom_minimum_size.y = room if too_tall else 0.0
	if too_tall:
		_follow_reveal(0, revealer.shown_count())


# Keeps the newest revealed line in view when the text scrolls.
func _follow_reveal(_from: int, to: int) -> void:
	if text_label.scroll_active and to > 0:
		text_label.scroll_to_line(maxi(text_label.get_character_line(to - 1), 0))
