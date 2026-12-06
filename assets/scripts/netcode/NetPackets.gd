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
const PROTOCOL_VERSION := 14

## Packet types, the first byte of every packet. New types go at the end, so numbers don't move. ACK says which snapshot parts a client read.
## MATCH_STATE: the server's match start (loading, countdown, begun) or a hold in play (busy, waiting for players) for its clients;
## LOADED: a client, while the server is held, saying how many entities it has built (the loading barrier).
## PACKED: a packet packed by the game's own compression ([method pack_part]): snapshot parts from a server, inputs from a client. The
## receiver unpacks it first; the packet inside keeps its own type byte.
enum Type { HELLO = 1, WELCOME, REFUSED, PING, PONG, SPAWN, DESPAWN, INPUT, SNAPSHOT, WORLD_MESSAGE, OWNER_CHANGED, CLIENT_MESSAGE, ACK, VIEW, MATCH_STATE, LOADED, PACKED }
## MATCH_STATE's states: play has begun or runs again (or there's no loading phase), the world is loading, counting down; held in play
## because the server is overloaded, or because players are still building what they were sent ([OverloadGuard]).
enum MatchStatus { BEGUN = 0, LOADING = 1, COUNTDOWN = 2, BUSY = 3, WAITING_FOR_PLAYERS = 4 }
## The types sent unreliably (NetDebugModule reads it too); everything else goes reliably. PACKED is: only snapshot parts and inputs
## are packed.
const UNRELIABLE_TYPES: Array[int] = [Type.INPUT, Type.SNAPSHOT, Type.PING, Type.PONG, Type.ACK, Type.VIEW, Type.PACKED]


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
## An entity's id with this bit set in [method write_world]'s list means its state list is a delta (NetworkSession.DELTA_ID_BIT).
const DELTA_ID_BIT := 1 << 31
## The most change masks a delta's state holds: a list holds at most 255 values, 30 entries to a mask (NetDeltas.MASK_BITS).
const MAX_DELTA_MASKS := 9
# In a delta's mask-count byte: its baseline is another entity's (a Vector2i ticks back), whose id follows the ticks back.
const _FROM_OTHER := 128
# In a delta's mask-count byte: its own ticks back follows. Without it (and without _FROM_OTHER), it's the part's common ticks back.
const _OWN_BACK := 64
# An entity's flags, the low 4 bits of its first varint: a delta, and which of its side lists follow (an empty one isn't written).
const _HAS_DELTA := 1
const _HAS_SYNC := 2
const _HAS_INPUT := 4
const _HAS_CUSTOM := 8

## The one-byte tag before every value. New tags go at the end, so numbers don't move. An int takes the smallest tag that holds it.
## VECTOR3I_CM_8 and VECTOR3I_CM_16: a millimetre vector's change in centimetre steps ([constant StateEncoding.DRAWN_CM]), read back
## as millimetre steps (ten times).
enum Tag { MISSING = 0, VECTOR3_MM, VECTOR3_CM, VECTOR2_MM, ANGLE_U16, ANGLE_BYTE, FLOAT32, BOOL_FALSE, BOOL_TRUE, INT32, INT64, OTHER, INT8, INT16, RECORDS, RECORD_PATCH, VECTOR3I_8, VECTOR3I_16, INT_ARRAY_PATCH, INT_ARRAY, VECTOR3I_CM_8, VECTOR3I_CM_16 }


## An empty buffer to write a packet into.
static func new_buffer() -> StreamPeerBuffer:
	var buffer := StreamPeerBuffer.new()
	return buffer


# --- The game's own compression of snapshot parts (twin of native/src/net_pack.cpp) ---------------------------------------------------
# An adaptive binary range coder (the LZMA kind) over a bit tree of each byte, in 4 contexts by the previous byte's top 2 bits, adapting
# fast at first. A part is packed on its own (packets are unreliable). Packed: [PACKED][raw length, u16 LE][coded part].

