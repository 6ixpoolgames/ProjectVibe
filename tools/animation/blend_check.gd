# Written by Claude (claude-opus-5-5), 2026-12-04. History: assets/scripts/animation/CHANGELOG.md.
## A check tool for the animation graph's blending, not part of the framework. One pawn, drawn by the game's own PawnAnimator with a
## character look, goes through scripted scenarios on a checker floor (so sliding feet show): a speed ramp from idle to past a run and
## back, sudden starts and stops, a run in a circle, a cast (upper body) while walking and running, a roll (whole body) out of a run, a
## guard held while walking. A readout shows the blend as the graph has it: ground speed, playback rate, the locomotion clips' weights,
## and each layer's weight and clip. With --record each scenario is written as <folder>/<scenario>.rgb and .json, which
## tools/animation/frames_to_mp4.py turns into an MP4.
##   bash tools/godot_run.sh --shared --path . --resolution 960x540 --fixed-fps 30 res://tools/animation/blend_check.tscn -- \
##       --look res://assets/scripts/resources/animation/inez_look.tres --record build/blend_check/inez [--only speed_ramp,turns]
## --clip <scene> adds a scenario, "clip": that scene's first clip (retargeted onto the humanoid, as the shared library is) played on
## the pawn and its twin in place of the game's graph, so the springs show on a whole dance; --turns "3-4:160,10.8-11.8:0" turns her while
## it plays (over each span of seconds, to that heading: degrees from facing the camera, counter-clockwise seen from above).
## Without --record it plays each scenario once and quits. Pawns move by teleport each frame (as the animation self-test does): the
## ground speed the animator reads comes from how far the drawn model moves, so no controller or navigation is involved.
extends Node3D

const BODY := "res://assets/scenes/samples/unit_body.tscn"
const ABILITIES := "res://assets/scripts/resources/units/archer_abilities.tres"
const GUARD := "res://assets/scripts/resources/effects/guard_stance.tres"
const FPS := 30
const ViewLights := preload("res://tools/animation/view_lights.gd")

var _look: CharacterLook = null
var _pawn: Pawn = null
var _animator: PawnAnimator = null
var _camera: Camera3D = null
var _lights: Node3D = null
var _readout: Label = null
var _record_folder := ""
var _only := PackedStringArray()
var _distance := 0.0 # metres along the current path
var _angle := 0.0 # radians around the circle
var _guard: Effect = null
## Where the camera follows from: three_quarter (the default: her left side, a little ahead), side, back or front.
var _view := "three_quarter"
## With --twin, a second pawn with its spring bones off moves alongside (on the screen's left), so the springs' part shows.
var _twin_on := false
var _twin: Pawn = null
var _twin_animator: PawnAnimator = null
## With --clip, the clip the "clip" scenario plays, and the turns while it plays: [start s, end s, heading in degrees].
var _clip: Animation = null
var _clip_turns: Array = []
var _graphs := {} # PawnAnimator: its own graph, while the clip plays instead
const VIEWS := {"three_quarter": Vector3(1.1, 1.2, 3.0), "side": Vector3(0.0, 1.1, 2.7), "back": Vector3(-2.7, 1.2, 0.7),
	"front": Vector3(2.7, 1.2, 0.7), "torso_side": Vector3(0.0, 1.1, 1.55), "torso_back": Vector3(-1.55, 1.05, 0.35),
	"torso_front": Vector3(1.55, 1.05, 0.35)}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var look_path := "res://assets/scripts/resources/animation/mannequin_look.tres"
	var i := 0
	while i < args.size():
		match args[i]:
			"--look":
				look_path = args[i + 1]
				i += 1
			"--record":
				_record_folder = args[i + 1]
				i += 1
			"--only":
				_only = args[i + 1].split(",")
				i += 1
			"--camera":
				_view = args[i + 1]
				i += 1
			"--twin":
				_twin_on = true
			"--clip":
				_clip = _first_clip(args[i + 1])
				i += 1
			"--turns":
				for turn in args[i + 1].split(","):
					var span := turn.split(":")[0].split("-")
					_clip_turns.append([float(span[0]), float(span[1]), float(turn.split(":")[1])])
				i += 1
		i += 1
	_look = load(look_path)
	_guard = load(GUARD)
	_build_stage()
	var definition := PawnDefinition.new()
	definition.body = load(BODY)
	definition.ability_sets = [load(ABILITIES)]
	definition.look = _look
	_pawn = _spawn(definition)
	if _twin_on:
		# The twin: the same character with its spring bones off, moving alongside, so what the springs add shows.
		var still_look: CharacterLook = _look.duplicate()
		still_look.spring_bones = false
		var twin_definition := PawnDefinition.new()
		twin_definition.body = definition.body
		twin_definition.ability_sets = definition.ability_sets
		twin_definition.look = still_look
		_twin = _spawn(twin_definition)
	for n in 10:
		await get_tree().process_frame
	_animator = PawnAnimator.of(_pawn)
	if _twin:
		_twin_animator = PawnAnimator.of(_twin)
	if _animator == null or _animator.tree == null:
		push_error("BLENDCHECK the look didn't build: %s" % look_path)
		get_tree().quit(1)
		return
	if not _record_folder.is_empty():
		DirAccess.make_dir_recursive_absolute(_record_folder)
	# Modifiers (springs, foot IK) pose the bones during the skeleton's update and the animated pose comes back after, so the
	# swing is read there.
	_animator.skeleton.skeleton_updated.connect(_measure_swing)
	for scenario: Array in _scenarios():
		if _only.is_empty() or _only.has(scenario[0]):
			await _run(scenario[0], scenario[1], scenario[2])
	print("BLENDCHECK done")
	if OS.has_environment("BLENDCHECK_LAG_LOG"):
		var log := FileAccess.open(OS.get_environment("BLENDCHECK_LAG_LOG"), FileAccess.WRITE)
		log.store_string("\n".join(_lag_log))
		log.close()
	get_tree().quit(0)


