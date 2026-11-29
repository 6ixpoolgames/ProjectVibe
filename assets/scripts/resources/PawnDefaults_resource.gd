# Written by Claude (claude-opus-5-5), 2026-11-07. History: resources/CHANGELOG.md.
## The parts every pawn gets unless its own scene already has one of the same name, and other game-wide pawn settings.
##
## PawnInitializer reads this (pawn spec section 11). One file per game (resources/pawn_defaults.tres), so a designer changes every
## pawn's defaults in one place.
## [br]
## Each part is a small scene, so its settings can be changed in the editor. A part's name is its scene's root node name, and a pawn
## that has a child with that name keeps its own. Parts are added in this list's order, the same on every machine. A part's
## components (children its scene instances from scenes of their own, like the AIManager's) are filled in the same way.
extends Resource
class_name PawnDefaultsRes

## The default parts, in the order they're added.
@export var parts: Array[PackedScene] = []
## Scenes that replace a part or a component of the same name (its root node's name) for every pawn: a game's AI brain (an
## AIBehaviourManager scene with its behaviours, used instead of the AIManager's behaviour-less one), stats of its own. A pawn's
## definition ([PawnDefinition]) can replace them again, and the pawn scene's own node wins over both.
@export var replacements: Array[PackedScene] = []
## How far a pawn that keeps the world loaded (a player's, or one whose PawnStreamingSource has keeps_world_loaded on) loads ground around it, in metres.
@export_range(0.0, 2000.0, 1.0, "or_greater") var world_load_distance := 320.0
## How far nav is built around such a pawn, in metres. Building nav as far out as the ground would be slow (about 100 tiles a chunk),
## so it's shorter. 0 builds none. It can't exceed world_load_distance.
@export_range(0.0, 2000.0, 1.0, "or_greater") var world_nav_distance := 128.0


## The replacement for a part or component of this name, or null.
func replacement_for(part_name: StringName) -> PackedScene:
	for scene in replacements:
		if scene and PawnInitializer.part_name_of(scene) == part_name:
			return scene
	return null
