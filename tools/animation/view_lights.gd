# Written by Claude (claude-opus-5-5), 2026-12-05. History: assets/scripts/animation/CHANGELOG.md.
## Three-point lighting for the animation check tools' recordings and pictures, turned with the camera so the side being watched is
## always lit from a slight angle: a key light a little to the camera's right and above it (shading that shows the body's shape and
## how it moves, with shadows), a dim fill from the left (the shadow side stays readable) and a rim light from behind on the left
## (the outline stands off the background). A fixed sun lit some views from behind and left the side facing the camera flat.
## [codeblock]
## var lights := ViewLights.new()
## add_child(lights)
## lights.aim(camera)   # again whenever the camera moves
## [/codeblock]
extends Node3D

## Each light: [degrees to the right of the camera's view, degrees above the horizon, energy, shadows]. It shines from there toward
## what the camera looks at.
const KEY := [30.0, 35.0, 0.95, true]
const FILL := [-55.0, 15.0, 0.3, false]
const RIM := [-150.0, 40.0, 0.7, false]
## The ambient light for a stage lit this way: low, so the key's shading shows.
const AMBIENT := Color(0.3, 0.31, 0.34)


func _init() -> void:
	name = "ViewLights"
	for setting: Array in [KEY, FILL, RIM]:
		var light := DirectionalLight3D.new()
		# A light shines along its -Z: yaw turns that to the left for a positive angle, so a light to the camera's right (shining
		# leftward) takes the angle as it is.
		light.rotation_degrees = Vector3(-float(setting[1]), float(setting[0]), 0.0)
		light.light_energy = setting[2]
		light.shadow_enabled = setting[3]
		light.directional_shadow_max_distance = 8.0 # the camera is a few metres off: the shadow map spent close, crisp edges
		add_child(light)


## Turns the lights to [param camera]'s heading. Only the heading: the lights keep their height above the horizon however the camera
## tilts.
func aim(camera: Camera3D) -> void:
	var forward := -camera.global_basis.z
	if Vector2(forward.x, forward.z).length() < 0.001:
		return # looking straight down or up: keep the last heading
	global_rotation = Vector3(0.0, atan2(-forward.x, -forward.z), 0.0)
