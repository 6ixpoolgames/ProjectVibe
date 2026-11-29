# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## A condition that passes if every one of its conditions passes: "this, and that", for inside an [AIAnyCondition].
##
## A behaviour's or state's own list already needs all its conditions; this is for a group of them inside an "or" (Combat: the target
## is certain and seen lately, or a known attacker hit). Checked in order, stopping at the first that fails; an empty list passes.
## The C++ decider reads it too (kind "all"). Design: scaling spec 6.2;
## docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "States become conditions".
class_name AIAllCondition
extends AICondition

## Passes if every one of these does.
@export var conditions: Array[AICondition] = []


## Makes an "all of" condition in code.
static func make(list: Array[AICondition]) -> AIAllCondition:
	var condition := AIAllCondition.new()
	condition.conditions = list
	return condition


func passes(inputs: AIInputs, context: AIManager, behaviour_salt: int) -> bool:
	for condition in conditions:
		if condition and not condition.passes(inputs, context, behaviour_salt):
			return false
	return true


func describe() -> Dictionary:
	var children: Array = []
	for condition in conditions:
		if condition:
			children.append(condition.describe())
	return {"kind": "all", "conditions": children}


func add_input_slots(slots: Dictionary) -> void:
	for condition in conditions:
		if condition:
			condition.add_input_slots(slots)