## The longest packet packed or unpacked: a server unpacks what clients send, so a short packet can't make it build a large one.
const PACK_MAX_RAW := 8192
const _PACK_MAX_OVERRUN := 4
const _PACK_PROBABILITY_BITS := 12
const _PACK_LOWEST := 31
const _PACK_HIGHEST := 4096 - 31
const _PACK_TOP := 1 << 24
const _U32 := 0xFFFFFFFF


## A snapshot part packed: the packed packet, or an empty array when packing wouldn't make it smaller (send it raw). The C++ library's
## NetCodec.pack_part when it's there, else the GDScript twin (slow: a backup).
static func pack_part(raw: PackedByteArray) -> PackedByteArray:
	if ClassDB.class_exists(&"NetCodec"):
		return ClassDB.class_call_static(&"NetCodec", &"pack_part", raw)
	return pack_part_gd(raw)


## A packed part unpacked back to the raw part; an empty array for a packet that isn't a well-formed packed part.
static func unpack_part(packed: PackedByteArray) -> PackedByteArray:
	if ClassDB.class_exists(&"NetCodec"):
		return ClassDB.class_call_static(&"NetCodec", &"unpack_part", packed)
	return unpack_part_gd(packed)


## [method pack_part] in GDScript: the twin of net_pack.cpp's pack.
static func pack_part_gd(raw: PackedByteArray) -> PackedByteArray:
	var size := raw.size()
	if size == 0 or size > PACK_MAX_RAW:
		return PackedByteArray()
	var out := PackedByteArray([Type.PACKED, size & 0xFF, size >> 8])
	var model := _pack_model()
	var probability: PackedInt32Array = model[0]
	var seen: PackedByteArray = model[1]
	var low := 0
	var range_ := _U32
	var cache := 0
	var cache_size := 1
	var previous := 0
	for i in size:
		var context := (previous >> 6) * 256
		var byte := raw[i]
		var node := 1
		for k in range(7, -1, -1):
			var value := (byte >> k) & 1
			var bound := (range_ >> _PACK_PROBABILITY_BITS) * probability[context + node]
			if value == 0:
				range_ = bound
			else:
				low += bound
				range_ -= bound
			while range_ < _PACK_TOP:
				range_ = (range_ << 8) & _U32
				# shift_low
				if (low & _U32) < 0xFF000000 or (low >> 32) != 0:
					var carry := (low >> 32) & 0xFF
					var temp := cache
					while true:
						out.append((temp + carry) & 0xFF)
						temp = 0xFF
						cache_size -= 1
						if cache_size == 0:
							break
					cache = ((low & _U32) >> 24) & 0xFF
				cache_size += 1
				low = ((low & _U32) << 8) & _U32
			_pack_learn(probability, seen, context + node, value)
			node = (node << 1) | value
		previous = byte
	for i in 5:
		if (low & _U32) < 0xFF000000 or (low >> 32) != 0:
			var carry := (low >> 32) & 0xFF
			var temp := cache
			while true:
				out.append((temp + carry) & 0xFF)
				temp = 0xFF
				cache_size -= 1
				if cache_size == 0:
					break
			cache = ((low & _U32) >> 24) & 0xFF
		cache_size += 1
		low = ((low & _U32) << 8) & _U32
	if out.size() >= size:
		return PackedByteArray()
	return out


## [method unpack_part] in GDScript: the twin of net_pack.cpp's unpack.
static func unpack_part_gd(packed: PackedByteArray) -> PackedByteArray:
	if packed.size() < 3 or packed[0] != Type.PACKED:
		return PackedByteArray()
	var length := packed[1] | (packed[2] << 8)
	if length == 0 or length > PACK_MAX_RAW:
		return PackedByteArray()
	var model := _pack_model()
	var probability: PackedInt32Array = model[0]
	var seen: PackedByteArray = model[1]
	var at := 3
	var code := 0
	var range_ := _U32
	for i in 5:
		code = ((code << 8) | (packed[at] if at < packed.size() else 0)) & _U32
		at += 1
	# How far it may read past the end before it's refused (net_pack.cpp's MAX_OVERRUN): a well-formed part needs none.
	var out := PackedByteArray()
	out.resize(length)
	var previous := 0
	for i in length:
		var context := (previous >> 6) * 256
		var node := 1
		for k in 8:
			var bound := (range_ >> _PACK_PROBABILITY_BITS) * probability[context + node]
			var value := 0
			if code < bound:
				range_ = bound
			else:
				code -= bound
				range_ -= bound
				value = 1
			while range_ < _PACK_TOP:
				range_ = (range_ << 8) & _U32
				code = ((code << 8) | (packed[at] if at < packed.size() else 0)) & _U32
				at += 1
			_pack_learn(probability, seen, context + node, value)
			node = (node << 1) | value
		if at - packed.size() > _PACK_MAX_OVERRUN:
			return PackedByteArray()
		out[i] = node & 0xFF
		previous = node & 0xFF
	return out


