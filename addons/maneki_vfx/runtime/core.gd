extends RefCounted

const Spec := preload("spec.gd")
const Clock := preload("clock.gd")
const Style := preload("style.gd")
const Values := preload("values.gd")
const Layers := preload("layers.gd")
const Burst := preload("burst.gd")
const ScreenFlash := preload("screen_flash.gd")
const Motion := preload("motion.gd")
const Passes := preload("passes.gd")
const Sustain := preload("sustain.gd")
const Settings := preload("settings.gd")
const Runner := preload("runner.gd")

var host: Node
var spec: Dictionary = {}
var style: Dictionary = {}
var palette: Dictionary = {}
var space := "3d"
var hdr_2d := false
var looping := false
var layers: Array = []
var built := false
var anchors: Motion.Anchors = null
var sustained := false
var passes := Sustain.HELD
var sustain_plan: Dictionary = {}

var time := 0.0
var playing := false
var speed := 1.0
var drive_camera := false
var autofree := false
var shake_offset := Vector2.ZERO

var shared = null

var _events: Array = []
var _driven_camera: Node = null
var _fresh := true
var _point_sources: Dictionary = {}
var cull := true
var cull_radius := -1.0
var _skip_world := false
var _drawn := false
var _stale := false
## Frames a second the effect animates at, held between (the hand-drawn "on twos" look, and a redraw only on each step);
## 0 redraws every frame. The effect's own "frame_rate", when above 0, wins over the one the game sets.
var frame_rate := 0.0
var _frame_phase := 0.0 # where its steps fall, 0..1 of a step, so effects step on different frames
var _held_at := -1.0 # the stepped time last drawn
var _points_moved := false # a point was set since the last draw
## The quality it's built with (a ProjectBase fork change; the "quality" option, VfxQuality.runtime_options): {} builds every
## layer. Keys: level (0 low .. 3 ultra), lights, drop_roles, distortion, glow_scale.
var quality: Dictionary = {}
const QUALITY_LEVELS := ["low", "medium", "high", "ultra"]
## Whether layers may be driven on the GPU at all. Off draws everything on the CPU, as before route B: for comparing the two
## (the environment variable MVFX_GPU=0 turns it off for a run).
static var gpu_enabled := OS.get_environment("MVFX_GPU") != "0"
var _gpu_origin := 0.0 # the GPU-driven layers' clock values, as last set (gpu_sync)
var _gpu_base := 0.0
var _gpu_rate := 0.0
var _gpu_layers := -1 # how many layers are GPU-driven, once built (-1: not counted yet)
var _late_queued := false
# While it redraws (apply), every point in the host's space is worked out once, and the host's inverse transform once: the
# off-screen check, beams and following layers each ask for the same points, and each answer was an inverse and a lookup.
var _drawing := false
var _inverse = null # the host's inverse global transform (Transform3D or Transform2D) for this redraw, or null
var _local_points := {} # point name -> where it is in the host's space, this redraw
var _point_gain := 1.0
var _end := 1.0
var _length := 1.0


func setup(owner: Node, checked_spec: Dictionary, style_profile: Dictionary, shared_parts = null) -> void:
	host = owner
	spec = checked_spec
	style = style_profile
	shared = shared_parts
	space = spec.get("space", "3d")
	looping = spec.get("loop", false)
	if float(spec.get("frame_rate", 0.0)) > 0.0:
		frame_rate = float(spec["frame_rate"])
	palette = Style.palette(spec, style)
	spec = Style.apply_kit(spec, style)
	if anchors != null:
		anchors.unbind()
	anchors = Motion.Anchors.new()
	anchors.setup(spec, host, anchor_clock_now)
	anchors.on_recorded = _redraw
	if built:
		clear()
	_end = Spec.effect_end(spec)
	_length = Spec.play_duration(spec)
	sustain_plan = Sustain.plan(spec, _end)
	sustained = not sustain_plan.is_empty()
	passes = Sustain.HELD
	_events = []
	for e in spec.get("events", []):
		var holds := 0.0
		for other in spec.get("events", []):
			if other["type"] == "hit_stop" and float(other["at"]) < float(e["at"]):
				holds += float(other.get("duration", 0.0))
		_events.append({"event": e, "play_at": float(e["at"]) + holds})
	_fresh = true
	if host.is_inside_tree():
		build()


func made(key: String, maker: Callable):
	if shared == null:
		return maker.call()
	if not shared.has(key):
		shared[key] = maker.call()
	return shared[key]


func duration() -> float:
	if sustained:
		return Sustain.play_length(sustain_plan, passes)
	return _length


func release() -> void:
	if not sustained:
		if looping:
			push_warning("maneki-vfx: release(): this effect loops with no outro (\"loop\": true), so there is nothing to release into. Give it a sustain window, or queue_free() it")
		return
	if time >= Sustain.outro_at(sustain_plan, passes):
		return
	var k := Sustain.pass_at(sustain_plan, time) + 1
	passes = k if passes <= 0 else mini(passes, k)
	_gpu_sync()
	_redraw()


