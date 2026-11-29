# Written by Claude (claude-opus-5-5), 2026-11-17. History: ai/CHANGELOG.md.
## The base for a condition: one check a behaviour needs to pass before it may run, made of plain data.
##
## A behaviour runs only while all its conditions pass ([method AIBehaviourBase.all_conditions]). A condition reads named numbers from
## the pawn's [AIInputs], never game objects, so the C++ decider ([code]AIDecider[/code]) can make the same check for a crowd. The
## kinds, each a Resource made in the inspector, are [AICompareCondition], [AIChanceCondition], [AIAnyCondition] and [AIAllCondition]. A new kind needs the
## same check in C++ (native/src/ai_decider.cpp) and a [method describe] giving what C++ reads; most needs are met by a game
## writing its own input ([method AIInputs.set_input]) instead.
## Design: scaling spec 6.2.
class_name AICondition
extends Resource

## The kinds the C++ decider reads ([method describe]'s "kind"). A behaviour with a condition of another kind is judged in GDScript.
const CPP_KINDS: Array[String] = ["always", "compare", "chance", "any", "all"]
## The input names the inspector suggests. Any other name works too: it's a kept input that game code writes.
const INPUT_SUGGESTIONS := "target/distance,target/last_seen,target/certainty,target/hostility,max/hostility,max/awareness,max/certainty,min/last_seen,count/awareness,nearest/distance,self/action_ready/primary,target/attacked_me_at,min/attacked_me_at,incoming_attack,incoming_attack_tick,incoming_attacker,group_distance/rally_point,group_found/rally_point,action_ready/primary"


## True if the condition passes for this pawn now. inputs holds the values worked out for this decision; behaviour_salt is the
## behaviour's own number for random rolls, so two behaviours' rolls differ.
func passes(_inputs: AIInputs, _context: AIManager, _behaviour_salt: int) -> bool:
	return true


## The condition as plain data, for the C++ decider: "kind" and its numbers, with input slots ([method AIInputs.slot_of]) rather than
## names, and times already converted to the match's tick rate.
func describe() -> Dictionary:
	return {"kind": "always"}


## Adds the slots of every input this condition reads to slots (as keys), so the behaviour manager works out only those.
func add_input_slots(_slots: Dictionary) -> void:
	pass


## True if the C++ decider reads this described condition ([method describe]) and every condition inside it.
static func cpp_reads(described: Dictionary) -> bool:
	if not CPP_KINDS.has(described.get("kind", "")):
		return false
	for child: Dictionary in described.get("conditions", []):
		if not cpp_reads(child):
			return false
	return true


## A value written for 60 ticks a second, at the match's rate, if the input is a time in ticks; otherwise the value as it is.
static func at_rate_for(slot: int, number: float) -> float:
	if AIInputs.is_ticks(slot):
		return float(TickDriver.ticks_at_rate(roundi(number)))
	return number
