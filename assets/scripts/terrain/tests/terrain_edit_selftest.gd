## Written by Claude (claude-opus-5-5), 2026-11-07: headless self-test for TerrainEditLog, and for bodies staying above raised ground.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/terrain/tests/terrain_edit_selftest.tscn"
extends SelfTest # Claude 2026-11-16 (wider audit): _check and _failures come from tests/SelfTest.gd now

const KEY_A := Vector2i(0, 0)
const KEY_B := Vector2i(1, 0)
# A patch right on the border between chunks A and B, which are 32 m wide.
const ON_BORDER := Vector3(32.0, 0.0, 16.0)


func _ready() -> void:
	print("--- TerrainGenerator edit log self-test ---")
	_test_surviving_an_unload()
	_test_border_with_an_unbuilt_chunk()
	_test_same_result_in_any_order()
	_test_smooth_lighting()
	await _test_no_module()
	await _test_deleted_module()
	await _test_collision_after_reload()
	_test_bytes()
	_test_incoming_edit_during_a_build() # Claude 2026-11-07
	await _test_from_bytes_rebuilds()
	await _test_rebuilds_on_ticks() # Claude 2026-12-10
	_test_generate_clears_it()
	await _test_with_streaming()
	await _test_bodies_stay_above()
	_test_long_edit_lists()
	_test_save_file() # Claude 2026-11-09
	_measure()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_surviving_an_unload() -> void:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.load_chunk(KEY_A)
	terrain.edit(Vector3(16.0, 0.0, 16.0), 24.0, 5.0)
	var edited: PackedVector3Array = terrain._points[KEY_A].duplicate()
	_check(edit_log.get_edit_count() == 1, "an edit is recorded")
	terrain.unload_chunk(KEY_A)
	_check(not terrain._warned_about_lost_edits, "unloading doesn't warn, because the edit is safe")
	terrain.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] == edited, "and loading the chunk again gives the edited ground exactly")
	var plain := _make_terrain()
	plain.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] != plain._points[KEY_A], "(which isn't the default ground)")

	# Built in steps, the way ChunkStreamer does it.
	terrain.unload_chunk(KEY_A)
	while not terrain.build_chunk_step(KEY_A):
		pass
	_check(terrain._points[KEY_A] == edited, "and building it in steps gives the same")
	var mesh_vertices: PackedVector3Array = terrain._mesh_nodes[KEY_A].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check(mesh_vertices == terrain._chunk_triangles(KEY_A), "and its mesh has the edit")
	plain.free()
	terrain.free()


func _test_border_with_an_unbuilt_chunk() -> void:
	var terrain := _make_terrain()
	_add_log(terrain)
	terrain.load_chunk(KEY_A)
	terrain.edit(ON_BORDER, 16.0, 6.0)
	terrain.load_chunk(KEY_B)
	_check(_shared_border_matches(terrain), "a neighbour built after an edit on the border matches it exactly, with no step")
	terrain.unload_chunk(KEY_A)
	terrain.load_chunk(KEY_A)
	_check(_shared_border_matches(terrain), "and so does one rebuilt later")

	# A chunk nobody had built yet when the edit landed.
	var far := Vector3(320.0, 0.0, 320.0)
	var far_key := terrain.chunk_of(far)
	terrain.edit(far, 8.0, 5.0)
	terrain.load_chunk(far_key)
	var fresh := _make_terrain()
	fresh.load_chunk(far_key)
	_check(terrain._points[far_key] != fresh._points[far_key], "an edit on a chunk that isn't built is there when it's built")
	fresh.free()
	terrain.free()


