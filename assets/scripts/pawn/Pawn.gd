# Written by Claude (claude-opus-5-5), 2026-11-07. History: pawn/CHANGELOG.md.
## A body something can possess, which runs its parts in a fixed order each tick.
##
## Its parts (managers, abilities, AI, its streaming source) are child nodes that PawnInitializer adds from the game's defaults
## ([member fill_in_default_parts], [member skip_default_parts]); each tells the pawn it's there. The pawn keeps the body, the tick
## order, references to its parts and a few general flags. Use pawn.tscn as it is, or inherit from it; TickStateComponent and
## NetworkEntity (rollback and multiplayer) stay in the scene, and a Node3D called Visual is drawn smoothly between ticks.
## [br]
## Each tick: [b]input[/b] (the AI runs, then the ControllerManager asks the controller in charge), [b]simulate[/b] (effects count down,
## abilities steer by writing [member velocity], gravity, then one move: its [member mover]'s if it takes it, else move_and_slide),
## then the state store records it. Hits resolve after every pawn has simulated. The body never rotates (rotation slowly changed its
## scale): facing is [member yaw] and only the model turns. It also works without the tick driver and without a mover. Design: pawn
## spec 4, 15.1; state store spec 12.8.
class_name Pawn
extends CharacterBody3D

## Sent when this pawn's team changes, for the TeamRegistry (GameMode.team_registry), which keeps the counts.
signal team_changed(pawn: Pawn, old_team: int, new_team: int)
## Sent for each gameplay event this pawn receives ([method send_event]): Health running out, damage taken, and a game's own.
signal gameplay_event_received(event: GameplayEventData)
## Sent once, when play begins for this pawn (its [method _begin_play]), after its parts have had theirs.
signal play_began(pawn: Pawn)

## On, GameMode's PawnInitializer adds every default part this pawn's scene doesn't already have. Off, the pawn gets only what its
## scene has.
@export var fill_in_default_parts := true
## How strongly it falls, in metres per second per second. Below 0, the project's gravity setting. The pawn adds gravity; abilities
## only steer.
@export var gravity := -1.0
## Where its eyes are, in metres above its feet: AI sight looks from here, the AI's look is aimed from here, and a ranged attack's
## muzzle sits a little below (RangedAttackDefinition.muzzle_below_eyes).
@export_range(0.0, 10.0, 0.05, "or_greater") var eye_height := 1.6
## Default parts to leave out, by name, such as &"AbilityManager". A part with that name in the scene is kept either way.
@export var skip_default_parts: Array[StringName] = []
## The unit it was built from ([PawnDefinition]): its parts' replacements and leave-outs, the ability and behaviour sets it carries,
## the tags it starts with, its stats' starting values. Set before it enters the tree (SpawnManager.spawn_unit). Empty: the scene and
## the game's defaults only.
@export var definition: PawnDefinition
## The side it was spawned for ([Faction]), or null: its [member team] came from it. For readouts and game rules; hits and sensing
## compare teams.
@export var faction: Faction
## Which side this pawn is on. AI sensing only notices pawns of other teams (pawn spec 10.4). A player who possesses a pawn plays for
## its team. Recorded in the state store, pushed when it changes.
@export var team := 0:
	set(value):
		if team == value:
			return
		var old_team := team
		team = value
		if _tick_state:
			_tick_state.push_value("team", value)
		team_changed.emit(self, old_team, value) # the TeamRegistry module keeps the counts
## On: a pawn standing still with nothing to do sleeps, skipping its abilities, gravity and move_and_slide until something wakes it
## (pawn spec 15.3). Off: it simulates fully every tick.
@export var sleep_when_idle := true
## On: a sleeping pawn isn't run at all until its next deadline (its next check tick, an effect or ability timer ending, the AI's next
## sensing pass or decision), or until something wakes it ([method wake]: an event or hit, a teleport, a decision request, a new
## effect, a player taking it). Off: a sleeping pawn still runs every tick, only skipping the work. Design: docs/pawn/ENTITIES_PROPOSAL.md,
## "Sleeping until the next deadline".
@export var sleep_until_next_deadline := true
## A sleeping pawn still runs a full tick this often, staggered by entity id, so ground that went away under it is noticed. 15 ticks
## is a quarter of a second at 60 ticks a second.
@export_range(1, 600, 1, "or_greater") var sleep_check_ticks := 15
## On (the default): a pawn awake only for its timers, grounded and not moving, skips move_and_slide, but still moves on its check
## ticks ([member sleep_check_ticks]) so ground taken from under it is noticed. Off: it always moves. Counted in diagnostics as
## pawn.move_skipped.
@export var skip_move_when_still := true
## On (the default): its [member mover] may take its moves (the CrowdMover moves AI pawns walking on the ground with the crowd, pawn
## spec 8.22). Off: it always moves itself, with move_and_slide.
@export var crowd_movement := true
## What moves this pawn instead of its own move_and_slide, on the ticks it takes the move ([code]take_move(pawn, was_grounded, seconds)[/code],
## then [method finish_move] or [method move_by_physics_now]): the game's CrowdMover, set by the PawnInitializer, or null, and the
## pawn moves itself every tick.
var mover: Object = null
## On (the default): after a rollback restores this pawn, a zero-length move_and_slide rebuilds Godot's own "on the floor" flag, which
## the first replayed tick's floor snap reads. Off: it's left as it was, which saves a physics solve per restored pawn but can make
## that first replayed tick differ. Only clients roll back, and by default only their own pawn.
@export var rebuild_floor_on_rollback := true
## Multiplayer only: send where this pawn looks (its controller's look) to the machines that draw it, so their head look and aim
## follow it. Off (the default): they turn its head along its facing, and it costs no bandwidth, since the look isn't in its state at
## all. Single player is the same either way: a pawn run on this machine always looks where its controller looks.
@export var replicate_look := false
## With [member replicate_look] on: how far the look turns, degrees, before it's sent again; smaller is smoother and costs more.
@export_range(0.5, 20.0, 0.5) var look_send_degrees := 3.0
## The look the machines drawing this pawn show ([member replicate_look] on), in radians: its controller's look yaw and pitch, updated
## once they move [member look_send_degrees] from what was last sent. Recorded in the state store, pushed when it changes.
var shown_look_yaw := 0.0:
	set(value):
		if shown_look_yaw == value:
			return
		shown_look_yaw = value
		if _tick_state and replicate_look:
			_tick_state.push_value("shown_look_yaw", value)
