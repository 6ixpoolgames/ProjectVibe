# Written by Claude (claude-opus-5-5), 2026-11-17. History: ai/CHANGELOG.md.
## One pawn's AI inputs: the named numbers its behaviours' and states' conditions read.
##
## Every name has a slot, the same for every pawn, so a crowd's inputs line up as one table the C++ decider reads. The built-in inputs
## (the constants below) are worked out the first time a condition reads them in a decision; any other name is a game's own, kept
## until written again ([method set_input]). Names starting [code]ticks_[/code] are times in ticks, written for 60 a second.
## [br]
## [b]Selectors[/b] read the AI's fact tables: [code][<source>:]<what>/<column>[/code]. [code]<what>[/code] is
## [code]target[/code] (the current target's row), [code]max[/code] or [code]min[/code] (over every row), [code]count[/code] (rows
## where the column is above 0, true, or ever written), [code]nearest[/code] (the row whose last known position is nearest) or
## [code]self[/code] (the blackboard, [member AIManager.blackboard]). The source is the AI's own memory unless a shared table is named
## ([code]squad:target/threat[/code], [method AIFactTables.register_shared]). [code]distance[/code] is worked out: flat metres to the
## row's [code]last_known[/code]. A number column reads faded; a ticks column reads as ticks since it was written, counted at 60 a
## second like every AI timing ([constant FAR] if never); a flag as 1 or 0; an entity column as its entity number. Nothing to read
## (no target, no rows, no such column) gives [constant FAR] for distances and ticks, else 0. [code]self/action_ready/<action>[/code]
## is the same as [code]action_ready/<action>[/code]. The C++ decider reads selectors itself, from the same C++ fact tables
## (memory and blackboard), step for step as [code]_selector_value[/code] here, its twin: a change goes in both
## (native/src/ai_decider.cpp, selector_value). It asks GDScript only for a selector naming a shared table, or when a table is the
## GDScript twin. Design: scaling spec 6.2; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Selectors".
## [codeblock]
## pawn.ai.inputs.set_input(&"morale", 0.4)
## pawn.ai.inputs.value_of(AIInputs.TARGET_DISTANCE)
## [/codeblock]
class_name AIInputs
extends RefCounted

## Flat distance to where the AI last knew its target to be; [constant FAR] with no target. A selector.
const TARGET_DISTANCE := &"target/distance"
## Ticks since the AI last saw its target, at 60 a second; [constant FAR] with no target. Chase runs while it's low, GoToLastKnown once
## it isn't. A selector.
const TICKS_SINCE_TARGET_SEEN := &"target/last_seen"
## How much of an enemy this pawn found the current target to be by what it sensed, 0 to 1: suspicious from 0.3, hostile at 1
## ([method AIMemory.hostility_at]). Its faction's general disposition is [constant TARGET_DISPOSITION]. A selector.
const TARGET_HOSTILITY := &"target/hostility"
## How the target's faction regards this pawn's in general (memory's disposition column).
const TARGET_DISPOSITION := &"target/disposition"
## The current target's certainty, 0 to 1; 1 is certain. A selector.
const TARGET_CERTAINTY := &"target/certainty"
## The highest awareness of anything in memory. A selector.
const MAX_AWARENESS := &"max/awareness"
## The highest certainty of anything in memory; 1 when something is certain. A selector.
const MAX_CERTAINTY := &"max/certainty"
## 1 if the memory entry it's most aware of is certain, else 0. An older input the C++ decider reads; selectors say it as
## [constant MAX_CERTAINTY].
const MOST_AWARE_CERTAIN := &"most_aware_certain"
## 1 if there's a most aware entry and it isn't certain yet, else 0. An older input the C++ decider reads.
const MOST_AWARE_UNCERTAIN := &"most_aware_uncertain"
## Ticks since an attacker it doesn't remember hit it; [constant FAR] if none did, or the attacker is remembered. An older input the
## C++ decider reads: with the damage sense every attacker is remembered, so selectors say it as [code]min/attacked_me_at[/code].
const TICKS_SINCE_UNKNOWN_HIT := &"ticks_since_unknown_hit"
## Ticks since the current target last hit this pawn, at 60 a second (the damage sense's label); [constant FAR] if it never did. A
## selector.
const TARGET_ATTACKED_ME := &"target/attacked_me_at"
## 1 while a swing it was warned of hasn't hit yet.
const INCOMING_ATTACK := &"incoming_attack"
## The tick that swing started.
const INCOMING_ATTACK_TICK := &"incoming_attack_tick"
## The swinging pawn's number.
const INCOMING_ATTACKER := &"incoming_attacker"
## [code]group_distance/<group>[/code]: flat distance to the group's nearest node; [constant FAR] if it has none.
const GROUP_DISTANCE := "group_distance/"
## [code]group_found/<group>[/code]: 1 while the group has a node. Pair it with a "further than" check on the distance.
const GROUP_FOUND := "group_found/"
## [code]action_ready/<action>[/code]: 1 while pressing the action could start an ability.
const ACTION_READY := "action_ready/"
## Names starting with this are times in ticks.
const TICKS_PREFIX := "ticks_"

