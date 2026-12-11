# Written by Claude (claude-opus-5-5), 2026-11-07. History: abilities/CHANGELOG.md.
## Starts, runs and stops a pawn's abilities, and takes the hits that land on it.
##
## A part on the pawn, added by PawnInitializer, with the abilities as its children. The pawn calls [method tick_abilities] once a tick,
## after its input arrives and before [code]move_and_slide[/code]: one locomotion ability runs, then pressed actions start the ready
## ability with the highest priority. Timers are tick deadlines (ability spec 4), so nothing counts down. It owns the cancelling rules,
## the combo counter and the hit path; abilities also start from gameplay events ([member AbilityDefinition.trigger_event]). Everything that persists
## between ticks lives on the abilities (and the combo counter here) and rolls back. Outside code only talks to the manager:
## [codeblock]
## pawn.ability_manager.can_start(&"jump")      # could a press start something now? (the AI asks)
## pawn.ability_manager.action_for_tag(tag)     # the action to press for a kind of ability, such as ability.movement.advanced
## pawn.ability_manager.start_ability(ability)  # starts one with no trigger action, such as Knockback, by the same rules
## pawn.ability_manager.receive_hit(hit)        # something hit this pawn (server)
## [/codeblock]
## Design: pawn spec 8, 8.6, 8.11, 8.16, 8.20, 15.2, 16.7.
class_name AbilityManager
extends Node

# Abilities _run_actions started in place of the one it was looking at, so the same pass doesn't also tick them. Kept so it isn't made
# anew every tick.
var _started_later: Array[AbilityBase] = []

## A hit arrived but was blocked, on the server: reason is dead, invulnerable or parried ([ReceiveHitAbility]; a parry's reply has
## been booked). Sent after [signal hit_arrived]; none of its effects land.
signal hit_blocked(hit: HitInfo, reason: StringName)

## An ability started.
signal ability_started(ability: AbilityBase)
## An ability started on a pawn this machine only draws, seen as a loaded cue (or record) moving its started_at on: for sounds and
## other cosmetic things, since nothing simulates it here. Not a gameplay event: [signal ability_started] is.
signal ability_started_drawn(ability: AbilityBase)
## An ability stopped, finished or cancelled.
signal ability_finished(ability: AbilityBase)
## An ability was cancelled by another starting, sent after [signal ability_finished] for it.
signal ability_cancelled(ability: AbilityBase, by: AbilityBase)
## A step of a stepped ability started (pawn spec 8.20). Sent by [method AbilityBase.start_step].
@warning_ignore("unused_signal")
signal step_started(ability: AbilityBase, step: AbilityStep)
## A step stopped; reason is "done", "released", "failed" or "cancelled". Sent by [method AbilityBase.stop_step].
@warning_ignore("unused_signal")
signal step_finished(ability: AbilityBase, step: AbilityStep, reason: String)
## A hit reached this pawn, on the server: every hit that counts (not one ignored with status.hit_immune), blocked ones too, before
## its effects land, so the AI notes every attack. Sent by the hit ability ([ReceiveHitAbility]).
signal hit_arrived(hit: HitInfo)
## A hit landed, on the server, after its effects were applied (pawn spec 8.11); hit.damage_dealt is the Health it took. Not sent for a
## blocked hit.
signal hit_received(hit: HitInfo)
## This pawn died, once, on the server, after its Death ability started. hit is what did it, or null. Parts clean up by listening.
signal died(pawn: Pawn, hit: HitInfo)

var _full_movement_abilities: Array[AbilityBase] = [] # those with needs_full_movement (pawn spec 8.22)
var _locomotion_pausers: Array[AbilityBase] = [] # those with pauses_locomotion, usually just Dash

var pawn: Pawn = null
var _driver: Node = null # the TickDriver, for hits during simulate
var _death: AbilityBase = null # the first ability answering to ability.death, found with the abilities
var _knockback: AbilityBase = null # the first answering to ability.combat.knockback, for get_knockback()

var _abilities: Array[AbilityBase] = [] # every ability, in run order: by priority, then tree order
var _locomotions: Array[AbilityBase] = []
var _actions: Array[AbilityBase] = []
var _default_locomotion: AbilityBase = null
var _locked_mask := 0 # categories locked right now, as bits
# Gates and channels (pawn spec 15.2): only what has a reason to run this tick runs.
var _timed: Array[AbilityBase] = [] # abilities with a timer running (a run, a cooldown or a buffered press)
var _next_deadline := -1 # the soonest cooldown, buffer or charge still ahead, when _timed was built; -1: none
var _by_action := {} # trigger action -> Array[AbilityBase] answering to it, in run order, so can_start() looks only at those
var _by_event := {} # trigger event -> Array[AbilityBase] it starts, in run order
const _NONE: Array[AbilityBase] = [] # what _by_action gives for an action nothing answers to
# The active list: each tick _run_actions visits only the actions with work (running, a press waiting in a buffer, or pressed now),
# by their index in _actions, so the order is the full list's.
var _actions_by_bit := {} # an input bit -> PackedInt32Array, the indices in _actions whose trigger_bit has it
var _running_actions := PackedInt32Array() # the actions running a timed run, as indices in _actions, sorted
var _work := PackedInt32Array() # this tick's actions with work, as indices in _actions, sorted
var _work_at := -1 # the index in _actions _run_actions is looking at; -1 outside its pass
var _no_indices := PackedInt32Array() # what _actions_by_bit gives for a bit no action answers to

# Where the ability section is pushed: the pawn's TickStateComponent and its entry there, set by _register_rollback_state.
var _tick_state: TickStateComponent = null
var _pushed_keys := {}

## The ability section (pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md): a record per granted ability, sorted by name, each
## [code][name, origin uid, source, its fields...][/code] ([method AbilityBase.make_record]). One pushed state entry, so the abilities a
## pawn has can change in play: snapshots, rollback and replays carry it, and loading it makes the abilities match (missing ones are
## built from their origin, ones not in it are switched off). Read it; [method grant_ability] and [method revoke] change it.
var ability_records: Array:
	get:
		_flush_records()
		return _records
	set(value):
		_load_records(value)
## The cue section (bandwidth R2): a cue record per granted ability, in the ability section's order ([method AbilityBase.make_cue_record]).
## With [member NetworkSessionSingleton.ability_cues_for_followers] on, a client that only draws the pawn gets this instead of
## [member ability_records] (owner_only, for its owner and clients that predict it): what animation, effects and death read. Loading it
## on a pawn this machine only draws makes the abilities match, as [member ability_records] does, with the cue fields set; on one it
## simulates it does nothing, the ability section being the source there.
var ability_cues: Array:
	get:
		_flush_records()
		# Kept up to date only on a server (_flush_records); elsewhere made now from the section, which only tests, diagnostics and
		# the store's first read of the entry ask for.
		var following := _tick_state != null and _tick_state.rollback_mode == TickStateComponent.RollbackMode.FOLLOW_SERVER
		return _cues if following or (NetworkSession.is_server() and not _cues_stale) else _cues_of_section() # a follower's: as loaded
	set(value):
		_load_cues(value)
## Ticks a revoked ability's node is kept, switched off, before it's freed: the rollback history's depth, so a rollback can bring it back.
const REVOKED_KEPT_TICKS := 64
const RECORDS_KEY := "ability_records"
const CUES_KEY := "ability_cues"
var _records: Array = []
var _cues: Array = [] # the cue section, made from _records at each flush that changes it (only with the cue entry registered)
var _cue_of := {} # ability name -> its last cue record, made only when its record changes
const INDEXED_CUE_MAX := 30 # the highest index an indexed cue record's name (one control character, 1 to 31) carries
const INDEXED_CUE_CHECK := 0x7FFF # its origin field: the low 15 bits of its real name's hash (two bytes on the wire)
var _starting: Array = [] # [name, origin uid, source] of each ability it started with, by name
var _starting_index := {} # name -> its index in _starting
var _refused_warned := false
var _cues_stale := false # a loaded section (a rollback) left _cue_of behind: the next flush that changes anything makes every cue again
var _dirty := {} # ability -> true: its record is built again at the next flush
var _record_of := {} # ability name -> its last record
var _records_pushed := false # the store has the section (the pawn's tick state took the entry)
static var _waiting_managers: Array[AbilityManager] = [] # managers with a change since the last flush, flushed after simulate
var _waiting_for_flush := false # in _waiting_managers
var _flush_hooked := false # while waiting, the after_simulate flush was checked to be connected
var _granted_changed := true # an ability was granted, revoked or freed since the last flush: the section's names are worked out again
var _sorted_names: Array = [] # the section's ability names, sorted, as of the last time they were worked out
## Goes up by one whenever what [method can_start] answers may change (a run or step starting or ending, a deadline passing, effects
## changing, the owned tags changing while an ability has start requirements); the AI keeps its last answer until it moves (scaling
## spec 6.2). A passed deadline or a tag change moves it when next read, so the AI sees a cooldown end on its tick.
var readiness_version := 0:
	get:
		_note_deadline_passed()
		_note_tags_changed()
		return readiness_version