func set_loops(count: int) -> void:
	if not _sustain_call("set_loops"):
		return
	_plan_passes(count if count > 0 else Sustain.HELD)


func hold_for(seconds: float) -> void:
	if not _sustain_call("hold_for"):
		return
	_plan_passes(Sustain.pass_at(sustain_plan, maxf(seconds, 0.0)) + 1)


func _plan_passes(k: int) -> void:
	if passes > 0 and time >= Sustain.outro_at(sustain_plan, passes):
		return
	if k > 0:
		k = maxi(k, Sustain.pass_at(sustain_plan, time) + 1)
	passes = k
	_gpu_sync()
	_redraw()


func is_held() -> bool:
	return sustained and passes <= 0


func sustain_extra() -> float:
	return 1.0e9 if passes <= 0 else float(passes - 1) * float(sustain_plan["length"])


func _sustain_call(caller: String) -> bool:
	if sustained:
		return true
	push_warning("maneki-vfx: %s(): this effect has no sustain window, so it has no loop to count" % caller)
	return false


func build() -> void:
	if built or spec.is_empty() or host == null:
		return
	built = true
	var vp := host.get_viewport()
	hdr_2d = vp != null and vp.use_hdr_2d
	var keep_dropped := Style.drops_everything(spec, style)
	var spec_layers: Array = spec.get("layers", [])
	for index in spec_layers.size():
		var raw_def: Dictionary = spec_layers[index]
		if not raw_def.get("enabled", true):
			continue
		var def: Dictionary = Style.resolve_layer(raw_def, spec, style, palette, keep_dropped)
		if def.is_empty() or _quality_drops(def):
			continue
		def = _quality_scaled(def)
		var layer: Layers.Base
		match def["type"]:
			"mesh_shell":
				layer = Layers.MeshShell.new()
			"sprite":
				layer = Layers.Sprite.new()
			"distortion":
				layer = Layers.Distortion.new()
			"trail":
				layer = Layers.Trail.new()
			"burst":
				layer = Burst.new()
			"screen_flash":
				layer = ScreenFlash.new()
			"beam":
				layer = preload("beam.gd").new()
			"light":
				layer = preload("light.gd").new()
			"screen":
				layer = preload("screen_layer.gd").new()
			"decal":
				layer = preload("decal.gd").new()
			_:
				continue
		var base_style := style
		style = def.get("_style", style)
		layer.order = index
		if sustained and layer is Burst:
			layer.sustain_mode = _burst_mode(def, spec_layers)
		layer.setup(def, self)
		layer.build(host)
		_role_passes(layer, def, base_style)
		style = base_style
		layers.append(layer)
	cull_radius = reach()
	_drawn = false
	apply(time)


## Sets the quality it's built with (see [member quality]); it takes effect when it's built.
func set_quality(options: Dictionary) -> void:
	quality = options


# Whether the quality leaves this layer out: lights off, distortion off, its role dropped, or below its own "drop_below".
# "keep": "always" builds it whatever the quality; role "core" is never dropped by role.
func _quality_drops(def: Dictionary) -> bool:
	if quality.is_empty() or str(def.get("keep", "")) == "always":
		return false
	var kind := str(def.get("type", ""))
	if kind == "light" and not quality.get("lights", true):
		return true
	if kind == "distortion" and not quality.get("distortion", true):
		return true
	var role := str(def.get("role", Style.infer_role(def, spec)))
	if role != "core" and role in quality.get("drop_roles", []):
		return true
	if def.has("drop_below"):
		var below := QUALITY_LEVELS.find(str(def["drop_below"]))
		if below >= 0 and int(quality.get("level", 3)) < below:
			return true
	return false


# A glow sprite's scale multiplied by the quality's glow_scale (on a copy of its settings). Only sprites (halos, flares): a glow
# shell or decal can show what an effect covers (a shield's bubble), so its size stays.
func _quality_scaled(def: Dictionary) -> Dictionary:
	var g := float(quality.get("glow_scale", 1.0))
	if is_equal_approx(g, 1.0) or str(def.get("type", "")) != "sprite" or str(def.get("role", Style.infer_role(def, spec))) != "glow":
		return def
	var scaled := def.duplicate()
	scaled["scale"] = _times(def.get("scale", 1.0), g)
	return scaled


static func _times(v, f: float):
	if Values.is_curve(v):
		var out: Dictionary = v.duplicate(true)
		for k in out["curve"]:
			k[1] = _times(k[1], f)
		return out
	if v is Array:
		return v.map(func(x): return float(x) * f)
	return float(v) * f


