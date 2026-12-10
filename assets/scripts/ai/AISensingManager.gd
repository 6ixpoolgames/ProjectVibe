# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## Runs a pawn's AI senses on their turn, and finds the other-team pawns they may notice.
##
## A component of the pawn's AIManager with its [AISenseBase] nodes as children (SightSense by default). Every [member sense_interval_ticks] a full pass
## finds the other-team pawns within the longest sense's range, hands them to each sense, then has memory forget faded entries; every
## [member refresh_interval_ticks] in between, each sense refreshes the current target. Both are offset by the pawn's own number.
## With the navcore C++ library, a full pass's search, visibility and line of sight run on worker threads as a shared sensing job
## ([code]AISensingJob[/code]) between ticks; its answers match the main thread's, except for anything that moves a pawn between ticks.
## Design: pawn spec 10.4 and 8.21, scaling spec steps 1, 2 and 4.
class_name AISensingManager
extends Node

## Ticks (at 60 a second) between full passes: 10 is six a second.
@export_range(1, 600, 1, "or_greater") var sense_interval_ticks := 10:
	set(value):
		sense_interval_ticks = value
		_reset_schedule()
		for sense in _senses:
			if sense is SightSense:
				sense._settings_dirty = true # it hands the interval to memory's store
## Ticks between cheap refreshes of what's already in memory.
@export_range(1, 600, 1, "or_greater") var refresh_interval_ticks := 5:
	set(value):
		refresh_interval_ticks = value
		_reset_schedule()
## Physics layers the shared query looks on. Pawns are on layer 2.
@export_flags_3d_physics var candidate_mask := 2
## The most pawns one query returns.
@export_range(1, 256, 1, "or_greater") var max_candidates := 32

## Off, every sensing manager made from now on finds candidates with a physics query and checks sight on the main thread in
## GDScript, without the C++ pawn grid and sensing job. For tests comparing the two. Read once, when each manager is ready.
static var use_native := true
## Off, [method sensing_due] is always true: every run checks the schedule, as before the deadline. For tests comparing the two.
static var skip_idle_ticks := true

## The pawn this is a part of, or null.
var pawn: Pawn = null
## A tick deadline: the first tick after [member scheduled_tick] on which [method tick_sensing] has anything to do (a full pass or a
## refresh due, or the sensing job to ask for the next run's pass). [method AIManager.think_sense] skips the ticks before it, which do
## nothing, so a pawn with nothing due costs one check. 0: worked out again at the next call.
var next_sensing_tick := 0
## The tick [member next_sensing_tick] was worked out on, and the tick rate it was worked out at: a tick at or before it (the tick went
## back) or another rate counts as due.
var scheduled_tick := -1
var scheduled_rate := -1

## For the AI batcher ([AISenseBatch]): the senses that do something on passes, in tree order, and each one's
## [enum AISenseBase.BatchKind]. Filled when ready.
var batch_senses: Array[AISenseBase] = []
var batch_kinds: Array[int] = []

# The grid every pawn shares, built from SharedEntityTable's table, or null without the C++ library. See _shared_grid.
static var _grid: Object = null
# The sensing job every pawn shares, or null without it (see _shared_job); the managers whose full pass is next tick, collected
# during this tick; and the tick driver whose after_tick starts the job.
static var _job: Object = null
static var _due_next: Array[AISensingManager] = []
# Managers of stepping pawns, by the tick at whose end they ask the job (the tick before their next run), since they don't run in
# between to ask then. tick -> Array of managers.
static var _due_later: Dictionary = {}
static var _job_driver: Node = null

var _senses: Array[AISenseBase] = []
var _use_grid := false # decided once, when ready
var _use_job := false # decided once, when ready
var _batch_forms := false # every sense has a batch form (AISenseBase.batch_kind), decided when ready
var _asked_for_tick := -1 # the tick at whose end this manager last asked the job, so it asks once
var _sight: SightSense = null # the first sight sense, which the job serves
## The physics fallback (no C++ grid) asks for at least this many hits before keeping the nearest [member max_candidates].
const FALLBACK_MAX_RESULTS := 64

