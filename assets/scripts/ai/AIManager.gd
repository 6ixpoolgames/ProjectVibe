# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## The pawn's AI: holds its AI components as children, what they share, and the step that runs them in order.
##
## A component on the pawn ([member Pawn.ai]), added by PawnInitializer from parts/AIManager.tscn. Its children are the AI's components:
## the [AIController] (the AI's hands), [AISensingManager], [AIMemory], [AITargetSelector], [AIStateManager] and
## [AIBehaviourManager]. A pawn scene overrides one by putting its own of that name under its AIManager; PawnInitializer fills in the
## rest. It makes no decisions: it holds what the components share (the pawn, the current target, the pawn's [AIInputs], the last hit
## and swing coming, the waiting decision, and random numbers that replay the same), and the pawn calls [method run_ai] from its own
## tick, which runs [method think]. Behaviours and states get it as their "context" ([code]context.memory[/code],
## [code]context.current_tick[/code], [code]context.random_unit(salt)[/code]). Code outside the AI asks through its request inbox
## ([method add_modifier], [method remove_modifiers], [method set_input]): requests wait for the pawn's next AI step and apply in the
## order asked; one another pawn's AI makes during its own step waits for the next tick's ([member stepping]), so no result depends on
## which pawn ran first. Design: pawn spec 10, 10.7, 10.9 and 16.5.
class_name AIManager
extends Node

## What the AI does while a player has the pawn (pawn spec 10.3).
enum WhilePossessed {
	OFF, ## nothing runs
	MEMORY_ONLY, ## sensing and memory run; states and behaviours pause. The default
	FULL, ## everything runs. The running behaviour's steps wait, and run once the AI controller is in charge again
}

## What the AI does while a player has the pawn. MEMORY_ONLY suits possessing an NPC and letting go: the AI already knows what's around.
@export var while_possessed := WhilePossessed.MEMORY_ONLY
## How often the AI decides, in ticks at 60 a second (15: four times a second). Each pawn is offset by its own number, so a crowd
## doesn't all decide on one tick. Some events wake a decision early (pawn spec 10.9).
@export_range(1, 600, 1, "or_greater") var decision_interval_ticks := 15
## Part of every random number this AI uses, with the match seed; entity numbers still make two pawns differ.
@export var random_seed := 0
## The fewest ticks (at 60 a second) between this AI's sensing passes, refreshes and regular decisions, whatever their own intervals
## say: each keeps its own interval when that's longer. 0 (the default): none. The SignificanceManager sets it from how much the pawn
## matters now (far from every viewer, or the game overloaded), so far-off pawns sense and decide less often (scaling spec 7.1).
var interval_floor_ticks := 0:
	set(value):
		value = maxi(value, 0)
		if value == interval_floor_ticks:
			return
		interval_floor_ticks = value
		if sensing_manager:
			sensing_manager.intervals_changed()

## The AI doesn't think before this tick (-1: no wait), set by [method wait_to_think]. A tick deadline in the pawn's state (pushed,
## server only), so a save made during the wait keeps it and a load restores it as it was.
var first_think_tick := -1:
	set(value):
		first_think_tick = value
		if _tick_state:
			_tick_state.push_value(_first_think_key, value)
# The first tick it waited (wait_to_think), until its first step after the wait; in the pawn's state beside first_think_tick, since that
# step covers the ticks from it.
var _waited_from := -1:
	set(value):
		_waited_from = value
		if _tick_state:
			_tick_state.push_value(_waited_from_key, value)
# The pawn's TickStateComponent and the two entries' keys there, set by _register_saved_state.
var _tick_state: TickStateComponent = null
var _first_think_key := ""
var _waited_from_key := ""
var _covered := 0 # the ticks this step covers past a wait, worked out by think_inbox for the phases after it

## Whether this pawn's AI runs in the game's [AIBatchRunner], when it has one (on by default): its phases run with every other batched
## pawn's, and its decision in one C++ call with theirs. Off: it runs its own step, from its pawn's input, as with no runner. Switch it
## any time; it takes effect at the next tick. A pawn that decides in GDScript stays in the batch, but decides on its own there.
var batched := true:
	set(value):
		if value == batched:
			return
		batched = value
		var behaviours := behaviour_manager
		if behaviours:
			behaviours.place_again() # into the runner's decider, or back to its own