func _spawn(definition: PawnDefinition) -> Pawn:
	var pawn: Pawn = definition.spawn_scene().instantiate()
	pawn.definition = definition
	pawn.position = Vector3.ZERO
	# The unit body comes with an AI that walks it about and may attack or parry: only the script moves the pawn here.
	var ai := pawn.get_node_or_null(^"AIManager")
	if ai:
		pawn.remove_child(ai)
		ai.free()
	add_child(pawn)
	return pawn


## Each scenario: [name, seconds, step], where step(t) moves the pawn for time t and starts what it needs once.
func _scenarios() -> Array:
	return [["speed_ramp", 10.0, _speed_ramp], ["start_stop", 8.0, _start_stop], ["turns", 8.0, _turns],
		["cast_moving", 8.0, _cast_moving], ["dash_from_run", 6.0, _dash_from_run], ["guard_walk", 7.0, _guard_walk],
		["springs", 9.0, _springs], ["bounce", 9.0, _bounce]] + ([["clip", _clip.length, _play_clip]] if _clip else [])


## The first clip in a scene file (an imported .glb or .fbx with an AnimationPlayer).
func _first_clip(path: String) -> Animation:
	var holder := (load(path) as PackedScene).instantiate()
	var clip: Animation = null
	for player: AnimationPlayer in holder.find_children("*", "AnimationPlayer", true, false):
		if not player.get_animation_list().is_empty():
			clip = player.get_animation(player.get_animation_list()[0])
			break
	holder.free()
	if clip == null:
		push_error("BLENDCHECK no clip in %s" % path)
	return clip


