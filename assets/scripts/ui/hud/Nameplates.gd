# Written by Claude (claude-opus-5-5), 2026-12-01. History: ui/CHANGELOG.md.
## Nameplates: a name and a health bar over characters in the world, drawn on the HUD (sharp at any distance, in the skin's look),
## following each one on screen. Shown always, or only once hurt or picked out ([member show_when]); hidden past [member max_distance] and
## behind the camera.
## [codeblock]
## nameplates.track(goblin, "Goblin", Vector3.UP * 2.3)
## nameplates.set_health(goblin, 60, 100)
## nameplates.set_highlighted(goblin, true)   # the player's target, say
## [/codeblock]
class_name Nameplates
extends Control

## When a plate shows.
enum Show {
	ALWAYS,         ## always, in range
	HURT,           ## once its Health is below full, or it's highlighted
	HIGHLIGHTED,    ## only while highlighted (the player's target, the one under the cursor)
}

## When plates show.
@export var show_when := Show.HURT
## Past this distance from the camera (metres) plates hide.
@export_range(5.0, 300.0, 1.0, "suffix:m") var max_distance := 35.0
## The health bar's width, in pixels.
@export_range(30.0, 300.0, 1.0, "suffix:px") var bar_width := 90.0
## Plates show their name over the bar. Off: the bar alone.
@export var show_names := true
## Plates' bars draw the skin's meter art ([member StatBar.use_skin_art]). Off: flat bars.
@export var meter_art := true
## The bar's height, in pixels.
@export_range(3.0, 30.0, 1.0, "suffix:px") var bar_height := 7.0
## Plates shrink with distance down to this share of their size, at [member max_distance].
@export_range(0.2, 1.0, 0.05) var far_scale := 0.6

var _plates := {} # instance id -> {target (instance id), offset, root, name_label, bar, highlighted, hurt}


func _init() -> void:
	name = "Nameplates"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Puts a plate over [param target] reading [param plate_name], [param offset] above its origin. It goes when the target leaves the
## tree.
func track(target: Node3D, plate_name: String, offset := Vector3(0, 2.2, 0)) -> void:
	var key := target.get_instance_id()
	if _plates.has(key):
		_plates[key]["name_label"].text = plate_name
		_plates[key]["offset"] = offset
		return
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override(&"separation", 1)
	var name_label := Label.new()
	name_label.text = plate_name
	name_label.theme_type_variation = UISkin.HUD_SMALL
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.visible = show_names
	root.add_child(name_label)
	var bar := StatBar.new()
	bar.custom_minimum_size = Vector2(bar_width, bar_height)
	bar.use_skin_art = meter_art
	bar.show_readout = false
	root.add_child(bar)
	add_child(root)
	_plates[key] = {"target": key, "offset": offset, "root": root, "name_label": name_label, "bar": bar, "highlighted": false, "hurt": false}
	target.tree_exiting.connect(untrack.bind(target), CONNECT_ONE_SHOT)


## Takes [param target]'s plate away.
func untrack(target: Node3D) -> void:
	var plate: Dictionary = _plates.get(target.get_instance_id(), {})
	if plate.is_empty():
		return
	(plate["root"] as Node).queue_free()
	_plates.erase(target.get_instance_id())


## Sets the bar of [param target]'s plate: [param current] of [param most].
func set_health(target: Node3D, current: float, most: float) -> void:
	var plate: Dictionary = _plates.get(target.get_instance_id(), {})
	if plate.is_empty():
		return
	var bar: StatBar = plate["bar"]
	if not is_equal_approx(bar.max_value, most):
		bar.max_value = most
	if not is_equal_approx(bar.value, current):
		bar.value = current
	plate["hurt"] = current < most - 0.01


## Picks [param target]'s plate out (the player's target): shown whatever [member show_when] says, and brighter.
func set_highlighted(target: Node3D, on: bool) -> void:
	var plate: Dictionary = _plates.get(target.get_instance_id(), {})
	if not plate.is_empty():
		plate["highlighted"] = on


## True if [param target] has a plate.
func is_tracked(target: Node3D) -> bool:
	return _plates.has(target.get_instance_id())


## How many characters have a plate.
func tracked_count() -> int:
	return _plates.size()


## True if [param target]'s plate shows now.
func is_showing(target: Node3D) -> bool:
	var plate: Dictionary = _plates.get(target.get_instance_id(), {})
	return not plate.is_empty() and (plate["root"] as Control).visible


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for plate: Dictionary in _plates.values():
		var target := instance_from_id(plate["target"]) as Node3D
		var root: Control = plate["root"]
		var wanted: bool = plate["highlighted"] or show_when == Show.ALWAYS or (show_when == Show.HURT and plate["hurt"])
		var point: Vector3 = target.global_transform * plate["offset"] if target else Vector3.ZERO
		var distance := camera.global_position.distance_to(point) if camera and target else INF
		if not wanted or target == null or camera == null or distance > max_distance or camera.is_position_behind(point):
			root.visible = false
			continue
		root.visible = true
		var shrink := lerpf(1.0, far_scale, clampf(distance / max_distance, 0.0, 1.0))
		root.scale = Vector2.ONE * shrink
		root.reset_size()
		root.pivot_offset = Vector2(root.size.x / 2.0, root.size.y)
		root.position = camera.unproject_position(point) - Vector2(root.size.x / 2.0, root.size.y)
		root.modulate = Color(1.25, 1.25, 1.25) if plate["highlighted"] else Color.WHITE
