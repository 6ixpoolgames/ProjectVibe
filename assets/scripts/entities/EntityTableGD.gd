# Written by Claude (claude-opus-5-5), 2026-11-29. History: entities/CHANGELOG.md.
## The shared table of plain entity data, in GDScript: the twin of the C++ [code]EntityTable[/code], with the same functions and rules.
##
## [SharedEntityTable] makes this one where the library isn't loaded, or when a test asks ([member SharedEntityTable.use_native] off).
## One slot per entity, and a slot never moves: one freed waits [method set_reuse_delay] ticks before it's reused, with its generation
## raised. Core columns: key (the entity number), kind, position, team and dead, read at each refresh; optional columns are off until
## required or enabled; pushed columns change only through [method set_value], at the next refresh. The C++ table's swing-hit bodies
## and its grid have no twin: without the library, sensing and hits use physics queries. A change here goes in
## native/src/entity_table.cpp too. Design: docs/pawn/ENTITIES_PROPOSAL.md, "The entity table".
class_name EntityTableGD
extends RefCounted

## What an entity is: the C++ table's Kind.
enum Kind { PAWN = 0, PROJECTILE = 1, OTHER = 2 }

const CORE: Array[StringName] = [&"key", &"kind", &"position", &"team", &"dead"]


class Column:
	var name: StringName
	var property: StringName
	var type := TYPE_FLOAT
	var default_value: Variant = 0.0
	var required := false
	var enabled := false
	var pushed := false
	var unread := PackedByteArray()
	var values: Array = [] # one per slot

	func on() -> bool:
		return required or enabled


var _keys := PackedInt64Array()
var _ids := PackedInt64Array() # instance ids, 0 for an empty slot
var _nodes: Array = []
var _positions := PackedVector3Array()
var _teams := PackedInt64Array()
var _dead := PackedByteArray()
var _kinds := PackedInt64Array()
var _generations := PackedInt64Array()
var _freed_at := PackedInt64Array()
var _free := PackedInt64Array() # lowest first
var _columns: Array[Column] = []
var _slot_of := {} # instance id -> slot
var _pushes: Array = [] # [instance id, column, value]
var _waiting: Array = []
var _live := 0
var _tag_words := 1
var _reuse_delay := 64
var _refreshed_tick := -1
var _stale := true
var _version := 0


func _init() -> void:
	for built_in: Array in [[&"velocity", TYPE_VECTOR3, Vector3.ZERO], [&"yaw", TYPE_FLOAT, 0.0], [&"grounded", TYPE_BOOL, false],
			[&"detectability", TYPE_FLOAT, 1.0]]:
		var column := Column.new()
		column.name = built_in[0]
		column.property = built_in[0]
		column.type = built_in[1]
		column.default_value = built_in[2]
		_columns.append(column)
	_columns.back().pushed = true # detectability is a stat, pushed when it changes


# --- Slots ---


## Adds an entity with its key (its entity number) and kind, in the lowest slot ready for reuse or a new one. False if it's already
## here or null.
func add(entity: Object, key: int, kind: int) -> bool:
	if entity == null or _slot_of.has(entity.get_instance_id()):
		return false
	var slot := _take_slot()
	_keys[slot] = key
	_ids[slot] = entity.get_instance_id()
	_nodes[slot] = null
	_positions[slot] = Vector3.ZERO
	_teams[slot] = 0
	_dead[slot] = 0
	_kinds[slot] = kind
	_freed_at[slot] = -1
	for column in _columns:
		if column.on():
			if column.pushed:
				column.unread[slot] = 1
			column.values[slot] = _stored(column, column.default_value)
	_slot_of[_ids[slot]] = slot
	_live += 1
	_version += 1
	_stale = true
	return true


## Removes an entity, freeing its slot for reuse after the reuse delay. Nothing happens if it isn't here.
func remove(entity: Object) -> void:
	if entity == null or not _slot_of.has(entity.get_instance_id()):
		return
	var id := entity.get_instance_id()
	_free_slot(_slot_of[id])
	_waiting = _waiting.filter(func(push: Array) -> bool: return push[0] != id)


