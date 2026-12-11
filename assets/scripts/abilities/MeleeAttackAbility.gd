# Written by Claude (claude-opus-5-5), 2026-11-09. History: abilities/CHANGELOG.md.
## A melee swing: an action bound to &"primary", built from steps.
##
## A swing is a [WindupStep] with a [TurnToFaceStep] beside it, a [MeleeSweepStep] (the hit window), then an [ApplyEffectStep] (its combo window) and a
## [WaitStep] for recovery. With no [AbilityStep] children of its own it makes those from the settings below, about 0.4 s with the
## defaults; place steps of your own for another pattern (these settings then only matter for [member attack_range], the AI's reach, and
## [member warns_targets]). It locks out movement and other combat; Dash cancels it, Sprint and Jump don't. Hits happen on the server
## only, during the sweep, and a replay never hits again. What a hit does is its hit definition's effects ([member AbilityDefinition.hit]), not the swing itself.
## Design: pawn spec 8.6, 8.9, 8.20.
class_name MeleeAttackAbility
extends AbilityBase

# Its settings with their own type: the same object as settings.
var _melee: MeleeAttackDefinition = null
var _warn_query: PhysicsShapeQueryParameters3D = null # the target warning's query and sphere, made once and reused
var _warn_excluded := RID() # the body the query leaves out (its pawn's)
## The most pawns one swing's warning reaches: more than a crowd puts in reach, so none is cut by Jolt's run-dependent order.
const WARN_MAX_RESULTS := 64

# Its settings, read from its definition (ability spec 3). Writing one is for a script's _init(); see AbilityBase._set.


# Its steps time and run the swing and the base handles the timer and rollback, so it has no duration_ticks, get_rollback_properties
# or tick of its own.


## Its kind's defaults: a new [MeleeAttackDefinition].
func make_default_definition() -> AbilityDefinition:
	return MeleeAttackDefinition.new()


func _settings_changed() -> void:
	super()
	_melee = settings as MeleeAttackDefinition


## Its attack_range: the AI swings from within it.
func attack_reach() -> float:
	return _melee.attack_range


func start() -> void:
	# No snap to the look: its TurnToFace step turns the pawn. The steps it made have its settings again (AbilityBase.prepare_start).
	if _melee.warns_targets and pawn.is_authority() and not TickDriver.is_resimulating():
		_warn_targets()


# The default steps, run by its default timeline. Named the same everywhere, so a definition's own timeline can name them.
func _make_default_steps() -> void:
	var windup := WindupStep.new()
	windup.name = "Windup"
	add_child(windup)
	var turn := TurnToFaceStep.new()
	turn.name = "TurnToFace"
	add_child(turn)
	var sweep := MeleeSweepStep.new()
	sweep.name = "Sweep"
	add_child(sweep)
	var combo := ApplyEffectStep.new()
	combo.name = "ComboWindow"
	add_child(combo)
	var recovery := WaitStep.new()
	recovery.name = "Recovery"
	add_child(recovery)


## The timeline for the steps it made: Windup and TurnToFace together, Sweep when the windup is done, then ComboWindow and Recovery.
## With steps of its own and no timeline in its definition, they run one after another.
func default_timeline() -> Array[TimelineEntry]:
	if not _made_default_steps:
		return []
	return [TimelineEntry.at(&"Windup"), TimelineEntry.at(&"TurnToFace"), TimelineEntry.after_end_of(&"Sweep", &"Windup"),
		TimelineEntry.after_end_of(&"ComboWindow", &"Sweep"), TimelineEntry.after_end_of(&"Recovery", &"Sweep")]


# Copies its settings onto the steps it made.
func _sync_default_steps() -> void:
	var windup := get_node(^"Windup") as WindupStep
	var turn := get_node(^"TurnToFace") as TurnToFaceStep
	var sweep := get_node(^"Sweep") as MeleeSweepStep
	var recovery := get_node(^"Recovery") as WaitStep
	windup.length_ticks = _melee.windup_ticks
	turn.degrees_per_second = _melee.windup_turn_degrees_per_second
	sweep.length_ticks = _melee.hit_ticks
	sweep.hit_radius = _melee.hit_radius
	# Right to left by default: the right is a negative angle. sweep_from_left turns it round.
	var side := 1.0 if _melee.sweep_from_left else -1.0
	sweep.start_angle = side * _melee.sweep_degrees * 0.5
	sweep.end_angle = -side * _melee.sweep_degrees * 0.5
	sweep.start_height = _melee.hit_height + _melee.height_at_sweep_start
	sweep.end_height = _melee.hit_height + _melee.height_at_sweep_end
	sweep.start_reach = _melee.attack_range
	sweep.end_reach = _melee.attack_range
	sweep.keys = _melee.sweep_keys # a path of its own, when it has one
	recovery.length_ticks = _melee.recovery_ticks
	var combo := get_node(^"ComboWindow") as ApplyEffectStep
	combo.effects.clear()
	if _melee.combo_effect:
		combo.effects.append(_melee.combo_effect)
		_melee.combo_effect.register() # an id every machine agrees on, as the step's setup gives its own