## The tick the [AIBatchRunner] last ran this AI's step: [method run_ai] does nothing on it.
var batch_ran_tick := -1
## How far this tick's step goes, for the [AIBatchRunner]'s phases ([method think_inbox]).
var batch_reach := Reach.ALL
## The tick of the decision the [AIBatchRunner] made (or left) for this pawn to finish in its own turn ([method finish_batch_decision]);
## -1: none.
var batch_decision_tick := -1
var _batch_finish := 0 # AIBatchRunner.Finish
var _batch_slot := -1 # what C++ chose, whether the interrupt rule kept it, the state it picked
var _batch_kept := false
var _batch_state := -1
var _batch_priority := 0 # the decision's reason, taken from the inbox flags as the runner built the row
var _batch_normal := true
var _batch_record: AIDecisionRecord = null

## Where every AI pawn's orders come from, if not from its own AI: called instead of [method think] in each pawn's AI step, as
## [code]order_source.call(context, tick)[/code], to start and stop its behaviours and their steps
## ([method AIBehaviourManager.play_behaviour_started], [method AIBehaviourBase.start_step]). Empty (the default): the AI thinks. For
## playing back an order stream (netcode spec 19.3), recorded through [member AIBehaviourManager.order_listener].
static var order_source := Callable()

## The pawn this AI belongs to, or null if its parent isn't one.
var pawn: Pawn = null
## The tick the AI is running now. Set by [method run_ai] at the start of each AI step.
var current_tick := 0
## What the AI is focused on, picked by the target selector. Null when there's none.
var current_target: Node3D = null:
	set(value):
		current_target = value
		refresh_shared_inputs() # the shared inputs depend on it
		_facts_changed()
## Goes up by one whenever a fact the C++ decider works inputs out from changes: the target, the last hit, the swing coming at it
## ([AIDeciderBridge] copies them again before the next decision).
var facts_version := 0

## The pawn's AI inputs, the numbers its behaviours' conditions read ([AIInputs]). Worked out at each decision; a game writes its
## own with [code]inputs.set_input(name, value)[/code].
var inputs: AIInputs = null
## The AI's blackboard: facts about itself, one row ([constant BLACKBOARD_ROW]), a column per fact, made when first written
## ([code]ensure_column[/code]). The [code]self[/code] source of selectors (step 8e); facts move onto it from [member inputs]
## and the last hit as step 8 goes on.
var blackboard: Object = null # an AIFactTable (C++) or AIFactTableGD, from AIFactTables.make()

## The blackboard's one row.
const BLACKBOARD_ROW := 0

## The AI whose step is running now, or null between AI steps. A request one pawn's AI makes of another during its step waits for the
## next tick's AI step (see [method is_from_another_ai_step]); set by [method think] (and the batch runner) around each pawn's step.
static var stepping: AIManager = null

var _requests: Array = [] # the request inbox: [what, arguments, the first tick it may apply], in the order asked
var _warned_client_request := false
var _decision_waiting := false
var _event_priority := 0 # the strongest reason for the waiting decision (pawn spec 10.7)
var _event_is_normal := true # true when every reason was an ordinary decision tick
var _setup_started := 0 # PerfScopes: when it entered the tree, for pawn.setup.ai


func _init() -> void:
	# Nothing here runs per frame: the pawn calls into the AI parts on its tick.
	set_process(false)
	set_physics_process(false)
	inputs = AIInputs.new(self)
	blackboard = AIFactTables.make()
	blackboard.forget_dead = false # the row is the AI itself, never forgotten
	blackboard.add_row(BLACKBOARD_ROW)
	# A component added or removed: look again next time one is asked for.
	child_entered_tree.connect(_on_components_changed)
	child_exiting_tree.connect(_on_components_changed)


# Its components read the pawn from here as they enter the tree, which is after this (a parent enters first).
func _enter_tree() -> void:
	_setup_started = PerfScopes.begin_detailed()
	pawn = get_parent() as Pawn
	# It tells its pawn it's here, before any part's _ready; the first AIManager a pawn has is the one it uses.
	if pawn and not is_instance_valid(pawn.ai):
		pawn.ai = self
	if pawn == null:
		push_warning("AIManager: its parent isn't a Pawn, so this AI has nothing to drive.")
	add_to_group(GROUP)


## The group every AIManager in the tree is in, so a batch runner added later finds them.
const GROUP := &"ai_managers"


# The AI notes every hit that reaches the pawn, parried ones included, by listening to the AbilityManager's hit_arrived. It joins the
# game's batch runner, if it has one.
func _ready() -> void:
	var abilities := pawn.ability_manager if pawn else null
	if abilities:
		abilities.hit_arrived.connect(note_hit)
	if AIBatchRunner.active and pawn and pawn.ai == self:
		AIBatchRunner.active.join(self)
	_register_saved_state()


