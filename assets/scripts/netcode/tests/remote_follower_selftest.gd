## Written by Claude (claude-opus-5-5), 2026-12-05: headless self-test for the C++ RemoteFollower against its GDScript reference,
## TickStateComponent.follow_server_at. Two identical bodies get the same snapshots; one is placed by GDScript every tick, the other by
## the C++ follower. Every value is compared bit for bit after every tick: between snapshots, extrapolating, through hand-offs both
## ways (the follower lets go, GDScript places it for a tick, the follower takes it again; one of them while extrapolating), a reset,
## a longer let-go mid-stream, and a freed node. The bodies' Visuals are placed by VisualPlacement too, so the smoother's samples are
## compared as well. Exits 0 on success, 1 on failure.
extends SelfTest


## A body like a pawn: position, a velocity it isn't sent (owner_only), a yaw, a number and a list; its Visual in a VisualPlacement
## told it moved, as Pawn._on_network_interpolated does.
class Body extends Node3D:
	var velocity := Vector3.ZERO
	var yaw := 0.0
	var number := 0
	var tags: Array = []
	var hooked := 0
	var placement: Object = null
	var slot := -1
	var visual: Node3D = null

	func _on_network_interpolated() -> void:
		hooked += 1
		if placement and slot >= 0:
			placement.note_moved(slot, global_position, yaw)

	func get_visual_placement() -> Object:
		return placement

	func get_visual_slot() -> int:
		return slot


## A body whose root turns: "rotation:y", in the one transform write with its position.
class TurningBody extends Node3D:
	var velocity := Vector3.ZERO
	var hooked := 0

	func _on_network_interpolated() -> void:
		hooked += 1


const MISSING := TickStateComponent.MISSING

var _follower: Object = null


func _ready() -> void:
	print("--- Remote follower self-test ---")
	if not ClassDB.class_exists(&"RemoteFollower"):
		_check(false, "the navcore library has RemoteFollower (rebuild native/ with the editor closed)")
		_finish()
		return
	_follower = ClassDB.instantiate(&"RemoteFollower")
	await get_tree().process_frame # the tick driver and the components ready
	_test_twins()
	_test_extrapolating_without_velocity()
	_test_silent_holds()
	_test_setter_ends_following()
	_test_turning()
	_finish()


func _body() -> Body:
	var body := Body.new()
	var state := TickStateComponent.new()
	state.name = "TickState"
	state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER
	state.state_properties = ["position", "velocity owner_only", "yaw @angle_u16", "number", "tags"]
	state.follow_refresh_seconds = 0.2
	body.add_child(state)
	body.visual = Node3D.new()
	body.add_child(body.visual)
	body.placement = ClassDB.instantiate(&"VisualPlacement")
	add_child(body)
	body.slot = body.placement.add(body.visual, null, body.global_position, 0.0)
	return body


func _state(body: Node) -> TickStateComponent:
	return body.get_node(^"TickState")


# What the server would send on tick: moving along x with a wobble, turning through the wrap at PI, the number changing now and
# then, the list now and then. The velocity isn't sent (owner_only), so it's worked out from the positions.
func _snapshot(tick: int) -> Array:
	var t := float(tick)
	var tags: Array = ["a"] if (tick / 7) % 2 == 0 else ["a", "b"]
	return [Vector3(t * 0.25, sin(t * 0.3), cos(t * 0.11) * 3.0), MISSING, wrapf(3.0 + t * 0.05, -PI, PI), tick / 5, tags]


func _send(states: Array, tick: int) -> void:
	for state: TickStateComponent in states:
		state.receive_authoritative_values(tick, _snapshot(tick)) # each its own list, as each snapshot read makes


# One tick: the reference by GDScript; the other by the C++ follower, or by GDScript while the follower doesn't have it.
func _place(reference: Body, native: Body, render_tick: float, newest_snapshot_tick := -1) -> void:
	_state(reference).follow_server_at(render_tick, true, newest_snapshot_tick)
	reference._on_network_interpolated()
	for id in _follower.follow(render_tick, true, TickDriver.get_tick_dt(), newest_snapshot_tick):
		_state(native).note_native_dropped()
	if not _state(native).is_native_following():
		_state(native).follow_server_at(render_tick, true, newest_snapshot_tick)
		native._on_network_interpolated()
	for body: Body in [reference, native]:
		body.placement.place(int(render_tick), 0.5, 0.016, false)