func _test_same_result_in_any_order() -> void:
	var edits := [[ON_BORDER, 16.0, 6.0], [Vector3(30.0, 0.0, 20.0), 9.0, -3.0], [Vector3(5.0, 0.0, 5.0), 12.0, 2.0], [Vector3(40.0, 0.0, 30.0), 20.0, 1.5]]
	var everything := _make_terrain()
	_add_log(everything)
	everything.load_chunk(KEY_A)
	everything.load_chunk(KEY_B)
	for one: Array in edits:
		everything.edit(one[0], one[1], one[2])

	var later := _make_terrain()
	_add_log(later)
	for one: Array in edits:
		later.edit(one[0], one[1], one[2])
	later.load_chunk(KEY_B)
	later.load_chunk(KEY_A)
	_check(later._points[KEY_A] == everything._points[KEY_A] and later._points[KEY_B] == everything._points[KEY_B], "chunks built after all the edits exactly match ones that were there for them")

	var between := _make_terrain()
	_add_log(between)
	between.load_chunk(KEY_B)
	between.edit(edits[0][0], edits[0][1], edits[0][2])
	between.edit(edits[1][0], edits[1][1], edits[1][2])
	between.unload_chunk(KEY_B)
	between.load_chunk(KEY_A)
	between.edit(edits[2][0], edits[2][1], edits[2][2])
	between.load_chunk(KEY_B)
	between.edit(edits[3][0], edits[3][1], edits[3][2])
	_check(between._points[KEY_A] == everything._points[KEY_A] and between._points[KEY_B] == everything._points[KEY_B], "and so do chunks coming and going in between")
	everything.free()
	later.free()
	between.free()


func _test_smooth_lighting() -> void:
	var terrain := _make_terrain()
	terrain.smooth_shading = true
	_add_log(terrain)
	terrain.load_chunk(KEY_A)
	terrain.edit(Vector3(33.0, 0.0, 16.0), 6.0, 6.0)
	terrain._rebuild_mesh(KEY_A)
	var alone: Vector3 = terrain._smooth_normal(terrain.chunk_resolution, 2)
	terrain.load_chunk(KEY_B)
	var together: Vector3 = terrain._smooth_normal(terrain.chunk_resolution, 2)
	_check(alone.is_equal_approx(together), "smooth lighting at a border allows for edits on a neighbour that isn't built")
	terrain.free()


func _test_no_module() -> void:
	var terrain := _make_terrain()
	terrain.load_chunk(KEY_A)
	var default_points: PackedVector3Array = terrain._points[KEY_A].duplicate()
	terrain.edit(Vector3(16.0, 0.0, 16.0), 24.0, 5.0)
	_check(terrain._points[KEY_A] != default_points, "with no module, an edit still works")
	terrain.unload_chunk(KEY_A)
	_check(terrain._warned_about_lost_edits, "and unloading warns that it's lost")
	terrain.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] == default_points, "and the ground goes back to default")
	terrain.free()
	await get_tree().process_frame


func _test_deleted_module() -> void:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.load_chunk(KEY_A)
	terrain.load_chunk(KEY_B)
	terrain.load_chunk(Vector2i(5, 5))
	var default_a: PackedVector3Array = terrain._points[KEY_A].duplicate()
	var default_b: PackedVector3Array = terrain._points[KEY_B].duplicate()
	var untouched: PackedVector3Array = terrain._points[Vector2i(5, 5)]
	terrain.edit(ON_BORDER, 16.0, 6.0)
	_check(terrain._points[KEY_A] != default_a, "(the ground is edited)")
	edit_log.free()
	await get_tree().process_frame
	terrain.finish_rebuilds()
	_check(terrain._points[KEY_A] == default_a and terrain._points[KEY_B] == default_b, "deleting the module brings back the default ground")
	_check(terrain._points[Vector2i(5, 5)] == untouched, "and leaves other chunks alone")
	var vertices: PackedVector3Array = terrain._mesh_nodes[KEY_A].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check(vertices == terrain._chunk_triangles(KEY_A), "including their meshes")
	terrain.edit(ON_BORDER, 16.0, 6.0)
	_check(terrain._points[KEY_A] != default_a, "and edits still work with no module")
	terrain.free()

	# The terrain leaving the scene isn't the same thing: its edits are still wanted when it comes back.
	var moving := _make_terrain()
	_add_log(moving)
	moving.load_chunk(KEY_A)
	moving.edit(Vector3(16.0, 0.0, 16.0), 24.0, 5.0)
	var edited: PackedVector3Array = moving._points[KEY_A].duplicate()
	remove_child(moving)
	add_child(moving)
	await get_tree().process_frame
	moving.finish_rebuilds()
	_check(moving._points[KEY_A] == edited, "a terrain leaving the scene and coming back keeps its edits")
	moving.free()


