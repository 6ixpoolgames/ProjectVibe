## Written by Claude (claude-opus-5-5), 2026-11-04: starts a group of test machines as separate Godot processes and collects
## what each one wrote. Shared by net_selftest.gd and net_measure.gd.
class_name NetRun
extends RefCounted

const NODE_SCENE := "res://assets/scripts/netcode/tests/net_test_node.tscn"
## Extra time for processes to start and finish, on top of how long the longest machine plays.
const EXTRA_SECONDS := 15.0
## Earlier runs' folders kept in user://net_test (each test process has one); older ones are deleted at a test's first run.
const RUNS_KEPT := 20

## Claude 2026-11-16 (wider audit): every script error on any machine, over every run() so far in this test. A test checks it is 0
## at its end, so a script error on a client or server fails the test even where no check looked at that machine's results.
## GDScript note: a static var belongs to the class, so it keeps counting across calls.
static var script_errors_seen := 0
static var _pruned := false

## Claude 2026-11-30 (the owner's request): a bandwidth trip wire. Every machine's bytes a second over its measuring window are
## compared with what a player's connection is expected to carry; going over doesn't stop anything, it's noted in
## [member bandwidth_trips], printed, and the tests check it is empty, as they do script errors. Targets, per player, in bytes a
## second: a client's download (what the server sends it), and its upload (its inputs). The server's upload is counted per client,
## and in total against what a home connection can give a host.
## From the command line, after "--": --bandwidth-down-kb=N, --bandwidth-up-kb=N and --bandwidth-host-kb=N.
## Claude 2026-12-03: bytes on the wire (after ENet's compression, NetworkSession.stats wire_bytes_*), and the targets of the
## 40-50 player range (docs/netcode/BANDWIDTH_AND_COMMAND_STREAM_PROPOSAL.md): a host with ~8 Mbit/s of upload, ~6 of it the game's,
## split over 50 clients. Was 128 KB/s down, counted before compression.
const BANDWIDTH_DOWN_TARGET := 15 * 1024 # 120 kbit/s: what a crowded battle may send a player
const BANDWIDTH_UP_TARGET := 16 * 1024 # 128 kbit/s: inputs only
const BANDWIDTH_HOST_TARGET := 750 * 1024 # 6 Mbit/s: a host's whole upload
## Every trip so far, one line each ("client_1 received 140 KB/s, over its 128 KB/s"), over every run() in this test.
static var bandwidth_trips: PackedStringArray = []


## Claude 2026-12-10: how much later than the server's each client's clock starts, per client in launch order: the gap the launches used
## to have (0.3 s of real time each), kept so scenario timings measure from the same moment. See [method wait_for_server].
const SERVER_READY_GAP := 0.3
## The longest a client waits for the server's ready file before it starts anyway (and its join then fails, which the test reports).
const SERVER_READY_TIMEOUT := 30.0


## A server machine calls this once it's listening: writes the ready file NetRun named (--server-ready), holding the time it became
## ready (Unix seconds, the clock every process shares). Nothing without that setting.
static func say_server_ready(settings: Dictionary) -> void:
	if not settings.has("server-ready"):
		return
	var path := String(settings["server-ready"])
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_string(str(Time.get_unix_time_from_system()))
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path) # whole or not there, never half written


## A client machine asks this each frame before it starts: true once it may start its clock and join, which is when the server's ready
## file is there and launch-index times [constant SERVER_READY_GAP] has passed since the server became ready, or once
## [constant SERVER_READY_TIMEOUT] has passed since waited_since_msec (its own start). True at once without the setting.
static func server_ready_for(settings: Dictionary, waited_since_msec: int) -> bool:
	if not settings.has("server-ready"):
		return true
	if Time.get_ticks_msec() - waited_since_msec > int(SERVER_READY_TIMEOUT * 1000.0):
		push_warning("NetRun: the server wasn't ready after %.0f s; starting anyway." % SERVER_READY_TIMEOUT)
		return true
	var path := String(settings["server-ready"])
	if not FileAccess.file_exists(path):
		return false
	var ready_at := FileAccess.get_file_as_string(path).to_float()
	var offset := float(settings.get("launch-index", 1)) * SERVER_READY_GAP
	return Time.get_unix_time_from_system() >= ready_at + offset


## A range of ports for this run of a test, so two runs at once can't connect to each other. Each test adds to this as it goes.
static func first_port() -> int:
	return 24500 + (OS.get_process_id() % 400) * 50


