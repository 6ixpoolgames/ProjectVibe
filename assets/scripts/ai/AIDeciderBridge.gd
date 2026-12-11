# Written by Claude (claude-opus-5-5), 2026-11-26. History: ai/CHANGELOG.md.
## Links one pawn's [AIBehaviourManager] to its C++ decider ([code]AIDecider[/code], the main path): keeps the decider's row up to date
## and asks it for each decision.
##
## The manager makes one ([method make_for]) when the pawn decides in C++, and drops it when it moves to GDScript. Before each decision
## it reads the version counters of the facts the row holds and copies only what changed: the owned tags (the AI's state among them),
## the behaviour modifiers, which behaviours are switched on, the AI's facts ([member AIManager.facts_version]: target, last hit, the
## swing coming), a game's inputs ([member AIInputs.kept_version]) and the fact tables its selectors read (memory, blackboard). C++
## reads the selectors itself, with the target's memory row given at each call. What only GDScript can answer, C++ asks as it reaches
## it, through one callback ([method answer]): whether a behaviour's action could start, a scripted behaviour's is_available() and
## score(), the inputs GDScript works out (action_ready, a group's nearest point, a selector on a shared table) and a state that isn't
## data. It checks the AI's states too ([method pick_state], for [AIStateManager]). Brains and state sets are compiled once and shared
## by every decider. Where pawns decide: [member AIBehaviourManager.decides_in], the project setting [constant ALL_IN_GDSCRIPT_SETTING],
## and diagnostics' switches ([AIDecisionChecks]). Timed as [code]ai.decide.cpp[/code]. Design: pawn spec 16.5, scaling spec 6.2.
class_name AIDeciderBridge
extends RefCounted

## The project setting that has every pawn decide in GDScript, the backup (false: each pawn's own decides_in).
const ALL_IN_GDSCRIPT_SETTING := "project_base/ai/all_decisions_in_gdscript"
## What C++ asks through [method answer]. The same numbers in ai_decider.h.
enum Ask {
	COULD_PRESS, ## could the behaviour's action start (1 or 0)
	AVAILABLE, ## its is_available() (1 or 0)
	SCORE, ## its score() (before modifiers)
	INPUT, ## an input GDScript works out, by slot
	STATE, ## whether a state fits (1 or 0), by its place in the state manager's checking order
	TARGET, ## the batch's target query picked another target, at this memory row (-1: none): set it now (the answer is ignored)
}

## The decisions made in C++ so far, by every pawn.
static var decisions := 0
## The answers GDScript gave so far to C++'s questions about behaviours (could its action start, is it available, its score).
static var gdscript_answers := 0

## The C++ AIDecider, holding this pawn's row. Typed Object so the game runs without the library.
var decider: Object = null
## The behaviour manager it decides for.
var manager: AIBehaviourManager = null
## The batch runner whose shared decider holds this pawn's row, or null when the bridge has a decider of its own.
var runner: AIBatchRunner = null
## True while it waits on the runner's list of rows to write before the next decide call ([method mark_dirty]).
var dirty := false

var _row := -1
var _tags_version := -1
var _modifiers_version := -1
var _enabled_version := -1
var _facts_version := -1
var _kept_version := -1
var _memory_table: Object = null # the tables written into the row, to see when they change
var _blackboard: Object = null
var _has_states := false
var _pressing: Array = [] # the behaviours that press an action: [its bit, the action], flat
var _ready_known := -1 # the readiness column as last written
var _seen_readiness := -3 # the AbilityManager's readiness_version and AIInputs.ready_answers it was worked out at
var _seen_answers := -1
var _ready_bits := 0
var _query: AIQuery = null # the target query written into the row (the batch), and its settings version and switch margin
var _query_version := -1
var _query_margin := NAN
var _owned_watched: OwnedTags = null # the owned tags a batched row listens to (their changed signal marks it dirty)
var _manager_id := 0 # the row's key in the decider

static var _library := ClassDB.class_exists(&"AIDecider")
static var _warned := {} # a reason -> true, so each is said once
static var _kinds_sent := -1 # how many input slots' kinds the decider has (shared by every decider, as in C++)
static var _setting_read := false
static var _setting_all_in_gdscript := false
static var _placement_version := 0
static var _tag_generation := -1
static var _tag_count := -1
static var _text_keys := {} # a description -> its text (text_key)


