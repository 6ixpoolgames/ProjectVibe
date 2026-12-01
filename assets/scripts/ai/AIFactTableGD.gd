# Written by Claude (claude-opus-5-5), 2026-11-28. History: ai/CHANGELOG.md.
## Facts about entities, a row per entity and an [AIFactColumn] per fact, in GDScript: the twin of the C++ [code]AIFactTable[/code],
## the table behind an AI's memory, its blackboard and any shared table.
##
## Rows are keyed by entity number ([EntityNumber]), the same on every machine, and keep the entity's node while it lives. Columns
## are packed arrays grouped by type, never a dictionary per row. A write applies the column's write rule; a fading number column is
## worked out when read, from the tick it was last written, held while its [member AIFactColumn.held_by] deadline lasts. Rows stay in
## the order they were made; readers break ties by entity number. Row indexes stay valid until a row is removed ([method forget],
## [method remove_row]), so use them within one tick.
## [br]
## Two kinds of number column are worked out when read: a computed one ([method add_computed_column], a Callable) and a floored one
## ([method add_floored_column], memory's hostility).
## [br]
## [b]Which runs:[/b] [AIFactTables] makes the C++ table when the library is loaded, else this one; both have the same functions and
## rules, and ai_fact_table_selftest runs both. [b]Sources:[/b] an AI's own memory, its blackboard ([member AIManager.blackboard],
## one row), and shared tables (a squad's, the world's) registered by name ([method AIFactTables.register_shared]). Design: pawn spec
## 16.6; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "The fact table". A change here goes in native/src/ai_fact_table.cpp too.
## [codeblock]
## var table := AIFactTables.make()
## var awareness := table.add_column(AIFactColumn.number(&"awareness", AIFactColumn.WriteRule.ADD, 0.0, 1.0))
## var row := table.add_row(EntityNumber.of(enemy), enemy)
## table.write_number(row, awareness, 0.25, tick)
## table.number_at(row, awareness, tick)            # faded, if the column fades
## table.forget(tick)                               # rows whose entity is gone or dead, or whose forget column faded out
## [/codeblock]
class_name AIFactTableGD
extends RefCounted

## A column marked [member AIFactColumn.recorded] was added or written, so a replay channel reads it again.
signal recorded_changed

## A number column (its name): a row goes when this has faded to 0 (and isn't held). Empty: rows only go when their entity is gone or
## dead, or are removed.
var forget_when_faded: StringName = &"":
	set(value):
		forget_when_faded = value
		_forget_column = column_index(value) if value != &"" else -1
## On, [method forget] also removes rows whose entity is dead (it has [code]is_dead()[/code] and it's true).
var forget_dead := true
## Goes up by one with every change (a write, a row or column added or removed), so a reader that keeps a copy knows to look again.
var version := 0

var _columns: Array[AIFactColumn] = []
var _column_index := {} # name -> column index
var _slot := PackedInt32Array() # per column: its place in its type's storage
var _written_slot := PackedInt32Array() # per column: its place in _written if it fades, else -1
var _held_column := PackedInt32Array() # per column: the index of its held_by column, or -1
var _alternative_column := PackedInt32Array() # per column: the index of its alternative_when column, or -1
var _is_computed := PackedByteArray() # per column: 1 by a Callable (add_computed_column), 2 floored (add_floored_column), else 0
var _getters := {} # computed column -> Callable(row, tick) -> float
var _floored := {} # floored column -> [source, gate, gate_at_least, floor column, cap column]
var _numbers: Array[PackedFloat64Array] = []
var _ints: Array[PackedInt64Array] = [] # ticks and entity columns
var _positions: Array[PackedVector3Array] = []
var _flags: Array[PackedByteArray] = []
var _tags: Array[PackedInt64Array] = [] # rows × _tag_words each
var _written: Array[PackedInt64Array] = [] # the tick each fading column was last written, per row; -1: never
var _picked_alternative: Array[PackedByteArray] = [] # beside _written: 1 where the alternative fade was picked at that write
var _entities := PackedInt64Array() # entity number per row
var _instance_ids := PackedInt64Array() # the row's node, 0 if none; for "is it gone?"
var _row_of := {} # entity number -> row
var _tag_words := -1 # words per row in a tags column, settled by the first tags column
var _forget_column := -1
var _warned := {} # warnings given once


