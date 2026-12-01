# Written by Claude (claude-opus-5-5), 2026-12-02. History: tools/vfx/CHANGELOG.md.
## What effects cost the CPU each frame: per effect, the runtime's per-frame update (its clock, curves, layers, beams and
## shader parameters), timed by driving each copy's update directly. Particles move on the GPU and aren't in it. Steered
## effects (a "head" point) move the whole effect every frame and their points as a projectile's component does.
## [codeblock]
## bash tools/godot_run.sh --path . --resolution 1280x720 -s res://tools/vfx/measure_cpu.gd     # every frame
## PROBE_RATE=12 bash tools/godot_run.sh --path . --resolution 1280x720 -s res://tools/vfx/measure_cpu.gd  # on twos
## [/codeblock]
## Takes the run lock alone (no --shared), like every measure. Prints the first spawn (cold: it compiles the shaders), the
## spawn of a warm copy, and the update per copy per frame, 50 copies.
extends SceneTree
const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
const COPIES := 50
const FRAMES := 180
var RATE := float(OS.get_environment("PROBE_RATE")) if OS.get_environment("PROBE_RATE") != "" else 0.0
var effects := [
	"res://assets/vfx/eldritch/eldritch_blast_cast.vfx.json",
	"res://assets/vfx/eldritch/eldritch_blast_bolt.vfx.json",
	"res://assets/vfx/eldritch/eldritch_blast_hit.vfx.json",
	"res://assets/vfx/courier/courier_missile_dart.vfx.json",
	"res://assets/vfx/courier/courier_missile_hit.vfx.json",
	"res://assets/vfx/abilities/ability_dash.vfx.json",
	"res://assets/vfx/abilities/ability_guard.vfx.json",
	"res://assets/vfx/abilities/ability_heavy_attack_telegraph.vfx.json",
	"res://assets/vfx/courier/courier_shield.vfx.json",
]

func _initialize() -> void:
	await process_frame
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 2, 8)
	print("effect                                 layers  first_spawn_ms  spawn_ms(warm)  update_us_per_copy_per_frame  frame_ms_for_%d" % COPIES)
	for path in effects:
		# The first copy compiles the effect's shaders (cold, once a session); the copies measured after it are warm.
		var c0 := Time.get_ticks_usec()
		var first: Node3D = Vfx.create(path, {"seed": 999})
		root.add_child(first)
		first.play()
		var first_ms := (Time.get_ticks_usec() - c0) / 1000.0
		for wait in 3:
			await process_frame
		first.queue_free()
		await process_frame
		var t0 := Time.get_ticks_usec()
		var players: Array = []
		for i in COPIES:
			var p: Node3D = Vfx.create(path, {"seed": i + 1, "frame_rate": RATE, "frame_phase": float(i) / COPIES})
			root.add_child(p)
			p.position = Vector3((i % 10) - 5, 0, -(i / 10))
			p.process_mode = Node.PROCESS_MODE_DISABLED  # the probe drives it
			if p.has_method("set") and "autofree" in p:
				p.autofree = false
			if p.spec().get("loop", false) or p.spec().has("sustain"):
				pass
			p.play()
			players.append(p)
		var spawn_ms := (Time.get_ticks_usec() - t0) / 1000.0 / COPIES
		var steered: bool = players[0].spec().get("points", {}).has("head")
		var dt := 1.0 / 60.0
		var total := 0
		var length: float = maxf(players[0].duration(), 0.3)
		for f in FRAMES:
			var t := fmod(f * dt, length)
			var s := Time.get_ticks_usec()
			for i in players.size():
				var p: Node3D = players[i]
				p.process_mode = Node.PROCESS_MODE_INHERIT
				var x := float(f) * 0.12
				if steered:
					p.global_position = Vector3(x, 1.2, -i)
				if steered and (RATE <= 0.0 or (f + i) % int(60.0 / RATE) == 0):
					p.set_point("head", Vector3(x, 1.2, -i))
					p.set_point("tail", Vector3(x - 0.6, 1.2, -i))
					p.set_point("tail_far", Vector3(x - 1.4, 1.2, -i))
				if not p.spec().get("loop", false) and f > 0 and t < dt:
					p.play()  # restart a one-shot so every frame measures a live effect
				p.process_mode = Node.PROCESS_MODE_INHERIT
				p._process(dt)
			total += Time.get_ticks_usec() - s
			for p2 in players:
				p2.process_mode = Node.PROCESS_MODE_DISABLED
			await process_frame
		var per := float(total) / FRAMES / COPIES
		print("%-38s %6d  %14.2f  %14.2f  %28.1f  %16.2f" % [path.get_file().trim_suffix(".vfx.json"), players[0].spec().get("layers", []).size(), first_ms, spawn_ms, per, per * COPIES / 1000.0])
		for p in players:
			p.queue_free()
		await process_frame
	quit()
