# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## Picks the best row of a fact table by a weighted score: the AI's target, a cover point, a flank (an AI query, as Unreal's EQS).
##
## A designer resource. Each row of [member source] that passes every one of its [member filters] (and whose entity is still there)
## scores the sum of its [member terms]. The best wins; ties go to the nearer, then the lower entity number. The row
## chosen last time (passed to [method run]) keeps winning unless a challenger beats it by [member switch_margin], so the AI doesn't
## flick between two near-equal rows. [method run] returns the row; [method write_result] puts its entity number in the blackboard's
## [member writes] column; [method run_and_write] does both. The target selector runs the target query ([method make_target_query]);
## other queries run from a step (step 8i). On a C++ table the loop runs in C++ ([code]AIFactTable.run_query[/code], the same rules),
## unless a score Callable is given; [method run_and_write] on a C++ table and blackboard is one C++ call, columns looked up and the
## result written there ([code]AIFactTable.run_query_and_write[/code]). Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Queries".
## [codeblock]
## var row := query.run_and_write(pawn.ai, tick, current_entity_number)   # self/<writes> is the winner's entity number, -1 for none
## [/codeblock]
class_name AIQuery
extends Resource

## The table it looks through: empty for the AI's own memory, else a shared table's name ([method AIFactTables.register_shared]).
@export var source: StringName = &""
## Rows need every one of these to be considered. Empty: every row.
@export var filters: Array[AIQueryFilter] = []:
	set(value):
		filters = value
		_settings_stale = true
## The score is the sum of these.
@export var terms: Array[AIQueryTerm] = []:
	set(value):
		terms = value
		_settings_stale = true
## The row chosen last time stays chosen unless another scores more than this above it.
@export var switch_margin := 0.3
## The blackboard column [method write_result] writes the winner's entity number to.
@export var writes: StringName = &"target"


## The target query with the base's numbers: rows at awareness 0.3 or more and, at 0.3 or more, hostility or disposition (suspicious at
## least, by what it did or by its faction), scored
## by awareness × 1, nearness × 0.5 over 25 m and threat × 1, with a switch margin of 0.3; writes [code]self/target[/code].
static func make_target_query() -> AIQuery:
	var query := AIQuery.new()
	query.filters = [AIQueryFilter.make(&"awareness", 0.3), AIQueryFilter.make(AIMemory.HOSTILITY, 0.3, AIMemory.DISPOSITION)]
	query.terms = [AIQueryTerm.make(&"awareness", 1.0), AIQueryTerm.make(AIQueryTerm.NEARNESS, 0.5, 25.0), AIQueryTerm.make(&"threat", 1.0)]
	return query


## The table this query reads for this AI, or null.
func table_for(context: AIManager) -> Object:
	if source == &"":
		return context.memory.table if context and context.memory else null
	return AIFactTables.shared(source)


## The winning row, or -1. current: the entity number chosen last time (-1 for none), which keeps winning unless beaten by the
## switch margin. score: optional, a game's own score for a row, [code]func(row: int) -> float[/code], used instead of the terms.
func run(context: AIManager, tick: int, current: int, score := Callable()) -> int:
	var table := table_for(context)
	if table == null or context.pawn == null:
		return -1
	var filter_columns := _filter_columns
	var or_columns := _or_columns
	filter_columns.resize(filters.size())
	or_columns.resize(filters.size())
	for i in filters.size():
		var each := filters[i]
		filter_columns[i] = table.column_index(each.column) if each else -1
		or_columns[i] = table.column_index(each.or_column) if each and each.or_column != &"" else -1
	var where: int = table.column_index(AIMemory.LAST_KNOWN)
	var from := context.pawn.global_position
	var columns := _term_columns
	columns.resize(terms.size())
	for i in terms.size():
		var term := terms[i]
		var name := AIMemory.LAST_KNOWN if term and (term.column == AIQueryTerm.DISTANCE or term.column == AIQueryTerm.NEARNESS) else (term.column if term else &"")
		columns[i] = table.column_index(name) if term else -1
	if use_native and not score.is_valid() and AIFactTables.is_native(table):
		return _run_native(table, filter_columns, or_columns, columns, where, from, current, tick)
	var best := -1
	var best_score := -INF
	var best_distance := INF
	var current_row := -1
	var current_score := -INF
	for row in table.row_count():
		if table.node_at(row) == null:
			continue # its entity is gone
		if not _passes_filters(table, row, filter_columns, or_columns, tick):
			continue
		var distance := _flat(from, table.position_at(row, where)) if where >= 0 else 0.0
		var result := float(score.call(row)) if score.is_valid() else _score(table, row, columns, distance, tick)
		if table.entity_at(row) == current:
			current_row = row
			current_score = result
		if result > best_score + 0.000001 or (absf(result - best_score) <= 0.000001
				and (distance < best_distance or (distance == best_distance and table.entity_at(row) < table.entity_at(best)))):
			best = row
			best_score = result
			best_distance = distance
	if current_row >= 0 and best != current_row and best_score <= current_score + switch_margin:
		return current_row # not beaten by the margin
	return best


