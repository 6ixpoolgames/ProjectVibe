# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base of every window and menu: a scene that [UIManagerSingleton] opens by name, on its layer, with the data it shows.
##
## A screen's script reads its [member view_model] (the data it shows and the actions it can ask for) in [method _on_opened] and
## never sets colours or fonts: the skin styles it. Its settings say how it behaves: its layer, whether it takes the game's input,
## whether it pauses the game, and whether Back closes it. Unreal's name for this is an activatable widget.
class_name UIScreen
extends Control

## Whose input a screen takes while it's open.
enum InputMode {
	GAME_AND_UI, ## The game still gets input the screen doesn't use (a HUD, a window beside play).
	UI_ONLY, ## The game gets none: a menu or dialog has it all.
}

## The layer it opens on.
@export var layer := UILayers.Layer.MENUS
## Whose input it takes while open.
@export var input_mode := InputMode.UI_ONLY
## The game pauses while it's open (single player only: a networked game never pauses for the UI).
@export var pauses_game := false
## Back (Escape) closes it. Off for a dialog that must be answered.
@export var closes_on_back := true
## The mouse cursor shows while it's open, freed from the game's mouse-look, and the game's mouse comes back when the last such
## screen closes ([method UIManagerSingleton.wants_cursor]). Off for what sits beside play: the HUD, dialogue the player walks
## through.
@export var shows_cursor := true
## The HUD hides while it's open (a pause menu, a full-screen map), and comes back when the last such screen closes.
@export var hides_hud := false
## The control that gets keyboard focus when it opens. Empty: none.
@export var first_focus: Control

## The name it was opened by.
var screen_name := &""
## The data it shows and the actions it can ask for: whatever its opener passed. A screen knows what type it expects.
var view_model: Variant = null


## Closes it, through [UIManagerSingleton].
func close() -> void:
	UIManager.close(self)


## Called once it's in the tree and [member view_model] is set: fill the screen from it here.
func _on_opened() -> void:
	pass


## Called as it closes, before it's freed: let go of the view model's signals here.
func _on_closed() -> void:
	pass