func _burst_mode(def: Dictionary, spec_layers: Array) -> String:
	var parent_mode := ""
	var has_children := false
	for other in spec_layers:
		if other.get("parent", "") == def["id"] and other.get("enabled", true):
			has_children = true
	if def.get("parent", "") != "":
		for layer in layers:
			if layer.def.get("id", "") == def["parent"] and layer is Burst:
				parent_mode = layer.sustain_mode
	return Sustain.burst_mode(def, sustain_plan, parent_mode, has_children)


func clear() -> void:
	_gpu_layers = -1
	for layer in layers:
		if layer.node != null and is_instance_valid(layer.node):
			if layer.node.get_parent() != null:
				layer.node.get_parent().remove_child(layer.node)
			layer.node.queue_free()
	layers.clear()
	built = false
	_release_camera()


func play(from: float = 0.0) -> void:
	time = max(from, 0.0)
	playing = true
	_fresh = true
	_held_at = _stepped(time)
	_gpu_sync()
	if built:
		apply(_held_at)


func stop() -> void:
	playing = false
	_gpu_sync()


func seek(t: float) -> void:
	time = max(t, 0.0)
	_held_at = _stepped(time)
	_gpu_sync()
	if built:
		apply(_held_at)


## Sets the effect's animation rate (see [member frame_rate]) and where its steps fall (phase, 0..1 of a step).
func set_frame_rate(rate: float, phase := 0.0) -> void:
	if float(spec.get("frame_rate", 0.0)) <= 0.0: # the effect's own rate wins (the loader fills in 0 where it has none)
		frame_rate = maxf(rate, 0.0)
	_frame_phase = fposmod(phase, 1.0)
	_gpu_sync()


## Whether layers may be driven on the GPU: the effect's time is plain (no sustain, hit stop or style time warp).
func gpu_allowed() -> bool:
	if not gpu_enabled or float(style.get("exaggeration", 1.0)) != 1.0 or float(style.get("frame_step", 0.0)) > 0.0:
		return false
	for e in spec.get("events", []):
		if e.get("type", "") == "hit_stop":
			return false
	return true


## A held effect's window for GPU-driven layers ({} when it isn't held): its start, end and length (Sustain.plan).
func gpu_sustain() -> Dictionary:
	if not sustained:
		return {}
	return {"start": float(sustain_plan["start"]), "end": float(sustain_plan["end"]), "length": float(sustain_plan["length"])}


# Tells the GPU-driven layers the clock reading the effect's time counts from, so their shaders keep its time themselves.
func _gpu_sync() -> void:
	Clock.ensure()
	_gpu_origin = Clock.value
	_gpu_base = time
	_gpu_rate = speed if playing else 0.0
	for layer in layers:
		if layer.gpu and layer.gpu_placed:
			layer.gpu_sync(_gpu_origin, _gpu_base, _gpu_rate, frame_rate, _frame_phase)


# The time drawn for a clock time: itself, or with a frame rate, the start of its step.
func _stepped(t: float) -> float:
	if frame_rate <= 0.0:
		return t
	return maxf((floorf(t * frame_rate + _frame_phase) - _frame_phase) / frame_rate, 0.0)


func process(delta: float) -> void:
	Clock.advance(delta)
	if not built:
		return
	if _gpu_layers < 0:
		_gpu_layers = 0
		for layer in layers:
			if layer.gpu:
				_gpu_layers += 1
	if not playing:
		if _stale and not _culled():
			apply(time)
		return
	var prev := time
	time += delta * speed
	var total := duration()
	_fire(prev, time)
	if anchors.has_node_sources():
		anchors.record_nodes(anchor_clock_now())
	if time >= total and not looping:
		time = total
		apply(time)
		_held_at = time
		playing = false
		_gpu_sync()
		_release_camera()
		host.emit_signal("finished")
		if autofree:
			host.queue_free()
		return
	# The GPU-driven layers keep their own time from the clock; if it and the effect's time have parted (the speed changed,
	# the clock wrapped, a frame was missed), they're told again. Checked once both have moved on this frame.
	if _gpu_layers > 0 and absf(_gpu_base + (Clock.value - _gpu_origin) * _gpu_rate - time) > 0.002:
		_gpu_sync()
	var drawn := _stepped(time)
	# Held: this frame shows the last step. Points that moved or follow a node (a hand) still redraw, at the held time, so the
	# effect keeps up with what it's on while its animation steps.
	if frame_rate > 0.0 and drawn == _held_at and not _stale and not _points_moved and not _follows_nodes():
		return
	_held_at = drawn
	_points_moved = false
	apply(drawn)


func _follows_nodes() -> bool:
	for source in _point_sources.values():
		if source.has("node"):
			return true
	return anchors.has_node_sources()

