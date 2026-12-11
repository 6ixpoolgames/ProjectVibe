## Written by Claude (claude-opus-5-5), 2026-12-01: headless self-test for VfxManager, the GameplayCue side of visual effects.
## Exits 0 on success, 1 on failure. Run it through tools/run_tests.sh vfx.
extends SelfTest

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
const HIT := "res://assets/vfx/courier/courier_missile_hit.vfx.json"
const CAST := "res://assets/vfx/courier/courier_missile_cast.vfx.json"
const SHIELD := "res://assets/vfx/courier/courier_shield.vfx.json"


## A pawn this client only draws, as far as VfxManager asks: its network entity follows snapshots.
class DrawnSource extends Node3D:
	func get_network_entity() -> Object:
		return self

	func follows_snapshots() -> bool:
		return true


func _ready() -> void:
	var source := Node3D.new()
	source.name = "Goblin"
	add_child(source)
	_check(GameMode.get_module(VfxManager) != null, "VfxManager starts as a GameMode module")
	GameMode.remove_module(GameMode.get_module(VfxManager)) # each test makes its own (GameMode keeps one per script)
	# A tick well into a match, so cues can start before it.
	var real_tick := TickDriver.tick
	TickDriver.tick = 200000
	_test_keying(source)
	_test_rollback(source)
	_test_budgets(source)
	_test_timing(source)
	_test_drawn_timing(source)
	_test_drawing(source)
	TickDriver.tick = real_tick
	_test_frame_rate()
	_test_quality()
	await _test_update_pass()
	_test_point_cache()
	await _test_abilities()
	_finish()


func _manager(draws: bool) -> VfxManager:
	var manager := VfxManager.new()
	manager.draws = draws
	GameMode.add_module(manager)
	return manager


func _cue(effect: String, held := false) -> VfxCueDefinition:
	var cue := VfxCueDefinition.new()
	cue.effect = effect
	cue.held = held
	return cue


func _test_keying(source: Node3D) -> void:
	var manager := _manager(false)
	var hit := _cue(HIT)
	var now := TickDriver.tick
	var first := manager.play(hit, source, now)
	_check(first != null, "a cue plays")
	_check(manager.play(hit, source, now) == first, "told twice for the same tick, it's the same cue")
	_check_equal(manager.get_playing().size(), 1, "and plays once")
	_check(manager.play(hit, source, now - 1) != first, "the same cue from another tick is another cue")
	_check(manager.play(hit, source, now, null, 1) != first, "a salt tells apart two cues of one tick")
	var other := VfxManager.new() # another machine's manager
	_check_equal(other._seed(first.key), first.seed, "the same key seeds the same particles on any machine")
	other.free()
	_check(manager.play(hit, source, now - 1).seed != first.seed, "another tick seeds others")
	_check(manager.play(_cue(""), source, now) == null, "a cue with no effect plays nothing")
	GameMode.remove_module(manager)


func _test_rollback(source: Node3D) -> void:
	var manager := _manager(false)
	var hit := _cue(HIT)
	var now := TickDriver.tick
	TickDriver._resimulating = true
	_check(manager.play(hit, source, now) == null, "a re-run tick starts no cue")
	TickDriver._resimulating = false
	var kept := manager.play(hit, source, now)
	var wrong := manager.play(hit, source, now, null, 7)
	var before := manager.play(hit, source, now - 5, null, 8)
	var tagged := manager.play(hit, source, now, null, 9)
	tagged.rechecked = false
	# TickDriver's order: it goes back, re-runs the ticks (a cue played from code is played again), then sends after_rollback with
	# the tick it went back to and the last tick it re-ran.
	TickDriver._resimulating = true
	_check(manager.play(hit, source, now) == kept, "the re-run plays one again: it's the cue already playing")
	TickDriver._resimulating = false
	manager._on_rollback(now - 1, now + 2)
	_check(kept.confirmed and not wrong.confirmed, "after the re-run, the cue it played stands and the one it didn't waits")
	_check(before.confirmed, "a cue that started before the tick it went back to isn't touched")
	_check(tagged.confirmed, "a tag cue, which can't be sent again, isn't re-checked")
	manager._process(0.0)
	_check(kept.is_playing(), "the cue the re-run confirmed plays on")
	_check(not wrong.is_playing(), "the one it didn't fades out")
	_check(before.is_playing() and tagged.is_playing(), "and the others play on")
	# The clock going back outside a rollback (a load, a reset) ends cues from the old timeline, as a seek does.
	TickDriver.tick = now + 5
	var late := manager.play(hit, source, now + 3, null, 10)
	manager._process(0.0)
	TickDriver.tick = now
	manager._process(0.0)
	_check(not late.is_playing(), "the clock going back (a load) ends cues that start after it")
	GameMode.remove_module(manager)


