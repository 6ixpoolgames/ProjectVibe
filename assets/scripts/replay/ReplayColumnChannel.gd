# Written by Claude (claude-opus-5-5), 2026-11-28. History: replay/CHANGELOG.md.
## Replay channel 7, "columns": each pawn's recorded values, field by field, whatever they are (step 8c of
## docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md).
##
## A field is anything marked to be recorded, from three places:
## [br]- [b]State store entries[/b] marked [code]recorded[/code] in the pawn's [TickStateComponent], named by their key
## ([code]StatusManager/Health:current[/code]). Stats that change during play are, by default ([member Stat.recorded]).
## [br]- [b]The pawn's owned tags[/b] in [member recorded_tag_categories], as one field, [code]tags[/code]: their names, sorted.
## [br]- [b]Blackboard columns[/b] marked [member AIFactColumn.recorded], named [code]blackboard/<column>[/code].
## [br]
## A field is written when it changes; a keyframe writes every field of every pawn. Field names go in the file as they first appear
## (columns can be made mid-match) and again at every keyframe, so a reader starting at any block knows them and a new field needs no
## reader code. Disk only: nothing here is sent to clients.
## [br]
## A tick's bytes: new names (u16 count; each id u16, name UTF-8), then pawns (u16 count; each replay id u32, field count u16, and per
## field its id u16, a type u8 and the value: a number as float32, an integer as s64, a Vector3 as 3 float32, a bool as u8, names as
## u16 count and UTF-8 each, anything else as put_var without objects). Reading: [code]state.pawns[replay id][/code] is
## [code]{field name: value}[/code].
## [br]
## Cost while recording: nothing per pawn per tick. The sources say when a recorded value changes (a recorded entry pushed, an owned
## tag in a recorded category gained or lost, a recorded blackboard column written), and only those pawns are read, at the next tick.
## A recorded state entry that isn't pushed, or a recorded blackboard column that fades, is read every tick for its pawn. Design: the
## proposal's "Recorded columns in replay".
class_name ReplayColumnChannel
extends ReplayChannel

const ID := 7

## Owned tags in these categories (the tag or any under it) are recorded, in the [code]tags[/code] field.
var recorded_tag_categories: Array[StringName] = [&"status", &"ai.state"]

const _NUMBER := 0
const _INTEGER := 1
const _VECTOR3 := 2
const _BOOL := 3
const _NAMES := 4
const _OTHER := 5


# What the recording keeps for one pawn.
class Watched:
	var pawn: Variant = null # untyped: a freed pawn in a typed variable is a script error
	var id := 0
	var order := 0 # its place in arrival order
	var tick_state: TickStateComponent = null
	var last := {} # field -> the value last written
	var read_every_tick := false # a recorded entry that isn't pushed, or a recorded blackboard column that fades
	var connections: Array = [] # [Signal, Callable], disconnected when it goes


var _watched: Array[Watched] = [] # in arrival order
var _by_id := {} # replay id -> Watched
var _dirty := {} # replay ids to read at the next tick
var _arrivals := 0 # how many have arrived, for each one's order
var _every_tick := 0 # how many are read every tick
var _field_ids := {} # field name -> id, for this recording
var _new_names := PackedStringArray() # names first seen since the last tick written
var _tag_recorded := {} # tag -> whether it's in a recorded category, worked out once a recording (the categories are set before it)


func _init() -> void:
	channel_id = ID
	channel_name = "columns"
	version = 1


func pawn_added(pawn: Pawn, id: int) -> void:
	var watched := Watched.new()
	watched.pawn = pawn
	watched.id = id
	watched.tick_state = _tick_state_of(pawn)
	watched.order = _arrivals
	_arrivals += 1
	if watched.tick_state:
		_connect(watched, watched.tick_state.recorded_value_pushed, _mark.bind(id))
	if pawn.owned_tags:
		_connect(watched, pawn.owned_tags.changed, _on_tag_changed.bind(id))
	if pawn.ai and pawn.ai.blackboard:
		_connect(watched, pawn.ai.blackboard.recorded_changed, _on_blackboard_changed.bind(id))
	_refresh_read_every_tick(watched)
	_watched.append(watched)
	_by_id[id] = watched
	_dirty[id] = true