## The --clip clip on the pawn and the twin, through the game's own graph: for the scenario its root is the clip alone, sought to
## the scenario's time every frame (so both show the same moment), and the pawns turn as --turns asks. A player of the tool's own
## would pose the skeleton a second time each frame (the animator advances its graph even when paused) and whip the springs.
func _play_clip(t: float) -> void:
	if _once(t, 0.0, "clip"):
		for animator: PawnAnimator in [_animator, _twin_animator]:
			if animator == null:
				continue
			var library := animator.tree.get_animation_library(&"")
			if not library.has_animation(&"check_clip"):
				library.add_animation(&"check_clip", _clip)
			_graphs[animator] = animator.tree.tree_root
			var graph := AnimationNodeBlendTree.new()
			var clip_node := AnimationNodeAnimation.new()
			clip_node.animation = &"check_clip"
			graph.add_node(&"clip", clip_node)
			graph.add_node(&"seek", AnimationNodeTimeSeek.new())
			graph.connect_node(&"seek", 0, &"clip")
			graph.connect_node(&"output", 0, &"seek")
			animator.tree.tree_root = graph
			if animator.springs:
				# The jump from the standing pose to the clip's first one, in one frame, flips the soft jiggle over (a bust pressed
				# into the chest), and in a dance it doesn't come back: the springs start again from the clip's first pose, once
				# the graph has put it on the skeleton and before they run.
				animator.tree.mixer_applied.connect(animator.springs.reset, CONNECT_ONE_SHOT)
	for animator: PawnAnimator in _graphs:
		animator.tree.set(&"parameters/seek/seek_request", minf(t, _clip.length))
	_place(Vector3.ZERO, _heading_at(t))


## Which way the pawns face at time t of the clip: toward the camera, turned by --turns (smoothly over each turn's span).
func _heading_at(t: float) -> Vector3:
	var degrees := 0.0
	for turn: Array in _clip_turns:
		if t >= turn[1]:
			degrees = turn[2]
		elif t > turn[0]:
			degrees = lerpf(degrees, turn[2], smoothstep(turn[0], turn[1], t))
			break
		else:
			break
	var offset: Vector3 = VIEWS.get(_view, VIEWS["three_quarter"])
	return Vector3(offset.x, 0.0, offset.z).normalized().rotated(Vector3.UP, deg_to_rad(degrees))


## The springs alone: the animation frozen (the pose held as it is) and the whole body bouncing on the spot. Still, a smooth bounce
## (2 a second, 6 cm), sharp hops (2 a second, 8 cm high, hard landings), then still again to watch it settle.
func _bounce(t: float) -> void:
	for animator: PawnAnimator in [_animator, _twin_animator]:
		if animator and animator.tree.active:
			animator.tree.active = false
	var y := 0.0
	if t >= 1.0 and t < 4.0:
		y = 0.06 * (1.0 - cos(TAU * 2.0 * (t - 1.0))) * 0.5
	elif t >= 4.0 and t < 6.5:
		y = 0.08 * absf(sin(PI * 2.0 * (t - 4.0)))
	_place(Vector3(0, y, 0), Vector3(1, 0, 0))


## For spring bones (jiggle, hair): a run and a walk, each stopped dead, then two quick turns on the spot.
func _springs(t: float) -> void:
	var speed := 0.0
	if t >= 0.4 and t < 2.4:
		speed = _look.run_speed
	elif t >= 3.6 and t < 5.2:
		speed = _look.walk_speed
	_line(speed)
	var turn := 0.0 # radians from facing ahead
	if t >= 6.4:
		turn = PI * smoothstep(6.4, 6.65, t) - PI * smoothstep(7.6, 7.85, t)
	_face(Vector3(cos(turn), 0, -sin(turn)))


## Idle, up to 1.4 times the run speed over 5 s, hold, back down over 2.5 s, idle.
func _speed_ramp(t: float) -> void:
	var top := _look.run_speed * 1.4
	var speed := 0.0
	if t >= 1.0 and t < 6.0:
		speed = top * (t - 1.0) / 5.0
	elif t >= 6.0 and t < 7.0:
		speed = top
	elif t >= 7.0 and t < 9.5:
		speed = top * (1.0 - (t - 7.0) / 2.5)
	_line(speed)


## Sudden changes: stand, walk, stop, run, stop, run straight into a walk, stop.
func _start_stop(t: float) -> void:
	var speed := 0.0
	if t >= 0.6 and t < 2.2:
		speed = _look.walk_speed
	elif (t >= 3.2 and t < 4.8) or (t >= 5.8 and t < 6.8):
		speed = _look.run_speed
	elif t >= 6.8 and t < 7.6:
		speed = _look.walk_speed
	_line(speed)


## A run around a 2.5 m circle, then a walk around it the other way.
func _turns(t: float) -> void:
	if t < 4.0:
		_circle(_look.run_speed, 2.5, 1.0)
	else:
		_circle(_look.walk_speed, 2.5, -1.0)


