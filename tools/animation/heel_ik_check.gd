# Written by Claude (claude-opus-5-5), 2026-12-02. A prototype of heel IK, run as a check tool (not part of the framework yet):
# shared clips come from characters without heels, so a heeled character's feet lie flat and her boots sink by the heel's height.
# Every clip is flat-footed (the export takes the courier's own heel out), so the heel is the character's, added here: after the
# animation, each foot is tipped down by the heel's pitch about its ankle with the toes kept flat, a foot whose sole would go below
# the floor is lifted onto it, and a two-bone leg IK (Godot's TwoBoneIK3D) bends the leg to reach.
#   bash tools/godot_run.sh --headless --path . --script res://tools/animation/heel_ik_check.gd -- <model.glb> <library.glb> <heel degrees | auto> [--measure N]
#   bash tools/godot_run.sh --path . --resolution 1000x500 --script res://tools/animation/heel_ik_check.gd -- <model.glb> <library.glb> <heel degrees | auto> --shots <folder> <clip> <t,t,...>
#   ... --compare <heeled model.glb>: the round trip, the model's own clips with heel IK against the heeled export played plain.
extends SceneTree

const ViewLights := preload("res://tools/animation/view_lights.gd")

const SIDES := [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "heel_l", "toe_l"],
		["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes", "heel_r", "toe_r"]]


## Foot IK on ground contacts. The rig marks where the footwear meets the ground as she stands: heel_l/r under the heel's tip and
## toe_l/r under the front of the sole. Each foot is tipped about its ankle until its heel-to-toe line lies flat (the heel's pitch,
## read from the rig: the line's slope when the foot is flat in the rest pose), the toes are kept flat, a contact that would go below
## the floor lifts the foot onto it, and the leg IK's target is the ankle. No heel setting: each character's heel comes from her own
## footwear.
class HeelPose extends SkeletonModifier3D:
	## The heel's pitch in degrees; NAN reads it from the rig's contacts.
	var heel_degrees := NAN
	var targets: Array[Node3D] = []
	var poles: Array[Node3D] = []
	## Each side's foot and toes after the heel pose, in the skeleton's space, for HeelRestore to put back after the IK.
	var held: Array = [[], []]
	var runs := 0
	var _pitch := [0.0, 0.0]
	var _ready_for: Skeleton3D = null

	## The heel's pitch for each foot from the rest pose, where the feet are flat: how steeply the heel-to-ball line climbs.
	func _read_pitch(skeleton: Skeleton3D) -> void:
		for s in 2:
			if not is_nan(heel_degrees):
				_pitch[s] = deg_to_rad(heel_degrees)
				continue
			var heel := skeleton.get_bone_global_rest(skeleton.find_bone(SIDES[s][4])).origin
			var ball := skeleton.get_bone_global_rest(skeleton.find_bone(SIDES[s][5])).origin
			_pitch[s] = asin(clampf((ball - heel).normalized().y, -1.0, 1.0))
		_ready_for = skeleton

	func _process_modification() -> void:
		runs += 1
		var skeleton := get_skeleton()
		if _ready_for != skeleton:
			_read_pitch(skeleton)
		for s in 2:
			var foot := skeleton.find_bone(SIDES[s][2])
			var toes := skeleton.find_bone(SIDES[s][3])
			var knee := skeleton.find_bone(SIDES[s][1])
			var foot_pose := skeleton.get_bone_global_pose(foot)
			var toes_pose := skeleton.get_bone_global_pose(toes)
			# Turned about the ankle and the skeleton's left-right axis (she faces +Z): toes down, heel up. The exact inverse of the
			# export's flat feet, so the courier's own clips come back as she was animated.
			var turn := Basis(Vector3.RIGHT, _pitch[s])
			var tipped := Transform3D(turn * foot_pose.basis, foot_pose.origin)
			var ball := tipped.origin + turn * (toes_pose.origin - foot_pose.origin)
			var toes_kept := Transform3D(toes_pose.basis, ball)
			# Ground: neither contact below the floor (y = 0; a ground height under each contact on terrain). Retargeting scales the
			# hips' height but can't keep feet on the floor, so crouches and landings sank.
			var to_foot := foot_pose.affine_inverse()
			var lowest := INF
			for c in [4, 5]:
				var contact := to_foot * skeleton.get_bone_global_pose(skeleton.find_bone(SIDES[s][c])).origin
				lowest = minf(lowest, (skeleton.global_transform * (tipped * contact)).y)
			if lowest < 0.0:
				var up := skeleton.global_transform.basis.inverse() * Vector3(0, -lowest, 0)
				tipped.origin += up
				toes_kept.origin += up
			held[s] = [tipped, toes_kept]
			targets[s].global_position = skeleton.global_transform * tipped.origin
			poles[s].global_position = skeleton.global_transform * (skeleton.get_bone_global_pose(knee).origin + Vector3(0, 0, 0.5))


