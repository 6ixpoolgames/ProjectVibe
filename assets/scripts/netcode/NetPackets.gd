# Written by Claude (claude-opus-5-5), 2026-11-04. History: netcode/CHANGELOG.md.
## What goes on the wire (netcode spec section 11): packet types, and how one value is turned into bytes and back.
##
## Every value starts with a one-byte tag saying how it's stored (a position at 1 mm is 3 bytes per axis, an angle_u16 is 2), and a
## value reads back exactly as the sender rounded it. Never trust these bytes: [method read_value] returns [constant BAD] for anything
## truncated or unknown, objects are never decoded, and positions clamp at about +/- 8.3 km.
## [br]Twin: NetCodec in C++ ([code]native/src/net_codec.cpp[/code]) writes and reads inputs and snapshots with the same bytes; this is
## the fallback and handles every other packet. A format change goes in both (tests/net_codec_selftest compares them).
## Design: netcode spec 11.
class_name NetPackets
extends RefCounted

## Bump when the wire format changes; part of the handshake's content hash. Twin: net_codec.cpp has its own copy, so bump both.
const PROTOCOL_VERSION := 8

## Packet types, the first byte of every packet. New types go at the end, so numbers don't move. ACK says which snapshot parts a client read.
## MATCH_STATE: the server's match start (loading, countdown, begun) or a hold in play (busy, waiting for players) for its clients;
## LOADED: a client, while the server is held, saying how many entities it has built (the loading barrier).
enum Type { HELLO = 1, WELCOME, REFUSED, PING, PONG, SPAWN, DESPAWN, INPUT, SNAPSHOT, WORLD_MESSAGE, OWNER_CHANGED, CLIENT_MESSAGE, ACK, VIEW, MATCH_STATE, LOADED }
## MATCH_STATE's states: play has begun or runs again (or there's no loading phase), the world is loading, counting down; held in play
## because the server is overloaded, or because players are still building what they were sent ([OverloadGuard]).
enum MatchStatus { BEGUN = 0, LOADING = 1, COUNTDOWN = 2, BUSY = 3, WAITING_FOR_PLAYERS = 4 }
## The types sent unreliably (NetDebugModule reads it too); everything else goes reliably.
const UNRELIABLE_TYPES: Array[int] = [Type.INPUT, Type.SNAPSHOT, Type.PING, Type.PONG, Type.ACK, Type.VIEW]


## True if packets of this type go unreliably ([constant UNRELIABLE_TYPES]).
static func is_unreliable(type: int) -> bool:
	return UNRELIABLE_TYPES.has(type)


## What [method read_value] returns for a broken packet. Stop reading when you see it.
const BAD := &"__net_bad_packet__"
## The most values one list can hold: its count is one byte.
const MAX_LIST_SIZE := 255
## The largest number 3 bytes hold, signed: about 8.3 km at 1 mm.
const INT24_LIMIT := 8388607
## Items per entity in [method write_world]'s list: id, state values and encodings, sync values and encodings, input values and encodings, custom values.
const WORLD_ENTRY_SIZE := 8

## The one-byte tag before every value. New tags go at the end, so numbers don't move. An int takes the smallest tag that holds it.
enum Tag { MISSING = 0, VECTOR3_MM, VECTOR3_CM, VECTOR2_MM, ANGLE_U16, ANGLE_BYTE, FLOAT32, BOOL_FALSE, BOOL_TRUE, INT32, INT64, OTHER, INT8, INT16, RECORDS, RECORD_PATCH, VECTOR3I_8, VECTOR3I_16 }


## An empty buffer to write a packet into.
static func new_buffer() -> StreamPeerBuffer:
	var buffer := StreamPeerBuffer.new()
	return buffer


## A buffer that reads these bytes from the start.
static func reader(bytes: PackedByteArray) -> StreamPeerBuffer:
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = bytes
	return buffer


## True if at least this many bytes are left to read.
static func has_bytes(buffer: StreamPeerBuffer, count: int) -> bool:
	return buffer.get_available_bytes() >= count


# --- One value -------------------------------------------------------------------------------------