var _timers_dirty := true # a timer started or reached 0, so _timed is rebuilt before it's next used
var _locks_dirty := true # an action started or stopped, so the locks are worked out again before they're next used
var _every_tick_abilities: Array[AbilityBase] = [] # abilities whose script overrides every_tick()
var _action_bits := 0 # the input bits of every action's trigger_action: the presses anything here answers to
var _follows_body := {} # trigger action -> true when an ability on it has its own can_start(), such as Jump needing the ground
var _charged: Array[AbilityBase] = [] # abilities with limited uses
var _record_readers: Array[AbilityBase] = [] # abilities with AbilityBase.record_reads_nodes, read again each tick they run
var _next_charge_tick := -1 # the soonest charge deadline (a restore, a change ending) among them; -1: none
var _has_start_requirements := false # some ability here has start_requirements, so owned-tag changes move readiness_version
var _tags_version_seen := -1


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _enter_tree() -> void:
	pawn = get_parent() as Pawn
	# It tells its pawn it's here, before any part's _ready; the first AbilityManager a pawn has is the one it uses.
	if pawn and not is_instance_valid(pawn.ability_manager):
		pawn.ability_manager = self
	if pawn == null:
		push_warning("AbilityManager: its parent isn't a Pawn, so it does nothing.")


func _ready() -> void:
	var driver: Node = get_node_or_null("/root/TickDriver")
	_driver = driver
	# Timed in detail as pawn.setup.abilities.* (PerfScopes): a new pawn's abilities are most of what spawning it costs.
	var started := PerfScopes.begin_detailed()
	# The unit's own ability sets (its PawnDefinition), as children before the first gathering, as if the scene had them.
	if pawn and pawn.definition:
		for abilities in pawn.definition.ability_sets:
			if abilities == null:
				continue
			for entry in abilities.abilities:
				var ability := _make_ability(entry) if entry else null
				if ability == null:
					continue
				var existing := get_node_or_null(NodePath(String(ability.name)))
				if existing:
					remove_child(existing)
					existing.free()
				ability.grant_source = pawn.definition.source()
				add_child(ability)
	PerfScopes.end(&"pawn.setup.abilities.grant", started)
	started = PerfScopes.begin_detailed()
	_collect_abilities()
	PerfScopes.end(&"pawn.setup.abilities.collect", started)
	started = PerfScopes.begin_detailed()
	_note_starting_abilities()
	_register_rollback_state()
	PerfScopes.end(&"pawn.setup.abilities.rollback", started)
	if pawn:
		pawn.gameplay_event_received.connect(_on_gameplay_event)


## The next tick a timer of its abilities ends (a cooldown, a buffer, the combo window, a charge coming back), or -1 with none. A
## sleeping pawn wakes for it.
func next_deadline() -> int:
	if _timers_dirty:
		_rebuild_timed()
	var soonest := _next_deadline
	if _next_charge_tick >= 0 and (soonest < 0 or _next_charge_tick < soonest):
		soonest = _next_charge_tick
	return soonest


## The pawn calls this once a tick; dt is the fixed tick length. Order: deadlines passed, locomotion, then actions (see the README).
func tick_abilities(dt: float) -> void:
	if pawn == null:
		return
	# Timed for diagnostics (PerfScopes), checked here since this runs for every pawn every tick.
	var timed := PerfScopes.detailed
	var part_started := PerfScopes.begin_detailed() if timed else 0
	# Each step only touches what has a reason to run (pawn spec 15.2).
	if _locks_dirty:
		_recompute_locks()
	_note_deadline_passed()
	if _timers_dirty:
		_rebuild_timed()
	var now: int = TickDriver.tick
	if _next_charge_tick >= 0 and now >= _next_charge_tick:
		for ability in _charged:
			ability.apply_charge_deadlines(now)
		_timers_dirty = true
		_rebuild_timed()
	if part_started != 0:
		PerfScopes.end(&"pawn.abilities.timers", part_started)
	part_started = PerfScopes.begin_detailed() if timed else 0
	for ability in _every_tick_abilities:
		ability.every_tick(dt)
	if part_started != 0:
		PerfScopes.end(&"pawn.abilities.every_tick", part_started)
	part_started = PerfScopes.begin_detailed() if timed else 0
	_run_locomotion(dt)
	if part_started != 0:
		PerfScopes.end(&"pawn.abilities.locomotion", part_started)
	part_started = PerfScopes.begin_detailed() if timed else 0
	var pressed_bits: int = _held() & ~_previous_held() # this tick's presses as bits, worked out once (pawn spec 15.2)
	if _gather_action_work(pressed_bits):
		_run_actions(dt, pressed_bits)
	if part_started != 0:
		PerfScopes.end(&"pawn.abilities.actions", part_started)
	part_started = PerfScopes.begin_detailed() if timed else 0
	# A running ability whose record reads a node (a sweep's world anchor, which has no setter) is read again each tick it runs. Every
	# other field is pushed by its setter, which marks the ability dirty itself, so the rest aren't looked at.
	for ability in _record_readers:
		if ability.is_running_timed():
			_dirty[ability] = true
	if not _dirty.is_empty():
		_flush_records() # before the commit, in a rollback's replay too (which has no after_simulate)
	if part_started != 0:
		PerfScopes.end(&"pawn.abilities.records", part_started)


## The abilities' timers call this when one is set (pawn spec 15.2).
func timers_changed() -> void:
	_timers_dirty = true
	_locks_dirty = true
	readiness_version += 1


# A cooldown, buffer or combo window ended since the last look: what can start may have changed, and _timed is out of date. Once per
# deadline: the next is found when _timed is rebuilt.
func _note_deadline_passed() -> void:
	if _next_deadline >= 0 and TickDriver.tick >= _next_deadline:
		_next_deadline = -1
		readiness_version += 1
		_timers_dirty = true


## After a rollback loads this pawn's state: what's worked out from the deadlines is worked out again. A loaded deadline equal to the
## one it replaces calls no setter, but the soonest one still ahead depends on the tick, which went back.
func state_loaded() -> void:
	timers_changed()
	for ability in _charged:
		ability.update_charges_tag() # a loaded value equal to the one it replaces calls no setter
	for ability in _abilities:
		if ability.is_stepped():
			ability.timeline_loaded() # its running entries' values back onto their steps


# The owned tags changed since the last look, and some ability's start requirements read them: what can start may have changed.
func _note_tags_changed() -> void:
	if not _has_start_requirements or pawn == null or pawn.owned_tags == null:
		return
	var version := pawn.owned_tags.version
	if version != _tags_version_seen:
		_tags_version_seen = version
		readiness_version += 1


## Moves [member readiness_version] on for a change made outside the abilities; the StatusManager calls it when effects change.
func readiness_changed() -> void:
	readiness_version += 1


## True if an ability on this action has its own [method AbilityBase.can_start], which can change without telling the manager (Jump
## needs the ground). The AI asks such an action at every decision, whatever [member readiness_version] says.
func ready_follows_body(action: StringName) -> bool:
	return _follows_body.has(action)


## True if the pawn can sleep as far as its abilities go (pawn spec 15.3): no timer running (unless that ability can wait), no combo
## window open, and every every_tick() ability agrees.
func can_sleep() -> bool:
	if _timers_dirty:
		_rebuild_timed()
	# Death can wait while Health is 0, so a corpse doesn't run its abilities every tick.
	for ability in _timed:
		if not ability.can_sleep_while_running():
			return false
	# Timers that end later (a cooldown, a buffer, the combo window, a charge coming back) don't keep it awake: a sleeping pawn wakes for
	# the soonest (next_deadline). One ending now does, so it's seen (readiness_version, the has-charges tag the AI reads).
	var soonest := next_deadline()
	if soonest >= 0 and soonest <= TickDriver.tick:
		return false
	for ability in _every_tick_abilities:
		if not ability.can_sleep():
			return false
	return true


## True if pressing this action now would start something, counting abilities it would cancel. Changes nothing; looks only at the
## abilities on that action.
func can_start(action: StringName) -> bool:
	for ability: AbilityBase in _by_action.get(action, _NONE):
		if not ability.is_running_timed() and _is_ready(ability):
			return true
	return false


