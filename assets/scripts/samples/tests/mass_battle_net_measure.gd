## Written by Claude (claude-opus-5-5), 2026-11-16: measures the mass battle over a real network connection, the owner's request after
## a networked playtest overloaded the CPU, lagged and hitched on the client, and dropped the client. Not pass/fail: like
## mass_battle_measure (the same battle, offline), it prints rows of numbers, here for the host and for each client.
##
## How it works: run with no --role, this process is only the coordinator. It starts a headless host of mass_battle_sample.tscn as a
## separate Godot process, waits for it to load, then starts the clients, each joining it over 127.0.0.1, also headless. Each one
## writes its rows into its own log file (Windows doesn't pass a child's output on), and when they're all done the coordinator prints
## them, host first. The games run in real time, as playing does, so slow ticks and late snapshots happen as they would in play;
## headless means nothing is drawn, so a windowed game adds drawing on top.
##
## Run from the project folder (about 2.5 minutes with the defaults):
##   godot --headless --path . "res://assets/scripts/samples/tests/mass_battle_net_measure.tscn" -- --size=50 --seconds=120
## Settings, after "--":
##   --size=N        pawns a faction (50)
##   --seconds=N     how long each client plays, in real seconds (120); the host runs a little longer
##   --clients=N     how many clients join (1)
##   --every=N       seconds between rows (5)
##   --spectate      Claude 2026-11-16: each client lets go of its pawn 3 s after joining (V), so it controls nothing and acknowledges
##                   snapshots with ACK packets of their own (it used to get every snapshot in full)
##   --host-window   Claude 2026-11-16: runs the host in a window, so its rows include drawing, as when playing (the clients stay headless)
##   --dedicated     Claude 2026-11-17: a dedicated server instead of a host: a server with no player of its own (the sample's
##                   --dedicated), as a game's server would run. Its section in the output is "server"
##   --spawn-distance=N  Claude 2026-11-16: passed on to the sample: the factions start N m from the middle (300). 40 is the quick
##                   peak-capacity test: they meet within seconds
##   --compression=X Claude 2026-11-30: ENet's packet compression on every machine (none, range, fastlz, zlib, zstd; by default the game's own,
##                   NetworkSession.packet_compression, the range coder);
##                   each machine's totals then add the bytes ENet really sent and received, after compressing
##                   (Claude 2026-11-30) after each row, an ENet row: what the game handed ENet against what it sent, and each
##                   connection's packet throttle, loss and round trip; and any packet over 10 KB is named
##   --snapshot-rate=N  Claude 2026-12-04: snapshots a second on every machine (by default the game's own: one a tick); it sets
##                   NetworkSession.snapshot_interval_ticks to the nearest whole number of ticks (Claude 2026-12-05, C6)
##   --snapshot-breakdown  Claude 2026-12-04: each client's totals add what its snapshots held, before compression: entities in full
##                   (by kind, and their values by entry) and as deltas (framing apart from values, values by entry), position
##                   changes by size, and how many ticks back the baselines were
##   --fake-clients=N  Claude 2026-12-04 (C1): N fake clients in one swarm process (net_swarm.tscn) join right after the server is up:
##                   real players to the server (handshake, a pawn, inputs, views, acks) that read only snapshot headers, so a laptop
##                   can stand in for 50 players. Its section is "swarm". With it, --clients=0 (or --real-clients=0) is allowed, and the
##                   server's rows add the sending cost per client. --viewer=fight|wander|edge|mixed, --latency-ms=N and --loss=F go
##                   to the swarm (see net_swarm.gd). Use --dedicated, so the server is only a server
##   --real-clients=N  Claude 2026-12-04: the same as --clients=N
##   --no-empty-until-ack  Claude 2026-12-07 (C11): NetworkSession.empty_snapshots_until_ack off: a joining client is sent its entities
##                   before its first ACK, as before, to compare
##   --introductions=PER,TOTAL  Claude 2026-12-07 (C11): NetworkSession.max_introductions_per_tick and _total_per_tick on every machine
##                   (the server's count), to compare how joins spread
##   --send-rates=NEAR,FAR,SLOWEST  Claude 2026-12-04: NetworkSession's send rates by distance (send_rate_near_distance,
##                   send_rate_far_distance, and SLOWEST snapshots as slowest_send_seconds) on every machine; the server's rows then add the fight's spread
##                   per client (entities within 15 and 30 m of its viewer, and how many fall in each send interval), as they do without it
##   --build-mode=main|workers  Claude 2026-12-04 (C5 step D): NetworkSession.snapshot_build_mode on the server (MAIN_THREAD, WORKERS);
##                   the server's split row names it
##   --hold-at=S      Claude 2026-12-06 (C7): the server (or host) holds play for a second at S seconds, as an OverloadGuard does when
##                   it can't keep up (busy, then begun), to see how clients come back from a hold
##   --full-ability-records  Claude 2026-12-06 (R2): clients that only draw a pawn get its full ability section, not its cues, to compare
##   --gd-path        Claude 2026-12-05 (C6): every machine runs the GDScript twins instead of the C++ library
##                   (NetworkSession.use_native_encoding off: encoding, the server's builder, a client's decoding and placing), for a
##                   small run that shows what C++ saves. A dedicated server otherwise refuses to start without the library
##   --no-packet-log  Claude 2026-12-04 (N1): no packet filter (the big-packet log), so the server sends as a game does: a filter puts
##                   every packet through NetworkSession._send on its own, which the sending cost would include
##   --server-cores=N  Claude 2026-12-04 (P1, the hardware profiles): the server (or host) runs on N logical cores only (Windows process
##                   affinity, the first N), the swarm and the real clients on the others, so they don't take its CPU. The coordinator
##                   reads the affinity back and samples the server's CPU time every row: the cores it really used, against N
##   --workers=N     Claude 2026-12-04 (P1): the server's job system workers (TickJobs.set_worker_count); it sizes itself from the machine's
##                   cores and doesn't see the affinity. With --server-cores and no --workers: N - 1
## Every machine's rows add its ticks' p50/p95/p99/worst (each tick's own work, before_tick to after_tick) and its frames' (Claude
## 2026-12-04, P1), so a budget can be checked against the 99th percentile, not only the average and the worst.
## Anything else is passed on to every machine, so the sample's own settings work too: --near-middle, --tick-rate=30, --no-record.
##
## Each row, per machine, is diagnostics v0's summary over those seconds (DiagnosticsManager.get_summary):
##   line 1: the frame, how many ticks a frame, ticks run and dropped a second, the tick's cost and its share of the budget, the load step
##   line 2: the tick's parts in ms a tick: input (with the AI), simulate, record, then the network's: reading snapshots (in), correcting
##           this client's own pawns (reconcile), placing the server's pawns (remote pawns), and sending snapshots or inputs
##   line 3 (Claude 2026-11-16): the server's tick rate, how fast it really ran, and its load and load step, as this machine sees it
##   line 4: the connection: KB a second each way, snapshots a second and their average size, the round trip and packet loss ENet
##           measures, how long since anything arrived, and corrections, resyncs and interpolation underruns on a client
## A connection that ends is reported when it does, with why (NetworkSession.connection_ended), and each machine ends with its totals.
##
## Test code: it reaches into the sample (_port, _host, _join) the way mass_battle_measure does (docs/TEST_AND_DEBUG_CODE.md).
extends Node

const SCENE := "res://assets/scripts/samples/tests/mass_battle_net_measure.tscn"
const ARENA_SCENE := "res://assets/scenes/samples/mass_battle_sample.tscn"
const SWARM_SCENE := "res://assets/scripts/samples/tests/net_swarm.tscn" # Claude 2026-12-04 (C1)
## Lines a machine prints for the coordinator start with this, so they can be picked out of its log among Godot's own lines.
const ROW_MARK := "[measure] "
## Seconds the host gets to load the level and start hosting before the clients start.
const HOST_HEAD_START := 6.0
## Seconds the host keeps running after the clients' time, so they finish and leave before it stops.
const HOST_EXTRA := 8.0

