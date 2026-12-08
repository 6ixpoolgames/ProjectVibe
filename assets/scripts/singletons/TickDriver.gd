# Written by Claude (claude-opus-5-5), 2026-11-04. History: singletons/CHANGELOG.md.
## Runs all gameplay in numbered, fixed-length ticks, online and offline. Autoload "TickDriver".
##
## Every machine runs it. Pawns, TickStateComponent and NetworkEntity register with it and get called once a tick, in phases, instead
## of in their own _physics_process; abilities, AI and netcode all run on it. [code]dt[/code] is always the fixed tick length.
## [codeblock]
## TickDriver.register(self)   # then write any of _tick_input(dt, tick), _tick_capture_input(tick),
##                             # _tick_simulate(dt, tick), _tick_record(tick); each is optional
## [/codeblock]
## One tick: the [member scheduler]'s actions due before it, [signal before_tick], input, capture input, simulate, the scheduler's actions
## due after simulate (hits), [signal after_simulate], record, commit, [signal after_tick]. Within a
## phase, lower [code]order[/code] runs first, then registration order. The commit writes every entity's state into [member store], the
## record of play at tick boundaries. A participant with a [code]due_tick[/code] property (a pawn) isn't called in input or simulate
## before that tick, so a pawn on a load step costs nothing on the ticks it skips. One with a [code]tick_phases_off[/code] property isn't
## called in the phases it leaves out ([method phases_changed]). Rollback and the load ladder are in the README.
## Design: state store spec 4 and 9, netcode spec 3 (rollback 3.5), scaling spec 7, pawn spec 8.21 (load ladder).
extends Node
class_name TickDriverSingleton

## Sent once a frame, before the frame's first tick. Not sent in a frame with no tick due.
signal before_tick_loop
## Sent at the start of each tick, before any phase. The netcode applies snapshots here, and may roll back from it.
signal before_tick(dt: float, tick: int)
## Sent at the end of each tick, after every phase. A rollback from here counts this tick as finished.
signal after_tick(dt: float, tick: int)
## Sent after every participant has simulated and the [member scheduler]'s actions due then (hits) have run, before anything is
## recorded (pawn spec 15.1). Not sent during a replay.
signal after_simulate(dt: float, tick: int)
## Sent once a frame, after the frame's last tick.
signal after_tick_loop
## Sent when the game starts or stops running slower than real time: [member sim_speed] fell below [member slowed_below], or came back
## above it. A game can show it (a "server busy" indicator); on a client, the netcode follows the server's pace on its own.
signal slowed_changed(slowed: bool)
## Sent when the game is held or let go ([method hold], [method release]): [param reasons] is every reason holding it now, empty once
## it runs again.
signal holds_changed(reasons: Array[StringName])
## Sent when play begins ([method begin_play]): tick play starts, and every entity has had its [code]_begin_play()[/code].
signal play_began(tick: int)
## Sent when a rollback's replay is over: it went back to from_tick and replayed up to to_tick.
signal after_rollback(from_tick: int, to_tick: int)
## State is back to from_tick and the replay is about to run. A correction can move a pawn here, and anything that must be ready
## before it moves (the ground, say) gets its chance now.
signal rollback_state_loaded(from_tick: int)

## The project setting for the tick rate. 0 or missing: the project's physics rate.
const TICK_RATE_SETTING := "project_base/network/tick_rate"
## Settings counted in ticks are written for 60 ticks a second, whatever rate a game runs at.
## [method ticks_at_rate] turns one into ticks at this match's rate.
const REFERENCE_RATE := 60

## Ticks per second; 0 is the project setting, else the physics rate. Fixed before a match (scaling spec 7): clients take the server's in
## the handshake. A dedicated server can set it with [code]-- --tick-rate=30[/code].
@export var tick_rate: int = 0:
	set(value):
		tick_rate = value
		_refresh_rate()
## Most ticks one frame may run; the rest of the time is dropped (the game slows down instead of freezing). The autoload sets
## Godot's [code]max_physics_steps_per_frame[/code] to match, since that limit is the one that really counts.
@export var max_ticks_per_frame: int = 3:
	set(value):
		max_ticks_per_frame = maxi(1, value)
		_apply_physics_rate()
## The catch-up budget, as a share of one tick's length (1.0: 16.7 ms at 60): a frame starts no more ticks than fit before their recent
## cost reaches it (the first always runs), and the rest of the time is dropped, so a slow machine runs the game slower instead of
## spending every frame catching up (the catch-up spiral: more ticks a frame, longer frames, more ticks due). Lower keeps frames shorter
## and slows the game sooner. 0: no budget, only [member max_ticks_per_frame]. Only the autoload uses it, through Godot's
## [code]max_physics_steps_per_frame[/code], so no physics step runs without a tick ([method ticks_within_budget]).
@export_range(0.0, 4.0, 0.05) var catch_up_budget := 1.0
## [member sim_speed] below this counts as slowed ([signal slowed_changed]).
@export_range(0.0, 1.0, 0.01) var slowed_below := 0.9
## On, the autoload sets Godot's physics rate to the tick rate, so there is one tick per physics step. Off, physics keeps the project's
## rate with ticks at another.
@export var physics_follows_tick_rate := true
## False pauses ticking.
@export var active: bool = true
## Ticks of history [member store] keeps: the deepest any reader needs (rollback, lag compensation, snapshot baselines). 0 (the
## default) sizes it from the history window at this tick rate ([method get_history_ticks]): 64 at 60 a second, 128 at 80. Applies while
## the store is empty, so set it (and the tick rate) before entities arrive.
@export_range(0, 1024, 1) var history_depth: int = 0:
	set(value):
		history_depth = value
		if store:
			store.set_depth(get_history_depth())
## On, the start of each tick checks every bound entity's nodes still hold what the last commit recorded, and warns about the ones that
## don't: something wrote around the store (state store spec 4). Costs a read of every gathered value; for finding such writes.
@export var verify_store_each_tick := false