## Casts on the upper body: one while walking, one while running, one standing.
func _cast_moving(t: float) -> void:
	_line(_look.walk_speed if t < 3.5 else (_look.run_speed if t < 6.0 else 0.0))
	if _once(t, 1.0, "cast_1") or _once(t, 4.2, "cast_2") or _once(t, 6.6, "cast_3"):
		_start(&"CastMissile")


## A roll on the whole body out of a run, back into the run.
func _dash_from_run(t: float) -> void:
	_line(0.0 if t < 0.5 else _look.run_speed)
	if _once(t, 2.0, "dash"):
		_start(&"Dash")


## A guard held on the upper body while walking, then a run with it, then dropped.
func _guard_walk(t: float) -> void:
	_line(_look.walk_speed if t < 3.5 else _look.run_speed)
	if _once(t, 1.0, "guard_on"):
		_pawn.status_manager.apply_effect(_guard)
	if _once(t, 5.5, "guard_off"):
		_pawn.status_manager.remove_effect(_guard)


var _done := {}


## True the first time t reaches at, for this key, in the current scenario.
func _once(t: float, at: float, key: String) -> bool:
	if t >= at and not _done.has(key):
		_done[key] = true
		return true
	return false


## Starts the pawn's ability that names this clip; prints when it can't.
func _start(clip: StringName) -> void:
	for ability in _pawn.ability_manager.get_abilities():
		if ability.settings.animation and ability.settings.animation.clip == clip:
			# A check tool's convenience: casts come closer together than the bolt's cooldown allows.
			ability.ready_at = mini(ability.ready_at, TickDriver.tick)
			ability.refill_charges()
			if not _pawn.ability_manager.start_ability(ability):
				print("BLENDCHECK %s didn't start (cooldown or lockout)" % clip)
			return
	print("BLENDCHECK no ability plays %s" % clip)


func _line(speed: float) -> void:
	_distance += speed / FPS
	_place(Vector3(_distance, 0, 0), Vector3(1, 0, 0))


func _circle(speed: float, radius: float, way: float) -> void:
	_angle += way * speed / radius / FPS
	var at := Vector3(sin(_angle), 0, cos(_angle)) * radius
	_place(at, Vector3(cos(_angle), 0, -sin(_angle)) * way)


## Puts the pawn (and the twin, beside it) at a point, facing a way.
func _place(at: Vector3, facing: Vector3) -> void:
	_pawn.teleport(at)
	if _twin:
		_twin.teleport(at + _twin_offset())
	_face(facing)


func _face(facing: Vector3) -> void:
	_pawn.facing = facing
	if _twin:
		_twin.facing = facing


## Where the twin stands from the pawn: to its left on the screen, whichever way the camera looks.
func _twin_offset() -> Vector3:
	return Vector3(0, 0, -0.75) if _view in ["back", "front", "torso_back", "torso_front"] else Vector3(-0.75, 0, 0)