# A fresh model: [a probability of a 0 bit (of 4096) for each context and node, how often each was updated (to 4)].
static func _pack_model() -> Array:
	var probability := PackedInt32Array()
	probability.resize(4 * 256)
	probability.fill(1 << (_PACK_PROBABILITY_BITS - 1))
	var seen := PackedByteArray()
	seen.resize(4 * 256)
	return [probability, seen]


static func _pack_learn(probability: PackedInt32Array, seen: PackedByteArray, at: int, value: int) -> void:
	var n := seen[at]
	var shift := mini(1 + n, 5)
	if n < 4:
		seen[at] = n + 1
	var p := probability[at]
	if value == 0:
		p += ((1 << _PACK_PROBABILITY_BITS) - p) >> shift
	else:
		p -= p >> shift
	probability[at] = clampi(p, _PACK_LOWEST, _PACK_HIGHEST)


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
		StateEncoding.DRAWN_CM:
			if value is Vector3 and NetDeltas._in_step_range(value, StateEncoding.CM):
				# Rounded as its changes are (NetDeltas._steps_of: halves up), not as vector3_cm's own (halves away from zero): a
				# millimetre value is often an exact half centimetre, and the two would leave the client a centimetre off.
				buffer.put_u8(Tag.VECTOR3_CM)
				_put_int24(buffer, NetDeltas._steps_of(value.x, StateEncoding.CM))
				_put_int24(buffer, NetDeltas._steps_of(value.y, StateEncoding.CM))
				_put_int24(buffer, NetDeltas._steps_of(value.z, StateEncoding.CM))
				return
			if value is Vector3:
				_put_vector3(buffer, Tag.VECTOR3_CM, value, StateEncoding.CM)
				return
			if value is Vector3i: # a change in centimetre steps (NetDeltas.delta_state_lists keeps it within 16 bits an axis)
				var v: Vector3i = value
				var small := maxi(maxi(absi(v.x), absi(v.y)), absi(v.z)) <= 127
				buffer.put_u8(Tag.VECTOR3I_CM_8 if small else Tag.VECTOR3I_CM_16)
				for axis in [v.x, v.y, v.z]:
					if small:
						buffer.put_8(axis)
					else:
						buffer.put_16(axis)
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
		Tag.VECTOR3I_CM_8: # centimetre steps, read as millimetre steps
			if not has_bytes(buffer, 3):
				return BAD
			return Vector3i(buffer.get_8(), buffer.get_8(), buffer.get_8()) * 10
		Tag.VECTOR3I_CM_16:
			if not has_bytes(buffer, 6):
				return BAD
			return Vector3i(buffer.get_16(), buffer.get_16(), buffer.get_16()) * 10
		Tag.RECORDS:
			return _read_nested(buffer, false)
		Tag.RECORD_PATCH:
			return _read_nested(buffer, true)
		Tag.INT_ARRAY_PATCH:
			return _read_int_patch(buffer)
		Tag.INT_ARRAY:
			return _read_int_array(buffer)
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

