# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## The shader face's demo reel: a whole rigged character (body, joined head, hair on spring bones) acting through a clip
## while the face runs its expressions, gaze, blinks and talking. Two views of the same scene: the face close up, and
## head and shoulders from her side for the hair.
##
## The character is the art workspace's export (tools/blender_pipeline/face/reel_export.py): its head carries the face
## layout and the jaw and brow shapes, and its clip "Reel" is 20 seconds long. The script below is timed to that clip.
## [br]Record: [code]--fixed-fps 60 --resolution 1600x900 ... face_reel.tscn -- --frames=<folder>[/code], then
## tools/face/make_demo_clip.py <folder> <out.mp4> 60.
## [br][code]-- --dialogue[/code]: she stands still and speaks a few lines through a dialogue box instead, her face driven by
## the lines' moods, [code][face][/code] cues and voice ([FaceDialogueLink]). Space or a click advances; with --frames the
## lines advance by themselves and the run ends with the last.
extends Node

const CHARACTER := "res://assets/face/inez_reel/inez_reel.glb"
const FIT := "res://assets/face/inez_reel/inez_reel.json"
const FACE_SET := "res://assets/face/sets/inez_v2/face_set.tres"
const SECONDS := 20.0
const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"
## What she says in the dialogue mode. Moods the set has no expression named for go through DIALOGUE_MOODS.
const LINES := [
	["Oh! [face=surprise,0.8]You made it. I was starting to think the road had eaten you.", &""],
	["[face=smirk]Not that I was worried. [face=wink,0.7]Much.", &""],
	["[mood=angry]They took the whole shipment![/mood] [pause=0.4]Every last crate.", &""],
	["So we take it back. [face=laugh]Loudly, if we have to!", &"happy"],
]
const DIALOGUE_MOODS: Dictionary[StringName, StringName] = {&"angry": &"callout", &"happy": &"smile"}
## Hair colours until the hair has its own texture.
const HAIR := Color("#6E2F2C")
const HAIR_SHADOW := Color("#4A1D1F")
## The ponytail's and the tendrils' feel on the game's spring bones: [stiffness, drag, gravity, radius], art's tuned values.
const PONY_FEEL := [1.8, 0.45, 0.25, 0.03]
const TENDRIL_FEEL := [1.0, 0.35, 0.5, 0.012]
## The face's part of the script: [second, what, value]. Moods hold until the next; "react" plays over the mood for a second.
const SCRIPT := [
	[0.0, "mood", &"neutral", "Neutral: blinks, gaze"],
	[2.0, "mood", &"smirk", "Smirk, head turn"],
	[4.0, "mood", &"smile", "Smile"],
	[4.9, "mood", &"laugh", "Laugh: jaw and brows stretch"],
	[6.0, "mood", &"surprise", "Surprise, head turn the other way"],
	[7.7, "mood", &"neutral", ""],
	[8.0, "talk", true, "Talking"],
	[10.5, "talk", false, ""],
	[10.6, "mood", &"effort", "Effort"],
	[11.5, "mood", &"callout", "Callout"],
	[12.4, "mood", &"laugh", "Hops: hair on spring bones"],
	[13.6, "mood", &"aim_focus", "Aim focus, spin"],
	[15.6, "mood", &"neutral", ""],
	[15.7, "react", &"wink", "Wink"],
	[16.6, "mood", &"hurt", "Hurt"],
	[18.0, "mood", &"smile", "Smile, gaze"],
]
# Body and hair: the same two-tone split as the face's skin, by the real light.
const TOON := "shader_type spatial;
render_mode specular_disabled;
uniform vec3 colour : source_color;
uniform vec3 shadow_colour : source_color;
void fragment() { ALBEDO = colour; }
void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float lit = smoothstep(0.11, 0.13, dot(NORMAL, LIGHT));
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(shadow_colour / max(colour, vec3(0.001)), vec3(1.0), lit);
	}
}"
const HULL := "shader_type spatial;
render_mode unshaded, cull_front;
uniform vec3 colour : source_color;
void vertex() { VERTEX += NORMAL * 0.0013; }
void fragment() { ALBEDO = colour; }"

