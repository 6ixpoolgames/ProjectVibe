# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
## Renders visual effects to raw frames, which tools/vfx/make_previews.py turns into GIFs and contact sheets.
##
## One run renders every effect it's given, one after the other, on a plain stage framed by each effect's "preview"
## block (extent, center, ground, background, loops). Run it through tools/vfx/preview.sh, which takes the run lock,
## fixes the frame rate and the window size, and encodes the GIFs afterwards. Every effect is spawned with seed 1, so a
## preview is the same every time. Arguments after "--": effect paths (res://, absolute, or relative to the project), then
## [code]--out <folder>[/code] (default build/vfx_previews), [code]--fps <n>[/code] (the same as Godot's --fixed-fps) and
## [code]--frame-rate <n>[/code] (the effects' animation rate, 12 by default as in the game; 0 every frame). Writes [code]<name>.rgb[/code] (the empty stage, then the frames, 8-bit RGB) and
## [code]<name>.json[/code] (size, fps, frame count, the effect's comment) for each effect.
## [br]
## A sidecar beside the effect, [code]<name>.preview.json[/code], sets what the effect file can't (it's read only here, never
## by a game): [code]"figure"[/code] (true or false: the reference character from tools/vfx/reference_figure.json, shown by
## default when the effect stands on the ground; a mannequin when its model isn't on this machine), [code]"clip"[/code] and
## [code]"clip_at"[/code] (the figure's animation, and how far into it the effect starts, in seconds), [code]"clips"[/code]
## (clips one after another: [code][[seconds, "ShieldRaise"], [0.4, "ShieldHold"], ...][/code]), [code]"points"[/code] (points moved over time, in world metres: a list of [code][seconds, [x, y, z]][/code]
## keys, or [code]{"of": "<point>", "lag": seconds}[/code] for a point that trails another, as a projectile's tail does) and
## [code]"seconds"[/code] (how long to record, for a looping effect) and [code]"preview"[/code] (extent, center, ground in world
## metres, replacing the effect's own framing, for a flight that goes further than the effect) and [code]"view"[/code] (the
## camera's direction from what it looks at, [x, y, z]: [0.3, 1, -0.6] looks down on a ground effect). See tools/vfx/README.md.
extends Node3D

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
## The longest one effect may run in the preview, in seconds, so an effect that never ends can't stall the batch.
const MAX_SECONDS := 12.0
## Frames kept after an effect finishes, so a GIF doesn't cut off its last frame.
const TAIL_FRAMES := 4
## The camera's direction from the point it looks at: in front of a character facing -z (the framework's forward), a little to
## its right and above.
const VIEW_DIRECTION := Vector3(0.55, 0.38, -1.0)
## How tightly the camera frames the effect's extent: below 1 is closer.
const ZOOM := 0.75
const FOV := 40.0
## The reference character's height in metres (the courier, VFX_STANDARDS.md section 3).
const FIGURE_HEIGHT := 1.6
const FIGURE_CONFIG := "res://tools/vfx/reference_figure.json"

var _env: Environment
var _camera: Camera3D
var _stage: Node3D
## The frame rate Godot runs at (preview.sh passes the same number to --fixed-fps): Godot keeps that argument to itself.
var _fps := 25
var _frame_rate := 12.0 # the effects' animation rate, as VfxManager sets it in the game (--frame-rate; 0: every frame)
## The figure's animation player, and the clips the sidecar schedules: [[seconds, name], ...], earliest first.
var _figure_player: AnimationPlayer
var _figure_clips: Array = []
## Socket points bound to the figure's bones, as the game binds them: point name -> bone index in [member _figure_skeleton].
var _figure_skeleton: Skeleton3D
var _figure_sockets := {}


