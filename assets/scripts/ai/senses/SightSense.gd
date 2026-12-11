# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## Sight, for basic stealth: fills awareness of other-team pawns it can see, faster when they're close and in front.
##
## A child of the pawn's [AISensingManager]. For each other-team pawn it checks, on a full pass or a refresh:
## [codeblock]
## if there's no line of sight: no gain
## gain = fill_rate × ticks_since_last_check × distance_factor × angle_factor × the target's detectability (its stat)
## [/codeblock]
## Ticks since the last check (capped at [member max_gain_ticks]) make the checking rate not matter; the distance factor is 1 inside
## [member near_range] and falls to 0 at [member sight_range]; the angle factor is 1 in the central cone, [member periphery_multiplier]
## in the periphery, 0 outside. Line of sight is one ray from the eyes to the target, blocked only by [member sight_blocking_mask]. The
## eyes face where the AI is looking, else the way the body faces (where the player looks while one has the pawn). What it saw goes to
## memory as an [AIStimulusBatch]: a seen target gains that much awareness and as much certainty; a checked target it didn't see is
## a miss. With the navcore C++ library, the sensing job works out each candidate's visibility and, against [SightGeometryFeeder]'s
## geometry, its line of sight on worker threads; this takes the job's numbers ([code]take_sight_results[/code]). Without it, or on a
## refresh (only the current target), the same rule runs here: this is the GDScript twin of C++'s [code]ai_sight_rules.h[/code].
## Design: pawn spec 10.4, scaling spec step 4; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Stimuli".
class_name SightSense
extends AISenseBase

## Awareness a fully visible target adds per tick: 1/30 fills it in 30 ticks, half a second. Per tick at 60 a second; at another rate
## it's converted to fill at the same speed.
@export_range(0.0, 1.0, 0.001, "or_greater") var fill_rate := 1.0 / 30.0:
	set(value):
		fill_rate = value
		_settings_dirty = true
## Inside this distance, in metres, distance doesn't weaken sight at all.
@export_range(0.0, 200.0, 0.5, "or_greater") var near_range := 8.0:
	set(value):
		near_range = value
		_settings_dirty = true
## Beyond this distance, in metres, nothing is seen.
@export_range(0.0, 500.0, 0.5, "or_greater") var sight_range := 25.0:
	set(value):
		sight_range = value
		_settings_dirty = true
## The width of the central cone, in degrees, where sight is at full strength.
@export_range(0.0, 360.0, 1.0) var central_cone_degrees := 90.0:
	set(value):
		central_cone_degrees = value
		_settings_dirty = true
## The width of everything it can see, in degrees, the central cone included. The part outside the central cone is the periphery.
@export_range(0.0, 360.0, 1.0) var periphery_degrees := 160.0:
	set(value):
		periphery_degrees = value
		_settings_dirty = true
## How strongly the periphery sees, compared with the central cone.
@export_range(0.0, 1.0, 0.01) var periphery_multiplier := 0.3:
	set(value):
		periphery_multiplier = value
		_settings_dirty = true
## The most ticks one check can count, so a long gap doesn't give a huge gain at once.
@export_range(1, 600, 1, "or_greater") var max_gain_ticks := 30:
	set(value):
		max_gain_ticks = value
		_settings_dirty = true
## The height on the target the ray aims at, in metres above its feet: about the chest.
@export var target_height := 1.0:
	set(value):
		target_height = value
		_settings_dirty = true
## Physics layers that block sight. The world, layer 1, by default.
@export_flags_3d_physics var sight_blocking_mask := 1:
	set(value):
		sight_blocking_mask = value
		_settings_dirty = true