var _candidates: Array[Pawn] = [] # reused every pass
var _job_candidates_tick := -1 # the tick _candidates holds the job's candidates for (job_candidates), -1: not fetched
# The two intervals at the match's tick rate, worked out once (and again when the rate or a setting changes), so a tick's schedule
# check is two sums rather than function calls.
var _full_interval := 10
var _refresh_interval := 5
var _schedule_rate := -1 # the tick rate they were worked out at; -1: work them out again
# Reused for every query, so a pass makes no new query objects.
var _query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _enter_tree() -> void:
	var ai := get_parent() as AIManager
	pawn = ai.pawn if ai else null
	if pawn == null:
		push_warning("AISensingManager: its parent isn't a pawn's AIManager, so it senses nothing.")


func _ready() -> void:
	_senses.clear()
	_sight = null
	for child in get_children():
		if child is AISenseBase:
			child.manager = self
			child.pawn = pawn
			child.perf_full_name = StringName("ai.sense.%s.full" % child.name)
			child.perf_refresh_name = StringName("ai.sense.%s.refresh" % child.name)
			_senses.append(child)
			child.attached()
			if _sight == null and child is SightSense:
				_sight = child
	_query.shape = _sphere
	_use_grid = _shared_grid() != null and use_native
	# get_scheduler() is null with TickJobs.enabled off, even once the shared job exists.
	_use_job = _use_grid and _sight != null and TickJobs.get_scheduler() != null and _shared_job() != null
	batch_senses.clear()
	batch_kinds.clear()
	_batch_forms = true
	for sense in _senses:
		var kind := sense.batch_kind()
		if kind == AISenseBase.BatchKind.NONE:
			_batch_forms = false
		elif kind != AISenseBase.BatchKind.NOTHING_ON_PASSES:
			batch_senses.append(sense)
			batch_kinds.append(kind)


## True if this pawn's passes can run in the AI batcher's one C++ call ([AISenseBatch]): every sense has a batch form, the sensing job
## serves it, and memory's C++ half writes. Else they run here, on their own.
func can_batch() -> bool:
	return _batch_forms and _use_job and pawn != null and pawn.ai != null and pawn.ai.memory != null and pawn.ai.memory.writes_natively()


## For the AI batcher: a full pass on tick was done in its call (the hearing senses hear from there next time).
func batch_pass_done(tick: int) -> void:
	for i in batch_senses.size():
		if batch_kinds[i] == AISenseBase.BatchKind.HEARING:
			(batch_senses[i] as HearingSense).heard_through(tick)


## Every sense, in tree order.
func get_senses() -> Array[AISenseBase]:
	return _senses.duplicate()


## The ticks between full passes now, at the match's tick rate: [member sense_interval_ticks], or the AI's
## [member AIManager.interval_floor_ticks] if that's longer (a far-off pawn senses less often; SignificanceManager sets it).
func full_interval_now() -> int:
	return maxi(TickDriver.ticks_at_rate(sense_interval_ticks), _floor_ticks())


## The ticks between refreshes now, at the match's tick rate: [member refresh_interval_ticks], or the AI's interval floor if longer.
func refresh_interval_now() -> int:
	return maxi(TickDriver.ticks_at_rate(refresh_interval_ticks), _floor_ticks())


## The AI's interval floor changed ([member AIManager.interval_floor_ticks]): the schedule is worked out again at the next tick, and
## sight hands the new interval to memory's store.
func intervals_changed() -> void:
	_reset_schedule()
	for sense in _senses:
		if sense is SightSense:
			sense._settings_dirty = true


# The AI's interval floor at the match's tick rate, 0 without one.
func _floor_ticks() -> int:
	var floor_ticks := pawn.ai.interval_floor_ticks if pawn and pawn.ai else 0
	return TickDriver.ticks_at_rate(floor_ticks) if floor_ticks > 0 else 0


