# Written by Claude (claude-opus-5-5), 2026-12-03. History: game_mode/CHANGELOG.md.
## Starts a match behind a loading screen: holds the ticks, builds the world, counts down, then play begins (Unreal's match states and
## BeginPlay).
##
## A module of GameMode that a game adds when it wants a loading phase ([code]GameMode.add_module(MatchStarter.new())[/code], or in the
## modules setting). [method start_match] holds the [TickDriver] at the current tick ([method TickDriverSingleton.wait_to_begin_play]),
## then, a frame at a time and within [member loading_ms_per_frame]:
## [br]- lands the ground under every entity and spawner, and around every streaming source ([method ChunkStreamer.land_wanted_now]);
## [br]- once the ground is in, fills every [PawnSpawner] ([member SpawnManager.max_spawns_per_loading_frame] pawns a frame);
## [br]- waits until every joined entity is ready.
## [br]Then it counts down [member countdown_seconds] of real time, the world still held, and begins play: every entity's
## [code]_begin_play()[/code], and ticks from the next frame. A loading screen listens to [signal state_changed] and
## [signal countdown_changed] (fade in at COUNTDOWN). Nav still lands on ticks, as it always has.
## [br][b]Online[/b] (the loading barrier): on a server, every change is sent to the clients ([method NetworkSessionSingleton.send_match_state]),
## who are told of the entities a frame at a time meanwhile, and loading also waits until every client has built them all
## ([method NetworkSessionSingleton.peers_loaded]), or [member client_wait_seconds]. A client calls [method follow_server] instead of
## start_match: its starter mirrors the server's states and countdown for its loading screen, and play begins there as its clock
## settles after the server's begins. A client joining after play began just plays, as a late joiner always has.
## [codeblock]
## var starter := MatchStarter.new()
## GameMode.add_module(starter)
## starter.start_match()            # offline or hosting, before placing the players and switching the spawners on
## starter.follow_server()          # joining: mirrors the server's
## starter.state_changed.connect(_on_match_state)
## [/codeblock]
class_name MatchStarter
extends GameModeModule

## Where the match is (Unreal's match states).
enum MatchState {
	WAITING_TO_START, ## before [method start_match]: ticks run as usual (a menu)
	LOADING, ## ticks held; building the world
	COUNTDOWN, ## the world is built and still held; counting down
	IN_PROGRESS, ## play has begun
}

## Sent when the state changes.
signal state_changed(state: MatchState)
## Sent in the countdown each time the whole seconds left change (3, 2, 1), then 0 as play begins.
signal countdown_changed(seconds_left: int)

## Real seconds counted down between loading and play. 0: play begins as soon as the world is built.
@export_range(0.0, 10.0, 0.1, "or_greater") var countdown_seconds := 3.0
## How long loading may spend landing ground each frame, in milliseconds (spawning has its own budget, in pawns a frame). Loading runs
## behind a loading screen, so long frames are fine, but a fade or a spinner stays smoother with shorter ones.
@export_range(1.0, 100.0, 0.5, "or_greater") var loading_ms_per_frame := 8.0
## Loading frames at least, so work deferred to the next frame (a spawner switched on, a node added late) is in.
@export_range(1, 60, 1, "or_greater") var min_loading_frames := 2
## Frames with spawners not filled and no new pawn before loading stops waiting for them (no room left at a spawner, nothing it can
## spawn): it warns, and they go on filling on ticks.
@export_range(1, 600, 1, "or_greater") var stall_frames := 60
## On a server: how long, once the world is built here, it waits for clients still loading before counting down anyway (they finish as
## late joiners do). Real seconds.
@export_range(0.0, 300.0, 1.0, "or_greater") var client_wait_seconds := 30.0

var _state := MatchState.WAITING_TO_START
var _frames := 0
var _countdown_left := 0.0
var _last_shown := -1
var _spawned_seen := -1
var _frames_without_spawn := 0
var _driver: Node = null
var _session: Node = null
var _built_at_usec := 0 # when the world was built here, for client_wait_seconds
var _following := false # a client mirroring its server's match start


func _init() -> void:
	set_process(false)
	set_physics_process(false)


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	_driver = get_node_or_null("/root/TickDriver")
	_session = get_node_or_null("/root/NetworkSession")


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	if _following:
		_session.match_state_received.disconnect(_on_server_state)
		_following = false
	elif _state == MatchState.LOADING or _state == MatchState.COUNTDOWN:
		_begin() # never leave the game held


## Where the match is.
func get_state() -> MatchState:
	return _state


## Real seconds left in the countdown; 0 outside it.
func get_countdown_left() -> float:
	return _countdown_left if _state == MatchState.COUNTDOWN else 0.0


## Holds the ticks and starts loading. Call it before placing the players and switching the spawners on (or in the same frame), so
## they're part of the loading. Does nothing while a start is under way; after one, it starts the next match (a level loaded again).
func start_match() -> void:
	if _state == MatchState.LOADING or _state == MatchState.COUNTDOWN or _driver == null:
		return
	_driver.wait_to_begin_play()
	_frames = 0
	_built_at_usec = 0
	_spawned_seen = -1
	_frames_without_spawn = 0
	_set_state(MatchState.LOADING)
	set_process(true)


