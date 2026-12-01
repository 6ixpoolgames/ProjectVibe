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
	if units.is_empty() or n < 0:
		return null
	var total := 0.0
	for i in units.size():
		total += _weight(i)
	if total <= 0.0:
		return units[posmod(n, units.size())]
	# Each spawn's choice is kept as it's worked out (the list doesn't change while playing), so spawn n costs only the spawns not
	# worked out yet, not all n again: a spawner's count grows without end over a long match. The same sequence as before.
	if _given.size() != units.size():
		_picks.clear()
		_given.resize(units.size())
		_given.fill(0)
	while _picks.size() <= n:
		var spawn := _picks.size()
		var chosen := 0
		var behind := -INF
		for i in units.size():
			var lag := (spawn + 1) * _weight(i) / total - _given[i]
			if lag > behind + 0.000001:
				behind = lag
				chosen = i
		_given[chosen] += 1
		_picks.append(chosen)
	return units[_picks[n]]


var _picks := PackedInt32Array() # the unit index of each spawn worked out so far
var _given := PackedInt64Array() # how many of each those spawns gave


func _weight(i: int) -> float:
	return maxf(weights[i], 0.0) if i < weights.size() else 1.0