## [method AIManager.think] calls this each tick the pawn's AI runs.
## The first tick after tick with a full pass or a refresh due, on this pawn's schedule (staggered by its entity number). A sleeping
## pawn wakes for it.
func next_pass_after(tick: int) -> int:
	if pawn == null or _senses.is_empty():
		return tick + 100000000
	var offset := pawn.entity_number()
	return mini(Pawn.next_fire_after(tick, offset, full_interval_now()), Pawn.next_fire_after(tick, offset, refresh_interval_now()))


## The AI step's sensing: a full pass or a refresh when one falls due on this tick or one since the pawn's last run. covered: more
## ticks before this one to count as covered (the first step after the AI waited, [method AIManager.wait_to_think]). batch: the AI
## batcher's sense phase, which queues the pass or refresh instead when it can ([method can_batch]); null: done here, now.
func tick_sensing(tick: int, covered := 0, batch: AISenseBatch = null) -> void:
	if pawn == null or pawn.ai == null or pawn.ai.memory == null or _senses.is_empty():
		return
	var rate := TickDriver.get_tick_rate()
	if rate != _schedule_rate:
		_schedule_rate = rate
		_full_interval = full_interval_now() # written for 60 a second
		_refresh_interval = refresh_interval_now()
	var offset := pawn.entity_number()
	var interval := _full_interval
	# Pawn.fires_in_run's rule, written out: a pass fires on this run if one fell due on this tick or the ticks since its last run, so a
	# pawn running every Nth tick still gets the passes between its runs (pawn spec 8.21). Sight's awareness already fills by the real
	# ticks since its last check.
	var elapsed := maxi(pawn.ticks_elapsed, covered) # covered: ticks the AI waited before its first step (AIManager.wait_to_think)
	if interval <= 1 or posmod(tick + offset, interval) < elapsed:
		if batch and can_batch():
			batch.add_full(self, tick)
		else:
			full_pass(tick)
	elif _refresh_interval <= 1 or posmod(tick + offset, _refresh_interval) < elapsed:
		if batch and can_batch():
			batch.add_refresh(self, tick)
		else:
			_refresh_all(tick)
	_ask_ahead(tick, offset, interval)
	# Nothing to do until the next pass or refresh falls due, or the sensing job is to be asked for a full pass: _ask_ahead asks on a
	# run at most Pawn.MAX_TICK_STEP ticks before one. A run skipped before this deadline has no due tick since the last run that
	# called this, so it would have done nothing; the first run at or after it covers the due tick, as fires_in_run's window does.
	var next_full := Pawn.next_fire_after(tick, offset, interval)
	next_sensing_tick = maxi(tick + 1, mini(Pawn.next_fire_after(tick, offset, _refresh_interval), next_full - Pawn.MAX_TICK_STEP))
	scheduled_tick = tick
	scheduled_rate = rate


## Whether [method tick_sensing] may have something to do on tick: false only between [member scheduled_tick] and
## [member next_sensing_tick] at the same tick rate, with no ticks covered past a wait.
func sensing_due(tick: int, covered := 0) -> bool:
	return not skip_idle_ticks or covered > 0 or tick >= next_sensing_tick or tick <= scheduled_tick or scheduled_rate != TickDriver.get_tick_rate()


# The intervals and the deadline are worked out again at the next tick (a setting, the interval floor or the tick rate changed).
func _reset_schedule() -> void:
	_schedule_rate = -1
	next_sensing_tick = 0


# Each sense's refresh, timed on its own in detail (PerfScopes).
func _refresh_all(tick: int) -> void:
	for sense in _senses:
		var started := PerfScopes.begin_detailed() # each sense timed on its own, in detail (PerfScopes)
		sense.refresh(tick)
		PerfScopes.end(sense.perf_refresh_name, started)


