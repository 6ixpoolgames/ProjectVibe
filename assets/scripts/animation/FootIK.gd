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
## [br]On uneven ground ([member ground_height]), each planted foot also follows the ground under it: it moves by the ground's height
## there (relative to the pawn's feet), lies along it (pitched with the slope from heel to toe and rolled with it from side to side,
## within [member max_foot_tilt]), and the hips drop, smoothly, by as much as the lower foot needs so the leg can reach it.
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

## The pawn's feet: the floor is the horizontal plane through this node's origin, where [member ground_height] has no answer; null:
## the skeleton's.
var ground: Node3D = null
## The ground's height under a point, [code](x: float, z: float) -> float[/code] in world units (a terrain's
## [method TerrainGenerator.height_at]); empty: the flat floor through [member ground].
var ground_height := Callable()
## Ground further than this from the pawn's feet is ignored (a ledge's edge, or terrain not built there yet), metres.
var max_step := 0.35
## Half the sole's width, metres: the ground is sampled this far either side of the middle of the sole to roll the foot with a slope
## that runs across it.
var sole_half_width := 0.04
## How far a foot tilts at most to lie on the ground (pitch and roll together), degrees: an ankle only bends so far.
var max_foot_tilt := 30.0
## How quickly the hips follow the ground, seconds: a short smoothing, so stepping over a crease doesn't jolt the body.
var hips_seconds := 0.08
## On the ground: feet follow it and contacts are kept above it. Off (jumping, falling), the feet are only tipped.
var grounded := true
## The heel's pitch per side, in radians, read from the rest pose.
var heel_pitch := [0.0, 0.0]

var _leg_ik: TwoBoneIK3D = null
var _restore: FootIKRestore = null
var _bones := [[], []] # per side: [upper, lower, foot, toes, heel, toe] bone indices
var _hips := -1
var _hips_drop := 0.0 # how far the hips are lowered now, metres (smoothed toward what the feet need)
var _axis := [Vector3.RIGHT, Vector3.RIGHT] # per side: the left-right axis the foot tips about, in the skeleton's space
var _targets: Array[Marker3D] = []
var _poles: Array[Marker3D] = []
## Per side, the foot and toes as tipped, in the skeleton's space, for the restore step after the leg IK.
var held := [Transform3D(), Transform3D(), Transform3D(), Transform3D()]