## A snapshot's entities as bytes, from a flat list of [constant WORLD_ENTRY_SIZE] items per entity, in ascending id order (empty if
## not). Twin: NetCodec does the same in C++, same bytes.
## [br]Each entity: a varint of its id's gap from the entity before it (from 0 for the first) shifted left 4 with its flags (a delta;
## a sync, input or custom list follows), then its state (a delta's in [method _write_delta_state]'s layout, a full one as a list),
## then each side list that isn't empty. A delta whose ticks back is [param common_back] leaves it out: the part's header says it once
## (Quake 3's and Tribes' snapshot headers). Most entities change a value or two and have no side lists, so this framing is 3 or 4
## bytes where a 4-byte id, four list counts and a tagged tick and mask were 12.
static func write_world(entries: Array, common_back := 0) -> PackedByteArray:
	var world := new_buffer()
	var previous := 0
	for at in range(0, entries.size() - WORLD_ENTRY_SIZE + 1, WORLD_ENTRY_SIZE):
		var id: int = entries[at]
		var sync: Array = entries[at + 3]
		var input: Array = entries[at + 5]
		var custom: Array = entries[at + 7]
		var delta := (id & DELTA_ID_BIT) != 0
		var flags := (_HAS_DELTA if delta else 0) | (_HAS_SYNC if not sync.is_empty() else 0) \
			| (_HAS_INPUT if not input.is_empty() else 0) | (_HAS_CUSTOM if not custom.is_empty() else 0)
		var raw := id & 0x7FFFFFFF
		if raw < previous:
			return PackedByteArray()
		put_varint(world, ((raw - previous) << 4) | flags)
		previous = raw
		if delta:
			_write_delta_state(world, entries[at + 1], entries[at + 2], common_back)
		else:
			write_list(world, entries[at + 1], entries[at + 2])
		if not sync.is_empty():
			write_list(world, sync, entries[at + 4])
		if not input.is_empty():
			write_list(world, input, entries[at + 6])
		if not custom.is_empty():
			write_list(world, custom, [])
	return world.data_array


# A delta's state ([ticks back, masks..., changed values], NetDeltas.delta_state_lists): how many masks (a byte), the ticks back
# unless it's common_back (the count's _OWN_BACK bit), each mask as a varint (untagged: the reader knows they're ints), then the
# values. A mask count of 0 means a plain list follows, for a list that isn't that shape. Ticks back as a Vector2i (ticks back,
# entity id) is a delta from another entity's baseline (NetworkSession.deltas_from_like_entities): the count's top bit set, and the
# ticks back and the entity's id follow.
static func _write_delta_state(buffer: StreamPeerBuffer, values: Array, encodings: Array, common_back := 0) -> void:
	var masks := _delta_mask_count(values)
	var from_other := masks > 0 and values[0] is Vector2i
	var own_back: bool = masks > 0 and not from_other and (common_back <= 0 or values[0] != common_back) # 0: no common one
	buffer.put_u8(masks | (_FROM_OTHER if from_other else 0) | (_OWN_BACK if own_back else 0))
	if masks == 0:
		write_list(buffer, values, encodings)
		return
	if from_other:
		put_varint(buffer, values[0].x)
		put_varint(buffer, values[0].y)
	elif own_back:
		put_varint(buffer, values[0])
	for m in masks:
		put_varint(buffer, values[1 + m])
	for k in range(1 + masks, values.size()):
		write_value(buffer, values[k], encodings[k] if k < encodings.size() else StateEncoding.AUTO)


# How many masks a delta's state list holds, or 0 if it isn't that shape. The list doesn't say: it's the m for which 1 + m + the bits
# set in the first m masks is the list's size. The smallest such m is the right one, as a longer guess counts at least one more item.
static func _delta_mask_count(values: Array) -> int:
	if values.size() < 2 or values.size() > MAX_LIST_SIZE:
		return 0
	var back: Variant = values[0]
	if not ((typeof(back) == TYPE_INT and back >= 0) or (back is Vector2i and back.x >= 0 and back.y >= 0)):
		return 0
	var changed := 0
	for m in range(1, mini(MAX_DELTA_MASKS, values.size() - 1) + 1):
		var mask: Variant = values[m]
		if typeof(mask) != TYPE_INT or mask < 0 or mask >= 1 << NetDeltas.MASK_BITS:
			return 0
		changed += _bit_count(mask)
		if 1 + m + changed == values.size():
			return m
	return 0