## Starts every machine in machines ({name: {setting: value}}), waits for them all to finish, and returns {name: result}.
## A machine that didn't finish in time is stopped, and has "timed_out" in its result. owner is any node in the tree.
## Claude 2026-11-18: node_scene is the scene each machine runs (net_test_node by default; the projectile test has its own).
static func run(owner: Node, run_name: String, machines: Dictionary, port: int, node_scene := NODE_SCENE) -> Dictionary:
	# Claude 2026-11-25: the folders of earlier test processes pile up (2.4 GB by then), so only the newest are kept.
	if not _pruned:
		_pruned = true
		prune_runs("user://net_test")
	# Claude 2026-11-05: each run of a test keeps its own folder, because two copies of the project share one user data folder.
	var folder := ProjectSettings.globalize_path("user://net_test/%d/%s" % [OS.get_process_id(), run_name])
	DirAccess.make_dir_recursive_absolute(folder)
	var pids: Dictionary = {}
	var outs: Dictionary = {}
	var longest := 0.0
	var ready_path := "%s/server.ready" % folder
	DirAccess.remove_absolute(ready_path)
	var client_index := 0
	var has_server := false # a run whose clients join a server elsewhere (--address) has nothing to wait for
	for machine_name: String in machines:
		has_server = has_server or String((machines[machine_name] as Dictionary).get("role", "server")) == "server"
	for machine_name: String in machines:
		var settings: Dictionary = machines[machine_name]
		var out_path := "%s/%s.json" % [folder, machine_name]
		DirAccess.remove_absolute(out_path)
		outs[machine_name] = out_path
		# Claude 2026-11-07, from the audit of 6df1464: each machine writes its own log file. On Windows a child's output never reaches
		# this process, so script errors in a client or server went unseen.
		var log_path := "%s/%s.log" % [folder, machine_name]
		DirAccess.remove_absolute(log_path)
		var arguments := PackedStringArray(["--headless", "--log-file", log_path, "--path", ProjectSettings.globalize_path("res://"), node_scene, "--"])
		arguments.append("--name=%s" % machine_name)
		arguments.append("--port=%d" % port)
		arguments.append("--out=%s" % out_path)
		for key: String in settings:
			arguments.append("--%s=%s" % [key, str(settings[key])])
		# Claude 2026-11-30: every machine of one run names the same build, so the handshake compares that, not the project's files: a
		# machine started seconds later no longer finds different files when someone edits the project meanwhile (another instance
		# working in the same checkout). A machine given its own build id (a test of refusing other builds) keeps it.
		if not settings.has("build-id"):
			arguments.append("--build-id=netrun-%d-%s" % [OS.get_process_id(), run_name])
		# Claude 2026-11-09 (scaling spec step 6): a test run with "-- --tick-rate=30" runs its machines at that rate too. The server
		# chooses it; clients get it in the handshake anyway.
		# Claude 2026-12-05 (C6): unless the scenario gives a machine its own rate (a test of a server at another rate): that wins.
		for user_argument in OS.get_cmdline_user_args():
			if user_argument.begins_with("--tick-rate=") and not settings.has("tick-rate"):
				arguments.append(user_argument)
		# Claude 2026-12-10: the server has to be listening before anyone joins. It writes a ready file once it is (say_server_ready),
		# and each client waits for that file before its clock starts and it joins (server_ready_for). Was a fixed 0.3 s between
		# launches, which a slow start under load outran. A client's clock still starts where it did with a quick start: its launch index
		# times SERVER_READY_GAP after the server's, so the scenarios' timings mean what they did.
		if has_server:
			arguments.append("--server-ready=%s" % ready_path)
		if has_server and String(settings.get("role", "server")) != "server":
			client_index += 1
			arguments.append("--launch-index=%d" % client_index)
		longest = maxf(longest, float(settings.get("seconds", 8)) + float(settings.get("delay", 0)))
		pids[machine_name] = OS.create_process(OS.get_executable_path(), arguments, false)
	var deadline := Time.get_ticks_msec() + int((longest + EXTRA_SECONDS + SERVER_READY_TIMEOUT) * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var all_done := true
		for machine_name: String in pids:
			if OS.is_process_running(pids[machine_name]):
				all_done = false
		if all_done:
			break
		await owner.get_tree().create_timer(0.1).timeout
	var results: Dictionary = {}
	for machine_name: String in pids:
		if OS.is_process_running(pids[machine_name]):
			OS.kill(pids[machine_name])
			results[machine_name] = {"timed_out": true}
			continue
		var file := FileAccess.open(outs[machine_name], FileAccess.READ)
		if file == null:
			results[machine_name] = {"timed_out": true, "no_output": true}
			continue
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		results[machine_name] = parsed if parsed is Dictionary else {"timed_out": true, "bad_output": true}
	# Claude 2026-11-07: every machine's script errors, from its log file, into its result as "script_errors" and "script_error_lines".
	for machine_name: String in results:
		var errors := _script_errors_in("%s/%s.log" % [folder, machine_name])
		results[machine_name]["script_errors"] = errors.size()
		script_errors_seen += errors.size()
		results[machine_name]["script_error_lines"] = errors.slice(0, 5)
		# On Windows nobody would see these otherwise, so they're printed here, where the test's own log shows them. On Linux the
		# child already printed them to this process's output.
		if OS.get_name() == "Windows":
			for line: String in errors.slice(0, 5):
				print("  [%s] %s" % [machine_name, line])
	_check_bandwidth(results, machines)
	return results


## The bandwidth targets in force: [down, up] in bytes a second, the constants unless the command line says otherwise.
## [down, up, host] in bytes a second.
static func bandwidth_targets() -> Array:
	var down := BANDWIDTH_DOWN_TARGET
	var up := BANDWIDTH_UP_TARGET
	var host := BANDWIDTH_HOST_TARGET
	# Claude 2026-12-06: the upload target is written for 60 ticks. A client sends one input packet a tick, so above 60 it grows
	# with the rate (sending every other tick instead would add a tick of input delay); below 60 it stays.
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--tick-rate="):
			up = int(up * maxf(1.0, float(argument.trim_prefix("--tick-rate=")) / TickDriverSingleton.REFERENCE_RATE))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--bandwidth-down-kb="):
			down = int(argument.trim_prefix("--bandwidth-down-kb=")) * 1024
		elif argument.begins_with("--bandwidth-up-kb="):
			up = int(argument.trim_prefix("--bandwidth-up-kb=")) * 1024
		elif argument.begins_with("--bandwidth-host-kb="):
			host = int(argument.trim_prefix("--bandwidth-host-kb=")) * 1024
	return [down, up, host]


## Notes a trip (see [member bandwidth_trips]) and prints it. For a test that measures its own way (mass_battle_net_measure).
static func trip_bandwidth(line: String) -> void:
	bandwidth_trips.append(line)
	print("  ! bandwidth over target: " + line)


# Each machine's rates over its measuring window against the targets: a client's download and upload; the server's upload per client.
static func _check_bandwidth(results: Dictionary, machines: Dictionary) -> void:
	var targets := bandwidth_targets()
	var clients := 0
	for machine_name: String in machines:
		if String((machines[machine_name] as Dictionary).get("role", "server")) != "server":
			clients += 1
	for machine_name: String in results:
		var result: Dictionary = results[machine_name]
		if not result.has("measure_start_usec"):
			continue # it didn't get as far as measuring
		# Claude 2026-12-03: a machine flooding on purpose (--garbage) is left out. Its flood goes past the game's own byte count,
		# so only the wire count sees it.
		if (machines.get(machine_name, {}) as Dictionary).has("garbage"):
			continue
		var band := bandwidth(result)
		var server := String((machines.get(machine_name, {}) as Dictionary).get("role", "server")) == "server"
		if server:
			var per_client: float = band.sent / maxi(clients, 1)
			if per_client > targets[0]:
				trip_bandwidth("%s sent %.0f KB/s a client, over the %.0f KB/s a player may download" % [machine_name, per_client / 1024.0,
					targets[0] / 1024.0])
			if band.sent > targets[2]:
				trip_bandwidth("%s sent %.0f KB/s in all, over a host's %.0f KB/s" % [machine_name, band.sent / 1024.0, targets[2] / 1024.0])
		else:
			if band.received > targets[0]:
				trip_bandwidth("%s received %.0f KB/s, over its %.0f KB/s" % [machine_name, band.received / 1024.0, targets[0] / 1024.0])
			if band.sent > targets[1]:
				trip_bandwidth("%s sent %.0f KB/s, over its %.0f KB/s" % [machine_name, band.sent / 1024.0, targets[1] / 1024.0])


## Deletes all but the newest keep run folders in parent (folders named by a process id), never this process's own. A test that
## keeps its own folder of runs elsewhere calls it on that folder.
static func prune_runs(parent: String, keep: int = RUNS_KEPT) -> void:
	var own := str(OS.get_process_id())
	var folders: Array = [] # [modified time, name]
	for folder_name in DirAccess.get_directories_at(parent):
		if folder_name.is_valid_int() and folder_name != own:
			folders.append([FileAccess.get_modified_time(parent.path_join(folder_name)), folder_name])
	folders.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0]) # oldest first
	for i in maxi(folders.size() - keep, 0):
		_remove_tree(parent.path_join(folders[i][1]))