func _run(scenario: String, seconds: float, step: Callable) -> void:
	# Start each scenario from a standing pawn at the origin with nothing playing.
	_distance = 0.0
	_angle = 0.0
	_done.clear()
	_face(Vector3(1, 0, 0)) # ahead, along the line every scenario starts on
	for animator: PawnAnimator in _graphs:
		animator.tree.tree_root = _graphs[animator] # the clip scenario put its own in
	_graphs.clear()
	for animator: PawnAnimator in [_animator, _twin_animator]:
		if animator:
			animator.tree.active = true # a frozen scenario (bounce) left it off
	if _pawn.status_manager.has_effect(_guard):
		_pawn.status_manager.remove_effect(_guard)
	_place(Vector3.ZERO, Vector3(1, 0, 0))
	for n in int(1.5 * FPS):
		await get_tree().physics_frame
		await get_tree().process_frame
	_lag.clear()
	_swing.clear() # the settling above (a snap back to the start) isn't part of the scenario
	var frames := int(seconds * FPS)
	var file: FileAccess = null
	var size := Vector2i.ZERO
	for frame in frames:
		var t := float(frame) / FPS
		await get_tree().physics_frame
		await get_tree().process_frame
		# Moved here, after the physics step and before the nodes' _process (the animation pass), so the animator reads exactly
		# the scripted move.
		step.call(t)
		_follow()
		_readout.text = _describe(scenario, t)
		await RenderingServer.frame_post_draw
		if not _record_folder.is_empty():
			var image := get_viewport().get_texture().get_image()
			image.convert(Image.FORMAT_RGB8)
			if file == null:
				size = image.get_size()
				file = FileAccess.open(_record_folder.path_join(scenario + ".rgb"), FileAccess.WRITE)
			file.store_buffer(image.get_data())
	if file:
		file.close()
		var meta := {"name": scenario, "width": size.x, "height": size.y, "fps": FPS, "frames": frames}
		var json := FileAccess.open(_record_folder.path_join(scenario + ".json"), FileAccess.WRITE)
		json.store_string(JSON.stringify(meta))
		json.close()
	var swings := PackedStringArray()
	for bone: String in _swing:
		swings.append("%s %.1f° (at the end %.1f°)" % [bone, _swing[bone], _swing_now.get(bone, 0.0)])
	for key: String in _lag:
		swings.append("%s lag %.1f cm" % [key, _lag[key]])
	print("BLENDCHECK %s: %d frames%s" % [scenario, frames, ("   spring swing, most: " + ", ".join(swings)) if swings.size() else ""])


## Spring bones to watch, and how far each has swung at most this scenario (degrees): the angle between where the physics put it
## and where it would be on its parent without them (these bones aren't animated, so that's their rest on the parent).
const SWING_BONES := ["J_Sec_L_Bust1", "J_Sec_L_Bust2", "J_Sec_L_Butt1", "J_Sec_HairBack3", "J_Sec_HairFrontLeft2"]
var _swing := {}
var _swing_now := {} # this frame's, for the readout at the end (standing still)


## With a twin: how far (cm) the springs carry a point away from where the twin (springs off) has it, at most this scenario: the
## middle of the bust chain (Bust2's joint) and the backside bone's tip. This is what shows on the body.
const LAG_POINTS := [["bust", "J_Sec_L_Bust2", 0.0], ["butt", "J_Sec_L_Butt1", 0.1], ["butt_leg", "J_Sec_L_ButtLeg1", 0.1]]
var _lag := {}
var _lag_log := PackedStringArray() # frame, point, cm: with BLENDCHECK_LAG_LOG set, written to its path at the end


func _measure_lag() -> void:
	if _twin_animator == null or _twin_animator.skeleton == null:
		return
	for point: Array in LAG_POINTS:
		var a: Variant = _point(_animator.skeleton, point[1], point[2])
		var b: Variant = _point(_twin_animator.skeleton, point[1], point[2])
		if a == null or b == null:
			continue
		var cm: float = ((a as Vector3) - (b as Vector3)).length() * 100.0
		_lag[point[0]] = maxf(_lag.get(point[0], 0.0), cm)
		if OS.has_environment("BLENDCHECK_LAG_LOG"):
			_lag_log.append("%d,%s,%.2f" % [Engine.get_process_frames(), point[0], cm])


# A point on a bone, in the space of the body bone its chain hangs from (UpperChest, Hips): its joint moved along its +Y by
# along metres. So two pawns posed alike give the same point wherever they stand, and the difference is the springs' doing.
# Null when the skeleton hasn't the bone.
func _point(skeleton: Skeleton3D, bone: String, along: float) -> Variant:
	var i := skeleton.find_bone(bone)
	if i < 0:
		return null
	var body := i
	while body >= 0 and skeleton.get_bone_name(body).begins_with("J_Sec"):
		body = skeleton.get_bone_parent(body)
	var pose := skeleton.get_bone_global_pose(i)
	var point := pose.origin + pose.basis.y.normalized() * along
	return skeleton.get_bone_global_pose(body).affine_inverse() * point