## A bridge for this manager, or null if it decides in GDScript. A batched pawn's row goes in its batch runner's shared decider.
static func make_for(for_manager: AIBehaviourManager) -> AIDeciderBridge:
	if _gdscript_reason(for_manager) != "":
		return null
	var batch := AIBatchRunner.active
	var context := for_manager.pawn.ai
	var into: AIBatchRunner = batch if batch and batch.decider and context.batched and batch.has_joined(context) else null
	var made := AIDeciderBridge.new(for_manager, into)
	if made._row < 0:
		made.release()
		return null
	return made


## Where pawns decide changes when this does: diagnostics' switches, the tags the brains' masks were made with. A manager places
## itself again when it differs from what it last saw.
static func placement_version() -> int:
	# A tag added late (one nobody declared) or a registry reset can change the bits the brains' tag requirements were compiled to,
	# so every pawn compiles its brain again. Rare; declared tags never cause it.
	if TagRegistry.generation != _tag_generation or TagRegistry.get_tag_count() != _tag_count:
		_tag_generation = TagRegistry.generation
		_tag_count = TagRegistry.get_tag_count()
		_placement_version += 1
	return _placement_version


## Every pawn settles where it decides again at its next decision.
static func placement_changed() -> void:
	_placement_version += 1


## The brain's key: its description without what's the pawn's own (its name, number, seed, decision rate, which behaviours are
## switched on), as text. Not the definitions' ids alone: a behaviour's own conditions can come from the pawn's abilities (Attack's
## reach), so two pawns with the same definitions can need different brains. The text is written once per distinct description and
## found again by value after that ([method text_key]).
static func brain_key(description: Dictionary) -> String:
	var shared := description.duplicate()
	for own: String in ["pawn", "pawn_number", "random_seed", "decision_interval_ticks"]:
		shared.erase(own)
	var behaviours: Array = []
	for entry: Dictionary in description.get("behaviours", []):
		var plain := entry.duplicate()
		plain.erase("enabled")
		behaviours.append(plain)
	shared["behaviours"] = behaviours
	return text_key(shared)


## A description (a brain's, a state set's) as text, the key C++ keeps brains and state sets under: its JSON, keys sorted. Writing it
## costs a new pawn's first decision about a third of a millisecond, so each text is kept, found again by the description's value: a
## Dictionary or Array key compares deeply, in C++. Pawns built alike share one text, and C++ one brain.
static func text_key(described: Variant) -> String:
	var known: Variant = _text_keys.get(described)
	if known != null:
		return known
	var text := JSON.stringify(described, "", true, true)
	# A deep copy: the caller's description may share arrays and dictionaries with what it goes on to change.
	_text_keys[described.duplicate(true)] = text
	return text


func _init(for_manager: AIBehaviourManager, batch: AIBatchRunner = null) -> void:
	manager = for_manager
	var started := PerfScopes.begin_detailed() # a new pawn's first decision builds this: timed in detail as ai.bridge.*
	runner = batch
	_manager_id = manager.get_instance_id()
	decider = batch.decider if batch else ClassDB.instantiate(&"AIDecider")
	var description := manager.describe()
	started = _lap(&"ai.bridge.describe", started)
	var key := brain_key(description)
	started = _lap(&"ai.bridge.brain_key", started)
	var brain: int = decider.add_brain(description, key) # -1, with an error, past 64 behaviours
	started = _lap(&"ai.bridge.add_brain", started)
	if brain < 0:
		return
	var pawn := manager.pawn
	var context := pawn.ai
	_row = decider.add_pawn(manager.get_instance_id(), brain, pawn.entity_number(), context.effective_seed())
	if _row < 0:
		return
	copy_state()
	for behaviour in manager.get_behaviour_list(): # the brain is fixed for the bridge's life: a new brain makes a new bridge
		if behaviour.settings.presses_action != &"":
			_pressing.append_array([1 << behaviour.decision_index, behaviour.settings.presses_action])
	decider.set_body(_row, pawn.get_instance_id())
	decider.set_asker(_row, answer)
	var states := context.state_manager
	if states:
		var described := states.describe()
		var state_set: int = decider.add_state_set(described, text_key(described))
		if state_set >= 0:
			decider.set_state_set(_row, state_set)
			_has_states = true
	if runner:
		# Facts are written through: each change marks the row (mark_dirty), and the runner writes the marked rows before its call.
		_owned_watched = pawn.owned_tags
		if _owned_watched:
			_owned_watched.changed.connect(_on_owned_changed)
		mark_dirty() # everything is written the first time
	_lap(&"ai.bridge.row_and_states", started)