## The action to press to start an ability in this group (a category or extra_category such as &"ability.movement.advanced"): the
## highest-priority one that could start now, boosts included; &"" if none. For the AI, so a behaviour asks for a kind of ability, not
## one by name. It answers with an action because everything a pawn does goes through its (rolled back) input. Changes nothing.
func action_for_tag(tag: StringName) -> StringName:
	var bit := TagRegistry.own_bit(tag) if TagRegistry.has_tag(tag) else 0
	if bit == 0:
		return &"" # an unknown tag matches nothing, and isn't added
	var best: AbilityBase = null
	for ability in _actions:
		if ability.settings.trigger_action != &"" and ability.category_mask & bit != 0 and not ability.is_running_timed() and _is_ready(ability):
			if best == null or press_priority_now(ability) > press_priority_now(best):
				best = ability
	return best.settings.trigger_action if best else &""


## Starts an ability by the same rules as a press (cooldown, can_start, cancelling what conflicts). For abilities started by code,
## such as Knockback. One already running starts again from the beginning. Returns false if it couldn't start.
func start_ability(ability: AbilityBase) -> bool:
	if ability == null or ability.manager != self:
		return false
	if pawn:
		pawn.wake() # started from code or an event: a sleeping pawn runs it from next tick
	if ability.is_running_timed():
		# Starting again ends the run properly first (steps end, stop() runs, ability_finished goes out). Whether it may start is
		# checked first, as if it weren't running; if not, the run carries on.
		var ends := ability.ends_at
		ability.ends_at = -1
		var may_restart := _is_ready(ability)
		ability.ends_at = ends
		if not may_restart:
			return false
		_finish(ability)
		ability.ready_at = TickDriver.tick # starts again from the beginning, without a cooldown in between
	if not _is_ready(ability):
		return false
	_clear_way(ability)
	_start(ability)
	return true


## Starts an ability from a gameplay event, by the same rules as a press: the event is its [member AbilityBase.trigger_data] while it
## starts, and [method AbilityBase.prepare_from_event] sees it first. The manager calls it for each ability whose trigger_event the
## pawn receives; Death starts only on the authority and only once, then [signal died] goes out. Returns false if it couldn't start.
func start_from_event(ability: AbilityBase, event: GameplayEventData) -> bool:
	if ability == _death and (not pawn.is_authority() or pawn.is_dead()):
		return false
	ability.trigger_data = event
	ability.prepare_from_event(event)
	# An event may say how hard what it starts interrupts (a push's strength), in place of the ability's own number.
	var strength: Variant = event.get(&"interrupt_priority")
	ability.event_interrupt_priority = int(strength) if strength != null else -1
	var started := start_ability(ability)
	ability.event_interrupt_priority = -1
	ability.trigger_data = null
	if started and ability == _death:
		died.emit(pawn, event.optional_object as HitInfo)
	return started


## True while the pawn owns status.invulnerable (a Dash's first 11 ticks): hits are blocked, a swing passes it by, and harmful effects
## are refused.
func is_invulnerable() -> bool:
	return pawn != null and pawn.owned_tags != null and pawn.owned_tags.has(Tags.STATUS.INVULNERABLE)


## True while a timed action is running, such as an attack's swing.
func is_busy() -> bool:
	for ability in _actions:
		if ability.is_running_timed():
			return true
	return false


## True if any ability answers to this action.
func has_action(action: StringName) -> bool:
	for ability in _abilities:
		if ability.settings.trigger_action == action:
			return true
	return false


## Stops every running ability, which starts their cooldowns.
func stop_all() -> void:
	for ability in _abilities:
		if ability.is_running_timed():
			_finish(ability)
	_recompute_locks()


## Stops whatever is running for this action, which starts its cooldown.
func cancel(action: StringName) -> void:
	for ability in _abilities:
		if ability.settings.trigger_action == action and ability.is_running_timed():
			_finish(ability)


## True if this ability's category is locked out right now.
func is_locked(ability: AbilityBase) -> bool:
	return ability.category_mask & _locked_mask != 0


## True while an ability with needs_full_movement runs (Dash, Knockback), so the pawn moves by physics, not the CrowdMover (pawn spec 8.22).
func needs_full_movement() -> bool:
	for ability in _full_movement_abilities:
		if ability.is_running_timed():
			return true
	return false


## Every ability, in run order.
func get_abilities() -> Array[AbilityBase]:
	return _abilities.duplicate()


## This pawn's knockback: the first ability whose category answers to [code]ability.combat.knockback[/code] (a [KnockbackAbility] by
## default), or null. Death is found the same way, by [code]ability.death[/code].
func get_knockback() -> AbilityBase:
	return _knockback


## True while any ability on this action runs. Cheap, for asking every tick: looks only at abilities with a timer going.
func is_action_running(action: StringName) -> bool:
	if _timers_dirty:
		_rebuild_timed()
	for ability in _timed:
		if ability.settings.trigger_action == action and ability.is_running_timed():
			return true
	return false


# --- Internals ---


func _run_locomotion(dt: float) -> void:
	var held := _held() # read once: this runs for every pawn every tick
	var chosen: AbilityBase = null
	for ability in _locomotions:
		if ability.trigger_bit == 0: # no action of its own (reads the bit, not the setting: this runs every tick)
			continue
		var wanted := held & ability.trigger_bit != 0
		if ability.is_running_timed():
			if wanted and not is_locked(ability):
				chosen = ability
				break
			_finish(ability) # let go, or locked out
		elif wanted and _is_ready(ability):
			_clear_way(ability)
			_start(ability)
			chosen = ability
			break
	if chosen == null:
		chosen = _default_locomotion
		# Moving cancels a conflicting action that allows it (threshold 0, such as an emote).
		if chosen and is_locked(chosen) and _move().length_squared() > 0.0001 and _conflicts_allow(chosen):
			_clear_way(chosen)
	# Only one locomotion runs. Any other timed one still going stops.
	for ability in _locomotions:
		if ability != chosen and ability.is_running_timed():
			_finish(ability)
	if chosen == null:
		return
	# An action with pauses_locomotion is running (a Dash): no steering and no slowing this tick, so the action's own movement isn't
	# fought. A timed locomotion's time waits too: its deadlines move on by the ticks this run covers.
	for ability in _locomotion_pausers:
		if ability.is_running_timed():
			chosen.delay_run(pawn.ticks_elapsed)
			return
	chosen.tick(dt)
	if chosen.is_running_timed(): # the default locomotion (the walk) isn't: no steps, no end
		if chosen.is_stepped():
			chosen.run_steps(dt)
		if chosen.is_run_over():
			_finish(chosen) # its time is up, or its last step ended: stopped, with its cooldown


# Visits this tick's actions with work (_gather_action_work), in run order. An action with none would do nothing here: not running, not
# pressed, nothing waiting in its buffer.
func _run_actions(dt: float, pressed_bits: int) -> void:
	var used_bits := 0 # actions that started something this tick, so one press starts one ability
	# Actions with a press waiting in a buffer: every ready ability on one competes when the wait ends, not only the one holding it.
	var waiting_bits := 0
	for ability in _timed:
		if ability.is_buffered():
			waiting_bits |= ability.trigger_bit
	_started_later.clear()
	var k := 0
	while k < _work.size():
		var ability: AbilityBase = _actions[_work[k]]
		_work_at = _work[k]
		k += 1
		if ability.is_running_timed():
			# Started in this pass by an earlier ability's press (_best_ready picked it); its first tick is the next one.
			if not _started_later.is_empty() and _started_later.has(ability):
				continue
			ability.tick(dt)
			if ability.is_stepped() and ability.is_running_timed(): # its tick may have cancelled it
				ability.run_steps(dt) # may end it (end_run)
			if ability.is_run_over():
				_finish(ability)
			continue
		if ability.trigger_bit == 0 or used_bits & ability.trigger_bit != 0:
			continue
		var pressed := pressed_bits & ability.trigger_bit != 0
		if not pressed and not ability.is_buffered():
			continue
		if _is_ready(ability):
			# Jitter or an effect's boost can lift another ability on this action above this one.
			var chosen := _best_ready(ability, pressed_bits | waiting_bits)
			_clear_way(chosen) # cancels what it's strong enough to cancel
			_start(chosen)
			if chosen != ability:
				_started_later.append(chosen) # see the top of this loop
			used_bits |= ability.trigger_bit
		elif pressed and ability.settings.buffer_window_ticks > 0:
			ability.buffer_until = TickDriver.tick + TickDriver.ticks_at_rate(ability.settings.buffer_window_ticks)
	_work_at = -1
	# A press that started something doesn't also wait in another ability on the same action: only those on a used action are looked
	# at, in run order.
	if used_bits != 0: # skipped when nothing started
		_work.clear()
		_add_work_on_bits(used_bits)
		for i in _work:
			var ability := _actions[i]
			if not ability.is_running_timed():
				ability.buffer_until = 0