## A joined entity's new key (its entity number changed). Nothing happens if it isn't here.
func set_key(entity: Object, key: int) -> void:
	if entity and _slot_of.has(entity.get_instance_id()):
		_keys[_slot_of[entity.get_instance_id()]] = key
		_version += 1


func get_count() -> int:
	return _live


func set_reuse_delay(ticks: int) -> void:
	_reuse_delay = maxi(0, ticks)


func get_reuse_delay() -> int:
	return _reuse_delay


## Reads every live entity's row from its node, once per tick. Entities freed without leaving are dropped. True if it read.
func refresh(tick: int) -> bool:
	if not _stale and tick == _refreshed_tick:
		return false
	_refreshed_tick = tick
	for slot in _ids.size():
		if _ids[slot] == 0:
			continue
		var node := instance_from_id(_ids[slot]) as Node3D if is_instance_id_valid(_ids[slot]) else null
		if node == null:
			_free_slot(slot)
			continue
		_nodes[slot] = node
		_positions[slot] = node.global_position
		_teams[slot] = int(node.get(&"team")) if node.get(&"team") != null else 0
		_dead[slot] = 1 if node.get(&"dead") == true else 0
		for column in _columns:
			if not column.on():
				continue
			if column.pushed:
				if column.unread[slot] == 0:
					continue
				column.unread[slot] = 0
			var value: Variant = node.get(column.property)
			column.values[slot] = _stored(column, column.default_value if value == null else value)
	_version += 1
	var pending: Array = _waiting
	_waiting = []
	pending.append_array(_pushes)
	_pushes.clear()
	for push: Array in pending:
		var column: Column = _columns[push[1]]
		if _slot_of.has(push[0]) and column.on():
			var slot: int = _slot_of[push[0]]
			column.values[slot] = _stored(column, push[2])
			column.unread[slot] = 0
			continue
		var replaced := false
		for waiting: Array in _waiting:
			if waiting[0] == push[0] and waiting[1] == push[1]:
				waiting[2] = push[2]
				replaced = true
				break
		if not replaced:
			_waiting.append(push)
	_stale = false
	return true


func get_refreshed_tick() -> int:
	return _refreshed_tick


func mark_stale() -> void:
	_stale = true


# --- Columns ---


func require_column(column_name: StringName) -> bool:
	var column := _find(column_name, "require_column")
	if column == null:
		return false
	var was_on := column.on()
	column.required = true
	_switched(column, was_on)
	return true


func enable_column(column_name: StringName) -> bool:
	var column := _find(column_name, "enable_column")
	if column == null:
		return false
	var was_on := column.on()
	column.enabled = true
	_switched(column, was_on)
	return true


func disable_column(column_name: StringName) -> bool:
	var column := _find(column_name, "disable_column")
	if column == null:
		return false
	var was_on := column.on()
	column.enabled = false
	if column.required:
		push_warning("EntityTable: the column \"%s\" stays on, because a system that reads it requires it." % column_name)
	_switched(column, was_on)
	return true


func add_column(column_name: StringName, type: int, property: StringName, default_value: Variant) -> bool:
	if CORE.has(column_name) or _index(column_name) >= 0:
		push_error("EntityTable.add_column: there's already a column called \"%s\"." % column_name)
		return false
	if type != TYPE_FLOAT and type != TYPE_INT and type != TYPE_BOOL and type != TYPE_VECTOR3:
		push_error("EntityTable.add_column: \"%s\" must be TYPE_FLOAT, TYPE_INT, TYPE_BOOL or TYPE_VECTOR3." % column_name)
		return false
	var column := Column.new()
	column.name = column_name
	column.property = property
	column.type = type
	column.default_value = default_value
	_columns.append(column)
	return enable_column(column_name)


func add_pushed_column(column_name: StringName, type: int, property: StringName, default_value: Variant) -> bool:
	if not add_column(column_name, type, property, default_value):
		return false
	var column: Column = _columns.back()
	column.pushed = true
	if column.on():
		column.unread.resize(_keys.size())
		column.unread.fill(1)
	return true


