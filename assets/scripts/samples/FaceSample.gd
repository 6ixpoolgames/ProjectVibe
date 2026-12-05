# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## The shader face's test bed: the base head with a layered face set, a light to swing round it, and keys for every expression.
##
## Keys: 1 to 0 pick an expression as the mood, R plays "hurt" as a reaction, T toggles talking, B toggles blinking, the mouse moves
## the gaze, left and right arrows swing the light, up and down turn the head, C steps the camera (portrait, close-up, three-quarter).
## [br]Pictures for checking, with no keys: [code]-- --shots=<folder>[/code] saves a set of views and quits.
## [br]A demonstration clip: [code]--fixed-fps 60 ... -- --demo=<folder>[/code] plays a scripted run through everything and saves its
## frames (30 a second) for tools/face/make_demo_clip.py to join.
extends Node3D

const HEAD := "res://assets/face/base_head/base_head.glb"
const SHADOW_MAP := "res://assets/face/base_head/base_head_face_shadow.png"
const EAR_NORMALS := "res://assets/face/base_head/base_head_normal_ears.png"
const FACE_SET := "res://assets/face/sets/placeholder/face_set.tres"
const SIDE_SHAPES := "res://assets/face/sets/placeholder/side.png"
const INEZ_HEADS := "res://assets/face/%s/inez_head.%s" # the folder: inez (the Meshy body's own head) or inez_sculpted (the mannequin head)
const INEZ_SET := "res://assets/face/sets/inez_v1/face_set.tres"
const INEZ_SET_NO_NOSE := "res://assets/face/sets/inez_v1_no_nose/face_set.tres"
const VIEW_NAMES := ["surface", "hybrid", "billboard"]
const MOODS: Array[StringName] = [&"neutral", &"aim_focus", &"smirk", &"smile", &"laugh", &"surprise", &"effort", &"callout", &"hurt", &"wink"]
const CAMERAS := [[Vector3(0, -0.02, 0.62), 22.0], [Vector3(0, -0.01, 0.34), 22.0], [Vector3(0.36, 0.0, 0.5), 22.0], [Vector3(0.6, 0.0, 0.12), 22.0]]