## The value when there's nothing to measure: larger than any real distance or time, and not INF, so records stay valid JSON.
const FAR := 1.0e12

## How a slot's value is found: KEPT is written by whoever knows it; the rest are worked out at each decision. The C++ decider
## mirrors these numbers (native/src/ai_decider.cpp, InputKind), so new kinds go at the end. It works the older memory kinds out from
## the C++ memory store, which memory no longer uses (they read 0 or FAR there), and asks GDScript for SELECTOR.
enum Kind { KEPT, TARGET_DISTANCE, MOST_AWARE_CERTAIN, MOST_AWARE_UNCERTAIN, TICKS_SINCE_UNKNOWN_HIT, INCOMING_ATTACK,
	INCOMING_ATTACK_TICK, INCOMING_ATTACKER, GROUP_DISTANCE, GROUP_FOUND, ACTION_READY, TICKS_SINCE_TARGET_SEEN, SELECTOR }

## What a selector reads ([code]<what>[/code] in its name), in the order of [constant SELECTOR_WORDS].
enum Selects { TARGET, MAX, MIN, COUNT, NEAREST, SELF }
## The words for [enum Selects].
const SELECTOR_WORDS: Array[String] = ["target", "max", "min", "count", "nearest", "self"]
## The worked-out selector column: flat distance to the row's last known position.
const DISTANCE := &"distance"

# The registry, shared by every pawn: name -> slot, and each slot's kind, parameter and whether it's ticks.
static var _slot_by_name := {}
static var _names: Array[StringName] = []
static var _kinds := PackedInt32Array()
static var _parameters: Array[StringName] = []
static var _in_ticks := PackedByteArray()
static var _ready_slot_of := {} # action -> its action_ready slot
static var _group_nodes := {} # group -> [tick, nodes, tree], shared by every pawn for one tick
static var _sources: Array[StringName] = [] # per slot, a selector's shared table, &"" for the AI's own
static var _selects := PackedInt32Array() # per slot, a selector's Selects (-1 for other kinds)
static var _columns: Array[StringName] = [] # per slot, a selector's column

## How often a group's nearest node is looked for again, in ticks at 60 a second.
const GROUP_LOOK_AGAIN_TICKS := 120

## The values by slot; 0 where nothing was written or worked out.
var values := PackedFloat64Array()
## Goes up by one whenever a kept input (a game's own) is written, so the C++ decider copies them again ([AIDeciderBridge]).
var kept_version := 0
## Goes up by one each time [method action_ready] asks the AbilityManager again, so the C++ decider's readiness column
## ([method AIDeciderBridge.write_readiness]) is looked at again only then, or when the readiness_version moves.
var ready_answers := 0

