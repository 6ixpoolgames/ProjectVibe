# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## The rigged characters playing a shared animation library: a test bed, not part of the framework (docs/TEST_AND_DEBUG_CODE.md).
##
## The courier and Nightshade stand side by side and play the same Quaternius Universal Animation Library clips (CC0,
## assets/3d/animations/quaternius_ual), one after another. Nothing is re-authored per character: the library and both characters
## are imported with bone maps onto Godot's SkeletonProfileHumanoid (assets/3d/animations/bone_maps), so every skeleton is a
## GeneralSkeleton with the same bone names and every clip's tracks point at %GeneralSkeleton. The roll stands in for a dash, and
## plays the dash's effect.
## [br]
## The characters are art's exports, copied into assets/vfx/samples/characters/ (not committed); a missing one is skipped.
## [code]-- --record <folder>[/code] records one pass as raw frames for tools/vfx/make_previews.py, then quits (run it with
## [code]--fixed-fps 25 --resolution 720x480[/code], through tools/godot_run.sh).
extends Node3D

const LIBRARY := "res://assets/3d/animations/quaternius_ual/UAL1_Standard.glb"
const CHARACTERS := [
	["Courier", "res://assets/vfx/samples/characters/courier_rig.glb", Vector3(-0.75, 0, 0)],
	["Nightshade", "res://assets/vfx/samples/characters/nightshade_rig.glb", Vector3(0.75, 0, 0)],
]
## The clips in order, [name, seconds shown, plays the dash effect]. Godot's glTF import loops a clip whose name ends in "_Loop"
## and drops the suffix, so the library's Walk_Loop is "Walk" here, already looping.
const CLIPS := [
	["Idle", 1.6, false], ["Walk", 2.0, false], ["Jog_Fwd", 1.8, false], ["Sprint", 1.6, false],
	["Roll", 1.3, true], ["Sword_Attack", 1.7, false], ["Spell_Simple_Shoot", 1.6, false], ["Punch_Cross", 1.3, false],
]
const DASH_EFFECT := "res://assets/vfx/abilities/ability_dash.vfx.json"
const RECORD_FPS := 25

var _players: Array[AnimationPlayer] = []
var _bodies: Array[Node3D] = []
var _label: Label
var _clip := -1
var _clip_ends := 0.0
var _clock := 0.0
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
	var library_scene: Node = load(LIBRARY).instantiate()
	var library: AnimationLibrary = (library_scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).get_animation_library("")
	library_scene.free()
	for entry in CHARACTERS:
		if not ResourceLoader.exists(entry[1]):
			print("character_retarget_sample: %s isn't here (art's export, not committed); skipped" % entry[0])
			continue
		var body: Node3D = load(entry[1]).instantiate()
		body.position = entry[2]
		body.rotation.y = PI # exported facing +z (glTF's front); turned to face -z, toward the camera
		add_child(body)
		var player: AnimationPlayer = null
		var found := body.find_children("*", "AnimationPlayer", true, false)
		if found.is_empty():
			player = AnimationPlayer.new() # Nightshade has no clips of her own
			body.add_child(player)
		else:
			player = found[0]
		player.add_animation_library("ual", library)
		_players.append(player)
		_bodies.append(body)
	if _record_folder != "":
		DirAccess.make_dir_recursive_absolute(_record_folder)
		_record_file = FileAccess.open(_record_folder.path_join("character_retarget_sample.rgb"), FileAccess.WRITE)
		if _record_file == null:
			push_error("can't write a recording in %s: %s" % [_record_folder, error_string(FileAccess.get_open_error())])
			get_tree().quit(1)
			return
		RenderingServer.frame_post_draw.connect(_grab)
	_next_clip()


func _build_stage() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30, 30)
	ground.mesh = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.16, 0.17, 0.2)
	ground.material_override = material
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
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
	env.glow_enabled = true
	world.environment = env
	add_child(world)
	var camera := Camera3D.new()
	camera.fov = 40
	camera.position = Vector3(1.2, 1.5, -4.2)
	add_child(camera)
	camera.look_at(Vector3(0, 0.85, 0), Vector3.UP)
	camera.current = true
	var layer := CanvasLayer.new()
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 22)
	layer.add_child(_label)
	add_child(layer)


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= _clip_ends:
		_next_clip()


func _next_clip() -> void:
	_clip += 1
	if _clip >= CLIPS.size():
		if _record_folder != "":
			_finish_recording()
			return
		_clip = 0
	var clip: Array = CLIPS[_clip]
	_clip_ends = _clock + float(clip[1])
	_label.text = "Quaternius UAL: %s  (shared by both characters)" % clip[0]
	for player in _players:
		player.play("ual/" + str(clip[0]), 0.2)
	if clip[2]:
		var vfx: VfxManager = GameMode.get_module(VfxManager)
		if vfx != null:
			var cue := VfxCueDefinition.new()
			cue.effect = DASH_EFFECT
			for body in _bodies:
				vfx.play(cue, body)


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
	var meta := FileAccess.open(_record_folder.path_join("character_retarget_sample.json"), FileAccess.WRITE)
	meta.store_string(JSON.stringify({"name": "character_retarget_sample", "width": _record_size.x, "height": _record_size.y,
		"fps": RECORD_FPS, "frames": _record_frames}))
	meta.close()
	get_tree().quit(0)