var face: FaceAnimator
var label: Label
var _frames := ""
var _frame := 0
var _step := 0
var _dialogue := false
var _done := false


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--frames="):
			_frames = argument.trim_prefix("--frames=")
			DirAccess.make_dir_recursive_absolute(_frames)
		if argument == "--dialogue":
			_dialogue = true
	var box := HBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 4)
	add_child(box)
	var views: Array[SubViewport] = []
	for i in 2:
		var holder := SubViewportContainer.new()
		holder.stretch = true
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(holder)
		var view := SubViewport.new()
		view.msaa_3d = Viewport.MSAA_4X
		holder.add_child(view)
		views.append(view)
	views[0].own_world_3d = true
	views[1].world_3d = views[0].find_world_3d()
	var stage := views[0]
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.86, 0.85, 0.9)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.BLACK
	world.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	stage.add_child(world)
	var light := DirectionalLight3D.new()
	stage.add_child(light)
	light.look_at_from_position(Vector3(0.42, 0.45, 0.9), Vector3.ZERO)
	var character: Node3D = (load(CHARACTER) as PackedScene).instantiate()
	stage.add_child(character)
	var skeleton: Skeleton3D = character.find_children("*", "Skeleton3D", true, false)[0]
	face = FaceAnimator.new()
	face.face_set = load(FACE_SET)
	var fit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIT))
	face.face_set.eye_scale = fit["eye_scale"]
	face.face_set.mouth_scale = fit["eye_scale"] # a layered set keeps its drawn eye-to-mouth proportion
	face.face_set.mouth_offset = Vector2(fit["mouth_offset"][0], fit["mouth_offset"][1])
	face.face_set.jaw_by_mouth = {&"smile": 0.1, &"laugh": 0.7, &"small_o": 0.4, &"clench": -0.5, &"shout": 1.0, &"hurt": 0.2}
	face.face_set.brow_by_shape = {&"raised": 0.8, &"lowered": -0.8, &"pinched_up": 0.5}
	face.nose_tip = Vector2(fit["nose_tip"][0], fit["nose_tip"][1])
	face.nose_from_mesh = true
	face.skeleton = skeleton
	face.head_bone = &"Head"
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh.get_blend_shape_count() > 0:
			face.mesh = mesh # the head: the one mesh with the jaw and brow shapes
		else:
			var hair := mesh.name.containsn("hair")
			var toon := ShaderMaterial.new()
			toon.shader = Shader.new()
			toon.shader.code = TOON
			toon.set_shader_parameter(&"colour", HAIR if hair else face.face_set.skin_colour)
			toon.set_shader_parameter(&"shadow_colour", HAIR_SHADOW if hair else face.face_set.skin_shadow_colour)
			var hull := ShaderMaterial.new()
			hull.shader = Shader.new()
			hull.shader.code = HULL
			hull.set_shader_parameter(&"colour", face.face_set.line_colour)
			toon.next_pass = hull
			for surface in mesh.mesh.get_surface_count():
				mesh.set_surface_override_material(surface, toon)
	character.add_child(face)
	var springs := CharacterSpringBones.add_to(skeleton)
	for i in springs.get_setting_count():
		var feel: Array = PONY_FEEL if String(springs.get_root_bone_name(i)).begins_with("J_Sec_HairBack") else TENDRIL_FEEL
		springs.set_stiffness(i, feel[0])
		springs.set_drag(i, feel[1])
		springs.set_gravity(i, feel[2])
		springs.set_radius(i, feel[3])
	var player: AnimationPlayer = character.find_children("*", "AnimationPlayer", true, false)[0]
	if not _dialogue:
		player.play(&"Reel")
	# The face close up from the front (she faces +Z), and head and shoulders from her right and a little in front.
	for placing: Array in [[stage, Vector3(0.0, 1.6, 1.05), Vector3(0.0, 1.585, 0.0), 20.0], [views[1], Vector3(-1.75, 1.6, 0.75), Vector3(0.0, 1.5, 0.03), 22.0]]:
		var camera := Camera3D.new()
		camera.near = 0.02
		camera.fov = placing[3]
		placing[0].add_child(camera)
		camera.look_at_from_position(placing[1], placing[2])
	var layer := CanvasLayer.new()
	label = Label.new()
	label.position = Vector2(16, 12)
	label.add_theme_font_size_override(&"font_size", 24)
	label.add_theme_color_override(&"font_color", Color(0.1, 0.1, 0.15))
	layer.add_child(label)
	add_child(layer)
	if _dialogue:
		var dialogue_box: DialogueBox = (load(BOX_SCENE) as PackedScene).instantiate()
		dialogue_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 24)
		dialogue_box.auto_advance_after = 0.9 if _frames != "" else 0.0
		layer.add_child(dialogue_box)
		var link := FaceDialogueLink.new()
		link.box = dialogue_box
		link.mood_expressions = DIALOGUE_MOODS
		add_child(link)
		var inez := DialogueSpeaker.make("Inez", Color(1.0, 0.72, 0.5))
		link.add_face(inez, face)
		var lines: Array[DialogueLine] = []
		for entry: Array in LINES:
			lines.append(DialogueLine.make(entry[0], inez, entry[1]))
		dialogue_box.queue_finished.connect(func() -> void: _done = true)
		dialogue_box.show_lines(lines)


func _process(_delta: float) -> void:
	var t := _frame / 60.0
	while not _dialogue and _step < SCRIPT.size() and SCRIPT[_step][0] <= t:
		var entry: Array = SCRIPT[_step]
		match entry[1]:
			"mood": face.mood = entry[2]
			"talk": face.talking = entry[2]
			"react": face.play_expression(entry[2], 60)
		if entry[3] != "":
			label.text = entry[3]
		_step += 1
	# The gaze sweeps at the start and the end, and follows the head turns a little in between.
	var sweep := sin(TAU * t / 1.6) * (1.0 if t < 1.9 or t > 18.2 else 0.0)
	face.gaze = Vector2(0.0 if _dialogue else sweep, 0.0)
	if _frames != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s/frame_%05d.jpg" % [_frames, _frame], 0.93)
	_frame += 1
	if _frames != "" and (_done if _dialogue else t >= SECONDS):
		print("FACE REEL saved: ", _frame)
		get_tree().quit()
