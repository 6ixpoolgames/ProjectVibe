# Written by Claude (claude-opus-5-5), 2026-12-02. A check tool for character clips as the game imports them (bone maps,
# retargeting), not part of the framework.
#   bash tools/godot_run.sh --headless --path . --script res://tools/animation/clip_check.gd -- <model.glb> [<model.glb> ...]
#   bash tools/godot_run.sh --path . --resolution 1200x700 --script res://tools/animation/clip_check.gd -- --shots <folder> <clip> <t,t,...> <model.glb> ...
# Options: --library <clips.glb> also gives every model a shared library's clips (as "ual/<clip>", retargeted through the bone maps);
# --feet frames the shots close on the feet, from the side; --boots <mesh name> adds, per clip, how far each heel tip sits below the
# ball of its foot (the boot mesh skinned on the CPU; positive: the heel pokes below the sole).
# Numbers: for each clip, over every frame at 30 a second, the lowest sole socket (foot_l, foot_r) above the model's origin (the
# pawn's feet), the head top at the clip's start, and the smallest side-to-side gap between the knees (negative: they've crossed).
# Shots: the models side by side, posed at each time of one clip, saved as <folder>/<clip>_<t>.png.
extends SceneTree

var _models: Array[Node3D] = []
var _players: Array[AnimationPlayer] = []
var _skeletons: Array[Skeleton3D] = []
var _shots := []          # [clip, time] still to take
var _shot_folder := ""
var _wait := 0
var _feet := false
var _boots := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var paths: Array[String] = []
	var shot_clip := ""
	var shot_times: PackedFloat64Array = []
	var library_path := ""
	var i := 0
	while i < args.size():
		if args[i] == "--shots":
			_shot_folder = args[i + 1]
			shot_clip = args[i + 2]
			for t in args[i + 3].split(","):
				shot_times.append(float(t))
			i += 4
		elif args[i] == "--library":
			library_path = args[i + 1]
			i += 2
		elif args[i] == "--boots":
			_boots = args[i + 1]
			i += 2
		elif args[i] == "--feet":
			_feet = true
			i += 1
		else:
			paths.append(args[i])
			i += 1
	for n in paths.size():
		var model: Node3D = load(paths[n]).instantiate()
		model.name = paths[n].get_file().get_basename()
		model.position = Vector3((n - (paths.size() - 1) * 0.5) * 1.1, 0, 0)
		root.add_child(model)
		_models.append(model)
		_players.append(model.find_children("*", "AnimationPlayer", true, false)[0])
		_skeletons.append(model.find_children("*", "Skeleton3D", true, false)[0])
		if not library_path.is_empty():
			var holder: Node = load(library_path).instantiate()
			var player: AnimationPlayer = holder.find_children("*", "AnimationPlayer", true, false)[0]
			_players[n].add_animation_library("ual", player.get_animation_library(""))
			holder.free()
	if _shot_folder.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(_shot_folder)
	_build_stage()
	for t in shot_times:
		_shots.append([shot_clip, t])


func _measure(n: int) -> void:
	var player := _players[n]
	var skeleton := _skeletons[n]
	print("CLIPCHECK model %s, skeleton %s" % [_models[n].name, skeleton.name])
	var names := player.get_animation_list()
	for clip in names:
		var length := player.get_animation(clip).length
		var lowest := INF
		var knee_gap := INF
		var head := 0.0
		var heel_drop := -INF
		var frames := int(ceil(length * 30.0))
		for f in frames + 1:
			_pose(n, clip, minf(f / 30.0, length))
			lowest = minf(lowest, minf(_height(n, "foot_l"), _height(n, "foot_r")))
			if f == 0:
				head = _height(n, "head_top")
			var l := _point(n, "LeftLowerLeg")
			var r := _point(n, "RightLowerLeg")
			if not _boots.is_empty() and f % 3 == 0:
				heel_drop = maxf(heel_drop, _heel_drop(n))
			# Side to side in the model's own space (she faces +Z, so her left is +X): negative once the knees have swapped sides.
			knee_gap = minf(knee_gap, l.x - r.x)
		var heel_text := "" if _boots.is_empty() else "  heel below ball %+.3f" % heel_drop
		print("CLIPCHECK   %-14s %.2fs  lowest sole %+.3f  head top %.3f  knee gap %+.3f%s" % [clip, length, lowest, head, knee_gap, heel_text])