# Whether _run_actions has work this tick (a new press of an action answered here, an action running, or a buffered press) and, if so,
# which actions: _work, sorted, from the running actions (_running_actions, kept by the ends_at setter), those with a press waiting in
# a buffer (in _timed) and those on an action pressed now. An action started later in the same pass is added by
# action_running_changed.
func _gather_action_work(pressed_bits: int) -> bool:
	# Asked of _timed as it stands, which every_tick and locomotion may have left out of date (they can only stop actions, through
	# _clear_way): the same yes or no as the full scan this replaced, so a tick runs its actions exactly when it did.
	var has_work := pressed_bits & _action_bits != 0
	if not has_work:
		for ability in _timed:
			if ability.action_order >= 0 and (ability.ends_at >= 0 or ability.is_buffered()):
				has_work = true
				break
	if not has_work:
		return false
	_work.clear()
	if pressed_bits & _action_bits != 0:
		_add_work_on_bits(pressed_bits & _action_bits)
	for i in _running_actions:
		_add_work(i)
	for ability in _timed:
		if ability.action_order >= 0 and ability.is_buffered():
			_add_work(ability.action_order)
	return true


## An action's run started or ended (its [member AbilityBase.ends_at] setter calls it, a rollback's loads too): the running list the
## tick visits follows. One started during this tick's pass, after the action being looked at, is visited in the same pass, as a full
## scan of the actions would.
func action_running_changed(ability: AbilityBase, running: bool) -> void:
	var i := ability.action_order
	if i < 0 or i >= _actions.size() or _actions[i] != ability:
		return
	var at := _running_actions.bsearch(i)
	var listed := at < _running_actions.size() and _running_actions[at] == i
	if running and not listed:
		_running_actions.insert(at, i)
	elif not running and listed:
		_running_actions.remove_at(at)
	if running and _work_at >= 0 and i > _work_at:
		_add_work(i)


# Adds every action whose trigger_bit has one of these bits.
func _add_work_on_bits(bits: int) -> void:
	while bits != 0:
		var bit := bits & -bits # the lowest set bit
		bits &= ~bit
		for i in _actions_by_bit.get(bit, _no_indices):
			_add_work(i)


# Adds an index to _work, keeping it sorted and without repeats.
func _add_work(i: int) -> void:
	var at := _work.bsearch(i)
	if at < _work.size() and _work[at] == i:
		return
	_work.insert(at, i)


# Of the ready abilities on first's action that are pressed or waiting, the highest priority plus jitter and boosts (pawn spec 8.11);
# ties go to the earlier in the list. With no jitter and no boost that is always first. wanted_bits: actions pressed or buffered.
func _best_ready(first: AbilityBase, wanted_bits: int) -> AbilityBase:
	var best := first
	var best_score := _priority_now(first)
	for ability in _actions:
		if ability == first or ability.trigger_bit != first.trigger_bit or ability.is_running_timed():
			continue
		if wanted_bits & ability.trigger_bit == 0:
			continue
		if not _is_ready(ability):
			continue
		var score := _priority_now(ability)
		if score > best_score:
			best = ability
			best_score = score
	return best


# Priority plus effect boosts plus this tick's random offset, drawn from the tick's own random numbers so a replay draws the same.
func _priority_now(ability: AbilityBase) -> float:
	if ability.settings.priority_jitter <= 0.0:
		return float(press_priority_now(ability))
	return press_priority_now(ability) + ability.settings.priority_jitter * DeterministicRandom.signed(pawn.entity_number(), TickDriver.tick, ability.jitter_salt)


## An ability's priority now: its own plus what effects add (AbilityModifier, pawn spec 8.11), without the jitter offset.
func press_priority_now(ability: AbilityBase) -> int:
	return ability.settings.priority + _bonus(ability, AbilityModifier.Number.PRESS_PRIORITY)


## Its interrupt_priority right now, with what effects add.
func interrupt_priority_now(ability: AbilityBase) -> int:
	var own := ability.event_interrupt_priority if ability.event_interrupt_priority >= 0 else ability.settings.interrupt_priority
	return own + _bonus(ability, AbilityModifier.Number.INTERRUPT_PRIORITY)


## The interrupt priority of the first ability this event starts (the Knockback ability's, for a push); 0 with none. The hit ability
## reads a push's strength with it when the push doesn't say its own.
func event_interrupt_priority(event_tag: StringName) -> int:
	var answering: Array = _by_event.get(event_tag, [])
	return (answering[0] as AbilityBase).settings.interrupt_priority if not answering.is_empty() else 0


## Its interrupt_threshold now, with what effects add; for a stepped ability, the strictest of its running steps'.
func interrupt_threshold_now(ability: AbilityBase) -> int:
	return ability.current_interrupt_threshold() + _bonus(ability, AbilityModifier.Number.INTERRUPT_THRESHOLD)


# What the pawn's effects add to one of an ability's numbers; 0 with no StatusManager or nothing held.
func _bonus(ability: AbilityBase, number: int) -> int:
	var effects := pawn.status_manager if pawn else null
	if effects == null or not effects.has_ability_bonuses():
		return 0
	return effects.ability_bonus(ability, number)


# Ready to start: no cooldown, a charge left, its start requirements pass (a combo follow-up's window among them), every conflicting
# running ability can be cancelled by it, and its own can_start().
func _is_ready(ability: AbilityBase) -> bool:
	return TickDriver.tick >= ability.ready_at and (not ability.uses_charges() or ability.charges_left() > 0) and _tags_allow(ability) \
		and _conflicts_allow(ability) and ability.can_start()


# Its start requirements against the pawn's owned tags (no requirements: yes).
func _tags_allow(ability: AbilityBase) -> bool:
	var query := ability.settings.start_requirements
	return query == null or query.matches(pawn.owned_tags if pawn else null)


# Two abilities conflict when either one's locks_out covers the other's category.
func _conflicts(a: AbilityBase, b: AbilityBase) -> bool:
	return a.locks_out_mask & b.category_mask != 0 or b.locks_out_mask & a.category_mask != 0


# True if every running ability that conflicts with this one lets it through (_lets_through). Looks at _timed, never rebuilding it
# here because _run_actions loops over it while asking; when it's out of date, every ability is looked at, with the same answer.
func _conflicts_allow(ability: AbilityBase) -> bool:
	for other in (_abilities if _timers_dirty else _timed):
		if other != ability and other.is_running_timed() and not _lets_through(ability, other):
			return false
	return true


# The one rule, shared by starting and the interrupt table so they can't disagree: they don't conflict, or starting is strong enough
# (effects included), or running lists starting's group in cancelled_by.
func _lets_through(starting: AbilityBase, running: AbilityBase) -> bool:
	return not _conflicts(starting, running) or interrupt_threshold_now(running) <= interrupt_priority_now(starting) \
			or running.cancelled_by_mask & starting.category_mask != 0


## What happens if starting tries to start while running runs, by this pawn's numbers now (effects included). Ignores cooldowns and can_start.
## [br]Returns {"result": "alongside" | "cancels" | "blocked", "reason": text}: alongside (no lockout between them), cancels (priority at
## least the threshold, or cancelled_by), blocked (a locomotion ability stops steering instead).
func interrupt_rule(starting: AbilityBase, running: AbilityBase) -> Dictionary:
	if not _conflicts(starting, running):
		return {"result": "alongside", "reason": "no lockout between them"}
	if running.cancelled_by_mask & starting.category_mask != 0:
		return {"result": "cancels", "reason": "%s lists it in cancelled_by" % running.name}
	var priority := interrupt_priority_now(starting)
	var threshold := interrupt_threshold_now(running)
	if threshold <= priority:
		return {"result": "cancels", "reason": "priority %d >= threshold %d" % [priority, threshold]}
	return {"result": "blocked", "reason": "priority %d < threshold %d" % [priority, threshold]}


## The interrupt table (pawn spec 8.10): a row per ability that can run (timed ones and locomotion), in run order, with an
## [method interrupt_rule] answer per other ability. Instant actions such as Jump have no row.
func get_interrupt_table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for running in _abilities:
		# Timed abilities, not instant ones (their length can come from a duration, steps, phases or a push).
		if running.kind != AbilityBase.Kind.LOCOMOTION and not running.is_timed():
			continue
		var row := {"running": running.name, "priority": interrupt_priority_now(running), "threshold": interrupt_threshold_now(running), "cells": {}}
		for starting in _abilities:
			if starting != running:
				row["cells"][starting.name] = interrupt_rule(starting, running)
		rows.append(row)
	return rows


## The interrupt table as text, a line per ability with what cancels it and what it blocks.
func get_interrupt_table_text() -> String:
	var lines: PackedStringArray = []
	for row in get_interrupt_table():
		var cancels: PackedStringArray = []
		var blocked: PackedStringArray = []
		for starting_name in row["cells"]:
			var cell: Dictionary = row["cells"][starting_name]
			if cell["result"] == "cancels":
				cancels.append(starting_name)
			elif cell["result"] == "blocked":
				blocked.append(starting_name)
		lines.append("%s (priority %d, threshold %d): cancelled by %s; blocks %s" % [row["running"], row["priority"], row["threshold"],
				", ".join(cancels) if not cancels.is_empty() else "nothing", ", ".join(blocked) if not blocked.is_empty() else "nothing"])
	return "\n".join(lines)