## After the leg IK has moved the ankles, puts the tipped feet and the flat toes back (the IK turns the end bone with the leg).
class HeelRestore extends SkeletonModifier3D:
	var pose: HeelPose

	func _process_modification() -> void:
		var skeleton := get_skeleton()
		for s in 2:
			if pose.held[s].is_empty():
				continue
			var foot := skeleton.find_bone(SIDES[s][2])
			var toes := skeleton.find_bone(SIDES[s][3])
			var ankle := skeleton.get_bone_global_pose(foot).origin
			skeleton.set_bone_global_pose(foot, Transform3D(pose.held[s][0].basis, ankle))
			var toes_pose: Transform3D = pose.held[s][1]
			skeleton.set_bone_global_pose(toes, Transform3D(toes_pose.basis, skeleton.get_bone_global_pose(toes).origin))


var _models: Array[Node3D] = []
var _players: Array[AnimationPlayer] = []
var _skeletons: Array[Skeleton3D] = []
var _rigs: Array = []        # [HeelPose, TwoBoneIK3D, HeelRestore] per model
var _mode := ""
var _shot_folder := ""
var _shots := []
var _wait := 0
var _measure_left := 0
var _measure_log := []
var _compare_path := ""
var _seen := [{}, {}]        # per model, as of its last skeleton update: bone -> transform in the model's space
var _worst := {}             # clip -> [largest foot angle difference (degrees), largest sole socket distance (m)]
var _ik_only := false       # --ik-only: switch only Godot's TwoBoneIK3D on and off (the GDScript steps stay off)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var model_path := args[0]
	var library_path := args[1]
	var heel := NAN if args[2] == "auto" else float(args[2])
	var count := 1
	var at := args.find("--measure")
	if at >= 0:
		_mode = "measure"
		count = int(args[at + 1])
	_ik_only = args.has("--ik-only")
	at = args.find("--compare")
	if at >= 0:
		_mode = "compare"
		_compare_path = args[at + 1]
	at = args.find("--shots")
	if at >= 0:
		_mode = "shots"
		_shot_folder = args[at + 1]
		for t in args[at + 3].split(","):
			_shots.append([args[at + 2], float(t)])
	var holder: Node = load(library_path).instantiate()
	var library: AnimationLibrary = (holder.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).get_animation_library("")
	holder.free()
	# Shots: the same clip without heel IK (left) and with it (right).
	if _mode == "shots":
		count = 2
	if _mode == "compare":
		count = 2
	for n in count:
		var model: Node3D = load(_compare_path if (_mode == "compare" and n == 0) else model_path).instantiate()
		model.position = Vector3((n % 10) * 1.2 - (0.55 if _mode == "shots" else 0.0), 0, (n / 10) * 1.2)
		if _mode == "shots":
			model.position.x = -0.55 + n * 1.1
		root.add_child(model)
		var found := model.find_children("*", "AnimationPlayer", true, false)
		var player: AnimationPlayer = found[0] if not found.is_empty() else AnimationPlayer.new()
		if found.is_empty():
			model.add_child(player) # a character with no clips of her own (Nightshade)
		player.add_animation_library("ual", library)
		var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		_models.append(model)
		_players.append(player)
		_skeletons.append(skeleton)
		_rigs.append(_add_heel_ik(model, skeleton, heel))
		if _mode in ["shots", "compare"] and n == 0:
			for node in _rigs[0]:
				node.active = false
	if _mode == "shots":
		DirAccess.make_dir_recursive_absolute(_shot_folder)
		_build_stage()
	elif _mode == "measure":
		for n in count:
			_players[n].play("ual/Walk")
			_players[n].seek(randf() * 1.0, true)
		_measure_left = 1200


