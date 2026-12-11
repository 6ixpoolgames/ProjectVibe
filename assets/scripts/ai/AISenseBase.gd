# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## The base for one AI sense, such as sight: notices other pawns and writes what it found into memory.
##
## A child of the pawn's [AISensingManager]. A sense never decides anything: it writes into the pawn's [AIMemory], with a gain saying
## how strongly it noticed. Extend it and override [method get_range] (how far it reaches, so the manager's one shared query covers
## every sense), [method full_pass] (candidates are the other-team pawns in range) and [method refresh] (a cheap check of the current
## target between full passes). A sense that listens for events (a hit, for [DamageSense]) connects in [method attached]. Senses
## hand memory what they noticed as an [AIStimulusBatch] ([method AIMemory.apply]). [SightSense], [HearingSense] and [DamageSense].
## Design: pawn spec 10.4 and 14; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Stimuli".
class_name AISenseBase
extends Node

## Which entities a sense notices, by the team attitude table ([TeamRegistry]).
enum Notices {
	HOSTILE, ## only those its team is hostile to from the start (another team, by default)
	NOT_FRIENDLY, ## any it isn't friendly with: neutrals too (the damage sense: an act brings them in)
}

## What a sense is to the AI batcher's sense phase ([AISenseBatch]), from [method batch_kind].
enum BatchKind {
	NONE, ## no batch form: its pawn's passes run on their own, in GDScript, as without the batcher
	SIGHT, ## SightSense's passes, done in the batch's C++ call
	HEARING, ## HearingSense's full pass, done in the batch's C++ call
	NOTHING_ON_PASSES, ## does nothing on passes and refreshes (it senses events, as DamageSense does)
}

## Which entities this sense notices.
@export var notices := Notices.HOSTILE

## Set by the AISensingManager.
var manager: AISensingManager = null
## The pawn this sense belongs to. Set by the AISensingManager.
var pawn: Pawn = null
## The timing scope names for its full passes and its refreshes, such as &"ai.sense.Sight.full" and &"ai.sense.Sight.refresh" (see
## [PerfScopes]). Made once by the manager.
var perf_full_name: StringName = &""
var perf_refresh_name: StringName = &""


func _init() -> void:
	set_process(false)
	set_physics_process(false)


## How far this sense reaches, in metres.
func get_range() -> float:
	return 0.0


## On each full pass. candidates are other-team pawns within the manager's query range.
func full_pass(_candidates: Array[Pawn], _tick: int) -> void:
	pass


## A full pass whose candidates the sensing job found ([code]AISensingJob[/code], a tick ago, on worker threads). By default the
## same as [method full_pass] with the job's candidates ([method AISensingManager.job_candidates]); a sense whose memory half can read
## the job itself overrides it, so no candidate list is built in GDScript ([SightSense], [HearingSense]).
func full_pass_prepared(_job: Object, tick: int) -> void:
	full_pass(manager.job_candidates(tick), tick)


## Between full passes, for the current target.
func refresh(_tick: int) -> void:
	pass


## Its form in the AI batcher's sense phase ([AISenseBatch]). [constant BatchKind.NONE] here: a game's own sense keeps its pawn's
## passes on their own, in GDScript, so its overrides run as written. The base's senses return theirs only when they are exactly that
## class, so a subclass that changes a pass isn't batched past its override.
func batch_kind() -> BatchKind:
	return BatchKind.NONE


## The sensing manager has set [member manager] and [member pawn]. Connect to what the sense listens to here.
func attached() -> void:
	pass


## True if the entity is one this sense notices: a pawn its team is hostile to, or (with [constant Notices.NOT_FRIENDLY]) any pawn it
## isn't friendly with. Only pawns are noticed in tier 0.
func is_foe(entity: Node) -> bool:
	var other := entity as Pawn
	if other == null or other == pawn or pawn == null:
		return false
	if notices == Notices.NOT_FRIENDLY:
		return not TeamRegistry.is_friendly(pawn.team, other.team)
	return TeamRegistry.is_hostile(pawn.team, other.team)


## Where an entity seems to be when sensed this roughly: position itself at precision 1, else up to half its distance times
## (1 - precision) away, flat, in a direction from the AI's deterministic random numbers, so every machine and replay agrees.
func blurred(position: Vector3, precision: float, distance: float, tick: int, salt: int) -> Vector3:
	if precision >= 1.0 or pawn == null or pawn.ai == null:
		return position
	var away := (1.0 - clampf(precision, 0.0, 1.0)) * distance * 0.5 * pawn.ai.random_unit_at(tick, salt)
	var angle := pawn.ai.random_unit_at(tick, salt + 1) * TAU
	return position + Vector3(cos(angle) * away, 0.0, sin(angle) * away)
