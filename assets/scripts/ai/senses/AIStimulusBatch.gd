# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## What one sense noticed in one pass: a stimulus per entity it sensed, and the entities it checked and missed. Memory applies it.
##
## Senses fill a batch and hand it to [method AIMemory.apply]; memory applies the stimuli with its columns' write rules, ordered by
## entity number, so the order a sense found them in never matters. Parallel packed arrays, one entry per stimulus, and no object per
## stimulus, so passing many around (footsteps in a crowd, from step 8g) stays cheap. A batch is reused: [method clear] it before a
## pass. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Stimuli".
## [codeblock]
## batch.clear()
## batch.add(target, 0.25, 0.25, target.global_position)   # seen: awareness and certainty gained, where it seems to be
## batch.add_miss(other)                                    # checked, not seen: it stops being "in view"
## pawn.ai.memory.apply(batch, tick)
## [/codeblock]
class_name AIStimulusBatch
extends RefCounted

## Each stimulus's entity number.
var entities := PackedInt64Array()
## Each stimulus's node, as an instance id (0 for none), kept by memory while it lives.
var instance_ids := PackedInt64Array()
## Awareness gained, 0 to 1.
var awareness_gains := PackedFloat32Array()
## Certainty gained, 0 to 1.
var certainty_gains := PackedFloat32Array()
## Where the entity seems to be.
var positions := PackedVector3Array()
## How exact the position is: 1 exact, less for a rough guess (hearing, a hit from far off). The sense has already blurred the
## position by it; memory keeps it.
var precisions := PackedFloat32Array()
## 1 where the entity was seen (sight): it's then in view, and its last seen tick moves. Heard or felt, it isn't.
var seen := PackedByteArray()
## Hostility each stimulus adds, 0 to 1: an act that makes the entity more of an enemy (a hit), already scaled by how certain the act
## was. Most stimuli add none.
var hostility_gains := PackedFloat32Array()
## An interaction each stimulus brings ([code]attacked_me[/code]), or empty: memory marks the tick in the column
## [code]<label>_at[/code].
var labels: Array[StringName] = []
## Each stimulus's team, where team_known is 1 (a pawn): memory writes its team's floor and cap from the team attitude table.
var teams := PackedInt64Array()
var team_known := PackedByteArray()
## Entities checked and not sensed (entity numbers), with their nodes' instance ids beside them.
var missed := PackedInt64Array()
var missed_instance_ids := PackedInt64Array()


## Adds a stimulus for this entity (a node). was_seen: false for a sense other than sight; label: an interaction, or empty;
## hostility_gain: what the act adds to its hostility.
func add(entity: Node, awareness_gain: float, certainty_gain: float, position: Vector3, precision := 1.0, was_seen := true,
		label: StringName = &"", hostility_gain := 0.0) -> void:
	entities.append(EntityNumber.of(entity))
	instance_ids.append(entity.get_instance_id())
	awareness_gains.append(awareness_gain)
	certainty_gains.append(certainty_gain)
	positions.append(position)
	precisions.append(precision)
	seen.append(1 if was_seen else 0)
	labels.append(label)
	hostility_gains.append(hostility_gain)
	var other := entity as Pawn
	teams.append(other.team if other else 0)
	team_known.append(1 if other else 0)


## Adds an entity that was checked and not sensed.
func add_miss(entity: Node) -> void:
	missed.append(EntityNumber.of(entity))
	missed_instance_ids.append(entity.get_instance_id())


## How many stimuli there are (misses not counted).
func size() -> int:
	return entities.size()


## True if there are no stimuli and no misses.
func is_empty() -> bool:
	return entities.is_empty() and missed.is_empty()


## Empties it for the next pass.
func clear() -> void:
	# Only the half in use: add() fills every stimulus array together and add_miss() both miss arrays, so each half's first array says
	# whether it holds anything. A sight refresh fills one half, and this runs for every sense pass.
	if not entities.is_empty():
		entities.clear()
		instance_ids.clear()
		awareness_gains.clear()
		certainty_gains.clear()
		positions.clear()
		precisions.clear()
		seen.clear()
		labels.clear()
		hostility_gains.clear()
		teams.clear()
		team_known.clear()
	if not missed.is_empty():
		missed.clear()
		missed_instance_ids.clear()
