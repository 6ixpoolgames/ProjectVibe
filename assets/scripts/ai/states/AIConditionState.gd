# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## A state that holds while all its conditions pass: "what situation am I in", as data.
##
## The default Alert and Combat are two nodes running this script with different conditions, the same condition resources behaviours
## use, read from the pawn's [AIInputs] and its selectors ([code]max/awareness[/code], [code]target/certainty[/code]). So a designer
## makes a new state by adding a node and its conditions, with no code; use [AIAnyCondition] for "or" and [AIAllCondition] inside it for
## "and". An empty list never holds, so a state left unfilled is never picked by mistake.
## [codeblock]
## Alert:  max/awareness at least 0.3          (a hit from an unseen attacker gives full awareness: the damage sense)
## Combat: any of [all of [target/certainty at least 1, target/last_seen at most 120],
##                 all of [target/attacked_me_at at most 120, target/certainty at least 0.5]]
## [/codeblock]
## Design: pawn spec 10.6 and 16.5; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "States become conditions".
class_name AIConditionState
extends AIStateBase

## The state holds while all of these pass.
@export var conditions: Array[AICondition] = []

var _salt := 0 # for any chance condition's roll, so two states' rolls differ


func _ready() -> void:
	_salt = hash(String(name))


## Its conditions as data (AICondition.describe(), with its salt for chance rolls), so C++ checks them; "never" with none or an empty
## entry, as [method prerequisites_met] never holds then. Asked instead for a script extending this one, or a condition C++ doesn't read.
func describe() -> Dictionary:
	if get_script() != AIConditionState:
		return super()
	var described: Array = []
	for condition in conditions:
		if condition == null:
			return {"kind": "never"}
		var entry := condition.describe()
		if not AICondition.cpp_reads(entry):
			return super()
		described.append(entry)
	if described.is_empty():
		return {"kind": "never"}
	return {"kind": "conditions", "conditions": described, "salt": _salt}


func prerequisites_met(context: AIManager) -> bool:
	if conditions.is_empty() or context == null:
		return false
	for condition in conditions:
		if condition == null or not condition.passes(context.inputs, context, _salt):
			return false
	return true
