# Written by Claude (claude-opus-5-5), 2026-12-02. A check tool, not part of the framework: a character on a slope, side on, without
# foot IK (left) and with it (right, the framework's FootIK), posed at a clip's time and saved as a screenshot.
#   bash tools/godot_run.sh --path . --resolution 1000x600 --script res://tools/animation/foot_ik_slope.gd -- <model.glb> <library.glb> <slope degrees> <folder> <clip> <time>
# The slope rises toward the characters' front; with a last argument "across", they face the camera and it rises across them, from
# their right to their left. Clips from the library are "ual/<name>".
extends SceneTree

const ViewLights := preload("res://tools/animation/view_lights.gd")

var _models: Array[Node3D] = []
var _players: Array[AnimationPlayer] = []
var _wait := 6
var _out := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var slope := deg_to_rad(float(args[2]))
	var across := args.size() > 6 and args[6] == "across"
	_out = args[3].path_join("slope_%s%s_%s_%s.png" % [args[2], "_across" if across else "", args[4].replace("/", "_"), args[5]])
	DirAccess.make_dir_recursive_absolute(args[3])
	var holder: Node = load(args[1]).instantiate()
	var library: AnimationLibrary = (holder.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer).get_animation_library("")
	holder.free()
	var rise := func(x: float, _z: float) -> float: return tan(slope) * x
	for n in 2:
		var model: Node3D = load(args[0]).instantiate()
		var x := -0.45 + n * 0.9
		model.position = Vector3(x, rise.call(x, 0.0), 0)
		model.rotation.y = 0.0 if across else PI * 0.5 # across: facing the camera; else side on, her front (+Z) up the slope
		root.add_child(model)
		var found := model.find_children("*", "AnimationPlayer", true, false)
		var player: AnimationPlayer = found[0] if not found.is_empty() else AnimationPlayer.new()
		if found.is_empty():
			model.add_child(player)
		player.add_animation_library("ual", library)
		player.play(args[4])
		player.seek(float(args[5]), true)
		player.pause()
		var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		var feet := FootIK.add_to(skeleton, model)
		if feet:
			feet.ground_height = rise
			feet.set_on(n == 1)
		_models.append(model)
		_players.append(player)
	# Level and orthographic, side on, framing the feet: the slope reads as a line and contact can be judged.
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 0.9
	root.add_child(camera)
	camera.position = Vector3(0.0, 0.2, 3.0)
	var lights := ViewLights.new()
	root.add_child(lights)
	lights.aim(camera)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.21, 0.24)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = ViewLights.AMBIENT
	root.add_child(env)
	var ground := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(6, 0.4, 0.4) # top face at y = 0 once lowered by half its height
	ground.mesh = slab
	ground.rotation.z = slope
	ground.position = Vector3(0.2 * sin(slope), -0.2 * cos(slope), -0.1)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.47, 0.5)
	ground.material_override = material
	root.add_child(ground)


func _process(_delta: float) -> bool:
	_wait -= 1
	if _wait > 0:
		return false
	root.get_viewport().get_texture().get_image().save_png(_out)
	print("FOOTIK saved ", _out)
	return true
