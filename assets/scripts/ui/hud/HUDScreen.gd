# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The player's HUD: a screen on the HUD layer holding [ScreenRegions], always beside play (it never takes the game's input or pauses
## it). [method UIManagerSingleton.hud] opens it on first use.
class_name HUDScreen
extends UIScreen

## Where its panels go.
var regions: ScreenRegions


func _init() -> void:
	name = "HUD"
	layer = UILayers.Layer.HUD
	input_mode = InputMode.GAME_AND_UI
	closes_on_back = false
	shows_cursor = false # beside play: the game keeps its mouse
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	regions = ScreenRegions.new()
	add_child(regions)