var _role := "" # empty: the coordinator; "host", "server" (dedicated) or "client": a machine
var _size := 50
var _seconds := 120
var _clients := 1
var _every := 5
var _port := 0
var _pass_on := PackedStringArray() # settings for the machines that the coordinator doesn't use itself
var _ended := false # client: its connection has ended
var _host_window := false # Claude 2026-11-16
var _dedicated := false # Claude 2026-11-17: a dedicated server instead of a host (--dedicated)
var _snapshot_rate := 0 # Claude 2026-12-04: NetworkSession.snapshot_rate on every machine (--snapshot-rate=; 0: the game's own)
var _compression := "" # Claude 2026-11-30: ENet's packet compression (--compression=), passed on to every machine
var _fake_clients := 0 # Claude 2026-12-04 (C1): fake clients in one swarm process (net_swarm.tscn), beside the real ones
var _swarm_args := PackedStringArray() # Claude 2026-12-04 (C1): --viewer=, --latency-ms=, --loss=, for the swarm only
var _full_until_ack := false # Claude 2026-12-07 (C11): --no-empty-until-ack, entities to a client before its first ACK as before
var _introductions: Array = [] # Claude 2026-12-07 (C11): [per client, in all] introductions a tick (--introductions=); empty: the game's own
var _send_rates: Array = [] # Claude 2026-12-04: [near m, far m, slowest interval] for NetworkSession's send rates (--send-rates=); empty: the game's own
var _tick_started_usec := 0 # Claude 2026-12-04 (C5 step C): when this tick began, for the worst tick in a row
var _worst_tick_usec := 0
var _wire_sent := 0 # bytes ENet sent and received, after compressing, counted at each row
var _wire_received := 0
var _server_cores := 0 # Claude 2026-12-04 (P1): logical cores the server is pinned to (--server-cores=); 0: not pinned
var _workers := -1 # Claude 2026-12-04 (P1): the server's job workers (--workers=); -1: the job system's own count
var _tick_usecs := PackedInt32Array() # Claude 2026-12-04 (P1): every tick's own time in this row, for its percentiles
var _frame_usecs := PackedInt32Array() # Claude 2026-12-04 (P1): every frame's time in this row
# Claude 2026-12-04 (P1): with a snapshot every few ticks, the ticks that sent one and those that didn't, apart.
var _sending_tick_usecs := PackedInt32Array()
var _quiet_tick_usecs := PackedInt32Array()


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--role="):
			_role = argument.trim_prefix("--role=")
		elif argument.begins_with("--size="):
			_size = int(argument.trim_prefix("--size="))
		elif argument.begins_with("--seconds="):
			_seconds = int(argument.trim_prefix("--seconds="))
		elif argument.begins_with("--clients="):
			_clients = maxi(int(argument.trim_prefix("--clients=")), 0)
		elif argument.begins_with("--real-clients="): # Claude 2026-12-04 (C1): the same, beside --fake-clients
			_clients = maxi(int(argument.trim_prefix("--real-clients=")), 0)
		elif argument.begins_with("--fake-clients="): # Claude 2026-12-04 (C1)
			_fake_clients = maxi(int(argument.trim_prefix("--fake-clients=")), 0)
		elif argument.begins_with("--viewer=") or argument.begins_with("--latency-ms=") or argument.begins_with("--loss="): # Claude 2026-12-04 (C1): the swarm's
			_swarm_args.append(argument)
		elif argument.begins_with("--every="):
			_every = maxi(int(argument.trim_prefix("--every=")), 1)
		elif argument.begins_with("--port="):
			_port = int(argument.trim_prefix("--port="))
		elif argument == "--host-window": # Claude 2026-11-16
			_host_window = true
		elif argument == "--dedicated": # Claude 2026-11-17
			_dedicated = true
		elif argument.begins_with("--server-cores="): # Claude 2026-12-04 (P1)
			_server_cores = maxi(int(argument.trim_prefix("--server-cores=")), 0)
		elif argument.begins_with("--workers="): # Claude 2026-12-04 (P1)
			_workers = int(argument.trim_prefix("--workers="))
		elif argument.begins_with("--build-id="): # Claude 2026-11-30: every machine of one run names one build (see _coordinate)
			ProjectSettings.set_setting(NetworkSessionSingleton.BUILD_ID_SETTING, argument.trim_prefix("--build-id="))
		elif argument.begins_with("--snapshot-rate="): # Claude 2026-12-04
			_snapshot_rate = maxi(int(argument.trim_prefix("--snapshot-rate=")), 0)
			_pass_on.append(argument)
		elif argument.begins_with("--compression="): # Claude 2026-11-30
			_compression = argument.trim_prefix("--compression=")
			_pass_on.append(argument)
		elif argument == "--no-empty-until-ack": # Claude 2026-12-07 (C11)
			_full_until_ack = true
			_pass_on.append(argument)
		elif argument.begins_with("--introductions="): # Claude 2026-12-07 (C11)
			var counts := argument.trim_prefix("--introductions=").split(",")
			if counts.size() == 2:
				_introductions = [int(counts[0]), int(counts[1])]
			_pass_on.append(argument)
		elif argument.begins_with("--send-rates="): # Claude 2026-12-04
			var dials := argument.trim_prefix("--send-rates=").split(",")
			if dials.size() == 3:
				_send_rates = [float(dials[0]), float(dials[1]), int(dials[2])]
			_pass_on.append(argument)
		else:
			_pass_on.append(argument)
	if _role == "":
		await _coordinate()
	else:
		await _play()


# --- The coordinator ---------------------------------------------------------------------------------