## A column by the shared column types ([enum AIFactColumn.Type]) instead of a Variant type; TAGS holds a PackedInt64Array of words
## per entity, one per tag category ([method set_tag_words] first). pushed: changed only by [method set_value].
func add_typed_column(column_name: StringName, column_type: int, property: StringName, default_value: Variant, pushed: bool) -> bool:
	var type := _variant_type_of(column_type)
	if type == TYPE_NIL:
		push_error("EntityTable.add_typed_column: \"%s\" needs one of AIFactColumn.Type's types." % column_name)
		return false
	if type == TYPE_PACKED_INT64_ARRAY:
		if CORE.has(column_name) or _index(column_name) >= 0:
			push_error("EntityTable.add_typed_column: there's already a column called \"%s\"." % column_name)
			return false
		var column := Column.new()
		column.name = column_name
		column.property = property
		column.type = type
		column.default_value = PackedInt64Array()
		_columns.append(column)
		if not enable_column(column_name):
			return false
	else:
		var whole := column_type == AIFactColumn.Type.TICKS or column_type == AIFactColumn.Type.ENTITY
		if not add_column(column_name, type, property, (-1 if default_value == null else int(default_value)) if whole else default_value):
			return false
	if pushed:
		var column: Column = _columns.back()
		column.pushed = true
		if column.on():
			column.unread.resize(_keys.size())
			column.unread.fill(1)
	return true


## Words per entity in a tags column, one per tag category; settled by the first tags column.
func set_tag_words(words: int) -> void:
	for column in _columns:
		if column.type == TYPE_PACKED_INT64_ARRAY:
			return
	_tag_words = maxi(1, words)


func set_value(entity: Object, column_name: StringName, value: Variant) -> bool:
	var column := _index(column_name)
	if column < 0 or not _columns[column].pushed:
		push_error("EntityTable.set_value: \"%s\" isn't a pushed column (add_pushed_column)." % column_name)
		return false
	if entity == null:
		return false
	_pushes.append([entity.get_instance_id(), column, value])
	return true


func is_column_on(column_name: StringName) -> bool:
	if CORE.has(column_name):
		return true
	var i := _index(column_name)
	return i >= 0 and _columns[i].on()


func has_column(column_name: StringName) -> bool:
	return CORE.has(column_name) or _index(column_name) >= 0


func get_column_names() -> PackedStringArray:
	var names := PackedStringArray()
	for core in CORE:
		names.append(String(core))
	for column in _columns:
		names.append(String(column.name))
	return names


## One column's values in slot order, typed as the C++ table gives them. Empty if it's off.
func get_column(column_name: StringName) -> Variant:
	match column_name:
		&"key":
			return get_keys()
		&"kind":
			return _kinds.duplicate()
		&"team":
			return _teams.duplicate()
		&"dead":
			var out := PackedInt64Array()
			for flag in _dead:
				out.append(flag)
			return out
		&"position":
			return _positions.duplicate()
	var i := _index(column_name)
	if i < 0:
		return null
	var column := _columns[i]
	if not column.on():
		return PackedFloat64Array() if column.type == TYPE_FLOAT else (PackedVector3Array() if column.type == TYPE_VECTOR3 else PackedInt64Array())
	if column.type == TYPE_FLOAT:
		return PackedFloat64Array(column.values)
	if column.type == TYPE_VECTOR3:
		return PackedVector3Array(column.values)
	if column.type == TYPE_PACKED_INT64_ARRAY:
		var words := PackedInt64Array() # every slot's words, one after another
		for slot_words: PackedInt64Array in column.values:
			words.append_array(slot_words)
		return words
	return PackedInt64Array(column.values)


# --- For tests and readouts ---


func get_keys() -> PackedInt64Array:
	return _keys.duplicate()


func get_slot(entity: Object) -> int:
	return _slot_of.get(entity.get_instance_id(), -1) if entity else -1