## Used live here, from TickDriver; the C++ twin keeps the rate it's given. Nothing to do.
func set_tick_rate(_rate: int) -> void:
	pass


## Settled by the first tags column here, from TagRegistry; the C++ twin is told. Nothing to do.
func set_tag_words(_words: int) -> void:
	pass


## Column settings are read live here; the C++ twin reads them again on this call. Nothing to do.
func refresh_columns() -> void:
	pass


# --- Columns ---


## Adds a column and returns its index. A column of the same name already there is kept (with a warning if its type differs) and its
## index returned. Existing rows get the column's default.
func add_column(column: AIFactColumn) -> int:
	if column == null or column.name == &"":
		push_warning("AIFactTable: a column needs a name; ignored.")
		return -1
	if _column_index.has(column.name):
		var existing := _columns[_column_index[column.name]]
		if existing.type != column.type:
			push_warning("AIFactTable: a column %s is already there with another type; the first one is kept." % column.name)
		return _column_index[column.name]
	if not column.rule_suits_type():
		push_warning("AIFactTable: column %s's write rule %s doesn't suit its type %s, so writes overwrite." % [column.name,
			AIFactColumn.WriteRule.keys()[column.write_rule], AIFactColumn.Type.keys()[column.type]])
	if column.fade != null and column.type != AIFactColumn.Type.NUMBER:
		push_warning("AIFactTable: column %s has a fade, but only number columns fade." % column.name)
	var index := _columns.size()
	_columns.append(column)
	_column_index[column.name] = index
	var rows := _entities.size()
	match column.type:
		AIFactColumn.Type.NUMBER:
			_slot.append(_numbers.size())
			var values := PackedFloat64Array()
			values.resize(rows)
			values.fill(column.default_number)
			_numbers.append(values)
		AIFactColumn.Type.TICKS, AIFactColumn.Type.ENTITY:
			_slot.append(_ints.size())
			var values := PackedInt64Array()
			values.resize(rows)
			values.fill(-1)
			_ints.append(values)
		AIFactColumn.Type.POSITION:
			_slot.append(_positions.size())
			var values := PackedVector3Array()
			values.resize(rows)
			_positions.append(values)
		AIFactColumn.Type.FLAG:
			_slot.append(_flags.size())
			var values := PackedByteArray()
			values.resize(rows)
			_flags.append(values)
		AIFactColumn.Type.TAGS:
			if _tag_words < 0:
				_tag_words = maxi(1, TagRegistry.get_categories().size())
			_slot.append(_tags.size())
			var values := PackedInt64Array()
			values.resize(rows * _tag_words)
			_tags.append(values)
	if column.fades():
		_written_slot.append(_written.size())
		var ticks := PackedInt64Array()
		ticks.resize(rows)
		ticks.fill(-1)
		_written.append(ticks)
		var picked := PackedByteArray()
		picked.resize(rows)
		_picked_alternative.append(picked)
	else:
		_written_slot.append(-1)
	_held_column.append(-1)
	_alternative_column.append(-1)
	_is_computed.append(0)
	_link_columns()
	version += 1
	if column.recorded:
		recorded_changed.emit()
	return index


## Adds a number column whose value is worked out when read, [code]getter.call(row, tick)[/code], from other columns or the world
## (memory's hostility: what it gained, raised to the team attitude's floor). Writes to it change nothing. Returns its index.
func add_computed_column(column_name: StringName, getter: Callable) -> int:
	if _taken_for_computed(column_name):
		return -1
	var index := add_column(AIFactColumn.number(column_name))
	if index >= 0:
		_is_computed[index] = 1
		_getters[index] = getter
	return index