# Cancels every running ability that conflicts with this one. Only after _conflicts_allow said yes.
func _clear_way(ability: AbilityBase) -> void:
	var cancelled := false
	for other in _abilities:
		if other != ability and other.is_running_timed() and _conflicts(ability, other):
			_finish(other)
			ability_cancelled.emit(other, ability)
			cancelled = true
	if cancelled:
		_recompute_locks()


# The categories locked out now, from every running timed action.
func _recompute_locks() -> void:
	_locked_mask = 0
	_locks_dirty = false
	for ability in _actions:
		if ability.is_running_timed():
			_locked_mask |= ability.locks_out_mask


# The abilities with a timer running, kept so a tick only looks at those (pawn spec 15.2), and the soonest deadline still ahead, when the
# list next changes by itself.
func _rebuild_timed() -> void:
	_timed.clear()
	_timers_dirty = false
	var now: int = TickDriver.tick
	_next_deadline = -1
	for ability in _abilities:
		var cooling := now < ability.ready_at
		var waiting := now < ability.buffer_until
		if ability.ends_at >= 0 or cooling or waiting:
			_timed.append(ability)
		if cooling and (_next_deadline < 0 or ability.ready_at < _next_deadline):
			_next_deadline = ability.ready_at
		if waiting and (_next_deadline < 0 or ability.buffer_until < _next_deadline):
			_next_deadline = ability.buffer_until
	_next_charge_tick = -1
	for ability in _charged:
		var due := ability.next_charge_deadline()
		if due >= 0 and (_next_charge_tick < 0 or due < _next_charge_tick):
			_next_charge_tick = due
	if _next_charge_tick >= 0 and (_next_deadline < 0 or _next_charge_tick < _next_deadline):
		_next_deadline = _next_charge_tick # readiness moves on when charges come back


func _start(ability: AbilityBase) -> void:
	if _moves_readiness(ability):
		readiness_version += 1
	ability.buffer_until = 0
	ability.spend_charge()
	ability.pawns_hit_this_run = PackedInt64Array()
	if ability.hit_run:
		ability.hit_run.clear() # its swing's log starts again with the run
	# The statuses it uses up (a combo window) go before anything of its own is applied, so the window it opens next survives.
	if not ability.settings.consumes.is_empty() and pawn.status_manager:
		for tag in ability.settings.consumes:
			pawn.status_manager.remove_granting(tag)
	var length := ability.run_length_ticks()
	if length > 0:
		ability.started_at = TickDriver.tick
		ability.ends_at = TickDriver.tick + length
	if ability.kind == AbilityBase.Kind.ACTION and ability.is_running_timed():
		_locked_mask |= ability.locks_out_mask # later abilities this tick respect it at once
	# Asked now, not after start(): an ability that cancels itself in start() (or its start effects do) was finished then already.
	var no_duration := not ability.is_running_timed()
	ability.prepare_start()
	ability.start()
	# Start effects go on its own pawn on every machine that runs it, replays too, so an over-time one (a combo boost) is predicted;
	# their effectors fire only on the authority (StatusManager). Pawn spec 16.7.
	var start_effects := ability.settings.start_effects
	if not start_effects.is_empty() and pawn.status_manager:
		pawn.status_manager.apply_effects(start_effects, pawn, ability)
	# Running effects (a parry's stance, a dash's invulnerability) hold while it runs; _finish takes them off.
	if ability.is_running_timed() and pawn.status_manager:
		var running := ability.running_effects_now()
		if not running.is_empty():
			pawn.status_manager.apply_effects(running, pawn, ability)
	ability_started.emit(ability)
	if ability.is_stepped() and ability.is_running_timed():
		ability.begin_steps() # after ability_started, so a replay lists the ability before its steps
	if ability.kind == AbilityBase.Kind.ACTION and no_duration:
		_finish(ability) # an action with no duration is done as soon as it starts


func _finish(ability: AbilityBase) -> void:
	if _moves_readiness(ability):
		readiness_version += 1
	ability.end_steps("cancelled") # steps still running when it ends early; none when they finished
	var was_running := ability.is_running_timed()
	ability.ends_at = -1
	if was_running and pawn.status_manager:
		for effect in ability.running_effects_now():
			if effect:
				pawn.status_manager.remove_effect(effect)
	if ability.settings.cooldown_ticks > 0:
		ability.ready_at = TickDriver.tick + TickDriver.ticks_at_rate(ability.settings.cooldown_ticks)
	ability.stop()
	ability_finished.emit(ability)


# --- Hits and death (pawn spec 8.16: hits and death are abilities' business) ---


## Something hit this pawn (the server's attacker calls it). During simulate or with a delay, it's booked with the tick scheduler and
## delivered after every pawn has simulated, in a fixed order (pawn spec 15.4); otherwise at once. Delivery sends
## [code]event.hit.taken[/code], which starts the hit ability ([ReceiveHitAbility]): ignored, blocked or landed. The README has the steps.
func receive_hit(hit: HitInfo, delay_ticks := 0) -> void:
	if pawn == null or not pawn.is_authority() or hit == null:
		return
	if _driver and (delay_ticks > 0 or _driver.is_in_simulate()):
		# Entity numbers are below 2^31, so attacker then target fit one order number.
		var order := (maxi(EntityNumber.of(hit.attacker), 0) << 31) | maxi(pawn.entity_number(), 0)
		_driver.scheduler.book(_driver.tick + maxi(delay_ticks, 0), _take_hit.bind(hit), TickScheduler.Point.AFTER_SIMULATE, order)
		return
	_take_hit(hit)


## Death starts and [signal died] goes out, on the authority, as if Health had reached 0: for code that kills a pawn some other way.
## hit is what did it, or null. Nothing if already dead. Health reaching 0 sends [code]event.health.depleted[/code], which does the same.
func health_ran_out(hit: HitInfo) -> void:
	if _death == null:
		return
	var data := GameplayEventData.new()
	data.optional_object = hit
	start_from_event(_death, data)


## Brings a dead pawn back with full Health, on the server, and sends [code]event.revived[/code] (charges refill). Death ends on its
## next tick.
func revive() -> void:
	if pawn == null or not pawn.is_authority() or pawn.status_manager == null:
		return
	pawn.status_manager.fill_current(StatusManager.HEALTH)
	pawn.send_event(Tags.EVENT.REVIVED)


# Gameplay events this pawn receives: a revive refills charges, and each ability whose trigger_event it is starts (pawn spec 16.7).
func _on_gameplay_event(event: GameplayEventData) -> void:
	if event.tag == Tags.EVENT.REVIVED:
		for ability in _charged:
			ability.refill_charges()
	for ability: AbilityBase in _by_event.get(event.tag, _NONE):
		start_from_event(ability, event)


# A hit's delivery: event.hit.taken, which starts the hit ability with the hit. Sent even to a dead pawn, whose hit ability blocks it.
func _take_hit(hit: HitInfo) -> void:
	if not pawn.is_authority():
		return
	var data := GameplayEventData.new()
	data.instigator = hit.attacker if is_instance_valid(hit.attacker) else null
	data.optional_object = hit
	pawn.send_event(Tags.EVENT.HIT_TAKEN, data)


# Whether starting or ending it can change what the AI may start: an ability on an action, one that locks something out, or one with
# charges. The hit ability, started on every hit, does neither, so the AI keeps its answers.
func _moves_readiness(ability: AbilityBase) -> bool:
	return ability.trigger_bit != 0 or ability.locks_out_mask != 0 or ability.uses_charges()


var _settings_batches := 0 # begin_settings_change calls not yet ended
var _settings_changed_in_batch := false


