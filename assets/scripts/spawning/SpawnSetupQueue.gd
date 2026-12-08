# Written by Claude (claude-opus-5-5), 2026-12-08. History: spawning/CHANGELOG.md.
## A new pawn's setup that can wait, done over the ticks after its spawn instead of in the tick it appears: a few setup steps a tick,
## within a time budget, so a spawn doesn't make the tick it lands on (or the next) a spike.
##
## The [SpawnManager] owns one and runs it at the start of every tick (before_tick). Each pawn spawned in play gets a deadline, the
## tick its AI first thinks ([member AIManager.first_think_tick]); its steps run in order of deadline, then entity number, then the
## order they were added, as many a tick as fit in [member budget_ms], always at least one; on its deadline tick whatever is left runs
## whatever the budget. Only steps that can't change the simulation go here (the C++ decider's bridge, [method AIManager.prepare_ahead]):
## how many run in a tick depends on the machine, so the simulation must not see when they run. The deadline, which it does see, is a
## tick number, the same on every run and every machine. Spawning in general: spawning README.
class_name SpawnSetupQueue
extends RefCounted

## How long the queue may work a tick, in milliseconds of this machine's time. It always does at least one step a tick, and every
## step whose deadline has come, so this only spreads the work, never delays it past a deadline.
var budget_ms := 1.0

var _entries: Array = [] # [deadline tick, entity number, sequence, pawn instance id, Callable], kept sorted
var _sequence := 0


## Queues a setup step for this pawn, to run by the deadline tick at the latest.
func add(pawn: Pawn, deadline: int, step: Callable) -> void:
	if pawn == null or not step.is_valid():
		return
	var entry := [deadline, pawn.entity_number(), _sequence, pawn.get_instance_id(), step]
	_sequence += 1
	# A spawn's deadline is never earlier than those already queued from earlier ticks, so this almost always appends.
	var at := _entries.size()
	while at > 0 and _comes_before(entry, _entries[at - 1]):
		at -= 1
	_entries.insert(at, entry)


## How many steps wait.
func size() -> int:
	return _entries.size()


## True with nothing waiting.
func is_empty() -> bool:
	return _entries.is_empty()


## Forgets everything waiting (the match ended, a load began).
func clear() -> void:
	_entries.clear()


## A tick's share: every step due by this tick, then more in order while the budget lasts, at least one. Returns how many ran. A
## pawn gone since its step was queued is skipped.
func run(tick: int) -> int:
	if _entries.is_empty():
		return 0
	var started := Time.get_ticks_usec()
	var budget_usec := int(budget_ms * 1000.0)
	var done := 0
	while not _entries.is_empty():
		var entry: Array = _entries[0]
		var due: bool = int(entry[0]) <= tick
		if done > 0 and not due and Time.get_ticks_usec() - started >= budget_usec:
			break
		_entries.pop_front()
		var step: Callable = entry[4]
		if instance_from_id(int(entry[3])) != null and step.is_valid():
			step.call()
		done += 1
	return done


func _comes_before(a: Array, b: Array) -> bool:
	if a[0] != b[0]:
		return a[0] < b[0]
	if a[1] != b[1]:
		return a[1] < b[1]
	return a[2] < b[2]