func _test_collision_after_reload() -> void:
	var terrain := _make_terrain()
	terrain.build_collision = true
	_add_log(terrain)
	terrain.load_chunk(KEY_A)
	terrain.edit(Vector3(16.0, 0.0, 16.0), 24.0, 8.0)
	terrain.unload_chunk(KEY_A)
	terrain.load_chunk(KEY_A)
	await _physics_frames(3)
	var from := Vector3(16.0, 100.0, 16.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 300.0)
	var hit := terrain.get_world_3d().direct_space_state.intersect_ray(query)
	_check(not hit.is_empty() and absf(hit.position.y - terrain.height_at(16.0, 16.0)) < 0.01, "a reloaded chunk's collision has the edit")
	terrain.free()


func _test_bytes() -> void:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.edit(ON_BORDER, 16.0, 6.0)
	terrain.edit(Vector3(5.0, 0.0, 5.0), 3.0, -1.0)
	var bytes := edit_log.to_bytes()
	_check(bytes.size() == 9 + 2 * TerrainEditLog.BYTES_PER_EDIT, "an edit takes %d bytes" % TerrainEditLog.BYTES_PER_EDIT)

	var other := _make_terrain()
	var other_log := _add_log(other)
	_check(other_log.from_bytes(bytes), "a log loads from bytes")
	_check(other_log.get_edit_count() == 2, "with its edits")
	terrain.load_chunk(KEY_A)
	other.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] == other._points[KEY_A], "and gives exactly the same ground")

	# One edit by itself, the way the network sends them.
	var third := _make_terrain()
	var third_log := _add_log(third)
	_check(third_log.record_from_bytes(edit_log.edit_as_bytes(0)) == 0 and third_log.record_from_bytes(edit_log.edit_as_bytes(1)) == 1, "edits can arrive one at a time")
	third.load_chunk(KEY_A)
	_check(third._points[KEY_A] == terrain._points[KEY_A], "with the same result")
	_check(third_log.record_from_bytes(PackedByteArray([1, 2, 3])) == -1, "a broken single edit is refused")

	for broken: PackedByteArray in [PackedByteArray(), PackedByteArray([1, 2, 3]), bytes.slice(0, bytes.size() - 1), _with_nonsense_in_it(bytes)]:
		_check(not other_log.from_bytes(broken), "broken data is refused (%d bytes)" % broken.size())
	var wrong_version := bytes.duplicate()
	wrong_version[0] = 200
	_check(not other_log.from_bytes(wrong_version), "so is a different format version")
	# Claude 2026-11-07, from the audit of 6df1464: this used to accept a count of 2 or 0. A refused log must change nothing at all.
	_check(other_log.to_bytes() == bytes, "a refused log leaves the old one exactly as it was")
	var ground_before: PackedVector3Array = other._points[KEY_A].duplicate()
	_check(not other_log.from_bytes(_with_nonsense_in_it(bytes)), "(a correctly sized log with a negative radius in it is refused)")
	other.finish_rebuilds()
	_check(other_log.to_bytes() == bytes and other._points[KEY_A] == ground_before, "and leaves the log and the ground as they were")

	var different := _make_terrain()
	different.noise_seed = 999
	var different_log := _add_log(different)
	_check(not different_log.from_bytes(bytes), "and so are edits made for different ground")
	_check(different_log.get_edit_count() == 0, "(so the world stays at its default)")
	# Claude 2026-11-16: a new generator_version means different ground too, though every setting is the same.
	var newer := _make_terrain()
	newer.generator_version = 2
	var newer_log := _add_log(newer)
	_check(not newer_log.from_bytes(bytes), "and edits made for an older generator_version, with every setting the same")
	newer.free()
	terrain.free()
	other.free()
	third.free()
	different.free()