func _add_heel_ik(model: Node3D, skeleton: Skeleton3D, heel: float) -> Array:
	var pose := HeelPose.new()
	pose.heel_degrees = heel
	var ik := TwoBoneIK3D.new()
	ik.set_setting_count(2)
	var restore := HeelRestore.new()
	restore.pose = pose
	skeleton.add_child(pose)
	skeleton.add_child(ik)
	skeleton.add_child(restore)
	for s in 2:
		var target := Marker3D.new()
		var pole := Marker3D.new()
		model.add_child(target)
		model.add_child(pole)
		pose.targets.append(target)
		pose.poles.append(pole)
		ik.set_root_bone_name(s, SIDES[s][0])
		ik.set_middle_bone_name(s, SIDES[s][1])
		ik.set_end_bone_name(s, SIDES[s][2])
		ik.set_target_node(s, ik.get_path_to(target))
		ik.set_pole_node(s, ik.get_path_to(pole))
	return [pose, ik, restore]


func _process(delta: float) -> bool:
	if _mode == "measure":
		return _measure_step()
	if _mode == "shots":
		return _shot_step()
	if _mode == "compare":
		return _compare_step()
	return _report()


const REPORT_CLIPS := ["ual/Idle", "ual/Walk", "ual/Jog_Fwd", "ual/Sprint", "ual/Jump_Land", "ual/Sword_Attack", "ual/Punch_Cross", "ual/Spell_Simple_Shoot"]
var _samples := []           # [clip, heel IK on, time] still to read
var _results := {}           # "clip|on" -> lowest sole
var _last_soles := [INF, INF]  # the sole sockets' heights as of the last skeleton update (after its modifiers)
var _runs := 0


## Prints, for some shared clips with and without the foot IK, the lowest heel or toe contact over the clip (the floor is 0). Modifiers run
## in the skeleton's own update, so each sample is posed on one frame and read on the next.
func _report() -> bool:
	if _samples.is_empty() and _results.is_empty():
		_skeletons[0].skeleton_updated.connect(_read_soles)
		for clip in REPORT_CLIPS:
			var length := _players[0].get_animation(clip).length
			for on in [false, true]:
				for f in range(0, int(ceil(length * 30.0)) + 1, 2):
					_samples.append([clip, on, minf(f / 30.0, length)])
		_wait = 0
	if _wait == 1:
		var sample: Array = _samples.pop_front()
		var key := "%s|%s" % [sample[0], sample[1]]
		_results[key] = minf(_results.get(key, INF), minf(_last_soles[0], _last_soles[1]))
		_wait = 0
	if _samples.is_empty():
		for clip in REPORT_CLIPS:
			print("HEELIK %-24s lowest contact: plain %+.3f   foot IK %+.3f" % [clip, _results["%s|false" % clip], _results["%s|true" % clip]])
		print("HEELIK heel pitch read from the rig: left %.1f deg, right %.1f deg" % [rad_to_deg(_rigs[0][0]._pitch[0]), rad_to_deg(_rigs[0][0]._pitch[1])])
		print("HEELIK heel pose ran %d times" % _rigs[0][0].runs)
		return true
	var next: Array = _samples[0]
	for node in _rigs[0]:
		node.active = next[1]
	_players[0].play(next[0])
	_players[0].seek(next[2], true)
	_players[0].pause()
	_wait = 1
	return false


