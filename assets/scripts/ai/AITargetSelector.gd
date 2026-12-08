# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## Picks the AI's current target from its memory by running its target query: the standard threat or aggro table, kept small.
##
## A component of the pawn's AIManager. At each decision, before the state, it runs [member query] (an [AIQuery]) over memory: rows at
## 0.3 awareness or more, scored by awareness, nearness and threat; the current target stays until another beats it by the query's
## switch margin, so the pawn doesn't flick between two close targets. The winner becomes the context's current_target and the
## blackboard's [code]target[/code] ([code]self/target[/code]). A taunt is threat on the taunter's entry (no forcing).
## [codeblock]
## score = 1 × awareness + 0.5 × nearness (1 at the pawn, 0 at 25 m) + 1 × threat     (the default query; tune it in the inspector)
## [/codeblock]
## A game with its own rules overrides [method target_priority], which then scores each row instead of the query's terms (the filter
## and the switch margin still apply). Listen to [signal target_changed]. Design: pawn spec 10.5, 10.11 and 16.5;
## docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Queries".
class_name AITargetSelector
extends Node

## Sent once each time the current target changes. Either can be null.
signal target_changed(old_target: Node3D, new_target: Node3D, reason: String)

## The target query. Empty: the base's ([method AIQuery.make_target_query]), made when ready.
@export var query: AIQuery

## The pawn this is a part of, or null.
var pawn: Pawn = null

var _current: Node3D = null
var _custom_priority := false # true when a script overrides target_priority()


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _enter_tree() -> void:
	var ai := get_parent() as AIManager
	pawn = ai.pawn if ai else null
	if pawn == null:
		push_warning("AITargetSelector: its parent isn't a pawn's AIManager, so it never picks a target.")


func _ready() -> void:
	if query == null:
		query = AIQuery.make_target_query()
	# A script below this one overrides target_priority() (ScriptOverrides): the game scores targets its own way.
	_custom_priority = ScriptOverrides.overrides(get_script(), &"target_priority")


## The current target, or null.
func get_current_target() -> Node3D:
	return _current if is_instance_valid(_current) else null


## [method AIManager.think] calls this at each decision, before the state is checked.
func update_target(tick: int) -> void:
	if pawn == null or pawn.ai == null:
		return
	var context := pawn.ai
	var memory := context.memory
	if memory == null or query == null:
		_set_target(null, "priority")
		return
	var current := EntityNumber.of(_current) if is_instance_valid(_current) else EntityNumber.NONE
	var score := (func(row: int) -> float: return target_priority(memory, row, tick)) if _custom_priority else Callable()
	var row := query.run_and_write(context, tick, current, score)
	var table := query.table_for(context)
	_set_target(table.node_at(row) as Node3D if table and row >= 0 else null, "priority")


## True when the [AIBatchRunner]'s C++ call can run this selector's query itself: the base's scoring (no [method target_priority] of its
## own), on the AI's own memory, where the query would run in C++ anyway ([method AIQuery.run_and_write]). Otherwise the runner hands
## the target back: [method update_target] runs here, before the call.
func runs_query_in_cpp() -> bool:
	if _custom_priority or query == null or query.source != &"" or not AIQuery.use_native or pawn == null or pawn.ai == null:
		return false
	var memory := pawn.ai.memory
	var blackboard: Object = pawn.ai.blackboard
	return memory != null and AIFactTables.is_native(memory.table) and (blackboard == null or AIFactTables.is_native(blackboard))


## Sets the target to the entity in this row of the query's table (-1: none), as [method update_target] does with its query's winner.
## The C++ decider asks it when the batch's query picked another target.
func apply_query_row(row: int) -> void:
	var table := query.table_for(pawn.ai) if query else null
	_set_target(table.node_at(row) as Node3D if table and row >= 0 else null, "priority")


## This entry's target priority, for a game's own rules: override it. The base's is the default query's terms; the query's filter and
## switch margin apply either way.
func target_priority(memory: AIMemory, index: int, tick: int) -> float:
	var at := memory.last_known_position_at(index)
	var distance := Vector2(at.x - pawn.global_position.x, at.z - pawn.global_position.z).length()
	return memory.awareness_at(index, tick) + 0.5 * (1.0 - clampf(distance / 25.0, 0.0, 1.0)) + memory.threat_at(index)


# --- Internals ---


func _set_target(entity: Node3D, reason: String) -> void:
	if entity == _current:
		return
	# A freed target (a dead pawn's body removed) is announced as null: listeners with typed parameters (the replay's gameplay
	# channel, the AI debug timeline) fail on a freed Object.
	var old: Node3D = _current if is_instance_valid(_current) else null
	_current = entity
	if pawn.ai:
		pawn.ai.current_target = entity
	target_changed.emit(old, entity, reason)