## Claude 2026-11-07, from the audit of 6df1464: an edit arriving from the server while a chunk is half built is applied once, whatever
## stage the build is at. The result must match the chunk built again from scratch with the same log.
func _test_incoming_edit_during_a_build() -> void:
	var server := _make_terrain()
	var server_log := _add_log(server)
	server.edit(Vector3(16.0, 0.0, 16.0), 20.0, 5.0)
	var edit_bytes := server_log.edit_as_bytes(0)
	var worst := 0.0
	var stages_tried := 0
	for steps_before in 40: # every stage, from just started to almost announced
		var client := _make_terrain()
		var client_log := _add_log(client)
		var finished := false
		for i in steps_before:
			if client.build_chunk_step(KEY_A):
				finished = true
				break
		if finished:
			client.free()
			break
		stages_tried += 1
		client_log._receive_edit(edit_bytes)
		client.load_chunk(KEY_A) # anything still unfinished
		var live: PackedVector3Array = client._points[KEY_A].duplicate()
		client.unload_chunk(KEY_A)
		client.load_chunk(KEY_A)
		for p in live.size():
			worst = maxf(worst, absf(live[p].y - client._points[KEY_A][p].y))
		client.free()
	_check(stages_tried > 5, "(an edit arrived at %d different points in a chunk's build)" % stages_tried)
	_check(worst < 0.0001, "an edit arriving mid-build is applied exactly once (worst difference %.4f m)" % worst)
	_check(_client_log_refuses_garbage(), "a broken edit from the server is refused, and changes nothing")
	server.free()


func _client_log_refuses_garbage() -> bool:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.load_chunk(KEY_A)
	var before: PackedVector3Array = terrain._points[KEY_A].duplicate()
	var refused := edit_log._receive_edit(PackedByteArray([1, 2, 3])) == -1
	var same: bool = edit_log.get_edit_count() == 0 and terrain._points[KEY_A] == before
	terrain.free()
	return refused and same


func _with_nonsense_in_it(bytes: PackedByteArray) -> PackedByteArray:
	var copy := bytes.duplicate()
	# The first edit's radius, as a negative number.
	copy.encode_float(9 + 8, -5.0)
	return copy


func _test_from_bytes_rebuilds() -> void:
	var source := _make_terrain()
	var source_log := _add_log(source)
	source.edit(ON_BORDER, 16.0, 6.0)
	var late := _make_terrain()
	var late_log := _add_log(late)
	late.load_chunk(KEY_A)
	var before: PackedVector3Array = late._points[KEY_A].duplicate()
	late_log.from_bytes(source_log.to_bytes())
	await get_tree().process_frame
	late.finish_rebuilds()
	_check(late._points[KEY_A] != before, "loading a log changes chunks that are already built, as a late joiner needs")
	source.load_chunk(KEY_A)
	_check(late._points[KEY_A] == source._points[KEY_A], "to exactly the right ground")
	source.free()
	late.free()


func _test_generate_clears_it() -> void:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.edit(ON_BORDER, 16.0, 6.0)
	terrain.generate()
	_check(edit_log.get_edit_count() == 0, "generate() starts again from nothing, as it says")
	terrain.free()


func _test_with_streaming() -> void:
	var terrain := _make_terrain()
	_add_log(terrain)
	var streamer := ChunkStreamer.new()
	streamer.terrain = terrain
	streamer.refresh_seconds = 0.0
	streamer.unload_margin = 0.0
	add_child(streamer)
	var source := StreamingSource.new()
	source.load_distance = 8.0
	source.position = Vector3(16.0, 0.0, 16.0)
	add_child(source)
	await _until_done(streamer)
	terrain.edit(Vector3(16.0, 0.0, 16.0), 24.0, 5.0)
	var edited := terrain.height_at(16.0, 16.0)
	source.position = Vector3(500.0, 0.0, 500.0)
	await _until_done(streamer)
	_check(not terrain.has_chunk(KEY_A), "(the source walks away, and the edited chunk unloads)")
	source.position = Vector3(16.0, 0.0, 16.0)
	await _until_done(streamer)
	_check(is_equal_approx(terrain.height_at(16.0, 16.0), edited), "and coming back, the edit is still there")
	source.free()
	streamer.free()
	terrain.free()