var _context: AIManager = null
var _decision := 0 # counts decisions; a worked-out value is fresh while its stamp matches
var _tick := 0 # the tick of the decision under way
var _stamps := PackedInt32Array() # per slot, the decision it was last worked out for
var _kept_for_tick := -1 # keep_for_decision's tick: the next begin_decision on it keeps the values; -1: none
var _kept_tags_version := -1 # the owned tags' version then
var _group_point := {} # group -> the nearest node found
var _group_looked_tick := {} # group -> the tick it was last looked for
var _ready_version := {} # action -> the AbilityManager's readiness_version when last asked
var _slot_table := PackedInt64Array() # per selector slot, the table (instance id) its column was found in; 0: not yet
var _slot_column := PackedInt32Array() # per selector slot, its column in that table
var _slot_nothing := PackedFloat64Array() # per selector slot, the value when there's nothing to read (FAR or 0)


func _init(context: AIManager = null) -> void:
	_context = context


# --- The registry ---


## The slot for an input name, given out on first use.
static func slot_of(input_name: StringName) -> int:
	var known: Variant = _slot_by_name.get(input_name)
	if known != null:
		return known
	var slot := _names.size()
	var kind := Kind.KEPT
	var parameter: StringName = &""
	var text := String(input_name)
	var selector: Array = []
	match input_name:
		&"target_distance": kind = Kind.TARGET_DISTANCE # the older names, which the C++ decider reads
		&"ticks_since_target_seen": kind = Kind.TICKS_SINCE_TARGET_SEEN
		MOST_AWARE_CERTAIN: kind = Kind.MOST_AWARE_CERTAIN
		MOST_AWARE_UNCERTAIN: kind = Kind.MOST_AWARE_UNCERTAIN
		TICKS_SINCE_UNKNOWN_HIT: kind = Kind.TICKS_SINCE_UNKNOWN_HIT
		INCOMING_ATTACK: kind = Kind.INCOMING_ATTACK
		INCOMING_ATTACK_TICK: kind = Kind.INCOMING_ATTACK_TICK
		INCOMING_ATTACKER: kind = Kind.INCOMING_ATTACKER
		_:
			if text.begins_with("self/" + ACTION_READY):
				kind = Kind.ACTION_READY
				parameter = StringName(text.trim_prefix("self/" + ACTION_READY))
			elif text.begins_with(GROUP_DISTANCE):
				kind = Kind.GROUP_DISTANCE
				parameter = StringName(text.trim_prefix(GROUP_DISTANCE))
			elif text.begins_with(GROUP_FOUND):
				kind = Kind.GROUP_FOUND
				parameter = StringName(text.trim_prefix(GROUP_FOUND))
			elif text.begins_with(ACTION_READY):
				kind = Kind.ACTION_READY
				parameter = StringName(text.trim_prefix(ACTION_READY))
			else:
				selector = _parse_selector(text)
				if not selector.is_empty():
					kind = Kind.SELECTOR
	_slot_by_name[input_name] = slot
	_sources.append(selector[0] if not selector.is_empty() else &"")
	_selects.append(selector[1] if not selector.is_empty() else -1)
	_columns.append(selector[2] if not selector.is_empty() else &"")
	_names.append(input_name)
	_kinds.append(kind)
	_parameters.append(parameter)
	_in_ticks.append(1 if text.begins_with(TICKS_PREFIX) else 0)
	return slot


## How many names have slots.
static func input_count() -> int:
	return _names.size()


## The name in a slot.
static func name_of(slot: int) -> StringName:
	return _names[slot] if slot >= 0 and slot < _names.size() else &""


## True for a built-in input, worked out at each decision.
static func is_worked_out(slot: int) -> bool:
	return slot >= 0 and slot < _kinds.size() and _kinds[slot] != Kind.KEPT


## A slot's [enum Kind].
static func kind_of(slot: int) -> int:
	return _kinds[slot] if slot >= 0 and slot < _kinds.size() else Kind.KEPT