# Reused for every ray, so checks create no new objects.
var _ray := PhysicsRayQueryParameters3D.new()
# The settings handed to the sensing job, in the order it takes them (fill rate, near range, sight range, the cones' cosines,
# periphery multiplier, max gain ticks, eye height, target height, blocking mask, sense interval). Filled again only when a setting or
# the match's tick rate changes. The checks here read them too.
var _settings := PackedFloat64Array()
var _settings_dirty := true
var _settings_rate := -1 # the tick rate they were filled at
var _one_target: Array = [null] # reused for a refresh's single check
var _batch := AIStimulusBatch.new() # reused for every pass


## Its [member sight_range].
func get_range() -> float:
	return sight_range


## [constant AISenseBase.BatchKind.SIGHT] for a SightSense itself; [constant AISenseBase.BatchKind.NONE] for a subclass.
func batch_kind() -> AISenseBase.BatchKind:
	return AISenseBase.BatchKind.SIGHT if get_script() == SightSense else AISenseBase.BatchKind.NONE


## Its settings in the sensing job's order, for the AI batcher's call ([AISenseBatch]), as a pass reads them.
func batch_settings() -> PackedFloat64Array:
	return _settings_now()


## Which way the eyes face now, as a yaw (a refresh's, for the AI batcher's call): the player's look, else where the AI was told to
## look, else the body's.
func eye_yaw() -> float:
	return _eye_yaw()


## Checks every candidate here, with this sense's rule, and hands memory what it saw.
func full_pass(candidates: Array[Pawn], tick: int) -> void:
	_check_all(candidates, tick)


## The full pass with the sensing job's result: the job found the candidates, how visible each is and (against SightGeometry) the
## line of sight, on a worker thread; this casts any rays it couldn't and hands memory what it saw, the same as full_pass would.
## AISensingManager calls it. Memory's C++ half does the whole pass ([method AIMemory.apply_sight]); this is its GDScript twin.
func full_pass_prepared(job: Object, tick: int) -> void:
	var memory := pawn.ai.memory if pawn and pawn.ai else null
	if memory == null:
		return
	_settings_now() # the settings ask_job used a tick ago, for this same pass
	if memory.apply_sight(job, _settings, notices, tick):
		return # memory's C++ half did the whole pass
	_batch.clear()
	var results: Dictionary = job.take_sight_results(pawn, tick)
	if not results.is_empty():
		var ids: PackedInt64Array = results.ids
		var positions: PackedVector3Array = results.positions
		var aims: PackedVector3Array = results.aims
		var visibility: PackedFloat64Array = results.visibility
		var rays: PackedInt32Array = results.ray
		var eye: Vector3 = results.eye
		for c in ids.size():
			# The same checks the GDScript pass makes before visibility: the job only knew the table, not whether a pawn has died or left.
			var target := instance_from_id(ids[c]) as Node3D if is_instance_id_valid(ids[c]) else null
			if target == null or not target.is_inside_tree() or _is_dead(target) or not is_foe(target) or not AIStimulusSource.can_be_seen(target):
				continue
			_sense_one(memory, target, eye, aims[c], positions[c], visibility[c], rays[c], tick)
	memory.apply(_batch, tick)


## Asks the sensing job for next tick's full pass, with where the eyes face now and this sense's settings.
func ask_job(job: Object, reach: float, max_candidates: int) -> void:
	job.add_request(pawn, _eye_yaw(), reach, max_candidates, _settings_now())


## Only the current target, one ray. Refreshing every remembered entity costs more than the full passes in a crowd (measured with
## ai_stress), and keeping a tracked target fresh is what the refresh is for.
func refresh(tick: int) -> void:
	var context := pawn.ai if pawn else null
	# has_target() first. The target can be freed between AI steps (a spawner removing a body), and casting a freed object is a
	# script error.
	var target := context.current_target as Pawn if context and context.has_target() else null
	if target and target.is_inside_tree():
		# Memory's C++ half checks the one target and writes what it saw (no batch, no per-check calls into GDScript); _check_all is
		# its twin, and runs when that half isn't there. Most of a refresh's cost was those calls, for a single stimulus.
		if context.memory and context.memory.refresh_sight(target, _eye_yaw(), _settings_now(), notices, StatusManager.detectability_of(target), tick):
			return
		_one_target[0] = target
		_check_all(_one_target, tick)


