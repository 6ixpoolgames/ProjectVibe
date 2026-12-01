# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## The shared humanoid state machine: the AnimationTree every character uses, built from a character's clips, with the dials art tunes.
##
## One graph for every humanoid (Unreal's shared Anim Blueprint), made once per character and shared by every pawn drawn as it; each
## pawn's [PawnAnimator] only sets its parameters. From the bottom up:
## [br]- [b]locomotion[/b]: idle, walk and run in a 1D blend space on the ground speed, played faster or slower to match it.
## [br]- [b]air[/b]: the character's fall clip while off the ground, if it has one.
## [br]- [b]held[/b]: a status effect's held pose (stunned, guarding), on the whole body or the upper body by its clip's slot.
## [br]- [b]full[/b]: an action's clip over the whole body (an attack, a dodge, death), its time set from ticks.
## [br]- [b]upper[/b]: an action's clip on the spine and arms only, over the walking legs (a cast on the move).
## [br]Each layer is blended in by the animator over its clip's blend times. [member tree_root] swaps in a graph made in the editor.
## Design: docs/animation/ANIMATION_PROPOSAL.md section 5.
class_name AnimationSetup
extends Resource

## The default setup, used when a pawn's animator has none.
const DEFAULT_PATH := "res://assets/scripts/resources/animation/humanoid_setup.tres"

## The bone the upper-body slot starts from, the first of these the skeleton has: it and every bone below it play the upper-body
## clip. Spine is the humanoid profile's name (a retargeted skeleton); J_Bip_C_Spine the VRoid rig's own.
@export var upper_body_roots: Array[StringName] = [&"Spine", &"J_Bip_C_Spine"]
## The ground speed (metres a second) the blend space reaches running at, as a multiple of the character's run speed: above it the
## run plays faster still.
@export_range(1.0, 4.0, 0.05) var top_speed_factor := 1.5
## The slowest and fastest the locomotion clips play, as a multiple of their speed, when matching the ground speed.
@export_range(0.05, 1.0, 0.05) var slowest_playback := 0.5
@export_range(1.0, 5.0, 0.05) var fastest_playback := 2.0
## Below this share of the walk speed, the walk isn't sped up or slowed: it blends with the idle instead.
@export_range(0.0, 1.0, 0.05) var match_from := 0.5
## Seconds to blend into and out of the air (falling) and the held poses.
@export_range(0.0, 2.0, 0.01) var air_blend_seconds := 0.15
@export_range(0.0, 2.0, 0.01) var held_blend_seconds := 0.2
@export_group("Level of detail")
## Within this many metres of the camera, a pawn animates fully every frame (the player's own always does).
@export_range(0.0, 1000.0, 1.0, "or_greater", "suffix:m") var near_distance := 25.0
## Within this many, every [member mid_every_frames] frames, with the upper-body slot off.
@export_range(0.0, 1000.0, 1.0, "or_greater", "suffix:m") var mid_distance := 50.0
## Within this many, every [member far_every_frames] frames, walking only. Further, the pose holds (cues still fire).
@export_range(0.0, 1000.0, 1.0, "or_greater", "suffix:m") var far_distance := 90.0
@export_range(1, 30, 1) var mid_every_frames := 2
@export_range(1, 60, 1) var far_every_frames := 4
## A pawn this far or further still works out its cues this often, in frames, though its pose holds.
@export_range(1, 120, 1) var frozen_every_frames := 8
## Characters cast shadows only on these tiers and nearer: a character is many meshes, each drawn again for every shadow, so far
## shadows cost the most drawing for the least seen. Mid by default.
@export var shadows_up_to := 1 # PawnAnimator.Tier.MID
## Spring bones (hair, skirts) simulate only on these tiers and nearer; further, the bones follow the clips alone. Near by default:
## they cost a little each and are only seen up close.
@export var spring_bones_up_to := 0 # PawnAnimator.Tier.NEAR
## Foot IK (heels, feet on the ground) and the head look run only on these tiers and nearer; further, the clips' flat feet and own
## head show. Near by default: it
## costs about 22 µs a character in GDScript (11 of them Godot's TwoBoneIK3D), measured with 300 characters.
@export var ik_up_to := 0 # PawnAnimator.Tier.NEAR
@export_group("")
## A graph made in the editor, used instead of the built one. It must have the same parameter names (see the class description).
@export var tree_root: AnimationRootNode

var _built := {} # CharacterLook's instance id -> its built root


## The graph for a character, built the first time and shared after. skeleton: the character's, for the upper-body bones.
func root_for(look: CharacterLook, skeleton: Skeleton3D) -> AnimationRootNode:
	if tree_root:
		return tree_root
	var key := look.get_instance_id()
	if not _built.has(key):
		_built[key] = _build(look, skeleton)
	return _built[key]


## The default setup.
static func default_setup() -> AnimationSetup:
	return load(DEFAULT_PATH) as AnimationSetup if ResourceLoader.exists(DEFAULT_PATH) else AnimationSetup.new()