var shown_look_pitch := 0.0:
	set(value):
		if shown_look_pitch == value:
			return
		shown_look_pitch = value
		if _tick_state and replicate_look:
			_tick_state.push_value("shown_look_pitch", value)
## Whether this pawn slept on its last tick, for readouts and tests. Worked out again every tick from its state, so it isn't rollback
## state. Setting it changes nothing.
var is_sleeping := false

## Which way the pawn faces, flat, in radians (0: Godot's forward, -Z). The body never turns; only the model does.
var yaw := 0.0
## How far the pawn looks up (positive) or down, in radians, -PI/2 to PI/2: 0 is level. With [member yaw], the direction it faces
## ([member facing]); a flyer uses it, a walker usually leaves it at 0. Recorded in the state store, pushed when it changes.
var pitch := 0.0:
	set(value):
		value = clampf(value, -PI * 0.5, PI * 0.5)
		if pitch == value:
			return
		pitch = value
		if _tick_state:
			_tick_state.push_value("pitch", value)
## The direction the pawn faces, a unit vector: [member yaw] and [member pitch] together (Godot's forward, -Z, at 0 and 0). Setting it
## sets both; a flat direction keeps pitch 0, and a zero vector changes nothing. Looking, aiming, everything that asks which way it faces.
var facing: Vector3:
	get:
		return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	set(value):
		if value.length_squared() < 1e-12:
			return
		var direction := value.normalized()
		yaw = atan2(-direction.x, -direction.z)
		pitch = asin(clampf(direction.y, -1.0, 1.0))
## Our own copy of "on the floor", because rollback has to restore it, and is_on_floor() can't be set.
var grounded := false
## The tick it last moved instantly ([method teleport]), or -1. The MoveSanityCheck lets that move through.
var last_teleport_tick := -1
var _body_radius := -1.0 # the capsule's radius, found once (get_body_radius)
var _body_shape: CollisionShape3D = null # the collision shape, found once (get_body_shape)
var _tick_state: TickStateComponent = null # its part in the state store, if it has one: pushes, marks, rounding crowd moves

## Runs this pawn's abilities, which steer it. Null if it has none.
var ability_manager: AbilityManager = null
## This pawn's status: its stats, which abilities read, and the effects on it (pawn spec 16.8). Null if it has none: abilities then
## use their fallbacks, and hits and effects do nothing to it.
var status_manager: StatusManager = null
## Picks whose input this pawn follows, and holds that input. Null if the pawn has none, and then nothing writes its input for it.
var controller_manager: ControllerManager = null
## The pawn's AI (pawn spec 10): its components (the AIController, sensing, memory, target selector, state and behaviour managers)
## and what they share. Null if the pawn has no AI.
var ai: AIManager = null
## The tags this pawn owns right now (dead, in combat, a running ability's kind), which tag queries ask about (tag spec 3). Null if it
## has none, and then it owns nothing.
var owned_tags: OwnedTags = null
## Keeps the world loaded around this pawn while a player has it (or always, with its keeps_world_loaded on). Null if it has none,
## and then it never does.
var streaming_source: PawnStreamingSource = null
# Each of these parts sets its reference when it enters the tree, so on a pawn that's been made but not yet added they're all null
# (and default parts don't exist yet): set things on its parts after add_child. The AI's components are reached through its AIManager:
# pawn.ai.memory, pawn.ai.controller and so on.


var _driver: Node = null
## True while the Death ability runs, the same as is_dead(). Kept current by DeathAbility (through its timer, so a rollback updates
## it too), and read directly by C++, which is much cheaper than calling is_dead(). Read it; don't set it.
var dead := false
## How often this pawn simulates: every tick (1), 2nd (2) or 4th (4), spread by its own number. Rolls back (pushed to the state
## store when it changes). SignificanceManager raises it for far-away AI pawns; a player's pawn always runs every tick. Each run does N
## ticks' worth ([member ticks_elapsed]). Pawn spec 8.21.
var tick_step := 1:
	set(value):
		if tick_step == value:
			return
		tick_step = value
		if _tick_state:
			_tick_state.push_value("tick_step", value)
		due_tick = 0 # when it next runs changes