## Adds a number column read as [code]clamp(max(source, floor if gate >= gate_at_least else 0), 0, cap)[/code], from four other
## number columns of this table (an empty source counts as 0), worked out when read (memory's hostility: what it gained, raised to its team's floor once recognised,
## within its cap). Returns its index, or -1 with a warning if a column is missing or isn't a number column.
func add_floored_column(column_name: StringName, source: StringName, gate: StringName, gate_at_least: float, floor_column: StringName,
		cap_column: StringName) -> int:
	var parts := [column_index(source) if source != &"" else -2, column_index(gate), column_index(floor_column), column_index(cap_column)]
	for part: int in parts:
		if part == -2:
			continue # no source: it counts as 0
		if part < 0 or _columns[part].type != AIFactColumn.Type.NUMBER:
			push_warning("AIFactTable: floored column %s needs number columns %s, %s, %s and %s; it isn't added." % [column_name, source,
				gate, floor_column, cap_column])
			return -1
	if _taken_for_computed(column_name):
		return -1
	var index := add_column(AIFactColumn.number(column_name))
	if index >= 0:
		_is_computed[index] = 2
		_floored[index] = [parts[0], parts[1], gate_at_least, parts[2], parts[3]]
	return index


## Changes a floored column's gate_at_least (a designer setting that can change while the game runs).
func set_floored_threshold(column: int, gate_at_least: float) -> void:
	if _floored.has(column) and _floored[column][2] != gate_at_least:
		_floored[column][2] = gate_at_least
		version += 1


# True, with a warning, if a column of this name is already there: a computed one would take over its values.
func _taken_for_computed(column_name: StringName) -> bool:
	if not _column_index.has(column_name):
		return false
	push_warning("AIFactTable: a column %s is already there, so the computed one isn't added." % column_name)
	return true


## True if the column is worked out when read.
func is_computed(column: int) -> bool:
	return _is_computed[column] != 0


## Adds a column with the type's defaults if there's none of this name (the blackboard's facts, made when first written), and returns
## its index.
func ensure_column(column_name: StringName, column_type: AIFactColumn.Type) -> int:
	var index := column_index(column_name)
	return index if index >= 0 else add_column(AIFactColumn.of_type(column_name, column_type))


## The index of the column of this name, or -1.
func column_index(column_name: StringName) -> int:
	return _column_index.get(column_name, -1)


## The column at an index.
func get_column(index: int) -> AIFactColumn:
	return _columns[index]


## How many columns there are.
func column_count() -> int:
	return _columns.size()


# --- Rows ---


## How many rows there are.
func row_count() -> int:
	return _entities.size()


## The row of this entity number, or -1.
func row_of(entity_number: int) -> int:
	return _row_of.get(entity_number, -1)


## The row of this entity number, made with every column's default if it isn't there. node: the entity's node, kept while it lives
## (for [method node_at] and for forgetting it once it's gone).
func add_row(entity_number: int, node: Object = null) -> int:
	var row := row_of(entity_number)
	if row >= 0:
		if node != null and _instance_ids[row] == 0:
			_instance_ids[row] = node.get_instance_id()
		return row
	row = _entities.size()
	_entities.append(entity_number)
	_instance_ids.append(node.get_instance_id() if node != null else 0)
	_row_of[entity_number] = row
	for index in _columns.size():
		var column := _columns[index]
		var slot := _slot[index]
		match column.type:
			AIFactColumn.Type.NUMBER:
				_numbers[slot].append(column.default_number)
			AIFactColumn.Type.TICKS, AIFactColumn.Type.ENTITY:
				_ints[slot].append(-1)
			AIFactColumn.Type.POSITION:
				_positions[slot].append(Vector3.ZERO)
			AIFactColumn.Type.FLAG:
				_flags[slot].append(0)
			AIFactColumn.Type.TAGS:
				var words := _tags[slot]
				words.resize(words.size() + _tag_words)
		if _written_slot[index] >= 0:
			_written[_written_slot[index]].append(-1)
			_picked_alternative[_written_slot[index]].append(0)
	version += 1
	return row