# settings_changed: from settings_changed, so every ability's settings are worked out again and its masks and effects come from them,
# not from its kind's layout.
func _collect_abilities(settings_changed := false) -> void:
	_granted_changed = true
	_abilities.clear()
	_add_default_hit_ability()
	for child in get_children():
		if child is AbilityBase and child.granted: # a revoked one, switched off, is left out of everything
			child.manager = self
			child.pawn = pawn
			# A spawn or a grant works them out once (ensure_settings). settings_changed can follow an edit in place, to a definition or
			# an own variant, that leaves child.definition the same object, which ensure_settings can't see: it works them out again.
			if settings_changed:
				child.prepare_settings()
			else:
				child.ensure_settings() # its definition worked out, or its kind's defaults (once: granting worked them out already)
			child.collect_steps() # finds its kind's layout too (AbilityBase.KindLayout): what every node of its kind shares
			_set_masks(child, settings_changed)
			child.prepare_record() # its fields in the ability section, once its steps are known
			_collect_effects(child, settings_changed) # after its steps, which can carry running effects too
			_abilities.append(child)
	# Highest priority first, then tree order.
	_abilities.sort_custom(func(a: AbilityBase, b: AbilityBase) -> bool:
		return a.settings.priority > b.settings.priority or (a.settings.priority == b.settings.priority and a.get_index() < b.get_index()))
	_death = null
	_knockback = null
	_full_movement_abilities.clear()
	_locomotion_pausers.clear()
	for ability in _abilities:
		ability.jitter_salt = hash(String(ability.name))
		if ability.settings.needs_full_movement:
			_full_movement_abilities.append(ability)
		# By category, not class, so any ability a game writes can be the pawn's death or its stagger.
		if _death == null and TagRegistry.matches(ability.category_mask, Tags.ABILITY.DEATH):
			_death = ability
		if _knockback == null and TagRegistry.matches(ability.category_mask, Tags.ABILITY.COMBAT_KNOCKBACK):
			_knockback = ability
		if ability.settings.pauses_locomotion and ability.kind != AbilityBase.Kind.LOCOMOTION:
			_locomotion_pausers.append(ability)
	_locomotions.clear()
	_actions.clear()
	_default_locomotion = null
	_every_tick_abilities.clear()
	_action_bits = 0
	for ability in _abilities:
		ability.trigger_bit = InputActions.mask_of(ability.settings.trigger_action) if ability.settings.trigger_action != &"" else 0
		if ability.kind == AbilityBase.Kind.LOCOMOTION:
			_locomotions.append(ability)
			if ability.settings.trigger_action == &"" and _default_locomotion == null:
				_default_locomotion = ability
		else:
			_actions.append(ability)
			_action_bits |= ability.trigger_bit # the input channel
	# The active list's indices: each action's place in _actions, the actions on each input bit, and those running now.
	_actions_by_bit.clear()
	_running_actions.clear()
	for ability in _locomotions:
		ability.action_order = -1
	for i in _actions.size():
		var ability := _actions[i]
		ability.action_order = i
		var bits := ability.trigger_bit
		while bits != 0:
			var bit := bits & -bits
			bits &= ~bit
			var on_bit: PackedInt32Array = _actions_by_bit.get(bit, PackedInt32Array())
			on_bit.append(i)
			_actions_by_bit[bit] = on_bit
		if ability.is_running_timed():
			_running_actions.append(i)
		if ScriptOverrides.overrides(ability.get_script(), &"every_tick"):
			_every_tick_abilities.append(ability)
	_note_start_requirements()
	_charged.clear()
	_record_readers.clear()
	for ability in _abilities:
		if ability.uses_charges():
			_charged.append(ability)
		if ability.record_reads_nodes:
			_record_readers.append(ability)
		ability.update_charges_tag()
	_timers_dirty = true
	_by_action.clear()
	_by_event.clear()
	_follows_body.clear()
	for ability in _abilities:
		if ability.settings.trigger_event != &"":
			if not _by_event.has(ability.settings.trigger_event):
				var answering: Array[AbilityBase] = []
				_by_event[ability.settings.trigger_event] = answering
			_by_event[ability.settings.trigger_event].append(ability)
		if ability.settings.trigger_action != &"":
			if not _by_action.has(ability.settings.trigger_action):
				var list: Array[AbilityBase] = []
				_by_action[ability.settings.trigger_action] = list
			_by_action[ability.settings.trigger_action].append(ability)
			if ScriptOverrides.overrides(ability.get_script(), &"can_start"):
				_follows_body[ability.settings.trigger_action] = true
	_timers_dirty = true
	_locks_dirty = true
	readiness_version += 1


## An ability's settings changed while playing ([method AbilityBase.use_definition], or a definition or own variant edited in place):
## every ability's settings, masks, priority order and lists are worked out again.
func settings_changed() -> void:
	if _settings_batches > 0:
		_settings_changed_in_batch = true
		return
	_collect_abilities(true)


## Starts a batch of settings changes (several abilities given new definitions or their own settings): until
## [method end_settings_change], [method settings_changed] only notes them, and the end gathers the abilities once, not once per
## change, which costs a pawn about a millisecond each time.
func begin_settings_change() -> void:
	_settings_batches += 1


## Ends a batch begun with [method begin_settings_change]; the last end gathers the abilities again if anything changed.
func end_settings_change() -> void:
	_settings_batches = maxi(0, _settings_batches - 1)
	if _settings_batches == 0 and _settings_changed_in_batch:
		_settings_changed_in_batch = false
		_collect_abilities(true)


# Which abilities on an action have start requirements (so owned-tag changes move readiness_version: the AI only presses actions),
# with a warning for a query that names the AI's own tags, which clients never own.
func _note_start_requirements() -> void:
	_has_start_requirements = false
	_tags_version_seen = -1
	for ability in _abilities:
		var query := ability.settings.start_requirements
		if query == null or query.is_empty():
			continue
		if ability.settings.trigger_action != &"":
			_has_start_requirements = true
		for tag in query.all_of + query.any_of + query.none_of:
			if String(tag).begins_with("ai.") or String(tag) == "ai":
				push_warning("AbilityManager: %s's start requirements name %s, an AI tag only the server owns, so a client predicts its start wrong. Use ability, effect or status tags." % [ability.name, tag])
				break


# Its tag masks from its settings, worked out once per kind (its kind's layout) when it has one. After settings_changed they're worked
# out again and the layout takes them: a kind's layout is keyed by its settings resource, which an edit in place leaves the same object.
func _set_masks(ability: AbilityBase, settings_changed := false) -> void:
	var layout := ability.kind_layout()
	if layout and layout.has_masks and not settings_changed:
		ability.category_mask = layout.category_mask
		ability.locks_out_mask = layout.locks_out_mask
		ability.cancelled_by_mask = layout.cancelled_by_mask
		return
	var settings := ability.settings
	ability.category_mask = TagRegistry.mask_of(settings.category) if settings.category != &"" else 0
	ability.category_mask |= TagRegistry.full_mask_of_list(settings.extra_categories)
	ability.locks_out_mask = TagRegistry.mask_of_list(settings.locks_out)
	ability.cancelled_by_mask = TagRegistry.mask_of_list(settings.cancelled_by)
	if layout:
		layout.category_mask = ability.category_mask
		layout.locks_out_mask = ability.locks_out_mask
		layout.cancelled_by_mask = ability.cancelled_by_mask
		layout.has_masks = true


# Registers the effects its definition can apply (its start and running effects, a parry's reply, its hit's), so an over-time one in
# the active list is recognised by id on every machine (Effect.register). Effects live in definitions (pawn spec 16.7).
func _collect_effects(ability: AbilityBase, settings_changed := false) -> void:
	# Once per kind: the registry is this machine's, and a kind's effects are its settings' and its default steps'. Again after
	# settings_changed, which may have added some (registering is idempotent).
	var layout := ability.kind_layout() if not ability.hit_swapped() else null
	if layout and layout.effects_registered and not settings_changed:
		return
	if layout:
		layout.effects_registered = true
	var hit := ability.hit_definition()
	for effect in ability.settings.start_effects + hit.target_effects + hit.attacker_effects:
		if effect:
			effect.register()
	var held: Array = ability.running_effects_now().duplicate() # its own and its steps': a copy, as its kind's default is shared
	for step in ability.steps:
		held.append_array(step.running_effects)
	for effect: Effect in held:
		if effect:
			effect.register()
		for modifier in effect.modifiers if effect else []:
			if modifier is ParryModifier:
				for reply: Effect in modifier.reply_effects:
					if reply:
						reply.register()


# Every pawn takes hits through its hit ability (pawn spec 16.7), so one without gets a ReceiveHitAbility: hits work by default.
func _add_default_hit_ability() -> void:
	for child in get_children():
		if child is ReceiveHitAbility:
			return
	var receive := ReceiveHitAbility.new()
	receive.name = "ReceiveHit"
	add_child(receive)


# Tells the pawn's TickStateComponent which ability properties roll back, before the first tick is recorded.
# --- The ability section ---


## Grants an ability from a definition ([AbilityDefinition]: its kind's script is made and handed it) or a premade scene, by source,
## and returns it. Its name is the scene root's, else the definition's file name; one already there by that name is revoked (the later
## grant wins). Server or offline, at any time: snapshots and rollback carry it (the ability section). Null if it can't be made.
func grant_ability(entry: Resource, source: StringName) -> AbilityBase:
	var ability := _make_ability(entry)
	if ability == null:
		return null
	var existing := get_node_or_null(NodePath(String(ability.name))) as AbilityBase
	if existing and existing.granted:
		_switch_off(existing)
	elif existing:
		_drop_revoked(existing) # switched off already: it goes now, so the name is free
	ability.grant_source = source
	add_child(ability)
	_collect_abilities()
	_dirty[ability] = true
	_flush_records()
	return ability


