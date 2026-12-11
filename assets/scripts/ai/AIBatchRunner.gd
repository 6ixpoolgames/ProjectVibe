# Written by Claude (claude-opus-5-5), 2026-12-08. History: ai/CHANGELOG.md.
## Runs the AI step of every pawn that joins it as phases over all of them, with every waiting decision in one C++ call (the AI batcher).
##
## A GameMode module, off unless a game adds it (the mass battle and arena samples do). Its pattern is Unreal Mass's: processors run in
## a fixed order of phases over every entity that has the data, and changes between entities wait for a boundary (here, requests
## between pawns wait for the next tick: [member AIManager.stepping]). At the start of each tick's input phase, before any pawn's input,
## it runs for each pawn whose AI runs this tick, in the order the tick driver runs their input:
## [codeblock]
## inbox     grants and requests (AIManager.think_inbox)
## sense     each pawn's sensing schedule (think_sense), then every due pass, refresh and forgetting in ONE C++ call
##           (AISenseBatch: AIMemoryWriter.sense_batch), each row as the pawn's own calls would do it
## decide    decision ticks and the running behaviour's check (think_prepare_decision), then ONE C++ call (AIDecider.decide_batch)
##           over every pawn with a decision waiting: its target query, state and behaviour, each row as decide_pawn would
## [/codeblock]
## Then each pawn's own input runs as before, and its AI step there only finishes the step: the switch to what C++ chose, then the act
## phase (the running behaviour's tick), then the pawn's controller input ([method AIManager.run_ai]). The switch and the act stay in
## each pawn's own turn because they start steps that use shared per-tick budgets (a path search now, PathFollower.paths_now_per_tick):
## in the batch they're spent in the same order as without it. The phase functions are the ones [method AIManager.think] calls in a row,
## so the per-pawn path stays the reference: the same battle with the runner on and off gives the same results
## (ai_batch_compare_selftest).
## [br]
## Opting out, from the coarsest: the game (no runner); one pawn ([member AIManager.batched] off: its own step from its input); one
## piece handed back to GDScript, with the rest of its row batched: a target selector with its own target_priority() (its update_target
## runs before the call), a scripted behaviour or a state that isn't data (asked through the pawn's asker, as today), a pawn that
## decides in GDScript or in shadow mode (its decision runs on its own), a state change (entering a state is GDScript: that pawn's
## behaviour is then decided on its own, in its turn), and a pawn with a sense that has no batch form
## ([method AISenseBase.batch_kind]) or no sensing job result this tick (its passes run on their own, in GDScript). Facts reach C++ written through: each owner marks the pawn's row as it changes a
## fact ([method AIDeciderBridge.mark_dirty]) and the runner writes the marked rows before its call. Design:
## docs/pawn/AI_BATCHER_PROPOSAL.md.
class_name AIBatchRunner
extends GameModeModule

## The runner the game has now, or null. Static: pawns join it as they get ready.
static var active: AIBatchRunner = null
## Rows the runner decided in C++, and rows it handed back to be decided on their own, since the game started (for tests).
static var rows_decided := 0
static var rows_handed_back := 0

## Where it runs in each tick's input phase: before the pawns (order 0), so every AI step's phases are done before any pawn's input.
const TICK_ORDER := -10

## What [member AIManager.batch_decision] holds for one pawn: how its decision finishes in its own turn.
enum Finish {
	NONE, ## no decision this tick
	CHOSEN, ## C++ chose: apply it (the switch)
	STATE_CHANGED, ## C++ found its state changed: enter it in GDScript, then decide the behaviour on its own
	STATE_IN_GDSCRIPT, ## its state is GDScript's to pick: pick it, then decide the behaviour on its own
	ON_ITS_OWN, ## the whole decision on its own (it decides in GDScript, has no C++ row, or something failed)
}

## On, the sense phase runs every batched pawn's due passes in one C++ call ([AISenseBatch]); off, each pawn's passes run on their own
## in the phase, as [method AIManager.think] runs them (for comparing: the mass battle's [code]--ai-batch-sensing=off[/code]).
@export var batch_sensing := true

## The C++ AIDecider every batched pawn's row lives in, or null without the navcore library (every pawn then decides on its own).
var decider: Object = null
## Rows whose facts changed since the last call ([method AIDeciderBridge.mark_dirty]): written before the next.
var dirty_rows: Array[AIDeciderBridge] = []

