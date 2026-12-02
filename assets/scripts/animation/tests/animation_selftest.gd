## Written by Claude (claude-opus-5-5), 2026-12-01: headless self-test for animation v0 (docs/animation/ANIMATION_PROPOSAL.md): a unit
## with a look is drawn as its character, the toys hidden, its tree built from the shared setup; walking drives the locomotion blend at
## the drawn ground speed; an ability's clip plays on its slot with its time from ticks, and its start and marker cues fire once each;
## a status effect's held pose and cues; a cue's key fires once; sockets on the rig and on a toy; a step timed by a clip's marker; the
## pass counts its animators by tier. Visual parts run headless here (RunEnvironment.visuals_without_display).
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/animation/tests/animation_selftest.tscn"
extends SelfTest

const BODY := "res://assets/scenes/samples/unit_body.tscn"
const LOOK := "res://assets/scripts/resources/animation/mannequin_look.tres" # committed (CC0); art's characters aren't
const ABILITIES := "res://assets/scripts/resources/units/archer_abilities.tres"
const GUARD := "res://assets/scripts/resources/effects/guard_stance.tres"

var _cues: Array = [] # [cue, data] as they fire


func _ready() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	RunEnvironment.visuals_without_display = true
	print("--- Animation self-test ---")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	GameplayCues.hub().fired.connect(func(cue: StringName, _pawn: Pawn, data: Dictionary) -> void: _cues.append([cue, data]))
	_test_look()
	_test_cue_keys()
	var courier := _spawn(_definition(load(LOOK)), Vector3(0, 0.1, 0))
	var toy := _spawn(_definition(null), Vector3(10, 0.1, 0))
	await _frames(5)
	_test_built(courier, toy)
	await _test_walking(courier)
	await _test_action(courier)
	await _test_held(courier)
	await _test_dash(courier)
	_test_sockets(courier, toy)
	_test_marker_step(courier)
	_test_spring_bones(courier)
	await _test_foot_ik(courier)
	await _test_head_look(courier)
	_test_pass()
	RunEnvironment.visuals_without_display = false
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _definition(look: CharacterLook) -> PawnDefinition:
	var definition := PawnDefinition.new()
	definition.body = load(BODY)
	definition.ability_sets = [load(ABILITIES)]
	definition.look = look
	return definition


func _spawn(definition: PawnDefinition, at: Vector3) -> Pawn:
	var pawn: Pawn = definition.spawn_scene().instantiate()
	pawn.definition = definition
	pawn.position = at
	add_child(pawn)
	return pawn


func _test_look() -> void:
	var look: CharacterLook = load(LOOK)
	var library := look.get_library()
	_check(library != null and library.has_animation(&"Walk") and library.has_animation(&"Spell_Simple_Shoot"), "a look's clips come from its model")
	_check(look.resolve(&"CastMissile") == &"Spell_Simple_Shoot" and look.resolve(&"Walk") == &"Walk",
		"an ability's clip name maps to the character's own where they differ")
	_check(library.get_animation(&"Walk").loop_mode == Animation.LOOP_LINEAR and library.get_animation(&"Spell_Simple_Shoot").loop_mode == Animation.LOOP_NONE,
		"its looping clips loop, the others don't")
	_check(is_equal_approx(look.marker_time(&"CastMissile", &"release"), 0.3) and look.marker_time(&"CastMissile", &"nothing") < 0.0,
		"a marker's time is read from the look's data, by the ability's name for the clip, and a missing one is -1")
	_check(look.clip_length(&"CastMissile") > 0.2 and look.clip_length(&"NoSuchClip") == 0.0, "clip lengths, 0 for one it hasn't got")
	var shared := CharacterLook.new()
	shared.scene = load(LOOK).scene
	shared.clip_scenes = [load("res://assets/3d/animations/quaternius_ual/UAL1_Standard.glb")]
	_check(shared.get_library().has_animation(&"Dance"), "shared clip scenes add their clips")


