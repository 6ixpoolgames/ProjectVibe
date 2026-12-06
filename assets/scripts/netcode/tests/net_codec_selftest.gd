## Written by Claude (claude-opus-5-5), 2026-11-05: does C++ packet encoding (NetCodec) match NetPackets.gd exactly, and how
## much faster is it? Part one fails the test on any difference in bytes or values. That matters because machines using either one
## have to play together. Part two prints timings on a snapshot of 100 test pawns, including GDScript written for speed, so C++ is
## compared with the best GDScript can do and not only with NetPackets.
##
## Run: Godot_v4.4.1-stable_win64.exe --headless --path . "res://assets/scripts/netcode/tests/net_codec_selftest.tscn"
extends Node

const PAWNS := 100
const ROUNDS_PER_TIMING := 30
const TIMINGS := 15 # the middle one is reported, so another program using the computer for a moment doesn't count

const MM_VECTOR := Vector3(StateEncoding.MM, StateEncoding.MM, StateEncoding.MM)

var _rng := RandomNumberGenerator.new()
var _codec := NetCodec.new()
var _failed := 0
var _passed := 0

# The test world: the test pawn's real properties, each pawn different.
var _ids: Array[int] = []
var _states: Array = []
var _syncs: Array = []
var _empty: Array = []
var _state_encodings: Array = [&"vector3_mm", &"vector3_mm", &"angle_u16", &"raw"]
var _sync_encodings: Array = [&"raw"]
var _input_encodings: Array = [&"vector3_mm", &"raw", &"raw", &"raw", &"vector3_mm", &"float"]
var _world_bytes: PackedByteArray
var _entries: Array = []
# Claude 2026-12-05 (ClientSnapshotDecoder): every delta rebuilt in these checks goes through both twins of apply_changes.
var _decoder: Object = null
var _rebuilds_compared := 0
var _rebuilds_differing: Array[String] = []


func _ready() -> void:
	_rng.seed = 20261105
	await get_tree().process_frame
	_make_world()
	if ClassDB.class_exists(&"ClientSnapshotDecoder"):
		_decoder = ClassDB.instantiate(&"ClientSnapshotDecoder")
		_decoder.setup(NetworkSession.get_baseline_ring_size(), NetworkSessionSingleton.DELTA_MASK_BITS)
	else:
		_check(false, "the navcore library has ClientSnapshotDecoder (rebuild native/ with the editor closed)")
	_check_random_lists(20000)
	_check_cut_short_packets(300)
	_check_garbage(3000)
	_check_oversized_list()
	_check_world()
	_check_delta_state(5000) # Claude 2026-11-17 (C++ bundle stage 3)
	_check_coarser_for_followers(3000) # Claude 2026-12-06 (bandwidth R4)
	_check_record_patches(2000) # Claude 2026-11-29 (step 10: the ability section)
	_check_vector_deltas(3000) # Claude 2026-11-30 (the C++ netcode group)
	_check_hostile_records() # Claude 2026-11-30 (code review H11, H12)
	_check_packing(300) # Claude 2026-12-05 (N1: the game's own compression)
	_check_int_patches(4000) # Claude 2026-12-03 (bandwidth A1: timelines and effects slot by slot)
	_check_hostile_int_patches()
	_check_int_arrays_whole(3000)
	_check_delta_worlds(2000) # Claude 2026-12-04 (bandwidth A3: the compact entity framing)
	_check_broken_deltas(4000) # Claude 2026-12-05 (ClientSnapshotDecoder)
	_check(_rebuilds_compared > 10000 and _rebuilds_differing.is_empty(),
			"delta rebuilds: NetDeltas.apply_changes and ClientSnapshotDecoder.apply_changes agree on all %d (%d differ%s)" % [
			_rebuilds_compared, _rebuilds_differing.size(), "" if _rebuilds_differing.is_empty() else "; first: " + _rebuilds_differing[0]])
	print("")
	if _failed == 0:
		_print_timings()
	print("")
	print("%d checks passed, %d failed" % [_passed, _failed])
	print("--- ALL PASSED ---" if _failed == 0 else "--- FAILED ---")
	get_tree().quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		if _failed <= 30:
			print("FAIL ", label)


# --- Part one: the same bytes and values -----------------------------------------------------------

func _random_float() -> float:
	match _rng.randi_range(0, 10):
		0:
			return _rng.randf_range(-20000.0, 20000.0)
		1:
			return _rng.randf_range(-10.0, 10.0)
		2:
			return (_rng.randi_range(-100000, 100000) + 0.5) * StateEncoding.MM # exactly half way between two steps
		3:
			return (_rng.randi_range(-100000, 100000) + 0.5) * StateEncoding.CM
		4:
			return PI + _rng.randf_range(-0.001, 0.001) # the top of an angle's range, where it wraps
		5:
			return -PI + _rng.randf_range(-0.001, 0.001)
		6:
			return _rng.randf_range(-50.0, 50.0) * TAU
		7:
			return (_rng.randi_range(-40000, 40000) + 0.5) * StateEncoding.U16_STEP
		8:
			return (_rng.randi_range(-150, 150) + 0.5) * StateEncoding.BYTE_STEP
		9:
			return _rng.randf_range(-0.0001, 0.0001)
	var odd: Array[float] = [INF, -INF, NAN, -0.0, 0.0, 1e30, -1e30, 8388.607, -8388.607, 8388.608, -8388.608, 83886.07, TAU, -TAU, PI, -PI]
	return odd[_rng.randi_range(0, odd.size() - 1)]


func _random_vector3() -> Vector3:
	return Vector3(_random_float(), _random_float(), _random_float())


func _random_value() -> Variant:
	match _rng.randi_range(0, 19):
		0, 1, 2, 3:
			return _random_vector3()
		4:
			return Vector3(_rng.randf_range(-100, 100), _rng.randf_range(-100, 100), _rng.randf_range(-100, 100)).snapped(MM_VECTOR)
		5, 6:
			return Vector2(_random_float(), _random_float())
		7, 8, 9, 10:
			return _random_float()
		11:
			return _rng.randi_range(0, 1) == 0
		12:
			# Claude 2026-11-07: the edges of the new 1- and 2-byte sizes added (127/128, -128/-129, 32767/32768, -32768/-32769).
			var ints: Array[int] = [0, 1, -1, 127, 128, -128, -129, 32767, 32768, -32768, -32769, 2147483647, -2147483648, 2147483648,
					-2147483649, 9223372036854775807, -9223372036854775807 - 1, _rng.randi()]
			return ints[_rng.randi_range(0, ints.size() - 1)]
		13:
			return null
		14:
			return TickStateComponent.MISSING
		15:
			var others: Array = ["text", &"a_name", "__tick_state_missing__", Vector3i(1, -2, 3), Color(0.1, 0.2, 0.3, 0.4), [1, 2.5, "x", Vector3.ONE], {"a": 1, 2: [3]}, PackedByteArray([1, 2, 3]), PackedVector3Array([Vector3.UP]), "", [], {}]
			return others[_rng.randi_range(0, others.size() - 1)]
		16:
			return RefCounted.new() # objects never go over the wire
		17:
			return Transform3D.IDENTITY.translated(_random_vector3())
		18:
			return StringName("some_name_%d" % _rng.randi_range(0, 3))
	return _rng.randi_range(-3000000, 3000000)


func _random_encoding() -> StringName:
	var names: Array[StringName] = [StateEncoding.AUTO, StateEncoding.VECTOR3_MM, StateEncoding.VECTOR3_CM, StateEncoding.VECTOR2_MM, StateEncoding.ANGLE_U16, StateEncoding.ANGLE_BYTE, StateEncoding.FLOAT, StateEncoding.RAW, &"no_such_encoding"]
	return names[_rng.randi_range(0, names.size() - 1)]