func _ready() -> void:
	var effects: PackedStringArray = []
	var out := "res://build/vfx_previews"
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--out" and i + 1 < args.size():
			out = args[i + 1]
			i += 2
			continue
		if args[i] == "--fps" and i + 1 < args.size():
			_fps = int(args[i + 1])
			i += 2
			continue
		if args[i] == "--frame-rate" and i + 1 < args.size():
			_frame_rate = float(args[i + 1])
			i += 2
			continue
		var given := args[i]
		effects.append(given if given.begins_with("res://") or given.is_absolute_path() else "res://" + given.trim_prefix("./"))
		i += 1
	if effects.is_empty():
		printerr("vfx_preview: name at least one effect file after --")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out) if out.begins_with("res://") else out)
	_build_stage()
	var failed := 0
	for path in effects:
		if not await _render(path, out):
			failed += 1
	print("vfx_preview: %d rendered, %d failed" % [effects.size() - failed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _build_stage() -> void:
	var world_env := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.7, 0.72, 0.8)
	_env.ambient_light_energy = 0.35
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_env.environment = _env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.6
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.current = true
	add_child(_camera)


## Renders one effect. Returns false when it doesn't load.
func _render(path: String, out: String) -> bool:
	var checked: Dictionary = Vfx.check(path)
	if not checked.ok:
		for e in checked.errors:
			printerr("vfx_preview: %s: %s" % [path, e])
		return false
	for w in checked.warnings:
		print("vfx_preview: warning %s: %s" % [path.get_file(), w])
	var spec: Dictionary = checked.spec
	if spec.get("space", "3d") != "3d":
		printerr("vfx_preview: %s: only 3D effects are previewed (this framework is 3D only)" % path)
		return false
	var preview: Dictionary = _scaled_preview(spec)
	var sidecar = _read_sidecar(path)
	if sidecar == null:
		return false
	var framing: Dictionary = sidecar.get("preview", {})
	for key in framing:
		preview[key] = _vec3(framing[key]) if key == "center" else framing[key]
	var stage_name := str(spec.get("name", path.get_file().get_basename().get_basename()))
	_stage = Node3D.new()
	add_child(_stage)
	_figure_player = null
	_figure_clips = []
	_figure_skeleton = null
	_figure_sockets = {}
	_env.background_color = Color(str(preview.get("background", "#0d0e13")))
	_frame_camera(preview, _vec3(sidecar["view"]) if sidecar.has("view") else VIEW_DIRECTION)
	_add_ground(preview)
	if sidecar.get("figure", is_zero_approx(float(preview.get("ground", -1.0)))):
		_add_figure(sidecar)

	var options := {"seed": 1, "frame_rate": _frame_rate}
	var quality_name := OS.get_environment("VFX_PREVIEW_QUALITY")
	if quality_name != "":
		options["quality"] = VfxQuality.preset(StringName(quality_name)).runtime_options(quality_name == "ultra")
	var loops := int(preview.get("loops", 2))
	if spec.has("sustain"):
		options["loops"] = loops
	var player: Node = Vfx.create(path, options)
	if player == null:
		_stage.queue_free()
		return false
	player.autofree = false
	_stage.add_child(player)
	Vfx.apply_glow(_env, player)
	# A looping effect without an outro never finishes: show it for its preview loops.
	var seconds: float = player.duration() * loops if spec.get("loop", false) else player.duration()
	seconds = float(sidecar.get("seconds", seconds))
	var paths: Dictionary = sidecar.get("points", {})
	var fps := _fps
	var frame_cap := int(ceil(minf(seconds, MAX_SECONDS) * fps)) + TAIL_FRAMES
	# The first frame stored is the empty stage, before the effect plays: make_previews.py cuts trailing frames that look
	# like it (a player can outlast what it draws).
	player.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var file := FileAccess.open(_file_path(out, stage_name + ".rgb"), FileAccess.WRITE)
	var empty := get_viewport().get_texture().get_image()
	if empty.get_format() != Image.FORMAT_RGB8:
		empty.convert(Image.FORMAT_RGB8)
	file.store_buffer(empty.get_data())
	player.visible = true
	_move_points(player, paths, 0.0)
	_play_clips(0.0)
	player.play()
	var size := Vector2i.ZERO
	var frames := 0
	var after_end := 0
	while frames < frame_cap:
		_move_points(player, paths, float(frames + 1) / fps)
		_play_clips(float(frames + 1) / fps)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image.get_format() != Image.FORMAT_RGB8:
			image.convert(Image.FORMAT_RGB8)
		size = image.get_size()
		file.store_buffer(image.get_data())
		frames += 1
		# A sidecar that sets "seconds" is recorded for all of them (a figure's clip can outlast its effect); otherwise the
		# recording ends a few frames after the effect does.
		if not player.is_playing() and not sidecar.has("seconds"):
			after_end += 1
			if after_end >= TAIL_FRAMES:
				break
	file.close()
	var meta := {
		"name": stage_name, "source": path, "width": size.x, "height": size.y, "fps": fps, "frames": frames, "empty_first": true,
		"comment": str(spec.get("comment", "")),
	}
	var meta_file := FileAccess.open(_file_path(out, stage_name + ".json"), FileAccess.WRITE)
	meta_file.store_string(JSON.stringify(meta, "  "))
	meta_file.close()
	print("vfx_preview: %s: %d frames at %d fps, %dx%d" % [stage_name, frames, fps, size.x, size.y])
	_stage.queue_free()
	await get_tree().process_frame
	return true


## The sidecar's settings, or an empty dictionary when there's none; null (after printing why) when it can't be read.
func _read_sidecar(path: String):
	var sidecar_path := path.trim_suffix(".vfx.json") + ".preview.json"
	if not FileAccess.file_exists(sidecar_path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(sidecar_path))
	if not parsed is Dictionary:
		printerr("vfx_preview: %s isn't a JSON object" % sidecar_path)
		return null
	return parsed


## Puts each moved point where its path says at [param t] seconds into the effect, and each socket point the effect
## declares (and the sidecar doesn't move) on the figure's bone, as the game would bind it.
func _move_points(player: Node, paths: Dictionary, t: float) -> void:
	if _figure_skeleton != null and is_instance_valid(_figure_skeleton):
		var declared: Dictionary = player.spec().get("points", {})
		for socket in _figure_sockets:
			if declared.has(socket) and not paths.has(socket):
				var bone_pose := _figure_skeleton.get_bone_global_pose(_figure_sockets[socket])
				player.set_point(socket, (_figure_skeleton.global_transform * bone_pose).origin)
	for point_name in paths:
		var at = _path_at(paths, point_name, t, 0)
		if at is Vector3:
			player.set_point(point_name, at)


## Where a moved point is at [param t]: between its keys along a smooth curve, held at the ends. A trailing point is where the
## point it follows was [code]lag[/code] seconds ago. [param depth] stops a loop of points trailing each other.
func _path_at(paths: Dictionary, point_name: String, t: float, depth: int):
	var path = paths.get(point_name)
	if path is Dictionary:
		if depth > 8 or not paths.has(str(path.get("of", ""))):
			return null
		return _path_at(paths, str(path["of"]), maxf(t - float(path.get("lag", 0.0)), 0.0), depth + 1)
	if not path is Array or path.is_empty():
		return null
	var keys: Array = path
	if t <= float(keys[0][0]):
		return _vec3(keys[0][1])
	for k in range(1, keys.size()):
		if t <= float(keys[k][0]):
			var t0 := float(keys[k - 1][0])
			var w := (t - t0) / maxf(float(keys[k][0]) - t0, 0.0001)
			var before := _vec3(keys[maxi(k - 2, 0)][1])
			var after := _vec3(keys[mini(k + 1, keys.size() - 1)][1])
			return _vec3(keys[k - 1][1]).cubic_interpolate(_vec3(keys[k][1]), before, after, w)
	return _vec3(keys[keys.size() - 1][1])


## A faint stand-in for the reference character: a body, a head and a visor on its front (-z), so an effect's size and
## facing read at a glance. It draws behind the effect's glow without hiding it.
func _add_mannequin() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.32, 0.34, 0.4, 0.55)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.9
	var parts := [
		[_capsule(0.16, FIGURE_HEIGHT * 0.52), Vector3(0, FIGURE_HEIGHT * 0.27, 0)],
		[_capsule(0.2, FIGURE_HEIGHT * 0.36), Vector3(0, FIGURE_HEIGHT * 0.63, 0)],
		[_sphere(0.11), Vector3(0, FIGURE_HEIGHT - 0.12, 0)],
	]
	for part in parts:
		var mesh := MeshInstance3D.new()
		mesh.mesh = part[0]
		mesh.position = part[1]
		mesh.material_override = material
		_stage.add_child(mesh)
	var visor := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.14, 0.04, 0.06)
	visor.mesh = box
	visor.position = Vector3(0, FIGURE_HEIGHT - 0.11, -0.1)
	var visor_material := StandardMaterial3D.new()
	visor_material.albedo_color = Color(0.85, 0.55, 0.2)
	visor_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	visor.material_override = visor_material
	_stage.add_child(visor)