func _test_budgets(source: Node3D) -> void:
	var manager := _manager(false)
	manager.budgets = [VfxBudget.make(&"skip", 2, 0.0, 0, 1), VfxBudget.make(&"swap", 2, 0.0, 1, 1), VfxBudget.make(&"low", 8, 0.0, 1, 0), VfxBudget.make(&"roomy", 8, 0.0, 0, 2)]
	manager._budgets.clear()
	for budget in manager.budgets:
		manager._budgets[budget.name] = budget
	var now := TickDriver.tick
	var skip := _cue(HIT)
	skip.budget = &"skip"
	manager.play(skip, source, now, null, 1)
	manager.play(skip, source, now, null, 2)
	_check(manager.play(skip, source, now, null, 3) == null, "a full class that skips the newest plays no more")
	var swap := _cue(HIT)
	swap.budget = &"swap"
	var oldest := manager.play(swap, source, now - 2, null, 1)
	manager.play(swap, source, now - 1, null, 2)
	_check(manager.play(swap, source, now, null, 3) != null, "a full class that ends its oldest plays the new cue")
	_check(not oldest.is_playing(), "and its oldest ends")
	manager.max_live_total = manager.get_playing().size() + 1
	var low := _cue(HIT)
	low.budget = &"low"
	var low_one := manager.play(low, source, now, null, 1)
	var roomy := _cue(HIT)
	roomy.budget = &"roomy"
	manager.play(roomy, source, now, null, 1) # its class has room, but the manager is at its cap: the lowest priority gives way
	_check(not low_one.is_playing(), "over the overall cap, the lowest-priority cue ends first")
	GameMode.remove_module(manager)


func _test_timing(source: Node3D) -> void:
	var manager := _manager(false)
	var hit := _cue(HIT)
	var now := TickDriver.tick
	_check(manager.play(hit, source, now - 100000) == null, "a one-shot arriving after it would have ended isn't played")
	var late := manager.play(hit, source, now - 2)
	_check(late != null and late.ends_at > now, "one arriving part way through plays the rest")
	var held := manager.play(_cue(SHIELD, true), source, now)
	_check(held != null and held.ends_at == -1, "a held cue has no end until it's released")
	manager.release(held)
	_check(not held.is_playing(), "released where nothing draws, it ends")
	var future := manager.play(hit, source, now + 30)
	manager.seek_to_tick(now)
	_check(not future.is_playing(), "a seek back before a cue's start ends it")
	_check(manager.play(hit, source, now + 30) != null, "and it can play again when the replay reaches it")
	GameMode.remove_module(manager)


# On a client, a pawn it only draws is shown at the drawn tick (render_tick), behind its own predicted tick: one-shots on it
# are timed on that clock, so a short one isn't skipped as over or started part way through.
func _test_drawn_timing(source: Node3D) -> void:
	var manager := _manager(false)
	var hit := _cue(HIT)
	var drawn := DrawnSource.new()
	add_child(drawn)
	var now := TickDriver.tick
	var lag := 40 # the client's lead plus its interpolation delay, in ticks
	var real_render_tick := NetworkSession.render_tick
	NetworkSession.render_tick = float(now - lag)
	_check_equal(manager.tick_for(drawn), now - lag, "a pawn this client only draws is on the drawn tick")
	_check_equal(manager.tick_for(source), now, "anything else is on the driver's tick")
	var length := ceili(manager._duration(HIT)[0] / TickDriver.get_tick_dt())
	var start := now - lag - length / 2 # half way through on the drawn clock, long over on the predicted one
	_check(now > start + length, "(the test's start would be over on the predicted tick)")
	var on_drawn := manager.play(hit, drawn, start)
	_check(on_drawn != null, "a one-shot on a drawn pawn, still running at the drawn tick, plays")
	_check(manager.play(hit, source, start) == null, "the same start on a predicted pawn is over and isn't played")
	var fresh := manager.play(hit, drawn, -1, null, 7)
	_check(fresh != null and fresh.start_tick == now - lag, "a cue on a drawn pawn with no start starts at the drawn tick")
	manager._process(0.0)
	_check(on_drawn.is_playing(), "and isn't ended early by the predicted tick")
	NetworkSession.render_tick = float(start + length + 1)
	manager._process(0.0)
	_check(not on_drawn.is_playing(), "it ends when the drawn tick passes its end")
	NetworkSession.render_tick = real_render_tick
	drawn.queue_free()
	GameMode.remove_module(manager)