static func _read_delta_state(buffer: StreamPeerBuffer, common_back := 0) -> Variant:
	if not has_bytes(buffer, 1):
		return null
	var count_byte := buffer.get_u8()
	if count_byte == 0:
		return read_list(buffer)
	var masks := count_byte & ~(_FROM_OTHER | _OWN_BACK)
	if masks == 0 or masks > MAX_DELTA_MASKS or (count_byte & _FROM_OTHER and count_byte & _OWN_BACK):
		return null
	var ticks_back := common_back
	if count_byte & (_FROM_OTHER | _OWN_BACK):
		ticks_back = get_varint(buffer)
	elif common_back < 1:
		return null # no common ticks back in this part: a delta carries its own
	if ticks_back < 0 or ticks_back > 0x7FFFFFFF:
		return null
	var values: Array = [ticks_back]
	if count_byte & _FROM_OTHER:
		var other := get_varint(buffer)
		if other < 0 or other > 0x7FFFFFFF:
			return null
		values[0] = Vector2i(ticks_back, other)
	var changed := 0
	for m in masks:
		var mask := get_varint(buffer)
		if mask < 0 or mask >= 1 << NetDeltas.MASK_BITS:
			return null
		values.append(mask)
		changed += _bit_count(mask)
	if 1 + masks + changed > MAX_LIST_SIZE:
		return null
	for k in changed:
		var value: Variant = read_value(buffer)
		if is_same(value, BAD):
			return null
		values.append(value)
	return values


static func _bit_count(value: int) -> int:
	var count := 0
	while value != 0:
		count += value & 1
		value >>= 1
	return count


## Reads count entities written by [method write_world] with [param common_back]: [id, state, sync, input, custom] each. Null if
## the packet is broken. [param previous_id]: the id before the first, for reading a part one entity at a time.
static func read_world(buffer: StreamPeerBuffer, count: int, common_back := 0, previous_id := 0) -> Variant:
	var parsed: Array = []
	var previous := previous_id
	for i in count:
		var head := get_varint(buffer)
		if head < 0 or previous + (head >> 4) > 0x7FFFFFFF:
			return null
		var flags := head & 15
		var entity_id := previous + (head >> 4)
		previous = entity_id
		var state_values: Variant
		if flags & _HAS_DELTA:
			entity_id |= DELTA_ID_BIT
			state_values = _read_delta_state(buffer, common_back)
		else:
			state_values = read_list(buffer)
		var sync_values: Variant = read_list(buffer) if flags & _HAS_SYNC else []
		var input_values: Variant = read_list(buffer) if flags & _HAS_INPUT else []
		var custom_values: Variant = read_list(buffer) if flags & _HAS_CUSTOM else []
		if state_values == null or sync_values == null or input_values == null or custom_values == null:
			return null
		parsed.append([entity_id, state_values, sync_values, input_values, custom_values])
	return parsed


## The ticks back most of a snapshot's deltas share, for its parts' headers ([method frame_part]): chunks are its entities, each
## written alone by [method write_world]; deltas from a like entity don't count. The smaller on a tie; 0 with no delta. Twin of
## NetCodec.common_ticks_back.
static func common_ticks_back(chunks: Array[PackedByteArray]) -> int:
	var counts := {}
	for chunk in chunks:
		var back := _chunk_ticks_back(chunk)
		if back > 0:
			counts[back] = int(counts.get(back, 0)) + 1
	var best := 0
	var best_count := 0
	for back: int in counts:
		if counts[back] > best_count or (counts[back] == best_count and back < best):
			best = back
			best_count = counts[back]
	return best