## The name after a slot's prefix (the group or action); &"" for others.
static func parameter_of(slot: int) -> StringName:
	return _parameters[slot] if slot >= 0 and slot < _parameters.size() else &""


## Every slot's [enum Kind], for the C++ decider.
static func kinds() -> PackedInt32Array:
	return _kinds.duplicate()


## Every slot's selector, for the C++ decider: what it reads ([enum Selects], -1 for a slot that isn't a selector), its column's
## name, and 1 where it names a shared table. [code][selects, columns, shared_source][/code].
static func selector_slots() -> Array:
	var shared_source := PackedByteArray()
	for source in _sources:
		shared_source.append(1 if source != &"" else 0)
	return [_selects.duplicate(), _columns.duplicate(), shared_source]


## True if the slot's input is a time in ticks.
static func is_ticks(slot: int) -> bool:
	return slot >= 0 and slot < _in_ticks.size() and _in_ticks[slot] == 1




## The conditions for "something half-noticed", shared by Look Toward and Investigate: something is in memory and nothing is certain.
## An unseen attacker counts, as the damage sense makes it an entry the AI is aware of but unsure about.
static func half_noticed_conditions() -> Array[AICondition]:
	var list: Array[AICondition] = [
		AICompareCondition.make(MAX_AWARENESS, AICompareCondition.Comparison.MORE_THAN, 0.0),
		AICompareCondition.make(MAX_CERTAINTY, AICompareCondition.Comparison.LESS_THAN, 1.0),
	]
	return list


# --- One pawn's values ---


## Writes a game's own input; it stays until written again.
func set_input(input_name: StringName, amount: float) -> void:
	set_slot(slot_of(input_name), amount)


## Writes a value by slot. Writing a kept input raises [member kept_version].
func set_slot(slot: int, amount: float) -> void:
	if values.size() <= slot:
		_grow(slot + 1)
	values[slot] = amount
	if _kinds[slot] == Kind.KEPT:
		kept_version += 1
		if _context:
			_context.mark_facts_dirty()


## The value in a slot, working out a built-in one if it hasn't been yet this decision.
func value(slot: int) -> float:
	if slot < 0:
		return 0.0
	if slot >= values.size():
		if slot >= _kinds.size() or _kinds[slot] == Kind.KEPT:
			return 0.0
		_grow(input_count())
	if _kinds[slot] != Kind.KEPT and _stamps[slot] != _decision:
		_work_out(slot)
	return values[slot]


## The value of an input by name.
func value_of(input_name: StringName) -> float:
	return value(slot_of(input_name))


## Starts a decision: built-in inputs are worked out again when next read. After [method keep_for_decision] on this tick, with the
## pawn's owned tags unchanged since, the values already worked out are kept instead.
func begin_decision(tick: int) -> void:
	var keep := _kept_for_tick == tick and _owned_tags_version() == _kept_tags_version
	_kept_for_tick = -1
	if keep:
		return
	_decision += 1
	_tick = tick


## The state update calls this when it changed nothing: the decision that follows on this tick reads the same memory, target and
## blackboard, so it keeps the inputs the states worked out (the target's certainty and last sighting, asked by both) rather than
## working them out twice. A change of the owned tags in between (a modifier's granted tag) still starts afresh, since whether an
## action is ready reads them.
func keep_for_decision(tick: int) -> void:
	_kept_for_tick = tick
	_kept_tags_version = _owned_tags_version()


func _owned_tags_version() -> int:
	var pawn := _context.pawn if _context else null
	return pawn.owned_tags.version if pawn and pawn.owned_tags else 0


## Works out every listed slot now, for something that needs them all (a decision record, shadow mode).
func fill(slots: PackedInt32Array) -> void:
	for slot in slots:
		value(slot)


