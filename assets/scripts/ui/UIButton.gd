# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A button with the UI's text settings in the inspector: a fixed size (its text fitted inside it, never widening it), and the
## text size group it shares a size with. A plain [Button] gets the same through [UITextFit] in code; this is for buttons placed
## in scenes.
@tool
class_name UIButton
extends Button

## On: the button keeps [member fixed_width] whatever its text; the text shrinks to fit, to the skin's smallest size, then is cut
## short (and a warning says to reword it). Off: it grows with its text.
@export var fixed_size := false:
	set(value):
		fixed_size = value
		_apply()
## Its width while [member fixed_size] is on, in pixels.
@export_range(20, 800, 1) var fixed_width := 160.0:
	set(value):
		fixed_width = value
		_apply()
## The group it shares a text size with, anywhere in the UI. Empty: its siblings.
@export var text_group: StringName = &"":
	set(value):
		text_group = value
		_apply()


func _ready() -> void:
	_apply()


func _apply() -> void:
	UITextFit.set_fixed_size(self, Vector2(fixed_width, 0) if fixed_size else Vector2.ZERO)
	UITextFit.set_group(self, text_group)
