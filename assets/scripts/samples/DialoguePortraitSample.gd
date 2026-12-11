# Written by Claude (claude-opus-5-5), 2026-12-04. History: dialogue/CHANGELOG.md.
## The talking-portrait test: a character speaks through the dialogue box with a live portrait of her head beside the text, her face
## acting out the lines (moods, [code][face][/code] cues, the mouth with the voice), for checking dialogue, voice, face and portrait
## together.
## [br][br]
## Inez (art-face's rigged character and face set) says a short scripted run: a mood partway through a line, held and timed face
## cues, a question, CAPITALS, a pause, and a thought with no voice (her mouth flaps with the text instead). The camera cuts to a
## close-up of her face while she speaks: close-ups are on here, for checking; a game uses them in scripted scenes only.
## [br]Keys: Space or a click advances; C toggles close-ups; P toggles the portrait.
## [br][code]-- --frames=<folder>[/code]: the lines advance by themselves and every frame is saved (for a review clip); it quits
## after the last line. [code]-- --no-close-ups[/code] keeps the wide view.
extends Node3D

const CHARACTER := "res://assets/face/inez_reel/inez_reel.glb"
const FIT := "res://assets/face/inez_reel/inez_reel.json"
const FACE_SET := "res://assets/face/sets/inez_v2/face_set.tres"
const BOX_SCENE := "res://assets/scenes/dialogue/dialogue_box.tscn"
## The middle of her face at rest, and the way it looks (she faces +Z): what the portrait and the close-up frame.
const FACE_POINT := Vector3(0.0, 1.585, 0.0)
const FACE_FORWARD := Vector3(0, 0, 1)
## Her lines: [text, line mood, voiced]. Moods the face set has no expression for go through MOODS.
const LINES := [
	["Oh! [face=surprise,0.8]You made it. I was starting to think the road had eaten you.", &"", true],
	["[face=smirk]Not that I was worried. [face=wink,0.7]Much.", &"", true],
	["Did you at least bring the map?", &"", true],
	["[mood=angry]They took the WHOLE shipment![/mood] [pause=0.4]Every last crate.", &"", true],
	["(Keep calm. [face=effort]Think.)", &"", false],
	["So we take it back. [face=laugh]Loudly, if we have to!", &"happy", true],
]
const MOODS: Dictionary[StringName, StringName] = {&"angry": &"callout", &"happy": &"smile"}
# Body and hair until they have their own materials: the face's two-tone split by the real light, and a hull outline (as art-face's
# reel does).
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
const HAIR := Color("#6E2F2C")
const HAIR_SHADOW := Color("#4A1D1F")

var face: FaceAnimator
var box: DialogueBox
var portrait: LivePortrait
var close_ups := true
var _wide: Camera3D
var _close: Camera3D
var _frames := ""
var _frame := 0
var _done := false


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--frames="):
			_frames = argument.trim_prefix("--frames=")
			DirAccess.make_dir_recursive_absolute(_frames)
		elif argument == "--no-close-ups":
			close_ups = false
	_build_stage()
	var face_target := _build_character()
	_build_cameras()
	# The head's attachment takes the bone's pose a frame or two in: only then can the face's middle and its forward be placed on it.
	for i in 2:
		await get_tree().process_frame
	face_target.global_position = FACE_POINT
	portrait = LivePortrait.new()
	portrait.target = face_target
	portrait.face_axis = face_target.global_basis.inverse() * FACE_FORWARD
	portrait.distance = 0.55
	portrait.yaw_degrees = 18.0
	add_child(portrait)
	_build_dialogue()


func _build_stage() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.86, 0.85, 0.9)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.BLACK
	world.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	add_child(world)
	# The face shader splits light and shade by the scene's directional light.
	var light := DirectionalLight3D.new()
	add_child(light)
	light.look_at_from_position(Vector3(0.42, 0.45, 0.9), Vector3.ZERO)