func _work_out(slot: int) -> void:
	_stamps[slot] = _decision
	var context := _context
	if context == null or context.pawn == null:
		return
	var tick := _tick
	match _kinds[slot]:
		Kind.TARGET_DISTANCE:
			var index := context.current_target_index()
			values[slot] = _flat_distance(context.memory.last_known_position_at(index)) if index >= 0 else FAR
		Kind.MOST_AWARE_CERTAIN:
			var index := context.most_aware_index()
			values[slot] = 1.0 if index >= 0 and context.memory.is_certain_at(index) else 0.0
		Kind.MOST_AWARE_UNCERTAIN:
			var index := context.most_aware_index()
			values[slot] = 1.0 if index >= 0 and not context.memory.is_certain_at(index) else 0.0
		Kind.TICKS_SINCE_UNKNOWN_HIT:
			var unknown := context.last_hit_tick >= 0 and not context.last_attacker_is_known()
			values[slot] = float(tick - context.last_hit_tick) if unknown else FAR
		Kind.INCOMING_ATTACK:
			values[slot] = 1.0 if context.has_incoming_attack() else 0.0
		Kind.INCOMING_ATTACK_TICK:
			values[slot] = float(context.incoming_start_tick)
		Kind.INCOMING_ATTACKER:
			values[slot] = float(EntityNumber.of(context.incoming_attacker)) if is_instance_valid(context.incoming_attacker) else -1.0
		Kind.GROUP_DISTANCE:
			var point := nearest_in_group(_parameters[slot], tick)
			values[slot] = _flat_distance(point.global_position) if point else FAR
		Kind.GROUP_FOUND:
			values[slot] = 1.0 if nearest_in_group(_parameters[slot], tick) else 0.0
		Kind.ACTION_READY:
			values[slot] = 1.0 if action_ready(_parameters[slot]) else 0.0
		Kind.TICKS_SINCE_TARGET_SEEN:
			var index := context.current_target_index()
			values[slot] = float(context.memory.ticks_since_seen_at(index, tick)) if index >= 0 else FAR
		Kind.SELECTOR:
			values[slot] = _selector_value(slot, tick)


# --- Selectors ---


# [source, Selects, column] for a selector's name, or [] if it isn't one.
static func _parse_selector(text: String) -> Array:
	var source := ""
	var rest := text
	var colon := text.find(":")
	if colon > 0:
		source = text.substr(0, colon)
		rest = text.substr(colon + 1)
	var slash := rest.find("/")
	if slash <= 0:
		return []
	var selects := SELECTOR_WORDS.find(rest.substr(0, slash))
	var column := rest.substr(slash + 1)
	if selects < 0 or column == "":
		return []
	return [StringName(source), selects, StringName(column)]


func _selector_value(slot: int, tick: int) -> float:
	var selects := _selects[slot]
	var source := _sources[slot]
	var table := _table_for(selects, source)
	var distance := _columns[slot] == DISTANCE
	if table == null:
		return FAR if distance else 0.0
	# The column and the "nothing to read" value, found once per table: a table's columns are only ever added, so an index found stays
	# right. One not there yet isn't kept, as a later write can add it. These were most of a selector's cost (two calls into the C++
	# table, one of them making a column resource to read its type), asked tens of times a tick.
	var table_id := table.get_instance_id()
	var column: int
	var nothing: float
	if _slot_table[slot] == table_id:
		column = _slot_column[slot]
		nothing = _slot_nothing[slot]
	else:
		column = table.column_index(AIMemory.LAST_KNOWN if distance else _columns[slot])
		if column < 0:
			return FAR if distance else 0.0
		nothing = FAR if distance or table.get_column(column).type == AIFactColumn.Type.TICKS else 0.0
		_slot_table[slot] = table_id
		_slot_column[slot] = column
		_slot_nothing[slot] = nothing
	if selects == Selects.COUNT:
		return float(_count_rows(table, column, distance, tick))
	var row: int
	if selects == Selects.TARGET and source == &"":
		row = _context.current_target_index() # the target's row in the AI's own memory, found once a tick and shared by every input
	else:
		row = _pick_row(selects, table, column, distance, tick)
	return _read(table, row, column, distance, tick) if row >= 0 else nothing


