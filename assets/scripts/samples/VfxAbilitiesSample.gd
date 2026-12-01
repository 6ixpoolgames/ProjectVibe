# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## The base abilities' visual effects on the simple pawn: a test bed, not part of the framework (docs/TEST_AND_DEBUG_CODE.md).
##
## A pawn with the faction ability set runs a loop by script: a dash, a parry held into a guard, a heavy attack, then a swing into the
## heavy smash. A second pawn stands in front of it, and the loop ends with a magic missile (the bolt) at it. Nothing here plays an effect: the VfxManager module sees each ability start and
## plays the base cue set's effects, as it would in any game.
## [br]
## The pawn wears the Kenney knight (CC0, placeholder art) and plays its clips: idle, walk or sprint by how fast the drawn model moves,
## and each ability's clip while it runs, stretched to the ability's run. That animator is a sample's stand-in for animation v0
## (docs/ROADMAP.md item 6), kept here until that's designed.
## [br]
## [code]-- --look=<name>[/code] draws it as that character instead (resources/animation/<name>_look.tres, such as courier), animated by
## the real PawnAnimator, so the cue tags it sends (the bolt's cast) play their effects too.
## [br]
## [code]-- --record <folder>[/code] records one loop as raw frames for tools/vfx/make_previews.py, then quits (run it with
## [code]--fixed-fps 25 --resolution 640x400[/code], through tools/godot_run.sh).
extends Node3D

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const ABILITIES := "res://assets/scenes/samples/faction_abilities.tscn"
## The loop, in seconds: [when, what]. "walk" sets off sideways (each loop the other way), "sprint"/"walk on" hold and let go of the
## sprint, "stop" stands still, "face" turns toward the other pawn, "hold"/"let go" press and release parry; the rest are presses.
const SCRIPT := [
	[0.0, "walk"], [0.9, "sprint"], [1.4, "dash"], [1.75, "walk on"], [1.8, "stop"], [2.0, "face"], [2.4, "stop"],
	[2.6, "hold"], [3.8, "let go"], [4.4, "secondary"], [5.9, "primary"], [6.25, "secondary"], [7.0, "jump"], [7.6, "ability_3"],
]
const LOOP_SECONDS := 9.2
const KNIGHT := "res://assets/3d/miniCharacters/Models/GLB format/character-knight.glb"
## Ability name -> [clip, played while it runs]. A dash plays the sprint, faster.
const ABILITY_CLIPS := {
	&"Dash": "sprint", &"Parry": "holding-both", &"MeleeAttack": "attack-melee-right", &"SecondSwing": "attack-melee-left",
	&"HeavyAttack": "attack-melee-right", &"HeavySmash": "attack-melee-left",
}
## Ground speed (m/s) at which the walk turns into the sprint, and the speeds each clip was made for.
const SPRINT_FROM := 7.0
const WALK_CLIP_SPEED := 4.0
const SPRINT_CLIP_SPEED := 8.0
## The frame rate a recording is made at: run it with the same --fixed-fps (Godot keeps that argument to itself).
const RECORD_FPS := 25

var _pawn: Pawn
var _ai: AIController
var _anim: AnimationPlayer
var _last_place := Vector3.ZERO
var _ability_clip := "" # the ability clip playing, or "" for walking about
var _side := 1.0 # which way this loop walks
var _target: Pawn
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
	_pawn = _spawn(Vector3(-8.5, 0.1, 1.5), 0.0, true) # it walks, sprints and dashes past the other pawn, ending beside it
	var look_name := ""
	for argument in args:
		if argument.begins_with("--look="):
			look_name = argument.trim_prefix("--look=")
	if look_name == "":
		_dress(_pawn)
	else:
		_draw_as(_pawn, load("res://assets/scripts/resources/animation/%s_look.tres" % look_name))
	_target = _spawn(Vector3(0, 0.1, -2.2), PI, false) # someone to stand in the way
	if _record_folder != "":
		DirAccess.make_dir_recursive_absolute(_record_folder)
		_record_file = FileAccess.open(_record_folder.path_join("vfx_abilities_sample.rgb"), FileAccess.WRITE)
		if _record_file == null:
			push_error("can't write a recording in %s: %s" % [_record_folder, error_string(FileAccess.get_open_error())])
			get_tree().quit(1)
			return
		RenderingServer.frame_post_draw.connect(_grab)


func _build_stage() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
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