func _random_list() -> Array:
	var values: Array = []
	var encodings: Array = []
	for i in _rng.randi_range(0, 12):
		values.append(_random_value())
		if _rng.randf() < 0.9: # sometimes fewer encodings than values, which means auto
			encodings.append(_random_encoding())
	return [values, encodings]


## NetDeltas.apply_changes, and the same in C++ (ClientSnapshotDecoder) compared with it: the same result, or both refusing.
func _apply_both(base: Array, delta: Array, encodings: Array, allow_patches := true) -> Variant:
	var expected: Variant = NetDeltas.apply_changes(base, delta, encodings, allow_patches)
	if _decoder:
		var native: Variant = _decoder.apply_changes(base, delta, encodings, allow_patches)
		_rebuilds_compared += 1
		if not _same_lists(expected, native) and _rebuilds_differing.size() < 5:
			_rebuilds_differing.append("%s against %s: %s vs %s" % [str(delta).left(120), str(base).left(80), str(expected).left(80), str(native).left(80)])
		elif not _same_lists(expected, native):
			_rebuilds_differing.append("")
	return expected


## Claude 2026-12-05 (ClientSnapshotDecoder): deltas off the wire can be anything. Real deltas of random lists, then broken: a value
## dropped or added, a mask changed, a value swapped for another type, a Vector3i where the baseline holds something else, patches
## cut or garbled. Both twins give the same list or both refuse.
func _check_broken_deltas(count: int) -> void:
	var refused := 0
	for n in count:
		var now := _random_list()
		var then := now.duplicate()
		for i in then.size():
			if _rng.randf() < 0.4:
				then[i] = _random_value()
		var encodings: Array = []
		for i in now.size():
			encodings.append(_random_encoding())
		var lists: Array = NetDeltas.delta_state_lists(now, then, encodings, 1)
		if lists.is_empty():
			continue
		var delta: Array = (lists[0] as Array).duplicate()
		match n % 8:
			0: pass
			1:
				if delta.size() > 2:
					delta.remove_at(_rng.randi_range(2, delta.size() - 1))
			2: delta.append(_random_value())
			3: delta[1] = _rng.randi_range(-5, 1 << 31)
			4:
				if delta.size() > 2:
					delta[_rng.randi_range(2, delta.size() - 1)] = Vector3i(_rng.randi_range(-9, 9), 0, 3)
			5:
				if delta.size() > 2:
					delta[_rng.randi_range(2, delta.size() - 1)] = [&"~i", _rng.randi_range(0, 1), _rng.randi_range(0, 300), PackedInt64Array([0, _rng.randi_range(-9, 9)])]
			6:
				if delta.size() > 2:
					delta[_rng.randi_range(2, delta.size() - 1)] = [&"~p", [[_rng.randi_range(-1, 3), _rng.randi_range(0, 7), 5]], [], [_rng.randi_range(-1, 2)]]
			7: delta[0] = "x"
		var base: Array = then if n % 3 != 0 else then.map(func(v: Variant) -> Variant: return TickStateComponent.MISSING if _rng.randf() < 0.2 else v)
		if _apply_both(base, delta, encodings, n % 5 != 0) == null:
			refused += 1
	_check(refused > 0 and refused < count, "broken deltas: some refused, some rebuilt (%d refused of %d)" % [refused, count])
	# A record patch removing an index that holds something other than a record: refused by both, not a script error.
	var section: Array = [["a", 1], 5, []]
	_check(_apply_both([section], [1, 1, [&"~p", [], [], [1]]], [&"raw"]) == null and _apply_both([section], [1, 1, [&"~p", [], [], [2]]], [&"raw"]) == null
			and _apply_both([section], [1, 1, [&"~p", [], [], [0]]], [&"raw"]) != null,
			"broken deltas: a record patch removing a non-record is refused by both twins; removing a record still works")


## Exactly equal: same type, same bits. A plain == would say NaN differs from itself, and 0.0 equals -0.0.
func _same(a: Variant, b: Variant) -> bool:
	return typeof(a) == typeof(b) and var_to_bytes(a) == var_to_bytes(b)


func _same_lists(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if a.size() != b.size():
		return false
	for i in a.size():
		if not _same(a[i], b[i]) or is_same(a[i], TickStateComponent.MISSING) != is_same(b[i], TickStateComponent.MISSING):
			return false
	return true


func _check_random_lists(count: int) -> void:
	var bad_bytes := 0
	var bad_values := 0
	var bad_position := 0
	for n in count:
		var first := _random_list()
		var second := _random_list()
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, first[0], first[1])
		NetPackets.write_list(buffer, second[0], second[1])
		buffer.put_u32(0xABCD1234)
		var expected := buffer.data_array

		_codec.begin_write()
		_codec.write_list(first[0], first[1])
		_codec.write_list(second[0], second[1])
		_codec.write_u32(0xABCD1234)
		if _codec.get_written() != expected:
			bad_bytes += 1

		var reader := NetPackets.reader(expected)
		_codec.begin_read(expected)
		for i in 2:
			if not _same_lists(NetPackets.read_list(reader), _codec.read_list()):
				bad_values += 1
		if _codec.read_u32() != 0xABCD1234 or reader.get_u32() != 0xABCD1234:
			bad_position += 1
	_check(bad_bytes == 0, "random lists: %d of %d gave different bytes" % [bad_bytes, count])
	_check(bad_values == 0, "random lists: %d read back different values" % bad_values)
	_check(bad_position == 0, "random lists: %d ended at a different place" % bad_position)
	print("%d random lists: bytes and values compared" % count)


## Claude 2026-11-17 (C++ bundle stage 3): the delta snapshots' change check. NetCodec.delta_state must give exactly the lists
## NetDeltas.delta_state_lists gives: a list of random values, a copy with some of them changed (some only in type,
## 1 against 1.0), and lists too long for one packet list, which both refuse.
## Claude 2026-12-06 (bandwidth R4): a follower's coarser encodings (drawn_cm for a millimetre position, angle_byte for an angle_u16
## yaw). The twins make the same lists and bytes; a client that got the old value at that precision, reading the change and
## rebuilding it with the entries' own encodings (as it does, not knowing it was sent coarser), holds what a full send would give it.
func _check_coarser_for_followers(count: int) -> void:
	var declared: Array = [StateEncoding.AUTO, StateEncoding.ANGLE_U16]
	var coarser: Array = [StateEncoding.DRAWN_CM, StateEncoding.ANGLE_BYTE]
	var list_differences := 0
	var byte_differences := 0
	var wrong := 0
	var unsent := 0
	var sent_steps := 0
	for n in count:
		var then: Array = [StateEncoding.quantize(Vector3(_rng.randf_range(-500, 500), _rng.randf_range(-5, 50), _rng.randf_range(-500, 500)), StateEncoding.VECTOR3_MM),
			StateEncoding.quantize(_rng.randf_range(-PI, PI), StateEncoding.ANGLE_U16)]
		var move := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.05, 0.05), _rng.randf_range(-1, 1)) * (0.004 if _rng.randf() < 0.3 else _rng.randf_range(0.0, 3.0))
		var now: Array = [StateEncoding.quantize(then[0] + move, StateEncoding.VECTOR3_MM),
			StateEncoding.quantize(then[1] + _rng.randf_range(-0.03, 0.03), StateEncoding.ANGLE_U16)]
		var expected: Array = NetDeltas.delta_state_lists(now, then, coarser, 3)
		var native: Array = _codec.delta_state(now, then, coarser, 3, NetworkSessionSingleton.DELTA_MASK_BITS)
		if not _same_lists(expected, native):
			list_differences += 1
			continue
		var entry := [9 | NetPackets.DELTA_ID_BIT, expected[0], expected[1], [], [], [], [], []]
		var script_bytes := NetPackets.write_world(entry)
		if script_bytes != _codec.write_world(entry):
			byte_differences += 1
			continue
		# The client's side: what it holds of then (sent earlier at this precision), and what a full send of now would give it.
		var held: Array = NetPackets.read_world(NetPackets.reader(NetPackets.write_world([9, then, coarser, [], [], [], [], []])), 1)[0][1]
		var full_now: Array = NetPackets.read_world(NetPackets.reader(NetPackets.write_world([9, now, coarser, [], [], [], [], []])), 1)[0][1]
		var read_script: Variant = NetPackets.read_world(NetPackets.reader(script_bytes), 1)
		var read_native: Variant = _codec.read_world(script_bytes, 0, 1)
		if not _same_worlds(read_script, read_native):
			byte_differences += 1
			continue
		var delta: Array = read_script[0][1]
		if (delta[1] as int) == 0:
			unsent += 1
		elif delta.size() > 2 and delta[2] is Vector3i:
			sent_steps += 1
		var rebuilt: Variant = _apply_both(held, delta, declared)
		if not rebuilt is Array or (rebuilt[0] as Vector3).distance_to(full_now[0]) > 0.0015 or absf(angle_difference(rebuilt[1], full_now[1])) > StateEncoding.U16_STEP * 1.5:
			wrong += 1
	_check(list_differences == 0, "coarser for followers: the twins make the same lists (%d of %d differ)" % [list_differences, count])
	_check(byte_differences == 0, "coarser for followers: the same bytes, read back alike (%d of %d differ)" % [byte_differences, count])
	_check(wrong == 0, "coarser for followers: a client rebuilds what a full send gives it (%d of %d wrong)" % [wrong, count])
	_check(unsent > 0 and sent_steps > 0, "coarser for followers: changes under a centimetre and a byte of yaw aren't sent (%d), larger ones go as steps (%d)" % [unsent, sent_steps])