func _test_drawing(source: Node3D) -> void:
	var manager := _manager(true)
	var palm := Node3D.new()
	palm.name = "palm_r"
	source.add_child(palm)
	var cast := _cue(CAST)
	cast.socket = &"palm_r"
	var now := TickDriver.tick
	var instance := manager.play(cast, source, now)
	_check(instance != null and instance.player != null, "where something draws, the cue has an effect")
	_check(instance != null and instance.player.get_parent() == source, "a cue that follows its source sits on it")
	var shield := _cue(SHIELD, true)
	shield.wraps_body = true
	source.set_meta(&"body_height", 1.72)
	var wrapped := manager.play(shield, source, now)
	_check_near(wrapped.player.scale.x, 1.72 / 1.6, 0.001, "a body-wrapping cue is scaled by the pawn's height")
	var socketless := _cue(HIT)
	socketless.socket = &"palm_r"
	var on_palm := manager.play(socketless, source, now)
	_check(on_palm.player.get_parent() == palm, "an effect without the socket's point sits on the socket")
	var impact := _cue(HIT)
	impact.follows_source = false
	var placed := manager.play(impact, source, now, Vector3(3, 0, -2))
	_check_equal(placed.player.global_position, Vector3(3, 0, -2), "one that stays in the world goes where it's put")
	var shield_player := wrapped.player
	manager.stop(wrapped, false)
	_check(not wrapped.is_playing(), "a stopped cue ends")
	# Pooling: a stopped effect goes back to its file's pool, and the next cue of that file reuses it, reset.
	_check(not shield_player.is_inside_tree() and is_instance_valid(shield_player), "an ended effect leaves the tree and waits in the pool")
	var again := manager.play(shield, source, now + 5)
	_check(again != null and again.player == shield_player, "the next cue of the same effect reuses it")
	_check_near(again.player.scale.x, 1.72 / 1.6, 0.001, "with its size worked out afresh")
	_check(int(again.player.get_meta(&"mvfx_seed", 0)) == again.seed and again.player.core.passes == -1, "its seed is the new cue's, and it's held again")
	GameMode.remove_module(manager)
	_check(not is_instance_valid(shield_player), "removing the manager frees its pool")


# Graphics quality: presets drop lights, roles and distortion when an effect is built, and shrink glows; core layers stay.
func _test_quality() -> void:
	var path := "res://assets/vfx/eldritch/eldritch_blast_hit.vfx.json"
	var built := {}
	for preset in [&"ultra", &"low"]:
		var options := {"seed": 1, "quality": VfxQuality.preset(preset).runtime_options(preset == &"ultra")}
		var player: Node3D = Vfx.create(path, options)
		add_child(player)
		var ids := {}
		for layer in player.core.layers:
			ids[layer.def["id"]] = layer.def
		built[preset] = ids
		player.free()
	_check(built[&"ultra"].has("light") and built[&"ultra"].has("smoke"), "at ultra every layer is built")
	_check(not built[&"low"].has("light") and not built[&"low"].has("smoke"), "at low its light and smoke aren't")
	_check(built[&"low"].has("seal") and built[&"low"].has("shards"), "but its core layers are")
	# The rules one by one, on a core with the low preset.
	var core = load("res://addons/maneki_vfx/runtime/core.gd").new()
	core.spec = {"layers": []}
	core.set_quality(VfxQuality.preset(&"low").runtime_options(false))
	_check(not core._quality_drops({"type": "sprite", "role": "smoke", "keep": "always"}), "a layer marked keep: always is built at any quality")
	_check(core._quality_drops({"type": "sprite", "role": "glow", "drop_below": "medium"}), "one with drop_below: medium isn't built at low")
	_check(not core._quality_drops({"type": "sprite", "role": "core"}), "and role core is never dropped by role")
	_check(is_equal_approx(float(core._quality_scaled({"type": "sprite", "role": "glow", "scale": 2.0}).scale), 1.4), "a glow layer's scale shrinks by the preset's glow scale")
	var high := VfxQuality.preset(&"high")
	_check(high.lights_for(&"hero") and not high.lights_for(&"combat"), "at high only the hero's cues keep their lights")