func pawn_removed(_pawn: Pawn, id: int) -> void:
	var watched: Watched = _by_id.get(id)
	if watched == null:
		return
	_disconnect(watched)
	if watched.read_every_tick:
		_every_tick -= 1
	_watched.erase(watched)
	_by_id.erase(id)
	_dirty.erase(id)


func end() -> void:
	for watched in _watched:
		_disconnect(watched)
	_watched.clear()
	_by_id.clear()
	_dirty.clear()
	_every_tick = 0
	_field_ids.clear()
	_new_names.clear()
	_tag_recorded.clear()
	super()


func write_tick(tick: int, out: StreamPeerBuffer, keyframe: bool) -> void:
	if not keyframe and _every_tick == 0 and _dirty.is_empty() and _new_names.is_empty():
		out.put_u16(0) # no new field names
		out.put_u16(0) # no pawns: nothing changed, so no buffer made
		return
	# Pawns first, into a buffer of their own, since writing them can name new fields, which go before them in the file.
	var body := StreamPeerBuffer.new()
	body.put_u16(0)
	var count := 0
	for watched in _to_read(keyframe):
		if not is_instance_valid(watched.pawn):
			continue
		var now := {}
		_gather(watched.pawn, watched.tick_state, tick, now)
		var changed := {}
		for field: String in now:
			if keyframe or not watched.last.has(field) or watched.last[field] != now[field]:
				changed[field] = now[field]
				watched.last[field] = now[field]
		if changed.is_empty():
			continue
		body.put_u32(watched.id)
		body.put_u16(changed.size())
		for field: String in changed:
			body.put_u16(_field_id(field))
			_put_value(body, changed[field])
		count += 1
	_dirty.clear()
	body.seek(0)
	body.put_u16(count)
	var names: PackedStringArray = PackedStringArray(_field_ids.keys()) if keyframe else _new_names
	out.put_u16(names.size())
	for field in names:
		out.put_u16(_field_ids[field])
		out.put_utf8_string(field)
	_new_names.clear()
	out.put_data(body.data_array)


func read_tick(_tick: int, data: StreamPeerBuffer, _keyframe: bool, state: Dictionary) -> void:
	if not state.has("names"):
		state["names"] = {}
		state["pawns"] = {}
	var names: Dictionary = state.names
	for i in data.get_u16():
		var field_id := data.get_u16()
		names[field_id] = data.get_utf8_string()
	var pawns: Dictionary = state.pawns
	for i in data.get_u16():
		var id := data.get_u32()
		var record: Dictionary = pawns.get(id, {})
		for j in data.get_u16():
			var field: String = names.get(data.get_u16(), "?")
			record[field] = _get_value(data)
		pawns[id] = record


# The names and each pawn's record are changed in place by read_tick, so a copy copies them too.
func copy_state(state: Dictionary) -> Dictionary:
	if not state.has("pawns"):
		return {}
	return {"names": (state.names as Dictionary).duplicate(), "pawns": (state.pawns as Dictionary).duplicate(true)}


## The fields a pawn has now and their values: what a keyframe would write for it.
func fields_of(pawn: Pawn, tick: int) -> Dictionary:
	var fields := {}
	_gather(pawn, _tick_state_of(pawn), tick, fields)
	return fields


# --- Internals ---


# Everyone on a keyframe or while any is read every tick; else only those marked. In arrival order either way, so the bytes don't
# depend on when each was marked.
func _to_read(keyframe: bool) -> Array[Watched]:
	if keyframe or _every_tick > 0:
		if keyframe:
			return _watched
		var reading: Array[Watched] = []
		for watched in _watched:
			if watched.read_every_tick or _dirty.has(watched.id):
				reading.append(watched)
		return reading
	var marked: Array[Watched] = []
	for id: int in _dirty:
		var watched: Watched = _by_id.get(id)
		if watched:
			marked.append(watched)
	marked.sort_custom(func(a: Watched, b: Watched) -> bool: return a.order < b.order)
	return marked


func _mark(id: int) -> void:
	_dirty[id] = true


func _on_tag_changed(tag: StringName, _owned: bool, id: int) -> void:
	if _in_recorded_category(tag):
		_dirty[id] = true


