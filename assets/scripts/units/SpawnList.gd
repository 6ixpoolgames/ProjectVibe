# Written by Claude (claude-opus-5-5), 2026-11-29. History: units/CHANGELOG.md.
## The units a spawner fields, by weight: "three quarters swordsmen, a quarter archers".
##
## A designer resource. [method pick] gives the unit for a spawner's nth spawn: exact shares where the weights allow (a running count
## keeps a quarter archers a quarter, not a random quarter), the order the same on every machine and in every replay, since it depends
## only on the list and n. Design: pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md, "Factions and spawn lists".
class_name SpawnList
extends Resource

## The units, each with its weight in [member weights] at the same place.
@export var units: Array[PawnDefinition] = []
## How many of each, compared with the others (3 and 1: three quarters and a quarter). Missing weights count as 1.
@export var weights: Array[float] = []


## The unit for the nth spawn (0, 1, 2...): the one furthest behind its share after n spawns, ties to the earlier in the list. Null
## for an empty list.
func pick(n: int) -> PawnDefinition:
	if units.is_empty():
		return null
	var total := 0.0
	for i in units.size():
		total += _weight(i)
	if total <= 0.0:
		return units[posmod(n, units.size())]
	# How many of each the first n spawns gave, by the same rule, then the one behind its share for spawn n.
	var given := PackedInt64Array()
	given.resize(units.size())
	given.fill(0)
	var chosen := 0
	for spawn in n + 1:
		chosen = 0
		var behind := -INF
		for i in units.size():
			var lag := (spawn + 1) * _weight(i) / total - given[i]
			if lag > behind + 0.000001:
				behind = lag
				chosen = i
		given[chosen] += 1
	return units[chosen]


func _weight(i: int) -> float:
	return maxf(weights[i], 0.0) if i < weights.size() else 1.0