func _build(look: CharacterLook, skeleton: Skeleton3D) -> AnimationRootNode:
	var library := look.get_library()
	var clips: PackedStringArray = library.get_animation_list() if library else PackedStringArray()
	var root := AnimationNodeBlendTree.new()
	# Locomotion: idle at 0, walk and run at the speeds they were made for.
	var locomotion := AnimationNodeBlendSpace1D.new()
	locomotion.min_space = 0.0
	locomotion.max_space = look.run_speed * top_speed_factor
	locomotion.sync = true
	var points := [[look.idle_clip, 0.0], [look.walk_clip, look.walk_speed], [look.run_clip, look.run_speed]]
	for point: Array in points:
		if clips.has(String(point[0])):
			locomotion.add_blend_point(_clip_node(point[0]), point[1], -1, point[0])
	root.add_node(&"locomotion", locomotion, Vector2(0, 0))
	root.add_node(&"locomotion_speed", AnimationNodeTimeScale.new(), Vector2(200, 0))
	root.connect_node(&"locomotion_speed", 0, &"locomotion")
	var last := &"locomotion_speed"
	# Air: the fall clip, if the character has one.
	if look.fall_clip != &"" and clips.has(String(look.fall_clip)):
		root.add_node(&"air_clip", _clip_node(look.fall_clip), Vector2(200, 150))
		last = _blend(root, &"air_blend", last, &"air_clip", Vector2(400, 0))
	# The held pose, the full-body action and the upper-body action: each picks any clip.
	_add_transition(root, &"held_clip", clips, Vector2(400, 150))
	last = _blend(root, &"held_blend", last, &"held_clip", Vector2(600, 0))
	# A held pose on the upper body only (a raised shield while walking), over the legs below.
	_add_transition(root, &"held_upper_clip", clips, Vector2(500, 300))
	last = _blend(root, &"held_upper_blend", last, &"held_upper_clip", Vector2(700, 0))
	_add_transition(root, &"full_clip", clips, Vector2(600, 150))
	root.add_node(&"full_seek", AnimationNodeTimeSeek.new(), Vector2(800, 150))
	root.connect_node(&"full_seek", 0, &"full_clip")
	last = _blend(root, &"full_blend", last, &"full_seek", Vector2(1000, 0))
	_add_transition(root, &"upper_clip", clips, Vector2(1000, 150))
	root.add_node(&"upper_seek", AnimationNodeTimeSeek.new(), Vector2(1200, 150))
	root.connect_node(&"upper_seek", 0, &"upper_clip")
	last = _blend(root, &"upper_blend", last, &"upper_seek", Vector2(1400, 0))
	var upper := root.get_node(&"upper_blend") as AnimationNodeBlend2
	var held_upper := root.get_node(&"held_upper_blend") as AnimationNodeBlend2
	upper.filter_enabled = true
	held_upper.filter_enabled = true
	# The filter takes track paths as the clips write them (a retargeted clip's are %GeneralSkeleton:Bone), so they're read from
	# the clips rather than built.
	var upper_bones := {}
	for bone in _upper_body_bones(skeleton):
		upper_bones[bone] = true
	var filtered := {}
	for clip_name in clips:
		var animation := library.get_animation(clip_name)
		for track in animation.get_track_count():
			var path := animation.track_get_path(track)
			if path.get_subname_count() > 0 and upper_bones.has(String(path.get_subname(0))) and not filtered.has(path):
				filtered[path] = true
				upper.set_filter_path(path, true)
				held_upper.set_filter_path(path, true)
	root.connect_node(&"output", 0, last)
	return root


static func _clip_node(clip: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	return node


# A switch between every clip, by name (its inputs are named after the clips), that changes at once: the animator blends the layer
# in and out itself. Each input is a clip node of its own, named <switch>/<clip>.
static func _add_transition(root: AnimationNodeBlendTree, switch_name: StringName, clips: PackedStringArray, at: Vector2) -> void:
	var transition := AnimationNodeTransition.new()
	transition.xfade_time = 0.0
	root.add_node(switch_name, transition, at)
	for i in clips.size():
		transition.add_input(clips[i])
		var clip_node := StringName("%s_%s" % [switch_name, clips[i]])
		root.add_node(clip_node, _clip_node(StringName(clips[i])), at + Vector2(-200, 40 * (i + 1)))
		root.connect_node(switch_name, i, clip_node)


# Adds a Blend2 named blend_name: below is what's under it, over the layer on top. Returns its name, the new top of the chain.
static func _blend(root: AnimationNodeBlendTree, blend_name: StringName, below: StringName, over: StringName, at: Vector2) -> StringName:
	root.add_node(blend_name, AnimationNodeBlend2.new(), at)
	root.connect_node(blend_name, 0, below)
	root.connect_node(blend_name, 1, over)
	return blend_name


# The upper-body root and every bone under it.
func _upper_body_bones(skeleton: Skeleton3D) -> PackedStringArray:
	var out := PackedStringArray()
	if skeleton == null:
		return out
	var start := -1
	for bone_name in upper_body_roots:
		start = skeleton.find_bone(bone_name)
		if start >= 0:
			break
	if start < 0:
		return out
	var stack := [start]
	while not stack.is_empty():
		var bone: int = stack.pop_back()
		out.append(skeleton.get_bone_name(bone))
		stack.append_array(skeleton.get_bone_children(bone))
	return out