## The central record of play ([code]StateStore[/code] in C++, or its twin [StateStoreGD]): every entity's state at the end of each
## tick. Untyped because it's one of two classes with the same calls.
var store: Object = null
## Use the C++ store when the library is there. Off: the GDScript twin, for comparing (tests take [code]-- --gdscript-store[/code]).
static var use_native_store: bool = true
## Entities the tripwire ([member verify_store_each_tick]) has caught, added up.
var store_mismatches: int = 0

## Actions booked for a tick and a point in it (hit delivery, delays), run in a fixed order (netcode spec 19.4). See [TickScheduler].
var scheduler := TickScheduler.new()

## Current tick number: the last tick that ran, 0 before any. Change it only with [method set_tick].
var tick: int = 0
## Time dilation multiplier: how fast ticks happen. 1.0 offline and on the server; on a client the netcode nudges it to keep its clock right.
var tick_factor: float = 1.0
## Ticks dropped by the [member max_ticks_per_frame] limit, plus time Godot dropped beyond its own limit; for diagnostics.
var dropped_ticks: int = 0
## How fast the game has run lately against real time, from 0 to 1, over half-second windows: 1.0 runs every tick due, 0.7 runs 7 in 10
## (the rest dropped by the catch-up budget or [member max_ticks_per_frame]). Only the autoload measures it; 1.0 elsewhere.
var sim_speed := 1.0
## True while [member sim_speed] is below [member slowed_below].
var slowed := false
## True during a loading phase: from [method wait_to_begin_play] until [method begin_play]. No ticks run; time is dropped, not owed.
var waiting_to_begin_play := false
var _holds: Array[StringName] = [] # why the game is held (hold), in the order they came
## Ticks run since the driver started, rollback replays left out; for diagnostics. Unlike [member tick], a jump ([method set_tick])
## doesn't move it.
var ticks_run: int = 0

## Sent when [member load_step] changes (see the load ladder in the README).
signal load_step_changed(step: int)
## The load ladder's rule (a [LoadLadder]), which the [SignificanceManager] sets while it runs; null: the step stays at 1 (unless
## [member load_step_override] says otherwise). The driver measures the load and applies the step; the rule decides it.
var load_ladder: Object = null
## 0: automatic. 1, 2 or 4: forced, for testing a level or a game that wants one.
@export_enum("Automatic:0", "1:1", "2:2", "4:4") var load_step_override := 0
## A rendered frame longer than a tick by more than this share counts as overloaded, at its length, whatever the ticks in it cost
## (drawing, Godot's own physics and per-frame scripts aren't in a tick's cost). Below it, a frame is taken to be waiting for vsync.
@export_range(0.0, 2.0, 0.05) var frame_overrun_margin := 0.1
## The most every AI pawn may run, as a step: 1 every tick, 2 every 2nd, 4 every 4th. Read it; set [member load_step_override] to force it.
var load_step := 1
## How much of its budget a tick has used lately, smoothed over about ten ticks: 1.0 is the whole tick's length.
var load_average := 0.0
var _last_frame_usec := 0 # when the last rendered frame's _process ran, for its length
var _frame_share := 0.0 # the last rendered frame's length as a share of a tick, when it ran clearly over one; else 0
const FRAME_SHARE_CAP := 1.5 # the most one overrunning frame counts as, as a share of a tick
var _physics_steps_this_frame := 0 # physics steps since the last rendered frame
var _fed_this_frame := 0.0 # game time advance() was fed since the last rendered frame
var _ticks_this_frame := 0 # ticks advance() ran since the last rendered frame
var _tick_usec_average := 0.0 # what a tick has cost lately, for the catch-up budget
var _steps_allowed := 3 # Godot's catch-up limit this frame: max_ticks_per_frame, or fewer under the catch-up budget
var _speed_window_time := 0.0 # sim_speed's window: game time due
var _speed_window_ticks := 0 # and ticks run
const SPEED_WINDOW := 0.5 # seconds of game time per sim_speed reading
var _fixed_fps := OS.get_cmdline_args().has("--fixed-fps") # frames are a fixed length, not the wall clock's
# REFACTOR: profile is a second way of timing work beside diagnostics' PerfScopes, with its own names and its own switch. One timing
# tool would be one place to look and one thing to learn (reusable).
## On, each tick phase adds up its time in microseconds into [member profile], for finding what's slow. Off, it costs a few flag checks
## per tick.
var profile_enabled: bool = false
## The entries of [member profile] that count things. The rest are times in microseconds.
const PROFILE_COUNTS: Array[String] = ["ticks", "rollbacks", "rollback_ticks"]
## Each phase's time in microseconds, plus the counts in [constant PROFILE_COUNTS], while [member profile_enabled] is on. Emptied by
## [method reset_profile].
var profile: Dictionary = {}
## Goes up by one each time a rollback loads old state, before its replay. Something that keeps live-only state, such as a move step's
## path, compares it with the count it last saw to know the pawn may have been put somewhere else.
var rollbacks_loaded := 0

var _rate: int = 60
var _accumulator: float = 0.0
var _resimulating := false
var _in_tick := false
var _in_phases := false           # inside a tick's phases; rollback isn't allowed then
var _in_simulate := false         # inside a tick's simulate phase (not a replay's); see is_in_simulate()
var _removed_now: Dictionary = {} # unregistered during the current tick