## The ticks since this pawn last ran, 1 to [constant MAX_TICK_STEP]. Its parts advance their timers by it (cooldowns, effects, AI
## schedules) and its simulate step is this many ticks long. Read it; don't set it.
var ticks_elapsed := 1
## The first tick this pawn may run on: the tick driver doesn't call it before then, so a pawn on every 4th tick isn't called on the
## three it skips. Worked out after each run; whatever changes when it runs (its step, a player taking it, a rollback) sets it to 0,
## which means "ask it every tick". Read it; don't set it.
var due_tick := 0
## The longest step, and so the most ticks one run can cover. A pawn frozen for a while comes back with at most this.
const MAX_TICK_STEP := 4
## The Godot group every pawn is in while it's in the tree: the one list of "all pawns" (crowd mover, kill floor, team registry,
## diagnostics, replay).
const GROUP := &"pawns"
# The detailed scopes of an AI run by the ticks it covers (ticks_elapsed), indexed by it.
const _AI_RUN_SCOPES: Array[StringName] = [&"", &"ai.run_covering.1", &"ai.run_covering.2", &"ai.run_covering.3", &"ai.run_covering.4"]
var _last_run_tick := -1 # the tick this pawn last simulated; rolls back. -1: not yet
var _prepared_tick := -1 # the tick _runs_this_tick and ticks_elapsed were worked out for
var _runs_this_tick := true
var _next_due_tick := 0 # when this tick's run is followed by the next, for due_tick
var _entity: NetworkEntity = null
var _linger_until_tick := -1
var _last_run_slept := false # its last run slept: rolled back with _last_run_tick, since the next run's length follows from it # the latest end of a projectile it fired (linger_until)
var _path_number := -1 # entity_number()'s hash of the path; -1 until worked out
var _visual: Node3D = null
var _smoother: VisualSmoother = null # draws Visual between ticks; null without a Visual
var _moved_since_run := false # teleported since its last run began: no sleeping and no skipped move until it has run again
var _fallback_tick := 0
var _frozen := false


func _init() -> void:
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	# Godot's default margin is exactly 1 mm, and TickState rounds positions to exact 1 mm steps. That parks a standing body on
	# the edge of "touching the floor", so float noise flips the contact. A margin between two steps avoids it.
	safe_margin = 0.0014


func _enter_tree() -> void:
	_path_number = -1 # its path may have changed
	if definition and definition.eye_height >= 0.0:
		eye_height = definition.eye_height # before its parts' _ready read it
	add_to_group(GROUP) # the list of all pawns
	add_to_group(TerrainBodyLifter.GROUP)
	# Its two general parts, which any entity may have, so they don't know about pawns: found here, before its other parts enter.
	for child in get_children():
		if child is NetworkEntity:
			_entity = child
			if not _entity.lingering_started.is_connected(_on_lingering_started):
				_entity.lingering_started.connect(_on_lingering_started)
		elif child is TickStateComponent and _tick_state == null:
			_tick_state = child
	# Default parts next, so they're children before anything below or any _ready looks for them. A node may add children to itself
	# here: Godot enters them right after, and each pawn part sets its reference on the pawn as it enters.
	var game_mode: Node = get_node_or_null("/root/GameMode")
	var started := PerfScopes.begin_detailed() # a new pawn's setup, timed in detail as pawn.setup.* (PerfScopes)
	if game_mode and game_mode.pawn_initializer:
		game_mode.pawn_initializer.initialize(self)
	PerfScopes.end(&"pawn.setup.initializer", started)
	_driver = get_node_or_null("/root/TickDriver")
	# One join point (EntityRegistry): the entity table, the tick driver, the crowd mover, AI activation and the team counts hear about
	# it, in that order, every time it enters the tree; AI activation once it's ready.
	started = PerfScopes.begin_detailed()
	EntityRegistry.join(self)
	PerfScopes.end(&"pawn.setup.join", started)


func _exit_tree() -> void:
	# In the reverse order: AI activation lets go before the tick driver, because letting go can switch the pawn back on, which
	# would register it again.
	EntityRegistry.leave(self)


func _ready() -> void:
	set_physics_process(_driver == null) # the driver calls us. Godot turns this on at ready for any script that defines it
	yaw = rotation.y # whatever the scene placed it at. From here on, the body itself stays unrotated
	rotation = Vector3.ZERO
	_visual = get_node_or_null(^"Visual")
	if _visual:
		_smoother = VisualSmoother.new()
		_smoother.name = "VisualSmoother"
		add_child(_smoother)
		_smoother.setup(self, _visual)
	# How often it runs and when it last did roll back, so a replay runs on the same ticks (pawn spec 8.21); its team and step are
	# pushed when they change. It's recorded only when it runs or something marks it (mark_state_changed), so a pawn on a load step
	# costs the store almost nothing on the ticks it skips.
	if _tick_state:
		var entries: Array[String] = ["tick_step pushed", "team pushed", "pitch @angle_u16 pushed", "_last_run_tick owner_only", "_last_run_slept owner_only"]
		if replicate_look: # only then is the look in its state: off, it costs nothing
			entries.append_array(["shown_look_yaw @angle_u16 pushed", "shown_look_pitch @angle_u16 pushed"])
		_tick_state.add_state_properties(entries)
		_tick_state.record_only_when_changed = true
	# A player's pawn runs every tick, so a player taking it changes when it next runs. unbind(2) drops the signal's arguments.
	if controller_manager:
		controller_manager.possession_changed.connect(_forget_due_tick.unbind(2))


## Play begins for this pawn ([EntityRegistry], Unreal's BeginPlay): once in its life, after its [code]_ready[/code], when the match
## starts or, spawned later, right after its ready. Each of its direct children with a [code]_begin_play()[/code] gets it, in order, then
## [signal play_began] is sent. For work that needs the whole world there (other pawns, the ground), not just the pawn's own parts.
func _begin_play() -> void:
	for child in get_children():
		if child.has_method(&"_begin_play"):
			child._begin_play()
	play_began.emit(self)


