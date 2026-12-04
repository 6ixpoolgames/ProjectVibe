## Written by Claude (claude-opus-5-5), 2026-11-23: what the mass battle would cost to send, three ways (netcode spec 19.10, the owner's
## request: profile before choosing). Not pass/fail: it prints tables. Offline and headless, so it measures the data, not a network: run
## mass_battle_net_measure for real bandwidth and the server's sending time.
##
## Each counted tick, from the real game state:
##   - Snapshots (today): every pawn's entry as the server would encode it (NetDeltas.delta_state_lists, NetPackets.write_world),
##     against the previous snapshot, as a client that acknowledges quickly would have it; how many entities had no change and what they
##     still cost; which state entries cost the most; and how well a whole snapshot compresses (zstd).
##   - Commands: each AI pawn's applied input, sent when it changes (its changed values, plus 3 bytes to say which pawn). The data a
##     command stream or an input-based replay holds.
##   - Orders, at two levels: decisions (a behaviour switch, a target change), which clients would turn into movement by running the
##     behaviours; and steering (a new path goal, a button pressed), which clients would turn into movement with nav and abilities.
##     Sized at 3 bytes for the pawn, 1 for the kind, then a goal as three 24-bit centimetre values (9), a target as a 24-bit id (3), a
##     behaviour or button as 1. Estimates of a format that doesn't exist yet.
## Snapshot framing (packet headers, parts) and acknowledgements aren't counted; the order and command sizes are what a design could
## reach, not measured packets.
##
## Run from the project folder, headless, with a fixed frame time so game time doesn't depend on speed:
##   godot --headless --fixed-fps 60 --path . "res://assets/scripts/samples/tests/net_cost_measure.tscn" -- --size=100
## Settings, after "--": --size=N (each faction's soldiers, 100), --seconds=N (40), --from=N (seconds before counting, 10),
## --spawn-distance=N (40: the factions meet within seconds, so it's the fight that's measured; 300 is the march), --snapshot-rate=N (30).
## The load ladder is pinned (every AI pawn every tick), so the numbers don't depend on this machine's speed.
## Test code: it reaches into TickStateComponent and the AI's PathFollower the way tests do (docs/TEST_AND_DEBUG_CODE.md).
extends Node

const PAWN_BYTES := 3
const KIND_BYTES := 1
const GOAL_BYTES := 9
const TARGET_BYTES := 3
const SMALL_BYTES := 1

var _size := 100
var _seconds := 40
var _from := 10
var _spawn_distance := 40.0
var _snapshot_rate := 30
var _interval := 2

var _snapshots := 0
var _pawn_snapshots := 0
var _snapshot_bytes := 0
var _compressed_bytes := 0
var _full_entities := 0
var _full_bytes := 0
var _unchanged_entities := 0
var _unchanged_bytes := 0
var _entry_bytes := {} # state entry -> value bytes sent for it
var _delta_entities := 0 # changed entities sent as a delta
var _delta_bytes := 0 # their bytes, framing and values
var _delta_value_bytes := 0 # of which the changed values
var _vector_sizes := {} # Claude 2026-12-04: a changed position by how it went: "8-bit steps", "16-bit steps", "whole"
var _angle_steps := {} # Claude 2026-12-04: a changed yaw by its change in angle_u16 steps: "<128", "<32768"
var _entry_names := {} # TickStateComponent -> its state entries, without the pawn-specific part

var _ticks := 0
var _ai_pawn_ticks := 0
var _command_bytes := 0
var _commands := 0
var _decisions := {"behaviour": 0, "target": 0}
var _steering := {"goal": 0, "press": 0}
var _last := {} # pawn instance id -> [behaviour, target id, goal, held_actions]


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var value: String = parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"size":
				_size = int(value)
			"seconds":
				_seconds = int(value)
			"from":
				_from = int(value)
			"spawn-distance":
				_spawn_distance = float(value)
			"snapshot-rate":
				_snapshot_rate = maxi(int(value), 1)
	# Every entity keeps its history offline, so a snapshot can be priced against the previous one.
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is NetworkEntity:
			(node as NetworkEntity).keep_history_offline = true)
	if GameMode.replay_recorder:
		GameMode.replay_recorder.enabled = false
	TickDriver.load_step_override = 1
	_run.call_deferred()


