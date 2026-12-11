# Written by Claude (claude-opus-5-5), 2026-12-05. History: dialogue/CHANGELOG.md.
## Trial: Dialogue Manager (the MIT addon in addons/dialogue_manager, its DialogueLine renamed DMDialogueLine so it can live beside
## ours) runs a branching conversation, and our own dialogue box, voice and markup show it. For deciding whether to adopt it.
## [br][br]
## Dialogue Manager does what it's good at: the script (assets/dialogue/trial/meeting.dialogue), branches, choices, variables,
## conditions, random variants and [code]{{...}}[/code] text. Each line it gives is turned into one of ours and played by the
## [DialogueBox], so our tags ([code][face][/code], [code][mood][/code], [code][pause][/code]) and the voice work inside its lines.
## Its [code]#mood=...[/code] tag sets a line's mood. Choices show as buttons over the box.
## [br]Keys: Space or a click advances; pick a choice with the mouse or the arrows and Enter.
## [br][code]-- --skin=res://assets/ui/skins/art_meridian.tres[/code] shows it in a skin; [code]--slow[/code] paces the automatic play for
## a recording.
## [br][code]-- --auto[/code]: plays through by itself, picking the first choice (or [code]--picks=2,0[/code] in turn), prints what it showed, and quits.
extends Control

const SCRIPT_FILE := "res://assets/dialogue/trial/meeting.dialogue"
const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"

## The game's state the script reads and changes ([code]set has_map = true[/code], [code]if has_map[/code]).
class TrialState:
	extends RefCounted
	var has_map := false
	var trust := 3

var manager: Node
var box: DialogueBox
var state := TrialState.new()
var speakers: Dictionary[String, DialogueSpeaker] = {}
var _choices: VBoxContainer
var _auto := false
# With --auto: the choices to pick in turn (--picks=2,0), the first once they run out.
var _picks := PackedInt32Array()
var _log := PackedStringArray()
# Seconds a choice shows before --auto picks it, and a finished line before it moves on.
var _pick_after := 0.5


func _ready() -> void:
	_auto = "--auto" in OS.get_cmdline_user_args()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--picks="):
			_picks = PackedInt32Array(Array(argument.trim_prefix("--picks=").split(",")).map(func(n: String) -> int: return int(n)))
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var slow := "--slow" in OS.get_cmdline_user_args()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--skin="):
			theme = (load(argument.trim_prefix("--skin=")) as UISkin).build_theme()
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.2, 0.3, 0.26)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	# Its runtime registers itself as the DialogueManager singleton when it enters the tree: no autoload needed.
	manager = (load("res://addons/dialogue_manager/dialogue_manager.gd") as GDScript).new()
	add_child(manager)
	box = (load(BOX_SCENE) as PackedScene).instantiate()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 24)
	# Grows upward as its text needs, so it never runs off the bottom of the screen.
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.hide_when_done = false
	box.auto_advance_after = (1.6 if slow else 0.6) if _auto else 0.0
	_pick_after = 1.6 if slow else 0.5
	add_child(box)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override(&"separation", 8)
	# Above the box, at the right, as most games put replies.
	_choices.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_choices.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_choices.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_choices.offset_bottom = -210
	add_child(_choices)
	speakers["Inez"] = DialogueSpeaker.make("Inez", Color(1.0, 0.72, 0.5))
	speakers["Courier"] = DialogueSpeaker.make("Courier", Color(0.6, 0.8, 1.0))
	var resource: Resource = manager.create_resource_from_text(FileAccess.get_file_as_string(SCRIPT_FILE))
	await _run(resource, "start")
	if _auto:
		print("TRIAL LOG\n" + "\n".join(_log))
		# Quit a frame later, outside the conversation's await chain: quitting inside it crashed Godot on exit now and then.
		await get_tree().process_frame
		get_tree().quit()


# Plays the conversation from cue until it ends: each of its lines through our box, each choice as buttons.
func _run(resource: Resource, cue: String) -> void:
	var next_id := cue
	while true:
		var dm_line = await manager.get_next_dialogue_line(resource, next_id, [state])
		if dm_line == null:
			break
		var line := _to_line(dm_line)
		_log.append("%s: %s  (mood %s)" % [dm_line.character, line.text, line.mood])
		box.show_line(line)
		if dm_line.responses.is_empty():
			await box.line_finished
			next_id = dm_line.next_id
		else:
			if box.revealer.is_revealing():
				await box.revealer.reveal_finished
			var picked: int = await _ask(dm_line.responses)
			_log.append("  -> picked: %s" % dm_line.responses[picked].text)
			next_id = dm_line.responses[picked].next_id
	box.stop()
	box.hide()


# One of its lines as one of ours: the speaker by name, the mood from a #mood=... tag.
func _to_line(dm_line) -> DialogueLine:
	var speaker: DialogueSpeaker = speakers.get(dm_line.character)
	if speaker == null and dm_line.character != "":
		speaker = DialogueSpeaker.make(dm_line.character)
		speakers[dm_line.character] = speaker
	var mood := &""
	for tag: String in dm_line.tags:
		if tag.begins_with("mood="):
			mood = StringName(tag.trim_prefix("mood="))
	return DialogueLine.make(dm_line.text, speaker, mood)


# Shows the choices as buttons and gives back the one picked (the first, with --auto).
func _ask(responses: Array) -> int:
	for child in _choices.get_children():
		child.queue_free()
	var picked := [-1]
	for i in responses.size():
		var button := Button.new()
		button.text = responses[i].text
		button.custom_minimum_size = Vector2(300, 0)
		button.pressed.connect(func() -> void: picked[0] = i)
		_choices.add_child(button)
	if _choices.get_child_count() > 0:
		(_choices.get_child(0) as Button).grab_focus()
	if _auto:
		await get_tree().create_timer(_pick_after).timeout
		picked[0] = 0
		if not _picks.is_empty():
			picked[0] = clampi(_picks[0], 0, responses.size() - 1)
			_picks.remove_at(0)
	while picked[0] < 0:
		await get_tree().process_frame
	for child in _choices.get_children():
		child.queue_free()
	return picked[0]