# The first-think wait goes in the pawn's state, pushed (recorded only when it changes, which is at a spawn and at the first step after)
# and server only (no client runs the AI), so saves keep it ([SaveGame]). Every machine registers the same entries: the join check
# compares them. The AI never rolls back (only clients do, and they don't run it), so a load of these is a save's, or the same value.
func _register_saved_state() -> void:
	if pawn == null or pawn.ai != self:
		return
	for child in pawn.get_children():
		if child is TickStateComponent:
			var path := String(pawn.get_path_to(self))
			_first_think_key = "%s:first_think_tick" % path
			_waited_from_key = "%s:_waited_from" % path
			var entries: Array[String] = [_first_think_key + " pushed server_only", _waited_from_key + " pushed server_only"]
			if child.add_state_properties(entries):
				_tick_state = child
			return


func _exit_tree() -> void:
	if AIBatchRunner.active:
		AIBatchRunner.active.leave(self)
	PerfScopes.end(&"pawn.setup.ai", _setup_started) # its components entering and getting ready, timed in detail
	_setup_started = 0


# --- Its components (its children; the first of each kind) ---
# Looked for the first time one is asked for, and again after a child is added or removed, so one swapped later is still found.


## The AI's hands, or null if it has no AIController. The pawn's ControllerManager puts it in charge while no player has the pawn.
var controller: AIController:
	get:
		_find_parts_if_needed()
		return _controller

## The pawn's state manager, or null.
var state_manager: AIStateManager:
	get:
		_find_parts_if_needed()
		return _state_manager

## The pawn's behaviour manager, or null.
var behaviour_manager: AIBehaviourManager:
	get:
		_find_parts_if_needed()
		return _behaviour_manager

## The pawn's sensing manager, or null.
var sensing_manager: AISensingManager:
	get:
		_find_parts_if_needed()
		return _sensing_manager

## The pawn's memory, or null.
var memory: AIMemory:
	get:
		_find_parts_if_needed()
		return _memory

## The pawn's target selector, or null.
var target_selector: AITargetSelector:
	get:
		_find_parts_if_needed()
		return _target_selector

var _parts_found := false
var _controller: AIController = null
var _state_manager: AIStateManager = null
var _behaviour_manager: AIBehaviourManager = null
var _sensing_manager: AISensingManager = null
var _memory: AIMemory = null
var _target_selector: AITargetSelector = null


# The first of each AI component among its children.
func _find_parts_if_needed() -> void:
	if _parts_found:
		return
	_parts_found = true
	_controller = null
	_state_manager = null
	_behaviour_manager = null
	_sensing_manager = null
	_memory = null
	_target_selector = null
	for child in get_children():
		if child is AIController and _controller == null:
			_controller = child
		elif child is AIStateManager and _state_manager == null:
			_state_manager = child
		elif child is AIBehaviourManager and _behaviour_manager == null:
			_behaviour_manager = child
		elif child is AISensingManager and _sensing_manager == null:
			_sensing_manager = child
		elif child is AIMemory and _memory == null:
			_memory = child
		elif child is AITargetSelector and _target_selector == null:
			_target_selector = child


func _on_components_changed(_node: Node) -> void:
	_parts_found = false
	if is_node_ready():
		mark_facts_dirty() # another memory, say: its table is written to the C++ row again


# --- Shared inputs (pawn spec 10.8) ---
# Values many states and behaviours read. Each is worked out the first time something asks in a tick, and kept for the rest of
# that tick, so if nothing asks, it costs nothing. Memory indexes only change on a sensing pass, which comes before any reader.

# Each one separately, so asking for the cheap one never pays for the other. ai_stress measured it: Chase asks for the target
# every tick, and working out the most aware entry with it (a loop over every entry) cost more than the rest of the AI together.
var _shared_tick := -1 # the tick the values below belong to; -1: none yet
var _target_index := -1
var _target_index_known := false
var _most_aware := -1
var _most_aware_known := false


## The memory index of the current target, or -1.
func current_target_index() -> int:
	_start_shared_tick()
	if not _target_index_known:
		_target_index_known = true
		var remembered := memory
		_target_index = remembered.find(current_target) if remembered and has_target() else -1
	return _target_index


## The memory index of the entry with the highest awareness now, or -1.
func most_aware_index() -> int:
	_start_shared_tick()
	if not _most_aware_known:
		_most_aware_known = true
		var remembered := memory
		_most_aware = remembered.most_aware_index(current_tick) if remembered else -1
	return _most_aware


func _start_shared_tick() -> void:
	if _shared_tick != current_tick:
		refresh_shared_inputs()
		_shared_tick = current_tick


## Clears the shared inputs, so the next read works them out again. Setting current_target does it.
func refresh_shared_inputs() -> void:
	_shared_tick = -1
	_target_index_known = false
	_most_aware_known = false