func _coordinate() -> void:
	# A port of this run's own, so two runs at once can't join each other's games (NetRun's rule).
	_port = NetRun.first_port() + 7
	NetRun.prune_runs("user://net_test/mass_battle") # Claude 2026-11-25: only the newest runs are kept
	var folder := ProjectSettings.globalize_path("user://net_test/mass_battle/%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	print("--- Mass battle over the network: %d a faction, %s and %d client%s, %d s, on port %d ---" % [_size, "a dedicated server" if _dedicated else "a host", _clients, "" if _clients == 1 else "s", _seconds, _port])
	var server_name := "server" if _dedicated else "host" # Claude 2026-11-17: a dedicated server, or a host with its own player
	var names: Array[String] = [server_name]
	for i in _clients:
		names.append("client_%d" % (i + 1))
	var pids := {}
	for machine in names:
		var role := machine if machine == server_name else "client"
		var log_path := folder.path_join(machine + ".log")
		DirAccess.remove_absolute(log_path)
		var seconds := _seconds + HOST_HEAD_START + HOST_EXTRA if role != "client" else float(_seconds)
		var arguments := PackedStringArray(["--headless", "--log-file", log_path, "--path", ProjectSettings.globalize_path("res://"), SCENE, "--",
			"--role=" + role, "--port=%d" % _port, "--size=%d" % _size, "--seconds=%d" % ceili(seconds), "--every=%d" % _every])
		arguments.append_array(_pass_on)
		if role != "client" and _clients + _fake_clients > 31: # Claude 2026-12-04 (C1): room for every client, the swarm's too
			arguments.append("--max-clients=%d" % (_clients + _fake_clients + 1))
		arguments.append("--build-id=measure-%d" % OS.get_process_id()) # Claude 2026-11-30: one build for the run (see NetRun)
		if role != "client" and _host_window: # Claude 2026-11-16
			arguments.remove_at(0) # "--headless"
		if role != "client": # Claude 2026-12-04 (P1)
			var workers := _workers if _workers >= 0 else (_server_cores - 1 if _server_cores > 0 else -1)
			if workers >= 0:
				arguments.append("--workers=%d" % workers)
		pids[machine] = OS.create_process(OS.get_executable_path(), arguments, false)
		_pin(machine, pids[machine], role != "client") # Claude 2026-12-04 (P1)
		if role != "client":
			await get_tree().create_timer(HOST_HEAD_START).timeout
			if _fake_clients > 0: # Claude 2026-12-04 (C1): the swarm joins right after the server is up, before the real clients
				var swarm_log := folder.path_join("swarm.log")
				DirAccess.remove_absolute(swarm_log)
				var swarm_arguments := PackedStringArray(["--headless", "--log-file", swarm_log, "--path", ProjectSettings.globalize_path("res://"),
					SWARM_SCENE, "--", "--port=%d" % _port, "--fake-clients=%d" % _fake_clients, "--seconds=%d" % _seconds, "--every=%d" % _every,
					"--build-id=measure-%d" % OS.get_process_id()])
				if _compression != "":
					swarm_arguments.append("--compression=" + _compression)
				swarm_arguments.append_array(_swarm_args)
				pids["swarm"] = OS.create_process(OS.get_executable_path(), swarm_arguments, false)
				_pin("swarm", pids["swarm"], false) # Claude 2026-12-04 (P1)
	# Wait for every machine, with room for loading; any still running after that is stopped and said to be.
	var deadline := Time.get_ticks_msec() + int((_seconds + HOST_EXTRA + 60.0) * 1000.0)
	# Claude 2026-12-04 (P1): the server's CPU time, sampled every row's length: the cores it really used.
	var server_pid: int = pids[server_name]
	var cpu_samples: Array = [] # [msec, CPU seconds]
	var next_sample := Time.get_ticks_msec()
	while Time.get_ticks_msec() < deadline and pids.values().any(func(pid: int) -> bool: return OS.is_process_running(pid)):
		await get_tree().create_timer(0.5).timeout
		if OS.get_name() == "Windows" and Time.get_ticks_msec() >= next_sample and OS.is_process_running(server_pid):
			next_sample += _every * 1000
			var cpu := _cpu_seconds(server_pid)
			if cpu >= 0.0:
				cpu_samples.append([Time.get_ticks_msec(), cpu])
	if pids.has("swarm"): # Claude 2026-12-04 (C1)
		names.insert(1, "swarm")
	for machine in names:
		if OS.is_process_running(pids[machine]):
			OS.kill(pids[machine])
			print("(%s didn't finish in time and was stopped)" % machine)
	var trips := 0
	for machine in names:
		trips += _print_machine(machine, folder.path_join(machine + ".log"))
	_print_cpu(server_name, cpu_samples) # Claude 2026-12-04 (P1)
	# Claude 2026-11-30: the bandwidth trip wire (NetRun), checked on every row of every machine.
	var targets := NetRun.bandwidth_targets()
	print("")
	if trips > 0:
		print("=== BANDWIDTH TRIP WIRE: %d rows over target (%d KB/s down, %d up a player, %d a host, on the wire) ===" % [trips, targets[0] / 1024, targets[1] / 1024, targets[2] / 1024])
	else:
		print("=== bandwidth within targets on every row (%d KB/s down, %d up a player, %d a host, on the wire) ===" % [targets[0] / 1024, targets[1] / 1024, targets[2] / 1024])
	print("--- logs: %s ---" % folder)
	get_tree().quit(0)


# Claude 2026-12-04 (P1): pins a machine on Windows: the server (or host) to the first _server_cores logical cores, every other machine to
# the rest, read back so the rows say what really took. Nothing without --server-cores.
var _pinning_notes := PackedStringArray()
func _pin(machine: String, pid: int, is_server: bool) -> void:
	if _server_cores <= 0 or pid <= 0:
		return
	var total := OS.get_processor_count()
	if OS.get_name() != "Windows" or _server_cores >= total:
		_pinning_notes.append("%s: not pinned (%s)" % [machine, "only on Windows" if OS.get_name() != "Windows" else "--server-cores is the whole machine"])
		return
	var all := (1 << total) - 1
	var server_mask := (1 << _server_cores) - 1
	var mask := server_mask if is_server else all & ~server_mask
	var output := []
	OS.execute("powershell", ["-NoProfile", "-Command", "$p = Get-Process -Id %d; $p.ProcessorAffinity = %d; (Get-Process -Id %d).ProcessorAffinity" % [pid, mask, pid]], output, true)
	var read_back := int(String(output[0]).strip_edges()) if not output.is_empty() and String(output[0]).strip_edges().is_valid_int() else -1
	_pinning_notes.append("%s: asked 0x%x, read back %s" % [machine, mask, ("0x%x" % read_back) if read_back >= 0 else "nothing (%s)" % str(output).strip_edges().left(120)])


# Claude 2026-12-04 (P1): a process's CPU time so far (user and kernel, every thread), in seconds; -1 if it can't be read.
func _cpu_seconds(pid: int) -> float:
	var output := []
	OS.execute("powershell", ["-NoProfile", "-Command", "(Get-Process -Id %d).TotalProcessorTime.TotalSeconds" % pid], output, true)
	var text := String(output[0]).strip_edges() if not output.is_empty() else ""
	return float(text) if text.is_valid_float() else -1.0


# Claude 2026-12-04 (P1): the pinning, and the cores the server really used in each row's length, against what it was given.
func _print_cpu(server_name: String, samples: Array) -> void:
	print("")
	print("=== %s's CPU ===" % server_name)
	if _server_cores > 0:
		print("pinned: %d of %d logical cores to %s, the rest to the others; %s" % [_server_cores, OS.get_processor_count(), server_name, "; ".join(_pinning_notes)])
	var used := PackedStringArray()
	for i in range(1, samples.size()):
		var seconds: float = (samples[i][0] - samples[i - 1][0]) / 1000.0
		used.append("%.2f" % ((samples[i][1] - samples[i - 1][1]) / maxf(seconds, 0.001)))
	if used.is_empty():
		print("(no CPU samples)")
		return
	# The rows in play: after the first two (loading, joining) and before the last (leaving).
	var in_play := used.slice(2, maxi(used.size() - 1, 2))
	var total := 0.0
	for value in in_play:
		total += float(value)
	print("cores used, every %d s: %s; in play %.2f%s" % [_every, ", ".join(used), total / maxf(in_play.size(), 1),
		(" of the %d it has" % _server_cores) if _server_cores > 0 else " (not pinned)"])


## A machine's rows from its log, and any script errors in it. Returns how many rows tripped the bandwidth wire.
func _print_machine(machine: String, log_path: String) -> int:
	print("")
	print("=== %s ===" % machine)
	var file := FileAccess.open(log_path, FileAccess.READ)
	if file == null:
		print("(no log: it didn't start)")
		return 0
	var errors := 0
	var trips := 0
	while not file.eof_reached():
		var line := file.get_line()
		if line.begins_with(ROW_MARK):
			print(line.trim_prefix(ROW_MARK))
			if line.contains("! bandwidth over target"):
				trips += 1
		elif line.contains("SCRIPT ERROR"):
			errors += 1
			if errors <= 5:
				print("  ! " + line)
	if errors > 0:
		print("  %d script errors" % errors)
	return trips


# --- A machine: the host or a client ----------------------------------------------------------------

func _play() -> void:
	var diagnostics := GameMode.get_module(DiagnosticsManager) as DiagnosticsManager
	if diagnostics == null:
		_row("no DiagnosticsManager: check the project setting project_base/game_mode/modules")
		get_tree().quit(1)
		return
	NetworkSession.connection_ended.connect(_on_connection_ended)
	# Claude 2026-12-04 (C5 step C): each tick timed from its start to its end (both signals), for the worst one in a row.
	TickDriver.before_tick.connect(func(_dt: float, _tick: int) -> void: _tick_started_usec = Time.get_ticks_usec())
	TickDriver.after_tick.connect(func(_dt: float, tick: int) -> void:
		if _tick_started_usec > 0:
			var took := Time.get_ticks_usec() - _tick_started_usec
			_worst_tick_usec = maxi(_worst_tick_usec, took)
			_tick_usecs.append(took) # Claude 2026-12-04 (P1)
			if NetworkSession.is_server() and NetworkSession.get_snapshot_interval() > 1: # NetworkSession's own after_tick, connected first, sent
				(_sending_tick_usecs if tick % NetworkSession.get_snapshot_interval() == 0 else _quiet_tick_usecs).append(took))
	if _workers >= 0: # Claude 2026-12-04 (P1): the coordinator's --workers, for the server
		TickJobs.set_worker_count(_workers)
	var arena: Node = load(ARENA_SCENE).instantiate()
	arena.team_size = _size
	add_child(arena)
	await get_tree().physics_frame
	arena._port = _port # the sample's own setting, normally from its --port=; set here because its command line is read a frame later
	# Claude 2026-11-30: every packet over 10 KB this machine sends or receives is named in its rows (type, size, reliable), to trace
	# the large packet a joining client sees.
	# Claude 2026-12-04 (N1): --no-packet-log leaves it out: a filter sends every packet on its own (NetworkSession._send), which a
	# server's sending cost then includes.
	# Claude 2026-12-06 (R3): a client asked for the breakdown gets the filter even with --no-packet-log (the server's sending stays as a game's).
	var breakdown_here := _role == "client" and _pass_on.has("--snapshot-breakdown")
	if NetworkSession.packet_filter == null and (not _pass_on.has("--no-packet-log") or breakdown_here):
		NetworkSession.packet_filter = _BigPacketLog.new(_row)
	if NetworkSession.packet_filter is _BigPacketLog and _role == "client" and _pass_on.has("--snapshot-breakdown"): # Claude 2026-12-04
		(NetworkSession.packet_filter as _BigPacketLog).breakdown_on = true
	var modes := {"none": 0, "range": 1, "fastlz": 2, "zlib": 3, "zstd": 4}
	if _snapshot_rate > 0:
		NetworkSession.snapshot_interval_ticks = maxi(1, roundi(float(TickDriver.get_tick_rate()) / _snapshot_rate))
	if _compression != "":
		NetworkSession.packet_compression = modes.get(_compression, 0)
	if _full_until_ack: # Claude 2026-12-07 (C11): only the server's count
		NetworkSession.empty_snapshots_until_ack = false
	if not _introductions.is_empty(): # Claude 2026-12-07 (C11): only the server's count, set everywhere for one rule
		NetworkSession.max_introductions_per_tick = _introductions[0]
		NetworkSession.max_introductions_total_per_tick = _introductions[1]
	if not _send_rates.is_empty(): # Claude 2026-12-04: only the server's count, set everywhere for one rule
		NetworkSession.send_rate_near_distance = _send_rates[0]
		NetworkSession.send_rate_far_distance = _send_rates[1]
		NetworkSession.slowest_send_seconds = _send_rates[2] / NetworkSession.get_snapshot_rate() # snapshots, as time
	for argument in _pass_on: # Claude 2026-12-04 (C1): the sample reads it only from its own command line, which this skips
		if argument.begins_with("--max-clients="):
			arena._max_clients = maxi(int(argument.trim_prefix("--max-clients=")), 1)
		elif argument.begins_with("--build-mode="): # Claude 2026-12-04 (C5 step D)
			var build_modes := {"main": NetworkSessionSingleton.SnapshotBuildMode.MAIN_THREAD, "workers": NetworkSessionSingleton.SnapshotBuildMode.WORKERS}
			NetworkSession.snapshot_build_mode = build_modes.get(argument.trim_prefix("--build-mode="), NetworkSession.snapshot_build_mode)
		elif argument == "--full-ability-records": # Claude 2026-12-06 (R2): every machine, before pawns are made
			NetworkSession.ability_cues_for_followers = false
		elif argument == "--gd-path": # Claude 2026-12-05 (C6)
			NetworkSession.use_native_encoding = false
	# Claude 2026-12-05 (C6): a dedicated server stops without the C++ library, as a real one does, unless the GDScript path is asked for.
	NetworkSession.require_native_library = _role == "server" and NetworkSession.use_native_encoding
	if _role == "host":
		arena._host()
	elif _role == "server": # Claude 2026-11-17: a dedicated server
		arena._host(true)
	else:
		arena._join("127.0.0.1")
	# Claude 2026-11-16: and the spawn distance (the sample's --spawn-distance=)
	_row("%s, %d a faction, spawns %.0f m out, %d ticks a second, %d snapshots a second, %s" % [_role, _size, arena.spawn_distance, TickDriver.get_tick_rate(), roundi(NetworkSession.get_snapshot_rate()), " ".join(_pass_on) if not _pass_on.is_empty() else "no extra settings"])
	var started := Time.get_ticks_msec()
	var next_row := started + _every * 1000
	var spectate_at := started + 3000 if _role == "client" and _pass_on.has("--spectate") else -1 # Claude 2026-11-16
	var polls := 0 # Claude 2026-12-06 (R2): ability runs and steps seen, every few frames (_note_ability_runs)
	var hold_at := -1 # Claude 2026-12-06 (C7): --hold-at
	var release_at := -1
	for argument: String in _pass_on:
		if argument.begins_with("--hold-at=") and _role != "client":
			hold_at = started + int(float(argument.trim_prefix("--hold-at=")) * 1000.0)
	var frame_started := Time.get_ticks_usec()
	while Time.get_ticks_msec() - started < _seconds * 1000 and not _ended:
		await get_tree().process_frame
		_frame_usecs.append(Time.get_ticks_usec() - frame_started) # Claude 2026-12-04 (P1)
		frame_started = Time.get_ticks_usec()
		polls += 1
		if polls % 6 == 0:
			_note_ability_runs()
		if hold_at > 0 and Time.get_ticks_msec() >= hold_at: # Claude 2026-12-06 (C7)
			hold_at = -1
			release_at = Time.get_ticks_msec() + 1000
			TickDriver.hold(&"measure")
			NetworkSession.send_match_state(NetPackets.MatchStatus.BUSY)
			_row("held play for a second (--hold-at)")
		if release_at > 0 and Time.get_ticks_msec() >= release_at:
			release_at = -1
			TickDriver.release(&"measure")
			NetworkSession.send_match_state(NetPackets.MatchStatus.BEGUN)
		if spectate_at > 0 and Time.get_ticks_msec() >= spectate_at:
			spectate_at = -1
			arena._go_to_overview()
			_row("let go of its pawn (V): spectating, controlling nothing")
		if Time.get_ticks_msec() >= next_row:
			next_row += _every * 1000
			@warning_ignore("integer_division") # whole seconds on purpose
			_print_row((Time.get_ticks_msec() - started) / 1000, diagnostics.get_summary(_every))
			_print_enet_row()
			if _role != "client":
				_print_spread()
			else: # Claude 2026-12-06 (C7): the drawing clock, to see why a client runs out of snapshots
				var receiver := NetworkSession.snapshot_receiver
				_row("      drawing: delay %.1f ticks (jitter %.1f ms), drawn %.1f ticks behind the newest snapshot, snapshot pace %.2f, server pace %.2f, tick factor %.2f" % [
					receiver.interpolation_ticks(), receiver.snapshot_jitter_usec / 1000.0, receiver.newest_snapshot_tick - NetworkSession.render_tick,
					receiver.snapshot_pace, NetworkSession._server_pace, TickDriver.tick_factor])
	_count_wire_bytes()
	_print_totals()
	NetworkSession.leave()
	await get_tree().physics_frame
	get_tree().quit(0)


# Claude 2026-12-04 (P1): "n 300, p50 a, p95 b, p99 c, worst d ms" of some times in microseconds.
static func _percentiles_text(usecs: PackedInt32Array) -> String:
	if usecs.is_empty():
		return "none"
	var sorted := usecs.duplicate()
	sorted.sort()
	var at := func(q: float) -> float: return sorted[mini(int(q * sorted.size()), sorted.size() - 1)] / 1000.0
	return "n %d, p50 %.2f, p95 %.2f, p99 %.2f, worst %.2f ms" % [sorted.size(), at.call(0.5), at.call(0.95), at.call(0.99), sorted[sorted.size() - 1] / 1000.0]


func _print_row(at_second: int, s: Dictionary) -> void:
	var parts: Dictionary = s.tick_parts
	var part := func(key: String) -> float: return float(parts.get(key, 0.0))
	_row("%4ds  %s  pawns %d, dead %d   frame %.1f ms (%.0f fps) = physics %.1f (%.2f steps) + scripts %.1f + rest %.1f   ticks/s %.0f, dropped/s %.1f   tick %.2f ms (%d%% of the budget)   load step %d, AI every tick/2nd/4th %s" % [
		at_second, s.role, s.pawns, s.dead, s.frame_ms, s.fps, s.physics_ms, s.steps_per_frame, s.scripts_ms, s.rest_ms, s.ticks_per_second, s.dropped_per_second, s.tick_ms,
		int(100.0 * s.tick_ms * TickDriver.get_tick_rate() / 1000.0), s.load_step, DiagnosticsManager.steps_text(s.step_counts)])
	_row("       ms a tick: input+AI %.2f, simulate %.2f, record %.2f | snapshots in %.2f, reconcile %.2f, remote pawns %.2f | send snapshots %.2f, send inputs %.2f" % [
		part.call("input") + part.call("capture"), part.call("simulate"), part.call("record"), part.call("flush"), part.call("reconcile"), part.call("remote"),
		part.call("send_snapshots"), part.call("send_inputs")])
	if not NetworkSession.is_server(): # Claude 2026-12-05 (RemoteFollower): who places the remote pawns
		var receiver := NetworkSession.snapshot_receiver
		_row("       remote pawns placed by the C++ follower %d, by GDScript %d" % [receiver.get_native_follower_count(), receiver._gd_followers.size()])
	if NetworkSession.is_server(): # Claude 2026-12-04 (C1): the sending cost per client, for the scale curve
		var welcomed := 0
		for peer: int in NetworkSession._peers:
			welcomed += 1 if NetworkSession._peers[peer].welcomed else 0
		if welcomed > 0:
			_row("       sending to %d clients (relevancy, introductions and snapshots): %.2f ms a tick, %.3f ms a client a tick; reading inputs %.2f ms a tick" % [
				welcomed, part.call("send_snapshots"), part.call("send_snapshots") / welcomed, part.call("flush")])
			# Claude 2026-12-04 (C5 step 0): that sending, split: once a tick (relevancy, introductions), once a snapshot (gathering every
			# entity's lists, filling the C++ builder) and per client (building, handing packets to ENet, the rest of the loop).
			# Claude 2026-12-04 (C5 step D): with the build mode. On workers, "build per client" is the main thread's share: starting the
			# builds, the batches it runs itself, and waiting.
			_row("         split, ms a tick (%s): relevancy %.3f, introduce %.3f | gather %.3f, builder %.3f | build per client %.3f (%.3f each), packets %.3f (ENet's flush %.3f), rest of the loop %.3f" % [
				NetworkSessionSingleton.SnapshotBuildMode.keys()[NetworkSession.snapshot_build_mode], part.call("send.relevancy"), part.call("send.introduce"), part.call("send.gather"), part.call("send.builder"),
				part.call("send.build_peers"), part.call("send.build_peers") / welcomed, part.call("send.packets"), part.call("send.flush"), part.call("send.peer_other")])
			var scheduler: Object = TickJobs.get_scheduler() # Claude 2026-12-04 (C5 step D): what a client's build costs on the workers
			if scheduler and NetworkSession.snapshot_build_mode != NetworkSessionSingleton.SnapshotBuildMode.MAIN_THREAD:
				var builds: Dictionary = (scheduler.get_stats()["kinds"] as Dictionary).get("snapshot builds", {})
				var entities: Dictionary = (scheduler.get_stats()["kinds"] as Dictionary).get("snapshot entity pass", {}) # Claude 2026-12-05 (N1)
				if not builds.is_empty():
					_row("         on %d workers: a client's build %.3f ms, an entity's pass %.3f ms (measured by the job system), %d of %d batches run by the main thread" % [
						scheduler.get_worker_count(), float(builds["usec_per_item"]) / 1000.0, float(entities.get("usec_per_item", 0.0)) / 1000.0,
						int(builds["batches_on_main"]), int(builds["batches"])])
			# Claude 2026-12-04 (C5 step C): the worst single tick in this row, whole and its sending, as well as the averages above.
			_row("         worst tick %.2f ms, its sending at worst %.2f ms" % [_worst_tick_usec / 1000.0, NetworkSession.worst_send_usec / 1000.0])
	_worst_tick_usec = 0
	NetworkSession.worst_send_usec = 0
	# Claude 2026-12-04 (P1): percentiles of this row's ticks (each tick's own work) and frames, for budgets at the 99th percentile.
	_row("       ticks %s | frames %s" % [_percentiles_text(_tick_usecs), _percentiles_text(_frame_usecs)])
	if not _sending_tick_usecs.is_empty():
		_row("       ticks that sent a snapshot %s | ticks that didn't %s" % [_percentiles_text(_sending_tick_usecs), _percentiles_text(_quiet_tick_usecs)])
	_tick_usecs = PackedInt32Array()
	_frame_usecs = PackedInt32Array()
	_sending_tick_usecs = PackedInt32Array()
	_quiet_tick_usecs = PackedInt32Array()
	_row("       " + DiagnosticsManager.server_text(s.get("server", {}))) # Claude 2026-11-16: the server's tick rate and load, as this machine sees it
	# Claude 2026-11-30 (step 11): spawns in this row (a joining client builds every pawn already there), and what each cost.
	var built: Array = s.scopes.get(&"netcode.spawn.unit.build", [0.0, 0.0])
	var entered: Array = s.scopes.get(&"netcode.spawn.unit.enter_tree", [0.0, 0.0])
	if built[1] > 0.0:
		var frames := float(s.get("frames", 0))
		_row("       units spawned: %.0f, each %.2f ms to build + %.2f ms to enter the tree; worst frame %.1f ms" % [built[1] * frames if frames > 0.0 else built[1],
			built[0] / built[1], entered[0] / maxf(entered[1], 1e-9), float(s.get("frame_worst_ms", 0.0))])
	# Claude 2026-11-30 (spawns spread out): on the server, how many entities each client is still to be told of.
	if _role != "client" and NetworkSession.is_server():
		var waiting := PackedStringArray()
		for id in multiplayer.get_peers():
			if NetworkSession.peer_waiting_count(id) > 0:
				waiting.append("%d" % NetworkSession.peer_waiting_count(id))
		if not waiting.is_empty():
			_row("       still to tell clients of: %s entities" % ", ".join(waiting))
	if s.has("net"):
		_row("      " + DiagnosticsManager.net_text(s).trim_prefix(" | "))
		_check_bandwidth(s)
	else:
		_row("       net: not connected")


# Claude 2026-11-30: the bandwidth trip wire on this row (5 s by default, so a peak shows): a client's download and upload against
# NetRun's targets, the host's or server's upload per client and in all. Claude 2026-12-03: bytes on the wire, after compression.
# Claude 2026-12-04: the server's row adds the fight's spread as each client sees it: how many entities it knows are within 15 m
# and 30 m of its viewer (straight distance), and how many fall in each send interval under the current send rates (the facing-weighted
# distance, NetSnapshotSender.send_interval). Reaches into the session's records (test code).
func _print_spread() -> void:
	var session := NetworkSession
	var parts: PackedStringArray = []
	for peer: int in session._peers:
		var info: NetworkSessionSingleton.PeerRecord = session._peers[peer]
		if not info.welcomed:
			continue
		var viewer: Variant = session.relevancy._viewer_of(peer, info)
		if not (viewer is Vector3):
			continue
		var within_15 := 0
		var within_30 := 0
		var by_interval := {}
		for entity: NetworkEntity in session.get_entities():
			if not info.known.has(entity.entity_id) or entity.owner_peer == peer:
				continue
			var at: Variant = entity.get_position_or_null()
			if not (at is Vector3):
				continue
			var distance: float = (at as Vector3).distance_to(viewer)
			within_15 += 1 if distance <= 15.0 else 0
			within_30 += 1 if distance <= 30.0 else 0
			var interval := session.snapshot_sender.send_interval(at, viewer, info.has_view, info.view_yaw)
			by_interval[interval] = int(by_interval.get(interval, 0)) + 1
		var intervals: Array = by_interval.keys()
		intervals.sort()
		var shares := ", ".join(intervals.map(func(i: int) -> String: return "every %d: %d" % [i, by_interval[i]]))
		parts.append("%d within 15 m, %d within 30 m (%s)" % [within_15, within_30, shares])
	if not parts.is_empty():
		_row("       spread per client: " + " | ".join(parts))


func _check_bandwidth(s: Dictionary) -> void:
	var targets := NetRun.bandwidth_targets()
	var net: Dictionary = s.net
	var down := float(net.wire_received_kb_s) * 1024.0
	var up := float(net.wire_sent_kb_s) * 1024.0
	if _role == "client":
		if down > targets[0]:
			_row("       ! bandwidth over target: received %.0f KB/s, over %d" % [down / 1024.0, targets[0] / 1024])
		if up > targets[1]:
			_row("       ! bandwidth over target: sent %.0f KB/s, over %d" % [up / 1024.0, targets[1] / 1024])
		return
	var clients := maxi(multiplayer.get_peers().size(), 1)
	if up / clients > targets[0]:
		_row("       ! bandwidth over target: sent %.0f KB/s a client (%d), over %d" % [up / clients / 1024.0, clients, targets[0] / 1024])
	if up > targets[2]:
		_row("       ! bandwidth over target: sent %.0f KB/s in all, over a host's %d" % [up / 1024.0, targets[2] / 1024])


# Claude 2026-11-30: what ENet put on the wire since the last count (after compression). Returns [sent, received] since then.
# Claude 2026-12-03: from NetworkSession's wire counts, ENet's statistics' only reader now (reading them resets them).
var _wire_seen := [0, 0]
func _count_wire_bytes() -> Array:
	var sent := int(NetworkSession.stats.wire_bytes_sent) - int(_wire_seen[0])
	var received := int(NetworkSession.stats.wire_bytes_received) - int(_wire_seen[1])
	_wire_seen = [int(NetworkSession.stats.wire_bytes_sent), int(NetworkSession.stats.wire_bytes_received)]
	_wire_sent += sent
	_wire_received += received
	return [sent, received]


var _app_sent_before := 0 # NetworkSession's bytes_sent at the last ENet row
# Claude 2026-11-30: a row on ENet itself, to trace sent bytes that never reach the wire: what the game handed ENet against what ENet
# sent, and per connection ENet's packet throttle (out of 32: below 32, ENet drops that share of unreliable packets before sending),
# its loss (out of 65536) and round trip.
func _print_enet_row() -> void:
	var wire: Array = _count_wire_bytes()
	var app := int(NetworkSession.stats.bytes_sent)
	var handed := app - _app_sent_before
	_app_sent_before = app
	var text := "enet: handed %.0f KB/s, on the wire %.0f KB/s" % [handed / 1024.0 / _every, wire[0] / 1024.0 / _every]
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet:
		for id in multiplayer.get_peers():
			var peer := enet.get_peer(id)
			if peer == null:
				continue
			text += " | peer %d: throttle %d/32 (limit %d), loss %d, round trip %d ms" % [id, int(peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)),
				int(peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_LIMIT)), int(peer.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS)),
				int(peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))]
	_row("      " + text)


