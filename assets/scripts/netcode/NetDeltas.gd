# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## Delta encoding for snapshots and inputs, as pure functions: what changed between two state lists, and a list rebuilt from a baseline
## and those changes; record sections (the ability section) patched record by record. Twin of NetCodec's delta functions (C++).
## Split out of [NetworkSessionSingleton], which sends and receives what these make. Design: netcode spec 19.
class_name NetDeltas
extends RefCounted

## Values a change mask covers: one int's worth, short of the sign bit and the delta flag.
const MASK_BITS := 30
## The first value of an int array's patch ([method int_array_patch]).
const INT_PATCH_MARK := &"~i"
## A slot's change in an int array's patch is smaller than this in size, so its zigzag form fits 63 bits.
const INT_PATCH_LIMIT := 1 << 62
const _INT64_MAX := 9223372036854775807
const _INT64_MIN := -9223372036854775807 - 1
const _INT32_MAX := 2147483647
const _INT32_MIN := -2147483648


# A state list with the entries at hidden as null (written as missing; null against null is no change).
static func without_hidden(values: Array, hidden: PackedInt32Array) -> Array:
	if hidden.is_empty() or values.is_empty():
		return values
	var out := values.duplicate()
	for i in hidden:
		if i < out.size():
			out[i] = null
	return out


## The change check for a delta: returns the values and encodings to send, laid out as ticks_back, masks, then each changed value. Empty if
## the lists differ in length or the result is too long. A value is unchanged if type and value match. Twin of NetCodec.delta_state (C++).
## Static, so it can be called without a session.
static func delta_state_lists(now: Array, then: Array, encodings: Array, ticks_back: int, hidden := PackedInt32Array()) -> Array:
	if now.size() != then.size():
		return []
	var skip := {}
	for i in hidden:
		skip[i] = true
	var masks_needed := ceili(now.size() / float(MASK_BITS))
	var values: Array = [ticks_back]
	var codes: Array = [StateEncoding.RAW]
	var masks: Array = []
	masks.resize(masks_needed)
	masks.fill(0)
	values.append_array(masks)
	for i in masks_needed:
		codes.append(StateEncoding.RAW)
	# Arrays compare element by element in C++, so an unchanged entity costs one comparison.
	if now != then:
		for i in now.size():
			var a: Variant = now[i]
			var b: Variant = then[i]
			if skip.has(i) or (typeof(a) == typeof(b) and a == b):
				continue
			if same_on_the_wire(a, b, encodings[i] if i < encodings.size() else StateEncoding.RAW):
				continue # a change finer than its encoding carries: the client holds the same value either way
			@warning_ignore("integer_division") # whole numbers on purpose: which mask
			values[1 + i / MASK_BITS] |= 1 << (i % MASK_BITS)
			if is_record_section(a) and is_record_section(b):
				values.append(record_patch(a, b)) # only what changed, by record and by field
				codes.append(StateEncoding.RAW)
				continue
			var int_patch: Variant = int_array_patch(a, b) # an int array: only the slots that changed, when that's smaller
			if int_patch is Array:
				values.append(int_patch)
				codes.append(StateEncoding.RAW)
				continue
			# A vector kept in steps (millimetres or centimetres): its change from the baseline in steps, 1 or 2 bytes an axis.
			var step := _vector_step(encodings[i] if i < encodings.size() else StateEncoding.RAW) if a is Vector3 and b is Vector3 else 0.0
			if step > 0.0 and _in_step_range(a, step) and _in_step_range(b, step):
				var d := Vector3i(_steps_of(a.x, step) - _steps_of(b.x, step), _steps_of(a.y, step) - _steps_of(b.y, step), _steps_of(a.z, step) - _steps_of(b.z, step))
				if absi(d.x) <= 32767 and absi(d.y) <= 32767 and absi(d.z) <= 32767:
					values.append(d)
					# Centimetre steps of a millimetre entry get their own tags, which read back as millimetre steps.
					var drawn: bool = i < encodings.size() and StringName(encodings[i]) == StateEncoding.DRAWN_CM
					codes.append(StateEncoding.DRAWN_CM if drawn else StateEncoding.RAW)
					continue
			values.append(a)
			codes.append(encodings[i] if i < encodings.size() else StateEncoding.RAW)
	if values.size() > NetPackets.MAX_LIST_SIZE:
		return []
	return [values, codes]