## Writes a value using its encoding. TickStateComponent.MISSING becomes a one-byte "nothing here".
static func write_value(buffer: StreamPeerBuffer, value: Variant, encoding: StringName) -> void:
	if is_same(value, TickStateComponent.MISSING) or value == null:
		buffer.put_u8(Tag.MISSING)
		return
	var used := StateEncoding.resolve(encoding, value)
	match used:
		StateEncoding.VECTOR3_MM:
			if value is Vector3:
				_put_vector3(buffer, Tag.VECTOR3_MM, value, StateEncoding.MM)
				return
		StateEncoding.VECTOR3_CM:
			if value is Vector3:
				_put_vector3(buffer, Tag.VECTOR3_CM, value, StateEncoding.CM)
				return
		StateEncoding.VECTOR2_MM:
			if value is Vector2:
				buffer.put_u8(Tag.VECTOR2_MM)
				_put_int24(buffer, roundi(value.x / StateEncoding.MM))
				_put_int24(buffer, roundi(value.y / StateEncoding.MM))
				return
		StateEncoding.ANGLE_U16:
			if value is float:
				buffer.put_u8(Tag.ANGLE_U16)
				buffer.put_16(_wrap_steps(roundi(wrapf(value, -PI, PI) / StateEncoding.U16_STEP), 32768))
				return
		StateEncoding.ANGLE_BYTE:
			if value is float:
				buffer.put_u8(Tag.ANGLE_BYTE)
				buffer.put_8(_wrap_steps(roundi(wrapf(value, -PI, PI) / StateEncoding.BYTE_STEP), 128))
				return
		StateEncoding.FLOAT:
			if value is float:
				buffer.put_u8(Tag.FLOAT32)
				buffer.put_float(value)
				return
	_write_plain(buffer, value)