func _fire(prev: float, now: float) -> void:
	var total := duration()
	var first := _fresh
	_fresh = false
	if sustained:
		_fire_sustained(prev, now, first)
		return
	for entry in _events:
		var at: float = entry.play_at
		var times := 0
		if looping and total > 0.0:
			times = int(floor((now - at) / total)) - int(floor((prev - at) / total))
			if first and is_equal_approx(fposmod(prev - at, total), 0.0):
				times += 1
		elif (prev < at and at <= now) or (first and is_equal_approx(prev, at)):
			times = 1
		if times <= 0:
			continue
		var e: Dictionary = entry.event
		match e["type"]:
			"hit_stop":
				host.emit_signal("hit_stop", float(e.get("duration", 0.0)))
			"shake":
				host.emit_signal("shake", float(e.get("amplitude", 0.0)) * float(style.get("shake_scale", 1.0)) * Settings.shake_scale, float(e.get("duration", 0.0)))
			"cue":
				host.emit_signal("cue", str(e.get("name", "")))


func _fire_sustained(prev: float, now: float, first: bool) -> void:
	var entered := {"base": float(sustain_plan["enter"]), "every": 0.0, "count": 1}
	if Sustain.fired(entered, prev, now, first) > 0:
		host.emit_signal("sustain_started")
	for entry in _events:
		var e: Dictionary = entry.event
		if Sustain.fired(Sustain.occurrences(sustain_plan, passes, float(e["at"])), prev, now, first) <= 0:
			continue
		match e["type"]:
			"hit_stop":
				host.emit_signal("hit_stop", float(e.get("duration", 0.0)))
			"shake":
				host.emit_signal("shake", float(e.get("amplitude", 0.0)) * float(style.get("shake_scale", 1.0)) * Settings.shake_scale, float(e.get("duration", 0.0)))
			"cue":
				host.emit_signal("cue", str(e.get("name", "")))
	if passes > 0:
		var out := {"base": Sustain.outro_at(sustain_plan, passes), "every": 0.0, "count": 1}
		if Sustain.fired(out, prev, now, first) > 0:
			host.emit_signal("released")


func apply(t: float) -> void:
	if _drawing:
		_apply(t)
		return
	_drawing = true
	_inverse = _host_inverse()
	_local_points.clear()
	_apply(t)
	_drawing = false
	_inverse = null


func _apply(t: float) -> void:
	_skip_world = _drawn and _culled()
	_drawn = true
	_stale = _skip_world
	if _skip_world and not _late_queued and host != null and host.is_inside_tree():
		_late_queued = true
		_late_check.call_deferred()
	if sustained:
		_apply_sustained(t)
		return
	var total := _end
	var wrapped := t
	if looping and duration() > 0.0:
		wrapped = fposmod(t, duration())
	var t_smooth := Spec.effect_time(spec, wrapped)
	var t_eff := Style.step_time(t_smooth, style)
	var abs_eff := Style.step_time(t, style) if looping else t_eff
	anchors.begin(abs_eff, t if looping else t_smooth)
	for layer in layers:
		if layer.gpu:
			# Driven on the GPU: placed once, then its shader keeps its time, curves and visibility itself.
			if not layer.gpu_placed:
				layer.gpu_placed = true
				layer.set_alive(true)
				layer.apply(0.0, 0.0, 0.0)
				layer.gpu_sync(_gpu_origin, _gpu_base, _gpu_rate, frame_rate, _frame_phase)
			elif layer.has_method("gpu_refresh"):
				layer.gpu_refresh()
			continue
		if _skip_world and not layer.covers_screen():
			continue
		# Its timing was read from its definition once (Base.setup); only what changes each frame is worked out here.
		var start: float = layer.start
		var life: float = layer.life
		var tail: float = layer.tail_once()
		if layer.kind < 0:
			layer.kind = 1 if layer is ScreenFlash else (2 if layer is Burst else 0)
		var since := t_smooth - start
		var alive: bool = since >= 0.0 and since <= life + tail and t_smooth <= total + tail
		var styled: bool = layer.own_style != null
		var own: Dictionary = layer.own_style if styled else style
		var t_layer: float = Style.step_time(t_smooth, own) if styled else t_eff
		var abs_layer: float = ((Style.step_time(t, own) if looping else t_layer) if styled else abs_eff)
		var local: float = since if layer.kind == 1 else clampf(t_layer - start, 0.0, life + tail)
		if looping and layer.kind == 2 and layer.continuous:
			alive = true
		if alive and layer.covers_screen() and not _shown():
			alive = false
		layer.set_alive(alive)
		if not alive:
			continue
		var u := 1.0 if life <= 0.0 else clampf(local / life, 0.0, 1.0)
		if layer.kind == 2 and life <= 0.0:
			u = clampf(local / maxf(tail, 0.0001), 0.0, 1.0)
		var base_style := style
		style = own
		layer.apply(Style.warp(u, own), local, abs_layer - start)
		style = base_style
	_shake(wrapped)