## The round trip: the heeled export played plain (model 0) against the flat-footed one with heel IK (model 1), every 2nd frame of
## every own clip; prints the largest difference in each foot's angle and in the sole sockets' places.
func _compare_step() -> bool:
	if _samples.is_empty() and _worst.is_empty():
		for n in 2:
			_skeletons[n].skeleton_updated.connect(_remember.bind(n))
		for clip in _players[1].get_animation_list():
			if clip.begins_with("ual/"):
				continue
			var length := _players[1].get_animation(clip).length
			for f in range(0, int(ceil(length * 30.0)) + 1, 2):
				_samples.append([clip, minf(f / 30.0, length)])
			_worst[clip] = [0.0, 0.0]
		_wait = 0
	if _wait == 1:
		var clip: String = _samples.pop_front()[0]
		for bone in ["LeftFoot", "RightFoot"]:
			var a: Transform3D = _seen[0][bone]
			var b: Transform3D = _seen[1][bone]
			_worst[clip][0] = maxf(_worst[clip][0], rad_to_deg(a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion())))
		for bone in ["foot_l", "foot_r"]:
			_worst[clip][1] = maxf(_worst[clip][1], _seen[0][bone].origin.distance_to(_seen[1][bone].origin))
		_wait = 0
	if _samples.is_empty():
		for clip in _worst:
			print("HEELIK round trip %-12s foot angle off by at most %.2f deg, sole socket by at most %.1f mm" % [clip, _worst[clip][0], _worst[clip][1] * 1000.0])
		return true
	for n in 2:
		_players[n].play(_samples[0][0])
		_players[n].seek(_samples[0][1], true)
		_players[n].pause()
	_wait = 1
	return false


func _remember(n: int) -> void:
	var skeleton := _skeletons[n]
	var to_model := _models[n].global_transform.affine_inverse() * skeleton.global_transform
	for bone in ["LeftFoot", "RightFoot", "foot_l", "foot_r"]:
		_seen[n][bone] = to_model * skeleton.get_bone_global_pose(skeleton.find_bone(bone))


func _read_soles() -> void:
	var skeleton := _skeletons[0]
	for i in 2:
		var low := INF
		for contact in [SIDES[i][4], SIDES[i][5]]:
			low = minf(low, (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(contact)).origin).y)
		_last_soles[i] = low


func _measure_step() -> bool:
	var on := (_measure_left / 60) % 2 == 0
	for rig in _rigs:
		for k in rig.size():
			rig[k].active = on if (not _ik_only or k == 1) else false
	_measure_log.append([on, Time.get_ticks_usec()])
	_measure_left -= 1
	if _measure_left > 0:
		return false
	# Frame times by mode, skipping the first frames after each switch.
	var sums := {true: [0.0, 0], false: [0.0, 0]}
	for i in range(1, _measure_log.size()):
		if i % 60 < 10:
			continue
		var mode: bool = _measure_log[i][0]
		sums[mode][0] += (_measure_log[i][1] - _measure_log[i - 1][1]) / 1000.0
		sums[mode][1] += 1
	var off_ms: float = sums[false][0] / sums[false][1]
	var on_ms: float = sums[true][0] / sums[true][1]
	print(("HEELIK measure (TwoBoneIK3D only): " if _ik_only else "HEELIK measure: ") + "%d characters walking, frame %.3f ms without heel IK, %.3f ms with: %.1f us a character" % [_models.size(), off_ms, on_ms, (on_ms - off_ms) * 1000.0 / _models.size()])
	return true


func _build_stage() -> void:
	var camera := Camera3D.new()
	camera.fov = 22.0
	root.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 0.14, 3.4), Vector3(0, 0.1, 0))
	var lights := ViewLights.new()
	root.add_child(lights)
	lights.aim(camera)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.21, 0.24)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = ViewLights.AMBIENT
	root.add_child(env)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6, 4)
	floor.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.47, 0.5)
	floor.material_override = material
	root.add_child(floor)
	for m in _models:
		m.rotation.y = PI * 0.5   # side on to the camera
	for n in _models.size():
		_models[n].position = Vector3(-0.35 + n * 0.7, 0, 0)


func _shot_step() -> bool:
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	if _wait == 0:
		for n in _models.size():
			_players[n].play(shot[0])
			_players[n].seek(shot[1], true)
			_players[n].pause()
		_wait = 4
		return false
	_wait -= 1
	if _wait == 0:
		var path := _shot_folder.path_join("heelik_%s_%.2f.png" % [String(shot[0]).replace("/", "_"), shot[1]])
		root.get_viewport().get_texture().get_image().save_png(path)
		print("HEELIK saved ", path)
		_shots.pop_front()
	return false