## Lets go of the row: in the runner's shared decider it's removed (a decider of its own goes with the bridge). The behaviour manager
## calls it before placing the pawn again and as it leaves.
func release() -> void:
	if _owned_watched and _owned_watched.changed.is_connected(_on_owned_changed):
		_owned_watched.changed.disconnect(_on_owned_changed)
	_owned_watched = null
	if runner and _row >= 0:
		decider.remove_pawn(_manager_id)
	_row = -1


## The decider's row for this pawn, or -1 once released.
func row() -> int:
	return _row


## A fact the row holds changed: a batched row goes on its runner's list, written before the next decide call ([method flush]).
func mark_dirty() -> void:
	if runner and not dirty and _row >= 0:
		dirty = true
		runner.dirty_rows.append(self)


## Writes the facts that changed into the row (the runner calls it for its dirty rows).
func flush() -> void:
	dirty = false
	if _row >= 0:
		_write_changed()


func _on_owned_changed(_tag: StringName, _owned: bool) -> void:
	mark_dirty()


## The readiness column (action readiness, scaling spec 6.2): for each behaviour that presses an action, whether it could start, where
## GDScript already knows it and it's still current ([method AIInputs.known_action_ready]), so C++ doesn't ask for it as it walks. The
## rest (the AbilityManager's readiness_version moved since, or the action's readiness follows the body, Jump) is asked as before.
# It never asks the AbilityManager itself: working every pressing behaviour's readiness out up front cost more than the asks it saved
# (about 25 µs a decision in the mass battle, which moves readiness_version between most decisions); asking only what the walk reaches
# keeps the same answers and the same calls as without the column.
func write_readiness() -> void:
	if _pressing.is_empty():
		return
	var abilities := manager.pawn.ability_manager
	var inputs := manager.pawn.ai.inputs
	# What's known changes only when the AbilityManager's readiness moves or GDScript asks it again: two numbers to look at.
	var version: int = abilities.readiness_version if abilities else -2
	if version == _seen_readiness and inputs.ready_answers == _seen_answers:
		return
	_seen_readiness = version
	_seen_answers = inputs.ready_answers
	var known := 0
	var ready := 0
	if abilities:
		for i in range(0, _pressing.size(), 2):
			var answer := inputs.known_action_ready(_pressing[i + 1], abilities)
			if answer >= 0:
				known |= _pressing[i]
				if answer == 1:
					ready |= _pressing[i]
	if known != _ready_known or ready != _ready_bits:
		_ready_known = known
		_ready_bits = ready
		decider.set_action_ready(_row, known, ready)


## For the batch: writes the target selector's query into the row, again when its settings change. Returns true if C++ runs it
## ([method AITargetSelector.runs_query_in_cpp]); false: the runner runs update_target in GDScript first.
func write_target_query(selector: AITargetSelector) -> bool:
	if selector == null or not selector.runs_query_in_cpp():
		return false
	var query := selector.query
	var version := query.refresh_native_settings()
	if query != _query or version != _query_version or query.switch_margin != _query_margin:
		_query = query
		_query_version = version
		_query_margin = query.switch_margin
		var settings := query.native_settings()
		decider.set_target_query(_row, decider.add_target_query(settings, var_to_str(settings)))
	return true


# Ends a detailed scope and starts the next (0 stays 0 while nothing times in detail).
static func _lap(scope: StringName, started: int) -> int:
	if started == 0:
		return 0
	PerfScopes.end(scope, started)
	return PerfScopes.begin_detailed()


## One decision in C++: copies over the facts that changed, asks the decider, and returns the chosen behaviour's slot (-1 nothing).
## C++ applies the switch to its own copy of the state; the manager starts the behaviour.
func decide(tick: int, event_priority: int, event_normal: bool) -> int:
	var started := PerfScopes.begin()
	_send_input_slots()
	var writing := PerfScopes.begin_detailed() # the parts timed on their own, in detail: copying facts, and C++ deciding
	_write_changed()
	write_readiness()
	PerfScopes.end(&"ai.decide.cpp.write", writing)
	if AIDecisionChecks.active:
		AIDecisionChecks.before_cpp_decision(self)
	var deciding := PerfScopes.begin_detailed() # includes the answers GDScript gives on the way
	var chosen: int = decider.decide_pawn(_row, tick, event_priority, event_normal, manager.pawn.ai.current_target_index())
	PerfScopes.end(&"ai.decide.cpp.native", deciding)
	if AIDecisionChecks.check_against_gdscript:
		AIDecisionChecks.after_cpp_decision(self)
	decisions += 1
	PerfScopes.end(&"ai.decide.cpp", started)
	return chosen