## The step a vector with this encoding is kept in (millimetres for mm and auto, centimetres for cm), or 0 for one that isn't.
static func _vector_step(encoding: Variant) -> float:
	match StringName(encoding):
		StateEncoding.VECTOR3_MM, StateEncoding.AUTO:
			return StateEncoding.MM
		StateEncoding.VECTOR3_CM, StateEncoding.DRAWN_CM:
			return StateEncoding.CM
	return 0.0


## True if a and b go over the wire as the same value: centimetre vectors with the same steps, byte angles with the same step. Such a
## change isn't sent (the client holds the value at that precision already), and as the server works out every change from its own
## values in those steps, nothing builds up. Twin of NetCodec's same_on_the_wire.
static func same_on_the_wire(a: Variant, b: Variant, encoding: Variant) -> bool:
	match StringName(encoding):
		StateEncoding.VECTOR3_CM, StateEncoding.DRAWN_CM:
			if a is Vector3 and b is Vector3 and _in_step_range(a, StateEncoding.CM) and _in_step_range(b, StateEncoding.CM):
				return _steps_of(a.x, StateEncoding.CM) == _steps_of(b.x, StateEncoding.CM) \
					and _steps_of(a.y, StateEncoding.CM) == _steps_of(b.y, StateEncoding.CM) \
					and _steps_of(a.z, StateEncoding.CM) == _steps_of(b.z, StateEncoding.CM)
		StateEncoding.ANGLE_BYTE:
			if a is float and b is float:
				return _byte_steps(a) == _byte_steps(b)
	return false


# An angle's step as angle_byte writes it (NetPackets.write_value).
static func _byte_steps(angle: float) -> int:
	return NetPackets._wrap_steps(roundi(wrapf(angle, -PI, PI) / StateEncoding.BYTE_STEP), 128)


## Finite, and no axis past what 24 bits of steps hold: only such vectors go as a change in steps (else whole steps overflow, and the
## twins would differ). Twin of NetCodec's in_step_range.
static func _in_step_range(v: Vector3, step: float) -> bool:
	var limit := 8388607.0 * step
	return v.is_finite() and absf(v.x) <= limit and absf(v.y) <= limit and absf(v.z) <= limit


## A rounded value's whole steps, as StateEncoding rounds: floor(v / step + 0.5). Twin of NetCodec's steps_of.
static func _steps_of(value: float, step: float) -> int:
	return floori(value / step + 0.5)


## An int array's change from its baseline, slot by slot: [code]["~i", kind, size, changes][/code], kind 0 for a
## PackedInt32Array and 1 for a PackedInt64Array, size the new array's, changes a PackedInt64Array of slot and change pairs. The
## baseline is cut or grown to the new size first, a new slot starting at 0, so an effect added at the end sends only its own slots
## and one dropped from the end sends nothing but the size. A timeline's state or a status manager's effects change a slot or two at
## a time, and whole they cost 4 or 8 bytes a slot plus Godot's header. Null when the two aren't int arrays of one kind with 1 to 255
## slots (the baseline 0 to 255), nothing changed, a change is too big, or the array whole would be as small. Twin of NetCodec's
## int_array_patch.
static func int_array_patch(now: Variant, then: Variant) -> Variant:
	var kind := -1
	if now is PackedInt32Array and then is PackedInt32Array:
		kind = 0
	elif now is PackedInt64Array and then is PackedInt64Array:
		kind = 1
	else:
		return null
	var size: int = now.size()
	var old_size: int = then.size()
	if size == 0 or size > 255 or old_size > 255:
		return null
	var changes := PackedInt64Array()
	var patch_bytes := 4 # its tag, kind, size and count
	for i in size:
		var a: int = now[i]
		var b: int = then[i] if i < old_size else 0
		if a == b:
			continue
		# a - b checked before it's worked out, as it could overflow 64 bits.
		if (b < 0 and a > _INT64_MAX + b) or (b > 0 and a < _INT64_MIN + b):
			return null
		var change := a - b
		if change >= INT_PATCH_LIMIT or change <= -INT_PATCH_LIMIT:
			return null
		changes.append(i)
		changes.append(change)
		patch_bytes += 1 + NetPackets.varint_size(NetPackets.zigzag(change))
	if (changes.is_empty() and old_size == size) or patch_bytes >= NetPackets.int_array_bytes(now):
		return null
	return [INT_PATCH_MARK, kind, size, changes]