# Its first windup, or null. Visuals and the target warning read the swing's shape through its first windup and sweep.
func _first_windup() -> WindupStep:
	for step in steps:
		if step is WindupStep:
			return step
	return null


# How fast its first TurnToFace step turns now, in degrees a second; 0 with none.
func _turn_speed() -> float:
	for step in steps:
		if step is TurnToFaceStep:
			return (step as TurnToFaceStep).current_speed()
	return 0.0


func _first_sweep() -> MeleeSweepStep:
	for step in steps:
		if step is MeleeSweepStep:
			return step
	return null


## Where the swing is, for visuals: "windup", "hit" or "recovery" with progress 0 to 1 (smooth between ticks), or "none".
func swing_phase() -> Dictionary:
	for step in steps:
		if step.running and step is MeleeSweepStep:
			return {"phase": "hit", "progress": step.progress()}
	for step in steps:
		if step.running and step is WindupStep:
			return {"phase": "windup", "progress": step.progress()}
	for step in steps:
		if step.running and step is WaitStep:
			return {"phase": "recovery", "progress": step.progress()}
	return {"phase": "none", "progress": 0.0}


# Tells enemies the swing may reach that it's coming, and when its hit starts: within attack_range plus hit_radius, and within the
# sweep's width (plus 30 degrees) of where the pawn will face when the hit starts, turned as far as its TurnToFace speed allows.
func _warn_targets() -> void:
	var reach := _melee.attack_range + _melee.hit_radius
	# The shape and query are kept and reused: making a shape creates one in the physics server, and freeing it afterwards, on every
	# swing, cost more than the query itself.
	if _warn_query == null:
		_warn_query = PhysicsShapeQueryParameters3D.new()
		_warn_query.shape = SphereShape3D.new()
	var query := _warn_query
	var sphere := query.shape as SphereShape3D
	if sphere.radius != reach:
		sphere.radius = reach
	query.transform = Transform3D(Basis.IDENTITY, pawn.global_position + Vector3(0.0, 0.9, 0.0))
	query.collision_mask = pawn.collision_layer
	var own_body := pawn.get_rid()
	if _warn_excluded != own_body:
		_warn_excluded = own_body
		query.exclude = [own_body]
	var windup := windup_length() # asked once: it walks the steps
	var turn := deg_to_rad(_turn_speed()) * float(windup) / TickDriver.get_tick_rate()
	var hit_yaw := rotate_toward(pawn.yaw, look_yaw(), turn)
	var facing := Vector3(-sin(hit_yaw), 0.0, -cos(hit_yaw))
	var widest := deg_to_rad(_melee.sweep_degrees * 0.5 + 30.0)
	var now: int = TickDriver.tick
	# Each pawn found is warned on its own, so their order doesn't matter; but past the cap, which are kept depends on Jolt's
	# run-dependent order, so the cap is above what a crowd puts in reach.
	for found in pawn.get_world_3d().direct_space_state.intersect_shape(query, WARN_MAX_RESULTS):
		var other := found.collider as Pawn
		if other == null or TeamRegistry.is_friendly(pawn.team, other.team) or other.is_dead():
			continue
		var to := other.global_position - pawn.global_position
		to.y = 0.0
		if to.length_squared() > 0.0001 and facing.angle_to(to.normalized()) > widest:
			continue
		# Straight to the target's AI, on the server.
		if other.ai and other.is_authority():
			other.ai.note_incoming_attack(pawn, now, now + windup)



## Where the hit sphere is at this point of the sweep, 0 (start) to 1 (end), as an offset from the pawn's feet for a facing in
## radians, so visuals draw the spots the hit checks. From [method MeleeSweepStep.offset_at]; straight ahead at chest height with no sweep.
func hit_offset_at(progress: float, facing: float) -> Vector3:
	var sweep := _first_sweep()
	if sweep == null:
		return Vector3(-sin(facing), 0.0, -cos(facing)) * maxf(_melee.attack_range - _melee.hit_radius, 0.0) + Vector3(0.0, _melee.hit_height, 0.0)
	return sweep.offset_at(progress, facing)


## Ticks the first windup lasts. It can take longer while it waits for the turn; [method swing_phase] says where it really is.
func windup_length() -> int:
	var windup := _first_windup()
	return windup.length() if windup else 0


## Ticks the first sweep can hit for.
func hit_length() -> int:
	var sweep := _first_sweep()
	return sweep.length() if sweep else 0