func _test_cue_keys() -> void:
	GameplayCues.forget()
	_check(GameplayCues.fire(&"cue.test", null, [5]) and not GameplayCues.fire(&"cue.test", null, [5]) and GameplayCues.fire(&"cue.test", null, [6]),
		"a cue fires once per key, and again for a new key")
	_check(not GameplayCues.fire(&"", null, [7]), "an empty cue fires nothing")
	_cues.clear()


func _test_built(courier: Pawn, toy: Pawn) -> void:
	var animator := PawnAnimator.of(courier)
	_check(animator != null and animator.character != null and animator.skeleton != null and animator.tree != null and animator.tree.active,
		"a unit with a look is drawn as its character, with an AnimationTree")
	var waddle := courier.get_node_or_null(^"Visual/Model/Waddle") as Node3D
	var body := courier.get_node_or_null(^"Visual/Model/Body") as Node3D
	_check(waddle != null and not waddle.visible and (body == null or not body.visible), "and its toys are hidden")
	_check(animator.tree.tree_root is AnimationNodeBlendTree and (animator.tree.tree_root as AnimationNodeBlendTree).has_node(&"upper_blend"),
		"its tree is the shared setup's graph")
	var toy_animator := PawnAnimator.of(toy)
	_check(toy_animator != null and toy_animator.character == null and (toy.get_node(^"Visual/Model/Waddle") as Node3D).visible,
		"a unit with no look keeps its toys")
	var second := _spawn(_definition(load(LOOK)), Vector3(-10, 0.1, 0))
	await_second(second, animator)


# The second courier's tree is built on its first update; checked at the end of _test_walking.
var _second: Pawn = null
var _first_animator: PawnAnimator = null


func await_second(second: Pawn, first: PawnAnimator) -> void:
	_second = second
	_first_animator = first


func _test_walking(courier: Pawn) -> void:
	var animator := PawnAnimator.of(courier)
	var start := courier.global_position
	var speed := 3.0
	for i in 40:
		courier.teleport(start + Vector3(speed * (i + 1) / 60.0, 0, 0))
		await get_tree().physics_frame
		await get_tree().process_frame
	_check(animator.ground_speed > speed * 0.6 and animator.ground_speed < speed * 1.4,
		"walking: the ground speed comes from how fast the drawn model moves (%.2f m/s)" % animator.ground_speed)
	var blend: float = animator.tree.get(&"parameters/locomotion/blend_position")
	_check(is_equal_approx(blend, animator.ground_speed), "and drives the locomotion blend space (%.2f)" % blend)
	_check(animator.move_direction.length() > 0.9, "with a direction to move in")
	var second_animator := PawnAnimator.of(_second)
	_check(second_animator and second_animator.tree and second_animator.tree.tree_root == _first_animator.tree.tree_root,
		"two pawns drawn as one character share one graph")
	_second.queue_free()
	for i in 30:
		await get_tree().physics_frame
	await get_tree().process_frame


func _test_action(courier: Pawn) -> void:
	var animator := PawnAnimator.of(courier)
	var bolt: AbilityBase = null
	for ability in courier.ability_manager.get_abilities():
		if ability.settings.animation and ability.settings.animation.clip == &"CastMissile":
			bolt = ability
	_check(bolt != null, "(the courier has the bolt attack, which names its clip)")
	if bolt == null:
		return
	_cues.clear()
	_check(courier.ability_manager.start_ability(bolt), "(the bolt starts)")
	var saw_upper := false
	for i in 50:
		await get_tree().physics_frame
		await get_tree().process_frame
		if animator.upper_action and animator.upper_action.clip == &"CastMissile" and animator.upper_time > 0.0:
			saw_upper = true
	_check(saw_upper, "an ability's clip plays on its slot (the bolt's cast, upper body), its time counted from its ticks")
	var cast := _cues.filter(func(c: Array) -> bool: return c[0] == &"cue.ability.eldritch_blast.cast") # Claude 2026-12-02: archers fire the eldritch blast
	var release := _cues.filter(func(c: Array) -> bool: return c[0] == &"cue.ability.bolt.release")
	_check(cast.size() == 1 and release.size() == 1, "its start cue and its release marker's cue fire once each (%d, %d)" % [cast.size(), release.size()])
	_check(release.size() == 1 and int(release[0][1].get("started_at", -1)) == bolt.started_at or not bolt.is_running_timed(),
		"keyed by its run's start tick")