func _run() -> void:
	var arena: Node = load("res://assets/scenes/samples/mass_battle_sample.tscn").instantiate()
	arena.team_size = _size
	add_child(arena)
	arena.spawn_distance = _spawn_distance
	await get_tree().physics_frame
	arena._start_offline()
	# Claude 2026-12-03: the mass battle starts behind a loading phase now (MatchStarter): measure from when play begins.
	while TickDriver.waiting_to_begin_play:
		await get_tree().physics_frame
	var rate := TickDriver.get_tick_rate()
	_interval = maxi(1, roundi(float(rate) / _snapshot_rate))
	print("[cost] %d a faction, spawns %d m out, %d s counted from %d s, %d ticks a second, a snapshot every %d ticks" % [_size,
		roundi(_spawn_distance), _seconds - _from, _from, rate, _interval])
	TickDriver.after_tick.connect(_on_after_tick)
	for i in _seconds * rate:
		await get_tree().physics_frame
	TickDriver.after_tick.disconnect(_on_after_tick)
	_print_results(rate)
	get_tree().quit(0)


func _on_after_tick(_dt: float, tick: int) -> void:
	var counting := tick >= _from * TickDriver.get_tick_rate()
	if counting:
		_ticks += 1
	var snapshot := PackedByteArray()
	var is_snapshot_tick := counting and tick % _interval == 0
	for node in get_tree().get_nodes_in_group(Pawn.GROUP):
		var pawn := node as Pawn
		var entity := pawn.get_network_entity() if pawn else null
		if entity == null or entity.state == null:
			continue
		if is_snapshot_tick:
			snapshot.append_array(_price_snapshot_entry(entity, tick))
		_note_ai(pawn, entity.state, tick, counting)
	if is_snapshot_tick:
		_snapshots += 1
		_snapshot_bytes += snapshot.size()
		_compressed_bytes += snapshot.compress(FileAccess.COMPRESSION_ZSTD).size()


# One pawn's entry, encoded as the server would send it this snapshot: in full if it has nothing saved from the previous one, else as
# its changes. Returns the bytes, and counts them.
func _price_snapshot_entry(entity: NetworkEntity, tick: int) -> PackedByteArray:
	var state := entity.state
	# Claude 2026-11-30: as a client that only draws the pawn gets it: owner_only entries left out (NetDeltas.without_hidden).
	var hidden := state.get_hidden_entries(false)
	var now := NetDeltas.without_hidden(state.get_state_values(tick), hidden)
	var encodings := state.get_state_encodings()
	var sync := [state.get_sync_values(), state.get_sync_encodings(), [], [], state.get_custom_values(tick)]
	var then := NetDeltas.without_hidden(state.get_state_values(tick - _interval), hidden) if state.has_state(tick - _interval) else []
	var entry: Array
	var lists: Array = []
	var full := then.size() != now.size()
	if full:
		entry = [entity.entity_id, now, encodings]
	else:
		lists = NetDeltas.delta_state_lists(now, then, encodings, _interval)
		entry = [entity.entity_id | NetworkSession.DELTA_ID_BIT, lists[0], lists[1]]
	entry.append_array(sync)
	var bytes := NetPackets.write_world(entry) # one entity's items, laid out flat as the server's snapshot lists them
	_pawn_snapshots += 1
	if full:
		_full_entities += 1
		_full_bytes += bytes.size()
		_note_full_records(entity, now)
		return bytes
	if now == then:
		_unchanged_entities += 1
		# Claude 2026-11-30: left out of the snapshot (NetworkSession.skip_unchanged_entities), apart from its refresh now and then.
		if NetworkSession.skip_unchanged_entities:
			return PackedByteArray()
		_unchanged_bytes += bytes.size()
		return bytes
	var names := _entry_names_of(state)
	# Claude 2026-12-04: each changed value as the delta really holds it (a vector as its change in steps), and framing apart.
	var delta_list: Array = lists[0]
	var delta_codes: Array = lists[1]
	var masks := ceili(now.size() / float(NetworkSession.DELTA_MASK_BITS))
	var next := 1 + masks
	_delta_entities += 1
	_delta_bytes += bytes.size()
	for i in now.size():
		if typeof(now[i]) == typeof(then[i]) and now[i] == then[i]:
			continue
		var sent: Variant = delta_list[next]
		var sent_code: StringName = delta_codes[next]
		next += 1
		var sent_buffer := NetPackets.new_buffer()
		NetPackets.write_value(sent_buffer, sent, sent_code)
		_delta_value_bytes += sent_buffer.data_array.size()
		if now[i] is Vector3:
			var how := "whole"
			if sent is Vector3i:
				how = "8-bit steps" if absi(sent.x) <= 127 and absi(sent.y) <= 127 and absi(sent.z) <= 127 else "16-bit steps"
			_vector_sizes[how] = int(_vector_sizes.get(how, 0)) + 1
		elif now[i] is float and then[i] is float and i < encodings.size() and encodings[i] == StateEncoding.ANGLE_U16:
			var steps := absi(roundi(wrapf(now[i] - then[i], -PI, PI) / StateEncoding.U16_STEP))
			var band := "<64" if steps < 64 else ("<8192" if steps < 8192 else ">=8192")
			_angle_steps[band] = int(_angle_steps.get(band, 0)) + 1
		var buffer := NetPackets.new_buffer()
		# Claude 2026-11-30: a record section (the ability section) is sent as a patch of its changed records, so price that.
		if NetDeltas.is_record_section(now[i]) and NetDeltas.is_record_section(then[i]):
			NetPackets.write_value(buffer, NetDeltas.record_patch(now[i], then[i]), StateEncoding.RAW)
			_price_record_fields(entity, now[i], then[i])
		else:
			# Claude 2026-12-03: an int array goes as its patch when that's smaller (NetDeltas.int_array_patch), so price that.
			var int_patch: Variant = NetDeltas.int_array_patch(now[i], then[i])
			NetPackets.write_value(buffer, sent, sent_code)
			_note_int_array(names[i] if i < names.size() else "?", now[i], then[i], int_patch)
		var name: String = names[i] if i < names.size() else "?"
		_entry_bytes[name] = int(_entry_bytes.get(name, 0)) + buffer.data_array.size()
	return bytes