func _on_blackboard_changed(id: int) -> void:
	_dirty[id] = true
	var watched: Watched = _by_id.get(id)
	if watched:
		_refresh_read_every_tick(watched) # a recorded column that fades may have been added


func _refresh_read_every_tick(watched: Watched) -> void:
	var every_tick := watched.tick_state != null and watched.tick_state.has_recorded(true)
	var table: Object = watched.pawn.ai.blackboard if is_instance_valid(watched.pawn) and watched.pawn.ai else null
	if table:
		for column in table.column_count():
			var settings: AIFactColumn = table.get_column(column)
			every_tick = every_tick or (settings.recorded and settings.fades())
	if every_tick != watched.read_every_tick:
		_every_tick += 1 if every_tick else -1
	watched.read_every_tick = every_tick


func _gather(pawn: Pawn, tick_state: TickStateComponent, tick: int, into: Dictionary) -> void:
	if tick_state:
		var values := tick_state.get_recorded_values()
		for key: String in values:
			into[key] = values[key]
	if pawn.owned_tags and not recorded_tag_categories.is_empty():
		var names := PackedStringArray()
		for tag in pawn.owned_tags.get_owned():
			if _in_recorded_category(tag):
				names.append(String(tag))
		names.sort()
		into["tags"] = names
	var table: Object = pawn.ai.blackboard if pawn.ai else null
	if table:
		for column in table.column_count():
			if table.get_column(column).recorded:
				into["blackboard/" + String(table.get_column(column).name)] = table.value_at(AIManager.BLACKBOARD_ROW, column, tick)


func _in_recorded_category(tag: StringName) -> bool:
	var known: Variant = _tag_recorded.get(tag)
	if known != null:
		return known
	var recorded := _in_categories(tag)
	_tag_recorded[tag] = recorded
	return recorded


func _in_categories(tag: StringName) -> bool:
	var text := String(tag)
	for category in recorded_tag_categories:
		if text == String(category) or text.begins_with(String(category) + "."):
			return true
	return false


static func _tick_state_of(pawn: Pawn) -> TickStateComponent:
	for child in pawn.get_children():
		if child is TickStateComponent:
			return child
	return null


func _connect(watched: Watched, source: Signal, callable: Callable) -> void:
	source.connect(callable)
	watched.connections.append([source, callable])


func _disconnect(watched: Watched) -> void:
	for connection: Array in watched.connections:
		var source: Signal = connection[0]
		if not source.is_null() and source.is_connected(connection[1]):
			source.disconnect(connection[1])
	watched.connections.clear()


func _field_id(field: String) -> int:
	if not _field_ids.has(field):
		_field_ids[field] = _field_ids.size()
		_new_names.append(field)
	return _field_ids[field]


static func _put_value(out: StreamPeerBuffer, value: Variant) -> void:
	match typeof(value):
		TYPE_FLOAT:
			out.put_u8(_NUMBER)
			out.put_float(value)
		TYPE_INT:
			out.put_u8(_INTEGER)
			out.put_64(value)
		TYPE_VECTOR3:
			out.put_u8(_VECTOR3)
			out.put_float(value.x)
			out.put_float(value.y)
			out.put_float(value.z)
		TYPE_BOOL:
			out.put_u8(_BOOL)
			out.put_u8(1 if value else 0)
		TYPE_PACKED_STRING_ARRAY:
			out.put_u8(_NAMES)
			out.put_u16((value as PackedStringArray).size())
			for text: String in value:
				out.put_utf8_string(text)
		TYPE_OBJECT:
			out.put_u8(_OTHER)
			out.put_var(null) # never an object in a file
		_:
			out.put_u8(_OTHER)
			out.put_var(value, false)


static func _get_value(data: StreamPeerBuffer) -> Variant:
	match data.get_u8():
		_NUMBER:
			return data.get_float()
		_INTEGER:
			return data.get_64()
		_VECTOR3:
			return Vector3(data.get_float(), data.get_float(), data.get_float())
		_BOOL:
			return data.get_u8() != 0
		_NAMES:
			var names := PackedStringArray()
			for i in data.get_u16():
				names.append(data.get_utf8_string())
			return names
	return data.get_var(false)