## How strongly this pawn would see the target now, before line of sight and the time factor: distance × angle × detectability.
## 0 when it's out of range or outside the periphery. Public so tests and debug readouts can show it.
func visibility_of(target: Pawn) -> float:
	_begin_checks()
	return _visibility(target, target.global_position + Vector3(0.0, target_height, 0.0))


## True if nothing in sight_blocking_mask is between the eyes and the target.
func has_line_of_sight(target: Pawn) -> bool:
	var geometry: Object = SightGeometryFeeder.get_geometry()
	if geometry:
		geometry.sync(TickDriver.tick) # bodies added or moved since the last pass
	var eye := pawn.global_position + Vector3(0.0, pawn.eye_height, 0.0) # the pawn's one eye height
	return _clear_line(eye, target.global_position + Vector3(0.0, target_height, 0.0), target)


# --- Internals ---


# Worked out once per pass rather than once per target: where the eyes are, which way they face, and the cone edges as cosines, so
# angle checks are a dot product.
var _eye := Vector3.ZERO
var _facing := Vector2.ZERO
var _cos_central := 0.0
var _cos_periphery := 0.0


func _begin_checks() -> void:
	_eye = pawn.global_position + Vector3(0.0, pawn.eye_height, 0.0)
	var yaw := _eye_yaw()
	_facing = Vector2(-sin(yaw), -cos(yaw)) # Godot's forward is -Z, so yaw 0 faces -Z
	var settings := _settings_now() # the cones' cosines, worked out only when a setting changes
	_cos_central = settings[3]
	_cos_periphery = settings[4]


# aim: the point on the target the ray aims at (its feet plus target_height).
func _visibility(target: Pawn, aim: Vector3) -> float:
	var distance := _eye.distance_to(aim)
	if distance > sight_range:
		return 0.0
	var distance_factor := 1.0
	if distance > near_range:
		distance_factor = 1.0 - (distance - near_range) / maxf(sight_range - near_range, 0.001)
	# Angle, measured flat, between the way the eyes face and the way to the target. A bigger cosine means a smaller angle.
	var flat := Vector2(aim.x - _eye.x, aim.z - _eye.z)
	var angle_factor := 1.0
	if flat.length_squared() > 0.0001:
		var cosine := _facing.dot(flat.normalized())
		if cosine < _cos_periphery:
			return 0.0
		if cosine < _cos_central:
			angle_factor = periphery_multiplier
	return distance_factor * angle_factor * StatusManager.detectability_of(target)


# Checks each target with this sense's rule and hands memory what it saw.
func _check_all(targets: Array, tick: int) -> void:
	var memory := pawn.ai.memory if pawn and pawn.ai else null
	if memory == null or not pawn.is_inside_tree():
		return
	_settings_now()
	_begin_checks()
	var geometry: Object = SightGeometryFeeder.get_geometry()
	if geometry:
		geometry.sync(tick) # what changed since the last tick; nothing to do most ticks
	_batch.clear()
	for candidate in targets:
		var target := candidate as Node3D
		if target == null or not target.is_inside_tree() or _is_dead(target) or not is_foe(target) or not AIStimulusSource.can_be_seen(target):
			continue
		var position := target.global_position # read once: each read works the transform out again
		var aim := position + Vector3(0.0, target_height, 0.0)
		_sense_one(memory, target, _eye, aim, position, _visibility(target, aim), -1, tick)
	memory.apply(_batch, tick)