func _test_held(courier: Pawn) -> void:
	var animator := PawnAnimator.of(courier)
	var guard: Effect = load(GUARD)
	_cues.clear()
	courier.status_manager.apply_effect(guard)
	for i in 10:
		await get_tree().process_frame
	_check(animator.held_action != null and animator.held_action.clip == &"ShieldHold", "a status effect's held pose plays while it lasts (guarding: ShieldHold)")
	_check(animator.tree.get(&"parameters/held_upper_clip/current_state") == "Spell_Simple_Idle" and animator.tree.get(&"parameters/held_upper_blend/blend_amount") > 0.0, "as the character's own clip for it, on the upper body as its slot says (the legs keep walking)")
	courier.status_manager.remove_effect(guard)
	for i in 10:
		await get_tree().process_frame
	_check(animator.held_action == null, "and stops when it goes")
	var names := _cues.map(func(c: Array) -> StringName: return c[0])
	_check(names.count(&"cue.status.guard") == 1 and names.count(&"cue.status.guard.end") == 1,
		"with its applied and removed cues, once each (%s)" % [names])


# Claude 2026-12-01: the Dash names its clip; a character without one of its own plays its look's mapping (the mannequin: Roll).
func _test_dash(courier: Pawn) -> void:
	var animator := PawnAnimator.of(courier)
	var dash: AbilityBase = courier.ability_manager.get_node_or_null(^"Dash")
	_check(dash != null and dash.settings.animation and dash.settings.animation.clip == &"Dash", "(the dash names its clip)")
	if dash == null:
		return
	for i in 60: # the bolt's lockouts end first
		await get_tree().physics_frame
	_check(courier.ability_manager.start_ability(dash), "(the dash starts)")
	var saw := false
	for i in 20:
		await get_tree().physics_frame
		await get_tree().process_frame
		if animator.full_action and animator.full_action.clip == &"Dash" and animator.tree.get(&"parameters/full_clip/current_state") == "Roll":
			saw = true
	_check(saw, "a dash plays its clip on the whole body, as the character's own (the mannequin's Roll)")


func _test_sockets(courier: Pawn, toy: Pawn) -> void:
	var palm := PawnAnimator.of(courier).get_socket(&"palm_r") as BoneAttachment3D
	_check(palm != null and palm.bone_name == &"RightHand" and palm.name == "palm_r", "a socket the rig hasn't got yet is its stand-in bone (palm_r on RightHand), named as VfxManager looks for it")
	_check(PawnAnimator.of(courier).get_socket(&"palm_r") == palm, "and is made once")
	var chest := PawnAnimator.of(toy).get_socket(&"chest")
	_check(chest != null and is_equal_approx(chest.position.y, 1.2), "a toy's socket is a point at a sensible height")


func _test_marker_step(courier: Pawn) -> void:
	var step := AbilityStep.new()
	var clip := ActionClip.new()
	clip.clip = &"CastMissile"
	step.animation = clip
	step.length_from_marker = &"release"
	step.pawn = courier
	_check(step.has_length() and step.length() == roundi(0.3 * TickDriver.get_tick_rate()),
		"a step timed by a marker lasts until it, from the look's data (%d ticks)" % step.length())
	step.length_from_marker = &"no_such_marker"
	var plain := AbilityStep.new()
	plain.length_from_marker = &"no_such_marker"
	plain.pawn = courier
	plain.animation = clip
	plain.length_ticks = 10
	_check(plain.length() == TickDriver.ticks_at_rate(10), "with no such marker, its own length_ticks")
	step.free()
	plain.free()