var _joined := {} # AIManager -> true
var _running: Array[AIManager] = [] # this tick's, reused, in the driver's order
var _found: Array[AIManager] = [] # this tick's, as found
var _keys := PackedInt64Array() # their sort keys
var _held: Array = [] # the pawns given a decision to finish in their turn this tick (untyped: one may be freed by the next)
var _pawns: Array[Pawn] = [] # the joined pawns, in the order they joined
# The decide call's columns, reused.
var _rows := PackedInt32Array()
var _priorities := PackedInt32Array()
var _normals := PackedByteArray()
var _targets := PackedInt64Array()
var _states := PackedInt32Array()
var _deciding: Array[AIManager] = [] # the pawns behind the columns, in the same order
var _sense_batch := AISenseBatch.new() # the sense phase's, reused


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	if ClassDB.class_exists(&"AIDecider"):
		decider = ClassDB.instantiate(&"AIDecider")
	active = self
	TickDriver.register(self, TICK_ORDER)
	for node in get_tree().get_nodes_in_group(AIManager.GROUP):
		var ai: AIManager = node as AIManager
		if ai and ai.is_node_ready() and ai.pawn and ai.pawn.ai == ai:
			join(ai)


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	TickDriver.unregister(self)
	var was := _joined.keys()
	_joined.clear()
	active = null
	for ai: Variant in was:
		if not is_instance_valid(ai):
			continue
		# Back to deciders of their own, the rows here let go of now: nothing may mark a row on a runner that's gone.
		var behaviours: AIBehaviourManager = ai.behaviour_manager
		if behaviours:
			behaviours.drop_decider()
	dirty_rows.clear()
	_pawns.clear()


## Adds a pawn's AI: from the next tick its step runs here, if [member AIManager.batched]. AIManager calls it when it's ready.
func join(ai: AIManager) -> void:
	if _joined.has(ai):
		return
	_joined[ai] = true
	_pawns.append(ai.pawn)
	var behaviours: AIBehaviourManager = ai.behaviour_manager
	if behaviours:
		behaviours.place_again() # its row moves into the shared decider at its next decision


## Takes a pawn's AI out (it left the tree).
func leave(ai: AIManager) -> void:
	_joined.erase(ai)
	var at := _pawns.find(ai.pawn)
	if at >= 0:
		_pawns.remove_at(at)


## True if this AI has joined.
func has_joined(ai: AIManager) -> bool:
	return _joined.has(ai)


## The tick driver's input phase, before the pawns': every batched pawn's inbox, sense and decide phases.
func _tick_input(_dt: float, tick: int) -> void:
	# With an order source (an order stream played back) or during a rollback's replay, the pawns' own steps do what they do.
	if TickDriver.is_resimulating() or AIManager.order_source.is_valid():
		return
	var started := PerfScopes.begin()
	# The pawns whose AI runs this tick, in the order the tick driver runs their input, as the per-pawn path visits them: then anything
	# shared that's queued or spent in order within a tick (the sensing job's requests) goes the same way with the runner on or off.
	# Not entity numbers: they aren't all known as pawns join. Sorted as packed keys (the driver's registration number, then the place
	# found) by a native sort, which costs far less than a sort by a comparison function.
	var found := _found
	found.clear()
	var keys := _keys
	keys.clear()
	# A decision held last tick whose pawn's turn never came (it left the ticks): C++'s copy of its state is put right.
	for ai: Variant in _held:
		if is_instance_valid(ai) and ai.batch_decision_tick >= 0:
			ai.drop_batch_decision()
	_held.clear()
	for pawn in _pawns:
		if pawn.due_tick > tick:
			continue # asleep or between its load step's runs: the common case, one read and no call
		var ai: AIManager = pawn.ai
		if not ai.batched or tick < ai.first_think_tick:
			continue
		var order := pawn.ai_run_order(tick)
		if order >= 0:
			keys.append((order << 20) | found.size())
			found.append(ai)
	if found.is_empty():
		PerfScopes.end(&"ai.batch", started)
		return
	keys.sort()
	var running := _running
	running.resize(found.size())
	for i in keys.size():
		running[i] = found[keys[i] & 0xFFFFF]
	# Each phase timed on its own, in detail: ai.batch.gather, .inbox, .prepare (sensing is ai.sensing, each pawn's own scope).
	var phase := PerfScopes.begin_detailed()
	if phase != 0:
		PerfScopes.add(&"ai.batch.gather", phase - started)
	for ai in running:
		ai.current_tick = tick
		ai.batch_ran_tick = tick
		AIManager.stepping = ai
		ai.batch_reach = ai.think_inbox(tick)
	phase = _lap(&"ai.batch.inbox", phase)
	# The sense phase: each pawn's schedule here, and every pass that can be batched in one C++ call (AISenseBatch), timed as one.
	var batch: AISenseBatch = _sense_batch if batch_sensing and AISenseBatch.available() else null
	var sensing := 0 # without the batch, each pawn's own sensing is timed (AIManager.think_sense)
	if batch:
		sensing = PerfScopes.begin()
		batch.clear()
	var schedule := PerfScopes.begin_detailed()
	for ai in running:
		if ai.batch_reach != AIManager.Reach.INBOX:
			AIManager.stepping = ai
			ai.think_sense(tick, batch)
	if batch:
		PerfScopes.end(&"ai.sense.schedule", schedule) # each pawn's schedule, queueing rows, and passes not batched
		batch.run(tick)
	PerfScopes.end(&"ai.sensing", sensing)
	phase = PerfScopes.begin_detailed()
	for ai in running:
		if ai.batch_reach == AIManager.Reach.ALL:
			AIManager.stepping = ai
			ai.think_prepare_decision(tick)
	_lap(&"ai.batch.prepare", phase)
	var deciding := PerfScopes.begin()
	_decide(running, tick)
	PerfScopes.end(&"ai.decide", deciding)
	AIManager.stepping = null
	PerfScopes.end(&"ai.batch", started)