## True if C++ checks this pawn's states ([method pick_state]): it has a state manager.
func has_states() -> bool:
	return _has_states


## The state update in C++: the place, in [AIStateManager]'s checking order, of the first state that fits now (-1: none). Copies over
## the facts that changed first, as a decision does.
func pick_state(tick: int) -> int:
	_send_input_slots()
	_write_changed()
	return decider.pick_state(_row, tick, manager.pawn.ai.current_target_index())


## C++'s questions during a decision, by [enum Ask] and the behaviour's slot (or, for an input, its slot). Only for behaviours still
## in the running, so a behaviour's code runs only when GDScript's own decider would run it.
func answer(what: int, slot: int) -> float:
	# Each answer is its own pawn's step, in a batch too: a request it makes of another pawn waits a tick (AIManager.stepping).
	var outer := AIManager.stepping
	AIManager.stepping = manager.pawn.ai
	var answered := _answer(what, slot)
	AIManager.stepping = outer
	return answered


func _answer(what: int, slot: int) -> float:
	var context := manager.pawn.ai
	if what == Ask.INPUT:
		return context.inputs.value(slot)
	if what == Ask.STATE:
		return 1.0 if context.state_manager.state_fits(slot, context) else 0.0
	if what == Ask.TARGET:
		context.target_selector.apply_query_row(slot)
		return 0.0
	gdscript_answers += 1
	var behaviour: AIBehaviourBase = manager.get_behaviour_list()[slot]
	match what:
		Ask.COULD_PRESS:
			return 1.0 if context.inputs.action_ready(behaviour.settings.presses_action) else 0.0
		Ask.AVAILABLE:
			var started := PerfScopes.begin_detailed()
			var available := behaviour.is_available(context)
			PerfScopes.end(behaviour.perf_available_name, started)
			return 1.0 if available else 0.0
		Ask.SCORE:
			return behaviour.score(context)
	return 0.0


## Whether the interrupt rule kept the running behaviour at the last decision.
func was_kept() -> bool:
	return decider.was_kept()


## Copies the decision state from the behaviour nodes (running behaviour, its start, each one's last end) over C++'s: as it starts,
## and after shadow mode finds a disagreement.
func copy_state() -> void:
	var running := manager.get_running_behaviour()
	var ended := PackedInt64Array()
	for behaviour in manager.get_behaviour_list():
		ended.append(behaviour.ended_tick)
	decider.set_pawn_state(_row, running.decision_index if running else -1, running.started_tick if running else -1, ended)


## The running behaviour stopped without a decision (finished, died, removed): C++'s copy of the state follows.
func stopped(tick: int) -> void:
	decider.stop_running(_row, tick)


## The facts as written into the row (owned, target_id, blocked, disabled), for the checks.
func written_facts() -> Dictionary:
	return decider.get_facts(_row)


## The inputs the last decision read, as C++ worked them out, with the rest worked out now, for the checks.
func last_inputs() -> PackedFloat64Array:
	return decider.get_last_inputs()


# --- Internals ---


# Every input slot's kind and selector, shared by every decider, sent again when slots were added.
## Sends every input slot's kind and selector to the deciders' shared store, if slots were added since: before any decision.
static func send_input_slots(decider_object: Object) -> void:
	if AIInputs.input_count() != _kinds_sent:
		_send_input_slots_to(decider_object)


static func _send_input_slots_to(decider_object: Object) -> void:
	_kinds_sent = AIInputs.input_count()
	decider_object.set_input_kinds(AIInputs.kinds())
	var selectors := AIInputs.selector_slots()
	decider_object.set_selector_slots(selectors[0], selectors[1], selectors[2])


func _send_input_slots() -> void:
	if AIInputs.input_count() != _kinds_sent:
		_send_input_slots_to(decider)


