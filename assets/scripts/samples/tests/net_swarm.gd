## Written by Claude (claude-opus-5-5), 2026-12-04: a swarm of fake clients in one process, making real traffic to a server, to measure
## what each player costs the server (the lead's brief C1, approved by the owner: the per-client snapshot cost at 50 players). Not
## pass/fail: it prints rows of numbers, as mass_battle_net_measure does, which starts it with --fake-clients=N.
##
## A fake client is one ENet connection under its own SceneMultiplayer (get_tree().set_multiplayer at its own node), so the server sees a
## player like any other: it does the real handshake (HELLO with this build's content hash), gets a pawn, and is sent snapshots. It reads
## each snapshot part only as far as its header and acknowledges it (ACK), as NetSnapshotReceiver does, so its baselines, deltas against
## unacknowledged fulls and deltas from like entities behave as with a real client that reads everything; it never decodes an entity,
## builds a pawn, predicts or draws. Each tick it sends its pawn's input (the layout read from that pawn's scene in this build, the newest
## few as a real client sends them) and every 6 ticks its view (VIEW), from a viewer it moves through the battle (--viewer). While the
## server holds (loading, busy, waiting for players) it says it has built everything it was told of (LOADED). Packets are made and read
## with the session's own helpers (NetworkSession.hello_packet, input_packet, loaded_packet, ping_packet, NetSnapshotReceiver.read_header,
## ack_packet, NetRelevancy.view_packet), so a format change can't leave it behind silently.
##
## Settings, after "--" (the coordinator passes them):
##   --port=N          the server's port on 127.0.0.1
##   --fake-clients=N  how many (4)
##   --seconds=N       how long they stay connected (60)
##   --every=N         seconds between rows (5)
##   --viewer=X        where each viewer goes: fight (circles the middle within 10 m), wander (walks anywhere within 60 m), edge (stands
##                     50-70 m out, looking in), mixed (the three in turn; the default)
##   --latency-ms=N    added each way, per client (0)
##   --loss=F          share of unreliable packets lost each way, 0 to 1 (0)
##   --build-id=X      the run's build id, as every machine of the run uses (mass_battle_net_measure sets it)
##   --compression=X   ENet's compression, as the server's (none, range, fastlz, zlib, zstd; the game's own by default)
##
## Test code: it reaches into the session's private _set_compression and into TickStateComponent's entry parsing (docs/TEST_AND_DEBUG_CODE.md).
extends Node

const ARENA_SCENE := "res://assets/scenes/samples/mass_battle_sample.tscn"
## Lines printed for the coordinator start with this (mass_battle_net_measure's ROW_MARK).
const ROW_MARK := "[measure] "
## Ticks between views, as a real client sends them (NetworkSession.view_interval_ticks at 60 a second).
const VIEW_EVERY_TICKS := 6
## How many inputs a packet carries (NetworkSession.input_redundancy).
const INPUTS_PER_PACKET := 3
## Ticks a client's input is ahead of the server's newest snapshot (NetworkSession.lead_margin_ticks, plus the added latency).
const LEAD_TICKS := 3

var port := 0
var count := 4
var seconds := 60
var every := 5
var viewer_mode := "mixed"
var latency_ms := 0
var loss := 0.0
var _clients: Array[FakeClient] = []
var _ready_to_report := false


func _ready() -> void:
	var compression := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--port="):
			port = int(argument.trim_prefix("--port="))
		elif argument.begins_with("--fake-clients="):
			count = maxi(int(argument.trim_prefix("--fake-clients=")), 1)
		elif argument.begins_with("--seconds="):
			seconds = maxi(int(argument.trim_prefix("--seconds=")), 1)
		elif argument.begins_with("--every="):
			every = maxi(int(argument.trim_prefix("--every=")), 1)
		elif argument.begins_with("--viewer="):
			viewer_mode = argument.trim_prefix("--viewer=")
		elif argument.begins_with("--latency-ms="):
			latency_ms = maxi(int(argument.trim_prefix("--latency-ms=")), 0)
		elif argument.begins_with("--loss="):
			loss = clampf(float(argument.trim_prefix("--loss=")), 0.0, 1.0)
		elif argument.begins_with("--build-id="):
			ProjectSettings.set_setting(NetworkSessionSingleton.BUILD_ID_SETTING, argument.trim_prefix("--build-id="))
		elif argument.begins_with("--compression="):
			compression = argument.trim_prefix("--compression=")
	if compression != "":
		NetworkSession.packet_compression = {"none": 0, "range": 1, "fastlz": 2, "zlib": 3, "zstd": 4}.get(compression, 0)
	if port <= 0:
		_row("swarm: no --port=; nothing to join")
		get_tree().quit(1)
		return
	await prepare_build()
	await run()
	get_tree().quit(0)