# Swaps the capsule for the knight and finds its animation player. The knight faces +z (glTF's front): turned to face the pawn's -z.
func _dress(pawn: Pawn) -> void:
	var model := pawn.get_visual().get_node("Model") as Node3D
	for part in ["Body", "FacingMarker"]:
		var node := model.get_node_or_null(part) as Node3D
		if node != null:
			node.visible = false
	var knight: Node3D = load(KNIGHT).instantiate()
	knight.rotation.y = PI
	knight.scale = Vector3.ONE * 1.6 # the mini knight is about 1.1 m tall
	model.add_child(knight)
	var players := knight.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0]
	for clip in ["idle", "walk", "sprint", "holding-both"]:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_anim.play("idle")


# Draws the pawn as a character, through the animator every unit body has (as ArenaSample._draw_as does).
func _draw_as(pawn: Pawn, look: CharacterLook) -> void:
	var animator := PawnAnimator.of(pawn)
	if animator == null:
		animator = PawnAnimator.new()
		animator.name = "PawnAnimator"
		pawn.get_visual().get_node("Model").add_child(animator)
	animator.look = look


# Each rendered frame: an ability running plays its clip, stretched to its run; otherwise idle, walk or sprint by the drawn model's
# speed, the clip sped up or slowed to match it so feet don't slide.
func _animate(delta: float) -> void:
	if _anim == null:
		return
	var place := _pawn.get_visual().global_position
	var speed := Vector2(place.x - _last_place.x, place.z - _last_place.z).length() / maxf(delta, 0.0001)
	_last_place = place
	var running_ability: AbilityBase = null
	for ability in _pawn.ability_manager.get_abilities():
		if ability.ends_at >= 0 and ABILITY_CLIPS.has(StringName(ability.name)):
			running_ability = ability
			break
	if running_ability != null:
		var clip: String = ABILITY_CLIPS[StringName(running_ability.name)]
		var key := "%s@%d" % [running_ability.name, running_ability.started_at]
		if key != _ability_clip and _anim.has_animation(clip):
			_ability_clip = key
			var run_seconds := maxf(_run_ticks(running_ability) * TickDriver.get_tick_dt(), 0.05)
			var rate := 1.8 if clip == "sprint" else _anim.get_animation(clip).length / run_seconds
			if clip == "holding-both":
				rate = 1.0
			_anim.play(clip, 0.08, rate)
		return
	_ability_clip = ""
	var target := "idle"
	var rate := 1.0
	if speed > SPRINT_FROM:
		target = "sprint"
		rate = clampf(speed / SPRINT_CLIP_SPEED, 0.6, 1.8)
	elif speed > 0.3:
		target = "walk"
		rate = clampf(speed / WALK_CLIP_SPEED, 0.6, 1.8)
	if _anim.current_animation != target:
		_anim.play(target, 0.15, rate)


# How long an ability's run really lasts, in ticks. An attack's steps (windup, sweep, recovery) end it, so its ends_at is only its
# cap: its definition's step lengths add up to the run. Others end at ends_at, capped at 3 s (a held guard).
func _run_ticks(ability: AbilityBase) -> int:
	var definition = ability.get("definition")
	if definition != null and "windup_ticks" in definition:
		return TickDriver.ticks_at_rate(definition.windup_ticks + definition.hit_ticks + definition.recovery_ticks)
	return mini(ability.ends_at - ability.started_at, TickDriver.ticks_at_rate(180))


func _physics_process(delta: float) -> void:
	if _ai == null and _pawn.controller_manager != null:
		_ai = _pawn.controller_manager.ai_controller as AIController
	if _ai == null:
		return
	_clock += delta
	while _next < SCRIPT.size() and _clock >= SCRIPT[_next][0]:
		var step: String = SCRIPT[_next][1]
		match step:
			"walk": _ai.move_in_direction(Vector3(_side, 0, 0))
			"sprint": _ai.hold(&"sprint", true)
			"walk on": _ai.hold(&"sprint", false)
			"stop": _ai.move_in_direction(Vector3.ZERO)
			"face":
				_ai.move_in_direction((_target.global_position - _pawn.global_position) * Vector3(1, 0, 1))
				_ai.look_at_point(_target.global_position + Vector3(0, 1, 0)) # the parry and attacks turn to where it looks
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
		_side = -_side


func _process(delta: float) -> void:
	_animate(delta)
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