func get_generation(slot: int) -> int:
	return _generations[slot] if slot >= 0 and slot < _generations.size() else -1


func is_slot_live(slot: int) -> bool:
	return slot >= 0 and slot < _ids.size() and _ids[slot] != 0


func get_slot_count() -> int:
	return _keys.size()


func get_row(slot: int) -> Dictionary:
	if not is_slot_live(slot):
		return {}
	var row := {"key": _keys[slot], "kind": _kinds[slot], "team": _teams[slot], "dead": _dead[slot] != 0,
		"position": _positions[slot], "generation": _generations[slot]}
	for column in _columns:
		if column.on():
			row[String(column.name)] = (column.values[slot] != 0) if column.type == TYPE_BOOL else column.values[slot]
	return row


# --- Internals ---


func _take_slot() -> int:
	for i in _free.size():
		var slot := _free[i]
		if _refreshed_tick - _freed_at[slot] >= _reuse_delay:
			_free.remove_at(i)
			_generations[slot] += 1
			return slot
	var slot := _keys.size()
	_keys.append(-1)
	_ids.append(0)
	_nodes.append(null)
	_positions.append(Vector3.ZERO)
	_teams.append(0)
	_dead.append(0)
	_kinds.append(Kind.OTHER)
	_generations.append(0)
	_freed_at.append(-1)
	for column in _columns:
		if column.on():
			if column.pushed:
				column.unread.append(1)
			column.values.append(_stored(column, column.default_value))
	return slot


func _free_slot(slot: int) -> void:
	_slot_of.erase(_ids[slot])
	_keys[slot] = -1
	_ids[slot] = 0
	_nodes[slot] = null
	_dead[slot] = 0
	_freed_at[slot] = _refreshed_tick
	var at := _free.bsearch(slot)
	_free.insert(at, slot)
	_live -= 1
	_version += 1


func _switched(column: Column, was_on: bool) -> void:
	if column.on() == was_on:
		return
	if column.on():
		column.values.resize(_keys.size())
		column.values.fill(_stored(column, column.default_value))
		if column.pushed:
			column.unread.resize(_keys.size())
			column.unread.fill(1)
		_stale = true
	else:
		column.values = []
		column.unread = PackedByteArray()
	_version += 1


# A value as the C++ table keeps it: a float, a Vector3, tag words (as many as a tags column holds), or a whole number (flags as 0
# or 1).
func _stored(column: Column, value: Variant) -> Variant:
	match column.type:
		TYPE_PACKED_INT64_ARRAY:
			var given: PackedInt64Array = value if value is PackedInt64Array else PackedInt64Array()
			var words := PackedInt64Array()
			words.resize(_tag_words)
			for i in mini(given.size(), _tag_words):
				words[i] = given[i]
			return words
		TYPE_FLOAT:
			return float(value)
		TYPE_VECTOR3:
			return value if value is Vector3 else Vector3.ZERO
		TYPE_BOOL:
			return 1 if bool(value) else 0
	return int(value)


static func _variant_type_of(column_type: int) -> int:
	match column_type:
		AIFactColumn.Type.NUMBER:
			return TYPE_FLOAT
		AIFactColumn.Type.TICKS, AIFactColumn.Type.ENTITY:
			return TYPE_INT
		AIFactColumn.Type.POSITION:
			return TYPE_VECTOR3
		AIFactColumn.Type.FLAG:
			return TYPE_BOOL
		AIFactColumn.Type.TAGS:
			return TYPE_PACKED_INT64_ARRAY
	return TYPE_NIL


func _index(column_name: StringName) -> int:
	for i in _columns.size():
		if _columns[i].name == column_name:
			return i
	return -1


func _find(column_name: StringName, asked_by: String) -> Column:
	var i := _index(column_name)
	if i < 0:
		push_error("EntityTable.%s: no column called \"%s\". Built-in ones: velocity, yaw, grounded, detectability; add others with add_column." % [asked_by, column_name])
		return null
	return _columns[i]
