# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## What a character looks like and how its clips fit: the model, its clips' ground speeds and markers, its sockets and its height.
##
## A unit's [member PawnDefinition.look] (a [Faction] can give its own), drawn by the pawn's [PawnAnimator]. The model is a scene with a
## Skeleton3D, and usually an AnimationPlayer with the character's own clips. [member clip_scenes] add shared clips: with Godot's humanoid
## retargeting (a bone map on every skeleton, assets/3d/animations/README.md), any humanoid plays any library's clips. Abilities name a
## clip once; [member clip_names] maps a name to this character's clip where they differ.
## Paper doll: [member parts] are put on the same skeleton and [member hidden_meshes] hidden, so outfits and hair swap.
## [br]Markers (named times in a clip, such as release or foot_l) come from the clips themselves (an import of art's sidecar) or from
## [member markers], which also lets gameplay read them with no model loaded ([method marker_time]): a server times a step by them.
## Design: docs/animation/ANIMATION_PROPOSAL.md, sections 3 to 6.
class_name CharacterLook
extends Resource

## The character's model: a scene with a Skeleton3D and an AnimationPlayer with its clips.
@export var scene: PackedScene
## How tall the character is, in metres. VFX scales effects that wrap the body by it (sized for 1.6 m).
@export_range(0.1, 10.0, 0.01, "or_greater") var height := 1.6
## How much bigger the model is drawn than it was made.
@export_range(0.01, 100.0, 0.01, "or_greater") var model_scale := 1.0
## On (the default): the model faces +Z, glTF's convention and art's rig exports', so it's turned round to face the pawn's forward (-Z). Off: it
## faces -Z already.
@export var faces_plus_z := true

@export_group("Clips")
## More clips: scenes with an AnimationPlayer (a shared library such as Quaternius's), retargeted onto the same humanoid bones. The
## model's own clips win over these where names clash.
@export var clip_scenes: Array[PackedScene] = []
## The name an ability or effect gives a clip -> this character's clip, where they differ, such as {&"CastMissile":
## &"Spell_Simple_Shoot"} on a character with only the shared library.
@export var clip_names: Dictionary[StringName, StringName] = {}
## The clips for standing, walking and running (this character's names).
@export var idle_clip: StringName = &"Idle"
@export var walk_clip: StringName = &"Walk"
@export var run_clip: StringName = &"Run"
## The ground speed each locomotion clip was made for, in metres a second, so the feet don't slide: the clip plays faster or slower
## to match how fast the pawn moves.
@export_range(0.01, 20.0, 0.01, "or_greater") var walk_speed := 1.26
@export_range(0.01, 40.0, 0.01, "or_greater") var run_speed := 3.65
## The clips that loop (the export doesn't say).
@export var looping_clips: Array[StringName] = [&"Idle", &"Walk", &"Run"]
## For jumping and falling, if the character has them: the clip held while in the air. Empty: walking pauses in the air.
@export var fall_clip: StringName = &""
## Markers by clip (this character's names), for clips that don't carry their own: clip name -> {marker name: seconds}, such as
## {&"CastMissile": {&"release": 0.367}}. Markers in the clips themselves add to these.
@export var markers: Dictionary = {}

## On: hair, skirts, scarves and jiggle swing with spring-bone physics ([CharacterSpringBones]), for the parts the rig has (its J_Sec_*
## bones), on near pawns only ([member AnimationSetup.spring_bones_up_to]). A rig with none gets nothing.
@export var spring_bones := true
## A spring chain's feel by its root bone, over the default for its kind of part: a name from [constant CharacterSpringBones.KINDS],
## such as ponytail for styled hair that shouldn't sag like long loose hair ({&"J_Sec_HairBack1": &"ponytail"}).
@export var spring_kinds: Dictionary[StringName, StringName] = {}
## On: foot IK ([FootIK]) gives the character her heels in every clip (clips are flat-footed) and keeps planted feet on the ground,
## if the rig has the ground contacts (heel_l/r, toe_l/r); on near pawns only ([member AnimationSetup.ik_up_to]). A rig without them,
## such as the mannequin's, gets nothing.
@export var foot_ik := true
## On: the neck, head and eyes turn where the pawn looks ([HeadLook]), for a rig with a neck and head; on near pawns only
## ([member AnimationSetup.ik_up_to]).
@export var head_look := true