# Each entry keeps its object's id and phases (worked out once, at register) and the list stays in order as entries arrive, so a pawn
# spawning or dying costs no sort and no asking what functions it has.
var _entries: Array = []      # [{object, order, seq, id, phases}] in order: by order, then seq
var _registered: Dictionary = {} # instance id -> the seq of its entry
const _PHASE_INPUT := 1
const _PHASE_CAPTURE := 2
const _PHASE_PREDICTED := 4
const _PHASE_SYNCING := 8
const _PHASE_SIMULATE := 16
const _PHASE_RECORD := 32
const _PHASE_DUE := 64 # it has a due_tick, and isn't called in input or simulate before that tick
const _PHASE_SWITCHABLE := 128 # it has a tick_phases_off, read each time the phases are rebuilt
## The per-tick phases a participant can leave out while it has nothing to do in them, as bits of its [code]tick_phases_off[/code]
## property: input ([code]_tick_input[/code]), capture ([code]_tick_capture_input[/code]), simulate and record. See [method phases_changed].
const PHASE_INPUT := _PHASE_INPUT
const PHASE_CAPTURE := _PHASE_CAPTURE
const PHASE_SIMULATE := _PHASE_SIMULATE
const PHASE_RECORD := _PHASE_RECORD
var _input: Array = []        # participants per phase, rebuilt when the registry changes
var _capture: Array = []
var _simulate: Array = []
var _input_due := PackedByteArray()    # 1 where the participant at the same index in _input has a due_tick
var _simulate_due := PackedByteArray() # the same for _simulate
var _record: Array = []
var _predicted: Array = []    # participants that can be rolled back
var _syncing: Array = []      # participants that can update the collision world straight away
var _dirty := false
var _seq := 0


func _ready() -> void:
	_apply_physics_rate() # _init runs before the autoload is in the tree, so this is where it can apply


func _init() -> void:
	process_priority = -100 # tick before other nodes' own processing
	process_physics_priority = -100
	EntityRegistry.subscribe(self, EntityRegistry.Order.TICK_DRIVER, true) # pawns join the ticks as they join (entity_joined)
	if OS.get_cmdline_user_args().has("--gdscript-store"):
		use_native_store = false
	replace_store(null)
	# A dedicated server can set its rate at start-up ("-- --tick-rate=30"); it wins over the project setting. Clients take the server's.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tick-rate="):
			tick_rate = maxi(0, int(arg.trim_prefix("--tick-rate=")))
	_refresh_rate()


func _physics_process(delta: float) -> void:
	if active:
		_physics_steps_this_frame += 1 # for counting the time Godot drops (_process)
		advance(delta)


# Godot drops time beyond max_physics_steps_per_frame itself, before advance() sees it, so it's counted here once a rendered frame
# (a frame that ran the most steps and was longer than they cover) in dropped_ticks. Only the autoload, which sets Godot's limit.
func _process(delta: float) -> void:
	var steps := _physics_steps_this_frame
	var fed := _fed_this_frame
	var ran := _ticks_this_frame
	_physics_steps_this_frame = 0
	_fed_this_frame = 0.0
	_ticks_this_frame = 0
	var last_frame := _last_frame_usec
	_note_frame_length()
	if not active or waiting_to_begin_play or not _holds.is_empty() or not (is_inside_tree() and get_parent() == get_tree().root):
		return
	# Wall clock, not delta: when Godot drops time at its catch-up limit it also shortens the frame's delta to match, which would hide
	# the slowdown. Under --fixed-fps there's no wall clock to follow, so delta it is.
	var real := float(_last_frame_usec - last_frame) / 1000000.0 if last_frame > 0 and not _fixed_fps else delta
	real = minf(real, 1.0) # a hitch (loading, a breakpoint) isn't a slowed game
	_note_speed(real * tick_factor, ran)
	var limit := _steps_allowed
	_apply_catch_up_budget()
	if steps < limit:
		return
	# What advance() dropped is counted there; this is only what Godot never fed it.
	var dt := get_tick_dt()
	var behind := real * tick_factor - fed
	if behind >= dt:
		dropped_ticks += int(behind / dt)


## How many ticks the next frame may run under [member catch_up_budget], for ticks costing about [param tick_usec] each: as many as
## start before the budget is spent (the first always runs), at most [member max_ticks_per_frame]. With no budget, that limit.
func ticks_within_budget(tick_usec: float) -> int:
	if catch_up_budget <= 0.0 or tick_usec <= 0.0:
		return max_ticks_per_frame
	return clampi(ceili(catch_up_budget * get_tick_dt() * 1000000.0 / tick_usec), 1, max_ticks_per_frame)


# The budget works through Godot's own catch-up limit, set for the next frame from what ticks have cost lately: Godot then drops the
# time itself. Dropping it in advance() instead left Godot stepping the physics engine on steps that ran no tick, which moved bodies
# between ticks and broke determinism (the determinism check at 20 fps with the budget: an archer apart from tick 412).
func _apply_catch_up_budget() -> void:
	if not physics_follows_tick_rate:
		return
	_steps_allowed = ticks_within_budget(_tick_usec_average)
	if Engine.max_physics_steps_per_frame != _steps_allowed:
		Engine.max_physics_steps_per_frame = _steps_allowed


# sim_speed: ticks run against ticks due, over windows of SPEED_WINDOW, and slowed_changed when it crosses slowed_below.
func _note_speed(due_time: float, ran: int) -> void:
	_speed_window_time += due_time
	_speed_window_ticks += ran
	if _speed_window_time < SPEED_WINDOW:
		return
	sim_speed = clampf(_speed_window_ticks * get_tick_dt() / _speed_window_time, 0.0, 1.0)
	_speed_window_time = 0.0
	_speed_window_ticks = 0
	var now_slowed := sim_speed < slowed_below
	if now_slowed != slowed:
		slowed = now_slowed
		slowed_changed.emit(slowed)


# --- Registry ----------------------------------------------------------------------------------

## Adds a participant. [code]order[/code]: lower runs first within each phase; equal order keeps registration order. Registering twice
## changes nothing; during a tick it takes effect next tick. Gotcha: a participant that also has _physics_process must turn it off in _ready, not _enter_tree, or it ticks twice.
func register(participant: Object, order: int = 0) -> void:
	if participant == null:
		return
	var id := participant.get_instance_id()
	if _registered.has(id):
		return
	_registered[id] = _seq
	var entry := {"object": participant, "order": order, "seq": _seq, "id": id, "phases": _phases_of(participant)}
	_seq += 1
	# Kept in order: after every entry with the same or a lower order. Nearly always that's the end of the list, or a step or two
	# before it, so this loop is short.
	var at := _entries.size()
	while at > 0 and _entries[at - 1].order > order:
		at -= 1
	_entries.insert(at, entry)
	_dirty = true


