# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## The base for one AI state, such as Idle, Alert or Combat: "what situation am I in".
##
## A child of the pawn's [AIStateManager]. A state doesn't act: it decides which behaviours are allowed (they list states by node name)
## and, with its [member priority], how strong a reason its arrival is for interrupting the running behaviour. The manager checks each
## state's [method prerequisites_met] from the highest priority down and the first that holds wins; there is no minimum time in a state.
## Extend it and override [method prerequisites_met], reading thresholds from exports so designers can tune them; optionally
## [method enter] and [method exit]. Its node name is its name.
## Design: pawn spec 10.6.
class_name AIStateBase
extends Node

## Higher is checked first. A state change is also an interrupt event of this priority (pawn spec 10.7).
@export var priority := 0
## The tag the pawn owns while in this state (tag spec 3), on the server. Empty: ai.state.<its node name in snake case>, such as
## ai.state.combat. Declare it in the tag declarations.
@export var tag: StringName = &""

## Set by the AIStateManager.
var manager: AIStateManager = null
## The timing scope name for its prerequisites_met(), such as &"ai.state.Combat" (see [PerfScopes]). Made once by the manager.
var perf_name: StringName = &""


func _init() -> void:
	set_process(false)
	set_physics_process(false)


## The tag the pawn owns while in this state: [member tag], or ai.state.<its node name in snake case>.
func get_tag() -> StringName:
	return tag if tag != &"" else StringName("ai.state." + String(name).to_snake_case())


## Whether this state fits right now. The base never fits, so a state that forgets to override this is never picked by mistake.
func prerequisites_met(_context: AIManager) -> bool:
	return false


## The state as plain data for the C++ decider ([code]AIDecider.add_state_set[/code]): "given" here, so C++ asks this node's
## [method prerequisites_met]. AIIdleState and AIConditionState describe themselves as data.
func describe() -> Dictionary:
	return {"kind": "given"}


## Once, when the pawn enters this state.
func enter(_context: AIManager) -> void:
	pass


## Once, when the pawn leaves this state.
func exit(_context: AIManager) -> void:
	pass