func _check_delta_state(count: int) -> void:
	var bad := 0
	var refused := 0
	for n in count:
		var now: Array = []
		var encodings: Array = []
		var length := _rng.randi_range(0, 140) if n % 10 == 0 else _rng.randi_range(0, 40)
		for i in length:
			now.append(_random_value())
			if _rng.randf() < 0.95:
				encodings.append(_random_encoding())
		var then := now.duplicate()
		var change_share := _rng.randf()
		for i in length:
			if _rng.randf() < change_share:
				then[i] = float(now[i]) if typeof(now[i]) == TYPE_INT and _rng.randf() < 0.3 else _random_value()
		if n % 50 == 0 and length > 0:
			then.append(1) # different lengths: both refuse
		var ticks_back := _rng.randi_range(1, 60)
		var expected: Array = NetDeltas.delta_state_lists(now, then, encodings, ticks_back)
		var native: Array = _codec.delta_state(now, then, encodings, ticks_back, NetworkSessionSingleton.DELTA_MASK_BITS)
		if expected.is_empty():
			refused += 1
		if expected.is_empty() != native.is_empty():
			bad += 1
		elif not expected.is_empty() and (not _same_lists(expected[0], native[0]) or not _same_lists(expected[1], native[1])):
			bad += 1
	_check(bad == 0, "delta change check: %d of %d differ between GDScript and C++" % [bad, count])
	_check(refused > 0 and refused < count, "delta change check: some lists were refused, as they should be (%d)" % refused)
	print("%d delta change checks compared" % count)


## Claude 2026-11-29 (step 10 of docs/pawn/UNITS_PROPOSAL.md): a record section (AbilityManager.ability_records) changed is sent as a
## patch, by record and by field. Random sections, changed (fields, records added and removed): C++ and GDScript give the same patch,
## the patch rebuilds the new section from the old exactly, and it's smaller than the section sent whole.
## Claude 2026-11-30 (the C++ netcode group): a vector kept in steps goes in a delta as its change in steps (a Vector3i, 1 or 2 bytes an
## axis). Random rounded positions and moves, small and large, in mm and cm: both twins give the same lists and bytes, the change
## rebuilds the new value exactly from the old, and hidden entries are never sent. Also redundant inputs, sent as their changes from
## the newer one: they rebuild exactly.
func _check_vector_deltas(count: int) -> void:
	var bad := 0
	var wrong := 0
	var bad_bytes := 0
	var hidden_sent := 0
	var delta_bytes := 0
	var whole_bytes := 0
	var encodings: Array = [StateEncoding.VECTOR3_MM, StateEncoding.VECTOR3_CM, StateEncoding.AUTO, StateEncoding.RAW]
	for n in count:
		var then: Array = []
		var now: Array = []
		for k in encodings.size():
			var encoding: StringName = encodings[k]
			var quantize_as := StateEncoding.VECTOR3_CM if encoding == StateEncoding.VECTOR3_CM else StateEncoding.VECTOR3_MM
			var at := Vector3(_rng.randf_range(-2000, 2000), _rng.randf_range(-50, 50), _rng.randf_range(-2000, 2000))
			var move := Vector3(_rng.randf_range(-0.2, 0.2), 0.0, _rng.randf_range(-0.2, 0.2)) * (1.0 if _rng.randf() < 0.7 else 300.0)
			then.append(StateEncoding.quantize(at, quantize_as))
			now.append(StateEncoding.quantize(at + move, quantize_as))
		var hidden := PackedInt32Array([3]) if _rng.randf() < 0.5 else PackedInt32Array()
		var expected: Array = NetDeltas.delta_state_lists(now, then, encodings, 2, hidden)
		var native: Array = _codec.delta_state(now, then, encodings, 2, NetworkSessionSingleton.DELTA_MASK_BITS, hidden)
		if expected.is_empty() or native.is_empty() or not _same_lists(expected[0], native[0]):
			bad += 1
			continue
		if not hidden.is_empty() and (expected[0][1] as int) & (1 << 3):
			hidden_sent += 1
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, expected[0], expected[1])
		_codec.begin_write()
		_codec.write_list(expected[0], expected[1])
		if _codec.get_written() != buffer.data_array:
			bad_bytes += 1
		var read: Variant = NetPackets.read_list(NetPackets.reader(buffer.data_array))
		var rebuilt: Variant = _apply_both(then, read, encodings)
		var wanted := now.duplicate()
		if not hidden.is_empty():
			wanted[3] = then[3] # never sent, so the client keeps what it had
		if rebuilt == null or rebuilt != wanted:
			wrong += 1
		delta_bytes += buffer.data_array.size()
		var whole := NetPackets.new_buffer()
		NetPackets.write_list(whole, now, encodings)
		whole_bytes += whole.data_array.size()
	_check(bad == 0, "vector deltas: %d of %d lists differ between GDScript and C++" % [bad, count])
	_check(bad_bytes == 0, "vector deltas: and both write the same bytes (%d differ)" % bad_bytes)
	_check(wrong == 0, "vector deltas: the change rebuilds the new vectors exactly from the old (%d wrong)" % wrong)
	_check(hidden_sent == 0, "hidden entries: never sent as a change (%d were)" % hidden_sent)
	print("%d vector deltas: %d bytes against %d whole" % [count, delta_bytes, whole_bytes])
	# Redundant inputs: each older one as its changes from the newer.
	var input_wrong := 0
	var input_encodings: Array = [StateEncoding.RAW, StateEncoding.RAW, StateEncoding.FLOAT, StateEncoding.ANGLE_U16]
	for n in count:
		var newer: Array = [_rng.randi_range(0, 255), _rng.randi_range(0, 3), StateEncoding.quantize(_rng.randf(), StateEncoding.FLOAT), StateEncoding.quantize(_rng.randf_range(-3, 3), StateEncoding.ANGLE_U16)]
		var older: Array = newer.duplicate()
		if _rng.randf() < 0.3:
			older[_rng.randi_range(0, 3)] = newer[0] + 1
		var changes: Array = NetDeltas.delta_state_lists(older, newer, input_encodings, 0)
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, changes[0], changes[1])
		var back: Variant = _apply_both(newer, NetPackets.read_list(NetPackets.reader(buffer.data_array)), input_encodings)
		if back == null or not _same_lists(back, older):
			input_wrong += 1
	_check(input_wrong == 0, "redundant inputs: each rebuilt exactly from the newer one and its changes (%d wrong)" % input_wrong)


