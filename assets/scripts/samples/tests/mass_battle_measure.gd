## Written by Claude (claude-opus-5-5), 2026-11-15: measures the mass battle, the owner's request: how close three factions of a
## given size get to the edge of a tick, through the march and the fight in the middle. Not pass/fail: it prints a row every 10 s of
## game time, diagnostics v0's numbers averaged over those 10 s (Claude 2026-11-16: was the PerformanceOverlay's). One size per run, since the game mode and session carry over
## between arenas in one process. Headless, so nothing is drawn: a windowed game adds rendering on top (F4 in the sample shows it).
## Run from the project folder (add --tick-rate=30 to measure at 30 ticks a second):
##   godot --headless --fixed-fps 60 --path . "res://assets/scripts/samples/tests/mass_battle_measure.tscn" -- --size=50 --seconds=150
## --fixed-fps 60 runs it as fast as the computer can while every frame still counts as 1/60 s, so the game time is the same however
## slow the ticks are. Leave it out to measure in real time, where slow ticks get dropped (the dropped column).
## Claude 2026-11-16: --scopes adds a line per row with every timed part in ms a tick, to see what each phase spends its time on.
## Claude 2026-11-15: the sample records a replay, as playing it does; --no-record leaves that out, to measure what recording costs.
## Recording runs in TickDriver's after_tick, so it shows in the "other" column.
## Claude 2026-11-16, for windowed runs (leave out --headless and --fixed-fps to measure what playing feels like): each row also
## shows the frame, the per-frame scripts (process), drawing on the CPU and GPU, and draw calls. --no-visuals hides the toy figures
## and swords and stops their per-frame scripts; --no-shadows switches the lights' shadows off. Comparing runs shows what each costs.
## Claude 2026-11-17 (scaling spec 6.2, shadow decider step 5a): --record-decisions=<file> records every AI decision with an
## AIDecisionRecorder and saves them as JSON lines (user:// or a full path), for checking a second decider against real fights. The
## recording adds its own cost to the AI's timings, so measure without it.
## Claude 2026-11-17: --ai-shadow has GDScript decide and the C++ decider check it (AIDecisionChecks.set_check_against_gdscript), and
## prints how often they agreed. Claude 2026-11-18: --ai-gdscript has every pawn decide in GDScript (the backup), to compare with
## C++ (the main path, the default); with --scopes, a C++ decision shows as ai.decide.cpp.
## Claude 2026-11-17: --decision-interval=N sets every AI's decision_interval_ticks (15 by default, 4 decisions a second), to compare
## what deciding less often saves and how the fight goes (the dead column).
## Claude 2026-11-18 (ranged attack, pawn spec 8.24): every pawn has a RangedAttack and a Shoot behaviour now, and each row has a bolts
## line. --no-ranged switches the AI's shooting off and --melee-off its melee, to compare; projectiles suit smaller sizes (25 to 100).
## Claude 2026-11-27: --json=<file> writes each row as a line of JSON with every scope (detailed ones on), for
## tools/profiling/profile_mass_battle.py, which runs it several times and averages.
## Claude 2026-12-05: --light (with --json) leaves the detailed scopes off; --ai-intervals=<step 2>,<step 4>[,<distant>] sets the
## SignificanceManager's AI interval dials (ticks at 60 a second), to compare what sensing and deciding less often saves;
## --load-step=N forces the load ladder's step.
## Claude 2026-12-08 (simulation round 6): --senses-gdscript has memory's senses write in GDScript (AIMemory.use_native_writer off: the
## twins of AIMemoryWriter's passes), to price what the C++ passes save.
## Claude 2026-12-08 (spawn spikes, S1): each row also gives the worst ticks, not only the average: the worst tick and the 99th
## percentile over the row's 10 s, and the ticks a unit spawned on (spawning.spawn), their mean and worst, beside the other ticks' mean.
## The json rows carry them too (tick_worst_ms, tick_p99_ms, spawn_ticks, spawn_tick_ms, spawn_tick_worst_ms, calm_tick_ms), and
## spawn_excess: for each scope, how much more a spawn tick spends in it than the other ticks (ms), where a spawn tick's extra goes.
## worst_tick_scopes: the worst tick's costliest scopes (ms), to see what made it the worst.
## The mass battle sample's --spawn-setup-window=N and --max-spawns-per-tick=N set the spawn manager's dials.
extends Node