func _apply_sustained(t: float) -> void:
	var total := _end
	var c := Sustain.clocks(sustain_plan, passes, t)
	var tau: float = c[0]
	var unrolled: float = c[1]
	var t_eff := Style.step_time(tau, style)
	var u_eff := Style.step_time(unrolled, style)
	var window_end: float = sustain_plan["end"]
	var window: float = sustain_plan["length"]
	anchors.begin(u_eff, unrolled)
	for layer in layers:
		if layer.gpu:
			# Driven on the GPU: placed once, then its shader keeps its held clock itself (see apply).
			if not layer.gpu_placed:
				layer.gpu_placed = true
				layer.set_alive(true)
				layer.apply(0.0, 0.0, 0.0)
				layer.gpu_sync(_gpu_origin, _gpu_base, _gpu_rate, frame_rate, _frame_phase)
			elif layer.has_method("gpu_refresh"):
				layer.gpu_refresh()
			continue
		if _skip_world and not layer.covers_screen():
			continue
		var def: Dictionary = layer.def
		var start := float(def.get("start", 0.0))
		var life := float(def.get("life", 0.0))
		var own: Dictionary = def.get("_style", style)
		var t_layer: float = Style.step_time(tau, own) if def.has("_style") else t_eff
		var u_layer: float = Style.step_time(unrolled, own) if def.has("_style") else u_eff
		var tail: float = layer.tail()
		var since := tau - start
		var alive: bool = since >= 0.0 and since <= life + tail and tau <= total + tail
		var local: float = since if layer is ScreenFlash else clampf(t_layer - start, 0.0, life + tail)
		var abs_local: float = (t_layer if start >= window_end - 0.000001 else u_layer) - start
		var reach := tail if life <= 0.0 else life
		if layer is Burst:
			var mode: String = layer.sustain_mode
			var age := u_layer - start
			if mode == "unrolled" or mode == "stretched":
				alive = age >= 0.0 and age <= life + tail + (sustain_extra() if mode == "stretched" else 0.0)
				if life <= 0.0:
					local = clampf(age, 0.0, tail)
			elif mode == "passes":
				alive = age >= 0.0 and age <= life + tail + sustain_extra()
				var newest := floorf(maxf(age, 0.0) / window)
				if passes > 0:
					newest = minf(newest, float(passes - 1))
				local = clampf(age - newest * window, 0.0, life + tail)
		var u := 1.0 if life <= 0.0 else clampf(local / life, 0.0, 1.0)
		if layer is Burst and life <= 0.0:
			u = clampf(local / maxf(reach, 0.0001), 0.0, 1.0)
		if alive and layer.covers_screen() and not _shown():
			alive = false
		layer.set_alive(alive)
		if not alive:
			continue
		var base_style := style
		style = own
		layer.apply(Style.warp(u, own), local, abs_local)
		style = base_style
	var offset := Vector2.ZERO
	for entry in _events:
		var e: Dictionary = entry.event
		if e["type"] != "shake":
			continue
		var d := float(e.get("duration", 0.25))
		for at in Sustain.latest(Sustain.occurrences(sustain_plan, passes, float(e["at"])), t, d):
			offset += _shake_at(e, t - at)
	_drive(offset)


func _shake_at(e: Dictionary, since: float) -> Vector2:
	var d := float(e.get("duration", 0.25))
	var x: float = since / max(d, 0.0001)
	if x < 0.0 or x >= 1.0:
		return Vector2.ZERO
	var amp := float(e.get("amplitude", 0.3)) * float(style.get("shake_scale", 1.0)) * (1.0 - x) * (1.0 - x)
	var phase: float = since * float(e.get("frequency", 28.0))
	return Vector2(sin(phase * 6.2831 + 1.3) + 0.5 * sin(phase * 11.31 + 0.2), sin(phase * 5.513 + 4.1) + 0.5 * sin(phase * 13.07 + 2.6)) * amp / 1.5


func _shake(t: float) -> void:
	var offset := Vector2.ZERO
	for entry in _events:
		var e: Dictionary = entry.event
		if e["type"] != "shake":
			continue
		var d := float(e.get("duration", 0.25))
		var x: float = (t - entry.play_at) / max(d, 0.0001)
		if x < 0.0 or x >= 1.0:
			continue
		var amp := float(e.get("amplitude", 0.3)) * float(style.get("shake_scale", 1.0)) * (1.0 - x) * (1.0 - x)
		var phase: float = (t - entry.play_at) * float(e.get("frequency", 28.0))
		offset += Vector2(sin(phase * 6.2831 + 1.3) + 0.5 * sin(phase * 11.31 + 0.2), sin(phase * 5.513 + 4.1) + 0.5 * sin(phase * 13.07 + 2.6)) * amp / 1.5
	_drive(offset)


func _drive(offset: Vector2) -> void:
	offset *= Settings.shake_scale
	shake_offset = offset
	if not drive_camera or host == null or not host.is_inside_tree():
		return
	if space == "3d":
		var cam := camera_3d()
		if cam != null:
			cam.h_offset = offset.x
			cam.v_offset = offset.y
			_driven_camera = cam
	else:
		var cam2 := host.get_viewport().get_camera_2d()
		if cam2 != null:
			cam2.offset = offset
			_driven_camera = cam2