# Claude 2026-12-05 (N1): the game's own compression of snapshot parts (NetPackets.pack_part, net_pack.cpp): C++ and GDScript pack to
# the same bytes and both unpack them to the part; parts that wouldn't shrink stay unpacked; truncated or foreign packets unpack to
# nothing or to some bytes, never a crash. Parts: real-shaped ones (a header, then entities written by write_world) and random bytes.
func _check_packing(count: int) -> void:
	if not ClassDB.class_exists(&"NetCodec"):
		print("  (packing: no C++ library, skipped)")
		return
	var differing := 0
	var round_trips := 0
	var carries := 0 # coded parts with a run of 0xFF bytes: the carry path ran
	var packed_count := 0
	var saved := 0
	var raw_total := 0
	for n in count:
		var raw := PackedByteArray()
		if n % 3 == 2: # biased random bytes (mostly a few values, now and then any): they shrink, and long runs of a likely value
			# followed by a surprise make the coder carry into bytes it already held back (0xFF runs in its output)
			raw.resize(1 + _rng.randi_range(0, 1100))
			for i in raw.size():
				raw[i] = _rng.randi_range(0, 255) if _rng.randf() < 0.05 else [0, 0, 0, 1, 0xFF][_rng.randi_range(0, 4)]
		else: # a snapshot-like part: a header and repetitive entity records
			raw.append_array(PackedByteArray([NetPackets.Type.SNAPSHOT, 9, 0, 0, 1, 0]))
			for e in _rng.randi_range(1, 40):
				raw.append_array(PackedByteArray([e & 0xFF, 0x80 | (e % 3), _rng.randi_range(0, 3), _rng.randi_range(0, 255), 0, 0, 1, _rng.randi_range(120, 135)]))
		var fast: PackedByteArray = ClassDB.class_call_static(&"NetCodec", &"pack_part", raw)
		var slow := NetPackets.pack_part_gd(raw)
		if fast != slow:
			differing += 1
		if fast.is_empty():
			continue
		packed_count += 1
		for i in range(3, fast.size() - 1):
			if fast[i] == 0xFF and fast[i + 1] == 0xFF:
				carries += 1
				break
		raw_total += raw.size()
		saved += raw.size() - fast.size()
		var back: PackedByteArray = ClassDB.class_call_static(&"NetCodec", &"unpack_part", fast)
		if back == raw and NetPackets.unpack_part_gd(fast) == raw:
			round_trips += 1
	_check(differing == 0 and round_trips == packed_count and packed_count > count * 9 / 10 and carries > 0,
		"packing: C++ and GDScript pack the same bytes and both unpack them, %d of %d parts packed (%.0f%% smaller), %d with carries, %d differing" % [packed_count, count, 100.0 * saved / maxi(raw_total, 1), carries, differing])
	# Claude 2026-12-05 (N1 review): a short packet claiming a long part, and a real part cut short, unpack to nothing in both twins (the
	# decoder stops once it reads past the end, rather than decoding zeros).
	var part := PackedByteArray([NetPackets.Type.SNAPSHOT, 1, 2, 3])
	for i in 600:
		part.append(i % 7)
	var whole: PackedByteArray = ClassDB.class_call_static(&"NetCodec", &"pack_part", part)
	var cut := whole.slice(0, whole.size() / 2)
	var claims := PackedByteArray([NetPackets.Type.PACKED, 0x00, 0x20, 0x55]) # 8192 bytes from 1
	var started := Time.get_ticks_usec()
	var nothing: bool = (ClassDB.class_call_static(&"NetCodec", &"unpack_part", cut) as PackedByteArray).is_empty() 		and (ClassDB.class_call_static(&"NetCodec", &"unpack_part", claims) as PackedByteArray).is_empty() 		and NetPackets.unpack_part_gd(cut).is_empty() and NetPackets.unpack_part_gd(claims).is_empty()
	var usec := Time.get_ticks_usec() - started
	_check(not whole.is_empty() and nothing and usec < 20000,
		"packing: a truncated part and a 4-byte packet claiming 8192 bytes unpack to nothing in C++ and GDScript, at once (%d us)" % usec)
	var bad := 0
	for n in 200:
		var junk := PackedByteArray([NetPackets.Type.PACKED])
		for i in _rng.randi_range(0, 40):
			junk.append(_rng.randi_range(0, 255))
		var a: PackedByteArray = ClassDB.class_call_static(&"NetCodec", &"unpack_part", junk)
		var b := NetPackets.unpack_part_gd(junk)
		if a != b:
			bad += 1
	_check(bad == 0 and (ClassDB.class_call_static(&"NetCodec", &"unpack_part", PackedByteArray([NetPackets.Type.SNAPSHOT, 1, 2])) as PackedByteArray).is_empty(),
		"packing: hostile packed packets unpack the same in C++ and GDScript (to bytes or nothing), and a raw part isn't unpacked")

## Claude 2026-11-30 (code review H11, H12): a record section nested in a record's field is refused by both readers (a packet nesting
## them over and over would recurse until the stack ran out); a patch in a client's input is refused; a malformed patch is refused.
func _check_hostile_records() -> void:
	var inner: Array = [["Inner", 0, &"", 1, 2]]
	var outer: Array = [["Outer", 0, &"", inner]]
	var buffer := NetPackets.new_buffer()
	NetPackets.write_value(buffer, outer, StateEncoding.RAW)
	var bytes := buffer.data_array
	var read: Variant = NetPackets.read_value(NetPackets.reader(bytes))
	_codec.begin_write()
	_codec.write_list([outer], [StateEncoding.RAW])
	var native_bytes: PackedByteArray = _codec.get_written()
	_codec.begin_read(native_bytes)
	var native: Variant = _codec.read_list()
	_check(is_same(read, NetPackets.BAD) and native == null, "a record section inside a record is refused by both readers")
	var deep := [["Ok", 0, &"", 5]]
	var fine := NetPackets.new_buffer()
	NetPackets.write_value(fine, deep, StateEncoding.RAW)
	_check(NetPackets.read_value(NetPackets.reader(fine.data_array)) == deep, "and a section with plain fields still reads (and the flag resets after a refusal)")
	var patch: Array = [&"~p", [[0, 1, 9]], [], []]
	var base: Array = [["A", 0, &"", 1]]
	var delta := NetDeltas.delta_state_lists([patch], [base], [StateEncoding.RAW], 0)
	_check(_apply_both([base], delta[0], [StateEncoding.RAW], false) == null, "a record patch in a client's input is refused")
	_check(NetDeltas.apply_record_patch(base, [&"~p", "x", [], []]) == null and NetDeltas.apply_record_patch(base, [&"~p", [["no"]], [], []]) == null
		and NetDeltas.apply_record_patch(base, [&"~p", [], [[7]], []]) == null, "a malformed patch is refused, not trusted")