# Claude 2026-12-01: spring bones (hair, skirts) come from the rig's J_Sec_* parts; a rig with none, the mannequin, gets none.
func _test_spring_bones(mannequin: Pawn) -> void:
	_check(PawnAnimator.of(mannequin).springs == null, "a rig with no J_Sec_* parts gets no spring bones")
	var skeleton := Skeleton3D.new()
	for bone in ["Root", "Head", "J_Sec_HairBack1", "J_Sec_HairBack2", "J_Sec_HairBack3", "J_Sec_L_SkirtFront", "J_Sec_L_SkirtFront_end"]:
		skeleton.add_bone(bone)
	var chains := CharacterSpringBones.chains_of(skeleton)
	var kinds := chains.map(func(chain: Array) -> String: return chain[0])
	_check(chains.size() == 2 and kinds.has("skirt") and kinds.has("hair_long"), "a rig's parts become chains: a skirt and a three-bone hair lock (%s)" % [kinds])
	skeleton.free()


# Claude 2026-12-02: foot IK comes from the rig's ground contacts (heel_l/r, toe_l/r); a rig with none, the mannequin, gets none. On a
# small two-legged skeleton standing with its heels below the floor: the heel's pitch is read from the rest pose, and after the IK both
# contacts of each foot sit level on the floor.
func _test_foot_ik(mannequin: Pawn) -> void:
	_check(PawnAnimator.of(mannequin).foot_ik == null, "a rig without ground contacts gets no foot IK")
	var skeleton := Skeleton3D.new()
	add_child(skeleton)
	var hips := skeleton.add_bone("Hips")
	skeleton.set_bone_rest(hips, Transform3D(Basis(), Vector3(0, 0.9, 0)))
	for side: Array in [["Left", "l", 0.1], ["Right", "r", -0.1]]:
		var bones := []
		for entry: Array in [["UpperLeg", hips, Vector3(side[2], -0.05, 0)], ["LowerLeg", -1, Vector3(0, -0.4, 0)],
				["Foot", -1, Vector3(0, -0.4, 0)], ["Toes", -1, Vector3(0, -0.05, 0.1)]]:
			var bone := skeleton.add_bone(String(side[0]) + String(entry[0]))
			skeleton.set_bone_parent(bone, entry[1] if entry[1] >= 0 else bones[-1])
			skeleton.set_bone_rest(bone, Transform3D(Basis(), entry[2]))
			bones.append(bone)
		var foot: int = bones[2]
		# The heel's tip 5 cm lower than the toe, 18 cm behind it: a 15.5 degree heel. With the foot flat, both are under the floor.
		for contact: Array in [["heel_", Vector3(0, -0.08, -0.04)], ["toe_", Vector3(0, -0.03, 0.14)]]:
			var bone := skeleton.add_bone(String(contact[0]) + String(side[1]))
			skeleton.set_bone_parent(bone, foot)
			skeleton.set_bone_rest(bone, Transform3D(Basis(), contact[1]))
	skeleton.reset_bone_poses()
	var floor_node := Node3D.new()
	add_child(floor_node)
	var feet := FootIK.add_to(skeleton, floor_node)
	_check(feet != null and is_equal_approx(snappedf(rad_to_deg(feet.heel_pitch[0]), 0.1), 15.5),
		"a rig with ground contacts gets foot IK, its heel's pitch read from the rest pose (%.1f degrees)" % (rad_to_deg(feet.heel_pitch[0]) if feet else 0.0))
	var seen := {}
	var seen_at := {} # read as the skeleton finishes updating: only then does a pose include the modifiers' work
	var remember := func() -> void:
		for name: String in ["heel_l", "toe_l", "heel_r", "toe_r"]:
			seen_at[name] = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(name)).origin
			seen[name] = seen_at[name].y
		seen_at["LeftFoot"] = skeleton.global_transform.basis * skeleton.get_bone_global_pose(skeleton.find_bone("LeftFoot")).basis
	skeleton.skeleton_updated.connect(remember)
	await _frames(3)
	var level := absf(seen.get("heel_l", 9.0) - seen.get("toe_l", -9.0)) < 0.005 and absf(seen.get("heel_r", 9.0) - seen.get("toe_r", -9.0)) < 0.005
	var lowest: float = seen.values().min() if not seen.is_empty() else -1.0
	_check(level and lowest > -0.002 and lowest < 0.005, "after the IK, each foot's heel and toe sit level on the floor (lowest %.3f m)" % lowest)
	# Uneven ground: under the left foot 5 cm up, under the right 8 cm down (the hips drop so that leg reaches); a slope rising toward
	# the toes; and one rising across the feet. Each contact should end on the ground under it.
	for case: Array in [["a step", func(x: float, _z: float) -> float: return 0.05 if x > 0.0 else -0.08],
			["a slope", func(_x: float, z: float) -> float: return 0.25 * z],
			["a slope across the feet", func(x: float, _z: float) -> float: return 0.25 * x]]:
		feet.ground_height = case[1]
		await _frames(30)
		var worst := 0.0
		for name: String in ["heel_l", "toe_l", "heel_r", "toe_r"]:
			var at: Vector3 = seen_at.get(name, Vector3(0, 9, 0))
			worst = maxf(worst, absf(at.y - float(case[1].call(at.x, at.z))))
		_check(worst < 0.006, "on %s, each contact sits on the ground under it (off by at most %.1f mm)" % [case[0], worst * 1000.0])
	# On the slope across, the sole also rolls with it: the foot's left-right axis climbs as the ground does (atan 0.25, 14 degrees).
	var lateral: Vector3 = (seen_at.get("LeftFoot", Basis()) as Basis).x.normalized()
	var roll := rad_to_deg(asin(clampf(lateral.y, -1.0, 1.0)))
	_check(absf(absf(roll) - rad_to_deg(atan(0.25))) < 2.0, "and the foot rolls with a slope across it (%.1f of 14.0 degrees)" % absf(roll))
	skeleton.skeleton_updated.disconnect(remember)
	skeleton.queue_free()
	floor_node.queue_free()