## The level a real client loads, made and freed again, so this process registers the same network types in the same order (they are
## part of the content hash a server checks), then the hash worked out once. Nothing of it runs: no fake client joins before it's gone.
func prepare_build() -> void:
	TickDriver.active = false
	var arena: Node = load(ARENA_SCENE).instantiate()
	add_child(arena)
	await get_tree().physics_frame
	NetworkSession.content_hash()
	arena.queue_free()
	await get_tree().process_frame
	TickDriver.active = false


## Connects the fake clients, runs them for seconds and prints a row every few seconds, then their totals.
func run() -> void:
	for i in count:
		var client := FakeClient.new()
		client.name = "FakeClient%d" % (i + 1)
		client.index = i
		client.viewer_mode = viewer_mode if viewer_mode != "mixed" else ["fight", "wander", "edge"][i % 3]
		client.latency_usec = latency_ms * 1000
		client.loss = loss
		add_child(client)
		client.connect_to(port)
		_clients.append(client)
	_row("swarm: %d fake clients joining port %d, viewers %s, latency %d ms each way, loss %.0f%%" % [count, port, viewer_mode, latency_ms, loss * 100.0])
	var started := Time.get_ticks_msec()
	var next_row := started + every * 1000
	FakeClient.busy_usec = 0
	while Time.get_ticks_msec() - started < seconds * 1000:
		await get_tree().physics_frame
		if Time.get_ticks_msec() >= next_row:
			next_row += every * 1000
			@warning_ignore("integer_division") # whole seconds on purpose
			_print_row((Time.get_ticks_msec() - started) / 1000, FakeClient.busy_usec / 10000.0 / every)
			FakeClient.busy_usec = 0
	_print_totals()
	for client in _clients:
		client.leave()
	await get_tree().process_frame


# busy_percent: the share of one core the fake clients' own work took (sending, reading), so a swarm that can't keep up shows.
func _print_row(at_second: int, busy_percent: float) -> void:
	var kb_down: Array[float] = []
	var kb_up: Array[float] = []
	var acks := 0
	var parts := 0
	var welcomed := 0
	var held := 0
	for client in _clients:
		var rates := client.take_rates(every)
		kb_down.append(rates[0])
		kb_up.append(rates[1])
		acks += rates[2]
		parts += rates[3]
		welcomed += 1 if client.welcomed else 0
		held += 1 if client.held else 0
	kb_down.sort()
	kb_up.sort()
	_row("%4ds  swarm  %d of %d welcomed%s, busy %.0f%% of a core   down on the wire a client KB/s: min %.1f, median %.1f, max %.1f   up: median %.1f   snapshot parts %.0f/s a client, acks %.0f/s a client" % [
		at_second, welcomed, _clients.size(), (", %d held" % held) if held > 0 else "", busy_percent, kb_down[0], _median(kb_down),
		kb_down[-1], _median(kb_up), float(parts) / every / maxi(_clients.size(), 1), float(acks) / every / maxi(_clients.size(), 1)])


func _print_totals() -> void:
	var down := 0
	var up := 0
	var refused := 0
	var ended := 0
	for client in _clients:
		down += client.total_down
		up += client.total_up
		refused += 1 if client.refused_reason != "" else 0
		ended += 1 if client.ended else 0
	_row("totals: on the wire %.1f MB down, %.1f MB up across %d fake clients; %d refused, %d lost their connection" % [down / 1048576.0, up / 1048576.0, _clients.size(), refused, ended])
	for client in _clients:
		if client.refused_reason != "":
			_row("        %s refused: %s" % [client.name, client.refused_reason])
			break


static func _median(sorted: Array[float]) -> float:
	if sorted.is_empty():
		return 0.0
	@warning_ignore("integer_division") # the middle one on purpose
	return sorted[sorted.size() / 2] if sorted.size() % 2 == 1 else (sorted[sorted.size() / 2 - 1] + sorted[sorted.size() / 2]) / 2.0


func _row(text: String) -> void:
	print(ROW_MARK + text)