## The reference character from tools/vfx/reference_figure.json, fitted to its height, turned to face -z, playing the
## sidecar's clip (or the config's); the mannequin when the model isn't on this machine.
func _add_figure(sidecar: Dictionary) -> void:
	var config = JSON.parse_string(FileAccess.get_file_as_string(FIGURE_CONFIG)) if FileAccess.file_exists(FIGURE_CONFIG) else null
	var model_path := ""
	if config is Dictionary:
		model_path = ProjectSettings.globalize_path("res://").path_join(str(config.get("model", ""))).simplify_path()
	if model_path == "" or not FileAccess.file_exists(model_path):
		_add_mannequin()
		return
	# Loaded at run time: the model is art's file, outside the repository, so it isn't imported.
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(model_path, state) != OK:
		print("vfx_preview: warning: can't load the figure %s; showing the mannequin" % model_path.get_file())
		_add_mannequin()
		return
	var model: Node3D = document.generate_scene(state)
	var holder := Node3D.new()
	holder.add_child(model)
	_stage.add_child(holder)
	var bounds := _bounds(model, Transform3D.IDENTITY)
	if bounds.size.y > 0.01:
		# Art measures height to the top of the skull, barefoot; the bounds include hair and shoes, so a known model_height
		# (the same measure in the file's units) scales exactly, and the bounds are only a fallback.
		var measured := float(config.get("model_height", bounds.size.y))
		holder.scale = Vector3.ONE * float(config.get("height", FIGURE_HEIGHT)) / measured
		model.position.y = -bounds.position.y
		print("vfx_preview: figure %s: bounds %.3f tall in its file, scaled %.4f: %.2f m to the top of the hair" % [model_path.get_file(), bounds.size.y, holder.scale.x, bounds.size.y * holder.scale.x])
	if str(config.get("front", "+z")) == "+z":
		holder.rotation.y = PI
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		_figure_skeleton = skeletons[0]
		var sockets: Dictionary = config.get("sockets", {})
		for socket in sockets:
			var bone := _figure_skeleton.find_bone(str(sockets[socket]))
			if bone >= 0:
				_figure_sockets[socket] = bone
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	var player: AnimationPlayer = players[0]
	_figure_player = player
	_figure_clips = []
	for entry in sidecar.get("clips", []):
		if player.has_animation(str(entry[1])):
			_figure_clips.append([float(entry[0]), str(entry[1])])
		else:
			print("vfx_preview: warning: the figure has no clip \"%s\" (it has: %s)" % [entry[1], ", ".join(player.get_animation_list())])
	if not _figure_clips.is_empty():
		return
	var clip := str(sidecar.get("clip", config.get("clip", "")))
	if clip != "" and player.has_animation(clip):
		player.play(clip)
		player.seek(float(sidecar.get("clip_at", 0.0)), true)
	elif clip != "":
		print("vfx_preview: warning: the figure has no clip \"%s\" (it has: %s)" % [clip, ", ".join(player.get_animation_list())])