static func _remove_tree(path: String) -> void:
	for folder_name in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(folder_name))
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


## Claude 2026-11-07: every line of a machine's log that reports a script error. Empty if the log is missing.
static func _script_errors_in(log_path: String) -> PackedStringArray:
	var found := PackedStringArray()
	var file := FileAccess.open(log_path, FileAccess.READ)
	if file == null:
		return found
	while not file.eof_reached():
		var line := file.get_line()
		if line.contains("SCRIPT ERROR"):
			found.append(line)
	return found


## Claude 2026-11-07: how many script errors all machines in a run's results had together. A test can check this is 0.
static func total_script_errors(results: Dictionary) -> int:
	var total := 0
	for machine_name: String in results:
		total += int(results[machine_name].get("script_errors", 0))
	return total


## How far a predicted pawn was from the server on each tick, as first predicted, in metres. The result is
## {"average": m, "worst": m, "ticks": n}. entity_id is the pawn, client and server are results from run().
static func prediction_error(client: Dictionary, server: Dictionary, entity_id: int) -> Dictionary:
	var own: Dictionary = client.get("positions", {}).get(str(entity_id), {})
	var truth: Dictionary = server.get("positions", {}).get(str(entity_id), {})
	var from_tick: int = int(client.get("measure_from_tick", 0))
	var total := 0.0
	var worst := 0.0
	var count := 0
	for tick_text: String in own:
		if int(tick_text) < from_tick or not truth.has(tick_text):
			continue
		var error := _distance(own[tick_text], truth[tick_text])
		total += error
		worst = maxf(worst, error)
		count += 1
	return {"average": total / maxi(count, 1), "worst": worst, "ticks": count}