func _same(reference: Body, native: Body) -> String:
	if reference.position != native.position:
		return "position %s vs %s" % [reference.position, native.position]
	if reference.velocity != native.velocity:
		return "velocity %s vs %s" % [reference.velocity, native.velocity]
	if reference.yaw != native.yaw:
		return "yaw %s vs %s" % [reference.yaw, native.yaw]
	if reference.number != native.number or reference.tags != native.tags:
		return "number or list"
	if reference.visual.global_transform != native.visual.global_transform:
		return "Visual %s vs %s" % [reference.visual.global_transform, native.visual.global_transform]
	return ""


func _begin(native: Body) -> bool:
	return _state(native).begin_native_follow(_follower, 1, native.placement, native.slot, &"yaw") # HOOK_PLACEMENT


func _test_twins() -> void:
	var reference := _body()
	var native := _body()
	var states := [_state(reference), _state(native)]
	var first_tick := 1000
	for tick in range(first_tick, first_tick + 4):
		_send(states, tick)
	_check(_begin(native), "the follower takes a body whose entries all have nodes")
	_check(_follower.get_count() == 1, "and follows it")
	var differences: Array[String] = []
	var extrapolated := 0
	var hand_offs := 0
	var hand_offs_extrapolating := 0
	var newest := first_tick + 3
	var render := float(first_tick) + 0.5
	var ended_mid_stream := false
	var taken_again := false
	var lists_alike := true
	for step in 240:
		# A snapshot every tick, but now and then 8 are held up and arrive together, so the render tick passes the newest and it
		# extrapolates until they come; now and then one arrives again late.
		var held := (step % 40) >= 30 and (step % 40) < 38
		if not held:
			while newest < first_tick + 3 + step + 1 + (2 if step >= 120 else 0):
				newest += 1
				_send(states, newest)
			if step % 23 == 0:
				_send(states, newest - 3) # late: the ring keeps the newer one
		if step == 120:
			for state: TickStateComponent in states:
				state.clear_authoritative_state() # a respawn: forgets everything
			newest += 2
			_send(states, newest)
			render = float(newest) - 2.5
		if step == 150:
			_state(native).end_native_follow() # let go of mid-stream (its owner took it): GDScript places it
			ended_mid_stream = _follower.get_count() == 0
		if step == 170:
			taken_again = _begin(native) # remote again
		render += 1.0
		var extrapolating := render > newest
		if extrapolating:
			extrapolated += 1
		# A hand-off every 13 ticks: the follower lets go, GDScript places it for a tick, the follower takes it again.
		var handing_off := step % 13 == 5 and _state(native).is_native_following()
		if handing_off:
			_state(native).end_native_follow()
			hand_offs += 1
			if extrapolating:
				hand_offs_extrapolating += 1
		_place(reference, native, render)
		if handing_off:
			_begin(native)
		var difference := _same(reference, native)
		if difference != "":
			differences.append("step %d (render %.1f): %s" % [step, render, difference])
		if _state(native).is_native_following():
			var id: int = _state(native)._native_follow_id
			var derived: Variant = _follower.get_derived_velocity(id)
			if derived != _state(reference)._derived_velocity:
				differences.append("step %d: derived velocity %s vs %s" % [step, derived, _state(reference)._derived_velocity])
	_check(differences.is_empty(), "twins: the C++ follower writes what follow_server_at writes, value for value, every tick%s" % (
			"" if differences.is_empty() else " (%d differ; first: %s)" % [differences.size(), differences[0]]))
	_check(extrapolated > 20, "twins: including ticks past the newest snapshot, extrapolated (%d)" % extrapolated)
	_check(hand_offs > 10 and hand_offs_extrapolating > 0, "twins: and hand-offs to GDScript for a tick and back (%d, %d of them while extrapolating), nothing jumping" % [hand_offs, hand_offs_extrapolating])
	_check(ended_mid_stream and taken_again, "twins: let go of mid-stream and taken again, the values stay the same as the reference's")
	# A body the follower places still gets every snapshot in GDScript's ring, which stays the reference.
	for slot in _state(native)._authoritative_ticks.size():
		lists_alike = lists_alike and _state(native)._authoritative_ticks[slot] == _state(reference)._authoritative_ticks[slot]
	_check(lists_alike, "twins: GDScript's ring is filled as before while the follower has it")
	# A node it writes freed: it lets go, and GDScript carries on.
	native.visual.free() # not written, so nothing changes...
	var placed_before: int = _follower.get_count()
	_place(reference, native, render + 1.0)
	_check(_follower.get_count() == placed_before, "a freed node it doesn't write changes nothing")
	_state(native).end_native_follow()
	_check(_follower.get_count() == 0 and not _state(native).is_native_following(), "end_native_follow lets go")
	reference.free()
	native.free()