## Grants every ability of a set ([AbilitySet]) by this source.
func grant_set(abilities: AbilitySet, source: StringName) -> void:
	if abilities == null:
		return
	for entry in abilities.abilities:
		if entry:
			grant_ability(entry, source)


## Revokes every ability this source granted: each is switched off (a running one stops) and left out of the section; its node is freed
## once the rollback history has moved past it.
func revoke(source: StringName) -> void:
	var changed := false
	for child in get_children():
		var ability := child as AbilityBase
		if ability and ability.granted and ability.grant_source == source and source != &"":
			_switch_off(ability)
			changed = true
	if changed:
		_collect_abilities()
		_flush_records()


## The same as [method revoke]: the abilities a set granted go with its source.
func revoke_set(source: StringName) -> void:
	revoke(source)


## An ability's rolled-back state changed ([method AbilityBase.push_state]): its record is built again before the commit.
func ability_state_changed(ability: AbilityBase) -> void:
	_dirty[ability] = true
	if _waiting_for_flush and _flush_hooked:
		return # already waiting, and the signal was checked then: this runs for every timeline write, so it stays this cheap
	if not _waiting_for_flush:
		_waiting_for_flush = true
		_waiting_managers.append(self)
	if _driver and not _driver.after_simulate.is_connected(AbilityManager._flush_waiting):
		_driver.after_simulate.connect(AbilityManager._flush_waiting)
	_flush_hooked = _driver != null


# After simulate, every manager with a change pushes its section: hits delivered after simulate change abilities too. Each manager also
# flushes at the end of its own tick (tick_abilities), which a rollback's replay calls without this signal.
static func _flush_waiting(_dt: float, _tick: int) -> void:
	for manager in _waiting_managers:
		if is_instance_valid(manager):
			manager._waiting_for_flush = false
			manager._flush_records()
	_waiting_managers.clear()


# Builds the changed abilities' records again and, if the section changed, pushes it.
func _flush_records() -> void:
	if _dirty.is_empty() and _records_pushed and not (_cues_stale and NetworkSession.is_server() and _pushed_keys.has(StringName(CUES_KEY))):
		return
	var changed := false
	var names_changed := _granted_changed
	# Cue records only for the abilities whose cue fields changed, kept per ability: making the whole cue section again at every flush
	# doubled the section's cost (pawn.abilities.records 6 -> 12 us a pawn run at size 45), and a cue record for every changed record
	# still cost 2.6 us.
	# Only a server sends them: offline, and on a client (its own pawn), the entry stays as it is, and becoming a server makes them all
	# once (_cues_stale). Building and pushing them cost ~2.8 us a pawn run at size 45, about 1.6 of it the store's push.
	var cues_on := _pushed_keys.has(StringName(CUES_KEY)) and NetworkSession.is_server()
	if not cues_on:
		_cues_stale = true
	var cues_changed := false
	for ability: Variant in _dirty.keys():
		if is_instance_valid(ability) and ability.granted:
			var record_name := String(ability.name)
			var record: Array = ability.make_record()
			var last: Variant = _record_of.get(record_name)
			if last == null:
				names_changed = true
			elif last == record:
				continue # the same values (a setter that set them back, a node read that found no change): nothing to push
			_record_of[record_name] = record
			changed = true
			# A cooldown or a charge changes the record, not the cue: compared in place before a cue record is made.
			if cues_on and not _cues_stale and ability.cue_differs(record, last):
				var cue: Array = _make_cue(ability, record)
				if cue != _cue_of.get(record_name): # a timeline change that leaves its running entries as they were changes no cue
					_cue_of[record_name] = cue
					cues_changed = true
	_dirty.clear()
	if names_changed:
		# Records of abilities no longer granted (revoked, or freed) leave the section. Only after a grant or revoke: a flush that only
		# built records again (every tick an ability runs) keeps the names it had.
		_granted_changed = false
		cues_changed = true
		for record_name: String in _record_of.keys():
			var ability := get_node_or_null(NodePath(record_name)) as AbilityBase
			if ability == null or not ability.granted:
				_record_of.erase(record_name)
				_cue_of.erase(record_name)
				changed = true
		_sorted_names = _record_of.keys()
		_sorted_names.sort()
	if changed or not _records_pushed:
		var records: Array = []
		records.resize(_sorted_names.size())
		for i in _sorted_names.size():
			records[i] = _record_of[_sorted_names[i]]
		_records = records
		if _tick_state:
			var key: Variant = _pushed_keys.get(StringName(RECORDS_KEY))
			if key != null:
				_tick_state.push_value(key, _records)
				_records_pushed = true
	# The cue section, on a server: when a cue changed, or every cue once after a load or on becoming a server.
	if _tick_state and cues_on and (cues_changed or _cues_stale):
		var cues_key: Variant = _pushed_keys.get(StringName(CUES_KEY))
		if _cues_stale: # every cue once
			_cues_stale = false
			_cue_of.clear()
			for record: Array in _records:
				var ability := get_node_or_null(NodePath(String(record[0]))) as AbilityBase
				_cue_of[String(record[0])] = _make_cue(ability, record) if ability else [record[0], record[1], record[2], -1, -1, PackedInt32Array()]
		var cues: Array = []
		cues.resize(_sorted_names.size())
		for i in _sorted_names.size():
			cues[i] = _cue_of.get(_sorted_names[i], [])
		_cues = _sorted_as_sent(cues)
		_tick_state.push_value(cues_key, _cues)


# The cue section made whole from the ability section now.
func _cues_of_section() -> Array:
	var cues: Array = []
	for record: Array in _records:
		var ability := get_node_or_null(NodePath(String(record[0]))) as AbilityBase
		cues.append(_make_cue(ability, record) if ability else [record[0], record[1], record[2], -1, -1, PackedInt32Array()])
	return _sorted_as_sent(cues)


# A cue section sorted by its records' names as sent (an indexed record's control character first), as a client rebuilding it from a
# patch sorts it (NetDeltas.apply_record_patch, Godot's own sort): a patch names records by their index in the baseline, so both
# sides must hold the same order.
static func _sorted_as_sent(cues: Array) -> Array:
	var by_name := {}
	for cue: Array in cues:
		if not cue.is_empty():
			by_name[cue[0]] = cue
	var names: Array = by_name.keys()
	names.sort()
	return names.map(func(cue_name: Variant) -> Array: return by_name[cue_name])


# An ability's cue record as sent. One the pawn started with (its body scene's and its definition's, [member _starting]), under the
# same origin and source, goes by its index in that list instead: its name is the one character [code]char(1 + index)[/code] (a
# control character, which no ability's name starts with; one name each, as section patches match records by name), its origin the
# low 15 bits of its real name's hash as a check, its source empty: about 6 bytes before its fields, against ~20 (bandwidth C11).
# Both machines build a pawn from the same type and definition, so they start with the same list. Any other keeps its name, origin
# and source.
func _make_cue(ability: AbilityBase, record: Array) -> Array:
	var cue := ability.make_cue_record(record)
	var start: Variant = _starting_index.get(String(cue[0]))
	if start == null or int(_starting[start][1]) != int(cue[1]) or StringName(_starting[start][2]) != StringName(cue[2]):
		return cue
	cue[1] = String(cue[0]).hash() & INDEXED_CUE_CHECK
	cue[0] = String.chr(1 + int(start))
	cue[2] = &""
	return cue


# A received cue section with its indexed records ([method _make_cue]) written out again: name, origin and source as the pawn started
# with them. A record whose index or name check doesn't fit this machine's list is left out and counted
# (NetworkSession.stats.cue_records_refused): never read as another ability.
func _written_out(section: Array) -> Array:
	var out: Array = []
	for cue: Variant in section:
		var index := indexed_cue_index(cue)
		if index < 0:
			out.append(cue)
			continue
		if index >= _starting.size() or (String(_starting[index][0]).hash() & INDEXED_CUE_CHECK) != int(cue[1]):
			NetworkSession.stats["cue_records_refused"] = int(NetworkSession.stats.get("cue_records_refused", 0)) + 1
			if not _refused_warned:
				_refused_warned = true
				push_warning("AbilityManager: a cue record names an ability this pawn didn't start with at that index; left out.")
			continue
		var whole: Array = (cue as Array).duplicate()
		whole[0] = String(_starting[index][0])
		whole[1] = int(_starting[index][1])
		whole[2] = StringName(_starting[index][2])
		out.append(whole)
	return out


