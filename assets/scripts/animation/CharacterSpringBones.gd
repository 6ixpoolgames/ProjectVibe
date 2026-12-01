# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md (before: vfx/CHANGELOG.md).
## Spring-bone physics for the rigged characters (the courier, Nightshade): jiggle on the bust and backside, sway on the skirt,
## satchel, scarf tails and hair. The [PawnAnimator] adds it to a character whose look asks for it ([member CharacterLook.spring_bones])
## and runs it on the near tier only.
##
## [method add_to] puts one [SpringBoneSimulator3D] on a character's skeleton, with a chain for every part its rig has (the rig's
## J_Sec_* bones, made by tools/blender_pipeline/courier/rig/rig_build.py in the art workspace), and collision shapes on the head,
## chest and thighs so hair and skirts don't pass through the body. Each kind of part has its own feel ([constant KINDS]).
## [codeblock]
## var springs := CharacterSpringBones.add_to(skeleton)   # after the character is in the tree
## springs.active = false                                  # off: the bones follow the animation only
## [/codeblock]
class_name CharacterSpringBones
extends RefCounted

## How each kind of part moves: [stiffness, drag, gravity (m/s^2, down), radius (m) for collisions]. Stiffness pulls a bone back to
## where the animation puts it; drag slows it; together they set how bouncy it is. Jiggle is stiff with little drag: quick and springy.
const KINDS := {
	"jiggle": [1.6, 0.14, 0.0, 0.0],
	"skirt": [1.1, 0.35, 0.6, 0.03],
	"satchel": [0.55, 0.22, 2.0, 0.05],
	"scarf": [0.45, 0.3, 1.2, 0.02],
	"hair_short": [1.2, 0.4, 0.4, 0.02],
	"hair_long": [0.65, 0.35, 0.8, 0.025],
}
## Chains: [kind, root bone, end bone]; an end that's the root's own last bone is extended by its length. Bones a rig doesn't have
## are skipped, so one list serves every character on the base.
const CHAINS := [
	["jiggle", "J_Sec_L_Bust1", "J_Sec_L_Bust2"], ["jiggle", "J_Sec_R_Bust1", "J_Sec_R_Bust2"],
	["jiggle", "J_Sec_L_Butt1", "J_Sec_L_Butt1"], ["jiggle", "J_Sec_R_Butt1", "J_Sec_R_Butt1"],
	["skirt", "J_Sec_L_SkirtFront", "J_Sec_L_SkirtFront_end"], ["skirt", "J_Sec_R_SkirtFront", "J_Sec_R_SkirtFront_end"],
	["skirt", "J_Sec_L_SkirtSide", "J_Sec_L_SkirtSide_end"], ["skirt", "J_Sec_R_SkirtSide", "J_Sec_R_SkirtSide_end"],
	["skirt", "J_Sec_L_SkirtBack", "J_Sec_L_SkirtBack_end"], ["skirt", "J_Sec_R_SkirtBack", "J_Sec_R_SkirtBack_end"],
	["satchel", "J_Sec_Satchel1", "J_Sec_Satchel2"],
	["scarf", "J_Sec_L_ScarfTail1", "J_Sec_L_ScarfTail3"], ["scarf", "J_Sec_R_ScarfTail1", "J_Sec_R_ScarfTail3"],
]
const HAIR_SECTORS := ["Front", "FrontLeft", "Left", "BackLeft", "Back", "BackRight", "Right", "FrontRight"]
## Collision shapes: [bone, radius, offset from the bone (m, the bone's space)]. Spheres down the head, neck, chest, spine and hips (a
## scarf or long hair swinging forward on a stop stays outside the body), capsules on the thighs.
const BODY_SPHERES := [["Head", 0.095, Vector3(0, 0.07, 0)], ["UpperChest", 0.11, Vector3(0, 0.02, 0)], ["Neck", 0.06, Vector3.ZERO],
	["Spine", 0.115, Vector3.ZERO], ["Hips", 0.13, Vector3(0, 0.03, 0)]]
const THIGHS := [["LeftUpperLeg", 0.075], ["RightUpperLeg", 0.075]]


## Adds the physics to [param skeleton] and returns it. Call it once the character is in the tree.
static func add_to(skeleton: Skeleton3D) -> SpringBoneSimulator3D:
	var springs := SpringBoneSimulator3D.new()
	springs.name = "SpringBones"
	skeleton.add_child(springs)
	var chains := chains_of(skeleton)
	springs.set_setting_count(chains.size())
	for i in chains.size():
		var chain: Array = chains[i]
		var feel: Array = KINDS[chain[0]]
		springs.set_root_bone_name(i, chain[1])
		springs.set_end_bone_name(i, chain[2])
		# A chain that ends on a bone with no child to aim at is extended by a short tip, so its last bone swings too.
		var ends_on_tip: bool = not chain[2].ends_with("_end")
		springs.set_extend_end_bone(i, ends_on_tip)
		if ends_on_tip:
			springs.set_end_bone_length(i, 0.06)
		springs.set_stiffness(i, feel[0])
		springs.set_drag(i, feel[1])
		springs.set_gravity(i, feel[2])
		springs.set_radius(i, feel[3])
		if feel[3] > 0.0:
			springs.set_enable_all_child_collisions(i, true)
	for entry in BODY_SPHERES:
		if skeleton.find_bone(entry[0]) >= 0:
			var sphere := SpringBoneCollisionSphere3D.new()
			sphere.set("bone_name", entry[0])
			sphere.set("position_offset", entry[2])
			sphere.radius = entry[1]
			springs.add_child(sphere)
	for entry in THIGHS:
		if skeleton.find_bone(entry[0]) >= 0:
			var capsule := SpringBoneCollisionCapsule3D.new()
			capsule.set("bone_name", entry[0])
			capsule.radius = entry[1]
			capsule.height = 0.42
			capsule.set("position_offset", Vector3(0, 0.2, 0))
			springs.add_child(capsule)
	return springs


## The chains this skeleton's rig has: [kind, root bone, end bone] for each part in [constant CHAINS] and each hair sector. Empty for a
## rig with no J_Sec_* parts (the mannequin), which needs no springs.
static func chains_of(skeleton: Skeleton3D) -> Array:
	var chains: Array = []
	for chain in CHAINS:
		if skeleton.find_bone(chain[1]) >= 0 and skeleton.find_bone(chain[2]) >= 0:
			chains.append(chain)
	for sector in HAIR_SECTORS:
		var first := "J_Sec_Hair%s1" % sector
		if skeleton.find_bone(first) < 0:
			continue
		var count := 1
		while skeleton.find_bone("J_Sec_Hair%s%d" % [sector, count + 1]) >= 0:
			count += 1
		chains.append(["hair_long" if count > 2 else "hair_short", first, "J_Sec_Hair%s%d" % [sector, count]])
	return chains