## The worst of the two feet: how far the lowest boot point behind the ankle sits below the lowest point ahead of it (metres).
func _heel_drop(n: int) -> float:
	var found := _models[n].find_children(_boots, "MeshInstance3D", true, false)
	if found.is_empty():
		return NAN
	var boots: MeshInstance3D = found[0]
	var skeleton := _skeletons[n]
	var skin := boots.skin
	var to_model := _models[n].global_transform.affine_inverse() * skeleton.global_transform
	var joints: Array[Transform3D] = []
	for b in skin.get_bind_count():
		var bone := skin.get_bind_bone(b)
		if bone < 0:
			bone = skeleton.find_bone(skin.get_bind_name(b))
		joints.append(skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(b))
	var worst := -INF
	for side in [["LeftFoot", 1.0], ["RightFoot", -1.0]]:
		var ankle := _point(n, side[0])
		var heel := INF
		var ball := INF
		for s in boots.mesh.get_surface_count():
			var arrays := boots.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := bones.size() / verts.size()
			for v in verts.size():
				var p := Vector3.ZERO
				for k in per:
					var w := weights[v * per + k]
					if w > 0.0:
						p += (joints[bones[v * per + k]] * verts[v]) * w
				p = to_model * p
				if absf(p.x - ankle.x) > 0.08:
					continue
				# She faces +Z in the model's space: behind the ankle is -Z.
				if p.z < ankle.z - 0.02:
					heel = minf(heel, p.y)
				elif p.z > ankle.z + 0.05:
					ball = minf(ball, p.y)
		worst = maxf(worst, ball - heel)
	return worst


func _pose(n: int, clip: String, time: float) -> void:
	_players[n].play(clip)
	_players[n].seek(time, true)
	_players[n].pause()


func _point(n: int, bone: String) -> Vector3:
	var skeleton := _skeletons[n]
	var index := skeleton.find_bone(bone)
	if index < 0:
		return Vector3.ZERO
	return _models[n].global_transform.affine_inverse() * (skeleton.global_transform * skeleton.get_bone_global_pose(index).origin)


func _height(n: int, bone: String) -> float:
	return _point(n, bone).y


func _build_stage() -> void:
	var camera := Camera3D.new()
	camera.fov = 35.0
	root.add_child(camera)
	if _feet:
		camera.fov = 22.0
		camera.look_at_from_position(Vector3(3.2, 0.12, 0.0), Vector3(0, 0.08, 0))
	else:
		camera.look_at_from_position(Vector3(1.6, 1.1, 4.2), Vector3(0, 0.8, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.21, 0.24)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	root.add_child(env)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6, 4)
	floor.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.47, 0.5)
	floor.material_override = material
	root.add_child(floor)


func _process(_delta: float) -> bool:
	if _shot_folder.is_empty():
		# Measured on the first frame: the models only join the tree once setup has finished.
		for n in _models.size():
			_measure(n)
		return true
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	if _wait == 0:
		for n in _models.size():
			_pose(n, shot[0], shot[1])
		_wait = 3
		return false
	_wait -= 1
	if _wait == 0:
		var path := _shot_folder.path_join("%s_%.2f.png" % [String(shot[0]).replace("/", "_"), shot[1]])
		root.get_viewport().get_texture().get_image().save_png(path)
		print("CLIPCHECK saved ", path)
		_shots.pop_front()
	return false