var face: FaceAnimator
var head: Node3D
var light: DirectionalLight3D
var camera: Camera3D
var label: Label
var _light_angle := 25.0 # degrees round the head, + = from her left
var _camera := 0
var _camera_back := 1.0
var _moods: Array[StringName] = MOODS
var _caption := "" # the demonstration's own line, shown in place of the keys


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.86, 0.85, 0.9)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.BLACK
	world.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	add_child(world)
	light = DirectionalLight3D.new()
	add_child(light)
	camera = Camera3D.new()
	camera.near = 0.02
	add_child(camera)
	var sculpted := OS.get_cmdline_user_args().has("--head=inez_sculpted")
	var inez := sculpted or OS.get_cmdline_user_args().has("--head=inez")
	var folder := "inez_sculpted" if sculpted else "inez"
	head = (load(INEZ_HEADS % [folder, "glb"] if inez else HEAD) as PackedScene).instantiate()
	add_child(head)
	face = FaceAnimator.new()
	face.mesh = _first_mesh(head)
	if inez:
		# Inez's faceless head with her version 1 Codex set, placed by the landmark fit her head's export wrote.
		_moods = [&"poised", &"challenge", &"side_eye", &"flustered", &"laugh", &"battle_cry", &"dread", &"impact", &"blink"]
		face.face_set = load(INEZ_SET_NO_NOSE if sculpted else INEZ_SET)
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--set="): # another set on the same head and placement, by its folder under assets/face/sets
				face.face_set = load("res://assets/face/sets/%s/face_set.tres" % argument.trim_prefix("--set="))
		var fit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INEZ_HEADS % [folder, "json"]))
		face.face_set.eye_scale = fit["eye_scale"]
		face.face_set.mouth_scale = fit["mouth_scale"]
		face.face_set.mouth_offset = Vector2(fit["mouth_offset"][0], fit["mouth_offset"][1])
		face.nose_tip = Vector2(fit["nose_tip"][0], fit["nose_tip"][1])
		face.nose_under_mark = false # her set draws the nostrils
		if sculpted:
			# The retopologized mannequin head: its own nose, so none drawn, and jaw and brow blend shapes for squash and stretch.
			face.nose_from_mesh = true
			face.face_set.jaw_by_mouth = {&"challenge": 0.35, &"flustered": -0.2, &"laugh": 0.8, &"battle_cry": 1.0, &"dread": 0.3, &"impact": -0.7}
			face.face_set.brow_by_shape = {&"challenge": 0.4, &"side_eye": 0.25, &"flustered": 0.5, &"laugh": 0.45, &"battle_cry": -0.7,
				&"dread": 0.9, &"impact": -0.9, &"blink": -0.3}
			if face.face_set.brow_shapes.has("raised"):
				# A layered set (--set=): the layout's expressions, and stretch looked up by its part shapes.
				_moods = MOODS
				# The fit's mouth scale was worked out for the version 1 art's sizes; a layered set keeps its drawn
				# eye-to-mouth proportion, enlarged as one.
				face.face_set.mouth_scale = face.face_set.eye_scale
				face.face_set.jaw_by_mouth = {&"smile": 0.1, &"laugh": 0.7, &"small_o": 0.4, &"clench": -0.5, &"shout": 1.0, &"hurt": 0.2}
				face.face_set.brow_by_shape = {&"raised": 0.8, &"lowered": -0.8, &"pinched_up": 0.5}
			if OS.get_cmdline_user_args().has("--no-stretch"):
				face.stretch = 0.0
		_camera_back = 1.35 if sculpted else 1.25 # these heads are larger in the frame than the base head
	else:
		face.face_set = load(FACE_SET)
		# The placeholder on this head, to the owner's eye: eyes and mouth 30% larger, the eyes a quarter of their height lower.
		face.face_set.eye_scale = 1.3
		face.face_set.eye_offset = Vector2(0.0, 0.027)
		face.face_set.mouth_scale = 1.3
		face.shadow_map = load(SHADOW_MAP)
		face.ear_normal_map = load(EAR_NORMALS)
	face.face_set.side_parts = load(SIDE_SHAPES)
	add_child(face)
	var layer := CanvasLayer.new()
	label = Label.new()
	label.position = Vector2(12, 8)
	label.add_theme_color_override(&"font_color", Color(0.1, 0.1, 0.15))
	layer.add_child(label)
	add_child(layer)
	_place()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--shots="):
			_take_shots(argument.trim_prefix("--shots="))
		if argument.begins_with("--view="):
			face.view_mode = int(argument.trim_prefix("--view="))
		if argument.begins_with("--stretch-demo="):
			_play_stretch_demo(argument.trim_prefix("--stretch-demo="))
		if argument.begins_with("--sweep="):
			_play_sweep(argument.trim_prefix("--sweep="))
		if argument.begins_with("--angles="):
			_take_angles(argument.trim_prefix("--angles="))
		if argument.begins_with("--demo="):
			_play_demo(argument.trim_prefix("--demo="))


func _process(_delta: float) -> void:
	if Input.is_key_pressed(KEY_LEFT):
		_light_angle -= 1.5
	if Input.is_key_pressed(KEY_RIGHT):
		_light_angle += 1.5
	if Input.is_key_pressed(KEY_UP):
		head.rotation.y += 0.02
	if Input.is_key_pressed(KEY_DOWN):
		head.rotation.y -= 0.02
	_place()
	if _caption != "":
		label.text = _caption
		return
	label.text = "mood %s   light %d   talking %s   blinks %s   view %s\n1-0 mood, R hurt, T talk, B blink, mouse gaze, arrows light / head, C camera, V view" % [
		face.mood, roundi(_light_angle), face.talking, face.blinks, VIEW_NAMES[face.view_mode]]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and label.visible:
		var size := get_viewport().get_visible_rect().size
		face.gaze = ((event as InputEventMouseMotion).position / size * 2.0 - Vector2.ONE)
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key >= KEY_0 and key <= KEY_9:
			face.mood = _moods[posmod(key - KEY_1, 10) % _moods.size()]
		elif key == KEY_R:
			face.play_expression(&"hurt", 40)
		elif key == KEY_T:
			face.talking = not face.talking
		elif key == KEY_B:
			face.blinks = not face.blinks
		elif key == KEY_V:
			face.view_mode = (face.view_mode + 1) % 3
		elif key == KEY_C:
			_camera = (_camera + 1) % CAMERAS.size()