## The name of the current state, such as &"Idle", or &"" before the first state is picked.
func current_state_name() -> StringName:
	var states := state_manager
	var state := states.get_current_state() if states else null
	return state.name if state else &""


## The tick of the last hit this pawn took, noted from the AbilityManager's hit_arrived on the server; -1: never hit. Not a memory
## entry: there's no damage sense.
var last_hit_tick := -1
## Who made the last hit.
var last_attacker: Node3D = null
## Where the attacker stood when it hit.
var last_hit_from := Vector3.ZERO


## Called for the AbilityManager's hit_arrived. Notes the hit and asks for a decision at once, so the pawn reacts this tick.
func note_hit(hit: HitInfo) -> void:
	if is_from_another_ai_step():
		_defer(&"note_hit", [hit])
		return
	last_hit_tick = hit.tick
	last_attacker = hit.attacker
	last_hit_from = hit.attacker.global_position if is_instance_valid(hit.attacker) else last_hit_from
	_facts_changed()
	request_decision()


## Who swung the latest swing coming at this pawn ([method note_incoming_attack]), for AIParryBehaviour, or null.
var incoming_attacker: Pawn = null
## The tick that swing started.
var incoming_start_tick := -1
## The tick that swing's hit starts; -1 when nothing is coming.
var incoming_hit_tick := -1


## Called by an enemy's MeleeAttackAbility or FireProjectileStep, on the server, when it starts an attack that may reach this pawn. Notes it and asks for a
## decision at once, since a swing's windup is shorter than the time between ordinary decisions.
func note_incoming_attack(attacker: Pawn, start_tick: int, hit_tick: int) -> void:
	if is_from_another_ai_step():
		_defer(&"note_incoming_attack", [attacker, start_tick, hit_tick])
		return
	incoming_attacker = attacker
	incoming_start_tick = start_tick
	incoming_hit_tick = hit_tick
	_facts_changed()
	request_decision()


## True while a noted swing hasn't hit yet and its attacker is still there and alive.
func has_incoming_attack() -> bool:
	return incoming_hit_tick >= current_tick and is_instance_valid(incoming_attacker) and not incoming_attacker.is_dead()


## Forgets the noted swing, once it's been answered.
func clear_incoming_attack() -> void:
	incoming_attacker = null
	incoming_start_tick = -1
	incoming_hit_tick = -1
	_facts_changed()


## True if the pawn was hit within this many ticks, counted at 60 a second like every AI setting (converted to the match's rate).
func was_hit_within(ticks: int) -> bool:
	return last_hit_tick >= 0 and current_tick - last_hit_tick <= TickDriver.ticks_at_rate(ticks)


## True if the last attacker is in memory.
func last_attacker_is_known() -> bool:
	var remembered := memory
	return remembered != null and is_instance_valid(last_attacker) and remembered.find(last_attacker) >= 0


## Something half-noticed to look at or go and see: the most aware memory entry's last known position while it isn't certain yet;
## null when there's none. An unseen attacker is such an entry (the damage sense). Their conditions check the same facts through
## [method AIInputs.half_noticed_conditions].
func point_of_interest() -> Variant:
	var index := most_aware_index()
	if index >= 0 and not memory.is_certain_at(index):
		return memory.last_known_position_at(index)
	return null


# The C++ decider works the pawn's inputs out from these facts, so it copies them again when this goes up (scaling spec 6.2).
func _facts_changed() -> void:
	facts_version += 1
	mark_facts_dirty()


## A fact the C++ decider copies changed: a batched pawn's bridge goes on the runner's list of rows to write before the next decide call
## (write-through with a dirty list). A pawn deciding on its own reads its version counters before each decision instead.
func mark_facts_dirty() -> void:
	var behaviours: AIBehaviourManager = _behaviour_manager if _parts_found else behaviour_manager
	var bridge: AIDeciderBridge = behaviours.cpp_decider if behaviours else null
	if bridge:
		bridge.mark_dirty()


## True when there's a current target, picked by the target selector.
func has_target() -> bool:
	return is_instance_valid(current_target)


# --- Running the AI ---


## The AI's step, called by the pawn in its input phase. Runs only where the AI runs (offline or the server), never while a rollback
## replays ticks. The pawn's orders for the tick come from [member order_source] if one is set, else from [method think]. If the
## [AIBatchRunner] ran this tick's inbox, sense and decide phases, it finishes the step instead: the decision, then the act phase.
func run_ai(tick: int) -> void:
	if pawn == null or not pawn.runs_ai_here():
		return
	if TickDriver.is_resimulating():
		return # the AI is never rolled back, so a replay must not run it again
	if tick < first_think_tick:
		return
	current_tick = tick
	var outer := stepping
	stepping = self
	if tick == batch_ran_tick:
		if batch_reach == Reach.ALL:
			var decide_started := PerfScopes.begin()
			finish_batch_decision(tick)
			PerfScopes.end(&"ai.decide", decide_started)
			think_act(tick)
		stepping = outer
		return
	# REFACTOR: a prototype hook, one static source for every AI pawn, made for the order replay test; the order stream (netcode spec
	# 19.3) settles its real shape (per world, which pawns it plays).
	if order_source.is_valid():
		order_source.call(self, tick)
	else:
		think(tick)
	stepping = outer