# --- Things other scripts can call ---


## True while this pawn keeps the world loaded around it on this machine: its [member streaming_source] counts (a player has it, or
## its keeps_world_loaded is on, and it's simulated here). The AI switch-off leaves such a pawn on.
# The replay's C++ motion packer (ReplayMotionPacker) does the same with the members: a change here goes there too.
func is_keeping_world_loaded() -> bool:
	return streaming_source != null and streaming_source.counts_on_this_machine()


## The node that follows the body smoothly, for hanging things from. With no Visual, it's the body.
func get_visual() -> Node3D:
	return _visual if _visual else self


## Its entity was despawned while its projectiles still fly (NetworkSession.despawn): it lingers until they end, hidden, not ticking and
## not colliding, so their hits still have their ability, and frees itself the tick after the last ends.
func _on_lingering_started(lingering: NetworkEntity) -> void:
	set_frozen(true)
	visible = false
	collision_layer = 0 # nothing meets it: not hit, not in the way
	if _driver == null or _driver.tick > _linger_until_tick:
		lingering.stop_lingering() # nothing in flight any more
	elif not _driver.after_tick.is_connected(_check_linger):
		_driver.after_tick.connect(_check_linger) # frozen, it doesn't tick, so the tick driver's signal checks for it


## Keeps its entity until this tick, at least, if it's despawned: a projectile it fired ends then (Projectile.launch). Turns its
## entity's lingers on; once lingering, it frees itself after this tick.
func linger_until(tick: int) -> void:
	_linger_until_tick = maxi(_linger_until_tick, tick)
	if _entity:
		_entity.lingers = true


func _check_linger(_dt: float, tick: int) -> void:
	if tick > _linger_until_tick:
		_driver.after_tick.disconnect(_check_linger)
		if _entity:
			_entity.stop_lingering()


## Freezes or unfreezes the pawn: frozen, it doesn't tick at all, and everything about it stays as it is. SignificanceManager calls
## this where no ground is loaded around an AI pawn (pawn spec 15.3, "frozen").
# Through the NetworkEntity, because it decides what ticks: stopping only the pawn would leave its entity and TickState running.
func set_frozen(frozen: bool) -> void:
	if _frozen == frozen:
		return
	_frozen = frozen
	if _driver == null:
		set_physics_process(not frozen)
	elif _entity:
		_entity.set_paused(frozen)
	elif frozen:
		_driver.unregister(self)
	else:
		_driver.register(self)


## True while frozen.
# The replay's C++ motion packer reads _frozen directly, which is much cheaper than calling this.
func is_frozen() -> bool:
	return _frozen


## True where this pawn's AI runs: offline, or on the server. The AI never runs on a client (pawn spec 10.2).
func runs_ai_here() -> bool:
	return is_authority()


## True where this pawn's state is decided: offline, or on the server. Hits are decided here.
func is_authority() -> bool:
	return _entity == null or _entity.role == NetworkEntity.Role.AUTHORITY


## True while this pawn's Death ability runs: from Health reaching 0 until it's revived (AbilityManager.revive). A pawn with no
## Death ability never dies. Returns [member dead], which the Death ability keeps current.
func is_dead() -> bool:
	return dead


## Something changed this pawn between its own runs (an effect landed on it), so the state store reads it at the next commit
## instead of copying its last row forward. Its runs mark it themselves.
func mark_state_changed() -> void:
	if _tick_state:
		_tick_state.mark_changed()


## Moves this pawn instantly, for a respawn, a blink or a debug move: the crowd mover, its Visual, the state store and the
## MoveSanityCheck all take it as a jump, not a glide. Its velocity and yaw stay as they are.
func teleport(to: Vector3) -> void:
	wake()
	global_position = to
	if _tick_state:
		position = _tick_state.round_position(position) # as the recording rounds it, so the store and the node agree
		_tick_state.mark_changed()
	last_teleport_tick = TickDriver.tick
	_moved_since_run = true
	if CrowdMover.current:
		CrowdMover.current.note_moved(self)
	if _smoother:
		_smoother.snap(true) # a teleport starts clean: no correction left over from before it


## This pawn's NetworkEntity, or null when it isn't networked. Its entity_id is the same on every machine.
func get_network_entity() -> NetworkEntity:
	return _entity


## True if this machine only draws this pawn (it follows snapshots, drawn a little in the past): its abilities' steps don't run here,
## so what reads their timing counts from [method drawn_tick].
func is_drawn_only() -> bool:
	return _entity != null and _entity.follows_snapshots() and NetworkSession.render_tick >= 0.0


## The tick this pawn is drawn at now, with how far toward the next: for one this machine only draws, where it draws others
## ([member NetworkSessionSingleton.render_tick]); else the tick driver's own tick. Animation and step timing count from it.
func drawn_tick() -> float:
	if is_drawn_only():
		return NetworkSession.render_tick + TickDriver.get_interpolation_fraction()
	return float(TickDriver.tick) + TickDriver.get_interpolation_fraction()


## Sends a gameplay event to this pawn (pawn spec 16.9; Unreal's "send gameplay event to actor"): [param tag] is an event tag
## ([code]Tags.EVENT[/code]), [param data] what goes with it. Listeners connect to [signal gameplay_event_received]; the ability manager
## starts Death on [code]event.health.depleted[/code], and the AI notes threat from [code]event.damage.taken[/code].
func send_event(tag: StringName, data: GameplayEventData = null) -> void:
	wake() # a hit, damage or anything sent: a sleeping pawn runs next tick to answer it
	var event := data if data else GameplayEventData.new()
	event.tag = tag
	event.target = self
	gameplay_event_received.emit(event)