## A cue record's index in the abilities its pawn started with, if it goes by one ([method _make_cue]: a name of one control
## character), or -1.
static func indexed_cue_index(cue: Variant) -> int:
	if not (cue is Array and (cue as Array).size() >= 3 and typeof(cue[0]) == TYPE_STRING and (cue[0] as String).length() == 1):
		return -1
	var code := (cue[0] as String).unicode_at(0)
	return code - 1 if code >= 1 and code <= INDEXED_CUE_MAX + 1 else -1


# The abilities it starts with, by name: [name, origin uid, source] each, and their index by name ([method _make_cue]).
func _note_starting_abilities() -> void:
	_starting.clear()
	_starting_index.clear()
	var names: Array[String] = []
	var of := {}
	for child in get_children():
		var ability := child as AbilityBase
		if ability and ability.granted:
			names.append(String(ability.name))
			of[String(ability.name)] = [String(ability.name), ability.origin_uid, ability.grant_source]
	names.sort()
	for ability_name in names.slice(0, INDEXED_CUE_MAX + 1):
		_starting_index[ability_name] = _starting.size()
		_starting.append(of[ability_name])


# A loaded section (a rollback, a snapshot, a replay seek): the abilities are made to match it. A granted ability not here yet is built
# from its origin; one not in it is switched off; each listed one takes its record's values.
func _load_records(section: Array) -> void:
	_match_section(section)
	var drawn := _tick_state != null and _tick_state.rollback_mode == TickStateComponent.RollbackMode.FOLLOW_SERVER
	for record: Variant in section:
		if record is Array and (record as Array).size() >= 3:
			var ability := get_node_or_null(NodePath(String(record[0]))) as AbilityBase
			if ability and ability.granted:
				var started_before := ability.started_at
				ability.apply_record(record)
				_record_of[String(record[0])] = StateEncoding.copy_value(record)
				if drawn: # a pawn it only draws, given the full section (ability cues for followers off)
					_note_drawn_start(ability, started_before)
	_records = StateEncoding.copy_value(section)
	_cues_stale = true # the kept cue records may be from another tick now	_dirty.clear()
	_granted_changed = true # the loaded names may differ from those the last flush sorted


# A loaded cue section (ability_cues): on a pawn this machine only draws, the abilities are made to match it as for the ability section,
# then each listed one takes its cue fields. Elsewhere (the server, a predicted or owned pawn, a rollback there) the ability section
# is loaded too and is the source, so this does nothing: the cues are only made from it.
func _load_cues(section: Array) -> void:
	if _tick_state == null or _tick_state.rollback_mode != TickStateComponent.RollbackMode.FOLLOW_SERVER:
		return
	# An empty section is a pawn with no abilities (a server revoked them all): they go off here too. A server never sends one it hasn't
	# made: the entry's first value is made whole from the section (the getter), and becoming a server makes every cue again.
	var whole := _written_out(section)
	_match_section(whole)
	for cue: Variant in whole:
		if cue is Array and (cue as Array).size() >= 6:
			var ability := get_node_or_null(NodePath(String(cue[0]))) as AbilityBase
			if ability and ability.granted:
				var started_before := ability.started_at
				ability.apply_cue_record(cue)
				_note_drawn_start(ability, started_before)
	_cues = StateEncoding.copy_value(section)
	_dirty.clear()
	_granted_changed = true


# On a pawn this machine only draws: an ability whose started_at moved on started (ability_started_drawn), for its sound. Nothing
# simulates it here, so nothing else sent ability_started; one already running when the pawn was first drawn counts too, as it's seen.
func _note_drawn_start(ability: AbilityBase, started_before: int) -> void:
	if ability.started_at >= 0 and ability.started_at > started_before:
		ability_started_drawn.emit(ability)


# Makes the granted abilities match a loaded section's names (the ability section's or the cue section's: both start with name, origin
# uid and source): one not here yet is built from its origin, one not in it is switched off.
func _match_section(section: Array) -> void:
	var listed := {}
	var gathered := false
	for record: Variant in section:
		if not (record is Array) or (record as Array).size() < 3:
			continue
		var record_name := String(record[0])
		listed[record_name] = true
		var ability := get_node_or_null(NodePath(record_name)) as AbilityBase
		if ability == null and int(record[1]) != 0:
			ability = _make_ability(_origin(int(record[1])))
			if ability:
				ability.name = record_name
				add_child(ability)
				gathered = true
		if ability == null:
			continue
		if not ability.granted:
			ability.granted = true
			gathered = true
		ability.grant_source = StringName(record[2])
	for child in get_children():
		var ability := child as AbilityBase
		if ability and ability.granted and not listed.has(String(ability.name)):
			_switch_off(ability, true)
			gathered = true
	if gathered:
		_collect_abilities()


# An ability from a definition or a premade scene, not yet in the tree: named, with its origin noted.
func _make_ability(entry: Resource) -> AbilityBase:
	var ability: AbilityBase = null
	if entry is PackedScene:
		ability = (entry as PackedScene).instantiate() as AbilityBase
	elif entry is AbilityDefinition:
		var script: Script = (entry as AbilityDefinition).ability_script()
		ability = script.new() as AbilityBase if script else null
		if ability:
			ability.use_definition(entry)
			ability.name = (entry as AbilityDefinition).ability_name()
	if ability == null:
		push_warning("AbilityManager: %s isn't an ability's scene or definition, so nothing was granted." % [entry])
		return null
	ability.origin_uid = ResourceLoader.get_resource_uid(entry.resource_path) if entry.resource_path != "" else 0
	if ability.origin_uid == 0:
		push_warning("AbilityManager: %s has no file, so other machines can't build it; give it one." % ability.name)
	return ability


# The definition or scene a resource UID names, for building a granted ability on another machine or after a rollback.
static func _origin(uid: int) -> Resource:
	if uid == 0 or not ResourceUID.has_id(uid):
		return null
	return load(ResourceUID.get_id_path(uid))


# Switched off: stops if it's running, leaves every list, keeps its node until the history has moved past it, then it's freed. From a
# load (loading, on): a run is dropped without finishing, so nothing hears of an end that the loaded state never had (no signals,
# no step exits, no cooldown); the load sets the rest.
func _switch_off(ability: AbilityBase, loading := false) -> void:
	if ability.is_running_timed():
		if loading:
			ability.step_runner.drop_run()
			ability.ends_at = -1
		else:
			_finish(ability)
	ability.granted = false
	ability.clear_charges_tag() # its ammo tag goes with it; a regrant puts it back as abilities are collected
	var driver := _driver
	var tick: int = driver.tick if driver else 0
	ability.revoked_at = tick
	if driver and driver.scheduler:
		# Only for this revoke: one undone by a rollback and done again later books its own drop, so this one mustn't free it early.
		driver.scheduler.book(tick + REVOKED_KEPT_TICKS, func() -> void:
			if is_instance_valid(ability) and not ability.granted and ability.revoked_at == tick:
				_drop_revoked(ability))


func _drop_revoked(ability: AbilityBase) -> void:
	if ability.get_parent() == self:
		remove_child(ability)
	ability.queue_free()


func _register_rollback_state() -> void:
	if pawn == null:
		return
	var tick_state: TickStateComponent = null
	for child in pawn.get_children():
		if child is TickStateComponent:
			tick_state = child
			break
	if tick_state == null:
		return
	var entries: Array[String] = []
	var manager_path := String(pawn.get_path_to(self))
	# Every ability's state in one pushed entry, the ability section, so abilities can be granted and revoked in play.
	_pushed_keys[StringName(RECORDS_KEY)] = "%s:%s" % [manager_path, RECORDS_KEY]
	# Bandwidth R2: with ability cues for followers, the section goes to clients that simulate the pawn, and a cue section (unsaved:
	# it's made from the section) to those that only draw it. Every machine must agree (the handshake compares the entries).
	if NetworkSession.ability_cues_for_followers:
		entries.append("%s:%s pushed owner_only" % [manager_path, RECORDS_KEY])
		_pushed_keys[StringName(CUES_KEY)] = "%s:%s" % [manager_path, CUES_KEY]
		entries.append("%s:%s pushed unsaved followers_only" % [manager_path, CUES_KEY])
	else:
		entries.append("%s:%s pushed" % [manager_path, RECORDS_KEY])
	_tick_state = tick_state
	for ability in _abilities:
		_dirty[ability] = true
	tick_state.add_state_properties(entries)
	_flush_records()


# The pawn's input, from its ControllerManager (nothing pressed without one).
func _held() -> int:
	return pawn.controller_manager.held_actions if pawn.controller_manager else 0


func _previous_held() -> int:
	return pawn.controller_manager.previous_held_actions if pawn.controller_manager else 0


func _move() -> Vector3:
	return pawn.controller_manager.move_input if pawn.controller_manager else Vector3.ZERO