func _test_bodies_stay_above() -> void:
	var terrain := _make_terrain()
	terrain.chunk_resolution = 16
	terrain.build_collision = true
	terrain.load_chunk(KEY_A)
	await _physics_frames(3)
	var spot := Vector2(16.0, 16.0)
	var ground := terrain.height_at(spot.x, spot.y)
	var body := Node3D.new()
	body.position = Vector3(spot.x, ground, spot.y)
	body.add_to_group(TerrainBodyLifter.GROUP)
	add_child(body)
	var stranger := Node3D.new()
	stranger.position = Vector3(spot.x, ground, spot.y)
	add_child(stranger)
	var above := Node3D.new()
	above.position = Vector3(spot.x, ground + 50.0, spot.y)
	above.add_to_group(TerrainBodyLifter.GROUP)
	add_child(above)
	var far := Node3D.new()
	far.position = Vector3(spot.x + 8.0, -20.0, spot.y)
	far.add_to_group(TerrainBodyLifter.GROUP)
	add_child(far)

	# Claude 2026-11-07: an optional module now. Without it, the terrain moves nothing.
	terrain.edit(Vector3(spot.x, 0.0, spot.y), 2.0, 0.5)
	_check(is_equal_approx(body.position.y, ground), "with no lifter, nothing is moved")
	ground = terrain.height_at(spot.x, spot.y)
	body.position.y = ground
	stranger.position.y = ground
	above.position.y = ground + 50.0
	var lifter := TerrainBodyLifter.new()
	terrain.add_child(lifter)

	terrain.edit(Vector3(spot.x, 0.0, spot.y), 2.0, 6.0)
	var raised := terrain.height_at(spot.x, spot.y)
	_check(raised > ground + 1.0, "(the ground rose %.1f m)" % (raised - ground))
	_check(is_equal_approx(body.position.y, raised), "a body under raised ground is moved onto it")
	_check(is_equal_approx(stranger.position.y, ground), "one that isn't in the group is left alone")
	_check(is_equal_approx(above.position.y, ground + 50.0), "one well above it is left alone")
	_check(is_equal_approx(far.position.y, -20.0), "and so is one outside the patch")

	var before := body.position.y
	terrain.edit(Vector3(spot.x, 0.0, spot.y), 8.0, -3.0)
	_check(is_equal_approx(body.position.y, before), "digging doesn't move anything, so a body just falls into the hole")
	body.free()
	stranger.free()
	above.free()
	far.free()
	terrain.free()


func _test_long_edit_lists() -> void:
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	for i in 100:
		terrain.edit(Vector3(16.0, 0.0, 16.0), 8.0, 0.1)
	var steps := 1
	while not terrain.build_chunk_step(KEY_A):
		steps += 1
	_check(steps >= 100 / TerrainGenerator.EDITS_PER_STEP, "a chunk with 100 edits spreads them across steps (%d steps)" % steps)
	var direct := _make_terrain()
	var direct_log := _add_log(direct)
	direct_log.from_bytes(edit_log.to_bytes())
	direct.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] == direct._points[KEY_A], "with the same result")
	terrain.free()
	direct.free()


## Not a pass or fail, just numbers.
func _measure() -> void:
	var terrain := TerrainGenerator.new()
	terrain.build_on_start = false
	terrain.build_collision = false
	add_child(terrain)
	var edit_log := _add_log(terrain)
	for edits_on_chunk: int in [0, 10, 100, 1000]:
		edit_log.clear()
		var pick := RandomNumberGenerator.new()
		pick.seed = 7
		for i in edits_on_chunk:
			edit_log.record(pick.randf_range(0.0, 128.0), pick.randf_range(0.0, 128.0), 6.0, 0.1)
		terrain.unload_chunk(KEY_A)
		var started := Time.get_ticks_usec()
		terrain.load_chunk(KEY_A)
		print("        building a 128 m chunk with %d edits on it: %.2f ms, log %d KB" % [edits_on_chunk, (Time.get_ticks_usec() - started) / 1000.0, edit_log.to_bytes().size() / 1024])
	terrain.free()


# --- Helpers ---