func _release_camera() -> void:
	if _driven_camera != null and is_instance_valid(_driven_camera):
		if _driven_camera is Camera3D:
			_driven_camera.h_offset = 0.0
			_driven_camera.v_offset = 0.0
		elif _driven_camera is Camera2D:
			_driven_camera.offset = Vector2.ZERO
	_driven_camera = null


func anchor_clock_now() -> float:
	if sustained:
		return float(Sustain.clocks(sustain_plan, passes, time)[1])
	return time if looping else Spec.effect_time(spec, time)


func bind_skeleton(skeleton: Node) -> void:
	anchors.bind_skeleton(skeleton)
	_redraw()


func bind_anchor(anchor_name: String, node: Node, offset = null) -> void:
	anchors.bind_node(anchor_name, node, offset)
	_redraw()


func unbind() -> void:
	anchors.unbind()
	_redraw()


func _redraw() -> void:
	if not built:
		return
	# A playing effect redraws in its next process anyway: moving several points in a frame (a projectile's head and tails)
	# then costs one redraw, not one per point. "Will process": the update pass drives it (Runner) and nothing pauses or
	# disables it; a player driven by hand is disabled, so it redraws at once.
	if playing and host != null and is_instance_valid(host) and host.is_inside_tree() and host.can_process() and Runner.has(host):
		_points_moved = true
		return
	apply(time)


func _culled() -> bool:
	return not _shown() or (cull and off_screen())


func _late_check() -> void:
	_late_queued = false
	if built and _stale and host != null and is_instance_valid(host) and host.is_inside_tree() and not _culled():
		apply(time)


func off_screen() -> bool:
	if cull_radius < 0.0 or host == null or not host.is_inside_tree():
		return false
	if space == "3d":
		var cam := camera_3d()
		if cam == null:
			return false
		var xf := (host as Node3D).global_transform
		var r := (cull_radius + _point_reach() * _point_gain) * maxf(xf.basis.get_scale().x, maxf(xf.basis.get_scale().y, xf.basis.get_scale().z))
		for plane in Runner.frustum(cam):
			if plane.distance_to(xf.origin) > r:
				return true
		return false
	var canvas := (host as CanvasItem).get_global_transform_with_canvas()
	var r2 := (cull_radius + _point_reach() * _point_gain) * maxf(canvas.get_scale().x, canvas.get_scale().y)
	return not Rect2(Vector2.ZERO, viewport_size()).grow(r2).has_point(canvas.origin)


func _point_reach() -> float:
	var far := 0.0
	for point_name in spec.get("points", {}):
		far = maxf(far, point_local(point_name).length())
	var placed = host.get("points") if host != null else null
	if placed is Dictionary:
		for key in placed:
			var local = _host_local(placed[key])
			if local is Vector3:
				far = maxf(far, (local as Vector3).length())
	return far


func _host_local(world):
	var inverse = _inverse if _drawing else _host_inverse()
	if world is Vector3 and inverse is Transform3D:
		return (inverse as Transform3D) * (world as Vector3)
	if world is Vector2 and inverse is Transform2D:
		var q: Vector2 = (inverse as Transform2D) * (world as Vector2)
		return Vector3(q.x, q.y, 0.0)
	return null


# The host's inverse global transform, or null when it isn't in the tree.
func _host_inverse():
	if host == null or not host.is_inside_tree():
		return null
	if host is Node3D:
		return (host as Node3D).global_transform.affine_inverse()
	if host is Node2D:
		return (host as Node2D).global_transform.affine_inverse()
	return null


func reach() -> float:
	_point_gain = 1.0
	if spec.has("anchors") or spec.has("motion"):
		return -1.0
	var extent := float(spec.get("preview", {}).get("extent", 2.0 if space == "3d" else 300.0))
	var r := 2.0 * extent
	for layer in layers:
		var here := _layer_reach(layer)
		if here < 0.0:
			return -1.0
		r = maxf(r, here)
	return r


func _layer_reach(layer) -> float:
	var l: Dictionary = layer.def
	if (l.has("follow") and not has_point(l["follow"])) or l.get("emit_shape") in ["volume", "anchor"]:
		return -1.0
	if l.get("path") is Dictionary and l["path"].get("type") == "anchor":
		return -1.0
	if layer.covers_screen():
		return 0.0
	var grow := _far(l.get("scale", 1))
	var own := 0.0
	match l["type"]:
		"burst":
			own = _travel(layer)
		"light":
			own = _top(l.get("range", 4.0))
		"beam":
			own = _beam_reach(l, grow)
		"trail":
			own = _path_reach(l.get("path", {})) + 0.5 * _top(l.get("width", 0.2)) * maxf(_top(l.get("width_along", 1)), 1.0)
		_:
			own = _mesh_corner(layer.node) * (_far(l.get("size", 1)) if l.has("size") else 1.0)
	if l.get("span") is Dictionary and l["span"].get("stretch", false):
		_point_gain = maxf(_point_gain, 1.0 + 2.0 * own * grow)
	return _far(l.get("position", 0)) + own * grow