# The rows a count/ selector counts: for a distance, every one known (any distance, 0 included); for a ticks column, every one with a
# tick written (one written this very tick reads 0 ticks since); otherwise every one above 0.
func _count_rows(table: Object, column: int, distance: bool, tick: int) -> int:
	var ticks: bool = not distance and table.get_column(column).type == AIFactColumn.Type.TICKS
	var count := 0
	for row in table.row_count():
		if ticks:
			if table.ticks_at(row, column) >= 0:
				count += 1
			continue
		var read := _read(table, row, column, distance, tick)
		if (read < FAR) if distance else (read > 0.0):
			count += 1
	return count


## A selector's value in its column's own type, for a step's setting ([member Step.selected_values]): a position as a Vector3
## ([code]target/last_known[/code]), a number as a float, a ticks column as ticks since at 60 a second, a flag as a bool, an entity
## column as the entity's node when memory knows it (else its entity number). null when there's nothing to read (no target, no such
## column). tick: when; -1 for the AI's current tick.
func selector_value(selector_name: StringName, tick := -1) -> Variant:
	var parsed := _parse_selector(String(selector_name))
	if parsed.is_empty() or _context == null:
		return null
	if tick < 0:
		tick = _context.current_tick
	var selects: int = parsed[1]
	var column_name: StringName = parsed[2]
	var table := _table_for(selects, parsed[0])
	var distance := column_name == DISTANCE
	var column: int = table.column_index(AIMemory.LAST_KNOWN if distance else column_name) if table else -1
	if column < 0:
		return null
	if selects == Selects.COUNT:
		return float(_count_rows(table, column, distance, tick))
	var row := _pick_row(selects, table, column, distance, tick)
	if row < 0:
		return null
	if distance:
		return _read(table, row, column, true, tick)
	var settings: AIFactColumn = table.get_column(column)
	match settings.type:
		AIFactColumn.Type.TICKS, AIFactColumn.Type.NUMBER:
			return table.read_as_number(row, column, tick)
		AIFactColumn.Type.ENTITY:
			var number: int = table.entity_value_at(row, column)
			var memory := _context.memory
			var known: int = memory.table.row_of(number) if memory and number >= 0 else -1
			return memory.table.node_at(known) if known >= 0 else number
	return table.value_at(row, column, tick)


# The table a selector reads: the blackboard for self, else the AI's memory or a shared table by name.
func _table_for(selects: int, source: StringName) -> Object:
	if selects == Selects.SELF:
		return _context.blackboard
	if source == &"":
		return _context.memory.table if _context.memory else null
	return AIFactTables.shared(source)


# The row a selector reads (all but count): the blackboard's, the current target's, the nearest, or the one with the largest or the
# smallest value (ties to the lower entity number); -1 for none.
func _pick_row(selects: int, table: Object, column: int, distance: bool, tick: int) -> int:
	match selects:
		Selects.SELF:
			return AIManager.BLACKBOARD_ROW if table.row_count() > 0 else -1
		Selects.TARGET:
			return table.row_of(EntityNumber.of(_context.current_target)) if _context.has_target() else -1
		Selects.NEAREST:
			var where: int = table.column_index(AIMemory.LAST_KNOWN)
			var best := -1
			var best_distance := INF
			for row in table.row_count():
				var away := _flat_distance(table.position_at(row, where)) if where >= 0 else INF
				if away < best_distance or (away == best_distance and best >= 0 and table.entity_at(row) < table.entity_at(best)):
					best = row
					best_distance = away
			return best
	# MAX or MIN
	var best := -1
	var best_value := 0.0
	for row in table.row_count():
		var read := _read(table, row, column, distance, tick)
		var better: bool = best < 0 or (read > best_value if selects == Selects.MAX else read < best_value) \
				or (read == best_value and table.entity_at(row) < table.entity_at(best))
		if better:
			best = row
			best_value = read
	return best