## How far one AI step goes, from [method think_inbox]: while a player has the pawn, only as far as [member while_possessed] allows.
enum Reach {
	INBOX, ## the inbox only (possessed, OFF)
	MEMORY, ## the inbox and sensing (possessed, MEMORY_ONLY)
	ALL, ## everything
}


## The AI thinking, in a fixed order (pawn spec 4, 10.9 and 16.5): the request inbox, sensing, a decision when one is due, the running
## behaviour. While a player has the pawn, only as far as [member while_possessed] allows. [method run_ai] calls it; an
## [member order_source] may too. It's made of the phase functions below, which the [AIBatchRunner] calls for many pawns at once, phase
## by phase: [method think_inbox], [method think_sense], [method think_prepare_decision], [method think_decide], [method think_act].
func think(tick: int) -> void:
	var reach := think_inbox(tick)
	if reach == Reach.INBOX:
		return
	think_sense(tick)
	if reach == Reach.MEMORY:
		return
	think_prepare_decision(tick)
	think_decide(tick)
	think_act(tick)


## The inbox phase: behaviours granted or revoked since the last step ([method AIBehaviourManager.grant_set]), then requests from
## outside the AI, in the order asked. Before anything else, and even while possessed. Returns how far this step goes ([enum Reach]).
func think_inbox(tick: int) -> Reach:
	# The first step after a wait (wait_to_think) covers the ticks it waited, as a stepping pawn's run covers the ticks since its last:
	# a sensing pass or a decision that fell due while it waited happens now, so a new pawn doesn't stand idle up to a whole interval
	# past the wait.
	_covered = 0
	if _waited_from >= 0:
		_covered = tick - _waited_from + 1
		_waited_from = -1
	var has_player := pawn.controller_manager != null and pawn.controller_manager.has_player()
	var ai_behaviour_manager := behaviour_manager
	if ai_behaviour_manager:
		ai_behaviour_manager.apply_pending(tick)
	apply_requests(tick)
	if has_player and while_possessed == WhilePossessed.OFF:
		return Reach.INBOX
	if has_player and while_possessed == WhilePossessed.MEMORY_ONLY:
		return Reach.MEMORY
	return Reach.ALL


## The sense phase: sensing passes and refreshes that are due, written into memory, and forgetting ([AISensingManager]). batch: the
## AI batcher's sense phase ([AISenseBatch]), which queues what it can for its one call and times the whole phase itself.
func think_sense(tick: int, batch: AISenseBatch = null) -> void:
	var ai_sensing_manager := sensing_manager
	# Nothing due (its deadline, AISensingManager.next_sensing_tick): no pass, no refresh, nothing forgotten, so nothing to work out again.
	if ai_sensing_manager and ai_sensing_manager.sensing_due(tick, _covered):
		var sensing_started := PerfScopes.begin() if batch == null else 0 # timed for diagnostics (PerfScopes)
		ai_sensing_manager.tick_sensing(tick, _covered, batch)
		# Sensing can forget rows, which moves the target's: anything read before it this tick (a request) is worked out again.
		refresh_shared_inputs()
		PerfScopes.end(&"ai.sensing", sensing_started)


## Before deciding: a regular decision when one falls due, and the running behaviour checked (one whose tag requirements stopped
## passing, out of shots say, is replaced now, not at the next decision tick).
func think_prepare_decision(tick: int) -> void:
	if is_decision_tick(tick, _covered):
		request_decision()
	var ai_behaviour_manager := behaviour_manager
	if ai_behaviour_manager:
		var check_started := PerfScopes.begin_detailed() if PerfScopes.detailed else 0
		ai_behaviour_manager.check_running(tick)
		if check_started != 0:
			PerfScopes.end(&"ai.check_running", check_started)


## The decide phase, for this pawn alone: if a decision waits, the target, then the state, then the behaviour.
func think_decide(tick: int) -> void:
	var decide_started := PerfScopes.begin()
	decide_waiting(tick)
	PerfScopes.end(&"ai.decide", decide_started)


