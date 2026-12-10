## Written by Claude (claude-opus-5-5), 2026-12-08: the AI batch runner's comparison test (AI batcher rounds 1 and 2, docs/pawn/
## AI_BATCHER_PROPOSAL.md 2.7). Plays the same mass battle with the batch runner on and off, each a separate headless run of the
## determinism check (it starts Godot itself, one run at a time), and requires identical results: the state store's fingerprint every
## tick (every entity's row), every decision record and every order each pawn's behaviours give, in each pawn's own order. The batched
## run checks every C++ decision's facts first (AIDecisionChecks.check_every_decision), so a fact written through late fails it too.
## Run at load step 4 (pawns stepping, runs covering four ticks) and at load step 1, with every job on the main thread (--workers=0):
## with worker threads the mass battle itself isn't always the same run to run (about one 900-tick run in four parts late on, batch on
## or off), which would make this test flaky.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/ai/tests/ai_batch_compare_selftest.tscn"
extends SelfTest

const RUN_SCENE := "res://assets/scripts/samples/tests/determinism_check.tscn"
const SIZE := 6
const TICKS := 900

var _folder := ""


func _ready() -> void:
	print("--- AI batch runner on/off comparison ---")
	_folder = OS.get_user_data_dir().path_join("ai_batch_compare")
	DirAccess.make_dir_recursive_absolute(_folder)
	for step in [4, 1]:
		_compare(step)
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _compare(step: int) -> void:
	var off := _run("off", step)
	var on := _run("on", step)
	if off.is_empty() or on.is_empty():
		_check(false, "both runs finished (load step %d)" % step)
		return
	var fingerprints_same := FileAccess.get_file_as_bytes(off["out"]) == FileAccess.get_file_as_bytes(on["out"])
	_check(fingerprints_same and FileAccess.get_file_as_bytes(off["out"]).size() > 0,
			"load step %d: every entity's row the same every tick, batch on and off" % step)
	var lines_off := _per_pawn(off["decisions"])
	var lines_on := _per_pawn(on["decisions"])
	var first := _first_difference(lines_off, lines_on)
	_check(first == "", "load step %d: the same decisions and orders, pawn by pawn (%d lines)%s" % [step, lines_off.size(),
			"" if first == "" else ": first differs at " + first])
	var summary: String = on["summary"]
	var decided := int(summary.get_slice("decided ", 1).get_slice(",", 0)) if summary.contains("decided ") else 0
	var stale := int(summary.get_slice("stale facts ", 1)) if summary.contains("stale facts ") else -1
	_check(decided > 0, "load step %d: the batch decided rows in C++ (%s)" % [step, summary.trim_prefix("# ")])
	# Claude 2026-12-10 (AI batcher round 2): its sense phase sensed rows in C++ too, and with the runner off nothing was.
	var sensed := int(summary.get_slice("sense rows batched ", 1).get_slice(",", 0)) if summary.contains("sense rows batched ") else 0
	_check(sensed > 0, "load step %d: the batch sensed rows in C++" % step)
	_check(String(off["summary"]).contains("sense rows batched 0,"), "load step %d: with the runner off, no row was sensed in a batch" % step)
	_check(stale == 0, "load step %d: no fact was stale before any batched decision" % step)
	_check(String(off["summary"]).contains("decided 0,"), "load step %d: with the runner off, nothing was batched" % step)


# One run: {out, decisions, summary}, or {} if it failed.
func _run(batch: String, step: int) -> Dictionary:
	var out := _folder.path_join("fp_%s_%d.bin" % [batch, step])
	var decisions := _folder.path_join("decisions_%s_%d.txt" % [batch, step])
	var arguments := ["--headless", "--fixed-fps", "60", "--path", ProjectSettings.globalize_path("res://"), RUN_SCENE, "--",
		"--out=" + out, "--size=%d" % SIZE, "--ticks=%d" % TICKS, "--load-step=%d" % step, "--record-decisions=" + decisions,
		"--check-facts", "--workers=0", "--ai-batch=" + batch]
	print("  running the mass battle, batch %s, load step %d ..." % [batch, step])
	var output := []
	var code := OS.execute(OS.get_executable_path(), arguments, output, true)
	var text: String = "\n".join(output)
	if code != 0 or text.contains("SCRIPT ERROR") or not FileAccess.file_exists(decisions):
		print(text.right(2000))
		return {}
	var lines := FileAccess.get_file_as_string(decisions).split("\n", false)
	var summary := lines[lines.size() - 1] if not lines.is_empty() else ""
	return {"out": out, "decisions": lines, "summary": summary}


# The lines sorted by tick and pawn, each pawn's own lines in the order written (the batch groups a tick's events by phase).
func _per_pawn(lines: PackedStringArray) -> Array:
	var keyed: Array = []
	for i in lines.size():
		var line := lines[i]
		if line.begins_with("#"):
			continue
		keyed.append([int(line.get_slice("\t", 0)), line.get_slice("\t", 1), i, line])
	keyed.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	return keyed.map(func(entry: Array) -> String: return entry[3])


func _first_difference(a: Array, b: Array) -> String:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return "\n    off: %s\n    on:  %s" % [String(a[i]).left(400), String(b[i]).left(400)]
	if a.size() != b.size():
		return "the line counts (%d off, %d on)" % [a.size(), b.size()]
	return ""