## True for an int array's patch that fits its wire layout ([method int_array_patch]).
static func is_int_patch(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY or (value as Array).size() != 4 or typeof(value[0]) != TYPE_STRING_NAME or value[0] != INT_PATCH_MARK:
		return false
	if typeof(value[1]) != TYPE_INT or value[1] < 0 or value[1] > 1 or typeof(value[2]) != TYPE_INT or value[2] < 1 or value[2] > 255:
		return false
	if typeof(value[3]) != TYPE_PACKED_INT64_ARRAY:
		return false
	var changes: PackedInt64Array = value[3]
	if changes.size() % 2 != 0 or changes.size() / 2 > value[2]:
		return false
	for k in range(0, changes.size(), 2):
		if changes[k] < 0 or changes[k] >= value[2] or changes[k + 1] >= INT_PATCH_LIMIT or changes[k + 1] <= -INT_PATCH_LIMIT:
			return false
	return true


## The array rebuilt from its baseline and a patch ([method int_array_patch]): the baseline cut or grown to the patch's size (new
## slots 0), then each change added. Null if the patch doesn't fit the baseline (another kind, over 255 slots, or a slot that would
## overflow): it comes off the wire, so nothing is trusted.
static func apply_int_patch(base: Variant, patch: Array) -> Variant:
	if not is_int_patch(patch):
		return null
	var kind: int = patch[1]
	if not ((kind == 0 and base is PackedInt32Array) or (kind == 1 and base is PackedInt64Array)) or base.size() > 255:
		return null
	var out: Variant = base.duplicate()
	out.resize(patch[2])
	var changes: PackedInt64Array = patch[3]
	for k in range(0, changes.size(), 2):
		var at: int = changes[k]
		var was: int = out[at]
		var change: int = changes[k + 1]
		if (change > 0 and was > _INT64_MAX - change) or (change < 0 and was < _INT64_MIN - change):
			return null
		var value := was + change
		if kind == 0 and (value > _INT32_MAX or value < _INT32_MIN):
			return null
		out[at] = value
	return out


## True for a record section (AbilityManager.ability_records): a list of records, each a list whose first value is its name. Sent as a
## patch against the baseline instead of whole (pawn spec 16.3; Unreal's FastArraySerializer). Twin of NetCodec's is_record_section.
static func is_record_section(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY:
		return false
	for record: Variant in value:
		if typeof(record) != TYPE_ARRAY or (record as Array).is_empty() or typeof(record[0]) != TYPE_STRING:
			return false
	return true


## The patch for a record section: ["~p", changed, added, removed]. changed: [index, mask, each changed value], the record by its index in
## the baseline (both sides hold it sorted by name), the mask's bit k for value k + 1 (the name never changes); added: whole new records
## (and ones whose shape changed); removed: baseline indices. NetPackets writes it compactly. Twin of NetCodec's record_patch.
static func record_patch(now: Array, then: Array) -> Array:
	var before := {}
	var index_of := {}
	for i in then.size():
		before[then[i][0]] = then[i]
		index_of[then[i][0]] = i
	var changed: Array = []
	var added: Array = []
	var present := {}
	for record: Array in now:
		present[record[0]] = true
		if not before.has(record[0]):
			added.append(record)
			continue
		var old: Array = before[record[0]]
		if old.size() != record.size() or record.size() > 63:
			added.append(record)
			continue
		var mask := 0
		var values: Array = []
		for k in range(1, record.size()):
			if not (typeof(record[k]) == typeof(old[k]) and record[k] == old[k]):
				mask |= 1 << (k - 1)
				# An int array field (a timeline's state, changing a slot or two a tick while it runs): only the slots that changed.
				var int_patch: Variant = int_array_patch(record[k], old[k])
				if int_patch is Array:
					values.append(int_patch)
				else:
					values.append(record[k])
		if mask != 0:
			changed.append([index_of[record[0]], mask] + values)
	var removed: Array = []
	for i in then.size():
		if not present.has(then[i][0]):
			removed.append(i)
	return [&"~p", changed, added, removed]


## A record section rebuilt from the baseline's and a patch ([method _record_patch]), sorted by name as AbilityManager keeps it. Null if
## the patch doesn't fit the baseline.
static func apply_record_patch(base: Variant, patch: Array) -> Variant:
	# Everything checked before it's trusted: a patch comes off the wire.
	if typeof(base) != TYPE_ARRAY or patch.size() != 4:
		return null
	for k in range(1, 4):
		if typeof(patch[k]) != TYPE_ARRAY:
			return null
	for entry: Variant in patch[1]:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() < 2 or typeof(entry[0]) != TYPE_INT or typeof(entry[1]) != TYPE_INT \
				or entry[1] < 0:
			return null
	for record: Variant in patch[2]:
		if typeof(record) != TYPE_ARRAY or (record as Array).is_empty() or typeof(record[0]) != TYPE_STRING:
			return null
	var by_name := {}
	var listed: Array = base
	for record: Variant in listed:
		if typeof(record) == TYPE_ARRAY and not (record as Array).is_empty():
			by_name[record[0]] = (record as Array).duplicate()
	for entry: Array in patch[1]:
		var at: int = entry[0]
		if at < 0 or at >= listed.size() or typeof(listed[at]) != TYPE_ARRAY or (listed[at] as Array).is_empty():
			return null
		var record: Variant = by_name.get(listed[at][0])
		if record == null:
			return null
		var mask: int = entry[1]
		var next := 2
		var k := 1
		while mask != 0:
			if mask & 1:
				if k >= (record as Array).size() or next >= entry.size():
					return null
				if is_int_patch(entry[next]):
					var patched: Variant = apply_int_patch(record[k], entry[next])
					if typeof(patched) == TYPE_NIL:
						return null
					record[k] = patched
				else:
					record[k] = entry[next]
				next += 1
			mask >>= 1
			k += 1
	for record: Array in patch[2]:
		by_name[record[0]] = record.duplicate()
	for at: Variant in patch[3]:
		if typeof(at) != TYPE_INT or at < 0 or at >= listed.size():
			return null
		if typeof(listed[at]) != TYPE_ARRAY or (listed[at] as Array).is_empty():
			return null # a removal of something that isn't a record: a broken patch
		by_name.erase(listed[at][0])
	var names: Array = by_name.keys()
	names.sort()
	return names.map(func(record_name: Variant) -> Array: return by_name[record_name])


## A list rebuilt from base and changes laid out as delta_state_lists gives them ([ticks back, masks..., changed values]), with a
## vector's change from base applied in steps of its encoding. Null if they don't fit. Static: the server rebuilds a client's
## redundant inputs with it too.
static func apply_changes(base: Array, delta: Array, encodings: Array, allow_patches := true) -> Variant:
	var size := base.size()
	var masks_needed := ceili(size / float(MASK_BITS))
	if size == 0 or delta.size() < 1 + masks_needed:
		return null
	var rebuilt: Array = (base as Array).duplicate() # shallow: an array inside is shared, but nothing changes them
	var next := 1 + masks_needed
	for m in masks_needed:
		var mask: Variant = delta[1 + m]
		if typeof(mask) != TYPE_INT:
			return null
		var bit := 0
		while mask != 0 and bit < MASK_BITS:
			if mask & 1:
				var i := m * MASK_BITS + bit
				if i >= size or next >= delta.size():
					return null
				var value: Variant = delta[next]
				# A vector's change from the baseline, in steps of its encoding: a Vector3i where the baseline holds a vector. Where it
				# holds nothing (an entry this client wasn't sent), there's nothing to change, so the delta is refused and the entity comes
				# in full; where it holds something else, the Vector3i is the value itself.
				if value is Vector3i and is_same(rebuilt[i], TickStateComponent.MISSING):
					return null
				if value is Vector3i and rebuilt[i] is Vector3:
					var encoding: StringName = encodings[i] if i < encodings.size() else StateEncoding.RAW
					var step := _vector_step(encoding)
					if step <= 0.0:
						return null
					value = StateEncoding.quantize(rebuilt[i] + Vector3(value) * step, StateEncoding.VECTOR3_CM if encoding == StateEncoding.VECTOR3_CM else StateEncoding.VECTOR3_MM)
				# An int array's patch: applied to the baseline's array. Flat and checked, so allowed in inputs too.
				if is_int_patch(value):
					value = apply_int_patch(rebuilt[i], value)
					if typeof(value) == TYPE_NIL:
						return null
				# A record section's patch: applied to the baseline's section.
				elif typeof(value) == TYPE_ARRAY and (value as Array).size() == 4 and typeof(value[0]) == TYPE_STRING_NAME and value[0] == &"~p":
					if not allow_patches:
						return null # a client's input never holds a record section, so a patch in one is refused
					value = apply_record_patch(rebuilt[i], value)
					if value == null:
						return null
				rebuilt[i] = value
				next += 1
			mask >>= 1
			bit += 1
	# An if, not a ternary: an Array and null aren't one type.
	if next != delta.size():
		return null
	return rebuilt