func _place() -> void:
	# The light comes from in front of the head, swung round it by the angle and from a little above.
	var to_light := Vector3(sin(deg_to_rad(_light_angle)), 0.45, cos(deg_to_rad(_light_angle))).normalized()
	light.look_at_from_position(to_light, Vector3.ZERO)
	camera.position = CAMERAS[_camera][0] * _camera_back
	camera.fov = CAMERAS[_camera][1]
	camera.look_at(Vector3(0, -0.02, 0))


func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	for child in node.get_children():
		var found := _first_mesh(child)
		if found != null:
			return found
	return null


# Each shot: file name, camera, light angle, mood, gaze, talking tick or -1.
func _take_shots(folder: String) -> void:
	label.visible = false
	face.blinks = false
	DirAccess.make_dir_recursive_absolute(folder)
	var shots := []
	for i in _moods.size():
		shots.append(["mood_%02d_%s" % [i, _moods[i]], 0, 25.0, _moods[i], Vector2.ZERO, 0.0])
	for angle: float in [-120.0, -70.0, -35.0, 0.0, 35.0, 70.0, 120.0, 180.0]:
		shots.append(["light_%+04d" % roundi(angle), 0, angle, &"neutral", Vector2.ZERO, 0.0])
	for look: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1), Vector2(0.7, 0.7)]:
		shots.append(["gaze_%+.1f_%+.1f" % [look.x, look.y], 1, 25.0, &"neutral", look, 0.0])
	shots.append(["close_smirk", 1, 25.0, &"smirk", Vector2(0.4, 0.0), 0.0])
	shots.append(["close_hurt", 1, -40.0, &"hurt", Vector2.ZERO, 0.0])
	for turn: float in [0.0, 30.0, 60.0, 90.0]:
		shots.append(["turn_%02d" % roundi(turn), 0, 25.0, &"smile", Vector2.ZERO, turn])
	shots.append(["three_quarter_camera", 2, 25.0, &"neutral", Vector2.ZERO, 0.0])
	shots.append(["profile_camera", 3, 25.0, &"neutral", Vector2.ZERO, 0.0])
	for shot: Array in shots:
		_camera = shot[1]
		_light_angle = shot[2]
		face.mood = shot[3]
		face.gaze = shot[4]
		head.rotation.y = deg_to_rad(shot[5])
		_place()
		await get_tree().process_frame
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(folder.path_join(shot[0] + ".png"))
	print("FACE SHOTS saved: ", shots.size())
	get_tree().quit()