# If its next run (Pawn.next_run_tick) will do a full pass, ask the sensing job for it at the end of the tick before that run, so
# the job's answer, which is always for the next tick, is for that run. That's this tick for a pawn running every tick. If a
# stepping pawn's step changes first, it runs on another tick, the answer goes unused, and that pass runs on the main thread.
# offset and interval: the pawn's entity number and its full pass interval now, as tick_sensing has them.
func _ask_ahead(tick: int, offset: int, interval: int) -> void:
	if not _use_job:
		return
	# Ticks until the next pass falls due after this one. The next run is at most a whole step away, so a pass further off than the
	# longest step can't be on it, and most ticks stop here without asking when the next run is.
	var to_next := posmod(-(tick + offset), interval) if interval > 1 else 1
	if to_next == 0:
		to_next = interval
	if to_next > Pawn.MAX_TICK_STEP:
		return
	var next_run := pawn.next_run_tick(tick)
	if not Pawn.fires_in_run(next_run, next_run - tick, offset, interval):
		return # no full pass on its next run
	# A repeat ask for the same tick is dropped (its step can shrink between runs, which would otherwise ask twice).
	if _asked_for_tick == next_run - 1:
		return
	_asked_for_tick = next_run - 1
	if next_run == tick + 1:
		_due_next.append(self)
	else:
		if not _due_later.has(next_run - 1):
			_due_later[next_run - 1] = []
		_due_later[next_run - 1].append(self)
	if _job_driver == null: # the TickDriver autoload, connected once for every manager
		_job_driver = TickDriver
		_job_driver.after_tick.connect(AISensingManager._start_job)


## One full pass now. [method tick_sensing] calls it on schedule; tests may call it directly.
func full_pass(tick: int) -> void:
	# The job's result for this tick, if it has one: each sense reads it (sight its numbers, hearing its candidates) or asks for the
	# same candidates the search below would have found (job_candidates).
	if _use_job and _job.has_result(pawn, tick):
		_job_candidates_tick = -1
		for sense in _senses:
			var started := PerfScopes.begin_detailed() # each sense timed on its own, in detail (PerfScopes)
			sense.full_pass_prepared(_job, tick)
			PerfScopes.end(sense.perf_full_name, started)
		_forget_old(tick)
		return
	var search_started := PerfScopes.begin_detailed()
	_find_candidates(tick)
	PerfScopes.end(&"ai.sense.search", search_started)
	for sense in _senses:
		var started := PerfScopes.begin_detailed()
		sense.full_pass(_candidates, tick)
		PerfScopes.end(sense.perf_full_name, started)
	_forget_old(tick)


# Memory drops what has faded away, after each full pass; timed as "ai.memory.forget".
func _forget_old(tick: int) -> void:
	var started := PerfScopes.begin_detailed()
	pawn.ai.memory.forget_old(tick)
	PerfScopes.end(&"ai.memory.forget", started)


## The candidates the sensing job found for this pawn's full pass on this tick, as pawns, nearest first: what a sense's
## [method AISenseBase.full_pass_prepared] hands its [method AISenseBase.full_pass] when it doesn't read the job itself. Listed once a
## pass, on the first ask. Empty without a job result for this tick.
func job_candidates(tick: int) -> Array[Pawn]:
	if _job_candidates_tick != tick:
		_job_candidates_tick = tick
		_candidates.clear()
		if _use_job and _job.has_result(pawn, tick):
			# assign copies the job's plain Array into the typed one, checking each item is a Pawn.
			_candidates.assign(_job.get_candidates(pawn, tick))
	return _candidates


## The longest range among the senses, in metres.
func get_range() -> float:
	var longest := 0.0
	for sense in _senses:
		longest = maxf(longest, sense.get_range())
	return longest


# The shared grid, from SharedEntityTable (which the swing hit checks share), or null without the C++ library. Pawns join its table themselves.
static func _shared_grid() -> Object:
	if _grid == null:
		_grid = SharedEntityTable.get_grid()
	return _grid


## The sensing job every pawn shares, or null without the C++ library or with TickJobs.enabled off. Made on first use.
static func shared_job() -> Object:
	return _shared_job()


# The shared sensing job, made on first use, or null without the C++ library or with TickJobs.enabled off.
static func _shared_job() -> Object:
	if _job == null and ClassDB.class_exists(&"AISensingJob") and _shared_grid() != null and TickJobs.get_scheduler() != null:
		_job = ClassDB.instantiate(&"AISensingJob")
		_job.setup(TickJobs.get_scheduler(), _grid)
		_job.set_geometry(SightGeometryFeeder.get_geometry()) # line of sight on the workers too
	return _job