# Inez with her face, set up as art-face's recipe says. Gives a node at the middle of her face that follows her head.
func _build_character() -> Node3D:
	var character: Node3D = (load(CHARACTER) as PackedScene).instantiate()
	add_child(character)
	var skeleton: Skeleton3D = character.find_children("*", "Skeleton3D", true, false)[0]
	face = FaceAnimator.new()
	face.face_set = load(FACE_SET)
	var fit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIT))
	face.face_set.eye_scale = fit["eye_scale"]
	face.face_set.mouth_scale = fit["eye_scale"]
	face.face_set.mouth_offset = Vector2(fit["mouth_offset"][0], fit["mouth_offset"][1])
	face.face_set.jaw_by_mouth = {&"smile": 0.1, &"laugh": 0.7, &"small_o": 0.4, &"clench": -0.5, &"shout": 1.0, &"hurt": 0.2}
	face.face_set.brow_by_shape = {&"raised": 0.8, &"lowered": -0.8, &"pinched_up": 0.5}
	face.nose_tip = Vector2(fit["nose_tip"][0], fit["nose_tip"][1])
	face.nose_from_mesh = true
	face.skeleton = skeleton
	face.head_bone = &"Head"
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh.get_blend_shape_count() > 0:
			face.mesh = mesh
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
	CharacterSpringBones.add_to(skeleton)
	# A point at the middle of her face, carried by the head bone, so the portrait follows her head.
	var attachment := BoneAttachment3D.new()
	attachment.bone_name = &"Head"
	skeleton.add_child(attachment)
	var face_point := Node3D.new()
	attachment.add_child(face_point)
	# Placed once the attachment has the head's pose (in _ready).
	return face_point


func _build_cameras() -> void:
	_wide = Camera3D.new()
	_wide.near = 0.02
	_wide.fov = 30.0
	add_child(_wide)
	_wide.look_at_from_position(Vector3(-1.1, 1.45, 2.6), Vector3(0.0, 1.25, 0.0))
	_close = Camera3D.new()
	_close.near = 0.02
	_close.fov = 20.0
	add_child(_close)
	_close.look_at_from_position(Vector3(0.0, 1.6, 1.05), Vector3(0.0, 1.585, 0.0))
	_wide.current = true


func _build_dialogue() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	box = (load(BOX_SCENE) as PackedScene).instantiate()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 24)
	box.auto_advance_after = 1.0 if _frames != "" else 0.0
	layer.add_child(box)
	var link := FaceDialogueLink.new()
	link.box = box
	link.mood_expressions = MOODS
	add_child(link)
	var inez := DialogueSpeaker.make("Inez", Color(1.0, 0.72, 0.5))
	# Her thoughts: the same face, no voice, so the mouth flaps with the text.
	var thinking := DialogueSpeaker.make("Inez (thinking)", Color(0.75, 0.8, 0.95))
	thinking.has_voice = false
	for speaker in [inez, thinking]:
		link.add_face(speaker, face)
		box.set_portrait(speaker, portrait.get_texture())
	var lines: Array[DialogueLine] = []
	for entry: Array in LINES:
		lines.append(DialogueLine.make(entry[0], inez if entry[2] else thinking, entry[1]))
	box.revealer.line_started.connect(func(_line: DialogueLine) -> void: _cut_to(close_ups))
	box.queue_finished.connect(func() -> void:
		_cut_to(false)
		_done = true)
	box.show_lines(lines)


func _cut_to(close: bool) -> void:
	_close.current = close
	_wide.current = not close


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_C:
		close_ups = not close_ups
		_cut_to(close_ups and box.is_active())
	elif key.keycode == KEY_P:
		box.portrait_frame.visible = not box.portrait_frame.visible


func _process(_delta: float) -> void:
	if _frames == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/frame_%05d.jpg" % [_frames, _frame], 0.93)
	_frame += 1
	if _done:
		print("DIALOGUE PORTRAIT saved: ", _frame)
		get_tree().quit()
