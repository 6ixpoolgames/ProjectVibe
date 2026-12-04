# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A question on the Modal layer that must be answered before anything below takes input: a title, a text and a row of choices.
## Made by [method UIManagerSingleton.confirm]; Back (Escape) picks its cancel choice. It closes itself once answered.
class_name ConfirmDialog
extends UIScreen

## The scene it's made from.
const SCENE := "res://assets/scenes/ui/confirm_dialog.tscn"

## Answered: the index of the choice picked.
signal chosen(index: int)

var _title := ""
var _text := ""
var _choices := PackedStringArray()
var _cancel := 0
var _answered := false


func _init() -> void:
	layer = UILayers.Layer.MODAL
	input_mode = InputMode.UI_ONLY
	closes_on_back = true


## Sets its title, text, choices and which one Back picks. Before it opens.
func setup(title: String, text: String, choices: PackedStringArray, cancel_choice: int) -> void:
	_title = title
	_text = text
	_choices = choices
	_cancel = clampi(cancel_choice, 0, maxi(choices.size() - 1, 0))


func _ready() -> void:
	%Title.text = _title
	%Text.text = _text
	for i in _choices.size():
		var button := Button.new()
		button.text = _choices[i]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(answer.bind(i))
		# The first choice is the action asked about ("Quit"), unless it's the cancel one.
		if i == 0 and i != _cancel:
			button.theme_type_variation = UISkin.PRIMARY_BUTTON
		%Choices.add_child(button)
		if i == 0:
			first_focus = button


## Picks choice [param index], as its button does.
func answer(index: int) -> void:
	if _answered:
		return
	_answered = true
	close()
	chosen.emit(index)


# Back closes it: that's its cancel choice.
func _on_closed() -> void:
	if not _answered:
		_answered = true
		# At once: a deferred call never runs, as the dialog is freed first, and an await on it would wait for ever. It's only queued
		# for freeing here, so its signal still reaches whoever waits.
		chosen.emit(_cancel)