# Claude 2026-12-06 (R2): every ability run (ability, started_at) and step seen running on a pawn this machine draws (a client) or runs
# (the server), so a client's count can be put beside the server's: drawn pawns still play their abilities with cue records alone.
var _ability_runs := {}
var _ability_steps := {}
func _note_ability_runs() -> void:
	var client := _role == "client"
	for entity: NetworkEntity in NetworkSession._entities.values():
		if not is_instance_valid(entity) or (client and not entity.follows_snapshots()):
			continue
		var pawn := entity.get_parent() as Pawn
		if pawn == null or pawn.ability_manager == null:
			continue
		for ability: AbilityBase in pawn.ability_manager.get_abilities():
			if ability.started_at < 0:
				continue
			var run := "%d:%s:%d" % [entity.entity_id, ability.name, ability.started_at]
			_ability_runs[run] = true
			for step_name in ability.get_running_step_names():
				_ability_steps[run + ":" + step_name] = true


func _print_totals() -> void:
	var stats: Dictionary = NetworkSession.stats
	# Claude 2026-11-16 (audit): the average as diagnostics works it out (DiagnosticsManager.average_snapshot_kb): a client's average
	# snapshot, from what was sent to clients on the host and what arrived on a client.
	var host := _role != "client" # Claude 2026-11-17: a host or a dedicated server
	var average := DiagnosticsManager.average_snapshot_kb(stats.snapshot_bytes if host else stats.snapshot_bytes_received, stats.snapshots_sent if host else stats.snapshots_received)
	_row("totals: %.1f MB sent, %.1f MB received, %d snapshots %s (%.1f KB on average), largest packet sent %.1f KB, received %.1f KB" % [
		stats.bytes_sent / 1048576.0, stats.bytes_received / 1048576.0,
		stats.snapshots_sent if host else stats.snapshots_received, "sent" if host else "received", average,
		stats.largest_packet_sent / 1024.0, stats.largest_packet_received / 1024.0])
	# Claude 2026-12-03: names the mode in use (it read "none" whenever --compression= was left out, though the game's default applied).
	_row("        on the wire (ENet, compression %s): %.1f MB sent, %.1f MB received" % [NetworkSession.PacketCompression.keys()[NetworkSession.packet_compression].to_lower(), _wire_sent / 1048576.0, _wire_received / 1048576.0])
	if _role != "client": # Claude 2026-12-06 (R2): the count a client's is compared with
		_row("        ability runs on the pawns it runs: %d (%d steps)" % [_ability_runs.size(), _ability_steps.size()])
	if _role == "client":
		_row("        corrections %d (worst %.2f m), resyncs %d, interpolation underruns %d" % [stats.corrections, stats.correction_worst, stats.resyncs, stats.interpolation_underruns])
		# Claude 2026-12-06 (R2): what the pawns it only draws were seen doing, to compare with the server's own count.
		_row("        ability runs seen on pawns it draws: %d (%d steps)" % [_ability_runs.size(), _ability_steps.size()])
		# Claude 2026-12-06 (C7): deltas that couldn't be rebuilt, and why (NetSnapshotReceiver.delta_failures), and parts that came late.
		_row("        deltas the client couldn't rebuild %d %s, snapshot parts that came late %d, cue records refused %d" % [stats.deltas_without_baseline,
			NetworkSession.snapshot_receiver.delta_failures, NetworkSession.snapshot_receiver.late_parts, int(stats.get("cue_records_refused", 0))])
	if NetworkSession.packet_filter is _BigPacketLog and (NetworkSession.packet_filter as _BigPacketLog).breakdown_on: # Claude 2026-12-04
		var b: Dictionary = (NetworkSession.packet_filter as _BigPacketLog).breakdown
		var all := maxi(int(b.header) + int(b.full_bytes) + int(b.delta_bytes), 1)
		_row("        snapshot breakdown (before compression), %d snapshots: headers %.0f%%, full entities %d at %.0f bytes (%.0f%%), deltas %d at %.1f bytes (%.0f%%), of which framing %.1f bytes" % [
			b.snapshots, 100.0 * b.header / all, b.full, float(b.full_bytes) / maxi(b.full, 1), 100.0 * b.full_bytes / all,
			b.delta, float(b.delta_bytes) / maxi(b.delta, 1), 100.0 * b.delta_bytes / all, float(b.delta_bytes - b.delta_values) / maxi(b.delta, 1)])
		var entries: Dictionary = b.entries
		var names: Array = entries.keys()
		names.sort_custom(func(x, y): return entries[x] > entries[y])
		var parts: Array = []
		for name in names.slice(0, 6):
			parts.append("%s %.0f%%" % [name, 100.0 * entries[name] / all])
		_row("        delta values by entry (share of all bytes): %s" % ", ".join(parts))
		var in_full: Dictionary = b.get("full_entries", {})
		var full_names: Array = in_full.keys()
		full_names.sort_custom(func(x, y): return in_full[x] > in_full[y])
		var full_parts: Array = []
		for name in full_names.slice(0, 6):
			full_parts.append("%s %.0f bytes" % [name, float(in_full[name]) / maxi(b.full, 1)])
		_row("        a full entity's values, on average: %s; full entities by kind: %s; deltas the client couldn't rebuild: %d; bad packets %d" % [
			", ".join(full_parts), b.get("full_kinds", {}), NetworkSession.stats.get("deltas_without_baseline", 0), NetworkSession.stats.get("bad_packets", 0)])
		# Claude 2026-12-07 (C11): how often an entity came in full again, and what that cost.
		var first_fulls := int(b.full) - int(b.get("full_repeats_soon", 0)) - int(b.get("full_repeats_later", 0))
		_row("        fulls again for an entity it had: within 30 ticks %d (%.0f%% of full bytes), later %d (%.0f%%); entities in full at least once %d, so %.2f fulls each" % [
			b.get("full_repeats_soon", 0), 100.0 * int(b.get("full_repeats_soon_bytes", 0)) / maxi(int(b.full_bytes), 1),
			b.get("full_repeats_later", 0), 100.0 * int(b.get("full_repeats_later_bytes", 0)) / maxi(int(b.full_bytes), 1),
			first_fulls, float(b.full) / maxi(first_fulls, 1)])
		# Claude 2026-12-06 (R3): the framing priced on this stream, the same parts written both ways.
		_row("        framing (R3): parts %d bytes, %d before R3 (%.1f%%); packed %d, %d before (%.1f%%)" % [b.get("framed_raw", 0), b.get("before_raw", 0),
			100.0 * (float(b.get("framed_raw", 0)) / maxf(b.get("before_raw", 1), 1.0) - 1.0), b.get("framed_packed", 0), b.get("before_packed", 0),
			100.0 * (float(b.get("framed_packed", 0)) / maxf(b.get("before_packed", 1), 1.0) - 1.0)])
		_row("        a custom list, for example: %s" % b.get("custom_example", "none"))
		_row("        position changes by their biggest axis, in steps: %s; ticks back to the baseline: %s" % [b.positions, b.ticks_back])