func _measure_swing() -> void:
	var skeleton := _animator.skeleton
	_measure_lag()
	for bone: String in SWING_BONES:
		var i := skeleton.find_bone(bone)
		if i < 0:
			continue
		var parent := skeleton.get_bone_parent(i)
		var still := skeleton.get_bone_global_pose(parent).basis * skeleton.get_bone_rest(i).basis
		var now := skeleton.get_bone_global_pose(i).basis
		var angle := rad_to_deg(now.get_rotation_quaternion().angle_to(still.get_rotation_quaternion()))
		_swing[bone] = maxf(_swing.get(bone, 0.0), angle)
		_swing_now[bone] = angle


func _follow() -> void:
	var at := _pawn.global_position
	var offset: Vector3 = VIEWS.get(_view, VIEWS["three_quarter"])
	if _twin:
		at += _twin_offset() * 0.5 # between the two, a little further back
		offset *= 1.15
	at.y = 0.0 # a bounce moves the pawns, not the camera
	_camera.global_position = at + offset
	_camera.look_at(at + Vector3(0, 1.05 if _view.begins_with("torso") else 0.95, 0))
	_lights.aim(_camera)


## The readout: what the graph is blending this frame.
func _describe(scenario: String, t: float) -> String:
	var tree := _animator.tree
	if not _graphs.is_empty():
		var twin_line := "\nleft: springs off   right: springs on" if _twin else ""
		return "%s   %.2f s%s\nthe clip alone (the game's graph set aside)" % [scenario, t, twin_line]
	var speed: float = tree.get(&"parameters/locomotion/blend_position")
	var lines := PackedStringArray()
	lines.append("%s   %.2f s" % [scenario, t])
	if _twin:
		lines.append("left: springs off   right: springs on")
	lines.append("ground speed %.2f m/s   playback x%.2f" % [_animator.ground_speed, float(tree.get(&"parameters/locomotion_speed/scale"))])
	lines.append("locomotion  " + _locomotion_weights(speed))
	for layer: Array in [["full", "full_blend", "full_clip"], ["upper", "upper_blend", "upper_clip"],
			["held", "held_blend", "held_clip"], ["held upper", "held_upper_blend", "held_upper_clip"]]:
		var weight: float = tree.get(StringName("parameters/%s/blend_amount" % layer[1]))
		var clip: String = str(tree.get(StringName("parameters/%s/current_state" % layer[2])))
		lines.append("%-11s %3d%%  %s" % [layer[0], roundi(weight * 100.0), clip if weight > 0.001 else "-"])
	return "\n".join(lines)


func _locomotion_weights(speed: float) -> String:
	var points := [[String(_look.idle_clip), 0.0], [String(_look.walk_clip), _look.walk_speed], [String(_look.run_clip), _look.run_speed]]
	if speed <= 0.0:
		return "%s 100%%" % points[0][0]
	for k in points.size() - 1:
		var a: Array = points[k]
		var b: Array = points[k + 1]
		if speed <= b[1]:
			var w: float = (speed - float(a[1])) / (float(b[1]) - float(a[1]))
			return "%s %d%%  %s %d%%" % [a[0], roundi((1.0 - w) * 100.0), b[0], roundi(w * 100.0)]
	return "%s 100%% (past its speed: played faster)" % points[-1][0]


func _build_stage() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	# A checker floor, half-metre squares: feet that slide show against it.
	var checker := Image.create(2, 2, false, Image.FORMAT_RGB8)
	checker.set_pixel(0, 0, Color(0.42, 0.44, 0.48))
	checker.set_pixel(1, 1, Color(0.42, 0.44, 0.48))
	checker.set_pixel(1, 0, Color(0.56, 0.58, 0.62))
	checker.set_pixel(0, 1, Color(0.56, 0.58, 0.62))
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(checker)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.uv1_scale = Vector3(200, 200, 1)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(200, 200)
	plane.mesh = mesh
	plane.material_override = material
	add_child(plane)
	_lights = ViewLights.new()
	add_child(_lights)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.17, 0.18, 0.21)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = ViewLights.AMBIENT
	add_child(environment)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	add_child(_camera)
	_camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 10)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.07, 0.78)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override(&"panel", style)
	layer.add_child(panel)
	_readout = Label.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Consolas", "Courier New", "monospace"])
	_readout.add_theme_font_override(&"font", font)
	_readout.add_theme_font_size_override(&"font_size", 15)
	panel.add_child(_readout)