# Claude 2026-12-10 (determinism): with the tick driver running, edit-log rebuilds (points, collision, nav) happen only before ticks,
# max_rebuilds_per_tick at a time, in chunk order, however many frames pass between ticks; without it, one a frame. A stand-in
# driver sends the ticks, so the test decides exactly when they happen.
func _test_rebuilds_on_ticks() -> void:
	var fake_script := GDScript.new()
	fake_script.source_code = "extends Node\nsignal before_tick(dt: float, tick: int)\nvar active := true\n"
	fake_script.reload()
	var fake: Node = fake_script.new()
	add_child(fake)
	var terrain := _make_terrain()
	terrain.build_collision = true
	var edit_log := _add_log(terrain) # the log drives the rebuilds on ticks
	edit_log.max_rebuilds_per_tick = 2
	if edit_log._driver and edit_log._driver.before_tick.is_connected(edit_log._on_before_tick):
		edit_log._driver.before_tick.disconnect(edit_log._on_before_tick)
	edit_log._driver = fake
	fake.before_tick.connect(edit_log._on_before_tick)
	_check(terrain.rebuilds_wait_for_ticks.is_valid(), "the log makes the terrain's rebuilds wait for ticks")
	var keys: Array[Vector2i] = [Vector2i(5, 5), KEY_B, Vector2i(-1, 3), KEY_A]
	for key in keys:
		terrain.load_chunk(key)
	var rebuilt: Array[Vector2i] = []
	terrain.collision_built.connect(func(chunk: Vector2i, _node: CollisionShape3D) -> void: rebuilt.append(chunk))

	terrain.rebuild_chunks_for_log(keys)
	for i in 5:
		await get_tree().process_frame
	_check(rebuilt.is_empty(), "with the tick driver, frames don't rebuild chunks (%d did)" % rebuilt.size())
	fake.before_tick.emit(1.0 / 60.0, 1)
	_check(Array(rebuilt) == [Vector2i(-1, 3), KEY_A], "a tick rebuilds max_rebuilds_per_tick, in chunk order (%s)" % [rebuilt])
	await get_tree().process_frame
	fake.before_tick.emit(1.0 / 60.0, 2)
	_check(Array(rebuilt) == [Vector2i(-1, 3), KEY_A, KEY_B, Vector2i(5, 5)], "and the next tick the rest (%s)" % [rebuilt])

	# Without the driver running, one a frame, as before.
	fake.active = false
	rebuilt.clear()
	terrain.rebuild_chunks_for_log(keys)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(rebuilt.size() >= 1 and rebuilt.size() <= 2 and rebuilt[0] == Vector2i(-1, 3), "with the driver stopped, frames rebuild one at a time (%s)" % [rebuilt])
	terrain.finish_rebuilds()
	_check(rebuilt.size() == 4, "finish_rebuilds does the rest (%d)" % rebuilt.size())
	terrain.free()
	fake.free()


func _make_terrain() -> TerrainGenerator:
	var terrain := TerrainGenerator.new()
	terrain.name = "Terrain"
	terrain.build_on_start = false
	terrain.chunk_size = 32.0
	terrain.chunk_resolution = 8
	terrain.build_collision = false
	add_child(terrain)
	return terrain


func _add_log(terrain: TerrainGenerator) -> TerrainEditLog:
	var edit_log := TerrainEditLog.new()
	terrain.add_child(edit_log)
	return edit_log


## The last row of points across chunk A, against the first row of chunk B.
func _shared_border_matches(terrain: TerrainGenerator) -> bool:
	var a: PackedVector3Array = terrain._points[KEY_A]
	var b: PackedVector3Array = terrain._points[KEY_B]
	var n: int = terrain._points_per_edge()
	for row in n:
		if a[n - 1 + row * n] != b[row * n]:
			return false
	return true


func _until_done(streamer: ChunkStreamer) -> void:
	# Claude 2026-11-22: ticks, not drawn frames: with the tick driver running, the streamer refreshes and lands chunks on ticks.
	await get_tree().physics_frame
	await get_tree().physics_frame
	for i in 3000:
		var stats := streamer.get_stats()
		if stats.queued == 0 and stats.unload_queued == 0:
			return
		await get_tree().physics_frame
	_check(false, "the streamer finished within the time limit")