## Swaps in a new, empty store (null: a fresh one of the kind [member use_native_store] picks). The driver makes its first store with
## it; tests use it to compare the two kinds. Entities already recorded stay in the old one, so call it before they arrive.
func replace_store(new_store: Object) -> void:
	if new_store == null:
		new_store = ClassDB.instantiate(&"StateStore") if use_native_store and ClassDB.class_exists(&"StateStore") else StateStoreGD.new()
	new_store.set_depth(get_history_depth())
	store = new_store


## Removes a participant. During a tick its calls stop at once (a pawn despawned mid-tick isn't simulated or recorded). Freed ones are dropped by themselves.
func unregister(participant: Object) -> void:
	if participant == null:
		return
	var id := participant.get_instance_id()
	if not _registered.has(id):
		return
	_registered.erase(id) # its entry is dropped the next time the phases are rebuilt
	_dirty = true
	if _in_tick:
		_removed_now[participant] = true


## [EntityRegistry]: a pawn joined, so it takes part in the ticks.
func entity_joined(entity: Node) -> void:
	register(entity)


## [EntityRegistry]: a pawn left.
func entity_left(entity: Node) -> void:
	unregister(entity)


## True if this participant is registered.
func is_registered(participant: Object) -> bool:
	return participant != null and _registered.has(participant.get_instance_id())


## The participant's place in the registration order (-1: not registered). Among participants of the same order, the phases call them
## in this order; a participant registered again goes to the end. For one that does others' work ahead of them in their own order (the
## AI batch runner).
func registration_seq(participant: Object) -> int:
	return _registered.get(participant.get_instance_id(), -1) if participant != null else -1


## How many participants are registered.
func get_participant_count() -> int:
	return _registered.size()


# Which phases a participant takes part in, as bits, from the functions it has.
func _phases_of(o: Object) -> int:
	var phases := 0
	if o.has_method(&"_tick_input"):
		phases |= _PHASE_INPUT
	if o.has_method(&"_tick_capture_input"):
		phases |= _PHASE_CAPTURE
	if o.has_method(&"_rollback_load") and o.has_method(&"_rollback_input") and o.has_method(&"_rollback_simulate") and o.has_method(&"_tick_record"):
		phases |= _PHASE_PREDICTED
	if o.has_method(&"sync_collision"):
		phases |= _PHASE_SYNCING
	if o.has_method(&"_tick_simulate"):
		phases |= _PHASE_SIMULATE
	if o.has_method(&"_tick_record"):
		phases |= _PHASE_RECORD
	if &"due_tick" in o:
		phases |= _PHASE_DUE
	if &"tick_phases_off" in o:
		phases |= _PHASE_SWITCHABLE
	return phases


## A participant's [code]tick_phases_off[/code] changed: the phases it leaves out (bits of [constant PHASE_INPUT],
## [constant PHASE_CAPTURE], [constant PHASE_SIMULATE], [constant PHASE_RECORD]) aren't called from the next tick on. For a
## participant with nothing to do in a phase most of the time (a server's AI pawn's NetworkEntity has no input to hand over), so a
## crowd doesn't pay a call each that does nothing. Rollback replays and collision syncs still reach it.
func phases_changed(participant: Object) -> void:
	if is_registered(participant):
		_dirty = true


# --- Time --------------------------------------------------------------------------------------

## Feeds elapsed time in and runs the ticks it covers, at most [member max_ticks_per_frame] (the rest is dropped and counted). Called every
## physics frame while [member active]; tests call it directly.
func advance(elapsed: float) -> void:
	if waiting_to_begin_play or not _holds.is_empty():
		return # a loading phase or a hold: the time isn't owed, so it's not counted as dropped either
	var dt := get_tick_dt()
	_accumulator += elapsed * tick_factor
	_fed_this_frame += elapsed * tick_factor
	if _accumulator < dt:
		return
	before_tick_loop.emit()
	var ran := 0
	while _accumulator >= dt and ran < max_ticks_per_frame:
		# A later tick in this frame must see where the last one left things, or touching pawns drift from a one-tick-per-frame run
		# (up to 21 cm in testing; netcode spec 4.2). Frames with one tick pay nothing.
		if ran > 0:
			_sync_collision_world()
		var started := Time.get_ticks_usec()
		_run_tick(dt)
		_tick_usec_average = lerpf(_tick_usec_average, float(Time.get_ticks_usec() - started), 0.1) if _tick_usec_average > 0.0 \
			else float(Time.get_ticks_usec() - started)
		_ticks_this_frame += 1
		_accumulator -= dt
		ran += 1
	if _accumulator >= dt: # hit a limit: drop the rest so we don't fall further behind
		var skipped := int(_accumulator / dt)
		dropped_ticks += skipped
		_accumulator -= skipped * dt
	after_tick_loop.emit()


## Holds the game, for a reason (a pause, an [OverloadGuard] letting the server catch up): no ticks run until every reason is let go
## ([method release]); the time isn't owed. Unlike a loading phase, play has begun, so nothing waits for [code]_begin_play()[/code].
## Holding twice for one reason does nothing.
func hold(reason: StringName) -> void:
	if _holds.has(reason):
		return
	_holds.append(reason)
	_accumulator = 0.0
	holds_changed.emit(_holds.duplicate())


## Lets go of one reason for holding the game; ticks run again once none is left. Letting go of one not held does nothing.
func release(reason: StringName) -> void:
	if not _holds.has(reason):
		return
	_holds.erase(reason)
	_accumulator = 0.0
	holds_changed.emit(_holds.duplicate())


## True while any reason holds the game ([method hold]).
func is_held() -> bool:
	return not _holds.is_empty()