## The decision waiting, if one is: the target, then the state, then the behaviour, each timed. [method think_decide] calls it, and the
## [AIBatchRunner] for a pawn it can't batch.
func decide_waiting(tick: int) -> void:
	if has_decision_waiting():
		var record := begin_record()
		var part_started := PerfScopes.begin() # each part timed on its own too (PerfScopes)
		var ai_target_selector := target_selector
		if ai_target_selector:
			ai_target_selector.update_target(tick) # first, because states such as Combat look at the current target
		PerfScopes.end(&"ai.decide.target", part_started)
		part_started = PerfScopes.begin()
		var ai_state_manager := state_manager
		if ai_state_manager:
			ai_state_manager.update_state(tick) # a change asks for a decision with the new state's priority
		PerfScopes.end(&"ai.decide.state", part_started)
		finish_record_before_behaviour(record)
		part_started = PerfScopes.begin()
		var ai_behaviour_manager := behaviour_manager
		if ai_behaviour_manager:
			ai_behaviour_manager.decide(tick, record)
		else:
			clear_decision()
		PerfScopes.end(&"ai.decide.behaviour", part_started)


## The [AIBatchRunner]: this pawn's decision this tick finishes in its own turn, as [enum AIBatchRunner.Finish] says; for a row in the
## C++ call, with the reason taken from the inbox flags and the record begun.
func hold_batch_decision(tick: int, finish: int, priority := 0, normal := true, record: AIDecisionRecord = null) -> void:
	batch_decision_tick = tick
	_batch_finish = finish
	_batch_priority = priority
	_batch_normal = normal
	_batch_record = record


## The [AIBatchRunner]: what its C++ call answered for this pawn's row.
func set_batch_answer(finish: int, slot: int, kept: bool, state: int) -> void:
	_batch_finish = finish
	_batch_slot = slot
	_batch_kept = kept
	_batch_state = state
	if finish == AIBatchRunner.Finish.ON_ITS_OWN:
		request_decision(_batch_priority, _batch_normal) # the call failed: the decision waits again, decided on its own in its turn
		_batch_record = null


## Finishes the decision the [AIBatchRunner] made or left this tick, in the pawn's own turn: C++'s choice applied (the switch), or for a
## row handed back, the rest of [method think_decide] done here (the state entered or picked, the behaviour decided on its own).
func finish_batch_decision(tick: int) -> void:
	if batch_decision_tick != tick:
		return
	batch_decision_tick = -1
	var record := _batch_record
	_batch_record = null
	var behaviours := behaviour_manager
	match _batch_finish:
		AIBatchRunner.Finish.CHOSEN:
			finish_record_before_behaviour(record)
			behaviours.apply_cpp_choice(_batch_slot, _batch_kept, tick, _batch_priority, _batch_normal, record)
		AIBatchRunner.Finish.STATE_CHANGED, AIBatchRunner.Finish.STATE_IN_GDSCRIPT:
			AIBatchRunner.rows_handed_back += 1
			request_decision(_batch_priority, _batch_normal) # back as it was before the call; a state change adds its priority
			var part_started := PerfScopes.begin()
			if _batch_finish == AIBatchRunner.Finish.STATE_CHANGED:
				state_manager.apply_pick(_batch_state, tick)
			else:
				state_manager.update_state(tick)
			PerfScopes.end(&"ai.decide.state", part_started)
			finish_record_before_behaviour(record)
			part_started = PerfScopes.begin()
			behaviours.decide(tick, record)
			PerfScopes.end(&"ai.decide.behaviour", part_started)
		_:
			AIBatchRunner.rows_handed_back += 1
			decide_waiting(tick)


## The [AIBatchRunner] found a decision it made never finished (the pawn left the ticks before its turn): C++'s copy of the state is put
## right from the behaviour nodes, and the decision waits again.
func drop_batch_decision() -> void:
	batch_decision_tick = -1
	_batch_record = null
	if _batch_finish == AIBatchRunner.Finish.ON_ITS_OWN:
		return # never taken from the inbox flags
	var behaviours := behaviour_manager
	if behaviours and behaviours.cpp_decider:
		behaviours.cpp_decider.copy_state()
	request_decision(_batch_priority, _batch_normal)


## A record of the decision about to be made, only while something listens ([member AIBehaviourManager.decision_listener]), with the
## target and the state before their updates; null otherwise. The behaviour manager fills in the rest.
func begin_record() -> AIDecisionRecord:
	if not AIBehaviourManager.decision_listener.is_valid():
		return null
	var record := AIDecisionRecord.new()
	record.cause = AIDecisionRecord.CAUSE_AI_STEP
	record.note_target_before(current_target)
	record.state_before = current_state_name()
	return record