## This pawn's entity number (pawn spec 16.9), the same on every machine and in every replay: its network entity id, or else a hash of
## its path in the scene tree ([method EntityNumber.from_path]). For AI rolls, stagger, hit lists and hit order, effect sources.
func entity_number() -> int:
	if _entity and _entity.entity_id >= 0:
		return _entity.entity_id
	# The path's hash is kept until the path changes (entering the tree again, a rename), since it's asked for several times a tick for
	# every pawn.
	if _path_number < 0:
		_path_number = EntityNumber.from_path(self)
	return _path_number


func _notification(what: int) -> void:
	# A rename changes the path, so its number, offline: worked out again, and the entity table's key with it. Tests and samples rename
	# pawns after adding them; without this, pawns added under the same name shared a number.
	if what == NOTIFICATION_PATH_RENAMED and _path_number >= 0:
		_path_number = -1
		SharedEntityTable.rekey(self)


# --- Ticks ---


## The input phase: runs the AI, then asks the controller in charge for this tick's input, where this pawn's input is decided here.
## A script that writes input itself, such as a test brain, can still do so later in the same phase and win.
func _tick_input(_dt: float, tick: int) -> void:
	# A pawn that runs every Nth tick skips the others: no AI, no input (pawn spec 8.21).
	var prepare_started := PerfScopes.begin_detailed() if PerfScopes.detailed else 0
	_prepare_run(tick)
	if prepare_started != 0:
		PerfScopes.end(&"pawn.bookkeeping.prepare", prepare_started)
	if not _runs_this_tick:
		return
	# The AI first (step 1 of pawn spec section 4), before the controller in charge is asked for input. Its ordered step is in its
	# AIManager.run_ai. A dead pawn's AI doesn't run; its input is blocked by status.dead (ControllerManager).
	if ai and not is_dead():
		var ai_started := PerfScopes.begin() # timed for diagnostics (PerfScopes)
		ai.run_ai(tick)
		PerfScopes.end(&"ai", ai_started)
		# In detail, the same time again by how many ticks the run covers, so a stepping pawn's run (which catches up on the sensing
		# passes and decisions due in the ticks it skipped) compares with an every-tick one.
		if ai_started != 0 and PerfScopes.detailed:
			PerfScopes.add(_AI_RUN_SCOPES[clampi(ticks_elapsed, 1, MAX_TICK_STEP)], Time.get_ticks_usec() - ai_started)
	# The ControllerManager asks the controller in charge and writes the input, where it's decided here.
	if controller_manager:
		var input_started := PerfScopes.begin()
		controller_manager.tick_input(tick)
		PerfScopes.end(&"pawn.input", input_started)


func _tick_simulate(dt: float, tick: int) -> void:
	# Skipped on ticks it doesn't run; on those it does, a step as long as the ticks since its last (pawn spec 8.21). A rollback
	# replay calls only this, not _tick_input, so it works out the same thing here.
	# The pawn's own bookkeeping (when it runs, sleeping, finishing) is timed in detail as pawn.bookkeeping.*.
	var bookkeeping_started := PerfScopes.begin_detailed() if PerfScopes.detailed else 0
	_prepare_run(tick)
	if not _runs_this_tick:
		if bookkeeping_started != 0:
			PerfScopes.end(&"pawn.bookkeeping.prepare", bookkeeping_started)
		return
	dt *= ticks_elapsed
	_last_run_tick = tick
	# The driver needn't call it again before its next run (worked out in _prepare_run). Set here in simulate, not in _prepare_run:
	# input runs _prepare_run first, and a due_tick set there would make the driver skip this same tick's simulate.
	due_tick = _next_due_tick
	# Teleported since its last run: it stays awake for this one. A teleport during this run sets it again, for the next.
	var was_moved := _moved_since_run
	_moved_since_run = false
	# Sleeping (pawn spec 15.3). A sleeping pawn only does the bookkeeping at the end.
	var sleeping := not was_moved and _can_sleep(tick)
	is_sleeping = sleeping
	_last_run_slept = sleeping
	if sleeping:
		if sleep_until_next_deadline:
			due_tick = maxi(due_tick, _sleeps_until(tick)) # the driver skips it until then, unless something wakes it
		_finish_input()
		_finish_tick()
		if bookkeeping_started != 0:
			PerfScopes.end(&"pawn.bookkeeping.asleep", bookkeeping_started)
		return
	if bookkeeping_started != 0:
		PerfScopes.end(&"pawn.bookkeeping.awake", bookkeeping_started)
	# Abilities steer, then gravity, then one move_and_slide. Gravity goes by whether it was on the ground when the tick began, so a
	# jump that starts this tick isn't pulled down in the same tick.
	var was_grounded := grounded
	# Over-time effects come first, so this tick's abilities see this tick's slows and boosts (pawn spec 8.11).
	var abilities_started := PerfScopes.begin()
	if status_manager:
		var effects_started := PerfScopes.begin_detailed() if PerfScopes.detailed else 0
		status_manager.tick_effects()
		if effects_started != 0:
			PerfScopes.end(&"pawn.abilities.effects", effects_started)
	if ability_manager:
		ability_manager.tick_abilities(dt)
	PerfScopes.end(&"pawn.abilities", abilities_started)
	var finish_started := PerfScopes.begin_detailed() if PerfScopes.detailed else 0
	_finish_input() # the abilities were the last to read this tick's input
	if finish_started != 0:
		PerfScopes.end(&"pawn.bookkeeping.finish_input", finish_started)
	if not was_grounded:
		velocity.y -= _gravity_strength() * dt
	# Standing still with nothing to move it: skip the solve (see skip_move_when_still).
	if skip_move_when_still and was_grounded and velocity == Vector3.ZERO and not was_moved and not _moved_since_run and not _is_check_tick(tick):
		PerfScopes.add(&"pawn.move_skipped", 0)
		_finish_tick()
		return
	# Its mover (the CrowdMover) may take this move: it moves the whole crowd once every pawn has simulated, then finishes this tick
	# for it (finish_move or move_by_physics_now). dt is this run's length (pawn spec 8.22).
	if mover and crowd_movement and mover.take_move(self, was_grounded, dt):
		return
	_move_with_physics() # a mover's fallback runs it too
	_finish_tick() # a sleeping tick runs it too