func _check_record_patches(count: int) -> void:
	var bad := 0
	var wrong := 0
	var whole_bytes := 0
	var patch_bytes := 0
	var old_bytes := 0 # the patch as Godot's generic encoding would send it (what the first version did)
	var bad_wire := 0
	var bad_read := 0
	for n in count:
		var then := _random_section()
		var now: Array = then.duplicate(true)
		for record: Array in now:
			for k in range(3, record.size()):
				if _rng.randf() < 0.1:
					record[k] = _rng.randi_range(-5, 50000)
		if _rng.randf() < 0.2 and not now.is_empty():
			now.remove_at(_rng.randi_range(0, now.size() - 1))
		if _rng.randf() < 0.2:
			now.append(["Granted%d" % _rng.randi_range(0, 99), _rng.randi_range(1, 1 << 40), &"pickup", 0, -1, 7])
		now.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var list_now: Array = [1, now]
		var list_then: Array = [1, then]
		var expected: Array = NetDeltas.delta_state_lists(list_now, list_then, [], 3)
		var native: Array = _codec.delta_state(list_now, list_then, [], 3, NetworkSessionSingleton.DELTA_MASK_BITS)
		if expected.is_empty() != native.is_empty() or (not expected.is_empty() and not _same_lists(expected[0], native[0])):
			bad += 1
			continue
		if now == then:
			continue
		var patch: Variant = expected[0][expected[0].size() - 1]
		var rebuilt: Variant = NetDeltas.apply_record_patch(then, patch)
		_apply_both([then], [1, 1, patch], [&"raw"]) # and the C++ twin, as a delta of one entry
		if rebuilt != now:
			wrong += 1
		# Claude 2026-11-30: on the wire, the section and the patch in their compact layout, the same bytes from both writers, and
		# read back to the same values by both readers; the patch read back still rebuilds the section.
		var buffer := NetPackets.new_buffer()
		NetPackets.write_value(buffer, now, StateEncoding.RAW)
		NetPackets.write_value(buffer, patch, StateEncoding.RAW)
		var bytes := buffer.data_array
		_codec.begin_write()
		_codec.write_list([now, patch], [StateEncoding.RAW, StateEncoding.RAW])
		var native_bytes: PackedByteArray = _codec.get_written()
		if native_bytes.slice(1) != bytes:
			bad_wire += 1
		var reader := NetPackets.reader(bytes)
		var read_section: Variant = NetPackets.read_value(reader)
		var read_patch: Variant = NetPackets.read_value(reader)
		_codec.begin_read(native_bytes)
		var native_read: Variant = _codec.read_list()
		if not (native_read is Array) or not _same_lists(native_read, [read_section, read_patch]) or read_section != now \
				or NetDeltas.apply_record_patch(then, read_patch) != now:
			bad_read += 1
		var whole := NetPackets.new_buffer()
		NetPackets.write_value(whole, now, StateEncoding.RAW)
		var patched := NetPackets.new_buffer()
		NetPackets.write_value(patched, patch, StateEncoding.RAW)
		whole_bytes += whole.data_array.size()
		patch_bytes += patched.data_array.size()
		old_bytes += var_to_bytes(patch).size() + 5
	_check(bad == 0, "record patches: %d of %d differ between GDScript and C++" % [bad, count])
	_check(wrong == 0, "record patches rebuild the new section from the old exactly (%d wrong)" % wrong)
	_check(bad_wire == 0, "on the wire, both writers give the same bytes for sections and patches (%d differ)" % bad_wire)
	_check(bad_read == 0, "and both readers read them back the same, a read patch still rebuilding the section (%d wrong)" % bad_read)
	_check(patch_bytes < whole_bytes / 2, "patches are less than half the size of the section sent whole (%d bytes against %d)" % [patch_bytes, whole_bytes])
	_check(patch_bytes < old_bytes / 2, "and less than half what Godot's generic encoding of the patch costs (%d against %d)" % [patch_bytes, old_bytes])
	print("%d record patches compared: %d bytes against %d whole, %d in the generic encoding" % [count, patch_bytes, whole_bytes, old_bytes])


# Claude 2026-12-03: int arrays (a timeline's state, a status manager's effects) sent as a patch of the slots that changed, as entries
# and as record fields: the same patches from both twins, the same bytes from both writers, the same values from both readers, and
# rebuilt exactly. Values from small to the edges of 64 bits, so the overflow guards (a change too big goes whole) are exercised.
func _random_int_array(size: int, wide: bool) -> Variant:
	var out: Variant = PackedInt64Array() if wide else PackedInt32Array()
	for i in size:
		var pick := _rng.randf()
		var value: int
		if pick < 0.6:
			value = _rng.randi_range(-3, 3000)
		elif wide and pick < 0.8:
			value = 9223372036854775807 - _rng.randi_range(0, 3) if _rng.randf() < 0.5 else -9223372036854775807 - 1 + _rng.randi_range(0, 3)
		elif wide:
			value = _rng.randi() * 4294967296 + _rng.randi()
		else:
			value = _rng.randi_range(-2147483648, 2147483647)
		out.append(value)
	return out


func _check_int_patches(count: int) -> void:
	var bad := 0
	var wrong := 0
	var bad_wire := 0
	var bad_read := 0
	var patched := 0
	var whole_bytes := 0
	var patch_bytes := 0
	for n in count:
		var wide := _rng.randf() < 0.5
		var size := _rng.randi_range(1, 40) if _rng.randf() < 0.95 else _rng.randi_range(250, 260)
		var then: Variant = _random_int_array(size, wide)
		var now: Variant = then.duplicate()
		for k in size:
			if _rng.randf() < 0.15:
				now[k] = clampi(now[k] + _rng.randi_range(-3, 3), -2147483648, 2147483647) if _rng.randf() < 0.8 else _random_int_array(1, wide)[0]
		var pick := _rng.randf()
		if pick < 0.1:
			now.append_array(_random_int_array(_rng.randi_range(1, 10), wide)) # grown at the end (an effect added)
		elif pick < 0.2 and now.size() > 1:
			now.resize(_rng.randi_range(1, now.size() - 1)) # cut at the end (an effect dropped)
		elif pick < 0.25:
			now = _random_int_array(_rng.randi_range(1, 40), wide) # anything else
		# As an entry, and as a record field (inside the ability section's patch).
		var record_then: Array = ["Heavy", 7, &"granted", 3, then]
		var record_now: Array = ["Heavy", 7, &"granted", 3, now]
		var list_then: Array = [1, then, [record_then]]
		var list_now: Array = [2, now, [record_now]]
		var expected: Array = NetDeltas.delta_state_lists(list_now, list_then, [], 2)
		var native: Array = _codec.delta_state(list_now, list_then, [], 2, NetworkSessionSingleton.DELTA_MASK_BITS)
		if expected.is_empty() != native.is_empty() or (not expected.is_empty() and not _same_lists(expected[0], native[0])):
			bad += 1
			continue
		if expected.is_empty():
			continue
		if NetDeltas.int_array_patch(now, then) is Array:
			patched += 1
		var rebuilt: Variant = _apply_both(list_then, expected[0], [])
		if not _same_lists(rebuilt, list_now):
			wrong += 1
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, expected[0], expected[1])
		_codec.begin_write()
		_codec.write_list(expected[0], expected[1])
		var native_bytes: PackedByteArray = _codec.get_written()
		if native_bytes != buffer.data_array:
			bad_wire += 1
			continue
		var read: Variant = NetPackets.read_list(NetPackets.reader(buffer.data_array))
		_codec.begin_read(native_bytes)
		var native_read: Variant = _codec.read_list()
		if not (read is Array) or not (native_read is Array) or not _same_lists(read, native_read) 				or not _same_lists(_apply_both(list_then, read, []), list_now):
			bad_read += 1
		var whole := NetPackets.new_buffer()
		NetPackets.write_value(whole, now, StateEncoding.RAW)
		whole_bytes += whole.data_array.size()
		var part := NetPackets.new_buffer()
		NetPackets.write_value(part, expected[0][expected[0].size() - 2], StateEncoding.RAW)
		patch_bytes += part.data_array.size()
	_check(bad == 0, "int array patches: %d of %d deltas differ between GDScript and C++" % [bad, count])
	_check(wrong == 0, "int array patches rebuild the new values exactly, as entries and as record fields (%d wrong)" % wrong)
	_check(bad_wire == 0, "on the wire, both writers give the same bytes for them (%d differ)" % bad_wire)
	_check(bad_read == 0, "and both readers read them back the same, rebuilding exactly (%d wrong)" % bad_read)
	_check(patched > count / 3, "most changed int arrays went as a patch (%d of %d)" % [patched, count])
	print("        int arrays as entries: %.1f KB whole, %.1f KB as sent (patch or whole, whichever is smaller)" % [whole_bytes / 1024.0, patch_bytes / 1024.0])