# One row's value of a column, as a number (AIFactTable.read_as_number), or a distance.
func _read(table: Object, row: int, column: int, distance: bool, tick: int) -> float:
	return _flat_distance(table.position_at(row, column)) if distance else table.read_as_number(row, column, tick)


func _grow(count: int) -> void:
	if values.size() < count:
		values.resize(count)
		_stamps.resize(count)
		_slot_table.resize(count)
		_slot_column.resize(count)
		_slot_nothing.resize(count)


## The group's nearest node (null if none), kept for 2 seconds while it exists. Go To Point walks to it.
func nearest_in_group(group: StringName, tick: int) -> Node3D:
	# A freed node can't go in a typed variable, so it's checked as a Variant first.
	var kept: Variant = _group_point.get(group)
	var point: Node3D = kept if is_instance_valid(kept) else null
	var looked: int = _group_looked_tick.get(group, -1)
	if point == null or not point.is_inside_tree() or looked < 0 \
			or tick - looked >= TickDriver.ticks_at_rate(GROUP_LOOK_AGAIN_TICKS):
		point = _find_nearest(group, tick)
		_group_point[group] = point
		_group_looked_tick[group] = tick
	return point


## [method action_ready]'s answer if it's known without asking the AbilityManager: 1 or 0 while the one kept is still current (its
## readiness_version hasn't moved since, and the action's readiness doesn't follow the body); -1 otherwise. For the C++ decider's
## readiness column: what's known goes in, the rest is asked as the walk reaches it, so nothing is asked that wouldn't be.
func known_action_ready(action: StringName, abilities: AbilityManager) -> int:
	var version: Variant = _ready_version.get(action)
	if version == null or version != abilities.readiness_version or abilities.ready_follows_body(action):
		return -1
	var known: Variant = _ready_slot_of.get(action)
	return 1 if known != null and values[known] > 0.5 else 0


## True if pressing the action could start an ability. Asks the AbilityManager again only after its readiness_version moved on, or
## every time for an action whose readiness follows the body (Jump).
func action_ready(action: StringName) -> bool:
	var context := _context
	var abilities := context.pawn.ability_manager if context and context.pawn else null
	if abilities == null:
		return false
	var known: Variant = _ready_slot_of.get(action)
	if known == null:
		known = slot_of(StringName(ACTION_READY + String(action)))
		_ready_slot_of[action] = known
	var slot: int = known
	if values.size() <= slot:
		_grow(slot + 1)
	var version: int = _ready_version.get(action, -1)
	if version != abilities.readiness_version or abilities.ready_follows_body(action):
		values[slot] = 1.0 if abilities.can_start(action) else 0.0
		_ready_version[action] = abilities.readiness_version
		ready_answers += 1
	return values[slot] > 0.5


func _find_nearest(group: StringName, tick: int) -> Node3D:
	var pawn := _context.pawn
	if not pawn.is_inside_tree():
		return null
	var best: Node3D = null
	var best_distance := INF
	for node in _nodes_in_group(pawn.get_tree(), group, tick): # untyped: a freed node can't be typed
		if not is_instance_valid(node):
			continue
		var point := node as Node3D
		if point == null:
			continue
		var distance := _flat_distance(point.global_position)
		if distance < best_distance:
			best = point
			best_distance = distance
	return best


# The group's nodes, asked of the tree once a tick and shared by every pawn.
func _nodes_in_group(tree: SceneTree, group: StringName, tick: int) -> Array:
	var cached: Array = _group_nodes.get(group, [])
	if not cached.is_empty() and cached[0] == tick and cached[2] == tree:
		return cached[1]
	var nodes := tree.get_nodes_in_group(group)
	_group_nodes[group] = [tick, nodes, tree]
	return nodes


# Distance ignoring height, as every AI distance setting is measured.
func _flat_distance(point: Vector3) -> float:
	var offset := point - _context.pawn.global_position
	offset.y = 0.0
	return offset.length()
