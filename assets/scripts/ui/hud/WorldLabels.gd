# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## Labels over things in the 3D world (names over pawns, debug readouts) set up one way: facing the camera, the same size on screen
## at any distance, outlined so they read over anything, drawn over the world, fading out past a distance, in the skin's font.
## [codeblock]
## pawn.add_child(WorldLabels.make("Goblin", 2.2))
## [/codeblock]
class_name WorldLabels
extends RefCounted

## Text size, in pixels on screen.
const FONT_SIZE := 28
## Past this distance (metres) the label isn't drawn.
const HIDE_BEYOND := 45.0


## A label showing [param text], [param height] metres above where it's added.
static func make(text: String, height := 2.0) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position.y = height
	apply(label)
	return label


## Gives an existing label the preset's settings.
static func apply(label: Label3D) -> void:
	var skin := UIManager.preset.skin_in_use() if Engine.get_main_loop() else null
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0015
	label.font_size = FONT_SIZE
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.no_depth_test = true
	label.double_sided = true
	label.modulate = skin.text_color if skin else Color.WHITE
	if skin and skin.body_font:
		label.font = skin.body_font
	label.visibility_range_end = HIDE_BEYOND
	label.visibility_range_end_margin = 5.0
	label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