var _record_field_bytes := {} # "ability.field" -> bytes, inside the ability section
var _int_array_kinds := {} # entry name -> {"type": count, "patched": count, "grew": count, "shrank": count, "same size": count}


# Claude 2026-12-03: for each changed entry, its type and, for an int array, how it changed and whether it went as a patch.
func _note_int_array(name: String, now: Variant, then: Variant, int_patch: Variant) -> void:
	var counts: Dictionary = _int_array_kinds.get_or_add(name, {})
	var type_name := type_string(typeof(now))
	counts[type_name] = int(counts.get(type_name, 0)) + 1
	if now is PackedInt64Array or now is PackedInt32Array:
		var how := "same size" if then is Array or typeof(then) != typeof(now) or now.size() == then.size() else ("grew" if now.size() > then.size() else "shrank")
		counts[how] = int(counts.get(how, 0)) + 1
		if int_patch is Array:
			counts["patched"] = int(counts.get("patched", 0)) + 1


# Claude 2026-12-03: each changed value of each record, priced alone, under its ability's field name (test code reaching into
# AbilityBase._record_fields, the way tests do). Record layout: name, origin, grant source, then the fields.
var _full_record_parts := {} # Claude 2026-12-04: a full pawn's ability section, by part: "names", "origin uids", "sources", "fields", "framing"
var _full_sections := 0
var _section_example := ""


# Claude 2026-12-04: what a pawn sent in full spends on its ability section, part by part (lever 2 of the bandwidth proposal).
func _note_full_records(entity: NetworkEntity, now: Array) -> void:
	for value: Variant in now:
		if not NetDeltas.is_record_section(value):
			continue
		_full_sections += 1
		var whole := NetPackets.new_buffer()
		NetPackets.write_value(whole, value, StateEncoding.RAW)
		var parts := {"names": 0, "origin uids": 0, "sources": 0, "fields": 0}
		for record: Array in value:
			parts["names"] += 1 + String(record[0]).to_utf8_buffer().size()
			var uid := NetPackets.new_buffer()
			NetPackets.write_value(uid, record[1], StateEncoding.RAW)
			parts["origin uids"] += uid.data_array.size()
			parts["sources"] += 1 + String(record[2]).to_utf8_buffer().size()
			for k in range(3, record.size()):
				var field := NetPackets.new_buffer()
				NetPackets.write_value(field, record[k], StateEncoding.AUTO)
				parts["fields"] += field.data_array.size()
		var counted := 0
		for part: String in parts:
			_full_record_parts[part] = int(_full_record_parts.get(part, 0)) + parts[part]
			counted += parts[part]
		_full_record_parts["framing"] = int(_full_record_parts.get("framing", 0)) + whole.data_array.size() - counted
		if _section_example == "":
			_section_example = "%d records, %d bytes: %s" % [(value as Array).size(), whole.data_array.size(), str(value).left(700)]


