# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## Named message channels besides entity state: world messages (the server to every client, reliable and in order, delivered at the
## start of a tick, with a catch-up for a client that joins later: terrain edits) and client messages (a client to the server: a
## possession request). A channel's name is the same on every machine. [NetworkSessionSingleton] owns one of these and keeps the
## public calls. Split out of the session.
class_name NetChannels
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null

var _world_channels := {} # channel name's hash -> {"receive": Callable, "catch_up": Callable}
## World messages arrived, delivered at the start of the next tick.
var world_inbox: Array[PackedByteArray] = []
var _client_channels := {} # channel name's hash -> Callable(peer, bytes)


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## Sets up a channel. receive(bytes) runs on clients. catch_up() runs on the server when a client joins, and returns the bytes
## to send it, or empty for nothing.
func register_world_channel(channel: String, receive: Callable, catch_up: Callable = Callable()) -> void:
	_world_channels[hash(channel)] = {"receive": receive, "catch_up": catch_up}


## Removes a channel set up with [method register_world_channel].
func unregister_world_channel(channel: String) -> void:
	_world_channels.erase(hash(channel))


## Server: sends bytes to every client on a channel. Does nothing anywhere else.
func send_world_message(channel: String, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.SERVER:
		return
	var packet := _world_packet(hash(channel), bytes)
	for peer: int in session._peers:
		if session._peers[peer].welcomed:
			session._send(peer, packet, true)


func _world_packet(channel_hash: int, bytes: PackedByteArray) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.WORLD_MESSAGE)
	buffer.put_u32(channel_hash)
	buffer.put_data(bytes)
	return buffer.data_array


func send_world_catch_up(peer: int) -> void:
	for channel_hash: int in _world_channels:
		var catch_up: Callable = _world_channels[channel_hash]["catch_up"]
		if catch_up.is_valid():
			var bytes: PackedByteArray = catch_up.call()
			if not bytes.is_empty():
				session._send(peer, _world_packet(channel_hash, bytes), true)


## Only a server sends these, so anyone else sending one is misbehaving.
func on_world_message(peer: int, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.CLIENT or peer != 1 or bytes.size() < 5:
		session.stats["bad_packets"] += 1
		return
	world_inbox.append(bytes)


func deliver_world_messages() -> void:
	if world_inbox.is_empty():
		return
	var waiting := world_inbox
	world_inbox = []
	for bytes: PackedByteArray in waiting:
		var buffer := NetPackets.reader(bytes)
		buffer.get_u8()
		var channel: Dictionary = _world_channels.get(buffer.get_u32(), {})
		if not channel.is_empty() and channel["receive"].is_valid():
			channel["receive"].call(bytes.slice(5))


## Sets up a channel. receive(peer, bytes) runs on the server.
func register_client_channel(channel: String, receive: Callable) -> void:
	_client_channels[hash(channel)] = receive


## Removes a channel set up with [method register_client_channel].
func unregister_client_channel(channel: String) -> void:
	_client_channels.erase(hash(channel))


## Client: sends bytes to the server on a channel. Does nothing anywhere else.
func send_to_server(channel: String, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.CLIENT:
		return
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.CLIENT_MESSAGE)
	buffer.put_u32(hash(channel))
	buffer.put_data(bytes)
	session._send(1, buffer.data_array, true)


func on_client_message(peer: int, bytes: PackedByteArray) -> void:
	if session._mode != NetworkSessionSingleton.Mode.SERVER or not session._peers.has(peer) or not session._peers[peer].welcomed or bytes.size() < 5:
		session.stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var receive: Callable = _client_channels.get(buffer.get_u32(), Callable())
	if receive.is_valid():
		receive.call(peer, bytes.slice(5))
	else:
		session.stats["bad_packets"] += 1