## Every reason holding the game now: a copy.
func get_hold_reasons() -> Array[StringName]:
	return _holds.duplicate()


## Starts a loading phase (a [MatchStarter] does this): no ticks run until [method begin_play], so streaming, spawning and building the
## world can take as many frames as they need without the game moving; entities joining meanwhile wait for their
## [code]_begin_play()[/code] ([method EntityRegistry.wait_for_begin_play]). Tools that build the world in this phase do it outside ticks
## (ChunkStreamer.land_wanted_now, the spawners through SpawnManager's loading budget).
func wait_to_begin_play() -> void:
	waiting_to_begin_play = true
	_accumulator = 0.0
	EntityRegistry.wait_for_begin_play()


## Ends the loading phase: records every entity's row for the current tick (the state play starts from, as a load does), then every
## entity gets [code]_begin_play()[/code] ([method EntityRegistry.begin_play]), [signal play_began] is sent, and ticks run from the next
## frame. Does nothing outside a loading phase.
func begin_play() -> void:
	if not waiting_to_begin_play:
		return
	commit_now(tick)
	waiting_to_begin_play = false
	_accumulator = 0.0
	EntityRegistry.begin_play()
	play_began.emit(tick)


## Runs exactly one tick now, whatever the time. For tests and tools.
func step() -> void:
	before_tick_loop.emit()
	_run_tick(get_tick_dt())
	after_tick_loop.emit()


## Ticks per second this match runs at.
func get_tick_rate() -> int:
	return _rate


## The oldest past tick netcode reaches for, counted in ticks at 60 a second (0.8 s): a snapshot delta's baseline may be this old. The
## histories (the store, each TickStateComponent's rings, a client's baselines) are sized from it, at this match's rate.
const BASELINE_WINDOW_TICKS := 48
## Room past that window, counted at 60 a second, so a ring never wraps onto a baseline still in use.
const HISTORY_MARGIN_TICKS := 16


## The oldest baseline a snapshot delta may use, in ticks at this rate: [constant BASELINE_WINDOW_TICKS] converted once.
func get_baseline_age() -> int:
	return ticks_at_rate(BASELINE_WINDOW_TICKS)


## Ticks a history ring holds at this rate: the baseline window and its margin, rounded up to a power of two (64 at 60, 128 at 80).
func get_history_ticks() -> int:
	return nearest_po2(get_baseline_age() + ticks_at_rate(HISTORY_MARGIN_TICKS))


## Ticks of history the store keeps: [member history_depth], or [method get_history_ticks] when that's 0.
func get_history_depth() -> int:
	return history_depth if history_depth > 0 else get_history_ticks()


## A setting counted in ticks at the reference rate (60 a second) as ticks at this match's rate, so it lasts the same time: round(ticks
## × rate ÷ 60), at least 1 if the setting is above 0; 0 and negative come back unchanged. An 8-tick wind-up is 4 ticks at 30.
func ticks_at_rate(reference_ticks: int) -> int:
	if reference_ticks <= 0 or _rate == REFERENCE_RATE:
		return reference_ticks
	return maxi(1, roundi(reference_ticks * float(_rate) / REFERENCE_RATE))


## An amount added each tick at the reference rate (sight's fill_rate, say) as the amount each tick adds at this match's rate:
## amount × 60 ÷ rate.
func per_tick_at_rate(reference_amount: float) -> float:
	return reference_amount * REFERENCE_RATE / float(_rate)


## Length of one tick in seconds.
func get_tick_dt() -> float:
	return 1.0 / _rate


## Multiply velocity by this before move_and_slide (and divide after), which scales by Godot's physics delta, so a tick moves the pawn
## velocity × tick length even if tick_rate isn't the physics rate. 1.0 when they match.
func get_physics_factor() -> float:
	return float(Engine.physics_ticks_per_second) / _rate


## How far between the last tick and the next it is, 0 to 1. For smoothing visuals per rendered frame.
func get_interpolation_fraction() -> float:
	var physics_dt := 1.0 / Engine.physics_ticks_per_second
	var t := _accumulator + Engine.get_physics_interpolation_fraction() * physics_dt * tick_factor
	return clampf(t / get_tick_dt(), 0.0, 1.0)


## Seconds (as designers type them) to whole ticks. Any time above zero is at least one tick, so a short window never becomes zero.
func seconds_to_ticks(seconds: float) -> int:
	if seconds <= 0.0:
		return 0
	return maxi(1, ceili(seconds * _rate - 0.0001))


## Seconds as ticks at 60 a second, for writing a setting that's counted in ticks (pawn spec 16.1): 0.5 is 30.
func reference_ticks(seconds: float) -> int:
	return roundi(seconds * REFERENCE_RATE)


## A setting counted in ticks at 60 a second as seconds: 30 is 0.5.
func reference_seconds(reference_ticks_count: int) -> float:
	return reference_ticks_count / float(REFERENCE_RATE)


## Ticks to seconds at this match's rate.
func ticks_to_seconds(ticks: int) -> float:
	return ticks * get_tick_dt()


## Jumps to a tick number; the only way to change [member tick]. For a client setting its clock from the server's. Not allowed during a tick
## or a replay. Saved history stays valid, as each slot remembers which tick it holds.
func set_tick(new_tick: int) -> void:
	if _in_tick or _resimulating:
		push_warning("[TickDriver] set_tick(%d) ignored: not allowed during a tick or a replay" % new_tick)
		return
	tick = new_tick
	_accumulator = 0.0


## True while a rollback replays ticks. Cosmetic effects (sounds, particles) must not fire then.
func is_resimulating() -> bool:
	return _resimulating


## True while a tick runs, from before_tick to after_tick. A request aimed at another pawn's AI made then is queued for that pawn's next
## AI step (pawn spec 15.1), so it never depends on which pawn went first.
func is_in_tick() -> bool:
	return _in_tick


