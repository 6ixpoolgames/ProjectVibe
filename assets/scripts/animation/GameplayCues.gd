# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## Where gameplay cues go out to presentation (Unreal's gameplay cues): an ability starting, a clip's marker, a status effect coming
## or going. VFX (its VfxManager) listens to [signal fired] and plays an effect at the pawn's socket.
##
## A cue is a tag (the cue.* family, such as cue.ability.magic_missile.cast). Each comes with a key, (the pawn, the cue, the tick
## the action started, and a marker or effect if any), and fires once per key: a rollback re-running a tick, a snapshot correcting
## a start, or two sources noticing the same thing fire nothing more. Never while a rollback replays ticks. Presentation only: not
## replicated, not saved; derived on each machine from state it already has. Hits decided on the server come later, in a cue section
## of snapshots (docs/vfx/VFX_PROPOSAL.md section 3, kind b). Design: docs/animation/ANIMATION_PROPOSAL.md section 4.
## [codeblock]
## GameplayCues.hub().fired.connect(func(cue, pawn, data): ...)
## [/codeblock]
class_name GameplayCues
extends RefCounted

## A cue fired for a pawn. data has "key" (the Array it was keyed by) and whatever its source adds: "ability" (an AbilityBase),
## "effect" (an Effect), "marker" (a StringName), "started_at" (a tick).
signal fired(cue: StringName, pawn: Pawn, data: Dictionary)

## How long a key is remembered, in milliseconds: a cue with the same key within this time doesn't fire again.
const REMEMBER_MSEC := 10000

static var _hub: GameplayCues = null

var _seen := {} # hash of a key -> Time.get_ticks_msec() it fired
var _next_prune_msec := 0
## How many cues fired, and how many were dropped as repeats, for tests and readouts.
var fired_count := 0
var repeats := 0


## The one hub, made on first use.
static func hub() -> GameplayCues:
	if _hub == null:
		_hub = GameplayCues.new()
	return _hub


## Fires a cue for a pawn, once per key; with [param remember] off, every time (no key is kept: footsteps, many a second). False if it was a repeat, or a rollback is replaying ticks, or the cue is empty.
static func fire(cue: StringName, pawn: Pawn, key: Array, data := {}, remember := true) -> bool:
	if cue == &"" or TickDriver.is_resimulating():
		return false
	var cues := hub()
	if not remember: # one that can't come twice (a footstep, worked out once on this machine): no key kept
		cues.fired_count += 1
		data["key"] = key
		cues.fired.emit(cue, pawn, data)
		return true
	var now := Time.get_ticks_msec()
	var full_key := [pawn.get_instance_id() if pawn else 0, cue]
	full_key.append_array(key)
	var hashed := hash(full_key)
	if cues._seen.has(hashed) and now - int(cues._seen[hashed]) < REMEMBER_MSEC:
		cues.repeats += 1
		return false
	cues._seen[hashed] = now
	if now >= cues._next_prune_msec:
		cues._prune(now)
	cues.fired_count += 1
	data["key"] = key
	cues.fired.emit(cue, pawn, data)
	return true


## Forgets every key, so the same cues fire again (a new match, a test).
static func forget() -> void:
	hub()._seen.clear()


func _prune(now: int) -> void:
	_next_prune_msec = now + REMEMBER_MSEC
	for hashed: int in _seen.keys():
		if now - int(_seen[hashed]) >= REMEMBER_MSEC:
			_seen.erase(hashed)