# One move by physics: move_and_slide with this run's velocity, then whether it's on the floor.
func _move_with_physics() -> void:
	# move_and_slide uses Godot's physics delta; this scales it so that one tick moves velocity * tick dt.
	# Times ticks_elapsed, so a pawn running every Nth tick moves N ticks' worth.
	var factor: float = (_driver.get_physics_factor() if _driver else 1.0) * ticks_elapsed
	velocity *= factor
	var move_started := PerfScopes.begin()
	move_and_slide()
	PerfScopes.end(&"pawn.move_and_slide", move_started)
	if CrowdMover.current:
		CrowdMover.current.note_moved(self) # the store's last frame has it a tick behind now
	velocity /= factor
	grounded = is_on_floor()
	if _tick_state:
		# Rounded now, as this tick's commit will round them, not only at the commit. Jolt's answer can differ below a millimetre from
		# run to run (the order it reports contacts in), which the rounded recording hides, but other pawns read this one before the
		# commit: the crowd mover's separation, hits after simulate, a Follow. On unrounded values their own velocities parted by
		# a millimetre a second while every recorded value of this pawn agreed.
		position = _tick_state.round_position(position)
		velocity = _tick_state.round_velocity(velocity)


## Its mover moved this pawn to at, over seconds: it stands there on the ground, its velocity is what it really moved (as
## move_and_slide leaves it), and its tick finishes (pawn spec 8.22). The position is rounded as the state store will round it
## (TickStateComponent.round_position), so the commit changes nothing afterwards and a still pawn is exactly still, and sleeps.
func finish_move(at: Vector3, seconds: float) -> void: # public, since its mover calls it
	# The velocity from the real move, before rounding, as move_and_slide leaves it: from the rounded one it would wobble by up to a
	# millimetre a tick, 0.06 m/s at 60 ticks a second.
	var moved := at - global_position
	velocity = Vector3(moved.x, 0.0, moved.z) / seconds if seconds > 0.0 else Vector3.ZERO
	global_position = at
	if _tick_state:
		position = _tick_state.round_position(position) # its own position, as the recording rounds it, not the world one
	grounded = true
	_finish_tick()


## Its mover couldn't move this pawn (a wall, an edge, no ground under where it was going), so it moves by physics now, in the same
## tick, which handles those, and finishes its tick. Its velocity is still this run's.
func move_by_physics_now() -> void: # public, since its mover calls it
	_move_with_physics()
	_finish_tick()


## Its Visual's slot in the [VisualPlacer] (VisualSmoother.slot), or -1 without a Visual. The crowd mover tells the placer about its
## pawns' runs by slot, all at once.
func get_visual_slot() -> int:
	return _smoother.slot if _smoother else -1


## The [VisualPlacer]'s placement its Visual's slot is in (a C++ VisualPlacement or its twin), or null without a Visual. The C++
## RemoteFollower tells it the body moved directly, as [method _on_network_interpolated] does.
func get_visual_placement() -> Object:
	return _smoother.get_placement() if _smoother and _smoother.slot >= 0 else null


## Its handle in the state store (TickStateComponent.get_store_handle), or -1 without one.
func get_store_handle() -> int:
	return _tick_state.get_store_handle() if _tick_state else -1


## How wide this pawn's body is: its collision capsule's (or sphere's, or cylinder's) radius, scaled, in metres. 0.4 without one.
## Found once.
func get_body_radius() -> float:
	if _body_radius < 0.0:
		_body_radius = 0.4
		var body := get_body_shape()
		if body and (body.shape is CapsuleShape3D or body.shape is SphereShape3D or body.shape is CylinderShape3D):
			_body_radius = float(body.shape.get(&"radius")) * absf(body.global_basis.get_scale().x)
	return _body_radius


## This pawn's collision shape node (its first CollisionShape3D child with a shape), or null. The CrowdMover sweeps it along a move
## to find walls. Found once.
func get_body_shape() -> CollisionShape3D:
	if _body_shape == null or not is_instance_valid(_body_shape):
		_body_shape = null
		for child in get_children():
			var shape := child as CollisionShape3D
			if shape and shape.shape:
				_body_shape = shape
				break
	return _body_shape


# The end of a run the pawn finishes itself, sleeping or not: its Visual glides to where the body is now. The crowd mover does this
# for the pawns it moves, all at once (VisualPlacer.note_runs).
func _finish_tick() -> void:
	if _smoother:
		_smoother.note_run(ticks_elapsed, _last_run_tick)