# At the end of every tick (TickDriver.after_tick), asks the job for every pawn whose full pass is next tick, then starts it. Called
# every tick, even with nobody due, so last tick's results are dropped.
static func _start_job(_dt: float, tick: int) -> void:
	var due := _due_next
	_due_next = []
	# Plus the stepping pawns that asked ahead for this tick. Older entries (a rollback, a skipped tick) are dropped.
	if not _due_later.is_empty():
		for at: int in _due_later.keys():
			if at == tick:
				# One at a time: a manager freed since it asked (its pawn removed) can't go into the typed list, and append_array
				# would refuse the whole batch.
				for manager: Variant in _due_later[at]:
					if is_instance_valid(manager):
						due.append(manager)
			if at <= tick:
				_due_later.erase(at)
	for manager in due:
		if is_instance_valid(manager) and manager.is_inside_tree():
			manager._ask_job()
	_job.start(tick)
	if PerfScopes.detailed:
		# The pawn grid's main-thread time this tick (its rebuild, in start above or a tick's first query; sensing's queries and the
		# hit checks' find_touching), from C++.
		var grid_timings: PackedInt64Array = _grid.take_timings()
		PerfScopes.add(&"grid.pawns.build", grid_timings[0], grid_timings[1])
		PerfScopes.add(&"grid.pawns.query", grid_timings[2], grid_timings[3])


# This pawn's request, skipped in the same cases _find_candidates finds nothing, so that pass runs on the main thread and gives the
# same answer.
func _ask_job() -> void:
	if pawn == null or pawn.ai == null or pawn.ai.memory == null or not pawn.is_inside_tree():
		return
	# A pawn that died during this tick, after it asked: a dead pawn's AI doesn't run (Pawn._tick_input), so the pass won't happen.
	if pawn.is_dead():
		return
	if _nobody_to_find():
		return
	var reach := get_range()
	if reach <= 0.0:
		return
	_sight.ask_job(_job, reach, max_candidates)


func _find_candidates(tick: int) -> void:
	_candidates.clear()
	if _nobody_to_find():
		return # nobody on another team anywhere: nothing to find
	var reach := get_range()
	if reach <= 0.0 or not pawn.is_inside_tree():
		return
	if _use_grid:
		# assign copies the grid's plain Array into the typed one, checking each item is a Pawn.
		_candidates.assign(_grid.query(pawn.global_position, reach, pawn.team, pawn, max_candidates, tick))
		return
	_sphere.radius = reach
	_query.transform = Transform3D(Basis.IDENTITY, pawn.global_position)
	_query.collision_mask = candidate_mask
	_query.collide_with_areas = false
	# Jolt returns a query's hits in an order that can change from run to run (its docs say to sort them yourself), and a capped
	# query keeps whichever came first. So ask for more than needed, then keep the nearest max_candidates, ties by entity number:
	# the same pawns, in the same order, as the grid's query.
	var found: Array[Pawn] = []
	for hit in pawn.get_world_3d().direct_space_state.intersect_shape(_query, maxi(max_candidates * 4, FALLBACK_MAX_RESULTS)):
		var other := hit.collider as Pawn
		if other and other != pawn and other.team != pawn.team:
			found.append(other)
	var here := pawn.global_position
	found.sort_custom(func(a: Pawn, b: Pawn) -> bool:
		var da := here.distance_squared_to(a.global_position)
		var db := here.distance_squared_to(b.global_position)
		return da < db if da != db else a.entity_number() < b.entity_number())
	_candidates.assign(found.slice(0, max_candidates))


# True when no pawn anywhere is on another team, from the TeamRegistry module. Without the module, sensing looks every time.
func _nobody_to_find() -> bool:
	var game_mode: Node = get_node_or_null("/root/GameMode")
	var registry: TeamRegistry = game_mode.team_registry if game_mode else null
	return registry != null and registry.count_not_on_team(pawn.team) == 0
