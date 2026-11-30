# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## Nine regions of the screen (the corners, the edges' middles, the centre) where HUD panels stack instead of overlapping: a panel asks
## for a region rather than a position. Panels in a region stack in their order (top regions downward, bottom ones upward).
## [codeblock]
## UIManager.hud().regions.add(health_bar, ScreenRegions.Region.TOP_LEFT)
## [/codeblock]
class_name ScreenRegions
extends Control

## Where on the screen a region is.
enum Region { TOP_LEFT, TOP, TOP_RIGHT, LEFT, CENTER, RIGHT, BOTTOM_LEFT, BOTTOM, BOTTOM_RIGHT }

## The gap kept from the screen's edges, in pixels.
@export var margin := 16.0
## The gap between panels in a region, in pixels.
@export var spacing := 8.0

var _regions := {}


func _init() -> void:
	name = "Regions"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var presets := {
		Region.TOP_LEFT: Control.PRESET_TOP_LEFT, Region.TOP: Control.PRESET_CENTER_TOP, Region.TOP_RIGHT: Control.PRESET_TOP_RIGHT,
		Region.LEFT: Control.PRESET_CENTER_LEFT, Region.CENTER: Control.PRESET_CENTER, Region.RIGHT: Control.PRESET_CENTER_RIGHT,
		Region.BOTTOM_LEFT: Control.PRESET_BOTTOM_LEFT, Region.BOTTOM: Control.PRESET_CENTER_BOTTOM,
		Region.BOTTOM_RIGHT: Control.PRESET_BOTTOM_RIGHT,
	}
	for region: Region in presets:
		var box := VBoxContainer.new()
		box.name = Region.keys()[region].to_pascal_case()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override(&"separation", int(spacing))
		var preset: Control.LayoutPreset = presets[region]
		box.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, int(margin))
		# Grow away from the edge it sits on, so a region fills inward as panels are added.
		var key := String(Region.keys()[region])
		box.grow_horizontal = Control.GROW_DIRECTION_END if key.ends_with("LEFT") else (Control.GROW_DIRECTION_BEGIN if key.ends_with("RIGHT") else Control.GROW_DIRECTION_BOTH)
		box.grow_vertical = Control.GROW_DIRECTION_END if key.begins_with("TOP") else (Control.GROW_DIRECTION_BEGIN if key.begins_with("BOTTOM") else Control.GROW_DIRECTION_BOTH)
		if key.begins_with("BOTTOM"):
			box.alignment = BoxContainer.ALIGNMENT_END
		if key.ends_with("RIGHT"):
			box.size_flags_horizontal = Control.SIZE_SHRINK_END
		add_child(box)
		_regions[region] = box


## Puts [param panel] in [param region], at [param order] among the panels there (lower first; equal orders keep the order added).
func add(panel: Control, region: Region, order := 0) -> Control:
	var box: VBoxContainer = _regions[region]
	panel.set_meta(&"region_order", order)
	box.add_child(panel)
	var position_in_box := 0
	for child in box.get_children():
		if child != panel and int(child.get_meta(&"region_order", 0)) <= order:
			position_in_box += 1
	box.move_child(panel, position_in_box)
	if region in [Region.TOP_RIGHT, Region.RIGHT, Region.BOTTOM_RIGHT]:
		panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	return panel


## The container for [param region]: its panels are its children.
func region_node(region: Region) -> VBoxContainer:
	return _regions[region]
