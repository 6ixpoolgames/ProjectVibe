extends Node3D

signal finished
signal hit_stop(duration: float)
signal shake(amplitude: float, duration: float)
signal cue(cue_name: String)
signal sustain_started
signal released

const Core := preload("core.gd")
const Runner := preload("runner.gd")

var core := Core.new()

var speed: float:
	get:
		return core.speed
	set(value):
		core.speed = value

var autofree: bool:
	get:
		return core.autofree
	set(value):
		core.autofree = value

var cull: bool:
	get:
		return core.cull
	set(value):
		core.cull = value

var drive_camera: bool:
	get:
		return core.drive_camera
	set(value):
		core.drive_camera = value


func setup(checked_spec: Dictionary, style: Dictionary, shared = null) -> void:
	core.setup(self, checked_spec, style, shared)


func _ready() -> void:
	# The spec's "scale" (a fork field) sizes the whole effect through the root node; a spawn scale the game set multiplies it.
	scale *= float(core.spec.get("scale", 1.0))
	core.build()
	set_process(false) # the effects' update pass (runner.gd) drives it


# Driven by the effects' update pass each frame; called by hand only to drive a disabled player (tests, measures).
func _process(delta: float) -> void:
	core.process(delta)


func _enter_tree() -> void:
	Runner.add(self)


func _exit_tree() -> void:
	Runner.remove(self)
	core._release_camera()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		core.layers.clear()


func play(from: float = 0.0) -> void:
	core.play(from)


func stop() -> void:
	core.stop()


func seek(t: float) -> void:
	core.seek(t)


func is_playing() -> bool:
	return core.playing


func time() -> float:
	return core.time


func duration() -> float:
	return core.duration()


func spec() -> Dictionary:
	return core.spec


func release() -> void:
	core.release()


func set_quality(options: Dictionary) -> void:
	core.set_quality(options)


func set_frame_rate(rate: float, phase := 0.0) -> void:
	core.set_frame_rate(rate, phase)


func set_loops(count: int) -> void:
	core.set_loops(count)


func hold_for(seconds: float) -> void:
	core.hold_for(seconds)


func is_held() -> bool:
	return core.is_held()


func bind_skeleton(skeleton: Node) -> void:
	core.bind_skeleton(skeleton)


func bind_anchor(anchor_name: String, node: Node, offset = null) -> void:
	core.bind_anchor(anchor_name, node, offset)


func unbind() -> void:
	core.unbind()


var points := {}

const _ONE_LAYER := &"_mvfx_one_layer"


func set_point(name: String, at = null, layer_at = _ONE_LAYER) -> void:
	if not (layer_at is StringName and layer_at == _ONE_LAYER):
		if not core.beam_end_known(name, at):
			return
		var key := "%s.%s" % [name, str(at)]
		if layer_at == null:
			points.erase(key)
		else:
			points[key] = layer_at
		if core.built:
			core.apply(core.time)
		return
	core.set_point(name, at)


func bind_point(name: String, node: Node, offset = null) -> void:
	core.bind_point(name, node, offset)