# An entity not sent its velocity (owner_only) keeps moving at its last velocity when snapshots stop: worked out from the last two
# it received, tick-spaced (here 2 apart), not from the newest alone (which would hold it still). Both paths, bit for bit.
func _test_extrapolating_without_velocity() -> void:
	var reference := _body()
	var native := _body()
	var states := [_state(reference), _state(native)]
	var speed := Vector3(0.5, 0.0, 0.25) # metres a tick
	for tick in range(3000, 3010, 2): # every second tick
		for state: TickStateComponent in states:
			state.receive_authoritative_values(tick, [speed * float(tick - 3000), MISSING, 0.0, 1, []])
	_check(_begin(native), "no velocity sent: (the follower takes it)")
	var dt: float = TickDriver.get_tick_dt()
	var expected_velocity := speed / dt
	var all_same := true
	var kept_moving := true
	var last := Vector3.INF
	# The newest is 3008; draw past it for a few ticks, within the extrapolation cap.
	for step in 6:
		var render := 3008.0 + 0.5 + step
		_place(reference, native, render)
		all_same = all_same and _same(reference, native) == ""
		var expected := speed * 8.0 + Vector3(expected_velocity.x, 0.0, expected_velocity.z) * minf(render - 3008.0,
				float(TickDriver.seconds_to_ticks(_state(reference).extrapolation_cap_seconds))) * dt
		kept_moving = kept_moving and reference.position.is_equal_approx(expected) and reference.position != last
		last = reference.position
	_check(kept_moving and reference.velocity.is_equal_approx(expected_velocity),
			"no velocity sent: it keeps moving at its last velocity, from the last two snapshots (%s, %s)" % [reference.position, reference.velocity])
	_check(all_same, "no velocity sent: the C++ follower moves it the same, bit for bit")
	_state(native).end_native_follow()
	reference.free()
	native.free()


# Claude 2026-12-05 (N1 review): an entity not sent its velocity stops; the server then leaves it out of its snapshots as unchanged.
# Newer snapshots keep coming without it, so it holds where it stopped, with no velocity, in both paths, exactly. Snapshots lost
# altogether while it moves (the newest the client has is its own) still carry it on.
func _test_silent_holds() -> void:
	var reference := _body()
	var native := _body()
	var states := [_state(reference), _state(native)]
	var speed := Vector3(0.5, 0.0, 0.0)
	for tick in range(4000, 4010): # moving, then still from 4010: 4010 is its last snapshot
		for state: TickStateComponent in states:
			state.receive_authoritative_values(tick, [speed * float(tick - 4000), MISSING, 0.0, 1, []])
	for state: TickStateComponent in states:
		state.receive_authoritative_values(4010, [speed * 9.0, MISSING, 0.0, 1, []]) # stopped where it was at 4009
	_check(_begin(native), "silent: (the follower takes it)")
	var stopped_at := speed * 9.0
	var held := true
	var same := true
	for step in 8:
		var render := 4010.5 + step
		_place(reference, native, render, 4016 + step) # newer snapshots, without it
		held = held and reference.position == stopped_at and reference.velocity == Vector3.ZERO
		same = same and _same(reference, native) == ""
	_check(held, "silent: left out as unchanged after it stopped, it holds where it stopped, still (%s, %s)" % [reference.position, reference.velocity])
	_check(same, "silent: the C++ follower holds it the same, exactly")
	# Snapshots lost while it moves: the newest the client has is its own, so it carries on.
	for state: TickStateComponent in states:
		state.clear_authoritative_state()
		for tick in range(5000, 5006):
			state.receive_authoritative_values(tick, [speed * float(tick - 5000), MISSING, 0.0, 1, []])
	var moved := true
	var last := Vector3.INF
	same = true
	for step in 4:
		_place(reference, native, 5005.5 + step, 5005)
		moved = moved and reference.position != last and reference.position.x > speed.x * 5.0
		last = reference.position
		same = same and _same(reference, native) == ""
	_check(moved and same, "silent: but with snapshots lost while it moves, it carries on, in both paths alike")
	_state(native).end_native_follow()
	reference.free()
	native.free()


