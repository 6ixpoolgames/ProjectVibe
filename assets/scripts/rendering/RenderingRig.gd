# Written by Claude (claude-opus-5-5), 2026-12-06. History: rendering/CHANGELOG.md.
class_name RenderingRig
extends Node3D
## The house sun and environment that scenes start from (docs/rendering/RENDERING_PROPOSAL.md, section 2).
##
## Instance [code]assets/scenes/rendering/rendering_rig.tscn[/code] in a level or sample instead of adding a sun and a
## WorldEnvironment of its own, so every scene is lit the same way and a change to the house look reaches them all. The
## environment is [code]assets/scripts/resources/rendering/house_environment.tres[/code]: Linear tonemapping and glow, a low flat
## ambient, depth fog toward the horizon, and no global illumination or screen-space effects. A scene changes only what it
## needs through the settings below, or by giving the WorldEnvironment another environment.

## How far the sun's shadows reach, in metres. Short keeps them sharp near the camera; a scene seen from far up needs more.
@export var shadow_distance := 120.0:
	set(value):
		shadow_distance = value
		if is_node_ready():
			sun.directional_shadow_max_distance = value
## The sun's strength (1 = the house look).
@export_range(0.0, 4.0, 0.05) var sun_energy := 1.0:
	set(value):
		sun_energy = value
		if is_node_ready():
			sun.light_energy = value

## The rig's directional light.
@onready var sun: DirectionalLight3D = $Sun
## The rig's environment node.
@onready var world_environment: WorldEnvironment = $WorldEnvironment


func _ready() -> void:
	sun.directional_shadow_max_distance = shadow_distance
	sun.light_energy = sun_energy
