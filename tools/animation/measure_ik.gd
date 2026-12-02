# Written by Claude (claude-opus-5-5), 2026-12-03. A measure, not part of the framework: what the animation IK costs a character.
#   bash tools/godot_run.sh --headless --path . --script res://tools/animation/measure_ik.gd -- <model.glb> [count]
# Puts [count] characters (300 by default) walking, each with the framework's FootIK and HeadLook, and times the frame with neither,
# the foot IK only, the head look only, and both, switching every 240 frames and skipping the first 30 after each switch. Prints one
# row per part: "MEASURE <part> <frame ms> <µs a character>", the cost over the frame with neither. Run it alone (the run lock's
# default): its numbers are the point.
extends SceneTree

const PHASES := ["none", "foot_ik", "head_look", "both"]
const PHASE_FRAMES := 240
const SKIP_FRAMES := 30

var _feet: Array = []
var _heads: Array = []
var _phase := 0
var _frame := 0
var _last_usec := 0
var _sums := {}
var _counts := {}
var _count := 300
var _skeletons: Array[Skeleton3D] = []
var _models: Array[Node3D] = []


func _initialize() -> void:
	# With no window that can draw (a headless run), Godot's main loop sleeps the low-processor time every frame (6.9 ms by default)
	# whatever the mode, which hides any cost that fits in that time: no sleep, so frames run flat out.
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 0
	var args := OS.get_cmdline_user_args()
	var path := args[0]
	if args.size() > 1:
		_count = int(args[1])
	for n in _count:
		var model: Node3D = load(path).instantiate()
		model.position = Vector3((n % 20) * 1.2, 0, (n / 20) * 1.2)
		root.add_child(model)
		var found := model.find_children("*", "AnimationPlayer", true, false)
		if not found.is_empty():
			var player: AnimationPlayer = found[0]
			var clip := "Walk" if player.has_animation("Walk") else player.get_animation_list()[0]
			player.play(clip)
			player.seek(randf() * player.get_animation(clip).length, true)
		_skeletons.append(model.find_children("*", "Skeleton3D", true, false)[0])
		_models.append(model)


func _apply() -> void:
	var phase: String = PHASES[_phase]
	for n in _count:
		if _feet[n]:
			_feet[n].set_on(phase == "foot_ik" or phase == "both")
		if _heads[n]:
			_heads[n].set_on(phase == "head_look" or phase == "both")


func _process(_delta: float) -> bool:
	if _feet.is_empty():
		# Added on the first frame: the look needs its character in the tree.
		for n in _count:
			_feet.append(FootIK.add_to(_skeletons[n], _models[n]))
			_heads.append(HeadLook.add_to(_skeletons[n], _models[n]))
		_apply()
		return false
	var now := Time.get_ticks_usec()
	var phase: String = PHASES[_phase]
	if _frame >= SKIP_FRAMES and _last_usec > 0:
		_sums[phase] = _sums.get(phase, 0.0) + (now - _last_usec) / 1000.0
		_counts[phase] = _counts.get(phase, 0) + 1
	_last_usec = now
	if _heads.size() > 0 and _heads[0] and _heads[0].is_on():
		var turn := sin(now / 1000000.0) * 0.8 # a look that keeps moving, so the heads keep working
		for head in _heads:
			head.aim(Vector3(sin(turn), 0.1, cos(turn)), 1.0)
	_frame += 1
	if _frame < PHASE_FRAMES:
		return false
	_frame = 0
	_phase += 1
	if _phase >= PHASES.size():
		var base: float = _sums["none"] / _counts["none"]
		print("MEASURE characters %d" % _count)
		for name in PHASES:
			var ms: float = _sums[name] / _counts[name]
			print("MEASURE %s %.3f %.1f" % [name, ms, (ms - base) * 1000.0 / _count])
		return true
	_apply()
	return false
