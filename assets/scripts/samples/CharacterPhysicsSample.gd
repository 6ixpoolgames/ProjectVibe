# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## Spring-bone physics on the rigged characters: a test bed, not part of the framework (docs/TEST_AND_DEBUG_CODE.md).
##
## The courier and Nightshade sprint across, stop dead and settle, jump and roll, with [CharacterSpringBones] on: jiggle on the bust and
## backside, sway on the skirt, satchel, scarf tails and hair. They play the shared Quaternius library (assets/3d/animations).
## [code]-- --no-physics[/code] turns the physics off, for a before-and-after. [code]-- --only Courier[/code] shows one character;
## [code]-- --close[/code] frames the torso in side profile, where the jiggle reads. [code]-- --record <folder>[/code] records one pass for
## tools/vfx/make_previews.py, then quits (run it with [code]--fixed-fps 25 --resolution 720x480[/code], through tools/godot_run.sh).
## The characters are art's exports, copied into assets/vfx/samples/characters/ (not committed).
extends Node3D

const LIBRARY := "res://assets/3d/animations/quaternius_ual/UAL1_Standard.glb"
const CHARACTERS := [
	["Courier", "res://assets/vfx/samples/characters/courier_rig.glb", -0.7],
	["Nightshade", "res://assets/vfx/samples/characters/nightshade_rig.glb", 0.7],
]
## The pass: [from second, clip, speed along +x in m/s, caption].
const BEATS := [
	[0.0, "Idle", 0.0, "Standing"], [0.8, "Jog_Fwd", 3.2, "Jog"], [2.0, "Sprint", 6.0, "Sprint"], [3.2, "Idle", 0.0, "Stop dead: watch it settle"],
	[4.8, "Jump_Start", 0.0, "Jump"], [5.15, "Jump", 0.0, "Jump"], [5.6, "Jump_Land", 0.0, "Land"], [6.3, "Roll", 3.5, "Roll"],
	[7.4, "Idle", 0.0, "Settle"],
]
const PASS_SECONDS := 9.0
const RECORD_FPS := 25

var _bodies: Array[Node3D] = []
var _players: Array[AnimationPlayer] = []
var _springs: Array[SpringBoneSimulator3D] = []
var _camera: Camera3D
var _label: Label
var _clock := 0.0
var _beat := -1
var _speed := 0.0
var _physics := true
var _close := false
var _record_folder := ""
var _record_file: FileAccess
var _record_frames := 0
var _record_size := Vector2i.ZERO


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_physics = not args.has("--no-physics")
	_close = args.has("--close")
	var only := ""
	if args.find("--only") >= 0 and args.find("--only") + 1 < args.size():
		only = args[args.find("--only") + 1]
	var at := args.find("--record")
	if at >= 0 and at + 1 < args.size():
		_record_folder = args[at + 1]
	_build_stage()
	var library_scene: Node = load(LIBRARY).instantiate()
	var library: AnimationLibrary = (library_scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).get_animation_library("")
	library_scene.free()
	for entry in CHARACTERS:
		if only != "" and entry[0] != only:
			continue
		if not ResourceLoader.exists(entry[1]):
			print("character_physics_sample: %s isn't here (art's export, not committed); skipped" % entry[0])
			continue
		var body: Node3D = load(entry[1]).instantiate()
		body.position = Vector3(-4.0, 0, 0.0 if only != "" else entry[2])
		body.rotation.y = PI * 0.5 # exported facing +z; turned to face +x, the way they run
		add_child(body)
		var found := body.find_children("*", "AnimationPlayer", true, false)
		var player: AnimationPlayer = found[0] if not found.is_empty() else AnimationPlayer.new()
		if found.is_empty():
			body.add_child(player)
		player.add_animation_library("ual", library)
		_players.append(player)
		_bodies.append(body)
		if _physics:
			var skeleton: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
			_springs.append(CharacterSpringBones.add_to(skeleton))
	if _record_folder != "":
		DirAccess.make_dir_recursive_absolute(_record_folder)
		_record_file = FileAccess.open(_record_folder.path_join("character_physics_sample.rgb"), FileAccess.WRITE)
		if _record_file == null:
			push_error("can't write a recording in %s: %s" % [_record_folder, error_string(FileAccess.get_open_error())])
			get_tree().quit(1)
			return
		RenderingServer.frame_post_draw.connect(_grab)


func _build_stage() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 20)
	ground.mesh = plane
	var shader := Shader.new()
	shader.code = "shader_type spatial; varying vec3 w; void vertex(){ w = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }\nvoid fragment(){ vec2 c = abs(fract(w.xz + 0.5) - 0.5) / fwidth(w.xz); float l = 1.0 - clamp(min(c.x, c.y), 0.0, 1.0); ALBEDO = vec3(0.15, 0.16, 0.19) + vec3(0.08) * l; ROUGHNESS = 0.95; }"
	var material := ShaderMaterial.new()
	material.shader = shader
	ground.material_override = material
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 40, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.055, 0.07)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.8)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env
	add_child(world)
	_camera = Camera3D.new()
	_camera.fov = 38
	_camera.current = true
	add_child(_camera)
	var layer := CanvasLayer.new()
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 22)
	layer.add_child(_label)
	add_child(layer)


func _process(delta: float) -> void:
	_clock += delta
	while _beat + 1 < BEATS.size() and _clock >= BEATS[_beat + 1][0]:
		_beat += 1
		var beat: Array = BEATS[_beat]
		_speed = beat[2]
		_label.text = "%s   (spring bones %s)" % [beat[3], "on" if _physics else "off"]
		for player in _players:
			player.play("ual/" + str(beat[1]), 0.12)
	for body in _bodies:
		body.position.x += _speed * delta
	if not _bodies.is_empty():
		# Beside them and a little behind, so the backs (hair, satchel, scarf) and fronts both read.
		var x := _bodies[0].position.x
		if _close: # side profile at torso height: bust and backside both read
			_camera.position = Vector3(x + 0.15, 1.1, -1.9)
			_camera.look_at(Vector3(x + 0.05, 1.0, 0), Vector3.UP)
		else:
			_camera.position = Vector3(x - 1.6, 1.35, -3.6)
			_camera.look_at(Vector3(x + 0.3, 0.95, 0), Vector3.UP)
	if _clock >= PASS_SECONDS and _record_folder != "":
		_finish_recording()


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
	var meta := FileAccess.open(_record_folder.path_join("character_physics_sample.json"), FileAccess.WRITE)
	meta.store_string(JSON.stringify({"name": "character_physics_sample", "width": _record_size.x, "height": _record_size.y,
		"fps": RECORD_FPS, "frames": _record_frames}))
	meta.close()
	_record_folder = ""
	get_tree().quit(0)