# Claude 2026-12-02: the head look. The animated pawn gets one (the mannequin has a neck and head). On a model of its own, aimed 45
# degrees to the side the head ends up facing that way; aimed straight behind, it stops at its limit.
func _test_head_look(mannequin: Pawn) -> void:
	_check(PawnAnimator.of(mannequin).head_look != null, "a rig with a neck and head gets the head look")
	var model: Node3D = (load(LOOK) as CharacterLook).scene.instantiate()
	add_child(model)
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var look := HeadLook.add_to(skeleton, model)
	var head_bone := skeleton.find_bone("Head")
	var forward_axis := look.modifiers[1].forward_axis
	var facing := [Vector3.ZERO]
	var remember := func() -> void:
		var basis := (skeleton.global_transform * skeleton.get_bone_global_pose(head_bone)).basis
		facing[0] = (basis[forward_axis / 2] * (1.0 if forward_axis % 2 == 0 else -1.0)).normalized()
	skeleton.skeleton_updated.connect(remember)
	var front := model.global_basis.z.normalized()
	var side := front.rotated(Vector3.UP, deg_to_rad(45.0))
	for i in 40:
		look.aim(side, 1.0)
		await _frames(1)
	var off := rad_to_deg(Vector3(facing[0].x, 0, facing[0].z).angle_to(side))
	_check(off < 8.0, "aimed 45 degrees to the side, the head turns to face it (off by %.1f degrees)" % off)
	for i in 40:
		look.aim(-front, 1.0)
		await _frames(1)
	var turned := rad_to_deg(Vector3(facing[0].x, 0, facing[0].z).angle_to(front))
	var most := HeadLook.HEAD_YAW_LIMIT + HeadLook.NECK_SHARE * HeadLook.NECK_LIMIT
	_check(turned > most - 8.0 and turned <= most + 2.0, "aimed straight behind, it turns as far as its limit and no further (%.0f of %.0f degrees)" % [turned, most])
	skeleton.skeleton_updated.disconnect(remember)
	model.queue_free()


func _test_pass() -> void:
	var pass_now := AnimationPass.current
	var counted := 0
	for n in pass_now.count_by_tier:
		counted += n
	_check(pass_now != null and counted == pass_now.get_count() and pass_now.get_count() >= 2, "the pass counts its animators by tier (%d)" % counted)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
		await get_tree().process_frame