## The entity number of a row.
func entity_at(row: int) -> int:
	return _entities[row]


## The node of a row's entity, or null if it had none or it's been freed.
func node_at(row: int) -> Object:
	var id := _instance_ids[row]
	return instance_from_id(id) if id != 0 and is_instance_id_valid(id) else null


## Removes a row. The rows after it move up one place.
func remove_row(row: int) -> void:
	_row_of.erase(_entities[row])
	for later in range(row + 1, _entities.size()):
		_row_of[_entities[later]] = later - 1
	_entities.remove_at(row)
	_instance_ids.remove_at(row)
	for values in _numbers:
		values.remove_at(row)
	for values in _ints:
		values.remove_at(row)
	for values in _positions:
		values.remove_at(row)
	for values in _flags:
		values.remove_at(row)
	for values in _tags:
		for i in _tag_words:
			values.remove_at(row * _tag_words)
	for values in _written:
		values.remove_at(row)
	for values in _picked_alternative:
		values.remove_at(row)
	version += 1


## Removes every row; the columns stay.
func clear() -> void:
	for row in range(_entities.size() - 1, -1, -1):
		remove_row(row)


## Removes rows whose entity is gone, or dead (with [member forget_dead]), or whose [member forget_when_faded] column has faded to 0 and
## isn't held. Returns the entity numbers removed, in row order.
func forget(tick: int) -> PackedInt64Array:
	var removed := PackedInt64Array()
	var row := _entities.size() - 1
	while row >= 0: # backwards, so removing one doesn't move the ones still to check
		var id := _instance_ids[row]
		var gone := id != 0 and not is_instance_id_valid(id)
		if not gone and forget_dead and id != 0:
			var node := instance_from_id(id)
			gone = node.has_method(&"is_dead") and node.is_dead()
		if not gone and _forget_column >= 0:
			gone = number_at(row, _forget_column, tick) <= 0.0
		if gone:
			removed.append(_entities[row])
			remove_row(row)
		row -= 1
	removed.reverse()
	return removed


# --- Writing ---


## Writes a number with the column's rule. A fading column's fade starts again from the value written.
func write_number(row: int, column: int, value: float, tick: int) -> void:
	if _is_computed[column] != 0:
		return # worked out when read: a write would land in a store nothing reads
	var settings := _columns[column]
	var values := _numbers[_slot[column]]
	match settings.write_rule if settings.rule_suits_type() else AIFactColumn.WriteRule.OVERWRITE:
		AIFactColumn.WriteRule.ADD:
			value = number_at(row, column, tick) + value
		AIFactColumn.WriteRule.KEEP_LARGER:
			value = maxf(number_at(row, column, tick), value)
	values[row] = clampf(value, settings.min_value, settings.max_value)
	var written := _written_slot[column]
	if written >= 0:
		_written[written][row] = tick
		# The fade is picked now, by the alternative column's value now, and kept until the next write: a column that picks by a fading
		# one (awareness by certainty) would otherwise jump when that one crosses 1.
		var alternative := _alternative_column[column]
		_picked_alternative[written][row] = 1 if alternative >= 0 and settings.alternative_fade != null and _at_least_one(row, alternative, tick) else 0
	_changed(column)


## Writes a ticks column with its rule (mark the tick writes the current tick, whatever value is given).
func write_ticks(row: int, column: int, value: int, tick: int) -> void:
	var settings := _columns[column]
	var values := _ints[_slot[column]]
	match settings.write_rule if settings.rule_suits_type() else AIFactColumn.WriteRule.OVERWRITE:
		AIFactColumn.WriteRule.MARK_TICK:
			value = tick
		AIFactColumn.WriteRule.KEEP_LARGER:
			value = maxi(values[row], value)
	values[row] = value
	_changed(column)