func _on_connection_ended(peer: int, reason: String, details: Dictionary) -> void:
	_row("connection: " + DiagnosticsManager.connection_ended_text(peer, reason, details)) # Claude 2026-11-16 (audit): the shared wording
	if _role == "client":
		_ended = true


## One line for the coordinator to pick out of this machine's log.
func _row(text: String) -> void:
	print(ROW_MARK + text)


# Claude 2026-11-30: names packets over 10 KB, sent or received, and holds nothing back (a NetworkSession.packet_filter).
class _BigPacketLog:
	var _say: Callable
	var _named := {}
	## Claude 2026-12-04: --snapshot-breakdown: a client tallies every snapshot it reads (see [method tally_snapshot]).
	var breakdown_on := false
	var breakdown := {"snapshots": 0, "header": 0, "full": 0, "full_bytes": 0, "delta": 0, "delta_bytes": 0, "delta_values": 0,
		"entries": {}, "positions": {}, "ticks_back": {}}
	func _init(say: Callable) -> void:
		_say = say
	func hold_outgoing(peer: int, bytes: PackedByteArray, reliable: bool) -> bool:
		if bytes.size() > 10240: # Claude 2026-12-04 (N1): checked before building the text, which every packet paid for
			_note("sent to %d" % peer, bytes, reliable)
		return false
	func hold_incoming(peer: int, bytes: PackedByteArray) -> bool:
		if bytes.size() > 10240:
			_note("received from %d" % peer, bytes, not NetPackets.is_unreliable(bytes[0]))
		if breakdown_on and bytes.size() > 20 and bytes[0] == NetPackets.Type.SNAPSHOT:
			tally_snapshot(bytes)
		elif breakdown_on and not bytes.is_empty() and bytes[0] == NetPackets.Type.PACKED:
			# Claude 2026-12-06 (R3): most parts come packed (N1); only the few left unpacked were tallied.
			var raw := NetPackets.unpack_part(bytes)
			if raw.size() > 20 and raw[0] == NetPackets.Type.SNAPSHOT:
				tally_snapshot(raw)
		return false

	## Claude 2026-12-06 (R3): one entity of a part as it was before R3's framing: its id whole rather than a gap from the one before,
	## and a delta's ticks back written out where the part's common one stood in. The new bit costs nothing, so the size is the old one's.
	static func _unframe(entity: PackedByteArray, previous: int, common_back: int) -> PackedByteArray:
		var reader := NetPackets.reader(entity)
		var head := NetPackets.get_varint(reader)
		var out := NetPackets.new_buffer()
		NetPackets.put_varint(out, ((previous + (head >> 4)) << 4) | (head & 15))
		if head & 1 and reader.get_available_bytes() > 0: # a delta
			var count_byte := reader.get_u8()
			if count_byte != 0 and not (count_byte & (NetPackets._FROM_OTHER | NetPackets._OWN_BACK)):
				out.put_u8(count_byte | NetPackets._OWN_BACK)
				NetPackets.put_varint(out, common_back)
			else:
				out.put_u8(count_byte)
		out.put_data(entity.slice(reader.get_position()))
		return out.data_array

	## A part's size as sent: packed by the game's own coder where that's smaller (NetworkSession, PACKED), with its type byte.
	static func _packed_size(part: PackedByteArray) -> int:
		var packed := NetPackets.pack_part(part)
		return mini(part.size(), packed.size()) if not packed.is_empty() else part.size()

	## Claude 2026-12-04: what the real stream holds, before compression, to price the bandwidth work (A3) on it rather than on the
	## offline model: entities in full or as deltas, and for a delta its framing (id, flags, ticks back, masks) apart from its values,
	## the values by entry, a position's change by size, and how far back the baseline is.
	func tally_snapshot(bytes: PackedByteArray) -> void:
		var reader := NetPackets.reader(bytes)
		var header := NetSnapshotReceiver.read_header(reader) # Claude 2026-12-06 (R3): its size varies (the common ticks back)
		if header.is_empty():
			return
		var count: int = header.count
		breakdown.snapshots += 1
		breakdown.header += reader.get_position()
		var previous := 0 # ids are gaps from the one before (R3)
		var as_before := bytes.slice(0, 20) # Claude 2026-12-06 (R3): this part as it was before R3, to price the framing exactly
		for e in count:
			var start := reader.get_position()
			var parsed: Variant = NetPackets.read_world(reader, 1, header.common_back, previous)
			if not parsed is Array:
				return
			var item: Array = parsed[0]
			as_before.append_array(_unframe(bytes.slice(start, reader.get_position()), previous, header.common_back))
			previous = item[0] & ~NetworkSessionSingleton.DELTA_ID_BIT
		if reader.get_position() == bytes.size():
			breakdown["framed_raw"] = int(breakdown.get("framed_raw", 0)) + bytes.size()
			breakdown["before_raw"] = int(breakdown.get("before_raw", 0)) + as_before.size()
			breakdown["framed_packed"] = int(breakdown.get("framed_packed", 0)) + _packed_size(bytes)
			breakdown["before_packed"] = int(breakdown.get("before_packed", 0)) + _packed_size(as_before)
		reader.seek(20 + NetPackets.varint_size(header.common_back))
		previous = 0
		for e in count:
			var start := reader.get_position()
			var parsed: Variant = NetPackets.read_world(reader, 1, header.common_back, previous)
			if not parsed is Array:
				return
			var size := reader.get_position() - start
			var item: Array = parsed[0]
			previous = item[0] & ~NetworkSessionSingleton.DELTA_ID_BIT
			if not item[0] & NetworkSessionSingleton.DELTA_ID_BIT:
				breakdown.full += 1
				breakdown.full_bytes += size
				# Claude 2026-12-07 (C11): a full for an entity it already had one of: within 30 ticks, the server sending it again
				# before this client acknowledged it; later, an entity that left its view and came back (or a resync).
				var last_full: Dictionary = breakdown.get_or_add("last_full_tick", {})
				if last_full.has(item[0]):
					var repeat_key := "full_repeats_soon" if int(header.tick) - int(last_full[item[0]]) <= 30 else "full_repeats_later"
					breakdown[repeat_key] = int(breakdown.get(repeat_key, 0)) + 1
					breakdown[repeat_key + "_bytes"] = int(breakdown.get(repeat_key + "_bytes", 0)) + size
				last_full[item[0]] = int(header.tick)
				var full_entity: NetworkEntity = NetworkSession.get_entity(item[0])
				if full_entity != null and full_entity.state != null:
					var kinds: Dictionary = breakdown.get_or_add("full_kinds", {})
					var kind := String(full_entity.get_parent().name).rstrip("0123456789_@")
					kinds[kind] = int(kinds.get(kind, 0)) + 1
					var full_encodings := full_entity.state.get_state_encodings()
					var full_names: Array = []
					for prop in full_entity.state._states:
						full_names.append(prop.entry)
					for k in (item[1] as Array).size():
						var one := NetPackets.new_buffer()
						NetPackets.write_value(one, item[1][k], full_encodings[k] if k < full_encodings.size() else StateEncoding.RAW)
						var full_name: String = full_names[k] if k < full_names.size() else str(k)
						var in_full: Dictionary = breakdown.get_or_add("full_entries", {})
						in_full[full_name] = int(in_full.get(full_name, 0)) + one.data_array.size()
					var side_names := ["(sync list)", "(input list)", "(custom list)"]
					for s in 3:
						var side_list: Array = item[2 + s]
						if side_list.is_empty():
							continue
						var side := NetPackets.new_buffer()
						NetPackets.write_list(side, side_list, full_entity.state.get_sync_encodings() if s == 0 else [])
						var in_full_side: Dictionary = breakdown.get_or_add("full_entries", {})
						in_full_side[side_names[s]] = int(in_full_side.get(side_names[s], 0)) + side.data_array.size()
						if s == 2 and not breakdown.has("custom_example"):
							breakdown["custom_example"] = str(side_list).left(600)
				continue
			breakdown.delta += 1
			breakdown.delta_bytes += size
			var entity: NetworkEntity = NetworkSession.get_entity(item[0] & ~NetworkSessionSingleton.DELTA_ID_BIT)
			if entity == null or entity.state == null:
				continue
			var names: Array = []
			for prop in entity.state._states:
				names.append(prop.entry)
			var encodings := entity.state.get_state_encodings()
			var values: Array = item[1]
			var masks := NetPackets._delta_mask_count(values)
			if masks == 0:
				continue
			var ticks: Dictionary = breakdown.ticks_back
			ticks[values[0]] = int(ticks.get(values[0], 0)) + 1
			var next := 1 + masks
			for m in masks:
				var mask: int = values[1 + m]
				for bit in NetDeltas.MASK_BITS:
					if not mask & (1 << bit) or next >= values.size():
						continue
					var index := m * NetDeltas.MASK_BITS + bit
					var value: Variant = values[next]
					next += 1
					var one := NetPackets.new_buffer()
					NetPackets.write_value(one, value, StateEncoding.RAW if value is Vector3i or index >= encodings.size() else encodings[index])
					breakdown.delta_values += one.data_array.size()
					var name: String = names[index] if index < names.size() else str(index)
					var entries: Dictionary = breakdown.entries
					entries[name] = int(entries.get(name, 0)) + one.data_array.size()
					if value is Vector3i:
						var biggest: int = maxi(absi(value.x), maxi(absi(value.y), absi(value.z)))
						var band := "<64" if biggest < 64 else ("<128" if biggest < 128 else ("<1280" if biggest < 1280 else ">=1280"))
						var positions: Dictionary = breakdown.positions
						positions[band] = int(positions.get(band, 0)) + 1
	func release_due(_now_usec: int) -> void:
		pass
	func clear() -> void:
		pass
	func _note(where: String, bytes: PackedByteArray, reliable: bool) -> void:
		if bytes.size() <= 10240:
			return
		var names: Array = NetPackets.Type.keys()
		var type := int(bytes[0])
		var type_name: String = names[type - 1] if type >= 1 and type <= names.size() else str(type)
		var extra := ""
		if type == NetPackets.Type.WORLD_MESSAGE and bytes.size() >= 5:
			extra = ", channel hash %d" % bytes.decode_u32(1)
		if type == NetPackets.Type.SNAPSHOT and bytes.size() > 20 and not _named.has(bytes.size()):
			# What's in it: each entity, and its biggest values by their encoded size (said once per packet size).
			_named[bytes.size()] = true
			var reader := NetPackets.reader(bytes)
			var header := NetSnapshotReceiver.read_header(reader) # Claude 2026-12-06 (R3)
			var parsed: Variant = NetPackets.read_world(reader, header.count, header.common_back) if not header.is_empty() else null
			if parsed is Array:
				for item: Array in parsed:
					var entity: NetworkEntity = NetworkSession.get_entity(item[0] & ~NetworkSessionSingleton.DELTA_ID_BIT)
					var sizes: Array = []
					var entries: Array = []
					if entity and entity.state:
						for prop in entity.state._states:
							entries.append(prop.entry)
					for k in (item[1] as Array).size():
						sizes.append([var_to_bytes(item[1][k]).size(), entries[k] if k < entries.size() else str(k)])
					sizes.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
					extra += " || entity %s (%s): %d state values, biggest %s" % [item[0], entity.get_parent().name if entity else "?", (item[1] as Array).size(), str(sizes.slice(0, 4))]
		_say.call("big packet %s: %s, %d bytes, %s%s, at tick %d" % [where, type_name, bytes.size(), "reliable" if reliable else "unreliable", extra, TickDriver.tick])
