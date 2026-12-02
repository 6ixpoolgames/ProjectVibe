extends Node

const Spec := preload("runtime/spec.gd")
const Style := preload("runtime/style.gd")
const Cache := preload("runtime/effect_cache.gd")
const Player3D := preload("runtime/player_3d.gd")
const Player2D := preload("runtime/player_2d.gd")
const Settings := preload("runtime/settings.gd")

const VERSION := "0.2.0"

static var _spawned := 0

static var flash_scale: float:
	get:
		return Settings.flash_scale
	set(value):
		Settings.flash_scale = clampf(value, 0.0, 1.0)

static var shake_scale: float:
	get:
		return Settings.shake_scale
	set(value):
		Settings.shake_scale = maxf(value, 0.0)


static func _entry(path: String, options: Dictionary) -> Dictionary:
	var entry = Cache.lookup(path, options) if options.get("cache", true) else null
	if entry != null:
		return {"ok": true, "entry": entry}
	var result := Spec.load_file(path, options)
	var failed := {"ok": false, "errors": result.errors, "warnings": result.warnings, "godot_only": result.godot_only, "player": null, "spec": result.spec}
	if not result.ok:
		return failed
	var style_ref: String = options.get("style", "")
	if style_ref == "":
		style_ref = result.spec.get("style", "")
	var style := Style.load_style(style_ref, result.spec.get("_dir", ""))
	if not style.ok:
		failed.errors.append_array(style.errors)
		return failed
	result.warnings.append_array(style.warnings)
	return {"ok": true, "entry": Cache.store(path, options, result, style.style)}


static func check(path: String, options: Dictionary = {}) -> Dictionary:
	var found := _entry(path, options)
	if not found.ok:
		found.erase("player")
		return found
	var entry: Dictionary = found.entry
	return {"ok": true, "errors": [], "warnings": entry.warnings.duplicate(), "godot_only": entry.godot_only.duplicate(), "spec": entry.spec}


static func load_effect(path: String, options: Dictionary = {}) -> Dictionary:
	var found := _entry(path, options)
	if not found.ok:
		return found
	var entry: Dictionary = found.entry
	var spec: Dictionary = entry.spec
	var player: Node = Player3D.new() if spec["space"] == "3d" else Player2D.new()
	player.name = str(spec.get("name", path.get_file().get_basename())).validate_node_name()
	player.setup(spec, entry.style, entry.made)
	if options.has("seed"):
		player.set_meta("mvfx_seed", int(options["seed"]))
	if options.has("quality") and player.has_method("set_quality"):
		player.set_quality(options["quality"])
	if options.has("frame_rate") and player.has_method("set_frame_rate"):
		player.set_frame_rate(float(options["frame_rate"]), float(options.get("frame_phase", 0.0)))
	if options.has("loops"):
		player.set_loops(int(options["loops"]))
	elif options.has("hold"):
		player.hold_for(float(options["hold"]))
	return {"ok": true, "errors": [], "warnings": entry.warnings.duplicate(), "godot_only": entry.godot_only.duplicate(), "player": player, "spec": spec}


static func create(path: String, options: Dictionary = {}) -> Node:
	var result := load_effect(path, options)
	if not result.ok:
		for e in result.errors:
			var message := str(e)
			if message.begins_with(path + ": "):
				message = message.substr(path.length() + 2)
			push_error("maneki-vfx: %s: %s" % [path, message])
		return null
	return result.player


static func spawn(path: String, parent: Node, at = null, options: Dictionary = {}) -> Node:
	if parent == null:
		push_error("maneki-vfx: spawn(\"%s\"): parent is null" % path)
		return null
	var player := create(path, options)
	if player == null:
		return null
	if not options.has("seed"):
		_spawned += 1
		player.set_meta("mvfx_seed", _spawned)
	if at is Vector3 and player is Node3D:
		player.position = at
	elif at is Transform3D and player is Node3D:
		player.transform = at
	elif at is Vector2 and player is Node2D:
		player.position = at
	elif at is Transform2D and player is Node2D:
		player.transform = at
	elif at != null:
		var wanted := "a Vector3 or Transform3D" if player is Node3D else "a Vector2 or Transform2D"
		push_warning("maneki-vfx: spawn(\"%s\"): at is %s; this effect takes %s, so it plays at the parent's origin" % [path, type_string(typeof(at)), wanted])
	player.autofree = not player.spec().get("loop", false)
	parent.add_child(player)
	player.play()
	return player


static func warm_up(path: String, parent: Node, options: Dictionary = {}) -> bool:
	if parent == null or not parent.is_inside_tree():
		push_error("maneki-vfx: warm_up(\"%s\"): parent must be a node in the scene tree" % path)
		return false
	var player := create(path, options)
	if player == null:
		return false
	var view := SubViewport.new()
	view.name = "WarmUp"
	view.size = Vector2i(64, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if player is Node3D:
		var cam := Camera3D.new()
		cam.position = Vector3(0, 0, 4)
		view.add_child(cam)
	else:
		player.position = Vector2(32, 32)
	view.add_child(player)
	parent.add_child(view)
	for layer in player.core.layers:
		layer.set_alive(true)
	# Freed once a frame has drawn it: process_frame comes before drawing, so freeing on it compiled nothing.
	RenderingServer.frame_post_draw.connect(view.queue_free, CONNECT_ONE_SHOT)
	return true


static func clear_cache(path: String = "") -> void:
	if path == "":
		Cache.clear()
	else:
		Cache.forget(path)


static func apply_glow(env: Environment, player: Node) -> void:
	if not (player is Player3D or player is Player2D):
		push_error("maneki-vfx: apply_glow: %s is not an effect player (create or spawn makes one)" % str(player))
		return
	var g: Dictionary = Style.glow(player.core.spec, player.core.style)
	env.glow_enabled = true
	env.glow_intensity = g["intensity"]
	env.glow_strength = g["strength"]
	env.glow_bloom = g["bloom"]
	env.glow_hdr_threshold = g["threshold"]
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