## True while a tick's simulate phase runs (not a replay's). An effect aimed at another entity then is queued and delivered from
## [signal after_simulate] (pawn spec 15.1).
func is_in_simulate() -> bool:
	return _in_simulate


## Rolls predicted participants back to how they ended from_tick, then replays every tick up to the last finished one (netcode spec 3.5).
## Only between ticks or from before_tick; else warns and returns false, as it does if nothing could load or from_tick is in the future. Rules in the README.
func rollback(from_tick: int) -> bool:
	if _in_phases or _resimulating:
		push_warning("[TickDriver] rollback(%d) ignored: not allowed during a tick's phases or another replay" % from_tick)
		return false
	var profile_started := Time.get_ticks_usec() if profile_enabled else 0
	var real_tick := tick
	var last_finished := tick - 1 if _in_tick else tick # from before_tick, the current tick hasn't run yet
	if from_tick < 0 or from_tick > last_finished:
		return false
	if _dirty:
		_rebuild_phases()
	# On from here, so load hooks count as part of the replay: they can't start another, and effects
	# they guard with is_resimulating() stay quiet.
	_resimulating = true
	var loaded := _load_for_rollback(from_tick)
	if loaded.is_empty():
		_resimulating = false
		return false
	# Bodies replaying together must see each other's replayed positions. One body alone never hits
	# itself, so the usual client replay of just its own pawn skips this and pays nothing.
	var to_sync: Array = []
	if loaded.size() > 1:
		to_sync = loaded.filter(func(p): return p.has_method(&"sync_collision"))
	for p in to_sync:
		p.sync_collision()
	for p in loaded:
		if is_instance_valid(p) and p.has_method(&"_rollback_after_load"):
			p._rollback_after_load(from_tick)
	rollbacks_loaded += 1
	rollback_state_loaded.emit(from_tick)
	# The re-run rewrites these entities' rows in the store, tick by tick.
	var handles := PackedInt64Array()
	for p in loaded:
		if is_instance_valid(p) and p.has_method(&"get_store_handle"):
			var handle: int = p.get_store_handle()
			if handle >= 0:
				handles.append(handle)
	var dt := get_tick_dt()
	for t in range(from_tick + 1, last_finished + 1):
		tick = t
		for p in loaded:
			if is_instance_valid(p):
				p._rollback_input(t)
		for p in loaded:
			if is_instance_valid(p):
				p._rollback_simulate(dt, t)
		for p in loaded:
			if is_instance_valid(p):
				p._tick_record(t)
		_commit_entities(t, handles)
		for p in to_sync:
			if is_instance_valid(p):
				p.sync_collision()
	tick = real_tick
	# Lets following entities go back to what they had before the replay.
	for p in loaded:
		if is_instance_valid(p) and p.has_method(&"_rollback_finished"):
			p._rollback_finished()
	_resimulating = false
	if profile_enabled:
		profile["rollback"] += Time.get_ticks_usec() - profile_started
		profile["rollbacks"] += 1
		profile["rollback_ticks"] += last_finished - from_tick
	after_rollback.emit(from_tick, last_finished)
	return true


## Loads resimulated participants, then following ones near them (far-away followers are skipped, which keeps a swarm affordable).
## Empty if no resimulated participant could load.
func _load_for_rollback(from_tick: int) -> Array:
	var loaded: Array = []
	var following: Array = []
	for p in _predicted:
		if not is_instance_valid(p):
			continue
		if p.has_method(&"is_following_server") and p.is_following_server():
			following.append(p)
		elif p._rollback_load(from_tick):
			loaded.append(p)
	if loaded.is_empty():
		return loaded
	var centres: Array = []
	for p in loaded:
		if p.has_method(&"get_rollback_centre"):
			var centre: Variant = p.get_rollback_centre()
			if centre != null:
				centres.append(centre)
	var joined: Array = []
	for p in following:
		if p.wants_to_join_rollback(centres) and p._rollback_load(from_tick):
			joined.append(p)
	# Following ones go first in each replayed tick, so a resimulated entity reading their properties sees that tick's values.
	return joined + loaded


## Records every entity's row for [param tick] now, outside a tick, as a tick's end does: for a load ([SaveGame]), so the history holds
## the loaded state at the loaded tick. Not during a tick or a replay.
func commit_now(tick: int) -> void:
	if _in_tick or _resimulating or store == null:
		return
	_commit(tick)


## The commit: every active entity's row for this tick into the store, in one pass. Entities the store can't read by itself (still
## being matched, or a node gone) are handed to their owner's [code]_store_gather(handle, tick)[/code].
func _commit(t: int) -> void:
	_gather_unfinished(store.commit(t), t)


func _commit_entities(t: int, handles: PackedInt64Array) -> void:
	if not handles.is_empty():
		_gather_unfinished(store.commit_entities(t, handles), t)


func _gather_unfinished(unfinished: PackedInt64Array, t: int) -> void:
	for handle in unfinished:
		var owner_node: Object = store.get_owner(handle)
		if owner_node and owner_node.has_method(&"_store_gather"):
			owner_node._store_gather(handle, t)


# The tripwire: the nodes at the start of a tick must hold what the last tick committed.
func _verify_store(last_tick: int) -> void:
	var differ: PackedInt64Array = store.verify_nodes(last_tick)
	if differ.is_empty():
		return
	store_mismatches += differ.size()
	var names: Array = []
	for handle in differ.slice(0, 5):
		var owner_node: Object = store.get_owner(handle)
		names.append(str(owner_node.get_parent().name) if owner_node is Node and owner_node.get_parent() else str(owner_node))
	push_warning("[TickDriver] %d entities changed outside a tick since tick %d (something wrote around the store): %s" % [differ.size(), last_tick, ", ".join(names)])


## Brings every body's collision up to date between two ticks of one frame. One body alone never collides with itself, so this only
## matters for two or more.
func _sync_collision_world() -> void:
	if _dirty:
		_rebuild_phases()
	if _syncing.size() < 2:
		return
	for p in _syncing:
		# Following entities don't move during simulation, and this runs when the machine is already behind, so a swarm mustn't add to it.
		if is_instance_valid(p) and not (p.has_method(&"is_following_server") and p.is_following_server()):
			p.sync_collision()