## Writes an entity column (an entity number, -1 for none).
func write_entity(row: int, column: int, entity_number: int) -> void:
	_ints[_slot[column]][row] = entity_number
	_changed(column)


## Writes a position column.
func write_position(row: int, column: int, value: Vector3) -> void:
	_positions[_slot[column]][row] = value
	_changed(column)


## Writes a flag column.
func write_flag(row: int, column: int, value: bool) -> void:
	_flags[_slot[column]][row] = 1 if value else 0
	_changed(column)


## Writes a tags column: added to those there with the add tags rule, else replacing them. words: one per tag category, as
## [method OwnedTags.get_words] gives.
func write_tags(row: int, column: int, words: PackedInt64Array) -> void:
	if words.size() > _tag_words and not _warned.has(&"tag_words"):
		_warned[&"tag_words"] = true
		push_warning("AIFactTable: more tag categories than when the table was made; the new ones aren't kept.")
	var values := _tags[_slot[column]]
	var adding := _columns[column].write_rule == AIFactColumn.WriteRule.ADD_TAGS
	var start := row * _tag_words
	for i in _tag_words:
		var word := words[i] if i < words.size() else 0
		values[start + i] = (values[start + i] | word) if adding else word
	_changed(column)


## Writes any column from a Variant of its type (number, tick, Vector3, bool, tag words or entity number).
func write(row: int, column: int, value: Variant, tick: int) -> void:
	match _columns[column].type:
		AIFactColumn.Type.NUMBER:
			write_number(row, column, float(value), tick)
		AIFactColumn.Type.TICKS:
			write_ticks(row, column, int(value), tick)
		AIFactColumn.Type.ENTITY:
			write_entity(row, column, int(value))
		AIFactColumn.Type.POSITION:
			write_position(row, column, value)
		AIFactColumn.Type.FLAG:
			write_flag(row, column, bool(value))
		AIFactColumn.Type.TAGS:
			write_tags(row, column, value)


# --- Reading ---


## A number column's value at this tick: faded since its last write if the column fades, unless its held_by deadline lasts; for a
## computed column, worked out now.
func number_at(row: int, column: int, tick: int) -> float:
	if _is_computed[column] == 1:
		return float(_getters[column].call(row, tick))
	if _is_computed[column] == 2:
		var parts: Array = _floored[column]
		var floor_value := number_at(row, parts[3], tick) if number_at(row, parts[1], tick) >= parts[2] else 0.0
		var source_value := number_at(row, parts[0], tick) if parts[0] >= 0 else 0.0
		return clampf(maxf(source_value, floor_value), 0.0, number_at(row, parts[4], tick))
	var value := _numbers[_slot[column]][row]
	var written_slot := _written_slot[column]
	if written_slot < 0:
		return value
	var written := _written[written_slot][row]
	if written < 0:
		return value # never written: the default, unfaded
	var held := _held_column[column]
	if held >= 0 and tick <= _ints[_slot[held]][row]:
		return value
	var settings := _columns[column]
	var profile := settings.fade
	var delay := settings.fade_delay_ticks
	if profile == null:
		return value # its fade was taken off while the game ran (as the C++ table: an alternative doesn't bring it back)
	if _picked_alternative[written_slot][row] != 0 and settings.alternative_fade:
		profile = settings.alternative_fade
		delay = settings.alternative_fade_delay_ticks
	if profile == null:
		return value # its fade was taken off while the game ran
	# value_at of a negative tick count is full, so the delay needs no special case.
	return value * profile.value_at(tick - written - TickDriver.ticks_at_rate(delay))


## A number column's value as last written, unfaded.
func written_number_at(row: int, column: int) -> float:
	return _numbers[_slot[column]][row]


## The tick a fading column was last written at, or -1 (never, or it doesn't fade).
func written_tick_at(row: int, column: int) -> int:
	var written_slot := _written_slot[column]
	return _written[written_slot][row] if written_slot >= 0 else -1


## A ticks column's tick, or -1 for never.
func ticks_at(row: int, column: int) -> int:
	return _ints[_slot[column]][row]