## A client: mirrors its server's match start ([signal NetworkSessionSingleton.match_state_received]) in this starter's states and
## signals, for its loading screen. The [NetworkSession] holds and begins this machine's ticks itself.
func follow_server() -> void:
	if _following or _session == null:
		return
	_following = true
	_session.match_state_received.connect(_on_server_state)


func _on_server_state(status: int, countdown_left: float) -> void:
	match status:
		NetPackets.MatchStatus.LOADING:
			if _state != MatchState.LOADING:
				_set_state(MatchState.LOADING)
		NetPackets.MatchStatus.COUNTDOWN:
			_countdown_left = countdown_left
			_last_shown = -1
			_set_state(MatchState.COUNTDOWN)
			set_process(true)
		NetPackets.MatchStatus.BEGUN: # a hold in play (busy, waiting for players) is OverloadGuard's, not the match start's
			if _state == MatchState.LOADING or _state == MatchState.COUNTDOWN:
				set_process(false)
				_countdown_left = 0.0
				_set_state(MatchState.IN_PROGRESS)
				countdown_changed.emit(0)


func _process(delta: float) -> void:
	match _state:
		MatchState.LOADING:
			_load_a_frame()
		MatchState.COUNTDOWN:
			_countdown_left -= delta
			var shown := ceili(maxf(_countdown_left, 0.0))
			if shown != _last_shown and shown > 0:
				_last_shown = shown
				countdown_changed.emit(shown)
			if _countdown_left <= 0.0 and not _following: # a client waits for its server's word
				_begin()


# One loading frame: the ground first, then the spawners, then everyone ready.
func _load_a_frame() -> void:
	_frames += 1
	var spawners: Array[PawnSpawner] = []
	var spawner_points := PackedVector3Array()
	for node in get_tree().get_nodes_in_group(PawnSpawner.GROUP):
		var spawner := node as PawnSpawner
		if spawner and spawner.is_inside_tree():
			spawners.append(spawner)
			spawner_points.append(spawner.global_position)
	var ground_in := true
	for node in get_tree().get_nodes_in_group(ChunkStreamer.GROUP):
		var streamer := node as ChunkStreamer
		if streamer and not streamer.land_wanted_now(int(loading_ms_per_frame * 1000.0), spawner_points):
			ground_in = false
	if not ground_in:
		return
	if not _spawners_done(spawners):
		return
	for entity in EntityRegistry.get_entities():
		if is_instance_valid(entity) and not entity.is_node_ready():
			return
	if _frames < min_loading_frames:
		return
	if not _clients_loaded():
		return
	if countdown_seconds <= 0.0:
		_begin()
		return
	_countdown_left = countdown_seconds
	_last_shown = -1
	_set_state(MatchState.COUNTDOWN)


# Fills the spawners a frame's worth; true once they're all filled, or have stopped making progress (warned).
func _spawners_done(spawners: Array[PawnSpawner]) -> bool:
	var spawned := 0
	var all_filled := true
	for spawner in spawners:
		if not spawner.is_filled():
			spawner.update_now()
		spawned += spawner.get_spawned_total()
		if not spawner.is_filled():
			all_filled = false
	if all_filled:
		return true
	if spawned != _spawned_seen:
		_spawned_seen = spawned
		_frames_without_spawn = 0
		return false
	_frames_without_spawn += 1
	if _frames_without_spawn < stall_frames:
		return false
	var stuck := PackedStringArray()
	for spawner in spawners:
		if not spawner.is_filled():
			stuck.append(str(spawner.name))
	push_warning("MatchStarter: %s spawned nothing for %d frames while loading (no free spot, or nothing to spawn), so play begins without waiting for them; they go on filling on ticks." % [", ".join(stuck), stall_frames])
	return true


# On a server, the loading barrier: every client has built what it was told of, or client_wait_seconds have gone by since the world was
# built here (warned). Offline, always true.
func _clients_loaded() -> bool:
	if _session == null or not _session.is_server() or _session.peers_loaded():
		return true
	if _built_at_usec == 0:
		_built_at_usec = Time.get_ticks_usec()
	if Time.get_ticks_usec() - _built_at_usec < int(client_wait_seconds * 1000000.0):
		return false
	push_warning("MatchStarter: clients %s still loading after %.0f s, so the countdown starts without them; they catch up as late joiners do." % [str(_session.get_loading_peers()), client_wait_seconds])
	return true


func _begin() -> void:
	set_process(false)
	_countdown_left = 0.0
	if _driver:
		_driver.begin_play()
	_set_state(MatchState.IN_PROGRESS)
	countdown_changed.emit(0)


func _set_state(state: MatchState) -> void:
	_state = state
	if _session and _session.is_server() and not _following: # the loading barrier: the clients hear of every change
		match state:
			MatchState.LOADING:
				_session.send_match_state(NetPackets.MatchStatus.LOADING)
			MatchState.COUNTDOWN:
				_session.send_match_state(NetPackets.MatchStatus.COUNTDOWN, _countdown_left)
			MatchState.IN_PROGRESS:
				_session.send_match_state(NetPackets.MatchStatus.BEGUN)
	state_changed.emit(state)
