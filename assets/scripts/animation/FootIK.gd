# Written by Claude (claude-opus-5-5), 2026-12-02. History: animation/CHANGELOG.md.
## Foot IK on ground contacts: puts each character's heels into every clip and keeps planted feet on the ground.
##
## Clips are flat-footed: the export takes a character's own heel out, and shared clips come from characters without heels. The rig
## marks where the footwear meets the ground as she stands: [code]heel_l[/code]/[code]heel_r[/code] under the heel's tip and
## [code]toe_l[/code]/[code]toe_r[/code] under the front of the sole (tools/blender_pipeline/courier/rig/rig_build.py in the art
## workspace). After the animation, each foot is tipped about its ankle by the heel's pitch (the heel-to-toe line's slope with the
## foot flat in the rest pose, read once, so no setting), its toes are kept at their angle, and on the ground a contact that would go
## below the floor lifts the foot onto it; then a two-bone leg IK (Godot's [TwoBoneIK3D]) bends the leg to reach, and the feet and
## toes are put back as tipped. A character's heel comes from her own footwear.
## [br]The [PawnAnimator] adds it to a character whose look asks for it ([member CharacterLook.foot_ik]) and whose rig has the
## contacts, ahead of the spring bones, and runs it on near pawns ([member AnimationSetup.ik_up_to]). The floor is the plane through
## the [member ground] node's origin (the pawn's feet).
## [codeblock]
## var feet := FootIK.add_to(skeleton, character)   # null for a rig without contacts
## feet.set_on(false)                               # off: the clips' flat feet
## [/codeblock]
class_name FootIK
extends SkeletonModifier3D

## Per side, left then right: the leg's bones (retargeted humanoid names) and the rig's two ground contacts.
const SIDES := [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "heel_l", "toe_l"],
		["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes", "heel_r", "toe_r"]]

## The floor is the horizontal plane through this node's origin; null: the skeleton's.
var ground: Node3D = null
## On the ground: contacts are kept above the floor. Off (jumping, falling), the feet are only tipped.
var grounded := true
## The heel's pitch per side, in radians, read from the rest pose.
var heel_pitch := [0.0, 0.0]

var _leg_ik: TwoBoneIK3D = null
var _restore: FootIKRestore = null
var _bones := [[], []] # per side: [upper, lower, foot, toes, heel, toe] bone indices
var _axis := [Vector3.RIGHT, Vector3.RIGHT] # per side: the left-right axis the foot tips about, in the skeleton's space
var _targets: Array[Marker3D] = []
var _poles: Array[Marker3D] = []
## Per side, the foot and toes as tipped, in the skeleton's space, for the restore step after the leg IK.
var held := [Transform3D(), Transform3D(), Transform3D(), Transform3D()]


## True when [param skeleton] has both legs and the rig's ground contacts.
static func has_contacts(skeleton: Skeleton3D) -> bool:
	for side in SIDES:
		for bone: String in side:
			if skeleton.find_bone(bone) < 0:
				return false
	return true


## Adds the foot IK to [param skeleton] (once the character is in the tree), with the floor through [param on_ground]'s origin, and
## returns it; null for a rig without the contacts. Three modifiers, in order: this, the leg IK, the restore step.
static func add_to(skeleton: Skeleton3D, on_ground: Node3D) -> FootIK:
	if not has_contacts(skeleton):
		return null
	var feet := FootIK.new()
	feet.name = "FootIK"
	feet.ground = on_ground
	skeleton.add_child(feet)
	feet._read_rig(skeleton)
	feet._leg_ik = TwoBoneIK3D.new()
	feet._leg_ik.name = "FootLegIK"
	skeleton.add_child(feet._leg_ik)
	feet._leg_ik.set_setting_count(2)
	for s in 2:
		var target := Marker3D.new()
		var pole := Marker3D.new()
		target.top_level = true
		pole.top_level = true
		feet.add_child(target)
		feet.add_child(pole)
		feet._targets.append(target)
		feet._poles.append(pole)
		feet._leg_ik.set_root_bone_name(s, SIDES[s][0])
		feet._leg_ik.set_middle_bone_name(s, SIDES[s][1])
		feet._leg_ik.set_end_bone_name(s, SIDES[s][2])
		feet._leg_ik.set_target_node(s, feet._leg_ik.get_path_to(target))
		feet._leg_ik.set_pole_node(s, feet._leg_ik.get_path_to(pole))
	feet._restore = FootIKRestore.new()
	feet._restore.name = "FootIKRestore"
	feet._restore.feet = feet
	skeleton.add_child(feet._restore)
	return feet