# Claude 2026-12-05 (N1 review): a setter the follower runs can end the entity's following (a role change) or free a node. The
# follower finishes its loop without touching what was removed, and GDScript has it from then on.
class Ending extends Node3D:
	var velocity := Vector3.ZERO
	var state: TickStateComponent = null
	var ends_at := 1 << 30
	var number := 0:
		set(value):
			number = value
			if value >= ends_at and state and state.is_native_following():
				state.end_native_follow() # as a role change mid-placement does


func _test_setter_ends_following() -> void:
	var bodies: Array[Ending] = []
	for i in 3:
		var body := Ending.new()
		var state := TickStateComponent.new()
		state.name = "TickState"
		state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER
		state.state_properties = ["position", "velocity", "number"]
		body.add_child(state)
		body.state = state
		add_child(body)
		bodies.append(body)
	for tick in range(6000, 6004):
		for body in bodies:
			body.state.receive_authoritative_values(tick, [Vector3(tick - 6000, 0, 0), Vector3.ZERO, tick - 6000])
	for body in bodies:
		body.state.begin_native_follow(_follower, 0, null, -1, &"")
	bodies[1].ends_at = 2 # the middle one's setter ends its following while it's being placed
	var count_before: int = _follower.get_count()
	_follower.follow(6002.5, true, TickDriver.get_tick_dt())
	_check(not bodies[1].state.is_native_following() and bodies[0].state.is_native_following() and bodies[2].state.is_native_following()
			and _follower.get_count() == count_before - 1,
			"a setter ending its following mid-placement: removed after the loop, the others placed (%d followed)" % _follower.get_count())
	_check(bodies[0].position == Vector3(2.5, 0, 0) and bodies[2].position == Vector3(2.5, 0, 0), "and the others are placed as usual")
	_follower.follow(6002.5, true, TickDriver.get_tick_dt()) # its slot is free again; nothing reads it
	_check(_follower.get_count() == count_before - 1, "and the next placement goes on without it")
	for body in bodies:
		body.state.end_native_follow()
		body.free()


func _test_turning() -> void:
	var bodies: Array[TurningBody] = []
	for i in 2:
		var body := TurningBody.new()
		var state := TickStateComponent.new()
		state.name = "TickState"
		state.rollback_mode = TickStateComponent.RollbackMode.FOLLOW_SERVER
		state.state_properties = ["position", "velocity", ":rotation:y @angle_u16"]
		body.add_child(state)
		add_child(body)
		body.scale = Vector3(2, 2, 2)
		body.rotation = Vector3(0.3, 0.0, -0.2) # pitched and rolled: only y is written
		bodies.append(body)
	var states := [_state(bodies[0]), _state(bodies[1])]
	for tick in range(2000, 2003):
		for state: TickStateComponent in states:
			state.receive_authoritative_values(tick, [Vector3(tick - 2000, 0, 0), Vector3(60, 0, 0), wrapf(tick * 0.1, -PI, PI)])
	_check(states[1].begin_native_follow(_follower, 2, null, -1, &""), "a turning body is followed too") # HOOK_CALL
	var all_same := true
	for step in 30:
		var tick := 2003 + step
		for state: TickStateComponent in states:
			state.receive_authoritative_values(tick, [Vector3(tick - 2000, 0, 0), Vector3(60, 0, 0), wrapf(tick * 0.1, -PI, PI)])
		var render := float(tick) - 1.5
		states[0].follow_server_at(render, true)
		bodies[0]._on_network_interpolated()
		_follower.follow(render, true, TickDriver.get_tick_dt())
		all_same = all_same and bodies[0].position == bodies[1].position and bodies[0].rotation == bodies[1].rotation \
				and bodies[0].scale == bodies[1].scale and bodies[0].transform == bodies[1].transform
	_check(all_same and bodies[0].hooked == bodies[1].hooked and is_equal_approx(bodies[1].rotation.x, 0.3) and is_equal_approx(bodies[1].rotation.z, -0.2),
			"a turning root, pitched and rolled: the same position, rotation, scale and transform as GDScript, exactly")
	states[1].end_native_follow()
	for body in bodies:
		body.free()