func _travel(layer) -> float:
	var l: Dictionary = layer.def
	var life := _top(l.get("lifetime", 0.6))
	var speed := _top(l.get("speed", 0)) + float(l.get("inherit_velocity", 0.0)) * (_parent_speed(layer))
	var pull := _far(l.get("gravity", 0))
	var fastest := speed + pull * life
	var mesh = layer.multimesh.mesh if layer.get("multimesh") != null else null
	var size := _top(l.get("size", 0)) * maxf(_top(l.get("size_over_life", 1)), 1.0) * maxf(_top(l.get("aspect", 1)), 1.0) * _mesh_corner_of(mesh)
	var t := _far(l.get("emit_size", 0)) + speed * life + 0.5 * pull * life * life + _far(l.get("attract_to", 0)) + _top(l.get("sway", 0.0)) + _top(l.get("turbulence", 0.0)) + _top(l.get("stretch", 0.0)) * fastest + size
	var parent = layer.get("parent_layer")
	if parent != null:
		t += _far(parent.def.get("position", 0)) + _travel(parent) * _far(parent.def.get("scale", 1))
	return t


func _parent_speed(layer) -> float:
	var parent = layer.get("parent_layer")
	if parent == null:
		return 0.0
	var p: Dictionary = parent.def
	return _top(p.get("speed", 0)) + _far(p.get("gravity", 0)) * _top(p.get("lifetime", 0.6))


func _beam_reach(l: Dictionary, grow: float) -> float:
	var a := 0.0 if l.get("from") is String else _far(l.get("from", 0))
	var b := 0.0 if l.get("to") is String else _far(l.get("to", 0))
	var bend := 0.0
	if l.get("shape", "straight") == "jagged":
		bend = 2.0 * _top(l.get("jitter", 0.15)) + (_top(l.get("branch_length", 0.35)) if int(l.get("branches", 0)) > 0 else 0.0)
	if l.get("from") is String or l.get("to") is String:
		_point_gain = maxf(_point_gain, 1.0 + 2.0 * bend * grow)
	return maxf(a, b) + bend * (a + b) + _top(l.get("width", 0.15)) * maxf(_top(l.get("width_along", 1)), 1.0) + (_top(l.get("sag", 0.0)) if l.get("shape", "straight") == "sag" else 0.0)


static func _path_reach(path: Dictionary) -> float:
	if path.get("type", "arc") == "arc":
		return _far(path.get("center", 0)) + _top(path.get("radius", 1)) + _far(path.get("rise", 0))
	var far := 0.0
	for k in path.get("points", []):
		if k is Array and k.size() > 1:
			far = maxf(far, _far(k[1]))
	return far * 1.25


static func _mesh_corner(node: Node) -> float:
	if node is MeshInstance3D or node is MeshInstance2D:
		return _mesh_corner_of(node.get("mesh"))
	return 1.0


static func _mesh_corner_of(mesh) -> float:
	if not (mesh is Mesh):
		return 1.0
	var box: AABB = (mesh as Mesh).get_aabb()
	return Vector3(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.y), absf(box.end.y)), maxf(absf(box.position.z), absf(box.end.z))).length()


static func _top(v) -> float:
	if v is float or v is int:
		return absf(float(v))
	if v is Array:
		var m := 0.0
		for e in v:
			m = maxf(m, _top(e))
		return m
	if v is Dictionary and v.get("curve") is Array:
		return _top(v["curve"])
	return 0.0


static func _far(v) -> float:
	if v is float or v is int:
		return absf(float(v))
	if v is Array:
		var sum := 0.0
		for e in v:
			sum += _far(e)
		return sum
	if v is Dictionary and v.get("curve") is Array:
		var m := 0.0
		for k in v["curve"]:
			if k is Array and k.size() > 1:
				m = maxf(m, _far(k[1]))
		return m
	return 0.0


func _shown() -> bool:
	if host == null or not host.is_inside_tree():
		return true
	if host is Node3D:
		return (host as Node3D).is_visible_in_tree()
	if host is CanvasItem:
		return (host as CanvasItem).is_visible_in_tree()
	return true


func has_point(point_name: String) -> bool:
	return spec.get("points", {}).has(point_name)


func set_point(point_name: String, at) -> void:
	if not _known_point(point_name, "set_point"):
		return
	if at == null:
		_point_sources.erase(point_name)
	elif (space == "3d" and at is Vector3) or (space == "2d" and at is Vector2):
		_point_sources[point_name] = {"at": at}
	else:
		push_warning("maneki-vfx: set_point(\"%s\"): expected %s in world space, or null, got %s" % [point_name, "a Vector3" if space == "3d" else "a Vector2", type_string(typeof(at))])
		return
	_redraw()