## A snapshot part's entities from chunks (each written alone by [method write_world]) with their ids: sorted by id, each id as its
## gap from the one before, and a delta's ticks back left out when it's [param common_back]. Returns [bytes, ids in their order].
## Twin of NetCodec.frame_part (the snapshot builder frames its parts with it).
static func frame_part(chunks: Array[PackedByteArray], ids: PackedInt32Array, common_back: int) -> Array:
	var order: Array = range(chunks.size())
	order.sort_custom(func(a: int, b: int) -> bool: return ids[a] < ids[b])
	var out := new_buffer()
	var sorted_ids := PackedInt32Array()
	var previous := 0
	for i: int in order:
		var chunk := chunks[i]
		var chunk_reader := reader(chunk)
		var head := get_varint(chunk_reader)
		var id := head >> 4
		put_varint(out, ((id - previous) << 4) | (head & 15))
		previous = id
		sorted_ids.append(ids[i])
		if head & _HAS_DELTA:
			var count_byte := chunk_reader.get_u8()
			if count_byte & _OWN_BACK:
				var back := get_varint(chunk_reader)
				if back == common_back and common_back > 0:
					out.put_u8(count_byte & ~_OWN_BACK)
				else:
					out.put_u8(count_byte)
					put_varint(out, back)
			else:
				out.put_u8(count_byte)
		out.put_data(chunk.slice(chunk_reader.get_position()))
	return [out.data_array, sorted_ids]


# A chunk's own ticks back (an entity written alone: a delta from its own baseline), else 0.
static func _chunk_ticks_back(chunk: PackedByteArray) -> int:
	var chunk_reader := reader(chunk)
	var head := get_varint(chunk_reader)
	if head < 0 or not (head & _HAS_DELTA) or not has_bytes(chunk_reader, 1):
		return 0
	return get_varint(chunk_reader) if chunk_reader.get_u8() & _OWN_BACK else 0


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
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			# Each number as a variable-length int: Godot's encoding takes 13 bytes of header and 4 or 8 a number, and these hold
			# small numbers (ticks, ids, counts) more often than not.
			if (value as Variant).size() <= 255:
				_write_int_array(buffer, value)
			else:
				buffer.put_u8(Tag.OTHER)
				buffer.put_var(value, false)
		TYPE_ARRAY:
			# A record section or its patch (the ability section) in its own compact layout, an int array's patch in its own; any other
			# list as Godot encodes it.
			if NetDeltas.is_int_patch(value):
				_write_int_patch(buffer, value)
			elif _fits_patch(value):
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


# --- An int array's patch (NetDeltas.int_array_patch) ---
# Its kind (0: PackedInt32Array, 1: PackedInt64Array), the new array's size and how many slots changed, one byte each; then each changed
# slot's index (a byte) and its change as a variable-length int (zigzag, 7 bits a byte: a change of a tick or two is one byte).
# Twin of NetCodec's write_int_patch and read_int_patch.

## The most bytes a change takes: it's under 2^62 in size (NetDeltas.INT_PATCH_LIMIT), so its zigzag form fits 63 bits, 9 bytes of 7.
const VARINT_MAX_BYTES := 9


## A change as a positive number for [method put_varint]: 0, -1, 1, -2, 2... as 0, 1, 2, 3, 4. Its size must be under 2^62.
static func zigzag(value: int) -> int:
	return value * 2 if value >= 0 else -value * 2 - 1


static func unzigzag(value: int) -> int:
	return -(value >> 1) - 1 if value & 1 else value >> 1


## How many bytes [method put_varint] takes for a number 0 or more.
static func varint_size(value: int) -> int:
	var size := 1
	while value >= 128:
		value >>= 7
		size += 1
	return size


static func put_varint(buffer: StreamPeerBuffer, value: int) -> void:
	while value >= 128:
		buffer.put_u8((value & 127) | 128)
		value >>= 7
	buffer.put_u8(value)


## A number [method put_varint] wrote, or -1 for a broken one (cut short, or longer than [constant VARINT_MAX_BYTES]).
static func get_varint(buffer: StreamPeerBuffer) -> int:
	var value := 0
	for i in VARINT_MAX_BYTES:
		if not has_bytes(buffer, 1):
			return -1
		var byte := buffer.get_u8()
		value |= (byte & 127) << (7 * i)
		if byte < 128:
			return value
	return -1


# --- An int array whole: its kind (0: PackedInt32Array, 1: PackedInt64Array) and size, a byte each, then each number zigzagged to a
# variable-length int over the full 64 bits (up to 10 bytes; a tick or a small id takes 1 to 3). Twin of NetCodec's write_int_array.
# GDScript's int is a signed 64-bit one whose shifts wrap, as C++'s uint64_t does, so the two give the same bits: the masks below make
# a right shift logical.

