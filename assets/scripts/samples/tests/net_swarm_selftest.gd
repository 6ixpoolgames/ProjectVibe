## Written by Claude (claude-opus-5-5), 2026-12-04: the fake-client swarm (net_swarm.gd) against a real server in this process: two fake
## clients connect and are welcomed, each gets and drives its own pawn, the server takes their acknowledgements, inputs and views
## without a refused or bad packet, and when they leave, the server lets them go and removes their pawns.
extends SelfTest

const SWARM := preload("res://assets/scripts/samples/tests/net_swarm.gd")
const PAWN_SCENE := preload("res://assets/scripts/netcode/tests/net_test_pawn.tscn")


func _ready() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	var world := Node3D.new()
	world.name = "World"
	add_child(world)
	session.world_root = world
	session.register_type("swarm_test_pawn", PAWN_SCENE)
	session.player_connected.connect(func(peer: int) -> void: session.spawn("swarm_test_pawn", peer, Vector3(peer % 7, 1, 0)))
	_check(session.host(NetRun.first_port() + 95) == OK, "(hosting)")
	var port := NetRun.first_port() + 95
	var fakes: Array = []
	for i in 2:
		var fake: Node = SWARM.FakeClient.new()
		fake.name = "Fake%d" % i
		fake.index = i
		fake.viewer_mode = ["fight", "edge"][i]
		add_child(fake)
		fake.connect_to(port)
		fakes.append(fake)
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not _settled(session, fakes):
		await get_tree().physics_frame
	await _seconds(0.5) # a few more snapshots, acks and inputs
	_check(fakes.all(func(f: Node) -> bool: return f.welcomed and f.refused_reason == ""), "both fake clients are welcomed")
	_check_equal(_welcomed(session).size(), 2, "the server has two welcomed players")
	_check(fakes.all(func(f: Node) -> bool: return f._own.size() == 1), "each fake client was told of its own pawn and drives it")
	var infos := _welcomed(session)
	_check(_welcomed_peers(session).all(func(peer: int) -> bool: return session._peers[peer].acknowledged_snapshot >= 0 and not _baselines(session, peer).is_empty()),
		"the server took their acknowledgements: each has baselines")
	# Claude 2026-12-04 (N1): the kept builder hands snapshot parts to ENet itself (send_kept_builds), framed as send_bytes frames them,
	# and the clients read them as before.
	if session.snapshot_sender.get_kept_builder() != null:
		_check(int(session.stats.get("snapshot_parts_direct", 0)) > 0 and fakes.all(func(f: Node) -> bool: return f._parts > 0),
			"snapshot parts went to ENet straight from the kept builder (%d) and the clients read them (%s)" % [int(session.stats.get("snapshot_parts_direct", 0)),
			str(fakes.map(func(f: Node) -> int: return f._parts))])
	_check(infos.all(func(info: NetworkSessionSingleton.PeerRecord) -> bool: return info.newest_input > 0), "the server took their inputs")
	_check(infos.all(func(info: NetworkSessionSingleton.PeerRecord) -> bool: return info.has_view), "the server took their views")
	_check_equal(int(session.stats["rejected_inputs"]), 0, "no input refused")
	_check_equal(int(session.stats["bad_packets"]), 0, "no bad packet")
	for fake: Node in fakes:
		fake.leave()
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and (not session._peers.is_empty() or not session.get_entities().is_empty()):
		await get_tree().physics_frame
	_check(session._peers.is_empty(), "when they leave, the server lets them go")
	_check(session.get_entities().is_empty(), "and removes their pawns")
	session.leave()
	_finish()


func _settled(session: NetworkSessionSingleton, fakes: Array) -> bool:
	if not fakes.all(func(f: Node) -> bool: return f.welcomed and f._own.size() == 1):
		return false
	var infos := _welcomed(session)
	return infos.size() == 2 and infos.all(func(info: NetworkSessionSingleton.PeerRecord) -> bool: return info.newest_input > 0 and info.has_view) \
		and _welcomed_peers(session).all(func(peer: int) -> bool: return not _baselines(session, peer).is_empty())


func _welcomed_peers(session: NetworkSessionSingleton) -> Array:
	return session._peers.keys().filter(func(peer: int) -> bool: return session._peers[peer].welcomed)


# Claude 2026-12-04 (C5 step C): a client's acknowledged baselines, where they live: in the kept snapshot builder when there is one,
# else in its PeerRecord.
func _baselines(session: NetworkSessionSingleton, peer: int) -> Dictionary:
	var builder: Object = session.snapshot_sender.get_kept_builder()
	if builder:
		return builder.get_peer_records(peer).get("baselines", {})
	return session._peers[peer].baselines


func _welcomed(session: NetworkSessionSingleton) -> Array:
	var out: Array = []
	for peer: int in session._peers:
		if session._peers[peer].welcomed:
			out.append(session._peers[peer])
	return out


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