# A real pawn with the faction ability set, driven by its AI controller: the base cue set plays each ability's effects.
# Effects animated on twos: the clock runs on, but the effect is drawn only on each step of its frame rate.
func _test_frame_rate() -> void:
	var stepped: Node3D = Vfx.create(HIT, {"seed": 1, "frame_rate": 12.0})
	var smooth: Node3D = Vfx.create(HIT, {"seed": 1})
	if stepped == null or smooth == null:
		_check(false, "effects with and without a frame rate are made")
		return
	add_child(stepped)
	add_child(smooth)
	for player in [stepped, smooth]:
		player.set_process(false)
		player.play()
	var drawn: Array[float] = []
	for frame in 6:
		stepped._process(1.0 / 60.0)
		smooth._process(1.0 / 60.0)
		drawn.append(stepped.core._held_at)
	_check(is_equal_approx(drawn[0], drawn[3]) and drawn[5] > drawn[0], "at 12 a second, an effect holds each step for five frames at 60, then moves on")
	_check(is_equal_approx(smooth.core._held_at, smooth.core.time), "without a frame rate it draws every frame")
	# Layers that only depend on time are driven on the GPU: placed once, then their shaders keep their own time from the clock.
	var impact: Node3D = Vfx.create("res://assets/vfx/eldritch/eldritch_blast_hit.vfx.json", {"seed": 1})
	add_child(impact)
	impact.play()
	impact._process(1.0 / 60.0)
	var gpu_ids := []
	for layer in impact.core.layers:
		if layer.gpu:
			gpu_ids.append(layer.def["id"])
	_check(gpu_ids.has("ring") and gpu_ids.has("flare") and gpu_ids.has("seal"), "the impact's sprites are GPU-driven (%s)" % [gpu_ids])
	_check(gpu_ids.has("shards") and gpu_ids.has("embers"), "and so are its particle bursts")
	_check(not gpu_ids.has("lash_0") and not gpu_ids.has("light"), "its beams and light stay on the CPU")
	impact.seek(0.5)
	var ring = impact.core.layers.filter(func(l): return l.def["id"] == "ring")[0]
	_check(is_equal_approx(float(ring.node.get_instance_shader_parameter(&"u_time_base")), 0.5), "a seek tells the GPU-driven layers the new time")
	var second: Node3D = Vfx.create("res://assets/vfx/eldritch/eldritch_blast_hit.vfx.json", {"seed": 2})
	add_child(second)
	second.play()
	second._process(1.0 / 60.0)
	var ring2 = second.core.layers.filter(func(l): return l.def["id"] == "ring")[0]
	_check(ring2.binding.material == ring.binding.material, "copies of a GPU-driven layer share one material (their clocks are per node)")
	second.free()
	impact.free()
	stepped.free()
	smooth.free()


# Every effect in the tree is updated by one pass a frame (runner.gd), not by its own _process; a disabled one is skipped.
func _test_update_pass() -> void:
	const Runner := preload("res://addons/maneki_vfx/runtime/runner.gd")
	var driven: Node3D = Vfx.create(HIT, {"seed": 2})
	var held: Node3D = Vfx.create(HIT, {"seed": 3})
	add_child(driven)
	add_child(held)
	held.process_mode = Node.PROCESS_MODE_DISABLED
	driven.play()
	held.play()
	_check(not driven.is_processing(), "an effect doesn't run its own _process: the update pass drives it")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_check(driven.time() > 0.03 and driven.time() < 0.07, "the pass moves an effect on once a frame (3 frames: %.3f s)" % driven.time())
	_check(is_zero_approx(held.time()), "and skips one that's disabled")
	_check(Runner.has(held), "an effect in the tree is in the pass")
	remove_child(held)
	_check(not Runner.has(held), "and leaves it when it leaves the tree")
	held.free()
	driven.free()


