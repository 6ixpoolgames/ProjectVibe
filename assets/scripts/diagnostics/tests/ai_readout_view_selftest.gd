## Written by Claude (claude-opus-5-5), 2026-11-28: headless self-test for AIReadoutView (F11): hidden it has no labels; shown it gives
## the AI pawns nearest the camera a readout (within its radius, at most max_readouts), whose text names the state and behaviour, the
## target first with its awareness, the other rows, and the top scores; a pawn freed while shown is dropped without an error; hidden
## again it frees its labels; and F11 in DiagnosticsPanels toggles it.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/diagnostics/tests/ai_readout_view_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/pawn/pawn.tscn"
const GOBLIN_SCENE := "res://assets/scenes/samples/arena_goblin.tscn" # one with behaviours, for the scores
const NEVER := 100000000


func _ready() -> void:
	print("--- AI readout view self-test ---")
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0, -0.5, 0)
	add_child(floor_body)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 8, 8)
	add_child(camera)
	camera.make_current()
	await _test_view()
	await _test_panel_key()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _test_view() -> void:
	var observer := await _make_pawn("Observer", 1, Vector3.ZERO, GOBLIN_SCENE)
	var near := await _make_pawn("Near", 0, Vector3(0, 0, -3))
	var middle := await _make_pawn("Middle", 0, Vector3(4, 0, -6))
	var far := await _make_pawn("Far", 0, Vector3(0, 0, -90))
	var tick := TickDriver.tick
	observer.ai.memory.record_sighting(near, 0.6, tick, near.global_position)
	observer.ai.memory.record_sighting(middle, 0.4, tick, middle.global_position)
	observer.ai.target_selector.update_target(tick)
	var view := AIReadoutView.new()
	add_child(view)
	await get_tree().process_frame
	_check(not view.visible and view.get_child_count() == 0, "it starts hidden, with no labels")
	view.set_shown(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var pawns := view.get_pawns()
	_check(pawns.size() == 3 and not pawns.has(far), "shown, the AI pawns within its radius get a readout, the far one none")
	_check(not pawns.is_empty() and pawns[0] == observer, "nearest the camera first")
	_check(_visible_labels(view) == 3, "one label each")
	var text := view.describe(observer)
	print("  readout: " + text.replace("\n", " | "))
	var lines := text.split("\n")
	_check(lines.size() >= 3 and lines[0].contains(String(observer.ai.current_state_name())), "the first line names the state")
	_check(lines.size() >= 2 and lines[1].begins_with("> " + String(near.name)) and lines[1].contains("60%"),
		"the target's row comes next, marked, with its awareness")
	_check(lines.size() >= 3 and lines[2].contains(String(middle.name)) and lines[2].contains("40%"), "then the other rows")
	var last := lines[lines.size() - 1]
	_check(lines.size() == 4 and last.count(" · ") == 2 and last.contains("."), "and the top three scores")
	view.max_readouts = 2
	view.set_shown(false)
	view.set_shown(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(view.get_pawns().size() == 2 and _visible_labels(view) == 2, "max_readouts caps the readouts")
	near.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.2).timeout # past the next refresh
	_check(view.get_pawns().size() == 2 and view.get_pawns().has(middle), "a pawn freed while shown is dropped, with no error")
	view.set_shown(false)
	await get_tree().process_frame
	_check(not view.visible and view.get_child_count() == 0, "hidden again, its labels are freed")
	view.queue_free()
	for pawn in [observer, middle, far]:
		pawn.queue_free()
	await get_tree().process_frame


func _test_panel_key() -> void:
	var manager := GameMode.get_module(DiagnosticsManager) as DiagnosticsManager
	var panels: DiagnosticsPanels = manager._panels if manager else null
	_check(panels != null, "the diagnostics module has its panels")
	if panels == null:
		return
	_check(not panels.is_shown(KEY_F11), "F11 starts hidden")
	panels.toggle(KEY_F11)
	_check(panels.is_shown(KEY_F11) and manager.get_node_or_null("AIReadoutView") != null, "F11 shows the AI readouts, made under the manager")
	panels.toggle(KEY_F11)
	_check(not panels.is_shown(KEY_F11), "and F11 again hides them")


func _visible_labels(view: AIReadoutView) -> int:
	var count := 0
	for child in view.get_children():
		if child is Label3D and child.visible:
			count += 1
	return count


## A pawn with the default parts, on a team, that never senses or decides on its own.
func _make_pawn(pawn_name: String, team: int, at: Vector3, scene := PAWN_SCENE) -> Pawn:
	var pawn: Pawn = load(scene).instantiate()
	pawn.name = pawn_name
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	pawn.ai.decision_interval_ticks = NEVER
	pawn.ai.sensing_manager.sense_interval_ticks = NEVER
	pawn.ai.sensing_manager.refresh_interval_ticks = NEVER
	for i in 2:
		await get_tree().physics_frame
	return pawn