## [method run], then [method write_result]: the winning row, or -1, with the winner written to the blackboard. On a C++ table and
## blackboard with no score Callable, one C++ call ([code]AIFactTable.run_query_and_write[/code]); otherwise the two GDScript functions,
## its twin (ai_query_selftest compares them).
func run_and_write(context: AIManager, tick: int, current: int, score := Callable()) -> int:
	var table := table_for(context)
	if (use_native and not score.is_valid() and table != null and context.pawn != null and AIFactTables.is_native(table)
			and (context.blackboard == null or AIFactTables.is_native(context.blackboard))):
		if _settings_stale or filters != _settings_filters or terms != _settings_terms or writes != _settings_writes:
			_refresh_settings()
		return table.run_query_and_write(_filter_names, _filter_at_least, _filter_or_names, _term_names, _term_kinds, _term_weights,
				_term_ranges, AIMemory.LAST_KNOWN, context.pawn.global_position, current, switch_margin, tick, context.blackboard,
				AIManager.BLACKBOARD_ROW, writes, _writes_position)
	var row := run(context, tick, current, score)
	write_result(context, row, tick)
	return row


## Writes the winner's entity number (-1 for none) to the blackboard's [member writes] column, and its last known position to
## [code]<writes>_position[/code] (for a step's goal: [code]self/cover_position[/code]); the position stays as it was with no winner.
func write_result(context: AIManager, row: int, _tick: int) -> void:
	if context == null or context.blackboard == null or writes == &"":
		return
	var blackboard := context.blackboard
	var table := table_for(context)
	var number: int = table.entity_at(row) if table and row >= 0 else -1
	blackboard.write_entity(AIManager.BLACKBOARD_ROW, blackboard.ensure_column(writes, AIFactColumn.Type.ENTITY), number)
	var where: int = table.column_index(AIMemory.LAST_KNOWN) if table else -1
	if row >= 0 and where >= 0:
		var column: int = blackboard.ensure_column(StringName(String(writes) + "_position"), AIFactColumn.Type.POSITION)
		blackboard.write_position(AIManager.BLACKBOARD_ROW, column, table.position_at(row, where))


## On, a query on a C++ table runs its loop in C++. Off, always here: for comparison tests.
static var use_native := true

# Each run's settings as arrays, kept and refilled. A query is shared by every pawn that uses it; runs never overlap (one at a time,
# on the main thread), and each run fills them before reading.
var _filter_columns := PackedInt32Array()
var _or_columns := PackedInt32Array()
var _term_columns := PackedInt32Array()
var _at_least := PackedFloat64Array()
var _kinds := PackedInt32Array()
var _weights := PackedFloat64Array()
var _ranges := PackedFloat64Array()

# run_and_write's settings for C++, by column name: made again when the filters or terms arrays (by content), one of their resources
# (its changed signal) or writes change. Names, not column numbers, because each AI's memory numbers its columns its own way; C++
# looks them up. Empty filters and terms are left out (both twins skip them).
var _settings_stale := true
var _settings_filters: Array = []
var _settings_terms: Array = []
var _settings_writes: StringName = &""
var _writes_position: StringName = &""
var _filter_names: Array[StringName] = []
var _filter_or_names: Array[StringName] = []
var _filter_at_least := PackedFloat64Array()
var _term_names: Array[StringName] = []
var _term_kinds := PackedInt32Array()
var _term_weights := PackedFloat64Array()
var _term_ranges := PackedFloat64Array()


## Goes up by one each time the settings C++ runs the query with are made again ([method native_settings]).
var settings_version := 0


## The settings [method run_and_write] gives C++, made again first if the filters, terms or writes changed: the shape
## [code]AIDecider.add_target_query[/code] takes, for the [AIBatchRunner]'s one call. Read [member settings_version] after it.
func native_settings() -> Dictionary:
	refresh_native_settings()
	return {"filter_names": _filter_names, "filter_at_least": _filter_at_least, "filter_or_names": _filter_or_names,
		"term_names": _term_names, "term_kinds": _term_kinds, "term_weights": _term_weights, "term_ranges": _term_ranges,
		"position_name": AIMemory.LAST_KNOWN, "switch_margin": switch_margin, "writes": writes, "writes_position": _writes_position}


