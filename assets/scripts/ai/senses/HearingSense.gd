# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## Hearing: footsteps and noises from other teams' pawns, within a range that grows with how loud they are.
##
## A child of the pawn's [AISensingManager]. On each full pass it listens to what happened since the last one: a footstep from any
## candidate (another team's pawn in range) that was moving ([method AIStimulusSource.footstep_between]), and every noise reported
## with [method AINoise.report] by another team's pawn. One is heard within [member hearing_range] times its loudness (15 m at 1, a
## walking step; 22.5 m at 1.5, a sprinting one). Heard, it's a stimulus: [member awareness_gain] at the listener, falling to nothing
## at the edge, a little certainty, and its position blurred by [member precision]. It isn't seen: it never puts an entity in view or
## moves its last seen tick, and never replaces a sighting's position while that's in view. Friendly footsteps are never heard, so
## allies don't send each other searching. Only pawns are heard in tier 0. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Hearing".
class_name HearingSense
extends AISenseBase

## How far, in metres, a sound of loudness 1 is heard.
@export_range(0.5, 200.0, 0.5, "or_greater") var hearing_range := 15.0
## Awareness a sound gives right at the listener, falling in a straight line to nothing at the edge of its range.
@export_range(0.0, 1.0, 0.01) var awareness_gain := 0.25
## Certainty a sound gives right at the listener, falling the same way.
@export_range(0.0, 1.0, 0.01) var certainty_gain := 0.05
## How exact a heard position is: 1 exact, 0 anywhere within half its distance.
@export_range(0.0, 1.0, 0.01) var precision := 0.5

var _batch := AIStimulusBatch.new()
var _no_candidates: Array[Pawn] = [] # given with the job, whose own candidates are heard
var _heard_until := -1 # the tick of the last full pass; sounds after it are heard on the next
var _salt := 0
var _noise_ids := PackedInt64Array() # reused for memory's C++ half
var _noise_positions := PackedVector3Array()
var _noise_loudness := PackedFloat64Array()
var _noise_numbers := PackedInt64Array() # each noise source's entity number (EntityNumber.of)
var _noise_teams := PackedInt64Array() # its team when it's a pawn
var _noise_team_known := PackedByteArray() # 1 for a pawn, which has a team
var _hearing := PackedFloat64Array([0.0, 0.0, 0.0, 0.0]) # range, awareness gain, certainty gain, precision


func attached() -> void:
	_salt = hash(String(name))


## The range of the loudest common sound, a sprinting footstep, so the manager's one search finds every candidate it could hear.
func get_range() -> float:
	return hearing_range * AIStimulusSource.SPRINT_LOUDNESS


## [constant AISenseBase.BatchKind.HEARING] for a HearingSense itself; [constant AISenseBase.BatchKind.NONE] for a subclass.
func batch_kind() -> AISenseBase.BatchKind:
	return AISenseBase.BatchKind.HEARING if get_script() == HearingSense else AISenseBase.BatchKind.NONE


## For the AI batcher's call ([AISenseBatch]): the tick a full pass on tick hears from (sounds after it), as the pass works it out.
func window_start(tick: int) -> int:
	return _heard_until if _heard_until >= 0 else tick - (manager.full_interval_now() if manager else TickDriver.ticks_at_rate(10))


## For the AI batcher: a full pass on tick was done in its call, so the next one hears from there.
func heard_through(tick: int) -> void:
	_heard_until = tick


## Its settings in memory's order (range, awareness gain, certainty gain, precision), for the AI batcher's call.
func batch_settings() -> PackedFloat64Array:
	_hearing[0] = hearing_range
	_hearing[1] = awareness_gain
	_hearing[2] = certainty_gain
	_hearing[3] = precision
	return _hearing


## The salt its blurred positions use (from its name).
func salt() -> int:
	return _salt


func full_pass(candidates: Array[Pawn], tick: int) -> void:
	_listen(null, candidates, tick)


## The full pass with the sensing job's candidates: memory's C++ half reads them from the job itself
## ([method AIMemory.apply_hearing_from_job]), so no candidate list is built here and no entity number asked of each; the GDScript twin
## (and memory without its C++ half) hears the same pawns from [method AISensingManager.job_candidates].
func full_pass_prepared(job: Object, tick: int) -> void:
	_listen(job, _no_candidates, tick)


# One full pass: the job's candidates when job isn't null, else these.
func _listen(job: Object, given: Array[Pawn], tick: int) -> void:
	var memory := pawn.ai.memory if pawn and pawn.ai else null
	if memory == null:
		return
	var from := window_start(tick)
	_heard_until = tick
	if memory.writes_natively() and _hear_natively(memory, job, given, from, tick):
		return
	var candidates := manager.job_candidates(tick) if job else given
	_batch.clear()
	for candidate in candidates:
		if not is_instance_valid(candidate) or not is_foe(candidate) or candidate.is_dead() or not AIStimulusSource.can_be_heard(candidate):
			continue
		var speed := Vector2(candidate.velocity.x, candidate.velocity.z).length()
		var loudness := AIStimulusSource.footstep_between(candidate, EntityNumber.of(candidate), speed, from, tick)
		if loudness > 0.0:
			_hear(candidate, candidate.global_position, loudness, tick)
	for noise: Array in AINoise.between(from, tick):
		var source: Variant = noise[1]
		if not is_instance_valid(source) or not is_foe(source) or not AIStimulusSource.can_be_heard(source):
			continue
		_hear(source, noise[2], noise[3], tick)
	if not _batch.is_empty():
		memory.apply(_batch, tick)


# The same pass in memory's C++ half: the noises are checked here (they're rare, and their sources may not be pawns), the rest there,
# with the job's candidates when job isn't null. False if memory's C++ half couldn't (no job result: the GDScript pass runs).
func _hear_natively(memory: AIMemory, job: Object, candidates: Array[Pawn], from: int, tick: int) -> bool:
	_noise_ids.clear()
	_noise_positions.clear()
	_noise_loudness.clear()
	_noise_numbers.clear()
	_noise_teams.clear()
	_noise_team_known.clear()
	for noise: Array in AINoise.between(from, tick):
		var source: Variant = noise[1]
		if not is_instance_valid(source) or not is_foe(source) or not AIStimulusSource.can_be_heard(source):
			continue
		_noise_ids.append(source.get_instance_id())
		_noise_positions.append(noise[2])
		_noise_loudness.append(noise[3])
		_noise_numbers.append(EntityNumber.of(source))
		_noise_teams.append(source.team if source is Pawn else 0)
		_noise_team_known.append(1 if source is Pawn else 0)
	batch_settings()
	if job:
		return memory.apply_hearing_from_job(job, _noise_ids, _noise_positions, _noise_loudness, _noise_numbers, _noise_teams,
			_noise_team_known, _hearing, notices, from, tick, _salt)
	return memory.apply_hearing(candidates, _noise_ids, _noise_positions, _noise_loudness, _noise_numbers, _noise_teams, _noise_team_known,
		_hearing, notices, from, tick, _salt)


func _hear(source: Node, at: Vector3, loudness: float, tick: int) -> void:
	var reach := hearing_range * loudness
	var distance := pawn.global_position.distance_to(at)
	if reach <= 0.0 or distance > reach:
		return
	var strength := 1.0 - distance / reach
	var number := EntityNumber.of(source)
	_batch.add(source, awareness_gain * strength, certainty_gain * strength, blurred(at, precision, distance, tick, _salt ^ number),
			precision, false)