## How far a remote pawn as drawn was from the server's position at the moment being drawn, in metres. Near zero means the
## interpolation matches what really happened. Also gives how far behind the client's own tick it was drawn, in ticks.
static func view_error(client: Dictionary, server: Dictionary, entity_id: int) -> Dictionary:
	var views: Dictionary = client.get("views", {}).get(str(entity_id), {})
	var truth: Dictionary = server.get("positions", {}).get(str(entity_id), {})
	var from_tick: int = int(client.get("measure_from_tick", 0))
	var total := 0.0
	var worst := 0.0
	var behind_total := 0.0
	var step_worst := 0.0
	var count := 0
	var previous: Variant = null
	for tick_text: String in views:
		if int(tick_text) < from_tick:
			continue
		var view: Array = views[tick_text]
		var render := float(view[0])
		behind_total += int(tick_text) - render
		var before_text := str(floori(render))
		var after_text := str(floori(render) + 1)
		if truth.has(before_text) and truth.has(after_text):
			var a: Array = truth[before_text]
			var b: Array = truth[after_text]
			var weight := render - floori(render)
			var at_render := [lerpf(a[0], b[0], weight), lerpf(a[1], b[1], weight), lerpf(a[2], b[2], weight)]
			var error := _distance([view[1], view[2], view[3]], at_render)
			total += error
			worst = maxf(worst, error)
			count += 1
		if previous != null:
			step_worst = maxf(step_worst, _distance([view[1], view[2], view[3]], previous))
		previous = [view[1], view[2], view[3]]
	return {"average": total / maxi(count, 1), "worst": worst, "ticks": count, "behind_ticks": behind_total / maxi(count, 1), "largest_step": step_worst}


## Bytes per second this machine sent and received while measuring.
## Claude 2026-12-03: bytes on the wire (after compression) where ENet counted any, else what the game handed it.
static func bandwidth(machine: Dictionary) -> Dictionary:
	var stats: Dictionary = machine.get("stats", {})
	var seconds: float = (float(machine.get("measure_end_usec", 0)) - float(machine.get("measure_start_usec", 0))) / 1000000.0
	if seconds <= 0.0:
		return {"sent": 0.0, "received": 0.0}
	var prefix := "wire_" if float(stats.get("wire_bytes_sent", 0)) > 0.0 else ""
	return {
		"sent": (float(stats.get(prefix + "bytes_sent", 0)) - float(machine.get(prefix + "bytes_sent_start", 0))) / seconds,
		"received": (float(stats.get(prefix + "bytes_received", 0)) - float(machine.get(prefix + "bytes_received_start", 0))) / seconds,
	}


## The entity a client owns, from its summary.
static func own_entity(client: Dictionary) -> Dictionary:
	for entity: Dictionary in client.get("summaries", []):
		if int(entity.get("owner", -1)) == int(client.get("peer", -2)):
			return entity
	return {}


## Every entity a client owns, from its summary.
static func own_entities(client: Dictionary) -> Array:
	var owned: Array = []
	for entity: Dictionary in client.get("summaries", []):
		if int(entity.get("owner", -1)) == int(client.get("peer", -2)):
			owned.append(entity)
	return owned


## What a machine last knew about an entity, even if it's gone by the end. Clients quit before the server does.
static func summary_of(machine: Dictionary, entity_id: int) -> Dictionary:
	for entity: Dictionary in machine.get("summaries", []):
		if int(entity.get("id", -1)) == entity_id:
			return entity
	return {}


static func _distance(a: Array, b: Array) -> float:
	return Vector3(float(a[0]), float(a[1]), float(a[2])).distance_to(Vector3(float(b[0]), float(b[1]), float(b[2])))