# Once its abilities have read this tick's input: the ControllerManager's bookkeeping (what was held, so the next tick can tell a press
# from a hold, and whether input went missing). Before the move, so the crowd mover needn't call each pawn back for it.
func _finish_input() -> void:
	if controller_manager:
		if replicate_look:
			_follow_look()
		controller_manager.finish_tick()


# replicate_look: the shown look follows the controller's once it has moved look_send_degrees, so a look held still is sent once.
func _follow_look() -> void:
	var step := deg_to_rad(look_send_degrees)
	var yaw_now := controller_manager.look_yaw
	var pitch_now := clampf(controller_manager.look_pitch, -PI * 0.5, PI * 0.5)
	if absf(angle_difference(shown_look_yaw, yaw_now)) >= step or absf(shown_look_pitch - pitch_now) >= step:
		shown_look_yaw = yaw_now
		shown_look_pitch = pitch_now


## True if this pawn sleeps this tick (pawn spec 15.3); not the same as frozen or paused. A rule of its state and the tick number
## only, so nothing extra rolls back and server and client sleep on the same ticks. It sleeps when sleep_when_idle is on, it's grounded
## and still, it isn't a check tick, and no effect or ability timer is running; its run also keeps it awake after a teleport.
func _can_sleep(tick: int) -> bool:
	if not sleep_when_idle or not grounded or velocity != Vector3.ZERO:
		return false
	if controller_manager and (controller_manager.move_input != Vector3.ZERO or controller_manager.held_actions != 0):
		return false
	if _is_check_tick(tick): # shared with skip_move_when_still
		return false
	if status_manager and not status_manager.can_sleep():
		return false
	return ability_manager == null or ability_manager.can_sleep()


# One of this pawn's check ticks, every sleep_check_ticks, staggered by entity id, when a sleeping or still pawn runs a full tick
# anyway so ground that went away under it is noticed.
func _is_check_tick(tick: int) -> bool:
	var stagger := entity_number()
	# "< ticks_elapsed" rather than "== 0", so a pawn running every Nth tick still finds the check tick that fell between its runs.
	# sleep_check_ticks is written for 60 ticks a second (scaling spec step 6).
	return posmod(tick + stagger, TickDriver.ticks_at_rate(sleep_check_ticks)) < ticks_elapsed


## Wakes a sleeping pawn: the tick driver runs it again from the next tick (it works out when it next runs, as after a load). Anything
## that could change a still pawn calls it; calling it on an awake pawn changes nothing.
func wake() -> void:
	due_tick = 0


## For the [AIBatchRunner], which runs before any pawn's input: if this pawn's AI step would run in its own input this tick, its place in
## the tick driver's order ([method TickDriver.registration_seq]); else -1. It does if the driver calls it (registered, due), it runs
## this tick (its load step: worked out here as its input would, once a tick), and it's alive with an AI that runs here.
func ai_run_order(tick: int) -> int:
	if ai == null or due_tick > tick or _frozen:
		return -1
	var order := TickDriver.registration_seq(self)
	if order < 0:
		return -1
	_prepare_run(tick)
	return order if _runs_this_tick and not is_dead() and runs_ai_here() else -1


## Makes sure the pawn runs by this tick: a sleeping pawn due later runs then instead; one due sooner (or now) is left as it is.
func wake_by(tick: int) -> void:
	if due_tick > tick:
		due_tick = tick


## The first tick after tick on which a rule that fires every interval ticks (where (tick + offset) is a multiple of interval) fires.
## Deadlines of schedules (the AI's sensing and decisions, check ticks), for sleeping until the next one.
static func next_fire_after(tick: int, offset: int, interval: int) -> int:
	if interval <= 1:
		return tick + 1
	var ahead := posmod(-(tick + offset), interval)
	return tick + (ahead if ahead > 0 else interval)


# The tick a sleeping pawn next needs to run: the soonest of its next check tick, its parts' deadlines and its step's next run.
func _sleeps_until(tick: int) -> int:
	var soonest := next_fire_after(tick, entity_number(), TickDriver.ticks_at_rate(sleep_check_ticks))
	# Input can come on any tick from a player (here or over the network) or a script's own controller; only nobody, or the AI
	# controller (whose input comes from the AI's behaviours, covered by the AI's deadline), lets it sleep past the next tick.
	if controller_manager:
		var in_charge := controller_manager.get_controller_in_charge()
		if controller_manager.has_player() or (in_charge != null and not in_charge is AIController):
			return tick + 1
	for deadline: int in [status_manager.next_deadline() if status_manager else -1, ability_manager.next_deadline() if ability_manager else -1,
			ai.next_deadline(tick) if ai else -1]:
		if deadline > tick and deadline < soonest:
			soonest = deadline
		elif deadline >= 0 and deadline <= tick:
			return tick + 1 # due now: next tick
	return maxi(soonest, _next_due_tick)


## True if a rule that fires every interval ticks, on the ticks where (tick + offset) is a multiple of interval, fired on this tick
## or on one this pawn skipped since its last run. For the AI's schedules and the like, so a pawn that runs every Nth tick keeps them
## (pawn spec 8.21). With ticks_elapsed 1, it's (tick + offset) % interval == 0.
func fired_since_last_run(tick: int, offset: int, interval: int) -> bool:
	return fires_in_run(tick, ticks_elapsed, offset, interval)


## The same rule for any run: true if a rule that fires every interval ticks (where (tick + offset) is a multiple of interval) fires
## on run_tick or on one of the run_length - 1 ticks before it. AISensingManager asks it about a pawn's next run, before that run
## happens, so both use one rule.
static func fires_in_run(run_tick: int, run_length: int, offset: int, interval: int) -> bool:
	return interval <= 1 or posmod(run_tick + offset, interval) < run_length