# Claude 2026-12-03: broken int array patches off the wire are refused by both readers, and a patch that doesn't fit its baseline
# (another kind or size, an index past the end, a slot overflowing) is refused when applied.
func _check_hostile_int_patches() -> void:
	var tag := NetPackets.Tag.INT_ARRAY_PATCH
	var cases: Array[PackedByteArray] = [
		PackedByteArray([1, tag, 0, 4, 1, 9, 2]), # index 9 in a 4-slot array
		PackedByteArray([1, tag, 2, 4, 1, 0, 2]), # kind 2
		PackedByteArray([1, tag, 0, 4, 1, 0, 255, 255, 255, 255, 255, 255, 255, 255, 255, 1]), # a change over 9 bytes
		PackedByteArray([1, tag, 1, 4, 1, 0, 255, 255, 255, 255, 255, 255, 255, 255, 127]), # a change of -2^62: past the limit
		PackedByteArray([1, tag, 0, 4, 2, 0, 2]), # cut short
		PackedByteArray([1, tag, 0, 4, 5, 0, 2, 1, 2, 2, 2, 3, 2, 0, 2]), # more slots than the array
		PackedByteArray([1, tag, 0, 0, 0]), # an empty array
	]
	var refused := 0
	for bytes in cases:
		var read: Variant = NetPackets.read_list(NetPackets.reader(bytes))
		_codec.begin_read(bytes)
		var native: Variant = _codec.read_list()
		if not (read is Array) and not (native is Array):
			refused += 1
	_check(refused == cases.size(), "broken int array patches are refused by both readers (%d of %d)" % [refused, cases.size()])
	var base := PackedInt32Array([1, 2, 3])
	var fits := [&"~i", 0, 3, PackedInt64Array([1, 5])]
	_check(NetDeltas.apply_int_patch(base, fits) == PackedInt32Array([1, 7, 3]), "an int array patch applies to its baseline")
	_check(NetDeltas.apply_int_patch(PackedInt32Array([1, 2, 3, 4]), fits) == PackedInt32Array([1, 7, 3])
		and NetDeltas.apply_int_patch(PackedInt32Array([1]), fits) == PackedInt32Array([1, 5, 0]), "cut or grown to its size first")
	var too_big := PackedInt32Array()
	too_big.resize(300)
	_check(typeof(NetDeltas.apply_int_patch(PackedInt64Array([1, 2, 3]), fits)) == TYPE_NIL
		and typeof(NetDeltas.apply_int_patch(too_big, fits)) == TYPE_NIL
		and typeof(NetDeltas.apply_int_patch(PackedInt32Array([1, 2147483647, 3]), fits)) == TYPE_NIL
		and typeof(NetDeltas.apply_int_patch(TickStateComponent.MISSING, fits)) == TYPE_NIL,
		"and is refused on another kind, a baseline over 255 slots, a slot overflowing, or no baseline")


# Claude 2026-12-03: int arrays whole in their compact layout (each number a zigzagged variable-length int over the full 64 bits):
# the same bytes from both writers, read back exactly by both readers, the edges of 64 and 32 bits included; and broken ones refused.
func _check_int_arrays_whole(count: int) -> void:
	var bad := 0
	var compact := 0
	var generic := 0
	for n in count:
		var wide := _rng.randf() < 0.5
		var value: Variant = _random_int_array(_rng.randi_range(0, 30), wide)
		if wide and _rng.randf() < 0.3:
			value.append(9223372036854775807)
			value.append(-9223372036854775807 - 1)
			value.append(-1)
		elif not wide and _rng.randf() < 0.3:
			value.append(2147483647)
			value.append(-2147483648)
		var buffer := NetPackets.new_buffer()
		NetPackets.write_value(buffer, value, StateEncoding.RAW)
		_codec.begin_write()
		_codec.write_list([value], [StateEncoding.RAW])
		var native_bytes: PackedByteArray = _codec.get_written()
		var read: Variant = NetPackets.read_value(NetPackets.reader(buffer.data_array))
		_codec.begin_read(native_bytes)
		var native_read: Variant = _codec.read_list()
		if native_bytes.slice(1) != buffer.data_array or not _same(read, value) or not (native_read is Array) \
				or not _same(native_read[0], value) or buffer.data_array.size() != NetPackets.int_array_bytes(value):
			bad += 1
		compact += buffer.data_array.size()
		generic += var_to_bytes(value).size() + 5
	_check(bad == 0, "int arrays whole: both writers give the same bytes and both readers read them back exactly (%d of %d wrong)" % [bad, count])
	print("        int arrays whole: %.1f KB compact, %.1f KB in Godot's encoding" % [compact / 1024.0, generic / 1024.0])
	var tag := NetPackets.Tag.INT_ARRAY
	var cases: Array[PackedByteArray] = [
		PackedByteArray([1, tag, 2, 1, 0]), # kind 2
		PackedByteArray([1, tag, 0, 2, 4]), # cut short
		PackedByteArray([1, tag, 1, 1, 255, 255, 255, 255, 255, 255, 255, 255, 255, 2]), # a 10th byte past bit 63
		PackedByteArray([1, tag, 0, 1, 255, 255, 255, 255, 31]), # past 32 bits in a PackedInt32Array
	]
	var refused := 0
	for bytes in cases:
		var gd: Variant = NetPackets.read_list(NetPackets.reader(bytes))
		_codec.begin_read(bytes)
		if not (gd is Array) and not (_codec.read_list() is Array):
			refused += 1
	_check(refused == cases.size(), "broken int arrays are refused by both readers (%d of %d)" % [refused, cases.size()])


func _random_section() -> Array:
	var section: Array = []
	for i in _rng.randi_range(0, 12):
		var record: Array = ["Ability%02d" % i, 0 if _rng.randf() < 0.7 else _rng.randi_range(1, 1 << 40), &""]
		for k in _rng.randi_range(0, 8):
			record.append(_rng.randi_range(-1, 50000))
		section.append(record)
	return section


func _check_cut_short_packets(count: int) -> void:
	var differences := 0
	var cuts := 0
	for n in count:
		var list := _random_list()
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, list[0], list[1])
		var whole := buffer.data_array
		for cut in whole.size():
			var part := whole.slice(0, cut)
			_codec.begin_read(part)
			if not _same_lists(NetPackets.read_list(NetPackets.reader(part)), _codec.read_list()):
				differences += 1
			cuts += 1
	_check(differences == 0, "cut short packets: %d of %d read differently" % [differences, cuts])
	print("%d cut short packets: same answer from both" % cuts)


## Random bytes, mostly with believable tags. Godot prints errors for the ones that pretend to hold a Variant; that's fine.
func _check_garbage(count: int) -> void:
	var differences := 0
	for n in count:
		var bytes := PackedByteArray()
		bytes.resize(_rng.randi_range(0, 40))
		for i in bytes.size():
			bytes[i] = _rng.randi_range(0, 11) if _rng.randf() < 0.5 else _rng.randi_range(0, 255)
		if bytes.size() > 0:
			bytes[0] = _rng.randi_range(0, 6)
		_codec.begin_read(bytes)
		if not _same_lists(NetPackets.read_list(NetPackets.reader(bytes)), _codec.read_list()):
			differences += 1
	_check(differences == 0, "garbage: %d of %d read differently" % [differences, count])
	print("%d garbage packets: same answer from both" % count)
	# Purely random bytes almost never claim a length that fits, so these aim straight at the branch holding a Godot value.
	var aimed_differences := 0
	for n in 500:
		var payload := PackedByteArray()
		payload.resize(_rng.randi_range(0, 24))
		for i in payload.size():
			payload[i] = _rng.randi_range(0, 255) if _rng.randf() < 0.5 else _rng.randi_range(0, 40)
		var buffer := StreamPeerBuffer.new()
		buffer.put_u8(2)
		buffer.put_u8(NetPackets.Tag.OTHER)
		var lengths: Array[int] = [payload.size(), payload.size(), payload.size() + 1, -1, 2147483647]
		buffer.put_32(lengths[_rng.randi_range(0, lengths.size() - 1)])
		buffer.put_data(payload)
		buffer.put_u8(NetPackets.Tag.BOOL_TRUE)
		var bytes := buffer.data_array
		_codec.begin_read(bytes)
		if not _same_lists(NetPackets.read_list(NetPackets.reader(bytes)), _codec.read_list()):
			aimed_differences += 1
	_check(aimed_differences == 0, "aimed garbage: %d of 500 read differently" % aimed_differences)
	print("500 packets with a bad Godot value inside: same answer from both")