@export_group("Paper doll")
## More meshes put on the character's skeleton: scenes holding MeshInstance3Ds skinned to the same rig (an outfit, hair, a hat).
@export var parts: Array[PackedScene] = []
## Meshes of the model to hide, by node name (the outfit a part replaces).
@export var hidden_meshes: Array[StringName] = []

@export_group("Sockets")
## Sockets the rig doesn't have yet, socket name -> the bone standing in for it. A socket bone of the socket's own name, when the rig
## has one, wins. The names are VFX's (docs/vfx/VFX_STANDARDS.md section 4); the bones are the humanoid profile's, which a retargeted
## skeleton has.
@export var socket_bones: Dictionary[StringName, StringName] = {
	&"palm_l": &"LeftHand", &"palm_r": &"RightHand", &"foot_l": &"LeftFoot", &"foot_r": &"RightFoot",
	&"chest": &"UpperChest", &"head_top": &"Head", &"weapon": &"RightHand",
}

var _library: AnimationLibrary = null # every clip, found once
var _marker_cache := {} # clip -> {marker: seconds}, worked out once
var _warned_markers := false


## Every clip the character can play, under its own names: the model's, then [member clip_scenes]'. Loads them the first time.
## Null with no clips at all.
func get_library() -> AnimationLibrary:
	if _library == null:
		var merged := AnimationLibrary.new()
		var sources: Array[PackedScene] = []
		if scene:
			sources.append(scene)
		sources.append_array(clip_scenes)
		for source in sources:
			var holder := source.instantiate()
			for player: AnimationPlayer in holder.find_children("*", "AnimationPlayer", true, false):
				for library_name in player.get_animation_library_list():
					var library := player.get_animation_library(library_name)
					for clip_name in library.get_animation_list():
						if not merged.has_animation(clip_name):
							merged.add_animation(clip_name, library.get_animation(clip_name))
			holder.free()
		for clip_name in looping_clips:
			if merged.has_animation(clip_name):
				merged.get_animation(clip_name).loop_mode = Animation.LOOP_LINEAR
		if not merged.get_animation_list().is_empty():
			_library = merged
	return _library


## This character's name for a clip an ability or effect names ([member clip_names]), or the name as it is.
func resolve(clip: StringName) -> StringName:
	return clip_names.get(clip, clip)


## A clip's length in seconds (by the name an ability gives it), or 0 if the character hasn't got it.
func clip_length(clip: StringName) -> float:
	var own := resolve(clip)
	var library := get_library()
	return library.get_animation(own).length if library and library.has_animation(own) else 0.0


## A clip's markers (by the name an ability gives it), {name: seconds}: [member markers] first, then any in the clip. Empty with none.
func clip_markers(clip: StringName) -> Dictionary:
	var own := resolve(clip)
	if _marker_cache.has(own):
		return _marker_cache[own]
	var found: Dictionary = (markers.get(own, {}) as Dictionary).duplicate()
	var library := get_library()
	if library and library.has_animation(own):
		var animation := library.get_animation(own)
		for marker_name in animation.get_marker_names():
			if not found.has(marker_name):
				found[marker_name] = animation.get_marker_time(marker_name)
	_marker_cache[own] = found
	return found


## When a marker comes in a clip (by the name an ability gives it), in seconds, or -1 if it has none of that name. A server reads it
## to time a step ([member AbilityStep.length_from_marker]): give such markers in [member markers], so the model needn't be loaded there.
func marker_time(clip: StringName, marker: StringName) -> float:
	var listed: Dictionary = markers.get(resolve(clip), {})
	if listed.has(marker):
		return float(listed[marker])
	if _library == null and not _warned_markers:
		_warned_markers = true
		push_warning("CharacterLook %s: marker %s of %s isn't in its markers, so the model is loaded to find it (on a server too). List it in markers." % [resource_path, marker, clip])
	return float(clip_markers(clip).get(marker, -1.0))


## The look a pawn is drawn with: its faction's, else its unit definition's, else null (the toys).
static func of_pawn(pawn: Pawn) -> CharacterLook:
	if pawn == null:
		return null
	if pawn.faction and pawn.faction.look:
		return pawn.faction.look
	return pawn.definition.look if pawn.definition else null
