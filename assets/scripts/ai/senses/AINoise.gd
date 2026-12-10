# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## Noises anything can make for the AI to hear: a gunshot, a door, a shout (Unreal's noise events). Static, nothing to add to a scene.
##
## [method report] notes a noise on this tick; each listener's [HearingSense] hears the noises since it last listened, within its
## range times the noise's loudness. Kept for a few ticks, so a pawn running every 4th tick still hears what happened between its
## runs. Footsteps aren't reported here: hearing works them out itself ([method AIStimulusSource.footstep_between]). Report a noise
## where the game is decided (offline or on the server), as the AI only runs there. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md,
## "Hearing".
## [codeblock]
## AINoise.report(gun_owner, muzzle.global_position, 3.0)   # heard three times as far as a footstep
## [/codeblock]
class_name AINoise
extends RefCounted

## How many ticks a noise is kept, written for 60 a second: longer than any listener's gap between full passes (its sensing
## interval, 10 by default, times the largest load step, 4), so every listener hears it once.
const KEPT_TICKS := 120

# Noises, oldest first: parallel arrays.
static var _ticks := PackedInt64Array()
static var _sources: Array = [] # the node that made it (untyped: it may be freed)
static var _positions := PackedVector3Array()
static var _loudness := PackedFloat32Array()


## Notes a noise source made at position this tick, loudness times its stimulus source's (1: heard within a listener's range).
static func report(source: Node, position: Vector3, loudness := 1.0) -> void:
	if source == null:
		return
	var tick := TickDriver.tick
	if not _ticks.is_empty() and tick < _ticks[_ticks.size() - 1]:
		clear() # the tick went back (a new match, a rollback): the noises noted for later ticks never happened
	_forget_before(tick - TickDriver.ticks_at_rate(KEPT_TICKS))
	_ticks.append(tick)
	_sources.append(source)
	_positions.append(position)
	_loudness.append(loudness * AIStimulusSource.loudness_of(source))


## The noises after from_tick up to to_tick, as [tick, source, position, loudness], oldest first. Sources may have been freed since.
static func between(from_tick: int, to_tick: int) -> Array:
	var out: Array = []
	for i in _ticks.size():
		if _ticks[i] > from_tick and _ticks[i] <= to_tick:
			out.append([_ticks[i], _sources[i], _positions[i], _loudness[i]])
	return out


## Every kept noise up to to_tick that a pawn could hear, as the AI batcher's call takes them ([AISenseBatch]), oldest first: [ticks,
## source instance ids, positions, loudness, the sources' entity numbers, their teams]. Only sources that are live pawns and can be
## heard ([method AIStimulusSource.can_be_heard]): [HearingSense] hears nothing else. Each listener's own checks (its window,
## not itself, a foe) are made in C++.
static func batch_columns(to_tick: int) -> Array:
	var ticks := PackedInt64Array()
	var ids := PackedInt64Array()
	var positions := PackedVector3Array()
	var loudness := PackedFloat64Array()
	var numbers := PackedInt64Array()
	var teams := PackedInt64Array()
	for i in _ticks.size():
		if _ticks[i] > to_tick:
			continue
		var source := _sources[i] as Pawn if is_instance_valid(_sources[i]) else null
		if source == null or not AIStimulusSource.can_be_heard(source):
			continue
		ticks.append(_ticks[i])
		ids.append(source.get_instance_id())
		positions.append(_positions[i])
		loudness.append(_loudness[i])
		numbers.append(EntityNumber.of(source))
		teams.append(source.team)
	return [ticks, ids, positions, loudness, numbers, teams]


## Forgets every noise. For tests, and when the tick goes back.
static func clear() -> void:
	_ticks.clear()
	_sources.clear()
	_positions.clear()
	_loudness.clear()


static func _forget_before(tick: int) -> void:
	var drop := 0
	while drop < _ticks.size() and _ticks[drop] < tick:
		drop += 1
	if drop == 0:
		return
	_ticks = _ticks.slice(drop)
	_sources = _sources.slice(drop)
	_positions = _positions.slice(drop)
	_loudness = _loudness.slice(drop)