func _price_record_fields(entity: Node, now: Array, then: Array) -> void:
	var pawn := entity.get_parent() as Pawn
	var manager: Node = pawn.ability_manager if pawn else null
	var before := {}
	for record: Array in then:
		before[record[0]] = record
	for record: Array in now:
		var old: Array = before.get(record[0], [])
		if old.size() != record.size():
			continue
		var ability: Node = manager.get_node_or_null(NodePath(record[0])) if manager else null
		var field_names: PackedStringArray = ability.get("_record_fields") if ability else PackedStringArray()
		for k in range(1, record.size()):
			if typeof(record[k]) == typeof(old[k]) and record[k] == old[k]:
				continue
			var buffer := NetPackets.new_buffer()
			var int_patch: Variant = NetDeltas.int_array_patch(record[k], old[k]) # as it's sent: an int array's patch when smaller
			NetPackets.write_value(buffer, int_patch if int_patch is Array else record[k], StateEncoding.RAW)
			var field := field_names[k - 3] if k >= 3 and k - 3 < field_names.size() else str(k)
			var key := "%s.%s" % [record[0], field]
			_record_field_bytes[key] = int(_record_field_bytes.get(key, 0)) + buffer.data_array.size() + 1 # +1: its bit and index, roughly


func _entry_names_of(state: TickStateComponent) -> Array:
	if not _entry_names.has(state):
		var names: Array = []
		for p in state._states:
			names.append(String(p.entry).replace("AbilityManager/", ""))
		_entry_names[state] = names
	return _entry_names[state]


# An AI pawn's command (its applied input, when it changes) and its orders (decisions and steering) this tick.
func _note_ai(pawn: Pawn, state: TickStateComponent, tick: int, counting: bool) -> void:
	if pawn.controller_manager == null or pawn.controller_manager.has_player() or pawn.ai == null or pawn.is_dead():
		return
	var id := pawn.get_instance_id()
	var behaviours := pawn.ai.behaviour_manager
	var running: Variant = behaviours.get_running_behaviour() if behaviours else null
	var target := pawn.ai.current_target
	var navigation: PathFollower = pawn.controller_manager.get_path_follower() if pawn.controller_manager else null # Claude 2026-11-27: the running move step's (pawn spec 16.10 step 7)
	var goal: Variant = navigation._goal if navigation and navigation._state != PathFollower.PathState.NONE else null
	var held := pawn.controller_manager.held_actions
	var now := [running, target.get_instance_id() if is_instance_valid(target) else 0, goal, held]
	var last: Array = _last.get(id, [])
	_last[id] = now
	if not counting:
		return
	_ai_pawn_ticks += 1
	# The command: the input list, as changes since last tick.
	var inputs := state.get_input_values(tick)
	var before := state.get_input_values(tick - 1)
	if not inputs.is_empty() and inputs.size() == before.size() and inputs != before:
		var lists: Array = NetDeltas.delta_state_lists(inputs, before, state.get_input_encodings(), 1)
		var buffer := NetPackets.new_buffer()
		NetPackets.write_list(buffer, lists[0], lists[1])
		_commands += 1
		_command_bytes += PAWN_BYTES + buffer.data_array.size()
	if last.is_empty():
		return
	if now[0] != last[0]:
		_decisions["behaviour"] += 1
	if now[1] != last[1]:
		_decisions["target"] += 1
	if now[2] != null and now[2] != last[2]:
		_steering["goal"] += 1
	var pressed: int = now[3] & ~int(last[3]) # buttons down now that weren't
	while pressed != 0:
		_steering["press"] += pressed & 1
		pressed >>= 1