func _check_oversized_list() -> void:
	var values: Array = []
	for i in 300:
		values.append(i)
	var buffer := NetPackets.new_buffer()
	NetPackets.write_list(buffer, values, [])
	_codec.begin_write()
	_codec.write_list(values, [])
	_check(_codec.get_written() == buffer.data_array, "a list over the 255 limit is cut the same way")


func _check_world() -> void:
	# Claude 2026-11-07: was 37. Health (1 to 100) now takes 2 bytes instead of 5, as an INT8.
	# Claude 2026-12-04: 28 bytes a pawn and its id: a 4-byte id and two empty lists' counts became one varint of the id and flags,
	# 2 bytes for ids 1000-1023 and 3 from 1024 (protocol 10). Claude 2026-12-06 (R3, protocol 13): each id a gap from the one
	# before, so 2 bytes for the first (1000) and 1 for each after it.
	_check(_world_bytes.size() == PAWNS * 28 + 2 + (PAWNS - 1), "the test world is 28 bytes a pawn and its id (%d)" % _world_bytes.size())
	_check(_write_native() == _world_bytes, "whole world, one call: same bytes")

	var expected: Variant = _read_gdscript()
	_check(expected != null and expected.size() == PAWNS, "reading, NetPackets: the whole world")
	_check(_same_worlds(expected, _codec.read_world(_world_bytes, 0, PAWNS)), "reading, one call: same values")

	# A snapshot has a header in front, and the game hands over where the entities start.
	var with_header := PackedByteArray([9, 9, 9])
	with_header.append_array(_world_bytes)
	_check(_same_worlds(expected, _codec.read_world(with_header, 3, PAWNS)), "reading, one call: starts where it's told")

	# Broken snapshots: both must refuse the same ones.
	var differences := 0
	for cut_at in [0, 1, 3, 4, 5, 36, 37, 38, 40, 200, _world_bytes.size() - 1]:
		var part := _world_bytes.slice(0, cut_at)
		var script_answer: Variant = NetPackets.read_world(NetPackets.reader(part), PAWNS)
		if _codec.read_world(part, 0, PAWNS) != null or script_answer != null:
			differences += 1
	_check(differences == 0, "reading, one call: refuses a snapshot that's too short, like NetPackets")
	_check(_codec.read_world(_world_bytes, 0, 65535) == null, "reading, one call: refuses a count the bytes can't hold")
	_check(_codec.read_world(_world_bytes, -1, 1) == null and _codec.read_world(_world_bytes, _world_bytes.size() + 1, 0) == null, "reading, one call: refuses a start outside the bytes")
	_check(_same_lists(_codec.read_world(_world_bytes, _world_bytes.size(), 0), NetPackets.read_world(NetPackets.reader(_world_bytes), 0)), "reading, one call: no entities gives an empty list")
	var damaged := _world_bytes.duplicate()
	damaged[3] = 200 # not a tag (2 bytes of id and flags, then the state list's count)
	_check(_codec.read_world(damaged, 0, PAWNS) == null and NetPackets.read_world(NetPackets.reader(damaged), PAWNS) == null, "reading, one call: refuses an unknown tag, like NetPackets")
	_check(NetPackets.write_world(_entries.slice(0, 7)).is_empty() and _codec.write_world(_entries.slice(0, 7)).is_empty(), "writing: an incomplete entry writes nothing, in both")


