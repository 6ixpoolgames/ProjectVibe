# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base pause menu: Resume, Options and Quit (which asks first). Escape opens it when nothing else is open (the preset's
## [member UIPreset.pause_screen]); a game replaces it by giving its own scene the same name in its preset.
class_name PauseMenu
extends UIScreen


func _ready() -> void:
	%Resume.pressed.connect(close)
	%Options.pressed.connect(func() -> void: UIManager.open(&"options_menu"))
	%Quit.pressed.connect(func() -> void:
		var choice: int = await UIManager.confirm("Quit the game?", "Anything unsaved is lost.", PackedStringArray(["Quit", "Cancel"])).chosen
		if choice == 0:
			get_tree().quit())