## True when [param skeleton] has both legs and the rig's ground contacts.
static func has_contacts(skeleton: Skeleton3D) -> bool:
	if skeleton.find_bone("Hips") < 0:
		return false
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
	_hips = skeleton.find_bone("Hips")
	for s in 2:
		_bones[s] = SIDES[s].map(func(bone: String) -> int: return skeleton.find_bone(bone))
		var heel := skeleton.get_bone_global_rest(_bones[s][4]).origin
		var toe := skeleton.get_bone_global_rest(_bones[s][5]).origin
		var along := toe - heel
		heel_pitch[s] = asin(clampf(along.normalized().y, -1.0, 1.0))
		var flat := Vector3(along.x, 0.0, along.z).normalized()
		_axis[s] = Vector3.UP.cross(flat).normalized() # turning about it by a positive angle takes the toes down


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	var to_world := skeleton.global_transform
	var to_skeleton := to_world.basis.inverse()
	var floor_y := ground.global_position.y if ground else to_world.origin.y
	var needs_drop := 0.0
	var knees := [Vector3(), Vector3()]
	var aims := [Vector3(), Vector3()]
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
			var heel_ground := _ground_at(to_world * heel, floor_y)
			var toe_ground := _ground_at(to_world * toe, floor_y)
			# Follow the ground: the whole foot moves by the ground's height under it, and lies along it, turned about the ankle: pitched
			# with the slope from heel to toe and rolled with it from side to side. The ground's plane comes from four heights: under the
			# heel, under the toe, and either side of the middle of the sole.
			var heel_w := to_world * heel
			var toe_w := to_world * toe
			var along := Vector3(toe_w.x - heel_w.x, 0.0, toe_w.z - heel_w.z)
			if along.length() > 0.01:
				var across := Vector3.UP.cross(along).normalized() * sole_half_width
				var middle := (heel_w + toe_w) * 0.5
				var side_a := middle + across
				var side_b := middle - across
				var lengthwise := Vector3(along.x, toe_ground - heel_ground, along.z)
				var sideways := Vector3(side_a.x - side_b.x, _ground_at(side_a, floor_y) - _ground_at(side_b, floor_y), side_a.z - side_b.z)
				var normal := sideways.cross(lengthwise).normalized()
				if normal.y < 0.0:
					normal = -normal
				var angle := minf(Vector3.UP.angle_to(normal), deg_to_rad(max_foot_tilt))
				if angle > 0.0001:
					# The turn that lays the sole on the ground, made in the world and carried into the skeleton's space.
					var world_basis := to_world.basis.orthonormalized()
					var tilt := world_basis.inverse() * Basis(Vector3.UP.cross(normal).normalized(), angle) * world_basis
					tipped.basis = tilt * tipped.basis
					kept_toes = Transform3D(tilt * kept_toes.basis, tipped.origin + tilt * (kept_toes.origin - tipped.origin))
					heel = tipped.origin + tilt * (heel - tipped.origin)
					toe = tipped.origin + tilt * (toe - tipped.origin)
			var follow := (heel_ground + toe_ground) * 0.5 - floor_y
			# Then no contact below the ground under it (clips from other characters, crouches, landings).
			var heel_y := (to_world * heel).y + follow
			var toe_y := (to_world * toe).y + follow
			follow += maxf(maxf(heel_ground - heel_y, toe_ground - toe_y), 0.0)
			if follow != 0.0:
				var move := to_skeleton * Vector3(0.0, follow, 0.0)
				tipped.origin += move
				kept_toes.origin += move
				heel += move
				toe += move
			needs_drop = minf(needs_drop, (heel_ground + toe_ground) * 0.5 - floor_y)
		held[s * 2] = tipped
		held[s * 2 + 1] = kept_toes
		_targets[s].global_position = to_world * tipped.origin
		knees[s] = skeleton.get_bone_global_pose(bones[1]).origin
		# The knee bends toward where the foot points, while the foot is near level. A foot pitched steeply (hanging in a jog's
		# swing, flat and bare) has a heel-to-toe direction that says little and can point sideways or back, which crossed the
		# legs; there the knee bends the way the clip bends it instead: toward its side of the line from hip to ankle.
		var heel_to_toe := toe - heel
		var foot_aim := Vector3(heel_to_toe.x, 0.0, heel_to_toe.z)
		var level := foot_aim.length() / maxf(heel_to_toe.length(), 0.0001)
		foot_aim = foot_aim.normalized()
		var hip_at: Vector3 = skeleton.get_bone_global_pose(bones[0]).origin
		var leg := foot.origin - hip_at
		var along_leg := clampf((knees[s] - hip_at).dot(leg) / maxf(leg.length_squared(), 0.0001), 0.0, 1.0)
		var bend: Vector3 = knees[s] - (hip_at + leg * along_leg)
		var use_bend := (1.0 - smoothstep(0.5, 0.8, level)) * smoothstep(0.01, 0.04, bend.length())
		aims[s] = foot_aim.lerp(bend.normalized(), use_bend).normalized() if use_bend > 0.0 else foot_aim
	# The hips drop as far as the lower foot's ground is below the pawn's feet, so that leg can reach it; smoothed, and back to 0 in
	# the air or on flat ground.
	var target := needs_drop if grounded else 0.0
	_hips_drop = lerpf(_hips_drop, target, 1.0 - exp(-delta / hips_seconds)) if hips_seconds > 0.0 else target
	var drop := to_skeleton * Vector3(0.0, _hips_drop, 0.0)
	if absf(_hips_drop) > 0.0001:
		var hips := skeleton.get_bone_global_pose(_hips)
		skeleton.set_bone_global_pose(_hips, Transform3D(hips.basis, hips.origin + drop))
	for s in 2:
		# The pole sits half a metre out from the knee, the way it bends.
		_poles[s].global_position = to_world * (knees[s] + drop + aims[s] * 0.5)


## The ground's height under a point (world units), or the floor's where there's no answer or it's further than [member max_step].
func _ground_at(point: Vector3, floor_y: float) -> float:
	if not ground_height.is_valid():
		return floor_y
	var height: float = ground_height.call(point.x, point.z)
	return height if absf(height - floor_y) <= max_step else floor_y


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