# Copies what changed since the last decision, read through each fact's version counter. The tables by identity: memory's is made
# once, but a pawn can be given another memory.
func _write_changed() -> void:
	var pawn := manager.pawn
	var context := pawn.ai
	var memory := context.memory
	var memory_table: Object = memory.table if memory else null
	if memory_table != _memory_table or context.blackboard != _blackboard:
		_memory_table = memory_table
		_blackboard = context.blackboard
		decider.set_tables(_row, _memory_table, _blackboard)
	var owned := pawn.owned_tags
	var tags_version := owned.version if owned else 0
	if tags_version != _tags_version:
		_tags_version = tags_version
		decider.set_owned_tags(_row, owned.get_words() if owned else PackedInt64Array())
	if manager.modifiers_version != _modifiers_version:
		_write_modifiers()
	if manager.enabled_version != _enabled_version:
		_enabled_version = manager.enabled_version
		var disabled := 0
		for behaviour in manager.get_behaviour_list():
			if not behaviour.enabled:
				disabled |= 1 << behaviour.decision_index
		decider.set_disabled(_row, disabled)
	if context.facts_version != _facts_version:
		_facts_version = context.facts_version
		_write_facts(context)
	var inputs := context.inputs
	if inputs.kept_version != _kept_version:
		_kept_version = inputs.kept_version
		for slot in mini(AIInputs.input_count(), inputs.values.size()):
			if AIInputs.kind_of(slot) == AIInputs.Kind.KEPT:
				decider.set_input(_row, slot, inputs.values[slot])


# The target, the last hit and the swing coming at it: what C++ works the built-in inputs out from.
func _write_facts(context: AIManager) -> void:
	var target := context.current_target
	var valid_target := is_instance_valid(target)
	decider.set_target(_row, target.get_instance_id() if valid_target else 0, EntityNumber.of(target) if valid_target else EntityNumber.NONE)
	decider.note_hit(_row, context.last_hit_tick,
		context.last_attacker.get_instance_id() if is_instance_valid(context.last_attacker) else 0)
	var attacker := context.incoming_attacker
	var valid := is_instance_valid(attacker)
	decider.note_incoming(_row, attacker.get_instance_id() if valid else 0, EntityNumber.of(attacker) if valid else EntityNumber.NONE,
		context.incoming_start_tick, context.incoming_hit_tick)


# What the behaviour modifiers do, as the decider reads it: each behaviour's fixed changes (multiply, add, override value or NaN, for
# each number), the live curves in the order added (each with a mask of the behaviours it counts for), and the blocks.
func _write_modifiers() -> void:
	_modifiers_version = manager.modifiers_version
	var behaviours := manager.get_behaviour_list()
	var changes := PackedFloat64Array()
	var blocked := 0
	var any_change := false
	for behaviour in behaviours:
		if not behaviour.modifier_changes.is_empty():
			any_change = true
		if behaviour.decision_blocked:
			blocked |= 1 << behaviour.decision_index
	# The live curves in the order added (each behaviour's own list keeps that order, so C++ multiplies in the same order), each with
	# the behaviours it counts for. By identity: two modifiers alike are still two.
	var described: Array = []
	for modifier_entry in manager.get_modifiers():
		var curved: Variant = modifier_entry["curved"]
		if curved == null:
			continue
		var mask := 0
		for behaviour in behaviours:
			for entry in behaviour.curved_modifiers:
				if is_same(entry, curved):
					mask |= 1 << behaviour.decision_index
					break
		if mask != 0:
			var entry: Dictionary = curved.duplicate()
			entry["mask"] = mask
			described.append(entry)
	if any_change:
		for behaviour in behaviours:
			for number in AIBehaviourModifier.Number.size():
				if behaviour.modifier_changes.is_empty():
					changes.append_array([1.0, 0.0, NAN])
				else:
					var change := behaviour.modifier_changes[number]
					changes.append_array([change[0], change[1], change[3] if change[2] != 0.0 else NAN])
	decider.set_modifiers(_row, changes, described, blocked)


# Why this pawn decides in GDScript, or "" if it can decide in C++.
static func _gdscript_reason(for_manager: AIBehaviourManager) -> String:
	if for_manager.pawn == null or for_manager.pawn.ai == null or for_manager.get_behaviour_list().is_empty():
		return "no AI"
	if not _library:
		if not _warned.has("library"):
			_warned["library"] = true
			push_warning("AIDeciderBridge: the navcore library has no AIDecider, so every pawn decides in GDScript.")
		return "no C++ library"
	if AIDecisionChecks.all_in_gdscript:
		return "diagnostics' switch (F10)"
	if not _setting_read:
		_setting_read = true
		_setting_all_in_gdscript = bool(ProjectSettings.get_setting(ALL_IN_GDSCRIPT_SETTING, false))
	if _setting_all_in_gdscript:
		return "the project setting"
	if for_manager.decides_in == AIBehaviourManager.DecidesIn.GDSCRIPT:
		return "its own setting"
	return ""