# The decide phase: every waiting decision's row in one C++ call. Each pawn finishes its decision in its own turn
# (AIManager.finish_batch_decision); one that can't be batched decides there on its own.
func _decide(running: Array[AIManager], tick: int) -> void:
	var rows := _rows
	rows.clear()
	_priorities.clear()
	_normals.clear()
	_targets.clear()
	_states.clear()
	_deciding.clear()
	var listening := AIBehaviourManager.decision_listener.is_valid()
	var shadow := AIDecisionChecks.check_against_gdscript
	for ai in running:
		if ai.batch_reach != AIManager.Reach.ALL or not ai.has_decision_waiting():
			continue
		var behaviours: AIBehaviourManager = ai.behaviour_manager
		var bridge: AIDeciderBridge = behaviours.placed_decider() if behaviours else null
		if bridge == null or bridge.runner != self or shadow:
			ai.hold_batch_decision(tick, Finish.ON_ITS_OWN) # decides in GDScript, has no behaviours, or shadow mode
			_held.append(ai)
			continue
		AIManager.stepping = ai
		var record: AIDecisionRecord = ai.begin_record() if listening else null
		var target: int
		if bridge.write_target_query(ai.target_selector):
			target = TARGET_QUERY_HERE
		else:
			# Handed back: a target selector with its own target_priority (or none): its update in GDScript, before the call.
			var selector: AITargetSelector = ai.target_selector
			if selector:
				var part_started := PerfScopes.begin()
				selector.update_target(tick)
				PerfScopes.end(&"ai.decide.target", part_started)
			target = ai.current_target_index()
		var states: AIStateManager = ai.state_manager
		var current := STATE_NO_STATES
		if states:
			current = states.current_index() if bridge.has_states() else STATE_IN_GDSCRIPT
		# The inputs GDScript answers for start afresh, as the per-pawn state update starts them (its decision keeps them).
		ai.inputs.begin_decision(tick)
		bridge.write_readiness()
		rows.append(bridge.row())
		var priority := ai.waiting_event_priority()
		var normal := ai.waiting_event_is_normal()
		_priorities.append(priority)
		_normals.append(1 if normal else 0)
		_targets.append(target)
		_states.append(current)
		_deciding.append(ai)
		# Taken now, as the per-pawn decision takes it before choosing: a decision asked for while this one is chosen (a scripted answer)
		# waits for the next step. A row handed back puts it back first (AIManager.finish_batch_decision).
		ai.clear_decision()
		ai.hold_batch_decision(tick, Finish.CHOSEN, priority, normal, record)
		_held.append(ai)
	if rows.is_empty():
		return
	# Every fact that changed since the last call, written through.
	for bridge in dirty_rows:
		bridge.flush()
	dirty_rows.clear()
	AIDeciderBridge.send_input_slots(decider)
	if AIDecisionChecks.active:
		for ai in _deciding:
			AIDecisionChecks.before_cpp_decision(ai.behaviour_manager.cpp_decider)
	var calling := PerfScopes.begin()
	var answers: Dictionary = decider.decide_batch(rows, tick, _priorities, _normals, _targets, _states)
	PerfScopes.end(&"ai.decide.batch", calling)
	var status: PackedByteArray = answers.get("status", PackedByteArray())
	var chosen: PackedInt32Array = answers.get("chosen", PackedInt32Array())
	var kept: PackedByteArray = answers.get("kept", PackedByteArray())
	var picked: PackedInt32Array = answers.get("state", PackedInt32Array())
	for i in _deciding.size():
		var row_status: int = status[i] if i < status.size() else BATCH_FAILED
		var finish: Finish = Finish.CHOSEN
		match row_status:
			BATCH_DECIDED:
				rows_decided += 1
				AIDeciderBridge.decisions += 1
			BATCH_STATE_CHANGED:
				finish = Finish.STATE_CHANGED
			BATCH_STATE_IN_GDSCRIPT:
				finish = Finish.STATE_IN_GDSCRIPT
			_:
				finish = Finish.ON_ITS_OWN # an error was pushed: the whole decision again, on its own
		_deciding[i].set_batch_answer(finish, chosen[i] if i < chosen.size() else -1, i < kept.size() and kept[i] != 0,
				picked[i] if i < picked.size() else -1)


# AIDecider's numbers (ai_decider.h), which GDScript can't name without the library.
const TARGET_QUERY_HERE := -3
const STATE_IN_GDSCRIPT := -3
const STATE_NO_STATES := -4
const BATCH_DECIDED := 0
const BATCH_STATE_CHANGED := 1
const BATCH_STATE_IN_GDSCRIPT := 2
const BATCH_FAILED := 3


# Ends a detailed scope and starts the next (0 stays 0 while nothing times in detail).
static func _lap(scope: StringName, started: int) -> int:
	if started == 0:
		return 0
	PerfScopes.end(scope, started)
	return PerfScopes.begin_detailed()
