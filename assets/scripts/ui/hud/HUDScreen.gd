# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The player's HUD: a screen on the HUD layer holding [ScreenRegions], always beside play (it never takes the game's input or pauses
## it). [method UIManagerSingleton.hud] opens it on first use.
class_name HUDScreen
extends UIScreen

## Where its panels go.
var regions: ScreenRegions
## How big its panels are: the regions drawn at this scale, still reaching the screen's edges and corners
## ([member UIPlayerSettings.hud_scale] sets it). Anything else on the HUD (nameplates, floating numbers) keeps its size.
var hud_scale := 1.0:
	set(value):
		hud_scale = clampf(value, 0.1, 4.0) if is_finite(value) else 1.0
		_fit_regions()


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
	# Sized by hand rather than anchored: a scaled control anchored to the full screen would reach past it.
	regions.set_anchors_preset(Control.PRESET_TOP_LEFT)
	resized.connect(_fit_regions)
	hud_scale = UIManager.player_settings.hud_scale if UIManager.player_settings else 1.0


func _fit_regions() -> void:
	if regions == null:
		return
	regions.scale = Vector2.ONE * hud_scale
	regions.position = Vector2.ZERO
	regions.size = size / hud_scale
