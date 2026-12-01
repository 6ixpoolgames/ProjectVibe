# Written by Claude (claude-opus-5-5), 2026-12-02. History: animation/CHANGELOG.md.
## The head follows where the pawn looks: the neck takes part of the turn, the head the rest, and the eyes a last small part.
##
## Three of Godot's [LookAtModifier3D]s on the skeleton, nearest the body first: the neck (part of the turn, [constant NECK_SHARE]),
## the head (to the target, within [constant HEAD_YAW_LIMIT] side to side and [constant HEAD_PITCH_LIMIT] up and down) and the eyes,
## if the rig has them (within [constant EYE_LIMIT]). They all aim at one point, [member aim_distance] out from the head along the look
## direction, and ease toward it when it moves ([constant EASE_SECONDS]). Each bone's forward and up axes are worked out from the rest
## pose (whichever of its axes points nearest the model's front and up), so any humanoid rig works without settings.
## [br]The [PawnAnimator] adds it to a character whose look asks for it ([member CharacterLook.head_look]), after the foot IK and
## before the spring bones (so hair swings from where the head ends up), and each update gives it the pawn's look direction and a
## weight: it fades out while a full-body action plays, so the clip's own head motion shows.
## [codeblock]
## var head := HeadLook.add_to(skeleton, character)   # null for a rig without a neck and head
## head.aim(look_direction, 1.0)                       # world direction, weight
## [/codeblock]
class_name HeadLook
extends RefCounted

## The share of the turn the neck takes; the head does the rest.
const NECK_SHARE := 0.4
## How far the neck turns at most, degrees.
const NECK_LIMIT := 30.0
## How far the head turns at most from the neck, side to side and up and down, degrees. With the neck's share, the most the head
## turns from the body is [constant HEAD_YAW_LIMIT] + [constant NECK_SHARE] x [constant NECK_LIMIT]: 82 degrees side to side.
const HEAD_YAW_LIMIT := 70.0
const HEAD_PITCH_LIMIT := 40.0
## How far the eyes turn at most, degrees, after the head.
const EYE_LIMIT := 25.0
## How long the look takes to reach a new target, seconds.
const EASE_SECONDS := 0.15
## How far out the look's target sits, metres: far enough that the two eyes and the head aim the same way.
var aim_distance := 10.0

var _model: Node3D = null
var _target: Marker3D = null
var _head_bone := -1
var _skeleton: Skeleton3D = null
## The look-at modifiers, nearest the body first.
var modifiers: Array[LookAtModifier3D] = []
var _shares: Array[float] = []
var _on := true


## True when [param skeleton] has a neck and a head (retargeted humanoid names).
static func has_bones(skeleton: Skeleton3D) -> bool:
	return skeleton.find_bone("Neck") >= 0 and skeleton.find_bone("Head") >= 0


## Adds the look to [param skeleton] (once the character is in the tree); [param model] is the character's root, whose front is +Z.
## Returns null for a rig without a neck and head.
static func add_to(skeleton: Skeleton3D, model: Node3D) -> HeadLook:
	if not has_bones(skeleton):
		return null
	var look := HeadLook.new()
	look._skeleton = skeleton
	look._model = model
	look._head_bone = skeleton.find_bone("Head")
	look._target = Marker3D.new()
	look._target.name = "HeadLookTarget"
	look._target.top_level = true
	skeleton.add_child(look._target)
	look._add(skeleton, "Neck", NECK_SHARE, NECK_LIMIT, NECK_LIMIT)
	look._add(skeleton, "Head", 1.0, HEAD_YAW_LIMIT, HEAD_PITCH_LIMIT)
	for eye in ["LeftEye", "RightEye"]:
		if skeleton.find_bone(eye) >= 0:
			look._add(skeleton, eye, 1.0, EYE_LIMIT, EYE_LIMIT)
	look.aim(Vector3.ZERO, 1.0)
	return look


## Aims at [param direction] (world, from the head; zero: straight ahead along the model's front) with [param weight] 0..1.
func aim(direction: Vector3, weight: float) -> void:
	if not is_instance_valid(_skeleton):
		return
	var head := _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_bone).origin
	var forward := direction.normalized() if direction.length_squared() > 1e-8 else _model.global_basis.z.normalized()
	_target.global_position = head + forward * aim_distance
	for i in modifiers.size():
		modifiers[i].influence = _shares[i] * clampf(weight, 0.0, 1.0)


## Switches the look on or off (off: the clips' own head).
func set_on(on: bool) -> void:
	_on = on
	for modifier in modifiers:
		modifier.active = on


func is_on() -> bool:
	return _on


func _add(skeleton: Skeleton3D, bone_name: String, share: float, yaw_limit: float, pitch_limit: float) -> void:
	var bone := skeleton.find_bone(bone_name)
	var modifier := LookAtModifier3D.new()
	modifier.name = "HeadLook_" + bone_name
	skeleton.add_child(modifier)
	modifier.bone = bone
	modifier.target_node = modifier.get_path_to(_target)
	# The bone's axes nearest the model's front and up, from the rest pose.
	var rest := skeleton.get_bone_global_rest(bone).basis.orthonormalized()
	var to_model := (_model.global_transform.affine_inverse() * skeleton.global_transform).basis.orthonormalized()
	var front := to_model.inverse() * Vector3(0, 0, 1)
	var up := to_model.inverse() * Vector3(0, 1, 0)
	modifier.forward_axis = _nearest_axis(rest, front)
	modifier.primary_rotation_axis = _nearest_axis(rest, up) / 2 # BoneAxis (+X, -X, +Y...) to Vector3.Axis (X, Y, Z)
	modifier.duration = EASE_SECONDS
	modifier.transition_type = Tween.TRANS_SINE
	modifier.ease_type = Tween.EASE_OUT
	modifier.use_angle_limitation = true
	modifier.symmetry_limitation = true
	# With symmetric limits, Godot's limit angle is the whole range, both sides together: twice the turn allowed each way.
	modifier.primary_limit_angle = deg_to_rad(yaw_limit * 2.0)
	modifier.secondary_limit_angle = deg_to_rad(pitch_limit * 2.0)
	modifier.primary_damp_threshold = 0.8
	modifier.secondary_damp_threshold = 0.8
	modifiers.append(modifier)
	_shares.append(share)


# Which of the bone's six axis directions (as SkeletonModifier3D.BoneAxis: +X, -X, +Y, -Y, +Z, -Z) points nearest [param direction].
static func _nearest_axis(basis: Basis, direction: Vector3) -> int:
	var best := 0
	var best_dot := -INF
	for i in 6:
		var axis := basis[i / 2] * (1.0 if i % 2 == 0 else -1.0)
		var dot := axis.normalized().dot(direction.normalized())
		if dot > best_dot:
			best_dot = dot
			best = i
	return best