## Starts each scheduled clip whose time has come (one a call at most, in order), blending briefly from the last.
func _play_clips(t: float) -> void:
	if _figure_player == null or not is_instance_valid(_figure_player) or _figure_clips.is_empty():
		return
	if t >= float(_figure_clips[0][0]):
		var clip: String = _figure_clips.pop_front()[1]
		_figure_player.play(clip, 0.0 if t == 0.0 else 0.1)


## The bounds of every mesh under [param node], in [param node]'s parent space.
func _bounds(node: Node, to_parent: Transform3D) -> AABB:
	var here: Transform3D = to_parent * (node.transform if node is Node3D else Transform3D.IDENTITY)
	var box := AABB()
	var found := false
	if node is MeshInstance3D and node.mesh != null:
		box = here * node.mesh.get_aabb()
		found = true
	for child in node.get_children():
		var inner := _bounds(child, here)
		if inner.size != Vector3.ZERO:
			box = inner if not found else box.merge(inner)
			found = true
	return box


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = height
	return capsule


func _sphere(radius: float) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	return sphere


## The spec's preview block, in metres after the spec's "scale" (a fork field): the block is written in the effect's own units.
func _scaled_preview(spec: Dictionary) -> Dictionary:
	var preview: Dictionary = spec.get("preview", {}).duplicate()
	var size := float(spec.get("scale", 1.0))
	preview["extent"] = float(preview.get("extent", 2.0)) * size
	preview["ground"] = float(preview.get("ground", -1.0)) * size
	preview["center"] = _vec3(preview.get("center", 0)) * size
	return preview


func _frame_camera(preview: Dictionary, direction: Vector3) -> void:
	var extent := float(preview.get("extent", 2.0))
	var center := _vec3(preview.get("center", 0))
	var half_fov := deg_to_rad(FOV * 0.5)
	var view := get_viewport().get_visible_rect().size
	var fit := minf(1.0, view.x / maxf(view.y, 1.0))
	var distance := extent * 1.25 / (tan(half_fov) * fit) * ZOOM
	_camera.position = center + direction.normalized() * distance
	_camera.look_at(center, Vector3.UP)


## A dark floor with a faint metre grid at the effect's ground height, so size and contact with the ground read.
func _add_ground(preview: Dictionary) -> void:
	var ground := float(preview.get("ground", -1.0))
	var extent := float(preview.get("extent", 2.0))
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * maxf(extent * 8.0, 8.0)
	floor_mesh.mesh = plane
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded;
uniform vec3 base = vec3(0.012, 0.013, 0.017);
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 cell = abs(fract(world.xz + 0.5) - 0.5) / fwidth(world.xz);
	float line = 1.0 - clamp(min(cell.x, cell.y), 0.0, 1.0);
	float fade = clamp(1.0 - length(world.xz) / 6.0, 0.0, 1.0);
	ALBEDO = base + vec3(0.03) * line * fade;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	floor_mesh.material_override = material
	floor_mesh.position.y = ground
	_stage.add_child(floor_mesh)


func _vec3(value) -> Vector3:
	if value is Vector3:
		return value
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	if value is float or value is int:
		return Vector3.ONE * float(value)
	return Vector3.ZERO


func _file_path(out: String, file_name: String) -> String:
	var folder := ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	return folder.path_join(file_name)