## Switches all three steps on or off together.
func set_on(on: bool) -> void:
	active = on
	_leg_ik.active = on
	_restore.active = on


func _read_rig(skeleton: Skeleton3D) -> void:
	for s in 2:
		_bones[s] = SIDES[s].map(func(bone: String) -> int: return skeleton.find_bone(bone))
		var heel := skeleton.get_bone_global_rest(_bones[s][4]).origin
		var toe := skeleton.get_bone_global_rest(_bones[s][5]).origin
		var along := toe - heel
		heel_pitch[s] = asin(clampf(along.normalized().y, -1.0, 1.0))
		var flat := Vector3(along.x, 0.0, along.z).normalized()
		_axis[s] = Vector3.UP.cross(flat).normalized() # turning about it by a positive angle takes the toes down


func _process_modification() -> void:
	var skeleton := get_skeleton()
	var to_world := skeleton.global_transform
	var floor_y := ground.global_position.y if ground else to_world.origin.y
	for s in 2:
		var bones: Array = _bones[s]
		var foot := skeleton.get_bone_global_pose(bones[2])
		var toes := skeleton.get_bone_global_pose(bones[3])
		var turn := Basis(_axis[s], heel_pitch[s])
		var tipped := Transform3D(turn * foot.basis, foot.origin)
		var kept_toes := Transform3D(toes.basis, foot.origin + turn * (toes.origin - foot.origin))
		var heel := tipped.origin + turn * (skeleton.get_bone_global_pose(bones[4]).origin - foot.origin)
		var toe := tipped.origin + turn * (skeleton.get_bone_global_pose(bones[5]).origin - foot.origin)
		if grounded:
			var lowest := minf((to_world * heel).y, (to_world * toe).y)
			if lowest < floor_y:
				var lift := to_world.basis.inverse() * Vector3(0.0, floor_y - lowest, 0.0)
				tipped.origin += lift
				kept_toes.origin += lift
				toe += lift
				heel += lift
		held[s * 2] = tipped
		held[s * 2 + 1] = kept_toes
		_targets[s].global_position = to_world * tipped.origin
		# The knee bends toward where the foot points.
		var knee := skeleton.get_bone_global_pose(bones[1]).origin
		var ahead := Vector3(toe.x - heel.x, 0.0, toe.z - heel.z).normalized()
		_poles[s].global_position = to_world * (knee + ahead * 0.5)


## The last of the foot IK's steps: after the leg IK has moved the ankles (and turned the feet with the legs), puts each foot and its
## toes back as the [FootIK] tipped them.
class FootIKRestore extends SkeletonModifier3D:
	var feet: FootIK

	func _process_modification() -> void:
		var skeleton := get_skeleton()
		for s in 2:
			var bones: Array = feet._bones[s]
			var foot: Transform3D = feet.held[s * 2]
			var toes: Transform3D = feet.held[s * 2 + 1]
			skeleton.set_bone_global_pose(bones[2], Transform3D(foot.basis, skeleton.get_bone_global_pose(bones[2]).origin))
			skeleton.set_bone_global_pose(bones[3], Transform3D(toes.basis, skeleton.get_bone_global_pose(bones[3]).origin))