## Claude 2026-12-04: worlds of delta and full entities, with side lists empty or not, written by both twins: the same bytes, and read
## back by both as they were written. Then lists that aren't a delta's shape (written plain), and hostile framing.
func _check_delta_worlds(count: int) -> void:
	var write_differences := 0
	var read_differences := 0
	var plain := 0
	var from_other := 0
	var framing_differences := 0 # Claude 2026-12-06 (R3)
	var framed_with_common := 0
	for n in count:
		var entries: Array = []
		# Claude 2026-12-06 (R3): ids ascending, as a part's are (each written as its gap from the one before).
		var world_ids: Array = []
		for e in _rng.randi_range(1, 6):
			world_ids.append(_rng.randi_range(0, 70000) if _rng.randf() < 0.9 else 0x7FFFFFFF)
		world_ids.sort()
		for world_id: int in world_ids:
			var id := world_id
			var state: Array
			var encodings: Array
			if _rng.randf() < 0.75:
				var random: Array = _random_list()
				var now: Array = random[0]
				var then := now.duplicate()
				for i in then.size():
					if _rng.randf() < 0.4:
						then[i] = _random_value()
				var lists: Array = NetDeltas.delta_state_lists(now, then, random[1], _rng.randi_range(0, 300))
				if lists.is_empty():
					continue
				id |= NetPackets.DELTA_ID_BIT
				state = lists[0]
				encodings = lists[1]
				if _rng.randf() < 0.1:
					state = state.duplicate()
					state[0] = &"not a tick" # not a delta's shape: goes as a plain list
					plain += 1
				elif _rng.randf() < 0.3: # Claude 2026-12-04: from another entity's baseline (ticks back, its id)
					state = state.duplicate()
					state[0] = Vector2i(state[0], _rng.randi_range(0, 70000) if _rng.randf() < 0.9 else 0x7FFFFFFF)
					from_other += 1
			else:
				var random: Array = _random_list()
				state = random[0]
				encodings = random[1]
			var sync: Array = _random_list() if _rng.randf() < 0.3 else [[], []]
			var input: Array = _random_list() if _rng.randf() < 0.2 else [[], []]
			var custom: Array = _random_list()[0] if _rng.randf() < 0.2 else []
			entries.append_array([id, state, encodings, sync[0], sync[1], input[0], input[1], custom])
		var script_bytes := NetPackets.write_world(entries)
		var native_bytes := _codec.write_world(entries)
		if script_bytes != native_bytes:
			write_differences += 1
			continue
		@warning_ignore("integer_division")
		var entities := entries.size() / NetPackets.WORLD_ENTRY_SIZE
		var from_script: Variant = NetPackets.read_world(NetPackets.reader(script_bytes), entities)
		if not _same_worlds(from_script, _codec.read_world(script_bytes, 0, entities)):
			read_differences += 1
			continue
		# Each entity reads back as written: its id with the delta bit, and each list's length (the values are rounded by their
		# encodings, so the twins agreeing on them is the check above).
		for e in entities:
			var at := e * NetPackets.WORLD_ENTRY_SIZE
			var item: Array = from_script[e]
			if item[0] != entries[at] or item[1].size() != (entries[at + 1] as Array).size() or item[2].size() != (entries[at + 3] as Array).size() \
					or item[3].size() != (entries[at + 5] as Array).size() or item[4].size() != (entries[at + 7] as Array).size() \
					or (not (entries[at + 1] as Array).is_empty() and entries[at + 1][0] is Vector2i and not _same(item[1][0], entries[at + 1][0])): # a like entity's id comes back
				read_differences += 1
				break
		# Claude 2026-12-06 (R3): the same world as a snapshot part, from each entity written alone and handed over out of order: the
		# twins frame it alike (sorted by id, ids as gaps, the common ticks back left out), and both read it back as the world itself.
		var unique := {}
		for world_id: int in world_ids:
			unique[world_id] = true
		if unique.size() == world_ids.size():
			var chunks: Array[PackedByteArray] = []
			var chunk_ids := PackedInt32Array()
			for e in entities:
				var at := e * NetPackets.WORLD_ENTRY_SIZE
				chunks.append(NetPackets.write_world(entries.slice(at, at + NetPackets.WORLD_ENTRY_SIZE)))
				chunk_ids.append(int(entries[at]) & 0x7FFFFFFF)
			chunks.reverse()
			chunk_ids.reverse()
			var common := NetPackets.common_ticks_back(chunks)
			var framed: Array = NetPackets.frame_part(chunks, chunk_ids, common)
			if common != _codec.common_ticks_back(chunks) or framed != _codec.frame_part(chunks, chunk_ids, common):
				framing_differences += 1
			elif not _same_worlds(from_script, NetPackets.read_world(NetPackets.reader(framed[0]), entities, common)) \
					or not _same_worlds(from_script, _codec.read_world(framed[0], 0, entities, common)):
				framing_differences += 1
			elif common > 0 and (framed[0] as PackedByteArray).size() < script_bytes.size() + entities:
				framed_with_common += 1
	_check(framing_differences == 0, "delta worlds as parts: %d of %d framed differently by the twins or read back wrong" % [framing_differences, count])
	_check(framed_with_common > 0, "delta worlds as parts: some left their common ticks back out (%d)" % framed_with_common)
	_check(write_differences == 0, "delta worlds: %d of %d written differently by the twins" % [write_differences, count])
	_check(read_differences == 0, "delta worlds: %d of %d read back wrong or differently" % [read_differences, count])
	_check(plain > 0, "delta worlds: lists not of a delta's shape were tried (%d)" % plain)
	_check(from_other > 0, "delta worlds: deltas from another entity were tried (%d)" % from_other)

	# Hostile framing: both refuse it.
	var hostile: Array[PackedByteArray] = []
	var buffer := NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(NetPackets.MAX_DELTA_MASKS + 1) # too many masks
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(1)
	NetPackets.put_varint(buffer, 2)
	NetPackets.put_varint(buffer, 1 << NetDeltas.MASK_BITS) # a mask too wide
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (0x80000000 << 4)) # an id past 31 bits
	buffer.put_u8(0)
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(128 | 1) # from another entity...
	NetPackets.put_varint(buffer, 2)
	NetPackets.put_varint(buffer, 0x80000000) # ...whose id is past 31 bits
	NetPackets.put_varint(buffer, 0)
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(128) # from another entity, with no masks
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(9)
	NetPackets.put_varint(buffer, 2)
	for m in 9:
		NetPackets.put_varint(buffer, (1 << NetDeltas.MASK_BITS) - 1) # 270 values: more than a list holds
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	NetPackets.put_varint(buffer, (5 << 4) | 1)
	buffer.put_u8(1)
	NetPackets.put_varint(buffer, 2)
	NetPackets.put_varint(buffer, 3) # two values promised, none there
	hostile.append(buffer.data_array)
	buffer = NetPackets.new_buffer()
	for b in 10:
		buffer.put_u8(255) # a varint that never ends
	hostile.append(buffer.data_array)
	var refused := 0
	for bytes in hostile:
		if NetPackets.read_world(NetPackets.reader(bytes), 1) == null and _codec.read_world(bytes, 0, 1) == null:
			refused += 1
	_check(refused == hostile.size(), "delta worlds: hostile framing refused by both (%d of %d)" % [refused, hostile.size()])


func _same_worlds(a: Variant, b: Variant) -> bool:
	if a == null or b == null or a.size() != b.size():
		return false
	for i in a.size():
		if a[i][0] != b[i][0]:
			return false
		for part in range(1, 5):
			if not _same_lists(a[i][part], b[i][part]):
				return false
	return true


# --- The test world --------------------------------------------------------------------------------

func _make_world() -> void:
	for i in PAWNS:
		var position := Vector3(_rng.randf_range(-200, 200), _rng.randf_range(0, 30), _rng.randf_range(-200, 200)).snapped(MM_VECTOR)
		var velocity := Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-3, 3), _rng.randf_range(-6, 6)).snapped(MM_VECTOR)
		var yaw: float = StateEncoding.quantize(_rng.randf_range(-PI, PI), StateEncoding.ANGLE_U16)
		var grounded := _rng.randf() < 0.8
		var health := _rng.randi_range(1, 100)
		_ids.append(1000 + i)
		_states.append([position, velocity, yaw, grounded])
		_syncs.append([health])
	_entries.resize(PAWNS * NetPackets.WORLD_ENTRY_SIZE)
	_world_bytes = _write_gdscript()


# --- The ways of writing a world -------------------------------------------------------------------

## Gathering is part of a snapshot, so it's in every timing that needs it.
func _fill_entries() -> void:
	var at := 0
	for i in PAWNS:
		_entries[at] = _ids[i]
		_entries[at + 1] = _states[i]
		_entries[at + 2] = _state_encodings
		_entries[at + 3] = _syncs[i]
		_entries[at + 4] = _sync_encodings
		_entries[at + 5] = _empty
		_entries[at + 6] = _input_encodings
		_entries[at + 7] = _empty
		at += NetPackets.WORLD_ENTRY_SIZE


func _write_gdscript() -> PackedByteArray:
	_fill_entries()
	return NetPackets.write_world(_entries)


func _write_native() -> PackedByteArray:
	_fill_entries()
	return _codec.write_world(_entries)


# --- The ways of reading a world -------------------------------------------------------------------

func _read_gdscript() -> Variant:
	return NetPackets.read_world(NetPackets.reader(_world_bytes), PAWNS)


# --- Part two: timings -----------------------------------------------------------------------------

func _print_timings() -> void:
	var writers: Array = [
		["GDScript (NetPackets, the fallback)", _write_gdscript],
		["C++, one call for the world (what the game uses)", _write_native],
	]
	var readers: Array = [
		["GDScript (NetPackets, the fallback)", _read_gdscript],
		["C++, one call for the world (what the game uses)", func() -> Variant: return _codec.read_world(_world_bytes, 0, PAWNS)],
	]
	print("Writing a snapshot, %d bytes a pawn, microseconds per pawn:" % (_world_bytes.size() / PAWNS))
	_print_group(_time_group(writers))
	print("")
	print("Reading a snapshot, microseconds per pawn:")
	_print_group(_time_group(readers))


## Takes turns between the versions, so a slow moment on the computer lands on all of them rather than on one.
func _time_group(versions: Array) -> Array:
	var samples: Array = []
	for version: Array in versions:
		samples.append([])
	for timing in TIMINGS + 1:
		for v in versions.size():
			var work: Callable = versions[v][1]
			var started := Time.get_ticks_usec()
			for round_number in ROUNDS_PER_TIMING:
				work.call()
			if timing > 0: # the first pass only warms things up
				samples[v].append(float(Time.get_ticks_usec() - started) / (ROUNDS_PER_TIMING * PAWNS))
	var results: Array = []
	for v in versions.size():
		samples[v].sort()
		results.append([versions[v][0], samples[v][TIMINGS / 2], samples[v][0], samples[v][TIMINGS - 1]])
	return results


func _print_group(results: Array) -> void:
	var baseline: float = results[0][1]
	print("     middle   (fastest - slowest)   vs NetPackets")
	for result: Array in results:
		print("  %7.2f us   (%6.2f - %6.2f)    %5.1fx   %s" % [result[1], result[2], result[3], baseline / result[1], result[0]])