func bind_point(point_name: String, node: Node, offset = null) -> void:
	if not _known_point(point_name, "bind_point"):
		return
	if node == null:
		_point_sources.erase(point_name)
	else:
		var o := Vector3.ZERO
		if offset is Vector3:
			o = offset
		elif offset is Vector2:
			o = Vector3(offset.x, offset.y, 0.0)
		_point_sources[point_name] = {"node": node, "offset": o}
	_redraw()


func beam_end_known(layer_id: String, end) -> bool:
	var beams: Array = []
	for l in spec.get("layers", []):
		if l.get("type") == "beam" and l.get("enabled", true):
			beams.append(str(l.get("id", "")))
	if not (layer_id in beams):
		push_warning("maneki-vfx: set_point(\"%s\", ...): the effect has no beam layer \"%s\" (its beams: %s)" % [layer_id, layer_id, ", ".join(beams) if not beams.is_empty() else "none"])
		return false
	if not (str(end) in ["from", "to"]):
		push_warning("maneki-vfx: set_point(\"%s\", \"%s\", ...): a beam's ends are \"from\" and \"to\"" % [layer_id, str(end)])
		return false
	return true


func _known_point(point_name: String, caller: String) -> bool:
	if has_point(point_name):
		return true
	var names: Array = spec.get("points", {}).keys()
	push_warning("maneki-vfx: %s(\"%s\"): the effect has no point named \"%s\" (its points: %s). Declare it in the spec's \"points\", or call set_point(layer id, \"from\" or \"to\", position) to move one beam's end" % [caller, point_name, point_name, ", ".join(names) if not names.is_empty() else "none"])
	return false


func point_local(point_name: String) -> Vector3:
	if not _drawing:
		return _point_local(point_name)
	var known = _local_points.get(point_name)
	if known == null:
		known = _point_local(point_name)
		_local_points[point_name] = known
	return known


func _point_local(point_name: String) -> Vector3:
	var source = _point_sources.get(point_name)
	if source != null and host != null and host.is_inside_tree():
		var world = null
		if source.has("node"):
			var n = source["node"]
			if is_instance_valid(n) and n.is_inside_tree():
				var o: Vector3 = source["offset"]
				if n is Node3D:
					world = (n as Node3D).global_transform * o
				elif n is Node2D:
					world = (n as Node2D).global_transform * Vector2(o.x, o.y)
				source["last"] = world
			else:
				world = source.get("last")
		else:
			world = source["at"]
		var local = _host_local(world)
		if local is Vector3:
			return local
	var v = spec.get("points", {}).get(point_name, [0, 0, 0])
	return Vector3(float(v[0]), float(v[1]), float(v[2]) if v.size() > 2 else 0.0)


func named_local(point_name: String) -> Vector3:
	if has_point(point_name):
		return point_local(point_name)
	if anchors == null:
		return Vector3.ZERO
	return anchors.follow_point(point_name)


func camera_3d() -> Camera3D:
	if host == null or not host.is_inside_tree():
		return null
	return host.get_viewport().get_camera_3d()


func viewport_size() -> Vector2:
	if host == null or not host.is_inside_tree():
		return Vector2(1280, 720)
	return host.get_viewport().get_visible_rect().size


func screen_center() -> Vector2:
	if host == null or not host.is_inside_tree():
		return Vector2(0.5, 0.5)
	var size := viewport_size()
	if space == "3d":
		var cam := camera_3d()
		if cam == null or cam.is_position_behind((host as Node3D).global_position):
			return Vector2(0.5, 0.5)
		return cam.unproject_position((host as Node3D).global_position) / size
	return (host as CanvasItem).get_global_transform_with_canvas().origin / size


func _role_passes(layer, def: Dictionary, base_style: Dictionary) -> void:
	if not (layer is Burst):
		return
	var passes: Array = def.get("_passes", [])
	var tex: Dictionary = spec.get("_assets", {}).get(def.get("texture", ""), {}) if def.get("shape") == "texture" else {}
	var nearest: bool = tex.get("filter", "linear") == "nearest"
	if passes.is_empty() and not nearest:
		return
	var material: ShaderMaterial = layer.material
	var shader = layer._made("passes", func():
		var code := Passes.inject_burst(material.shader.code, passes, space, nearest)
		return null if code == "" else preload("material_binding.gd").shader_for(code))
	if shader == null:
		push_warning("maneki-vfx: the style's passes could not be added to burst \"%s\"; it is drawn without them" % def.get("id", ""))
		material.set_shader_parameter("u_alpha_steps", float(base_style.get("alpha_steps", 0)))
		material.set_shader_parameter("u_scanlines", float(base_style.get("scanlines", 0.0)))
		return
	material.shader = shader
	if layer.has_method("_set_constants"):
		layer._set_constants()
	if nearest:
		material.set_shader_parameter("u_random_rot", 0.0)
