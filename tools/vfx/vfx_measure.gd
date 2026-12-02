# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
## Measures what visual effects cost: the first spawn (loading the file and compiling its shaders) and the steady cost of
## many copies on screen (frame time, and GPU time to draw). Run it through tools/vfx/measure.sh, which takes the run lock
## alone, since its numbers are the point. Arguments after "--": effect paths, then [code]--copies <n>[/code] (default 20),
## [code]--seconds <s>[/code] (how long each steady run lasts, default 3) and [code]--out <file>[/code] (a JSON summary).
## [br]
## The first-spawn figure is only cold the first time a machine compiles a shader: Godot caches compiled shaders on disk, so
## later runs show the warm cost. Both matter: cold is a player's first match, warm every match after.
extends Node3D

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")

var _copies := 20
var _close := OS.get_environment("VFX_MEASURE_CLOSE") == "1"
var _seconds := 3.0
var _camera: Camera3D


func _ready() -> void:
	var effects: PackedStringArray = []
	var out := "res://build/vfx_measure.json"
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] in ["--copies", "--seconds", "--out"] and i + 1 < args.size():
			match args[i]:
				"--copies": _copies = maxi(1, int(args[i + 1]))
				"--seconds": _seconds = maxf(0.5, float(args[i + 1]))
				"--out": out = args[i + 1]
			i += 2
			continue
		var given := args[i]
		effects.append(given if given.begins_with("res://") or given.is_absolute_path() else "res://" + given.trim_prefix("./"))
		i += 1
	if effects.is_empty():
		printerr("vfx_measure: name at least one effect file after --")
		get_tree().quit(2)
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_build_stage()
	# Let the empty stage settle, then take its cost as the baseline every effect is measured against.
	await _frames(30)
	var baseline := await _sample(_seconds)
	print("vfx_measure: baseline (empty stage): frame %.3f ms, gpu %.3f ms, %d fps" % [baseline.frame_ms, baseline.gpu_ms, baseline.fps])
	var rows := []
	for path in effects:
		var row = await _measure(path, baseline)
		if row != null:
			rows.append(row)
	print("")
	print("%-30s %10s %16s %14s %12s" % ["effect", "first ms", "frame/effect ms", "gpu/effect ms", "fps (x%d)" % _copies])
	for row in rows:
		print("%-30s %10.1f %16.3f %14.3f %12d" % [row.name, row.first_spawn_ms, row.frame_per_effect_ms, row.gpu_per_effect_ms, row.fps])
	var file := FileAccess.open(ProjectSettings.globalize_path(out) if out.begins_with("res://") else out, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"copies": _copies, "seconds": _seconds, "baseline": baseline, "effects": rows}, "  "))
		file.close()
		print("vfx_measure: wrote %s" % out)
	get_tree().quit(0 if rows.size() == effects.size() else 1)


func _build_stage() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.05, 0.07)
	env.glow_enabled = true
	world_env.environment = env
	add_child(world_env)
	_camera = Camera3D.new()
	# VFX_MEASURE_CLOSE=1: the fill-rate case, a crowded fight up close. The camera sits 3 m away and the copies are stacked
	# within half a metre of each other, so their layers overlap on screen and overdraw shows in the GPU time.
	_camera.position = Vector3(0, 1.4, 3.0) if _close else Vector3(0, 6, 9)
	_camera.current = true
	add_child(_camera)
	_camera.look_at(Vector3(0, 0.9, 0) if _close else Vector3(0, 0.8, 0), Vector3.UP)


func _measure(path: String, baseline: Dictionary):
	var checked: Dictionary = Vfx.check(path)
	if not checked.ok:
		for e in checked.errors:
			printerr("vfx_measure: %s: %s" % [path, e])
		return null
	var spec: Dictionary = checked.spec
	var effect_name := str(spec.get("name", path.get_file()))
	# First spawn: from a cleared cache, through loading, building and the first frame drawn (where shaders compile).
	Vfx.clear_cache(path)
	var started := Time.get_ticks_usec()
	var first: Node = Vfx.spawn(path, self, Vector3(0, 0, 0), {"seed": 1})
	await RenderingServer.frame_post_draw
	var first_ms := (Time.get_ticks_usec() - started) / 1000.0
	if is_instance_valid(first):
		first.queue_free()
	await _frames(5)
	# Steady cost: copies in a grid, each kept alive for the whole run (one-shots are spawned again as they finish).
	var holder := Node3D.new()
	add_child(holder)
	var columns := ceili(sqrt(_copies))
	for c in _copies:
		var spacing := 0.12 if _close else 2.2
		var at := Vector3((c % columns - (columns - 1) * 0.5) * spacing, 0, (c / columns - (columns - 1) * 0.5) * spacing)
		_keep_playing(path, holder, at, c + 1, spec)
	await _frames(15)
	var loaded := await _sample(_seconds)
	holder.queue_free()
	await _frames(10)
	var row := {
		"name": effect_name, "source": path, "first_spawn_ms": first_ms,
		"frame_per_effect_ms": maxf(loaded.frame_ms - baseline.frame_ms, 0.0) / _copies,
		"gpu_per_effect_ms": maxf(loaded.gpu_ms - baseline.gpu_ms, 0.0) / _copies,
		"fps": loaded.fps,
	}
	print("vfx_measure: %s: first spawn %.1f ms; %d copies: frame %.3f ms, gpu %.3f ms" % [effect_name, first_ms, _copies, loaded.frame_ms, loaded.gpu_ms])
	return row


## Spawns one copy and spawns it again whenever it finishes, so the count on screen stays steady.
func _keep_playing(path: String, holder: Node3D, at: Vector3, seed_value: int, spec: Dictionary) -> void:
	if not is_instance_valid(holder) or holder.is_queued_for_deletion():
		return
	var options := {"seed": seed_value}
	if spec.has("sustain"):
		options["loops"] = 0
	var player: Node = Vfx.spawn(path, holder, at, options)
	if player != null and not spec.get("loop", false) and not spec.has("sustain"):
		player.finished.connect(_keep_playing.bind(path, holder, at, seed_value, spec), CONNECT_ONE_SHOT | CONNECT_DEFERRED)


## The average frame time, GPU time and frame rate over [param seconds]. Frame time is wall-clock, from the frame count:
## Godot's TIME_PROCESS monitor doesn't follow single frames when the frame rate is uncapped.
func _sample(seconds: float) -> Dictionary:
	var viewport := get_viewport().get_viewport_rid()
	var gpu_total := 0.0
	var frames := 0
	var started := Time.get_ticks_usec()
	while (Time.get_ticks_usec() - started) / 1000000.0 < seconds:
		await RenderingServer.frame_post_draw
		gpu_total += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
		frames += 1
	var elapsed := (Time.get_ticks_usec() - started) / 1000000.0
	return {"frame_ms": elapsed * 1000.0 / maxi(frames, 1), "gpu_ms": gpu_total / maxi(frames, 1), "fps": int(frames / maxf(elapsed, 0.001))}


func _frames(count: int) -> void:
	for n in count:
		await get_tree().process_frame