## An entity column's entity number, or -1 for none.
func entity_value_at(row: int, column: int) -> int:
	return _ints[_slot[column]][row]


## A position column's point.
func position_at(row: int, column: int) -> Vector3:
	return _positions[_slot[column]][row]


## A flag column's value.
func flag_at(row: int, column: int) -> bool:
	return _flags[_slot[column]][row] != 0


## A tags column's words, one per tag category.
func tags_at(row: int, column: int) -> PackedInt64Array:
	var start := row * _tag_words
	return _tags[_slot[column]].slice(start, start + _tag_words)


## Any column's value at this tick as one number, the way selectors and queries read it: a number column faded; a ticks column as
## ticks since it was written, counted at 60 a second like every AI timing ([constant AIInputs.FAR] if never); a flag as 1 or 0; an
## entity column as its entity number; a position or tags column as 0.
func read_as_number(row: int, column: int, tick: int) -> float:
	match _columns[column].type:
		AIFactColumn.Type.NUMBER:
			return number_at(row, column, tick)
		AIFactColumn.Type.TICKS:
			var written := ticks_at(row, column)
			if written < 0:
				return AIInputs.FAR
			return float(tick - written) * TickDriver.REFERENCE_RATE / float(TickDriver.get_tick_rate())
		AIFactColumn.Type.FLAG:
			return 1.0 if flag_at(row, column) else 0.0
		AIFactColumn.Type.ENTITY:
			return float(entity_value_at(row, column))
	return 0.0


## Any column's value at this tick as a Variant of its type.
func value_at(row: int, column: int, tick: int) -> Variant:
	match _columns[column].type:
		AIFactColumn.Type.NUMBER:
			return number_at(row, column, tick)
		AIFactColumn.Type.TICKS, AIFactColumn.Type.ENTITY:
			return _ints[_slot[column]][row]
		AIFactColumn.Type.POSITION:
			return position_at(row, column)
		AIFactColumn.Type.FLAG:
			return flag_at(row, column)
		AIFactColumn.Type.TAGS:
			return tags_at(row, column)
	return null


# --- Internals ---


# A flag that's true, or a number (faded) that's 1 or more: what picks a column's alternative fade.
func _at_least_one(row: int, column: int, tick: int) -> bool:
	match _columns[column].type:
		AIFactColumn.Type.FLAG:
			return flag_at(row, column)
		AIFactColumn.Type.NUMBER:
			return number_at(row, column, tick) >= 1.0
	return false


# Finds each column's held_by and alternative_when columns by name, now that one more may be there. A held_by that isn't a ticks
# column, or an alternative_when that itself picks by another column (which could loop), is a mistake: warned once and ignored.
func _link_columns() -> void:
	for index in _columns.size():
		var column := _columns[index]
		var held := column_index(column.held_by) if column.held_by != &"" else -1
		if held >= 0 and _columns[held].type != AIFactColumn.Type.TICKS:
			_warn_once(&"held_%s" % column.name, "AIFactTable: column %s is held by %s, which isn't a ticks column; it isn't held." % [column.name, column.held_by])
			held = -1
		_held_column[index] = held
		var alternative := column_index(column.alternative_when) if column.alternative_when != &"" else -1
		if alternative >= 0 and (alternative == index or _columns[alternative].alternative_when != &""):
			_warn_once(&"alternative_%s" % column.name, "AIFactTable: column %s picks its fade by %s, which picks its own by another column; it isn't used." % [column.name, column.alternative_when])
			alternative = -1
		_alternative_column[index] = alternative
	_forget_column = column_index(forget_when_faded) if forget_when_faded != &"" else -1


# After a write: the version, and the replay's signal for a recorded column.
func _changed(column: int) -> void:
	version += 1
	if _columns[column].recorded:
		recorded_changed.emit()


func _warn_once(key: StringName, message: String) -> void:
	if not _warned.has(key):
		_warned[key] = true
		push_warning(message)