func _print_results(rate: int) -> void:
	var seconds := float(_ticks) / rate
	if seconds <= 0.0 or _snapshots == 0:
		print("[cost] nothing counted")
		return
	var pawns := float(_pawn_snapshots) / _snapshots
	var ai_pawns := float(_ai_pawn_ticks) / maxi(_ticks, 1)
	print("[cost] pawns on average: %.0f, of which AI: %.0f" % [pawns, ai_pawns])
	var per_snapshot := float(_snapshot_bytes) / _snapshots
	print("[cost] snapshots: %.0f bytes each, %.1f KB/s a client at %d a second; %.1f bytes a pawn" % [per_snapshot,
		per_snapshot * _snapshot_rate / 1024.0, _snapshot_rate, per_snapshot / pawns])
	print("[cost]   compressed (zstd, a whole snapshot): %.0f bytes, %.0f%% of it" % [float(_compressed_bytes) / _snapshots,
		100.0 * _compressed_bytes / _snapshot_bytes])
	print("[cost]   unchanged since the last snapshot: %.0f%% of pawn entries, still %.1f bytes each (%.0f%% of all bytes)" % [
		100.0 * _unchanged_entities / _pawn_snapshots, float(_unchanged_bytes) / maxi(_unchanged_entities, 1), 100.0 * _unchanged_bytes / _snapshot_bytes])
	print("[cost]   sent in full (new to the snapshot): %d entries, %.0f bytes each" % [_full_entities, float(_full_bytes) / maxi(_full_entities, 1)])
	var section_parts: Array = []
	for part: String in _full_record_parts:
		section_parts.append("%s %.0f" % [part, float(_full_record_parts[part]) / maxi(_full_sections, 1)])
	print("[cost]   a full pawn's ability section, bytes by part: %s" % ", ".join(section_parts))
	print("[cost]   for example: %s" % _section_example)
	# Claude 2026-12-03: inside the ability section, which fields cost the most (each changed value priced alone).
	var fields: Array = _record_field_bytes.keys()
	fields.sort_custom(func(a, b): return _record_field_bytes[a] > _record_field_bytes[b])
	print("[cost]   inside the ability section, changed values by ability and field (bytes a second a client):")
	for i in mini(fields.size(), 15):
		print("[cost]     %-50s %8.1f KB/s" % [fields[i], _record_field_bytes[fields[i]] / seconds / 1024.0])
	for entry_name: String in _int_array_kinds:
		print("[cost]   changes to %s: %s" % [entry_name, _int_array_kinds[entry_name]])
	var entries: Array = _entry_bytes.keys()
	entries.sort_custom(func(a, b): return _entry_bytes[a] > _entry_bytes[b])
	var changed_values := 0
	for entry in entries:
		changed_values += int(_entry_bytes[entry])
	print("[cost]   changed entities: %.1f bytes each, %.1f of them framing (id, lists, ticks back, masks)" % [
		float(_delta_bytes) / maxi(_delta_entities, 1), float(_delta_bytes - _delta_value_bytes) / maxi(_delta_entities, 1)])
	print("[cost]   changed positions by how they went: %s" % _vector_sizes)
	print("[cost]   changed yaws by their change in angle_u16 steps: %s" % _angle_steps)
	print("[cost]   changed values, by entry (bytes a second a client, share of the values):")
	for i in mini(entries.size(), 10):
		var entry: String = entries[i]
		print("[cost]     %-50s %8.1f KB/s  %4.0f%%" % [entry, _entry_bytes[entry] / seconds / 1024.0,
			100.0 * _entry_bytes[entry] / maxi(changed_values, 1)])
	print("[cost] commands (AI pawns' applied input, when it changes): %.0f a second, %.1f KB/s; %.2f a pawn a second" % [_commands / seconds,
		_command_bytes / seconds / 1024.0, _commands / seconds / maxf(ai_pawns, 1.0)])
	var decision_bytes: float = _decisions["behaviour"] * (PAWN_BYTES + KIND_BYTES + SMALL_BYTES) + _decisions["target"] * (PAWN_BYTES + KIND_BYTES + TARGET_BYTES)
	var steering_bytes: float = _steering["goal"] * (PAWN_BYTES + KIND_BYTES + GOAL_BYTES) + _steering["press"] * (PAWN_BYTES + KIND_BYTES + SMALL_BYTES)
	print("[cost] orders, decisions (behaviour switches %.0f/s, target changes %.0f/s): %.2f KB/s" % [_decisions["behaviour"] / seconds,
		_decisions["target"] / seconds, decision_bytes / seconds / 1024.0])
	print("[cost] orders, steering (new path goals %.0f/s, buttons pressed %.0f/s): %.2f KB/s" % [_steering["goal"] / seconds,
		_steering["press"] / seconds, steering_bytes / seconds / 1024.0])