## A number as a positive one for [method put_varint64], over the full 64 bits: 0, -1, 1, -2 as 0, 1, 2, 3 (the biggest read as
## negative in GDScript's signed int; [method put_varint64] treats it as unsigned).
static func zigzag64(value: int) -> int:
	return (value << 1) ^ (value >> 63)


static func unzigzag64(value: int) -> int:
	return ((value >> 1) & 0x7FFFFFFFFFFFFFFF) ^ -(value & 1)


## Bytes [method put_varint64] takes for a number read as unsigned.
static func varint64_size(value: int) -> int:
	var size := 1
	while value < 0 or value >= 128:
		value = (value >> 7) & 0x01FFFFFFFFFFFFFF
		size += 1
	return size


static func put_varint64(buffer: StreamPeerBuffer, value: int) -> void:
	while value < 0 or value >= 128:
		buffer.put_u8((value & 127) | 128)
		value = (value >> 7) & 0x01FFFFFFFFFFFFFF
	buffer.put_u8(value)


## A number [method put_varint64] wrote, or [constant BAD] for a broken one (cut short, over 10 bytes, or a 10th byte past bit 63).
static func get_varint64(buffer: StreamPeerBuffer) -> Variant:
	var value := 0
	for i in 10:
		if not has_bytes(buffer, 1):
			return BAD
		var byte := buffer.get_u8()
		if i == 9 and byte > 1:
			return BAD
		value |= (byte & 127) << (7 * i)
		if byte < 128:
			return value
	return BAD


## The bytes an int array takes whole in this layout. NetDeltas.int_array_patch weighs a patch against it.
static func int_array_bytes(value: Variant) -> int:
	var size := 3 # tag, kind, count
	for number: int in value:
		size += varint64_size(zigzag64(number))
	return size


static func _write_int_array(buffer: StreamPeerBuffer, value: Variant) -> void:
	buffer.put_u8(Tag.INT_ARRAY)
	buffer.put_u8(0 if value is PackedInt32Array else 1)
	buffer.put_u8((value as Variant).size())
	for number: int in value:
		put_varint64(buffer, zigzag64(number))


static func _read_int_array(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 2):
		return BAD
	var kind := buffer.get_u8()
	var size := buffer.get_u8()
	if kind > 1:
		return BAD
	var out: Variant = PackedInt32Array() if kind == 0 else PackedInt64Array()
	for i in size:
		var read: Variant = get_varint64(buffer)
		if is_same(read, BAD):
			return BAD
		var number := unzigzag64(read)
		if kind == 0 and (number > 2147483647 or number < -2147483648):
			return BAD
		out.append(number)
	return out


static func _write_int_patch(buffer: StreamPeerBuffer, patch: Array) -> void:
	var changes: PackedInt64Array = patch[3]
	buffer.put_u8(Tag.INT_ARRAY_PATCH)
	buffer.put_u8(patch[1])
	buffer.put_u8(patch[2])
	@warning_ignore("integer_division") # pairs
	buffer.put_u8(changes.size() / 2)
	for k in range(0, changes.size(), 2):
		buffer.put_u8(changes[k])
		put_varint(buffer, zigzag(changes[k + 1]))


static func _read_int_patch(buffer: StreamPeerBuffer) -> Variant:
	if not has_bytes(buffer, 3):
		return BAD
	var kind := buffer.get_u8()
	var size := buffer.get_u8()
	var count := buffer.get_u8()
	if kind > 1 or size == 0 or count > size:
		return BAD
	var changes := PackedInt64Array()
	for i in count:
		if not has_bytes(buffer, 1):
			return BAD
		var index := buffer.get_u8()
		var change := get_varint(buffer)
		if index >= size or change < 0:
			return BAD
		var value := unzigzag(change)
		if value >= NetDeltas.INT_PATCH_LIMIT or value <= -NetDeltas.INT_PATCH_LIMIT:
			return BAD
		changes.append(index)
		changes.append(value)
	return [NetDeltas.INT_PATCH_MARK, kind, size, changes]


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