## Notes the target and the state after their updates in a record from [method begin_record] (null: nothing).
func finish_record_before_behaviour(record: AIDecisionRecord) -> void:
	if record:
		record.note_target_after(current_target)
		record.state_after = current_state_name()


## The act phase: the running behaviour's tick, when it's due.
func think_act(tick: int) -> void:
	var ai_behaviour_manager := behaviour_manager
	if ai_behaviour_manager:
		var behaviours_started := PerfScopes.begin()
		ai_behaviour_manager.tick_running(tick)
		PerfScopes.end(&"ai.behaviours", behaviours_started)

# --- The request inbox ---


## Asks for a behaviour modifier to be added under this source ([method AIBehaviourManager.add_modifier]), at the pawn's next AI step.
func add_modifier(modifier: AIBehaviourModifier, source: Variant) -> void:
	_request(&"add_modifier", [modifier, _source_key(source)])


## Asks for every behaviour modifier this source added to be taken away, at the pawn's next AI step.
func remove_modifiers(source: Variant) -> void:
	_request(&"remove_modifiers", [_source_key(source)])


## Asks for one of the AI's own inputs (a game's, such as &"morale") to be set, at the pawn's next AI step ([method AIInputs.set_input]).
func set_input(input_name: StringName, value: float) -> void:
	_request(&"set_input", [input_name, value])


## Applies the requests waiting in the inbox that may apply by this tick (-1: [member TickDriver.tick]), in the order asked; one another
## pawn's AI made during this tick's AI step waits for the next. [method think] calls it first; a test can call it directly.
func apply_requests(tick := -1) -> void:
	if _requests.is_empty():
		return
	if tick < 0:
		tick = TickDriver.tick
	var waiting := _requests
	_requests = []
	var behaviours := behaviour_manager
	for request: Array in waiting:
		if request[2] > tick:
			_requests.append(request) # asked by another pawn's AI step this tick: the next tick's
			continue
		var args: Array = request[1]
		match request[0]:
			&"add_modifier":
				if behaviours:
					behaviours.add_modifier(args[0], args[1])
			&"remove_modifiers":
				if behaviours:
					behaviours.remove_modifiers(args[0])
			&"set_input":
				if inputs:
					inputs.set_input(args[0], args[1])
			&"request_decision":
				request_decision(args[0], args[1])
			&"note_hit":
				note_hit(args[0])
			&"note_incoming_attack":
				note_incoming_attack(args[0], args[1], args[2])


## How many requests are waiting for the pawn's next AI step.
func waiting_requests() -> int:
	return _requests.size()


## True while another pawn's AI step runs ([member stepping]): a request made now is that AI's of this one, so it waits for the next
## tick's AI step (docs/pawn/AI_BATCHER_PROPOSAL.md 2.6). Then no result depends on which pawn's step ran first, in the per-pawn path
## or the batch.
func is_from_another_ai_step() -> bool:
	return stepping != null and stepping != self


func _request(what: StringName, args: Array) -> void:
	if pawn and not pawn.runs_ai_here():
		if not _warned_client_request:
			_warned_client_request = true
			push_warning("AIManager: %s (on %s) is ignored here: the AI runs only on the server." % [what, pawn.name])
		return
	if is_from_another_ai_step():
		_defer(what, args)
		return
	_requests.append([what, args, TickDriver.tick])
	if pawn:
		pawn.wake()


# A request another pawn's AI step made of this one: into the inbox for the next tick, and the pawn woken for that tick, not this one.
# Waking it now would run a pawn that's later in the order this same tick, and not one that's earlier: the order dependence this rule
# removes.
func _defer(what: StringName, args: Array) -> void:
	var tick: int = TickDriver.tick
	_requests.append([what, args, tick + 1])
	if pawn:
		pawn.wake_by(tick + 1)


# A source as a key, taken when asked: an object by its instance id, so one freed before the request applies still matches.
static func _source_key(source: Variant) -> Variant:
	return source.get_instance_id() if source is Object else source


# --- Decisions ---


## True on this pawn's regular decision ticks, every [member decision_interval_ticks], offset by its own number.
## The next tick the AI needs its pawn to run after tick, so a sleeping pawn wakes for it: the soonest of its next sensing pass, its
## next decision, and the running behaviour's next tick (its tick_interval, its wake_at tick, a modifier's deadline). The next tick
## while a decision waits, a request is in, or the running behaviour's steps run or an event woke it (they act every tick). -1: no AI
## runs here.
func next_deadline(tick: int) -> int:
	if pawn == null or not pawn.runs_ai_here() or pawn.is_dead():
		return -1
	if first_think_tick > tick:
		return first_think_tick # nothing runs before it, whatever waits
	if has_decision_waiting() or not _requests.is_empty():
		return tick + 1
	var offset := pawn.entity_number()
	var soonest := Pawn.next_fire_after(tick, offset, decision_interval_now())
	if sensing_manager:
		soonest = mini(soonest, sensing_manager.next_pass_after(tick))
	if behaviour_manager:
		soonest = mini(soonest, behaviour_manager.next_deadline(tick))
	return soonest