## Empties the timing record. See [member profile_enabled].
func reset_profile() -> void:
	profile = {"ticks": 0, "before_tick": 0, "input": 0, "capture": 0, "simulate": 0, "record": 0, "commit": 0, "after_tick": 0, "rollback": 0, "rollbacks": 0, "rollback_ticks": 0}


## True where gameplay outcomes are decided. Offline: always. Online: the server.
func is_authority() -> bool:
	if not is_inside_tree() or multiplayer == null or multiplayer.multiplayer_peer == null:
		return true
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return true
	return multiplayer.is_server()


# --- Internals ---------------------------------------------------------------------------------

func _run_tick(dt: float) -> void:
	var tick_started := Time.get_ticks_usec() # for the load ladder
	if _dirty:
		_rebuild_phases()
	if verify_store_each_tick:
		_verify_store(tick)
	# On the tick, before it runs: delays such as respawns. Objects they add or remove join the phases now, between ticks.
	if scheduler.run_due(TickScheduler.Point.BEFORE_TICK, tick + 1) > 0 and _dirty:
		_rebuild_phases()
	tick += 1
	ticks_run += 1
	_in_tick = true
	var mark := Time.get_ticks_usec() if profile_enabled else 0
	before_tick.emit(dt, tick)
	mark = _profile_phase(&"before_tick", mark)
	_in_phases = true # rollback is refused from here until the phases end
	_run_phases(dt, mark, tick_started, PerfScopes.detailed and PerfScopes.enabled)


# The tick's end, after its phases: the commit, after_tick, the load ladder.
func _finish_tick_phases(dt: float, mark: int, tick_started: int) -> void:
	_commit(tick)
	mark = _profile_phase(&"commit", mark)
	# Cleared before after_tick, so the finished tick counts as finished for a rollback from that signal
	_in_phases = false
	_in_tick = false
	after_tick.emit(dt, tick)
	_profile_phase(&"after_tick", mark)
	if profile_enabled:
		profile["ticks"] += 1
	_removed_now.clear()
	_note_tick_cost(Time.get_ticks_usec() - tick_started, dt) # the load ladder


# The tick's phases: input, capture, simulate (then hits and after_simulate), record, then _finish_tick_phases. A participant with a
# due_tick (a pawn on a load step) isn't called before it: pawns grouped by step (state store spec 9). With timed on, for profiling
# (PerfScopes.detailed), each call adds to "driver.<phase>.<kind>", the kind being the participant's class (a pawn's: pawn_ai or
# pawn_player, as it is on that tick), and each participant passed over before its due_tick counts a call of "driver.<phase>.not_due"
# with no time. One loop for both, so they can't drift apart; the plain path pays a branch per call.
func _run_phases(dt: float, mark: int, tick_started: int, timed: bool) -> void:
	for i in _input.size():
		var p = _input[i] # untyped: a freed one can't go in an Object variable, and is dropped below
		if not is_instance_valid(p):
			_dirty = true
		elif _input_due[i] == 1 and p.due_tick > tick:
			if timed:
				PerfScopes.add(&"driver.input.not_due", 0)
		elif _removed_now.is_empty() or not _removed_now.has(p):
			if timed:
				var started := Time.get_ticks_usec()
				p._tick_input(dt, tick)
				PerfScopes.end(_timed_name(&"input", p), started)
			else:
				p._tick_input(dt, tick)
	mark = _profile_phase(&"input", mark)
	# Inputs are saved here, after all of them are written and before simulate can consume them
	for p in _capture:
		if not is_instance_valid(p):
			_dirty = true
		elif _removed_now.is_empty() or not _removed_now.has(p):
			if timed:
				var started := Time.get_ticks_usec()
				p._tick_capture_input(tick)
				PerfScopes.end(_timed_name(&"capture", p), started)
			else:
				p._tick_capture_input(tick)
	mark = _profile_phase(&"capture", mark)
	_in_simulate = true
	for i in _simulate.size():
		var p = _simulate[i]
		if not is_instance_valid(p):
			_dirty = true
		elif _simulate_due[i] == 1 and p.due_tick > tick:
			if timed:
				PerfScopes.add(&"driver.simulate.not_due", 0)
		elif _removed_now.is_empty() or not _removed_now.has(p):
			if timed:
				var started := Time.get_ticks_usec()
				p._tick_simulate(dt, tick)
				PerfScopes.end(_timed_name(&"simulate", p), started)
			else:
				p._tick_simulate(dt, tick)
	_in_simulate = false
	var hits_started := PerfScopes.begin() # timed for diagnostics, as pawn.hits
	if scheduler.run_due(TickScheduler.Point.AFTER_SIMULATE, tick) > 0: # hits booked during simulate, in a fixed order (pawn spec 15.1)
		PerfScopes.end(&"pawn.hits", hits_started)
	after_simulate.emit(dt, tick)
	mark = _profile_phase(&"simulate", mark)
	for p in _record:
		if not is_instance_valid(p):
			_dirty = true
		elif _removed_now.is_empty() or not _removed_now.has(p):
			if timed:
				var started := Time.get_ticks_usec()
				p._tick_record(tick)
				PerfScopes.end(_timed_name(&"record", p), started)
			else:
				p._tick_record(tick)
	mark = _profile_phase(&"record", mark)
	_finish_tick_phases(dt, mark, tick_started)


var _timed_names := {} # "<phase>" -> {kind: the scope's name}, made as kinds turn up