# While an effect redraws, each point is worked out once in its space; what it drew from matches working them out directly.
func _test_point_cache() -> void:
	var bolt: Node3D = Vfx.create("res://assets/vfx/eldritch/eldritch_blast_bolt.vfx.json", {"seed": 4})
	add_child(bolt)
	bolt.process_mode = Node.PROCESS_MODE_DISABLED
	bolt.play()
	bolt.global_transform = Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3.ONE * 1.5), Vector3(3, 1, -2))
	bolt.set_point("head", Vector3(3, 1.2, -2))
	bolt.set_point("tail", Vector3(2.4, 1.1, -2.3))
	bolt.set_point("tail_far", Vector3(1.6, 1.0, -2.5))
	bolt.core.apply(0.2)
	var cached: Dictionary = bolt.core._local_points.duplicate()
	var worst := 0.0
	for point_name in ["head", "tail", "tail_far"]:
		worst = maxf(worst, (cached.get(point_name, Vector3.INF) as Vector3).distance_to(bolt.core.point_local(point_name)))
	_check(cached.size() >= 3 and worst < 0.00001, "a redraw works each point out once, the same as directly (%d points, worst %.7f m)" % [cached.size(), worst])
	bolt.free()


func _test_abilities() -> void:
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	shape.position.y = -0.5
	ground.add_child(shape)
	add_child(ground)
	var manager := _manager(false)
	_check(manager.ability_cues.has(&"Dash") and manager.ability_cues.has(&"Parry") and manager.ability_cues.has(&"HeavyAttack"),
		"the base cue set loads by default: dash, parry, heavy attack")
	var played: Array[VfxInstance] = []
	manager.cue_played.connect(func(instance: VfxInstance) -> void: played.append(instance))
	var pawn: Pawn = load("res://assets/scenes/pawn/pawn.tscn").instantiate()
	pawn.add_child(load("res://assets/scenes/samples/faction_abilities.tscn").instantiate())
	pawn.position = Vector3(0, 0.1, 0)
	add_child(pawn)
	await _ticks(5)
	var ai := pawn.controller_manager.ai_controller as AIController
	ai.press(&"dash")
	await _ticks(4)
	_check(_played(played, "ability_dash", pawn) != null, "a dash plays the dash effect")
	await _ticks(40)
	ai.hold(&"parry", true)
	await _ticks(4)
	_check(_played(played, "ability_parry", pawn) != null, "a parry plays its flash")
	var guard := _played(played, "ability_guard", pawn)
	_check(guard != null and guard.is_playing(), "and holds the guard")
	await _ticks(50)
	_check(guard != null and guard.is_playing(), "the guard holds while the button does")
	ai.hold(&"parry", false)
	await _ticks(8)
	_check(guard != null and not guard.is_playing(), "and is released when the guard ends")
	await _ticks(30)
	ai.press(&"secondary")
	await _ticks(4)
	var telegraph := _played(played, "ability_heavy_attack_telegraph", pawn)
	_check(telegraph != null, "a heavy attack plays its telegraph")
	_check(telegraph != null and not telegraph.cue.follows_source, "which stays on the ground where it started")
	var count := played.size()
	await _ticks(20)
	_check_equal(played.size(), count, "nothing plays twice while the abilities run on")
	# Tag cues: what GameplayCues sends (an ability's start cue, a clip marker's) plays the set's tag entry, from the action's start.
	_check(manager.tag_cues.has(&"cue.ability.bolt.cast"), "the base cue set maps the bolt's cast cue")
	_check(manager.tag_cues.has(&"cue.ability.eldritch_blast.cast"), "and the eldritch blast's")
	for scene in ["res://assets/vfx/eldritch/eldritch_blast_bolt.tscn", "res://assets/vfx/eldritch/eldritch_blast_hit.tscn"]:
		var made := (load(scene) as PackedScene).instantiate() if ResourceLoader.exists(scene) else null
		_check(made is VfxEffectComponent and ResourceLoader.exists(made.effect), "%s is an effect component with its effect" % scene.get_file())
		if made:
			made.free()
	var cast_at := TickDriver.tick - 2
	GameplayCues.fire(&"cue.ability.bolt.cast", pawn, [cast_at], {"started_at": cast_at})
	var cast := _played(played, "courier_missile_cast", pawn)
	_check(cast != null and cast.start_tick == cast_at, "a cue tag plays its effect, from the action's start tick")
	_check(cast != null and cast.cue.socket == &"palm_r", "the missile's cast is on the right palm")
	count = played.size()
	manager.play(cast.cue if cast else null, pawn, cast_at, null, hash(var_to_str([cast_at])))
	_check_equal(played.size(), count, "the same tag and key never plays twice")
	pawn.queue_free()
	GameMode.remove_module(manager)


func _played(played: Array[VfxInstance], effect: String, source: Node) -> VfxInstance:
	for instance in played:
		if instance.source == source and instance.cue.effect.get_file().begins_with(effect + "."):
			return instance
	return null


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