# The demonstration, in frames at 60 a second: each part is [frames, caption, what to set at a point 0..1 through it].
func _play_demo(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	label.add_theme_font_size_override(&"font_size", 26)
	face.blink_every_ticks = 100
	var circle := func(t: float) -> Vector2: return Vector2(cos(t * TAU), sin(t * TAU))
	var parts := [[90, "Blinking: the eyes only, timed from the game tick", func(_t: float) -> void: pass]]
	for mood: StringName in MOODS.slice(1):
		parts.append([55, "Expression: %s (one shape per part, picked by name)" % mood, func(_t: float) -> void: face.mood = mood])
	parts.append([20, "", func(_t: float) -> void: face.mood = &"neutral"])
	parts.append([200, "Gaze: the irises slide behind the eye openings", func(t: float) -> void:
		_camera = 1
		face.gaze = circle.call(t * 2.0) * minf(1.0, t * 8.0) * minf(1.0, (1.0 - t) * 8.0)])
	parts.append([180, "Talking: the mouth flaps while the eyes keep their expression", func(t: float) -> void:
		_camera = 0
		face.gaze = Vector2.ZERO
		face.mood = &"smile" if t > 0.5 else &"neutral"
		face.talking = t < 0.97])
	parts.append([40, "A reaction over the mood: hit", func(t: float) -> void:
		face.mood = &"neutral"
		if t == 0.0:
			face.play_expression(&"hurt", 30)])
	parts.append([300, "The skin's shadow follows the light round the head", func(t: float) -> void:
		_light_angle = 25.0 + sin(t * TAU) * 130.0])
	parts.append([240, "Turning: the face stays drawn, and fades toward profile", func(t: float) -> void:
		_light_angle = 25.0
		face.mood = &"smirk"
		head.rotation.y = sin(t * TAU) * deg_to_rad(65.0)])
	parts.append([150, "Close up: asymmetric expressions", func(t: float) -> void:
		head.rotation.y = 0.0
		_camera = 1
		face.mood = &"wink" if t < 0.5 else &"hurt"])
	parts.append([30, "", func(_t: float) -> void:
		_camera = 0
		face.mood = &"neutral"])
	var saved := 0
	var frame := 0
	for part: Array in parts:
		for i in int(part[0]):
			_caption = part[1] if part[1] != "" else " "
			(part[2] as Callable).call(float(i) / float(part[0]))
			_place()
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			if frame % 2 == 0:
				get_viewport().get_texture().get_image().save_jpg(folder.path_join("frame_%05d.jpg" % saved), 0.95)
				saved += 1
			frame += 1
	print("FACE DEMO saved: ", saved)
	get_tree().quit()


# The head from every side, in each view mode: a grid of turns (yaw) and tilts (pitch), for judging the drawn face away from
# the front.
func _take_angles(folder: String) -> void:
	label.visible = false
	face.blinks = false
	DirAccess.make_dir_recursive_absolute(folder)
	_camera = 0
	var count := 0
	for view in 3:
		face.view_mode = view
		for mood: StringName in [_moods[0], _moods[4]]:
			face.mood = mood
			for pitch: float in [-20.0, 0.0, 20.0]:
				for yaw: float in [-90.0, -45.0, 0.0, 15.0, 30.0, 45.0, 60.0, 75.0, 90.0]:
					head.rotation = Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0)
					_place()
					await get_tree().process_frame
					await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(folder.path_join("%s_%s_p%+03d_y%+03d.png" % [VIEW_NAMES[view], mood, roundi(pitch), roundi(yaw)]))
					count += 1
	print("FACE ANGLES saved: ", count)
	get_tree().quit()


# A turning head for comparing the view modes: run once for each --view, with --fixed-fps 60, then join the frames side by side
# (tools/face/make_demo_clip.py takes several folders).
func _play_sweep(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	label.add_theme_font_size_override(&"font_size", 26)
	_caption = VIEW_NAMES[face.view_mode]
	face.blink_every_ticks = 100
	_camera = 0
	var frames := 600
	var saved := 0
	for frame in frames:
		var t := float(frame) / float(frames)
		head.rotation = Vector3(deg_to_rad(sin(t * TAU * 2.0) * 12.0), deg_to_rad(sin(t * TAU) * 95.0), 0.0)
		face.mood = _moods[4] if t < 0.5 else _moods[0]
		face.talking = t >= 0.5
		_place()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		if frame % 2 == 0:
			get_viewport().get_texture().get_image().save_jpg(folder.path_join("frame_%05d.jpg" % saved), 0.95)
			saved += 1
	print("FACE SWEEP saved: ", saved)
	get_tree().quit()


# Every mood in turn, then talking, from the front and then a three-quarter view, for judging the jaw's and brows' squash and
# stretch. Run with --fixed-fps 60 (and once more with --no-stretch for the comparison).
func _play_stretch_demo(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	label.add_theme_font_size_override(&"font_size", 26)
	face.blinks = false
	_camera = 0
	_camera_back = 0.95
	var hold := 36
	var saved := 0
	for turn: float in [0.0, 40.0]:
		head.rotation = Vector3(0.0, deg_to_rad(turn), 0.0)
		for step in _moods.size() + 3:
			face.talking = step >= _moods.size()
			face.mood = _moods[step % _moods.size()] if not face.talking else _moods[0]
			_caption = ("stretch off" if face.stretch == 0.0 else "squash and stretch") + ": " + ("talking" if face.talking else String(face.mood))
			for frame in hold:
				_place()
				await get_tree().process_frame
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg(folder.path_join("frame_%05d.jpg" % saved), 0.95)
				saved += 1
	print("FACE STRETCH saved: ", saved)
	get_tree().quit()
