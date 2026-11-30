# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
## Renders visual effects to raw frames, which tools/vfx/make_previews.py turns into GIFs and contact sheets.
##
## One run renders every effect it's given, one after the other, on a plain stage framed by each effect's "preview"
## block (extent, center, ground, background, loops). Run it through tools/vfx/preview.sh, which takes the run lock,
## fixes the frame rate and the window size, and encodes the GIFs afterwards. Every effect is spawned with seed 1, so a
## preview is the same every time. Arguments after "--": effect paths (res://, absolute, or relative to the project), then
## [code]--out <folder>[/code] (default build/vfx_previews) and [code]--fps <n>[/code] (the same as Godot's --fixed-fps). Writes [code]<name>.rgb[/code] (the empty stage, then the frames, 8-bit RGB) and
## [code]<name>.json[/code] (size, fps, frame count, the effect's comment) for each effect.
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

var _env: Environment
var _camera: Camera3D
var _stage: Node3D
## The frame rate Godot runs at (preview.sh passes the same number to --fixed-fps): Godot keeps that argument to itself.
var _fps := 25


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
	var preview: Dictionary = spec.get("preview", {})
	var stage_name := str(spec.get("name", path.get_file().get_basename().get_basename()))
	_stage = Node3D.new()
	add_child(_stage)
	_env.background_color = Color(str(preview.get("background", "#0d0e13")))
	_frame_camera(preview)
	_add_ground(preview)

	var options := {"seed": 1}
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
	player.play()
	var size := Vector2i.ZERO
	var frames := 0
	var after_end := 0
	while frames < frame_cap:
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image.get_format() != Image.FORMAT_RGB8:
			image.convert(Image.FORMAT_RGB8)
		size = image.get_size()
		file.store_buffer(image.get_data())
		frames += 1
		if not player.is_playing():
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


func _frame_camera(preview: Dictionary) -> void:
	var extent := float(preview.get("extent", 2.0))
	var center := _vec3(preview.get("center", 0))
	var half_fov := deg_to_rad(FOV * 0.5)
	var view := get_viewport().get_visible_rect().size
	var fit := minf(1.0, view.x / maxf(view.y, 1.0))
	var distance := extent * 1.25 / (tan(half_fov) * fit) * ZOOM
	_camera.position = center + VIEW_DIRECTION.normalized() * distance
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
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	if value is float or value is int:
		return Vector3.ONE * float(value)
	return Vector3.ZERO


func _file_path(out: String, file_name: String) -> String:
	var folder := ProjectSettings.globalize_path(out) if out.begins_with("res://") else out
	return folder.path_join(file_name)
