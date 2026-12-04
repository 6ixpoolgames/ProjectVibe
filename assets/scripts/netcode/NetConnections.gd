# Written by Claude (claude-opus-5-5), 2026-12-01. History: netcode/CHANGELOG.md.
## The server's guard on its connections and every machine's link statistics: packet and byte limits per client, flood disconnects,
## dropping clients that never finish the handshake, and each connection's numbers (round trip, loss, bytes) for diagnostics
## (netcode spec 19). Its settings are [NetworkSessionSingleton]'s, which owns one of these. Split out of the session.
class_name NetConnections
extends RefCounted

## The session it works for.
var session: NetworkSessionSingleton = null

## One connection's last known numbers.
class LinkRecord:
	## When it connected, and when a packet last came from it (Time.get_ticks_usec).
	var connected_usec := 0
	var heard_usec := 0
	## Round trip and packet loss as ENet last measured them; -1 before the first check.
	var rtt_ms := -1
	var loss_percent := -1.0
	## Why the server dropped it, if it did ("" otherwise), reported when ENet says it's gone.
	var reason := ""

	func _init() -> void:
		connected_usec = Time.get_ticks_usec()
		heard_usec = connected_usec


## Each connection's last known numbers, peer -> [LinkRecord], kept so they can still be reported once the connection has gone. On a
## client the one link is peer 1.
var links: Dictionary = {}
var _next_link_check_usec := 0


func _init(owner: NetworkSessionSingleton) -> void:
	session = owner


## Server: may this client send this packet now? Until it has passed the handshake, it may only send the packet that does that.
## Every packet counts against the per-second limits, pings included.
func within_limits(peer: int, bytes: PackedByteArray) -> bool:
	if not session._peers.has(peer):
		return false
	var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
	if info.dropping:
		return false
	if not info.welcomed and int(bytes[0]) != NetPackets.Type.HELLO:
		return false
	# A packed packet counts as what it unpacks to, and may unpack only to what a client sends (an input), and to at most
	# MAX_PACK_RATIO times its own size: a short packet can't make the server decode a long one.
	var size := bytes.size()
	var bad_packed := false # over those: refused as an oversized packet is, so it counts towards a disconnect
	if int(bytes[0]) == NetPackets.Type.PACKED:
		var unpacked := bytes.decode_u16(1) if bytes.size() >= 3 else 0
		bad_packed = unpacked > NetworkSessionSingleton.MAX_UNPACKED_FROM_CLIENT or unpacked > bytes.size() * NetworkSessionSingleton.MAX_PACK_RATIO
		size = maxi(size, unpacked)
	var oversized := bad_packed or (session.max_packet_bytes > 0 and size > session.max_packet_bytes)
	@warning_ignore("integer_division") # whole numbers on purpose
	var second := Time.get_ticks_msec() / 1000
	if int(info.limit_second) != second:
		# A new second: one over a limit counts towards a disconnect, a clean one starts the count again.
		info.seconds_over_limit = info.seconds_over_limit + 1 if info.over_limit_this_second and second == int(info.limit_second) + 1 \
			else (1 if info.over_limit_this_second else 0)
		info.over_limit_this_second = false
		info.limit_second = second
		info.limit_packets = 0
		info.limit_bytes = 0
	info.limit_packets += 1
	info.limit_bytes += size
	var within := not oversized and (session.max_packets_per_second <= 0 or int(info.limit_packets) <= session.max_packets_per_second) \
		and (session.max_bytes_per_second <= 0 or int(info.limit_bytes) <= session.max_bytes_per_second)
	if not within:
		info.over_limit_this_second = true
		if session.flood_disconnect_seconds > 0 and info.seconds_over_limit >= session.flood_disconnect_seconds:
			_disconnect_flooding(peer)
	return within


# A client over the packet limits for flood_disconnect_seconds in a row: disconnected. Its record stays until ENet reports it gone, so
# _on_peer_disconnected cleans up as for anyone (its leave signals, its entities despawned); meanwhile its packets are ignored.
func _disconnect_flooding(peer: int) -> void:
	session.stats["flood_disconnects"] = int(session.stats.get("flood_disconnects", 0)) + 1
	(session._peers[peer] as NetworkSessionSingleton.PeerRecord).dropping = true
	session.snapshot_sender.unlink_peer(peer)
	if links.has(peer):
		links[peer].reason = "dropped: over the packet limits for %d s" % session.flood_disconnect_seconds
	if session.multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		session.multiplayer.multiplayer_peer.disconnect_peer(peer)


## A client that connected but never finished the handshake, or was refused and stayed.
func drop_silent_peers() -> void:
	var now := Time.get_ticks_usec()
	for peer: int in session._peers.keys():
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed and now - int(info.connected_at) > int(session.HANDSHAKE_TIMEOUT * 1000000.0):
			session._peers.erase(peer)
			if links.has(peer): # reported when ENet says it's gone
				links[peer].reason = "dropped: no handshake within %.0f s" % session.HANDSHAKE_TIMEOUT
			if session.multiplayer.multiplayer_peer:
				session.multiplayer.multiplayer_peer.disconnect_peer(peer)


## A new connection's numbers.
func new_link() -> LinkRecord:
	return LinkRecord.new()


## Every LINK_CHECK_INTERVAL_USEC, each connection's round trip and packet loss as ENet measures them, kept because ENet can't be asked
## once a connection has gone. Skipped when the peer isn't an ENetMultiplayerPeer (a test's own kind).
func check(now: int) -> void:
	if now < _next_link_check_usec or links.is_empty():
		return
	_next_link_check_usec = now + session.LINK_CHECK_INTERVAL_USEC
	var enet := session.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	var connected := session.multiplayer.get_peers() # asked first: ENet complains about a peer it no longer has
	for peer: int in links:
		if not connected.has(peer):
			continue
		var connection := enet.get_peer(peer)
		if connection == null:
			continue
		links[peer].rtt_ms = int(connection.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
		links[peer].loss_percent = 100.0 * connection.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / ENetPacketPeer.PACKET_LOSS_SCALE


## Each connection's last known numbers, peer -> {"seconds_connected", "seconds_since_heard", "rtt_ms",
## "loss_percent"}. On a client the one connection is peer 1, the server. Diagnostics shows these in its summaries.
func get_stats() -> Dictionary:
	var out := {}
	for peer: int in links:
		out[peer] = _link_details(peer)
	return out


func _link_details(peer: int) -> Dictionary:
	var link: LinkRecord = links.get(peer)
	if link == null:
		return {}
	var now := Time.get_ticks_usec()
	return {"seconds_connected": (now - link.connected_usec) / 1000000.0, "seconds_since_heard": (now - link.heard_usec) / 1000000.0,
		"rtt_ms": link.rtt_ms, "loss_percent": link.loss_percent}
