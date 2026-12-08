# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## Picks the pawn's current AI state: the highest-priority state whose prerequisites hold.
##
## A component of the pawn's AIManager with its [AIStateBase] nodes as children. At each decision it moves the pawn to the first state, checked from the
## highest priority down, whose prerequisites hold, and a change asks for a decision with the new state's priority as the reason.
## States are sorted by priority, then name, once, when the manager is ready. Server and offline only. The pawn owns the current
## state's tag ([method AIStateBase.get_tag], such as ai.state.combat) in its [OwnedTags], so behaviours gate on it. There's no
## forcing: a scripted state is a state whose prerequisites read a tag the script grants (pawn spec 16.5).
## [br]
## Where the pawn decides in C++ ([member AIBehaviourManager.cpp_decider]), the check runs there too, from the states as data
## ([method describe]): one call, reading the inputs from the fact tables in C++, asking GDScript only for a state that isn't data. In
## shadow mode ([member AIDecisionChecks.check_against_gdscript]) both check and GDScript's pick is applied.
## [codeblock]
## pawn.ai.state_manager.get_current_state()   # an AIStateBase, or null before the first pick
## [/codeblock]
## Design: pawn spec 10.6, 16.5.
class_name AIStateManager
extends Node

## Sent once each time the state changes. old_state is null for the first pick.
signal state_changed(old_state: AIStateBase, new_state: AIStateBase, reason: String)

## The pawn this is a part of, or null.
var pawn: Pawn = null

var _states: Array[AIStateBase] = [] # highest priority first, then by name
var _current: AIStateBase = null
var _current_index := -1 # its place in _states
var _warned_none_fits := false


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _enter_tree() -> void:
	var ai := get_parent() as AIManager
	pawn = ai.pawn if ai else null
	if pawn == null:
		push_warning("AIStateManager: its parent isn't a pawn's AIManager, so it never picks a state.")


func _ready() -> void:
	_collect_states()


## The current state, or null before the first pick.
func get_current_state() -> AIStateBase:
	return _current


## Every state, in the order they're checked.
func get_states() -> Array[AIStateBase]:
	return _states.duplicate()


## [method AIManager.think] calls this at each decision. Checks the states in order and moves to the first that fits.
func update_state(tick: int) -> void:
	if pawn == null:
		return
	var context := pawn.ai
	# States read inputs too (AIConditionState), and this runs before the decision starts its own pass, so they start afresh here.
	if context.inputs:
		context.inputs.begin_decision(tick)
	var behaviours := context.behaviour_manager
	var bridge: AIDeciderBridge = behaviours.placed_decider() if behaviours else null
	var picked: int
	if bridge and bridge.has_states():
		picked = bridge.pick_state(tick)
		if AIDecisionChecks.check_against_gdscript:
			var gdscript_pick := _first_fitting(context)
			AIDecisionChecks.compare_state(self, picked, gdscript_pick, tick)
			picked = gdscript_pick
	else:
		picked = _first_fitting(context)
	apply_pick(picked, tick)


## The place of the current state in the checking order, or -1 before the first pick: what the [AIBatchRunner] gives C++, so a row
## whose state doesn't change is decided in the same call.
func current_index() -> int:
	return _current_index


## The second half of [method update_state]: moves to the state in this place of the checking order (-1: none fits, which warns once
## and stays). The [AIBatchRunner] calls it for a pawn whose state C++ found changed.
func apply_pick(picked: int, tick: int) -> void:
	var context := pawn.ai
	if picked >= 0:
		var state := _states[picked]
		if state != _current:
			_change_to(state, "prerequisites")
		elif context.inputs:
			context.inputs.keep_for_decision(tick) # nothing changed: the decision reuses what the states worked out
		return
	if not _warned_none_fits:
		_warned_none_fits = true
		push_warning("AIStateManager: no state fits on %s, so it stays in %s. An AIIdleState, which always fits, prevents this." % [pawn.name, String(_current.name) if _current else "no state"])


## The states as plain data, in the order they're checked ([method AIStateBase.describe]), for the C++ decider.
func describe() -> Array:
	var described: Array = []
	for state in _states:
		described.append(state.describe())
	return described


## Whether the state in this place of the checking order fits now: the C++ decider asks it for a state that isn't data.
func state_fits(index: int, context: AIManager) -> bool:
	var state := _states[index]
	var started := PerfScopes.begin_detailed()
	var fits := state.prerequisites_met(context)
	PerfScopes.end(state.perf_name, started)
	return fits


# --- Internals ---


# GDScript's check: the place of the first state that fits, or -1.
func _first_fitting(context: AIManager) -> int:
	for i in _states.size():
		var state := _states[i]
		var started := PerfScopes.begin_detailed() # each state's check timed on its own, in detail (PerfScopes)
		var fits := state.prerequisites_met(context)
		PerfScopes.end(state.perf_name, started)
		if fits:
			return i
	return -1


# The new state's priority is how strong a reason the change is for interrupting the running behaviour.
func _change_to(state: AIStateBase, reason: String) -> void:
	var old := _current
	var context := pawn.ai
	if old:
		old.exit(context)
	_current = state
	_current_index = _states.find(state)
	if pawn.owned_tags:
		pawn.owned_tags.set_source(self, [state.get_tag()]) # the AI runs only where the pawn is decided, so this never rolls back
	state.enter(context)
	state_changed.emit(old, state, reason)
	if context:
		context.request_decision(state.priority, false)


func _collect_states() -> void:
	_states.clear()
	for child in get_children():
		if child is AIStateBase:
			child.manager = self
			child.perf_name = StringName("ai.state." + String(child.name))
			_states.append(child)
			if String(child.name).begins_with("@"):
				push_warning("AIStateManager: the state %s has an automatic name, which can differ between runs. Give it a name." % child.name)
	# Sorted by priority, then name; names are unique among siblings, so the order is fixed.
	_states.sort_custom(func(a: AIStateBase, b: AIStateBase) -> bool:
		return a.priority > b.priority or (a.priority == b.priority and String(a.name) < String(b.name)))