func _physics_frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# Claude 2026-11-09, step 11: saving the log to a file and loading it back.
func _test_save_file() -> void:
	var path := "user://terrain_edit_selftest.tedits"
	_remove_save(path)
	var terrain := _make_terrain()
	var edit_log := _add_log(terrain)
	terrain.edit(ON_BORDER, 16.0, 6.0)
	terrain.edit(Vector3(5.0, 0.0, 5.0), 3.0, -1.0)
	_check(edit_log.save_to_file(path) == OK and FileAccess.file_exists(path), "save_to_file writes the edits to a file")
	_check(not FileAccess.file_exists(path + ".tmp"), "through a temporary file that's renamed away")
	var other := _make_terrain()
	var other_log := _add_log(other)
	_check(other_log.load_from_file(path) and other_log.get_edit_count() == 2, "load_from_file reads them back")
	terrain.load_chunk(KEY_A)
	other.load_chunk(KEY_A)
	_check(terrain._points[KEY_A] == other._points[KEY_A], "and gives exactly the same ground")
	_check(not other_log.load_from_file("user://no_such_file.tedits"), "a missing file is refused")
	var junk := FileAccess.open(path + ".junk", FileAccess.WRITE)
	junk.store_buffer(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]))
	junk.close()
	_check(not other_log.load_from_file(path + ".junk") and other_log.get_edit_count() == 2, "a file that isn't a terrain edits file is refused, and nothing changes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path + ".junk"))
	var different := _make_terrain()
	different.noise_seed = 999
	var different_log := _add_log(different)
	_check(not different_log.load_from_file(path), "edits saved for different ground are refused")
	# An interrupted save: only the temporary file is there.
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".tmp"))
	var recovered := _make_terrain()
	var recovered_log := _add_log(recovered)
	_check(recovered_log.load_from_file(path) and recovered_log.get_edit_count() == 2, "after an interrupted save, the temporary file is loaded instead")
	_remove_save(path)
	terrain.free()
	other.free()
	different.free()
	recovered.free()

	# The settings, with no code: save when leaving the tree, load when entering.
	var first := _make_terrain()
	var auto_log := TerrainEditLog.new()
	auto_log.save_path = path
	first.add_child(auto_log)
	first.edit(Vector3(5.0, 0.0, 5.0), 3.0, 2.0)
	first.free() # the log leaves the tree, and saves
	_check(FileAccess.file_exists(path), "save_path: the log saves itself when it leaves the tree")
	var second := _make_terrain()
	var second_log := TerrainEditLog.new()
	second_log.save_path = path
	second.add_child(second_log)
	_check(second_log.get_edit_count() == 1, "and load_on_start loads it when a log with that save_path enters the tree")
	second_log.save_path = "" # so freeing it doesn't save again
	second.free()
	# Claude 2026-11-16 (wider audit): a file the log refused to load (made for other ground) isn't saved over when it leaves.
	var size_before := FileAccess.get_file_as_bytes(path).size()
	var other_ground := _make_terrain()
	other_ground.noise_seed = 999
	var refusing_log := TerrainEditLog.new()
	refusing_log.save_path = path
	other_ground.add_child(refusing_log)
	_check(refusing_log.get_edit_count() == 0, "(edits saved for different ground aren't loaded on start)")
	other_ground.edit(Vector3(5.0, 0.0, 5.0), 3.0, 2.0)
	other_ground.edit(Vector3(9.0, 0.0, 5.0), 3.0, 2.0)
	other_ground.free()
	_check(FileAccess.get_file_as_bytes(path).size() == size_before, "a save file the log refused to load isn't saved over when it leaves the tree")
	# An empty log still has something to tell a late joiner: that there are no edits.
	var empty_ground := _make_terrain()
	var empty_log := _add_log(empty_ground)
	_check(empty_log._catch_up_message().size() > 1, "an empty log still sends itself to a late joiner, so the joiner drops edits of its own")
	empty_ground.free()
	_remove_save(path)


func _remove_save(path: String) -> void:
	for each in [path, path + ".tmp"]:
		if FileAccess.file_exists(each):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(each))