## The tick this pawn will next run after tick, if its step doesn't change before then. The same rule as _prepare_run, looking ahead
## from a tick it ran on: the first later tick that lines up with its step, or a whole step on. AISensingManager uses it to ask the
## worker-thread sensing job in time for a stepping pawn's next run.
func next_run_tick(tick: int) -> int:
	var step := _current_step()
	if step <= 1:
		return tick + 1
	# How many ticks until (tick + ahead + stagger) is a multiple of step; none within the step (ahead 0) means a whole step on, when
	# "a whole step has passed" makes it run.
	var ahead := posmod(-(tick + entity_number()), step)
	return tick + (ahead if ahead > 0 else step)


# The step this pawn runs at now, and the number that spreads a crowd's runs over the ticks. Shared by _prepare_run and
# next_run_tick, so both use the same rule.
func _current_step() -> int:
	return 1 if _has_a_player() else clampi(tick_step, 1, MAX_TICK_STEP)


# Works out, once per tick, whether this pawn runs this tick and how many ticks the run covers (pawn spec 8.21). Due when its step is
# 1, when it's never run, when the tick lines up with its step (spread by its own number), or when a whole step has passed since its
# last run (after its step changed). ticks_elapsed is the ticks since its last run, from 1 to MAX_TICK_STEP.
func _prepare_run(tick: int) -> void:
	if _prepared_tick == tick:
		return
	_prepared_tick = tick
	var step := _current_step()
	if step <= 1 or _last_run_tick < 0:
		_runs_this_tick = true
	else:
		var since := tick - _last_run_tick
		_runs_this_tick = since >= step or (since > 0 and posmod(tick + entity_number(), step) == 0)
	if _runs_this_tick: # on ticks it skips, ticks_elapsed keeps its last run's value
		ticks_elapsed = clampi(tick - _last_run_tick, 1, MAX_TICK_STEP) if _last_run_tick >= 0 else 1
		# After a run it slept through (until its next deadline), it stood still the whole time: this run is one step long, not the
		# ticks it slept, so nothing it does now is scaled by them (a knockback landing as it wakes).
		if _last_run_slept:
			ticks_elapsed = mini(ticks_elapsed, step)
		mark_state_changed() # a run changes it, so the store reads it this tick
		# next_run_tick's rule, from what's at hand: the next tick that lines up with its step, or a whole step on.
		_next_due_tick = tick + 1 if step <= 1 else tick + step - posmod(tick + entity_number(), step)


# Something that decides when it runs changed (a player took it or let go), so the driver asks it every tick until its next run.
func _forget_due_tick() -> void:
	due_tick = 0


## TickState restored our properties, but CharacterBody3D also keeps a private "on floor" flag that still holds what the body is
## doing now. Nothing can set it directly, so this makes the engine work it out again, then puts things back.
func _on_state_loaded(_tick: int) -> void:
	_prepared_tick = -1 # worked out again from the loaded _last_run_tick
	due_tick = 0
	if ability_manager:
		ability_manager.state_loaded()
	# The ControllerManager's previous_held_actions is restored by the TickState itself, as rollback state.
	var saved_position := position
	var saved_velocity := velocity
	if rebuild_floor_on_rollback: # see rebuild_floor_on_rollback
		var saved_snap := floor_snap_length
		floor_snap_length = 0.0
		velocity = Vector3.ZERO
		var rebuild_started := PerfScopes.begin()
		move_and_slide()
		PerfScopes.end(&"pawn.rollback_floor_rebuild", rebuild_started)
		floor_snap_length = saved_snap
		if grounded and not is_on_floor():
			apply_floor_snap()
	position = saved_position
	velocity = saved_velocity
	_moved_since_run = false # it stands where the loaded run left it
	if _smoother:
		_smoother.snap()


func _physics_process(delta: float) -> void:
	_fallback_tick += 1
	_tick_input(delta, _fallback_tick)
	_tick_simulate(delta, _fallback_tick)


# --- Multiplayer: optional hooks from NetworkEntity ---


## Works for a role that changes while running, as swapping pawns does.
func _on_network_role(entity: NetworkEntity) -> void:
	_entity = entity


## On a client, for a pawn someone else controls: it was just moved between snapshots, so Visual follows.
func _on_network_interpolated() -> void:
	if _smoother:
		_smoother.note_moved()


## On a client: a correction moved our body by this much.
func _on_network_corrected(jump: Variant) -> void:
	if jump is Vector3 and _smoother:
		_smoother.add_correction(jump)


# --- Helpers ---


static var _project_gravity := -1.0 # the project's gravity, read the first time it's needed


## Gravity in metres per second per second, from the gravity setting or else the project's.
func _gravity_strength() -> float:
	if gravity >= 0.0:
		return gravity
	if _project_gravity < 0.0:
		_project_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) # read once: a project setting
	return _project_gravity


## False for a pawn on a client that belongs to someone else. Whose input this is, is the ControllerManager's question
## (ControllerManager.decides_own_input).
func is_simulated_here() -> bool:
	return _entity == null or _entity.is_local or _entity.role == NetworkEntity.Role.AUTHORITY


# True while a player has this pawn (asked of its ControllerManager; a pawn without one never has a player).
func _has_a_player() -> bool:
	return controller_manager != null and controller_manager.has_player()


func _significance_manager() -> SignificanceManager:
	var game_mode: Node = get_node_or_null("/root/GameMode") if is_inside_tree() else null
	return game_mode.significance_manager if game_mode else null