## One fake player: its own connection and SceneMultiplayer, the handshake, acknowledgements, inputs and a moving view.
class FakeClient extends Node:
	## Microseconds every fake client spent on its own work (sending and reading), added up; the swarm reads and clears it each row.
	static var busy_usec := 0
	var index := 0
	var viewer_mode := "fight"
	var latency_usec := 0
	var loss := 0.0
	var welcomed := false
	var held := false
	var ended := false
	var refused_reason := ""
	## Bytes ENet put on the wire, all along.
	var total_down := 0
	var total_up := 0
	var _multiplayer := SceneMultiplayer.new()
	var _enet: ENetMultiplayerPeer = null
	var _random := RandomNumberGenerator.new()
	var _tick_usec := 1000000.0 / 60.0
	var _newest_tick := -1 # the newest snapshot tick any part arrived for
	var _newest_usec := 0 # when it arrived
	var _parts_got := {} # parts of the newest snapshot read, so a duplicate counts once
	var _reads := {} # tick -> NetworkSessionSingleton.PartsRead, for the next ACK
	var _known := {} # entity id -> true: what the server told this client of (for LOADED)
	var _own := {} # entity id -> its input encodings, for the entities this client owns
	var _layouts := {} # [type, definition uid] -> [input encodings, default input values]
	var _sent_inputs := {} # entity id -> the last few input lists sent, newest first
	var _last_input_tick := -1
	var _ticks := 0
	var _next_ping_usec := 0
	var _viewer := Vector3.ZERO
	var _viewer_yaw := 0.0
	var _heading := 0.0
	var _move := Vector3.ZERO
	var _outbox: Array = [] # [release usec, bytes, reliable], for added latency
	var _inbox: Array = [] # [release usec, bytes]
	# Counted since the last row: bytes on the wire down and up, acks sent, snapshot parts read.
	var _down := 0
	var _up := 0
	var _acks := 0
	var _parts := 0

	func _ready() -> void:
		_random.seed = 7919 * (index + 1)
		_heading = _random.randf_range(0.0, TAU)
		match viewer_mode:
			"edge":
				_viewer = Vector3.FORWARD.rotated(Vector3.UP, _heading) * _random.randf_range(50.0, 70.0) + Vector3(0, 2, 0)
			"wander":
				_viewer = Vector3(_random.randf_range(-40.0, 40.0), 2.0, _random.randf_range(-40.0, 40.0))
			_:
				_viewer = Vector3.FORWARD.rotated(Vector3.UP, _heading) * 8.0 + Vector3(0, 2, 0)

	## Joins the server on 127.0.0.1, with its own multiplayer at this node's path.
	func connect_to(server_port: int) -> void:
		_enet = ENetMultiplayerPeer.new()
		if _enet.create_client("127.0.0.1", server_port) != OK:
			refused_reason = "couldn't start a connection"
			return
		NetworkSession._set_compression(_enet) # the same compression as the server, as a real client sets it
		_multiplayer.multiplayer_peer = _enet
		_multiplayer.peer_packet.connect(_on_packet)
		_multiplayer.connected_to_server.connect(func() -> void: _send(NetworkSession.hello_packet(NetworkSession.content_hash()), true))
		_multiplayer.server_disconnected.connect(func() -> void: ended = true)
		get_tree().set_multiplayer(_multiplayer, get_path())

	func leave() -> void:
		if _enet:
			_count_wire()
			_enet.close()
		get_tree().set_multiplayer(null, get_path())

	## [KB/s down, KB/s up, acks, snapshot parts] since the last call, over seconds.
	func take_rates(over_seconds: int) -> Array:
		_count_wire()
		var out := [_down / 1024.0 / over_seconds, _up / 1024.0 / over_seconds, _acks, _parts]
		_down = 0
		_up = 0
		_acks = 0
		_parts = 0
		return out

	func _count_wire() -> void:
		if _enet == null or _enet.host == null:
			return
		var down := int(_enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
		var up := int(_enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
		_down += down
		_up += up
		total_down += down
		total_up += up

	func _physics_process(_delta: float) -> void:
		var now := Time.get_ticks_usec()
		_tick(now)
		busy_usec += Time.get_ticks_usec() - now

	func _tick(now: int) -> void:
		_release(now)
		if not welcomed or ended:
			return
		if held:
			if Engine.get_physics_frames() % 10 == 0:
				_send(NetworkSession.loaded_packet(_known.size()), true)
			return
		if _newest_tick < 0:
			return
		_ticks += 1
		_move_viewer()
		if not _reads.is_empty():
			_send(NetSnapshotReceiver.ack_packet(_reads), false)
			_reads.clear()
			_acks += 1
		_send_inputs(now)
		if _ticks % VIEW_EVERY_TICKS == 0:
			_send(NetRelevancy.view_packet(_viewer, _viewer_yaw), false)
		if now >= _next_ping_usec:
			_next_ping_usec = now + int(NetworkSessionSingleton.PING_INTERVAL * 1000000.0)
			_send(NetworkSession.ping_packet(now), false)

	# Each owned entity's input for the tick the server will run next plus the lead, with the last few before it.
	func _send_inputs(now: int) -> void:
		var server_tick := _newest_tick + floori((now - _newest_usec) / _tick_usec)
		var tick := maxi(server_tick + LEAD_TICKS + ceili(latency_usec / _tick_usec), _last_input_tick + 1)
		_last_input_tick = tick
		for entity_id: int in _own:
			var layout: Array = _own[entity_id]
			var values: Array = (layout[1] as Array).duplicate()
			for i in values.size():
				if values[i] is Vector3:
					values[i] = _move
				elif i < (layout[2] as Array).size() and String(layout[2][i]).ends_with("yaw"):
					values[i] = _viewer_yaw
			var sent: Array = _sent_inputs.get(entity_id, [])
			sent.push_front(values)
			if sent.size() > INPUTS_PER_PACKET:
				sent.resize(INPUTS_PER_PACKET)
			_sent_inputs[entity_id] = sent
			_send(NetworkSession.input_packet(entity_id, tick, _newest_tick, sent, layout[0]), false)

	# The viewer's path: circling the middle, walking about, or standing at the edge; and the pawn's input heading the same way.
	func _move_viewer() -> void:
		var dt := _tick_usec / 1000000.0
		match viewer_mode:
			"fight":
				_heading += 0.15 * dt
				_viewer = Vector3.FORWARD.rotated(Vector3.UP, _heading) * 8.0 + Vector3(0, 2, 0)
				_viewer_yaw = atan2(_viewer.x, _viewer.z) # facing the middle: the camera looks along -z
			"wander":
				if _ticks % 120 == 0:
					_heading += _random.randf_range(-1.2, 1.2)
				var step := Vector3(-sin(_heading), 0, -cos(_heading)) * 4.0 * dt
				_viewer += step
				if Vector2(_viewer.x, _viewer.z).length() > 60.0:
					_heading = atan2(_viewer.x, _viewer.z) # back towards the middle
				_viewer_yaw = _heading
			_:
				_viewer_yaw = atan2(_viewer.x, _viewer.z)
		if _ticks % 120 == 0:
			_move = Vector3(-sin(_viewer_yaw), 0, -cos(_viewer_yaw)) if _random.randf() < 0.7 else Vector3.ZERO

	func _send(bytes: PackedByteArray, reliable: bool) -> void:
		if not reliable and loss > 0.0 and _random.randf() < loss:
			return
		if latency_usec > 0:
			_outbox.append([Time.get_ticks_usec() + latency_usec, bytes, reliable])
		else:
			_send_now(bytes, reliable)

	func _send_now(bytes: PackedByteArray, reliable: bool) -> void:
		if _enet == null or _enet.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			return
		_multiplayer.send_bytes(bytes, 1, MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE)

	func _on_packet(_peer: int, bytes: PackedByteArray) -> void:
		if bytes.is_empty():
			return
		if loss > 0.0 and NetPackets.is_unreliable(bytes[0]) and _random.randf() < loss:
			return
		if latency_usec > 0:
			_inbox.append([Time.get_ticks_usec() + latency_usec, bytes])
		else:
			var started := Time.get_ticks_usec()
			_handle(bytes)
			busy_usec += Time.get_ticks_usec() - started

	# Packets held back for the added latency whose time has come, in order.
	func _release(now: int) -> void:
		while not _outbox.is_empty() and int(_outbox[0][0]) <= now:
			var item: Array = _outbox.pop_front()
			_send_now(item[1], item[2])
		while not _inbox.is_empty() and int(_inbox[0][0]) <= now:
			_handle(_inbox.pop_front()[1])

	func _handle(bytes: PackedByteArray) -> void:
		match int(bytes[0]):
			NetPackets.Type.WELCOME:
				var buffer := NetPackets.reader(bytes)
				buffer.get_u8()
				_tick_usec = 1000000.0 / maxi(buffer.get_u16(), 1)
				welcomed = true
			NetPackets.Type.REFUSED:
				var buffer := NetPackets.reader(bytes)
				buffer.get_u8()
				refused_reason = buffer.get_utf8_string()
			NetPackets.Type.SPAWN:
				_on_spawn(bytes)
			NetPackets.Type.DESPAWN:
				var buffer := NetPackets.reader(bytes)
				buffer.get_u8()
				var entity_id := buffer.get_u32()
				_known.erase(entity_id)
				_own.erase(entity_id)
				_sent_inputs.erase(entity_id)
			NetPackets.Type.OWNER_CHANGED:
				var buffer := NetPackets.reader(bytes)
				buffer.get_u8()
				var entity_id := buffer.get_u32()
				var new_owner := buffer.get_u32()
				if new_owner != _multiplayer.get_unique_id():
					_own.erase(entity_id)
			NetPackets.Type.MATCH_STATE:
				held = bytes.size() >= 2 and bytes[1] != NetPackets.MatchStatus.BEGUN
				if held:
					_send(NetworkSession.loaded_packet(_known.size()), true)
			NetPackets.Type.SNAPSHOT:
				_on_snapshot(bytes)
			NetPackets.Type.PACKED: # Claude 2026-12-05 (N1): packed by the game's own compression
				var raw := NetPackets.unpack_part(bytes)
				if not raw.is_empty():
					_on_snapshot(raw)

	func _on_snapshot(bytes: PackedByteArray) -> void:
		var header := NetSnapshotReceiver.read_header(NetPackets.reader(bytes))
		if header.is_empty():
			return
		var tick: int = header.tick
		if tick < _newest_tick or int(header.part) >= int(header.part_count):
			return
		if tick > _newest_tick:
			_newest_tick = tick
			_newest_usec = Time.get_ticks_usec()
			_parts_got.clear()
		if _parts_got.has(header.part):
			return
		_parts_got[header.part] = true
		_parts += 1
		NetSnapshotReceiver.mark_part_read(_reads, tick, header.part, header.part_count)

	# An entity the server told this client of: counted for LOADED, and if it's this client's own, its input layout looked up.
	func _on_spawn(bytes: PackedByteArray) -> void:
		var buffer := NetPackets.reader(bytes)
		buffer.get_u8()
		var entity_id := buffer.get_u32()
		var owner_peer := buffer.get_u32()
		var type_name: Variant = NetPackets.read_value(buffer)
		NetPackets.read_value(buffer) # where it is
		var definition_uid: Variant = NetPackets.read_value(buffer)
		_known[entity_id] = true
		if owner_peer != _multiplayer.get_unique_id() or not (type_name is String) or not (definition_uid is int):
			return
		var layout: Variant = _layout_of(type_name, definition_uid)
		if layout != null:
			_own[entity_id] = layout

	# [input encodings, default input values, input keys] for an entity of this type (and unit definition), from its scene in this
	# build: the same list the server's TickStateComponent reads it with.
	func _layout_of(type_name: String, definition_uid: int) -> Variant:
		var key := [type_name, definition_uid]
		if _layouts.has(key):
			return _layouts[key]
		var scene: PackedScene = null
		if type_name == NetworkSessionSingleton.UNIT_TYPE:
			var definition := PawnDefinition.from_uid(definition_uid)
			scene = definition.spawn_scene() if definition else null
		else:
			scene = NetworkSession.get_type_scene(type_name)
		if scene == null:
			_layouts[key] = null
			return null
		var root := scene.instantiate()
		var state: TickStateComponent = null
		for child in root.get_children():
			if child is TickStateComponent:
				state = child
		var layout: Variant = null
		if state:
			var encodings: Array = []
			var values: Array = []
			var keys: Array = []
			for p in state._parse_list(state.input_properties):
				var node := root.get_node_or_null(p.node_path) if p.node_path != "" else root
				var value: Variant = node.get_indexed(p.property) if node else null
				values.append(value)
				encodings.append(StateEncoding.resolve(p.encoding, value))
				keys.append(p.key)
			layout = [encodings, values, keys]
		root.free()
		_layouts[key] = layout
		return layout
