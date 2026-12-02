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
# --ik puts the framework's FootIK on (numbers and shots as the game shows them;
# measured a frame after posing, since modifiers run in the skeleton's update); --only <clip,clip> limits the clips; --json <path>
# writes the numbers and the rig's facts (contacts and heel pitch, sockets, spring-bone chains, triangles); --each <folder> <fraction>
# shoots every clip at that fraction of its length, as <folder>/<clip>.png.
# --record <folder> <fps> plays every clip once, frame by frame, and writes <folder>/<clip>.rgb (raw frames) and <clip>.json, which
# tools/vfx/make_previews.py turns into an MP4, a GIF and a contact sheet; a clip that doesn't loop holds its last pose a moment.
# --ik-compare shows the first model twice, foot IK off on the left and on on the right.
extends SceneTree

var _models: Array[Node3D] = []
var _players: Array[AnimationPlayer] = []
var _skeletons: Array[Skeleton3D] = []
var _shots := []          # [clip, time] still to take
var _shot_folder := ""
var _wait := 0
var _feet := false
var _boots := ""
var _ik := false
var _only: PackedStringArray = []
var _json_path := ""
var _each_fraction := -1.0
var _feet_ik: Array = []     # per model: its FootIK, or null
var _samples := []           # [model, clip, time, first frame of its clip] still to read, with --ik
var _sampled := {}           # model -> clip -> {lowest, head, knee_gap, length}
var _seen := {}              # model -> bone -> point in the model's space, as of its skeleton's last update
var _record_folder := ""
## Clips recorded as loops though their import doesn't mark them (a character's looks list them: CharacterLook.looping_clips).
const LOOPING := ["Idle", "Walk", "Run", "ShieldHold"]
var _record_fps := 30
var _ik_compare := false
var _recording := []         # [clip, frames] still to record
var _record_frame := 0
var _record_file: FileAccess = null
var _record_size := Vector2i.ZERO
var _record_pending := false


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
		elif args[i] == "--ik":
			_ik = true
			i += 1
		elif args[i] == "--only":
			_only = args[i + 1].split(",")
			i += 2
		elif args[i] == "--json":
			_json_path = args[i + 1]
			i += 2
		elif args[i] == "--record":
			_record_folder = args[i + 1]
			_record_fps = int(args[i + 2])
			i += 3
		elif args[i] == "--ik-compare":
			_ik_compare = true
			_ik = true
			i += 1
		elif args[i] == "--each":
			_shot_folder = args[i + 1]
			_each_fraction = float(args[i + 2])
			i += 3
		else:
			paths.append(args[i])
			i += 1
	if _ik_compare:
		paths = [paths[0], paths[0]]
	for n in paths.size():
		var model: Node3D = load(paths[n]).instantiate()
		model.name = paths[n].get_file().get_basename()
		model.position = Vector3((n - (paths.size() - 1) * 0.5) * 1.1, 0, 0)
		root.add_child(model)
		_models.append(model)
		var found := model.find_children("*", "AnimationPlayer", true, false)
		var player_here: AnimationPlayer = found[0] if not found.is_empty() else AnimationPlayer.new()
		if found.is_empty():
			model.add_child(player_here) # a character with no clips of her own (Nightshade)
		_players.append(player_here)
		_skeletons.append(model.find_children("*", "Skeleton3D", true, false)[0])
		_feet_ik.append(FootIK.add_to(_skeletons[n], model) if _ik else null)
		if _ik:
			_seen[n] = {}
			_skeletons[n].skeleton_updated.connect(_remember.bind(n))
		if not library_path.is_empty():
			var holder: Node = load(library_path).instantiate()
			var player: AnimationPlayer = holder.find_children("*", "AnimationPlayer", true, false)[0]
			_players[n].add_animation_library("ual", player.get_animation_library(""))
			holder.free()
	if _ik_compare:
		_feet_ik[0].set_on(false) # left: the clip as it comes; right: with the foot IK
	if not _record_folder.is_empty():
		DirAccess.make_dir_recursive_absolute(_record_folder)
		_build_stage()
		for clip in _clips(0):
			var animation := _players[0].get_animation(clip)
			var hold := 0 if _loops(clip, animation) else int(0.4 * _record_fps)
			_recording.append([clip, int(ceil(animation.length * _record_fps)) + hold])
		return
	if _ik and _shot_folder.is_empty():
		for n in _models.size():
			for clip in _clips(n):
				var length := _players[n].get_animation(clip).length
				for f in range(0, int(ceil(length * 30.0)) + 1, 2):
					_samples.append([n, clip, minf(f / 30.0, length), f == 0])
	if _shot_folder.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(_shot_folder)
	_build_stage()
	if _each_fraction >= 0.0:
		for clip in _clips(0):
			_shots.append([clip, _players[0].get_animation(clip).length * _each_fraction, clip.replace("/", "_")])
	for t in shot_times:
		_shots.append([shot_clip, t])


## The clips to look at: the model's own, the library's when one is given, limited by --only.
func _clips(n: int) -> PackedStringArray:
	var names := _players[n].get_animation_list()
	if _only.is_empty():
		return names
	var kept: PackedStringArray = []
	for clip in names:
		if clip in _only:
			kept.append(clip)
	return kept


func _remember(n: int) -> void:
	for bone in ["foot_l", "foot_r", "head_top", "LeftLowerLeg", "RightLowerLeg"]:
		_seen[n][bone] = _point(n, bone)