## Reads one value, or returns BAD. Vectors and angles come back exactly as StateEncoding.quantize would round them.
static func read_value(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return BAD
	var tag := buffer.get_u8()
	match tag:
		Tag.MISSING:
			return TickStateComponent.MISSING
		Tag.VECTOR3_MM:
			return _get_vector3(buffer, StateEncoding.MM, StateEncoding.VECTOR3_MM)
		Tag.VECTOR3_CM:
			return _get_vector3(buffer, StateEncoding.CM, StateEncoding.VECTOR3_CM)
		Tag.VECTOR2_MM:
			if not has_bytes(buffer, 6):
				return BAD
			var x := _get_int24(buffer) * StateEncoding.MM
			var y := _get_int24(buffer) * StateEncoding.MM
			return StateEncoding.quantize(Vector2(x, y), StateEncoding.VECTOR2_MM)
		Tag.ANGLE_U16:
			if not has_bytes(buffer, 2):
				return BAD
			return StateEncoding.as_float32(buffer.get_16() * StateEncoding.U16_STEP)
		Tag.ANGLE_BYTE:
			if not has_bytes(buffer, 1):
				return BAD
			return StateEncoding.as_float32(buffer.get_8() * StateEncoding.BYTE_STEP)
		Tag.FLOAT32:
			if not has_bytes(buffer, 4):
				return BAD
			return float(buffer.get_float())
		Tag.BOOL_FALSE:
			return false
		Tag.BOOL_TRUE:
			return true
		Tag.INT8:
			if not has_bytes(buffer, 1):
				return BAD
			return buffer.get_8()
		Tag.INT16:
			if not has_bytes(buffer, 2):
				return BAD
			return buffer.get_16()
		Tag.INT32:
			if not has_bytes(buffer, 4):
				return BAD
			return buffer.get_32()
		Tag.INT64:
			if not has_bytes(buffer, 8):
				return BAD
			return buffer.get_64()
		Tag.VECTOR3I_8:
			if not has_bytes(buffer, 3):
				return BAD
			return Vector3i(buffer.get_8(), buffer.get_8(), buffer.get_8())
		Tag.VECTOR3I_16:
			if not has_bytes(buffer, 6):
				return BAD
			return Vector3i(buffer.get_16(), buffer.get_16(), buffer.get_16())
		Tag.RECORDS:
			return _read_nested(buffer, false)
		Tag.RECORD_PATCH:
			return _read_nested(buffer, true)
		Tag.OTHER:
			# get_var refuses to build objects when allow_objects is false, so this can't run anything. It does allocate
			# whatever length the packet claims, so that's checked first: a forged length could ask for gigabytes.
			if not has_bytes(buffer, 4):
				return BAD
			var start := buffer.get_position()
			var claimed := buffer.get_32()
			buffer.seek(start)
			if claimed < 0 or not has_bytes(buffer, 4 + claimed):
				return BAD
			return buffer.get_var(false)
	return BAD


# --- A list of values ------------------------------------------------------------------------------

## Writes a count, then each value with its encoding. values and encodings must be the same size.
static func write_list(buffer: StreamPeerBuffer, values: Array, encodings: Array) -> void:
	var count := mini(values.size(), MAX_LIST_SIZE)
	buffer.put_u8(count)
	for i in count:
		var encoding: StringName = encodings[i] if i < encodings.size() else StateEncoding.AUTO
		write_value(buffer, values[i], encoding)


## Reads a list. Returns null if the packet is broken.
static func read_list(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return null
	var count := buffer.get_u8()
	var values: Array = []
	values.resize(count)
	for i in count:
		var value: Variant = read_value(buffer)
		if is_same(value, BAD):
			return null
		values[i] = value
	return values


# --- A snapshot's entities -------------------------------------------------------------------------

## A snapshot's entities as bytes, from a flat list of [constant WORLD_ENTRY_SIZE] items per entity. Twin: NetCodec does the same in C++, same bytes.
static func write_world(entries: Array) -> PackedByteArray:
	var world := new_buffer()
	for at in range(0, entries.size() - WORLD_ENTRY_SIZE + 1, WORLD_ENTRY_SIZE):
		world.put_u32(entries[at])
		write_list(world, entries[at + 1], entries[at + 2])
		write_list(world, entries[at + 3], entries[at + 4])
		write_list(world, entries[at + 5], entries[at + 6])
		write_list(world, entries[at + 7], [])
	return world.data_array


## Reads count entities written by [method write_world]: [id, state, sync, input, custom] each. Null if the packet is broken.
static func read_world(buffer: StreamPeerBuffer, count: int) -> Variant:
	var parsed: Array = []
	for i in count:
		if not has_bytes(buffer, 4):
			return null
		var entity_id := buffer.get_u32()
		var state_values: Variant = read_list(buffer)
		var sync_values: Variant = read_list(buffer)
		var input_values: Variant = read_list(buffer)
		var custom_values: Variant = read_list(buffer)
		if state_values == null or sync_values == null or input_values == null or custom_values == null:
			return null
		parsed.append([entity_id, state_values, sync_values, input_values, custom_values])
	return parsed


# --- Internals -------------------------------------------------------------------------------------

static func _write_plain(buffer: StreamPeerBuffer, value: Variant) -> void:
	match typeof(value):
		TYPE_BOOL:
			buffer.put_u8(Tag.BOOL_TRUE if value else Tag.BOOL_FALSE)
		TYPE_INT:
			# 1 or 2 bytes for small ints. Most networked ints (held actions, counters, small ids) fit in one.
			if value >= -128 and value <= 127:
				buffer.put_u8(Tag.INT8)
				buffer.put_8(value)
			elif value >= -32768 and value <= 32767:
				buffer.put_u8(Tag.INT16)
				buffer.put_16(value)
			elif value >= -2147483648 and value <= 2147483647:
				buffer.put_u8(Tag.INT32)
				buffer.put_32(value)
			else:
				buffer.put_u8(Tag.INT64)
				buffer.put_64(value)
		TYPE_FLOAT:
			buffer.put_u8(Tag.FLOAT32)
			buffer.put_float(value)
		TYPE_OBJECT:
			buffer.put_u8(Tag.MISSING) # objects never go over the wire
		TYPE_VECTOR3I:
			# 1 or 2 bytes an axis: how a vector's change from the baseline goes in a delta (in steps of its encoding).
			var v: Vector3i = value
			var biggest := maxi(maxi(absi(v.x), absi(v.y)), absi(v.z))
			if biggest <= 127:
				buffer.put_u8(Tag.VECTOR3I_8)
				buffer.put_8(v.x)
				buffer.put_8(v.y)
				buffer.put_8(v.z)
			elif biggest <= 32767:
				buffer.put_u8(Tag.VECTOR3I_16)
				buffer.put_16(v.x)
				buffer.put_16(v.y)
				buffer.put_16(v.z)
			else:
				buffer.put_u8(Tag.OTHER)
				buffer.put_var(value, false)
		TYPE_ARRAY:
			# A record section or its patch (the ability section) in its own compact layout; any other list as Godot encodes it.
			if _fits_patch(value):
				_write_patch(buffer, value)
			elif _fits_section(value):
				buffer.put_u8(Tag.RECORDS)
				buffer.put_u8((value as Array).size())
				for record: Array in value:
					_write_record(buffer, record)
			else:
				buffer.put_u8(Tag.OTHER)
				buffer.put_var(value, false)
		_:
			buffer.put_u8(Tag.OTHER)
			buffer.put_var(value, false)


# --- Record sections (the ability section) ---
# A section: a count, then each record: its value count, its name and source as short strings, its origin as an int, then each field as
# write_value with AUTO (already rounded by its encoding when it was recorded). A patch (NetDeltas.record_patch): changed records
# by their index in the baseline, with the field mask and the changed values; added records whole; removed records by index. Counts and
# indices are one byte, so a section of more than 255 records, a record of more than 255 values or a name over 255 bytes goes as OTHER.
# Twin of NetCodec's write_records and read_records.


static func _fits_record(record: Variant) -> bool:
	if typeof(record) != TYPE_ARRAY:
		return false
	var r: Array = record
	return r.size() >= 3 and r.size() <= 255 and typeof(r[0]) == TYPE_STRING and typeof(r[1]) == TYPE_INT \
		and typeof(r[2]) == TYPE_STRING_NAME and (r[0] as String).to_utf8_buffer().size() <= 255 and String(r[2]).to_utf8_buffer().size() <= 255


static func _fits_section(value: Array) -> bool:
	if value.is_empty() or value.size() > 255:
		return false
	for record: Variant in value:
		if not _fits_record(record):
			return false
	return true


static func _fits_patch(value: Array) -> bool:
	if value.size() != 4 or typeof(value[0]) != TYPE_STRING_NAME or value[0] != &"~p":
		return false
	for k in range(1, 4):
		if typeof(value[k]) != TYPE_ARRAY or (value[k] as Array).size() > 255:
			return false
	for entry: Variant in value[1]:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() < 2 or (entry as Array).size() > 257 or typeof(entry[0]) != TYPE_INT \
				or entry[0] < 0 or entry[0] > 255 or typeof(entry[1]) != TYPE_INT:
			return false
	for record: Variant in value[2]:
		if not _fits_record(record):
			return false
	for index: Variant in value[3]:
		if typeof(index) != TYPE_INT or index < 0 or index > 255:
			return false
	return true


static func _put_short_string(buffer: StreamPeerBuffer, text: String) -> void:
	var bytes := text.to_utf8_buffer()
	buffer.put_u8(bytes.size())
	buffer.put_data(bytes)


static func _get_short_string(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return BAD
	var size := buffer.get_u8()
	if not has_bytes(buffer, size):
		return BAD
	return buffer.get_data(size)[1].get_string_from_utf8() if size > 0 else ""


static func _write_record(buffer: StreamPeerBuffer, record: Array) -> void:
	buffer.put_u8(record.size())
	_put_short_string(buffer, record[0])
	_write_plain(buffer, record[1])
	_put_short_string(buffer, String(record[2]))
	for k in range(3, record.size()):
		write_value(buffer, record[k], StateEncoding.AUTO)


static func _read_record(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return BAD
	var size := buffer.get_u8()
	if size < 3:
		return BAD
	var record_name: Variant = _get_short_string(buffer)
	var origin: Variant = read_value(buffer)
	var source: Variant = _get_short_string(buffer)
	if is_same(record_name, BAD) or not (origin is int) or is_same(source, BAD):
		return BAD
	var record: Array = [record_name, origin, StringName(source)]
	for k in range(3, size):
		var value: Variant = read_value(buffer)
		if is_same(value, BAD):
			return BAD
		record.append(value)
	return record


static func _write_patch(buffer: StreamPeerBuffer, patch: Array) -> void:
	buffer.put_u8(Tag.RECORD_PATCH)
	buffer.put_u8((patch[1] as Array).size())
	for entry: Array in patch[1]:
		buffer.put_u8(entry[0])
		_write_plain(buffer, entry[1])
		buffer.put_u8(entry.size() - 2)
		for k in range(2, entry.size()):
			write_value(buffer, entry[k], StateEncoding.AUTO)
	buffer.put_u8((patch[2] as Array).size())
	for record: Array in patch[2]:
		_write_record(buffer, record)
	buffer.put_u8((patch[3] as Array).size())
	for index: int in patch[3]:
		buffer.put_u8(index)


# A record section or patch, never inside another: their fields are read with read_value, so a packet nesting them over and over
# would recurse until the stack ran out (a client could crash the server with one input packet). Inside one, both are refused.
static var _reading_records := false


static func _read_nested(buffer: StreamPeerBuffer, patch: bool) -> Variant:
	if _reading_records:
		return BAD
	_reading_records = true
	var value: Variant = _read_patch(buffer) if patch else _read_records(buffer)
	_reading_records = false
	return value


static func _read_records(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return BAD
	var out: Array = []
	for i in buffer.get_u8():
		var record: Variant = _read_record(buffer)
		if is_same(record, BAD):
			return BAD
		out.append(record)
	return out


static func _read_patch(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 1):
		return BAD
	var changed: Array = []
	for i in buffer.get_u8():
		if not has_bytes(buffer, 1):
			return BAD
		var entry: Array = [buffer.get_u8()]
		var mask: Variant = read_value(buffer)
		if not (mask is int) or not has_bytes(buffer, 1):
			return BAD
		entry.append(mask)
		for k in buffer.get_u8():
			var value: Variant = read_value(buffer)
			if is_same(value, BAD):
				return BAD
			entry.append(value)
		changed.append(entry)
	var added: Variant = _read_records(buffer)
	if is_same(added, BAD) or not has_bytes(buffer, 1):
		return BAD
	var removed: Array = []
	var count := buffer.get_u8()
	if not has_bytes(buffer, count):
		return BAD
	for i in count:
		removed.append(buffer.get_u8())
	return [&"~p", changed, added, removed]


# An angle at the very end of its range needs one step more than the bytes hold; it's the same direction as the other end, so it wraps.
static func _wrap_steps(steps: int, half_range: int) -> int:
	return steps - 2 * half_range if steps >= half_range else steps


static func _put_vector3(buffer: StreamPeerBuffer, tag: int, value: Vector3, step: float) -> void:
	buffer.put_u8(tag)
	_put_int24(buffer, roundi(value.x / step))
	_put_int24(buffer, roundi(value.y / step))
	_put_int24(buffer, roundi(value.z / step))


# Rounded again on arrival, because engine vectors store 32 bits: gives the very same number the sender rounded to.
static func _get_vector3(buffer: StreamPeerBuffer, step: float, encoding: StringName) -> Variant:
	if not has_bytes(buffer, 9):
		return BAD
	var x := _get_int24(buffer) * step
	var y := _get_int24(buffer) * step
	var z := _get_int24(buffer) * step
	return StateEncoding.quantize(Vector3(x, y, z), encoding)


static func _put_int24(buffer: StreamPeerBuffer, value: int) -> void:
	var clamped := clampi(value, -INT24_LIMIT, INT24_LIMIT)
	buffer.put_u8(clamped & 0xFF)
	buffer.put_u8((clamped >> 8) & 0xFF)
	buffer.put_u8((clamped >> 16) & 0xFF)


static func _get_int24(buffer: StreamPeerBuffer) -> int:
	var low := buffer.get_u8()
	var middle := buffer.get_u8()
	var high := buffer.get_u8()
	var value := low | (middle << 8) | (high << 16)
	return value - (1 << 24) if value >= (1 << 23) else value
