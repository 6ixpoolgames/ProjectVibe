# Written by Claude (claude-opus-5-5), 2026-12-03. History: game_mode/CHANGELOG.md.
## Holds the game for a moment when the server can't keep up, so it can catch up, with a reason a game can show ("server busy",
## "waiting for players").
##
## A module of GameMode that a game adds (the mass battle sample does). The catch-up budget already slows the game when ticks cost too
## much ([member TickDriverSingleton.sim_speed]); when it stays below [member hold_below_speed] for [member slow_seconds], this holds the
## ticks ([method TickDriverSingleton.hold]) for at least [member min_hold_seconds]: work that isn't ticks (a burst of spawns to build,
## chunks, worker jobs) finishes meanwhile. On a server it then keeps holding while clients are still building what they were sent
## ([method NetworkSessionSingleton.peers_loaded]), up to [member max_hold_seconds], and its clients are held with it
## ([method NetworkSessionSingleton.send_match_state]: busy, then waiting for players, then running). It won't hold again within
## [member cooldown_seconds]. A hold only helps when the overload passes: a game that is simply too heavy stays slow.
## [br]Only on a server by default ([member offline_too] for a game alone). A client calls [method follow_server] to hear its server's
## holds, for the same indicator.
## [codeblock]
## var guard := OverloadGuard.new()
## GameMode.add_module(guard)
## guard.hold_changed.connect(_show_hold)   # reason NONE: running again
## [/codeblock]
class_name OverloadGuard
extends GameModeModule

## Why the game is held.
enum Reason {
	NONE, ## not held
	BUSY, ## the server is catching up
	WAITING_FOR_PLAYERS, ## the server has caught up; players are still building what they were sent
}

## Sent when the game is held, when the reason changes, and with NONE when it runs again.
signal hold_changed(reason: Reason)

## The reason it gives the tick driver ([method TickDriverSingleton.hold]).
const HOLD_REASON := &"overload_guard"

## Off: it never holds (and lets go if it is holding).
@export var enabled := true
## On: it also holds a game played alone. Off: only a server's.
@export var offline_too := false
## Holds when the game runs slower than this share of real time ([member TickDriverSingleton.sim_speed])...
@export_range(0.05, 0.95, 0.05) var hold_below_speed := 0.5
## ...for this many real seconds in a row.
@export_range(0.5, 30.0, 0.5, "or_greater") var slow_seconds := 2.0
## The shortest hold, in real seconds.
@export_range(0.1, 10.0, 0.1, "or_greater") var min_hold_seconds := 1.0
## The longest hold, in real seconds, however many players are still building.
@export_range(0.5, 60.0, 0.5, "or_greater") var max_hold_seconds := 5.0
## Real seconds after a hold ends before it may hold again, so a game that stays slow isn't stopped over and over.
@export_range(0.0, 120.0, 1.0, "or_greater") var cooldown_seconds := 10.0

var _reason := Reason.NONE
var _slow_since_usec := 0
var _held_since_usec := 0
var _released_at_usec := -1
var _following := false
var _driver: Node = null
var _session: Node = null


func _init() -> void:
	set_physics_process(false)


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	_driver = get_node_or_null("/root/TickDriver")
	_session = get_node_or_null("/root/NetworkSession")


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	if _following:
		_session.match_state_received.disconnect(_on_server_state)
		_following = false
	elif _reason != Reason.NONE:
		_release()


## Why the game is held now; NONE when it isn't.
func get_reason() -> Reason:
	return _reason


## A client: hears its server's holds ([signal NetworkSessionSingleton.match_state_received]) and sends [signal hold_changed] for them.
## The [NetworkSession] stops and starts this machine's ticks itself.
func follow_server() -> void:
	if _following or _session == null:
		return
	_following = true
	set_process(false)
	_session.match_state_received.connect(_on_server_state)


func _on_server_state(status: int, _countdown_left: float) -> void:
	var reason := Reason.NONE
	if status == NetPackets.MatchStatus.BUSY:
		reason = Reason.BUSY
	elif status == NetPackets.MatchStatus.WAITING_FOR_PLAYERS:
		reason = Reason.WAITING_FOR_PLAYERS
	elif status != NetPackets.MatchStatus.BEGUN:
		return # a match start: MatchStarter's
	if reason != _reason:
		_reason = reason
		hold_changed.emit(reason)


func _process(_delta: float) -> void:
	if _driver == null or _following:
		return
	if not enabled or not _applies():
		if _reason != Reason.NONE:
			_release()
		_slow_since_usec = 0
		return
	var now := Time.get_ticks_usec()
	if _reason == Reason.NONE:
		_watch_speed(now)
		return
	var held_for := now - _held_since_usec
	if held_for < int(min_hold_seconds * 1000000.0):
		return
	if _session and _session.is_server() and not _session.peers_loaded() and held_for < int(max_hold_seconds * 1000000.0):
		_set_reason(Reason.WAITING_FOR_PLAYERS)
		return
	_release()


# Running: holds once the game has been slower than hold_below_speed for slow_seconds, and not within cooldown_seconds of the last hold.
func _watch_speed(now: int) -> void:
	if _driver.sim_speed >= hold_below_speed:
		_slow_since_usec = 0
		return
	if _slow_since_usec == 0:
		_slow_since_usec = now
		return
	var cooled := _released_at_usec < 0 or now - _released_at_usec >= int(cooldown_seconds * 1000000.0)
	if now - _slow_since_usec >= int(slow_seconds * 1000000.0) and cooled:
		_held_since_usec = now
		_driver.hold(HOLD_REASON)
		_set_reason(Reason.BUSY)


# A server's game, or one alone with offline_too; never during a match start (MatchStarter holds then).
func _applies() -> bool:
	if _driver.waiting_to_begin_play or (_session and _session.is_client()):
		return false
	return (_session != null and _session.is_server()) or offline_too


func _release() -> void:
	_driver.release(HOLD_REASON)
	_released_at_usec = Time.get_ticks_usec()
	_slow_since_usec = 0
	_set_reason(Reason.NONE)


func _set_reason(reason: Reason) -> void:
	if reason == _reason:
		return
	_reason = reason
	if _session and _session.is_server():
		match reason:
			Reason.BUSY:
				_session.send_match_state(NetPackets.MatchStatus.BUSY)
			Reason.WAITING_FOR_PLAYERS:
				_session.send_match_state(NetPackets.MatchStatus.WAITING_FOR_PLAYERS)
			_:
				_session.send_match_state(NetPackets.MatchStatus.BEGUN)
	hold_changed.emit(reason)