var _size := 50
var _seconds := 150
var _record := true # Claude 2026-11-15
var _visuals := true # Claude 2026-11-16
var _shadows := true
var _max_slides := -1 # Claude 2026-11-16 (movement experiments): -1: as the scenes have it (Godot's default, 6)
var _pawn_collision := true
var _skip_still_moves := false
var _steps := true # Claude 2026-11-16 (pawn spec 8.21): off with --no-steps
var _scopes := false # Claude 2026-11-16: --scopes prints every timed part each row (the owner's question: what does simulate spend it on?)
var _decisions_path := "" # Claude 2026-11-17: --record-decisions=<file>
var _decisions: AIDecisionRecorder = null
var _shadow := false # Claude 2026-11-17: --ai-shadow
var _gdscript_only := false # Claude 2026-11-18: --ai-gdscript
var _decision_interval := -1 # Claude 2026-11-17: --decision-interval=N; -1 leaves the scenes' own
var _no_ranged := false # Claude 2026-11-18: --no-ranged: the AI never shoots (the Shoot behaviours find no attack)
var _melee_off := false # Claude 2026-11-18: --melee-off: the AI only shoots (the melee Attack behaviours find no attack)
var _bolts_fired := 0 # Claude 2026-11-18: projectiles spawned since the last row
var _bolts_in_flight := {}
var _bolts_most := 0
var _json_path := "" # Claude 2026-11-27: --json=<file>: each row's numbers and scopes as a line of JSON, for tools/profiling
var _json: FileAccess = null
var _ai_intervals := PackedInt32Array() # Claude 2026-12-05: --ai-intervals=<at step 2>,<at step 4>[,<distant>], the SignificanceManager's AI interval dials


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--size="):
			_size = int(argument.trim_prefix("--size="))
		elif argument.begins_with("--seconds="):
			_seconds = int(argument.trim_prefix("--seconds="))
		elif argument == "--no-record": # Claude 2026-11-15
			_record = false
		elif argument == "--no-visuals": # Claude 2026-11-16
			_visuals = false
		elif argument == "--no-shadows":
			_shadows = false
		elif argument.begins_with("--max-slides="): # Claude 2026-11-16 (movement experiments)
			_max_slides = int(argument.trim_prefix("--max-slides="))
		elif argument == "--no-pawn-collision":
			_pawn_collision = false
		elif argument == "--skip-still-moves":
			_skip_still_moves = true
		elif argument == "--no-steps": # Claude 2026-11-16 (pawn spec 8.21): every AI pawn every tick, for comparing
			_steps = false
		elif argument == "--scopes": # Claude 2026-11-16
			_scopes = true
			PerfScopes.detailed = true # Claude 2026-11-17: and the fine-grained ones (one per state, behaviour and sense)
		elif argument.begins_with("--record-decisions="): # Claude 2026-11-17
			_decisions_path = argument.trim_prefix("--record-decisions=")
		elif argument == "--ai-shadow": # Claude 2026-11-17
			_shadow = true
		elif argument == "--ai-gdscript": # Claude 2026-11-18
			_gdscript_only = true
		elif argument == "--senses-gdscript": # Claude 2026-12-08 (simulation round 6)
			AIMemory.use_native_writer = false
		elif argument.begins_with("--decision-interval="): # Claude 2026-11-17
			_decision_interval = int(argument.trim_prefix("--decision-interval="))
		elif argument == "--no-ranged": # Claude 2026-11-18
			_no_ranged = true
		elif argument == "--melee-off":
			_melee_off = true
		elif argument == "--no-scene-cache": # Claude 2026-11-30 (step 11): units built from their body every spawn, for comparing
			PawnDefinition.cache_scenes = false
		elif argument.begins_with("--json="): # Claude 2026-11-27: also switches the scopes on, detailed ones included
			_json_path = argument.trim_prefix("--json=")
			PerfScopes.detailed = not OS.get_cmdline_user_args().has("--light")
		elif argument.begins_with("--load-step="): # Claude 2026-12-05: forces the load ladder's step (1, 2 or 4), so a cheaper change
			TickDriver.load_step_override = int(argument.trim_prefix("--load-step=")) # isn't measured at another step than before
		elif argument.begins_with("--ai-intervals="): # Claude 2026-12-05
			for part in argument.trim_prefix("--ai-intervals=").split(","):
				_ai_intervals.append(int(part))
		elif argument == "--light": # Claude 2026-12-05: with --json, the detailed scopes stay off, so tick times carry no timing cost
			PerfScopes.detailed = false
		elif argument == "--full-ability-records": # Claude 2026-12-06 (R2): no cue section, to price building it
			NetworkSession.ability_cues_for_followers = false
	if _json_path != "":
		_json = FileAccess.open(_json_path, FileAccess.WRITE)
		if _json == null:
			print("--- can't write %s (error %d) ---" % [_json_path, FileAccess.get_open_error()])
			get_tree().quit(1)
			return
	if not _visuals:
		get_tree().node_added.connect(_on_node_added)
	# Claude 2026-11-16 (movement experiments): each pawn's movement settings, set as it enters the tree.
	get_tree().node_added.connect(func(node: Node) -> void:
		var pawn := node as Pawn
		if pawn == null:
			return
		if _max_slides > 0:
			pawn.max_slides = _max_slides
		if not _pawn_collision:
			pawn.collision_mask &= ~2 # pawns are on layer 2 (pawn.tscn); the ground stays on 1
		pawn.skip_move_when_still = _skip_still_moves)
	if _decision_interval > 0: # Claude 2026-11-17: every AI context as it enters the tree
		get_tree().node_added.connect(func(node: Node) -> void:
			if node is AIManager:
				(node as AIManager).decision_interval_ticks = _decision_interval)
	# Claude 2026-11-18: the ranged attack, switched off (enabled) without removing it. Claude 2026-11-25: was pointing its action at
	# one nothing is bound to; settings now come from a shared definition, and enabled is the node's own switch.
	if _no_ranged or _melee_off:
		get_tree().node_added.connect(func(node: Node) -> void:
			var attack := node as AIAttackBehaviour
			if attack == null:
				return
			var ranged := attack.settings.presses_action == &"ability_3"
			if (ranged and _no_ranged) or (not ranged and _melee_off):
				attack.enabled = false)
	NetworkSession.entity_spawned.connect(func(entity: NetworkEntity) -> void:
		if entity.get_parent() is Projectile:
			_bolts_fired += 1
			_bolts_in_flight[entity.entity_id] = true
			_bolts_most = maxi(_bolts_most, _bolts_in_flight.size()))
	NetworkSession.entity_despawned.connect(func(entity_id: int) -> void: _bolts_in_flight.erase(entity_id))
	if not _record and GameMode.replay_recorder:
		GameMode.replay_recorder.enabled = false
	var arena: Node = load("res://assets/scenes/samples/mass_battle_sample.tscn").instantiate()
	arena.team_size = _size
	add_child(arena)
	await get_tree().physics_frame
	if not _shadows: # Claude 2026-11-16
		for light: Node in arena.find_children("*", "Light3D", true, false):
			(light as Light3D).shadow_enabled = false
	# Claude 2026-11-16: the numbers come from diagnostics v0 now (the PerformanceOverlay is gone), as 10 s averages.
	var diagnostics := GameMode.get_module(DiagnosticsManager) as DiagnosticsManager
	if diagnostics == null:
		print("--- no DiagnosticsManager: check the project setting project_base/game_mode/modules ---")
		get_tree().quit(1)
		return
	arena._start_offline()
	# Claude 2026-12-03: the mass battle starts behind a loading phase now (MatchStarter): measure from when play begins.
	while TickDriver.waiting_to_begin_play:
		await get_tree().physics_frame
	if _decisions_path != "": # Claude 2026-11-17
		_decisions = AIDecisionRecorder.new()
		_decisions.max_records = 2000000 # a whole run, at any size here
		add_child(_decisions)
		_decisions.start()
		print("--- recording AI decisions to %s (adds to the AI's timings) ---" % _decisions_path)
	# Claude 2026-11-17, 2026-11-18; 2026-11-26: the switches are diagnostics' (AIDecisionChecks), now that each pawn owns its decider.
	AIDecisionChecks.reset_counts()
	if _shadow:
		AIDecisionChecks.set_check_against_gdscript(true)
		print("--- GDScript decides and the C++ decider checks it (shadow mode) ---")
	elif _gdscript_only:
		AIDecisionChecks.set_all_in_gdscript(true)
		print("--- every pawn decides in GDScript (the backup) ---")
	else:
		print("--- AI decisions: C++ (the main path) ---")
	# Claude 2026-11-16: in a window, the overview of the middle, where the fight is: the most there is to draw. Now the spectator at the
	# overview point (V), keeping nothing loaded, as the old overhead camera did; the player's pawn stands where it started, under its AI.
	if DisplayServer.get_name() != "headless":
		arena._go_to_overview()
	# Claude 2026-11-16: and how far out the factions start (the sample's --spawn-distance=, 300 as laid out)
	print("--- Mass battle, %d a faction, spawns %.0f m out, %d ticks a second, %s%s%s%s%s%s ---" % [_size, arena.spawn_distance, TickDriver.get_tick_rate(), "recording a replay" if _record else "no replay",
		"" if _visuals else ", no toy visuals", "" if _shadows else ", no shadows", ", max_slides %d" % _max_slides if _max_slides > 0 else "",
		"" if _pawn_collision else ", no pawn-pawn collision", ", skipping still moves" if _skip_still_moves else ""])
	# Claude 2026-11-16 (pawn spec 8.21): --no-steps runs every AI pawn every tick (no distance steps, no load ladder), for comparing.
	if not _ai_intervals.is_empty() and GameMode.significance_manager: # Claude 2026-12-05
		var significance: SignificanceManager = GameMode.significance_manager
		significance.ai_interval_at_step_2_ticks = _ai_intervals[0]
		significance.ai_interval_at_step_4_ticks = _ai_intervals[1] if _ai_intervals.size() > 1 else 0
		significance.distant_ai_interval_ticks = _ai_intervals[2] if _ai_intervals.size() > 2 else 0
		print("--- AI intervals: at most every %d ticks at step 2, %d at step 4, %d distant ---" % [significance.ai_interval_at_step_2_ticks,
				significance.ai_interval_at_step_4_ticks, significance.distant_ai_interval_ticks])
	if not _steps:
		if GameMode.significance_manager:
			GameMode.significance_manager.steps_by_distance = false
		TickDriver.load_step_override = 1
	print("--- %s ---" % ("AI pawns step by distance and load (each row: load step, and AI pawns at every tick/2nd/4th)" if _steps else "every AI pawn every tick (--no-steps)"))
	print(" time   pawns frozen dead   input+AI  simulate  record  other   tick ms  budget%  physics a step (worst frame)  outside ticks  dropped/s")
	var started := Time.get_ticks_msec()
	var ticks_per_row := 10 * TickDriver.get_tick_rate()
	for i in _seconds * TickDriver.get_tick_rate():
		await get_tree().physics_frame
		if i == 0 or i % ticks_per_row != 0:
			continue
		var s: Dictionary = diagnostics.get_summary(10.0)
		var parts: Dictionary = s.tick_parts
		var outside: float = maxf(s.physics_ms - s.tick_ms * s.steps_per_frame, 0.0)
		var n := {"pawns": s.pawns, "frozen": s.frozen, "dead": s.dead, "input_ms": parts.get("input", 0.0) + parts.get("capture", 0.0),
			"simulate_ms": parts.get("simulate", 0.0), "record_ms": parts.get("record", 0.0),
			"other_ms": parts.get("before_tick", 0.0) + parts.get("after_tick", 0.0), "tick_ms": s.tick_ms, "budget_ms": 1000.0 / TickDriver.get_tick_rate(),
			"physics_ms": s.physics_ms / maxf(s.steps_per_frame, 1.0), "physics_worst_ms": s.frame_worst_ms, "outside_ticks_ms": outside,
			"dropped_per_second": s.dropped_per_second, "frame_ms": s.frame_ms, "fps": s.fps,
			"process_ms": s.scripts_ms, "render_cpu_ms": s.render_cpu_ms, "render_gpu_ms": s.render_gpu_ms, "draw_calls": s.draw_calls,
			"objects": s.objects}
		@warning_ignore("integer_division") # whole seconds on purpose
		print("%4ds   %5d %6d %4d   %8.2f  %8.2f  %6.2f  %5.2f   %7.2f  %6d%%  %15.1f (%6.1f)  %13.1f  %9.1f" % [i / TickDriver.get_tick_rate(), n["pawns"], n["frozen"], n["dead"], n["input_ms"], n["simulate_ms"], n["record_ms"], n["other_ms"], n["tick_ms"], int(100.0 * n["tick_ms"] / n["budget_ms"]), n["physics_ms"], n["physics_worst_ms"], n["outside_ticks_ms"], n["dropped_per_second"]])
		print("        load step %d   AI pawns at every tick/2nd/4th %s" % [s.get("load_step", 1), DiagnosticsManager.steps_text(s.get("step_counts", {}))]) # Claude 2026-11-16
		var worst := _tick_extremes(diagnostics, int(s.get("frames", 0))) # Claude 2026-12-08 (S1)
		n.merge(worst)
		print("        ticks: worst %.2f ms, 99th percentile %.2f; %d with a spawn: %.2f ms mean, worst %.2f; the others %.2f ms mean" % [
			worst["tick_worst_ms"], worst["tick_p99_ms"], worst["spawn_ticks"], worst["spawn_tick_ms"], worst["spawn_tick_worst_ms"], worst["calm_tick_ms"]])
		var excess: Dictionary = worst["spawn_excess"]
		var most := excess.keys()
		most.sort_custom(func(a: String, b: String) -> bool: return excess[a] > excess[b])
		print("        a spawn tick's extra, ms: " + ", ".join(most.slice(0, 8).map(func(scope: String) -> String: return "%s %+.2f" % [scope, excess[scope]])))
		var in_worst: Dictionary = worst["worst_tick_scopes"]
		print("        the worst tick's costliest parts, ms: " + ", ".join(in_worst.keys().map(func(scope: String) -> String: return "%s %.2f" % [scope, in_worst[scope]])))
		var flight: Array = s.scopes.get(&"projectile.flight", [0.0, 0.0]) # Claude 2026-11-18
		print("        bolts: %.1f fired a second, %d in flight now (most %d), flight %.2f ms a frame, %.1f us each" % [_bolts_fired / 10.0,
			_bolts_in_flight.size(), _bolts_most, flight[0], 1000.0 * flight[0] / maxf(flight[1], 1.0)])
		_bolts_fired = 0
		_bolts_most = _bolts_in_flight.size()
		# Claude 2026-11-16 (movement experiments): movement: move_and_slide's cost and calls a frame, and skipped moves.
		var moves: Array = s.scopes.get(&"pawn.move_and_slide", [0.0, 0.0])
		var skipped: Array = s.scopes.get(&"pawn.move_skipped", [0.0, 0.0])
		print("        move_and_slide %.2f ms a frame, %.0f calls, %.1f us each; %.0f skipped" % [moves[0], moves[1], 1000.0 * moves[0] / maxf(moves[1], 1.0), skipped[1]])
		# Claude 2026-11-16: the frame as a whole, for windowed runs
		print("        frame %.1f ms (%d fps)   scripts %.1f ms   drawing CPU %.1f ms, GPU %.1f ms   %d draw calls, %d objects" % [n["frame_ms"], n["fps"], n["process_ms"], n["render_cpu_ms"], n["render_gpu_ms"], n["draw_calls"], n["objects"]])
		# Claude 2026-11-16: --scopes: every timed part, most expensive first. Claude 2026-11-16 (audit): TickDriver's phases ("tick.")
		# as ms a tick, from the summary's tick_parts; everything else as ms a frame, as it's summed, since some run once a frame
		# (animation.*) and others inside ticks (pawn.move_and_slide is inside simulate), and a frame can hold more or fewer ticks.
		if _scopes:
			var per_tick := PackedStringArray()
			var per_frame := PackedStringArray()
			for part: String in s.tick_parts:
				if float(s.tick_parts[part]) >= 0.02:
					per_tick.append("%s %.2f" % [part, s.tick_parts[part]])
			for scope: StringName in s.scopes:
				var entry: Array = s.scopes[scope]
				if not String(scope).begins_with("tick.") and float(entry[0]) >= 0.02:
					per_frame.append("%s %.2f (%.0f calls)" % [scope, entry[0], entry[1]])
			print("        ms a tick: " + ", ".join(per_tick))
			print("        ms a frame (%.2f ticks a frame): %s" % [s.steps_per_frame, ", ".join(per_frame)])
			# Claude 2026-11-20: the state store's last commit, to see where the commit phase goes
			var store: Object = TickDriver.store
			if store:
				var st: Dictionary = store.get_stats()
				print("        store: last commit %.2f ms, %d rows read, %d carried, %d entities, %d bound" % [st["commit_usec"] / 1000.0,
						st["rows_read"], st["rows_carried"], st["entities"], st["bound"]])
		# Claude 2026-11-27: --json: the row as one line, every scope as [ms a frame, calls a frame], for tools/profiling.
		if _json:
			var row := n.duplicate()
			@warning_ignore("integer_division")
			row["second"] = i / TickDriver.get_tick_rate()
			row["load_step"] = s.get("load_step", 1)
			# Claude 2026-12-05: AI pawns at every tick, 2nd and 4th, for the profile's ladder line
			var counts: Dictionary = s.get("step_counts", {})
			var by_step := {}
			for step: Variant in counts:
				by_step[str(step)] = counts[step]
			row["step_counts"] = by_step
			row["steps_per_frame"] = s.steps_per_frame
			row["tick_parts"] = s.tick_parts
			var scopes := {}
			for scope: StringName in s.scopes:
				scopes[String(scope)] = s.scopes[scope]
			row["scopes"] = scopes
			_json.store_line(JSON.stringify(row))
			_json.flush()
	# Claude 2026-11-15: the replay's size, before stopping it
	var recorder: ReplayRecorder = GameMode.replay_recorder
	if recorder and recorder.is_recording():
		var ticks := recorder.get_ticks_recorded()
		recorder.stop_recording(true) # Claude 2026-12-01: it reads the file next
		var size := FileAccess.get_file_as_bytes(recorder.get_recording_path()).size()
		print("replay: %.2f MB for %d ticks, %.1f MB a minute, %s" % [size / 1048576.0, ticks, size / 1048576.0 / (ticks / 60.0 / 60.0) if ticks > 0 else 0.0, recorder.get_recording_path()])
	# Claude 2026-11-17, 2026-11-18: how the AI decided
	var counts := AIDecisionChecks.get_counts()
	if _shadow:
		print("shadow decider: %d of %d decisions agree (%.3f%%), %d differ" % [counts["agreed"], counts["checked"],
			100.0 * counts["agreed"] / maxf(counts["checked"], 1.0), counts["differs"]])
		# Claude 2026-12-06 (simulation round 4): the state checks C++ made beside GDScript's, and inputs worked out differently
		print("shadow states: %d of %d state checks differ; inputs worked out differently: %d" % [counts["states_differ"],
			counts["states_checked"], counts["stale_facts"]])
	print("AI decisions made in C++: %d; answers GDScript gave for behaviours C++ can't judge: %d" % [counts["cpp"], counts["gdscript_answers"]])
	# Claude 2026-11-17: the AI decisions, saved, with a summary
	if _decisions:
		_decisions.stop()
		var error := _decisions.save(_decisions_path)
		print("decisions: %s, saved to %s (%s)" % [JSON.stringify(_decisions.summary()), _decisions_path, "ok" if error == OK else "error %d" % error])
	if _json:
		_json.close()
	print("--- done in %.0f s ---" % ((Time.get_ticks_msec() - started) / 1000.0))
	get_tree().quit(0)