## True if a regular decision falls due on this tick, or on one it skipped since its last run (a pawn running every Nth tick, pawn spec
## 8.21), or on one of the covered ticks before it (its first step after a wait, [method wait_to_think]).
func is_decision_tick(tick: int, covered := 0) -> bool:
	return Pawn.fires_in_run(tick, maxi(pawn.ticks_elapsed, covered), pawn.entity_number(), decision_interval_now())


## The ticks between regular decisions now, at the match's tick rate: [member decision_interval_ticks], or [member interval_floor_ticks]
## if that's longer.
func decision_interval_now() -> int:
	var interval := TickDriver.ticks_at_rate(decision_interval_ticks)
	return maxi(interval, TickDriver.ticks_at_rate(interval_floor_ticks)) if interval_floor_ticks > 0 else interval


## Asks for a decision this tick. priority is how strong the reason is: 0 for an ordinary decision, a state's priority for a state
## change. normal is true only for an ordinary decision, the one kind a behaviour's min_run_ticks holds off. Several requests in one
## tick combine into one decision with the strongest reason.
func request_decision(priority: int = 0, normal: bool = true) -> void:
	if is_from_another_ai_step():
		_defer(&"request_decision", [priority, normal])
		return
	if pawn:
		pawn.wake() # a sleeping pawn decides on its next tick
	if _decision_waiting:
		_event_priority = maxi(_event_priority, priority)
		_event_is_normal = _event_is_normal and normal
	else:
		_decision_waiting = true
		_event_priority = priority
		_event_is_normal = normal


## True when a decision is waiting to happen.
func has_decision_waiting() -> bool:
	return _decision_waiting


## The strongest reason for the waiting decision. Only meaningful while one is waiting.
func waiting_event_priority() -> int:
	return _event_priority


## True when the waiting decision is only an ordinary one.
func waiting_event_is_normal() -> bool:
	return _event_is_normal


## The behaviour manager calls this once it has made the decision.
func clear_decision() -> void:
	_decision_waiting = false
	_event_priority = 0
	_event_is_normal = true


## Holds the AI back until until_tick: it doesn't run before then, and its first step after covers the ticks from from_tick, so a
## sensing pass or a decision that fell due meanwhile happens then. The [SpawnManager] calls it for a pawn spawned in play
## ([member SpawnManager.setup_window_ticks]), so the setup that can wait is done over those ticks ([method prepare_ahead]). Until then
## the pawn does what a new pawn does before its first thought: nothing of its own. Requests wait for that first step.
func wait_to_think(from_tick: int, until_tick: int) -> void:
	first_think_tick = until_tick
	_waited_from = from_tick if until_tick > from_tick else -1


## Does now the setup its first thought would otherwise do: the C++ decider's bridge (the brain's description, its key, the decider's
## row). The [SpawnSetupQueue] calls it between a pawn's spawn and its [member first_think_tick]. It can't change what the AI decides:
## the bridge is the same one the first decision would build (it copies the behaviour manager's state as it is then, and is told of
## every change after), and a change to where the pawn decides before then makes the next decision build it again, as always.
func prepare_ahead() -> void:
	if pawn == null or not pawn.runs_ai_here():
		return
	var behaviours := behaviour_manager
	if behaviours:
		var started := PerfScopes.begin_detailed()
		behaviours.placed_decider()
		PerfScopes.end(&"spawning.setup.ai_decider", started)


# --- Random numbers that replay the same ---


## A number from 0 up to (not including) 1 for this tick. salt says what it's for (a behaviour uses its name's hash). The same
## seed, pawn, tick and salt give the same number on every machine and run.
func random_unit(salt: int) -> float:
	return random_unit_at(current_tick, salt)


## random_unit() for a given tick.
func random_unit_at(tick: int, salt: int) -> float:
	return DeterministicRandom.unit_seeded(effective_seed(), pawn.entity_number() if pawn else 0, tick, salt)


## A number from -1 to 1. See random_unit().
func random_signed(salt: int) -> float:
	return random_unit(salt) * 2.0 - 1.0


## The seed this AI's rolls use: [member random_seed] plus the match's ([member DeterministicRandom.match_seed]). The C++ decider is
## given the same when the pawn joins it.
func effective_seed() -> int:
	return random_seed + DeterministicRandom.match_seed
