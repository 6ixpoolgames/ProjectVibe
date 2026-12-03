## Written by Claude (claude-opus-5-5), 2026-12-03: headless self-test for OverloadGuard. It checks:
##   - alone (offline_too): no hold until the game has been slow for slow_seconds; then held (busy) for at least min_hold_seconds, then
##     running again; no hold again within cooldown_seconds; switched off, it lets go
##   - a server: held, its clients are told (busy), and once it has caught up it waits for players still building (waiting for players)
##     until they say they're done, or max_hold_seconds
##   - a client following its server: the server's hold stops its ticks and shows the same reason; running again, it isn't held
## The tick driver's own speed reading is frozen for the test (inactive), so sim_speed is what the test sets.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --fixed-fps 60 --path . "res://assets/scripts/game_mode/tests/overload_guard_selftest.tscn"
extends SelfTest


## Swallows what the session sends, keeping it.
class Swallow extends RefCounted:
	var caught: Array = [] # [peer, bytes]
	func hold_outgoing(peer: int, bytes: PackedByteArray, _reliable: bool) -> bool:
		caught.append([peer, bytes])
		return true
	func hold_incoming(_peer: int, _bytes: PackedByteArray) -> bool:
		return false
	func release_due(_now_usec: int) -> void:
		pass
	func clear() -> void:
		caught.clear()


var _guard: OverloadGuard = null
var _reasons: Array = []


func _ready() -> void:
	print("--- Overload guard self-test ---")
	_guard = OverloadGuard.new()
	GameMode.add_module(_guard)
	_guard.slow_seconds = 0.3
	_guard.min_hold_seconds = 0.2
	_guard.max_hold_seconds = 1.0
	_guard.cooldown_seconds = 0.6
	_guard.hold_changed.connect(func(reason: OverloadGuard.Reason) -> void: _reasons.append(reason))
	TickDriver.active = false # its speed reading stays what the test sets
	await _test_alone()
	await _test_server_waits_for_players()
	_test_client_follows()
	TickDriver.active = true
	TickDriver.sim_speed = 1.0
	GameMode.remove_module(_guard)
	_finish()


func _seconds(seconds: float) -> void:
	var until := Time.get_ticks_usec() + int(seconds * 1000000.0)
	while Time.get_ticks_usec() < until:
		await get_tree().process_frame


func _test_alone() -> void:
	_guard.offline_too = true
	TickDriver.sim_speed = 0.3
	await _seconds(0.15)
	_check(not TickDriver.is_held(), "slow for less than slow_seconds: not held")
	await _seconds(0.3)
	_check(TickDriver.is_held() and _guard.get_reason() == OverloadGuard.Reason.BUSY and _reasons == [OverloadGuard.Reason.BUSY], "slow for slow_seconds: held, busy")
	await _seconds(0.4)
	_check(not TickDriver.is_held() and _guard.get_reason() == OverloadGuard.Reason.NONE, "after min_hold_seconds, alone: running again (%s)" % str(_reasons))
	# Still slow: the next hold comes no sooner than cooldown_seconds after this one ended.
	var released := _guard._released_at_usec # when it really let go (test code reads the module's own note of it)
	var deadline := released + 3000000
	while not TickDriver.is_held() and Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	var gap := (Time.get_ticks_usec() - released) / 1000000.0
	_check(TickDriver.is_held() and gap >= _guard.cooldown_seconds - 0.02, "still slow: held again, but only after cooldown_seconds (%.2f s later)" % gap)
	_guard.enabled = false
	await get_tree().process_frame
	_check(not TickDriver.is_held(), "switched off: it lets go")
	_guard.enabled = true
	_guard.offline_too = false
	TickDriver.sim_speed = 0.3
	await _seconds(0.6)
	_check(not TickDriver.is_held(), "offline_too off: a game alone is never held")
	TickDriver.sim_speed = 1.0


func _test_server_waits_for_players() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	_check(session.host(NetRun.first_port() + 90) == OK, "(hosting)")
	TickDriver.active = false # hosting switches it on; off, its speed reading stays what the test sets
	var swallow := Swallow.new()
	var filter_before: Object = session.packet_filter
	session.packet_filter = swallow
	var peer := 700
	var info := session._new_peer(true)
	session._peers[peer] = info
	info.built_count = 0 # loaded once, before
	_reasons.clear()
	await _seconds(1.0) # past the last hold's cooldown
	TickDriver.sim_speed = 0.3
	await _seconds(0.45)
	var statuses := swallow.caught.filter(func(c: Array) -> bool: return c[1][0] == NetPackets.Type.MATCH_STATE).map(func(c: Array) -> int: return c[1][1])
	_check(TickDriver.is_held() and statuses == [NetPackets.MatchStatus.BUSY], "a server's hold: its clients are told it's busy (%s)" % str(statuses))
	_check(info.built_count == -1, "a new hold: each client says afresh what it has built")
	TickDriver.sim_speed = 1.0
	await _seconds(0.3)
	_check(TickDriver.is_held() and _guard.get_reason() == OverloadGuard.Reason.WAITING_FOR_PLAYERS, "caught up, a player still building: waiting for players")
	session.handle_packet(peer, PackedByteArray([NetPackets.Type.LOADED, 0, 0, 0, 0]), true)
	await _seconds(0.05)
	statuses = swallow.caught.filter(func(c: Array) -> bool: return c[1][0] == NetPackets.Type.MATCH_STATE).map(func(c: Array) -> int: return c[1][1])
	_check(not TickDriver.is_held() and statuses.back() == NetPackets.MatchStatus.BEGUN, "the player says it's done: running, and its clients are told (%s)" % str(statuses))
	# max_hold_seconds: a player that never says it's done doesn't hold the game for ever.
	await _seconds(0.7)
	TickDriver.sim_speed = 0.3
	await _seconds(0.45)
	TickDriver.sim_speed = 1.0
	await _seconds(1.2)
	_check(not TickDriver.is_held(), "a player that never says it's done: let go after max_hold_seconds")
	session._peers.erase(peer)
	session.packet_filter = filter_before
	session.leave()


func _test_client_follows() -> void:
	var session: NetworkSessionSingleton = NetworkSession
	session._mode = NetworkSessionSingleton.Mode.CLIENT # pretend, as net_session_selftest does
	var follower := _guard
	follower.follow_server()
	_reasons.clear()
	TickDriver.active = true
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.BUSY, 0, 0]), true)
	_check(follower.get_reason() == OverloadGuard.Reason.BUSY and not TickDriver.active and not TickDriver.waiting_to_begin_play, "a client: its server's hold stops its ticks, shows busy, and doesn't wait to begin play")
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.WAITING_FOR_PLAYERS, 0, 0]), true)
	session.handle_packet(1, PackedByteArray([NetPackets.Type.MATCH_STATE, NetPackets.MatchStatus.BEGUN, 0, 0]), true)
	_check(_reasons == [OverloadGuard.Reason.BUSY, OverloadGuard.Reason.WAITING_FOR_PLAYERS, OverloadGuard.Reason.NONE] and not session.is_server_held(), "then waiting for players, then running (%s)" % str(_reasons))
	session.leave()
	_check(TickDriver.active and not TickDriver.is_held(), "(offline again, running)")