## One --ik sample: posed on one frame, read on the next (after the skeleton's modifiers).
func _sample_step() -> bool:
	if _wait == 1:
		var sample: Array = _samples.pop_front()
		var n: int = sample[0]
		var seen: Dictionary = _seen[n]
		var per_model: Dictionary = _sampled.get_or_add(n, {})
		var row: Dictionary = per_model.get_or_add(sample[1], {"lowest": INF, "head": 0.0, "knee_gap": INF,
				"length": _players[n].get_animation(sample[1]).length})
		row.lowest = minf(row.lowest, minf(seen.foot_l.y, seen.foot_r.y))
		if sample[3]:
			row.head = seen.head_top.y
		row.knee_gap = minf(row.knee_gap, seen.LeftLowerLeg.x - seen.RightLowerLeg.x)
		_wait = 0
	if _samples.is_empty():
		return true
	var next: Array = _samples[0]
	_pose(next[0], next[1], next[2])
	_wait = 1
	return false


## The rig's facts: its ground contacts and heel pitch, sockets, spring-bone chains and triangles.
func _rig_facts(n: int) -> Dictionary:
	var skeleton := _skeletons[n]
	var sockets := []
	for socket in ["palm_l", "palm_r", "foot_l", "foot_r", "chest", "head_top", "weapon"]:
		if skeleton.find_bone(socket) >= 0:
			sockets.append(socket)
	var triangles := 0
	for mesh: MeshInstance3D in _models[n].find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for s in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(s)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			triangles += (indices.size() if not indices.is_empty() else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	var feet: FootIK = _feet_ik[n] if _ik else FootIK.add_to(skeleton, _models[n])
	return {"contacts": FootIK.has_contacts(skeleton), "heel_pitch": rad_to_deg(feet.heel_pitch[0]) if feet else 0.0,
		"sockets": sockets, "spring_chains": CharacterSpringBones.chains_of(skeleton).size(), "triangles": triangles}


func _write_json() -> void:
	if _json_path.is_empty():
		return
	var out := []
	for n in _models.size():
		var clips := []
		for clip in _clips(n):
			var row: Dictionary = _sampled.get(n, {}).get(clip, {})
			if row.is_empty():
				continue
			clips.append({"clip": clip, "length": snappedf(row.length, 0.01), "lowest_sole": snappedf(row.lowest, 0.001),
				"head_top": snappedf(row.head, 0.001), "knee_gap": snappedf(row.knee_gap, 0.001)})
		out.append({"model": String(_models[n].name), "foot_ik": _ik, "rig": _rig_facts(n), "clips": clips})
	var file := FileAccess.open(_json_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(out, "  "))
	file.close()
	print("CLIPCHECK wrote ", _json_path)


func _measure(n: int) -> void:
	var player := _players[n]
	var skeleton := _skeletons[n]
	print("CLIPCHECK model %s, skeleton %s" % [_models[n].name, skeleton.name])
	for clip in _clips(n):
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
		_sampled.get_or_add(n, {})[clip] = {"lowest": lowest, "head": head, "knee_gap": knee_gap, "length": length}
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
	elif not _record_folder.is_empty() and _models.size() == 1:
		camera.look_at_from_position(Vector3(1.0, 1.05, 2.6), Vector3(0, 0.82, 0)) # one character recorded: framed close, for phones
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


## One step of --record: pose every model at the next frame's time, then grab what was drawn two frames later (after the skeleton's
## modifiers and the draw).
func _record_step() -> bool:
	if _record_pending:
		_wait -= 1
		if _wait > 0:
			return false
		var image := root.get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		if _record_file == null:
			_record_size = image.get_size()
			_record_file = FileAccess.open(_record_folder.path_join(_record_name(_recording[0][0]) + ".rgb"), FileAccess.WRITE)
		_record_file.store_buffer(image.get_data())
		_record_pending = false
		_record_frame += 1
	if _recording.is_empty():
		return true
	var clip: String = _recording[0][0]
	var frames: int = _recording[0][1]
	if _record_frame >= frames:
		_record_file.close()
		_record_file = null
		var meta := {"name": _record_name(clip), "width": _record_size.x, "height": _record_size.y, "fps": _record_fps, "frames": frames}
		var file := FileAccess.open(_record_folder.path_join(_record_name(clip) + ".json"), FileAccess.WRITE)
		file.store_string(JSON.stringify(meta))
		file.close()
		print("CLIPCHECK recorded %s (%d frames)" % [clip, frames])
		_recording.pop_front()
		_record_frame = 0
		return _recording.is_empty()
	var animation := _players[0].get_animation(clip)
	var time := float(_record_frame) / _record_fps
	time = fmod(time, animation.length) if _loops(clip, animation) else minf(time, animation.length)
	for n in _models.size():
		_pose(n, clip, time)
	_record_pending = true
	_wait = 2
	return false


func _loops(clip: String, animation: Animation) -> bool:
	return animation.loop_mode != Animation.LOOP_NONE or clip in LOOPING or clip.ends_with("_Loop")


func _record_name(clip: String) -> String:
	return clip.replace("/", "_")


func _process(_delta: float) -> bool:
	if not _record_folder.is_empty():
		return _record_step()
	if _shot_folder.is_empty():
		if _ik:
			if not _sample_step():
				return false
			for n in _sampled:
				for clip in _sampled[n]:
					var row: Dictionary = _sampled[n][clip]
					print("CLIPCHECK   %-14s %.2fs  lowest sole %+.3f  head top %.3f  knee gap %+.3f  (foot IK)" % [clip, row.length, row.lowest, row.head, row.knee_gap])
			_write_json()
			return true
		# Measured on the first frame: the models only join the tree once setup has finished.
		for n in _models.size():
			_measure(n)
		_write_json()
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
		var path := _shot_folder.path_join("%s.png" % shot[2] if shot.size() > 2 else "%s_%.2f.png" % [String(shot[0]).replace("/", "_"), shot[1]])
		root.get_viewport().get_texture().get_image().save_png(path)
		print("CLIPCHECK saved ", path)
		_shots.pop_front()
	return false
