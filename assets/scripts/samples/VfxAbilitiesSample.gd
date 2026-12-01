# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## The base abilities' visual effects on the simple pawn: a test bed, not part of the framework (docs/TEST_AND_DEBUG_CODE.md).
##
## A pawn with the faction ability set runs a loop by script: a dash, a parry held into a guard, a heavy attack, then a swing into the
## heavy smash. A second pawn stands in front of it. Nothing here plays an effect: the VfxManager module sees each ability start and
## plays the base cue set's effects, as it would in any game.
## [br]
## [code]-- --record <folder>[/code] records one loop as raw frames for tools/vfx/make_previews.py, then quits (run it with
## [code]--fixed-fps 25 --resolution 640x400[/code], through tools/godot_run.sh).
extends Node3D

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const ABILITIES := "res://assets/scenes/samples/faction_abilities.tscn"
## The loop, in seconds: [when, what]. "hold"/"let go" press and release parry; the rest are presses.
const SCRIPT := [
	[0.6, "dash"], [1.7, "hold"], [2.9, "let go"], [3.6, "secondary"], [5.0, "primary"], [5.35, "secondary"],
]
const LOOP_SECONDS := 7.0
## The frame rate a recording is made at: run it with the same --fixed-fps (Godot keeps that argument to itself).
const RECORD_FPS := 25

var _pawn: Pawn
var _ai: AIController
var _camera: Camera3D
var _clock := 0.0
var _next := 0
var _record_folder := ""
var _record_file: FileAccess
var _record_frames := 0
var _record_size := Vector2i.ZERO


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--record")
	if at >= 0 and at + 1 < args.size():
		_record_folder = args[at + 1]
	_build_stage()
	_pawn = _spawn(Vector3(0, 0.1, 1.5), 0.0, true)
	_spawn(Vector3(0, 0.1, -2.2), PI, false) # someone to stand in the way
	if _record_folder != "":
		DirAccess.make_dir_recursive_absolute(_record_folder)
		_record_file = FileAccess.open(_record_folder.path_join("vfx_abilities_sample.rgb"), FileAccess.WRITE)
		RenderingServer.frame_post_draw.connect(_grab)


func _build_stage() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	mesh.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.16, 0.17, 0.2)
	material.roughness = 0.95
	mesh.material_override = material
	ground.add_child(mesh)
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	add_child(sun)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.055, 0.07)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	world.environment = env
	add_child(world)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	_camera.current = true
	add_child(_camera)


func _spawn(at: Vector3, yaw: float, with_abilities: bool) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	if with_abilities:
		pawn.add_child(load(ABILITIES).instantiate())
	pawn.position = at
	pawn.rotation.y = yaw # a Pawn reads its yaw from its rotation once, then never turns its root
	add_child(pawn)
	return pawn


func _physics_process(delta: float) -> void:
	if _ai == null and _pawn.controller_manager != null:
		_ai = _pawn.controller_manager.ai_controller as AIController
	if _ai == null:
		return
	_clock += delta
	while _next < SCRIPT.size() and _clock >= SCRIPT[_next][0]:
		var step: String = SCRIPT[_next][1]
		match step:
			"hold": _ai.hold(&"parry", true)
			"let go": _ai.hold(&"parry", false)
			_: _ai.press(StringName(step))
		_next += 1
	if _clock >= LOOP_SECONDS:
		if _record_folder != "":
			_finish_recording()
			return
		_clock = 0.0
		_next = 0


func _process(_delta: float) -> void:
	# A camera in front of the pawn and to its right, a little above, keeping it in view.
	var target := _pawn.get_visual().global_position if _pawn.get_visual() != null else _pawn.global_position
	_camera.position = target + Vector3(3.6, 2.6, -4.2)
	_camera.look_at(target + Vector3(0, 0.6, -1.3), Vector3.UP)


func _grab() -> void:
	var image := get_viewport().get_texture().get_image()
	if image.get_format() != Image.FORMAT_RGB8:
		image.convert(Image.FORMAT_RGB8)
	_record_size = image.get_size()
	_record_file.store_buffer(image.get_data())
	_record_frames += 1


func _finish_recording() -> void:
	RenderingServer.frame_post_draw.disconnect(_grab)
	_record_file.close()
	var meta := FileAccess.open(_record_folder.path_join("vfx_abilities_sample.json"), FileAccess.WRITE)
	meta.store_string(JSON.stringify({"name": "vfx_abilities_sample", "width": _record_size.x, "height": _record_size.y,
		"fps": RECORD_FPS, "frames": _record_frames}))
	meta.close()
	get_tree().quit(0)
