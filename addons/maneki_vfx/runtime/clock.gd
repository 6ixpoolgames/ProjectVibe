# Written by Claude (claude-opus-5-5), 2026-12-02 (a ProjectBase fork addition; see FORK.md).
# The effects' clock on the GPU: one global shader value, mvfx_clock, in seconds, advanced once a frame by the first effect
# that processes. Layers driven on the GPU work out their own time from it (their start is set once, at play or seek), so they
# cost the CPU nothing per frame. It advances by the processing delta, so it stops while the game is paused and follows the
# time scale, unlike the shader's built-in TIME.
extends RefCounted

const NAME := &"mvfx_clock"
# Wrapped before float precision suffers (an hour of seconds keeps sub-millisecond steps). An effect alive across the wrap
# resyncs on its next frame.
const WRAP := 4096.0

static var value := 0.0
static var _frame := -1
static var _ready := false


## Makes sure the global shader value exists; shaders that read it can't compile before it does.
static func ensure() -> void:
	if _ready:
		return
	_ready = true
	# A project may declare it in its shader globals; otherwise it's added here, once (reading the list back is editor-only).
	if not ProjectSettings.has_setting("shader_globals/" + NAME):
		RenderingServer.global_shader_parameter_add(NAME, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


## Advances the clock by this frame's delta, once a frame however many effects call it.
static func advance(delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _frame:
		return
	_frame = frame
	ensure()
	value = fposmod(value + delta, WRAP)
	RenderingServer.global_shader_parameter_set(NAME, value)