# One target: seen if it's visible at all, some ticks have passed since its last check, and the line is clear (the job's answer when
# it has one: ray 0 clear, 1 blocked; -1 tests it here). Seen, it's a stimulus of fill rate × ticks × visibility; not, a miss.
func _sense_one(memory: AIMemory, target: Node3D, eye: Vector3, aim: Vector3, position: Vector3, visibility: float, ray: int, tick: int) -> void:
	var ticks := clampi(memory.ticks_since_checked(target, tick, int(_settings[10])), 0, int(_settings[6]))
	var seen := false
	# The ray is the expensive part, so it's only cast when the target could be seen at all.
	if visibility > 0.0 and ticks > 0:
		seen = ray == 0 if ray >= 0 else _clear_line(eye, aim, target)
	if seen:
		var gain := _settings[0] * ticks * visibility
		_batch.add(target, gain, gain, position)
	else:
		_batch.add_miss(target)


# Nothing in sight_blocking_mask between the two points: against SightGeometry when there is one and pawns can't block sight (they
# aren't in it), else a physics ray that mustn't stop at either end's own body.
func _clear_line(from: Vector3, to: Vector3, target: Node3D) -> bool:
	var target_body := target as CollisionObject3D
	var layers := pawn.collision_layer | (target_body.collision_layer if target_body else 0)
	var geometry: Object = SightGeometryFeeder.get_geometry()
	if geometry and (sight_blocking_mask & layers) == 0:
		return not geometry.is_blocked(from, to, sight_blocking_mask)
	_ray.from = from
	_ray.to = to
	_ray.collision_mask = sight_blocking_mask
	# Only when pawns can block sight: then the ray mustn't stop at either end's own body. With the default mask it can't, and
	# skipping this saves making a new array for every ray.
	if sight_blocking_mask & layers and target_body:
		_ray.exclude = [pawn.get_rid(), target_body.get_rid()]
	elif not _ray.exclude.is_empty():
		_ray.exclude = []
	return pawn.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()


# Dead pawns aren't seen, and are forgotten.
static func _is_dead(entity: Object) -> bool:
	var other := entity as Pawn
	if other:
		return other.is_dead() # a pawn, as sight's targets nearly always are: no need to ask for the method by name
	return entity.has_method(&"is_dead") and entity.is_dead()


# The settings, filled again only if one changed or the tick rate did (most passes reuse them as they are).
func _settings_now() -> PackedFloat64Array:
	var rate := TickDriver.get_tick_rate()
	if _settings_dirty or rate != _settings_rate:
		_fill_settings()
		_settings_dirty = false
		_settings_rate = rate
	return _settings


# The settings for the sensing job and the checks here, in the job's order.
func _fill_settings() -> void:
	_settings.resize(11)
	_settings[0] = TickDriver.per_tick_at_rate(fill_rate) # per tick at 60, so the same per second at any rate
	_settings[1] = near_range
	_settings[2] = sight_range
	_settings[3] = cos(deg_to_rad(central_cone_degrees * 0.5))
	_settings[4] = cos(deg_to_rad(periphery_degrees * 0.5))
	_settings[5] = periphery_multiplier
	_settings[6] = TickDriver.ticks_at_rate(max_gain_ticks)
	_settings[7] = pawn.eye_height if pawn else 1.6
	_settings[8] = target_height
	_settings[9] = sight_blocking_mask
	_settings[10] = manager.full_interval_now() if manager else TickDriver.ticks_at_rate(10) # the manager marks a change


# Which way the eyes face, as a yaw: the player's look, else where the AI was told to look, else the body's.
func _eye_yaw() -> float:
	var controllers := pawn.controller_manager
	if controllers and controllers.has_player():
		return controllers.look_yaw # where the player looks
	# The AI controller may have been freed (taken off the pawn) since the manager last looked.
	var hands := controllers.ai_controller as AIController if controllers and is_instance_valid(controllers.ai_controller) else null
	if hands and hands.is_looking_at_something():
		return controllers.look_yaw if controllers else pawn.yaw # the AI looks where its steps (or a script) aim
	return pawn.yaw # otherwise, the way the body faces