## Makes the settings for C++ again if anything they come from changed (run_and_write's check); returns [member settings_version].
func refresh_native_settings() -> int:
	if _settings_stale or filters != _settings_filters or terms != _settings_terms or writes != _settings_writes:
		_refresh_settings()
	return settings_version


func _refresh_settings() -> void:
	_settings_filters = filters.duplicate()
	_settings_terms = terms.duplicate()
	_settings_writes = writes
	_writes_position = StringName(String(writes) + "_position")
	_filter_names.clear()
	_filter_or_names.clear()
	_filter_at_least.clear()
	for each in filters:
		if each == null:
			continue
		_watch(each)
		_filter_names.append(each.column)
		_filter_or_names.append(each.or_column)
		_filter_at_least.append(each.at_least)
	_term_names.clear()
	_term_kinds.clear()
	_term_weights.clear()
	_term_ranges.clear()
	for term in terms:
		if term == null:
			continue
		_watch(term)
		_term_names.append(term.column)
		_term_kinds.append(0 if term.column != AIQueryTerm.DISTANCE and term.column != AIQueryTerm.NEARNESS else (1 if term.column == AIQueryTerm.DISTANCE else 2))
		_term_weights.append(term.weight)
		_term_ranges.append(term.nearness_range)
	_settings_stale = false
	settings_version += 1


# A filter's or term's setting changed (their setters send changed): make the settings again at the next run.
func _watch(part: Resource) -> void:
	if not part.changed.is_connected(_on_part_changed):
		part.changed.connect(_on_part_changed)


func _on_part_changed() -> void:
	_settings_stale = true


# The same loop in C++: the filters' and terms' settings as arrays (an empty filter as column -2, skipped).
func _run_native(table: Object, filter_columns: PackedInt32Array, or_columns: PackedInt32Array, columns: PackedInt32Array, where: int,
		from: Vector3, current: int, tick: int) -> int:
	var at_least := _at_least
	at_least.resize(filters.size())
	for i in filters.size():
		if filters[i] == null:
			filter_columns[i] = -2
		at_least[i] = filters[i].at_least if filters[i] else 0.0
	var kinds := _kinds
	var weights := _weights
	var ranges := _ranges
	kinds.resize(terms.size())
	weights.resize(terms.size())
	ranges.resize(terms.size())
	for i in terms.size():
		var term := terms[i]
		kinds[i] = 0 if term == null or (term.column != AIQueryTerm.DISTANCE and term.column != AIQueryTerm.NEARNESS) else (1 if term.column == AIQueryTerm.DISTANCE else 2)
		weights[i] = term.weight if term else 0.0
		ranges[i] = term.nearness_range if term else 1.0
	return table.run_query(filter_columns, at_least, or_columns, columns, kinds, weights, ranges, where, from, current, switch_margin, tick)


# Every filter passes, by its column or its or_column; a filter on a column the table hasn't got never does by it.
func _passes_filters(table: Object, row: int, columns: PackedInt32Array, or_columns: PackedInt32Array, tick: int) -> bool:
	for i in filters.size():
		if filters[i] == null:
			continue
		var passes: bool = columns[i] >= 0 and table.read_as_number(row, columns[i], tick) >= filters[i].at_least
		if not passes and or_columns[i] >= 0:
			passes = table.read_as_number(row, or_columns[i], tick) >= filters[i].at_least
		if not passes:
			return false
	return true


func _score(table: Object, row: int, columns: PackedInt32Array, distance: float, tick: int) -> float:
	var total := 0.0
	for i in terms.size():
		var term := terms[i]
		if term == null or columns[i] < 0:
			continue
		var value := 0.0
		match term.column:
			AIQueryTerm.DISTANCE:
				value = distance
			AIQueryTerm.NEARNESS:
				# A range of 0 (set in code): 1 at the pawn, 0 anywhere else, never NaN.
				value = 1.0 - clampf(distance / term.nearness_range, 0.0, 1.0) if term.nearness_range > 0.0 else (1.0 if distance <= 0.0 else 0.0)
			_:
				value = table.read_as_number(row, columns[i], tick)
		total += term.weight * value
	return total


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(b.x - a.x, b.z - a.z).length()