# Claude 2026-12-08 (S1): the worst ticks of the last frames (a row's 10 s), from the diagnostics history: each frame's tick phases
# ("tick." scopes) over the ticks it ran, the frames with a unit spawn (spawning.spawn) apart from the rest.
const _TICK_PHASES: Array[StringName] = [&"tick.input", &"tick.capture", &"tick.simulate", &"tick.record", &"tick.commit",
	&"tick.before_tick", &"tick.after_tick"]


func _tick_extremes(diagnostics: DiagnosticsManager, frames: int) -> Dictionary:
	var history := diagnostics.get_history()
	var out := {"tick_worst_ms": 0.0, "tick_p99_ms": 0.0, "spawn_ticks": 0, "spawn_tick_ms": 0.0, "spawn_tick_worst_ms": 0.0, "calm_tick_ms": 0.0}
	if history == null:
		return out
	var steps_at := history.column(&"steps")
	var ticks := PackedFloat64Array()
	var spawn_sum := 0.0
	var calm_sum := 0.0
	var calm := 0
	var spawn_scopes := {} # scope -> microseconds summed over the spawn frames' ticks
	var worst_age := -1
	var worst_ms := -1.0
	var calm_scopes := {}
	for age in mini(frames, history.size()):
		var steps := history.value(steps_at, age) if steps_at >= 0 else 1.0
		if steps < 1.0:
			continue # no tick ran in this frame
		var scopes: Dictionary = history.scopes(age)
		var usec := 0.0
		for phase in _TICK_PHASES:
			var entry: Variant = scopes.get(phase)
			if entry != null:
				usec += float(entry[0])
		var ms := usec / 1000.0 / steps
		ticks.append(ms)
		if ms > worst_ms:
			worst_ms = ms
			worst_age = age
		var spawned := scopes.has(&"spawning.spawn")
		if spawned:
			out["spawn_ticks"] += 1
			spawn_sum += ms
			out["spawn_tick_worst_ms"] = maxf(out["spawn_tick_worst_ms"], ms)
		else:
			calm += 1
			calm_sum += ms
		var sums: Dictionary = spawn_scopes if spawned else calm_scopes
		for scope: StringName in scopes:
			sums[scope] = float(sums.get(scope, 0.0)) + float(scopes[scope][0]) / steps
	if ticks.is_empty():
		return out
	ticks.sort()
	out["tick_worst_ms"] = ticks[ticks.size() - 1]
	out["tick_p99_ms"] = ticks[mini(ticks.size() - 1, int(ticks.size() * 0.99))]
	out["spawn_tick_ms"] = spawn_sum / out["spawn_ticks"] if out["spawn_ticks"] > 0 else 0.0
	out["calm_tick_ms"] = calm_sum / calm if calm > 0 else 0.0
	var excess := {}
	if out["spawn_ticks"] > 0 and calm > 0:
		for scope: StringName in spawn_scopes:
			var more: float = (spawn_scopes[scope] / out["spawn_ticks"] - float(calm_scopes.get(scope, 0.0)) / calm) / 1000.0
			if absf(more) >= 0.02:
				excess[String(scope)] = more
	out["spawn_excess"] = excess
	var in_worst := {}
	if worst_age >= 0:
		var frame: Dictionary = history.scopes(worst_age)
		var names := frame.keys().filter(func(scope: StringName) -> bool: return not String(scope).begins_with("tick."))
		names.sort_custom(func(a: StringName, b: StringName) -> bool: return frame[a][0] > frame[b][0])
		for scope: StringName in names.slice(0, 8):
			in_worst[String(scope)] = float(frame[scope][0]) / 1000.0
	out["worst_tick_scopes"] = in_worst
	return out


# Claude 2026-11-16: --no-visuals: each toy figure and sword is hidden once it's ready, and its per-frame script stopped, so the run
# shows what the game costs without them. GDScript note: CONNECT_ONE_SHOT disconnects after the first call; ready is waited for
# because Godot switches processing on at ready for any script with a _process.
func _on_node_added(node: Node) -> void:
	if node is ToyWaddle or node is FloatingSword:
		node.ready.connect(func() -> void:
			node.set_process(false)
			(node as Node3D).visible = false, CONNECT_ONE_SHOT)