# The scope a participant's call is timed under in _run_phases (timed): "driver.<phase>.<kind>". A pawn's kind is pawn_player while a
# player has it, else pawn_ai with an AI, else pawn; anything else's is its script's class name (or its engine class).
func _timed_name(phase: StringName, p: Object) -> StringName:
	var kind: StringName
	if &"controller_manager" in p and &"ai" in p: # a pawn, asked without naming its class (the autoload loads before it)
		var controllers: Object = p.controller_manager
		kind = &"pawn_player" if controllers and controllers.has_player() else (&"pawn_ai" if p.ai else &"pawn")
	else:
		var script: Script = p.get_script()
		kind = script.get_global_name() if script and script.get_global_name() != &"" else StringName(p.get_class())
	var names: Dictionary = _timed_names.get(phase, {})
	if names.is_empty():
		_timed_names[phase] = names
	var name: Variant = names.get(kind)
	if name == null:
		name = StringName("driver.%s.%s" % [phase, kind])
		names[kind] = name
	return name


## The settings a start menu may offer before a match (MatchOptionsPanel.add_from_autoloads): forcing the load step. The ladder's own
## switch is the SignificanceManager's.
func get_match_options() -> PackedStringArray:
	return PackedStringArray(["load_step_override"])


# One tick's cost in microseconds: the load average, and the step the load ladder's rule picks (pawn spec 8.21; see the README).
func _note_tick_cost(microseconds: int, dt: float) -> void:
	# A tick's own cost leaves out what the rest of the frame costs (Godot's physics step, drawing, per-frame scripts). A rendered frame
	# that ran clearly longer than a tick is overloaded whatever the ticks cost, so its length counts instead.
	var share := maxf(float(microseconds) / maxf(dt * 1000000.0, 1.0), _frame_share)
	load_average = lerpf(load_average, share, 0.1)
	if load_step_override > 0:
		_set_load_step(load_step_override)
	elif load_ladder:
		_set_load_step(load_ladder.next_step(share, load_average, load_step, self))
	else:
		_set_load_step(1)


# Measures each rendered frame's length, wall clock, for the ladder. With vsync a frame lasts a whole refresh even when it's light, so
# only a frame clearly longer than a tick (by frame_overrun_margin, as a missed refresh is) counts. Only the autoload: test drivers get
# frames too, and their ladders must hear only the costs a test feeds them.
func _note_frame_length() -> void:
	var now := Time.get_ticks_usec()
	var length := now - _last_frame_usec if _last_frame_usec > 0 else 0
	_last_frame_usec = now
	if not (is_inside_tree() and get_parent() == get_tree().root):
		return
	var share := float(length) / maxf(get_tick_dt() * 1000000.0, 1.0)
	# Capped, so one long frame (a hitch) only nudges the average, and doesn't break a comfortable run the ladder needs before trying a
	# lower step; frames that keep running over still lift it past raise_above.
	_frame_share = minf(share, FRAME_SHARE_CAP) if share > 1.0 + frame_overrun_margin else 0.0


func _set_load_step(wanted: int) -> void:
	var allowed := 4 if wanted >= 4 else (2 if wanted >= 2 else 1)
	if allowed == load_step:
		return
	load_step = allowed
	load_step_changed.emit(load_step)


## Adds the time since mark to this phase, and returns the new mark.
func _profile_phase(phase: StringName, mark: int) -> int:
	if not profile_enabled:
		return 0
	var now := Time.get_ticks_usec()
	profile[phase] = int(profile.get(phase, 0)) + now - mark
	return now


## Sorts participants and splits them by the phase methods they have. Only runs when the registry changed. Also drops freed participants.
func _rebuild_phases() -> void:
	_dirty = false
	# One pass: entries unregistered since (id gone, or owned by a newer entry of the same object) and freed ones are dropped.
	var kept: Array = []
	for e in _entries:
		if _registered.get(e.id, -1) != e.seq:
			continue
		if not is_instance_valid(e.object):
			_registered.erase(e.id)
			continue
		kept.append(e)
	_entries = kept
	_input.clear()
	_capture.clear()
	_simulate.clear()
	_input_due.clear()
	_simulate_due.clear()
	_record.clear()
	_predicted.clear()
	_syncing.clear()
	for e in _entries:
		var o: Object = e.object
		var phases: int = e.phases
		if phases & _PHASE_SWITCHABLE: # only the per-tick phases can be left out; rollback and collision syncs still reach it
			phases &= ~(int(o.tick_phases_off) & (_PHASE_INPUT | _PHASE_CAPTURE | _PHASE_SIMULATE | _PHASE_RECORD))
		var due := 1 if phases & _PHASE_DUE else 0
		if phases & _PHASE_INPUT:
			_input.append(o)
			_input_due.append(due)
		if phases & _PHASE_CAPTURE:
			_capture.append(o)
		if phases & _PHASE_PREDICTED:
			_predicted.append(o)
		if phases & _PHASE_SYNCING:
			_syncing.append(o)
		if phases & _PHASE_SIMULATE:
			_simulate.append(o)
			_simulate_due.append(due)
		if phases & _PHASE_RECORD:
			_record.append(o)


func _refresh_rate() -> void:
	var r := tick_rate
	if r <= 0:
		r = ProjectSettings.get_setting(TICK_RATE_SETTING, 0)
	if r <= 0:
		r = Engine.physics_ticks_per_second
	_rate = maxi(1, r)
	_apply_physics_rate()
	# The history follows the rate. Only while the store is empty (set_depth refuses otherwise): a match's rate is set before its
	# entities arrive (a client's at the server's WELCOME).
	if store and history_depth <= 0:
		store.set_depth(get_history_depth())


# Sets Godot's physics rate and catch-up limit to the driver's. Only the autoload (not a test's own driver), and only in the tree.
func _apply_physics_rate() -> void:
	if not (physics_follows_tick_rate and is_inside_tree() and get_parent() == get_tree().root):
		return
	if Engine.physics_ticks_per_second != _rate:
		Engine.physics_ticks_per_second = _rate
	# Godot's catch-up limit follows this one, so a frame never runs more ticks than max_ticks_per_frame (see there).
	_steps_allowed = max_ticks_per_frame
	Engine.max_physics_steps_per_frame = max_ticks_per_frame
