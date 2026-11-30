# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 6 (docs/ui/UI_V0_PROPOSAL.md 4.5): the
# graph view model's skill-tree rules (locked until what comes before is started and points allow, taking spends points and unlocks
# what follows, ranks) and the node graph view (a styled button per node, its tooltip, clicking takes, zooming around a point within
# its limits, panning, framing the whole graph).
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_graph_selftest.tscn"
extends SelfTest


func _tree() -> GraphViewModel:
	var tree := GraphViewModel.new()
	tree.points = 3
	tree.add(GraphNodeView.make(&"strike", "Strike", Vector2(0, 0)))
	tree.add(GraphNodeView.make(&"cleave", "Cleave", Vector2(-1, 1), 2))
	tree.add(GraphNodeView.make(&"focus", "Focus", Vector2(1, 1), 1, 3))
	tree.add(GraphNodeView.make(&"whirl", "Whirlwind", Vector2(0, 2), 1))
	tree.link(&"strike", &"cleave")
	tree.link(&"strike", &"focus")
	tree.link(&"cleave", &"whirl")
	tree.link(&"focus", &"whirl")
	return tree


func _ready() -> void:
	print("--- UI graph self-test ---")
	UIManager.apply_preset(null)
	_test_rules()
	await _test_view()
	await get_tree().process_frame
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _test_rules() -> void:
	var tree := _tree()
	var State := GraphViewModel.NodeState
	_check_equal(tree.state(&"strike"), State.AVAILABLE, "a node with nothing before it is available")
	_check_equal(tree.state(&"cleave"), State.LOCKED, "one after an untaken node is locked")
	_check(not tree.take(&"cleave"), "a locked node can't be taken")
	_check(tree.take(&"strike") and tree.points == 2, "taking a node spends its cost")
	_check_equal(tree.state(&"strike"), State.TAKEN, "and it's taken")
	_check_equal(tree.state(&"cleave"), State.AVAILABLE, "which unlocks what follows")
	_check_equal(tree.state(&"whirl"), State.LOCKED, "a node needing two needs both")
	_check(tree.take(&"focus") and tree.state(&"focus") == State.AVAILABLE and tree.node(&"focus").rank == 1, "a ranked node stays available until its last rank")
	_check_equal(tree.state(&"cleave"), State.LOCKED, "with too few points left (1 of 2), a node is locked")
	_check_equal(tree.requirements(&"whirl"), [&"cleave", &"focus"] as Array[StringName], "a node's requirements are the links into it")


func _test_view() -> void:
	var tree := _tree()
	var view := NodeGraphView.new()
	view.size = Vector2(500, 400)
	add_child(view)
	view.bind(tree)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(view.button_for(&"strike") != null and view.button_for(&"whirl") != null, "a button per node")
	_check_equal(view.button_for(&"strike").theme_type_variation, UISkin.GRAPH_NODE_AVAILABLE, "styled by its state")
	_check_equal(view.button_for(&"cleave").theme_type_variation, UISkin.GRAPH_NODE_LOCKED, "a locked node, locked")
	var tip := UITooltipData.of(view.button_for(&"cleave"))
	_check(tip != null and tip.footer.contains("needs Strike"), "a locked node's tooltip says what it needs")
	var pressed: Array[StringName] = []
	view.node_pressed.connect(func(id: StringName) -> void: pressed.append(id))
	view.button_for(&"strike").pressed.emit()
	_check(pressed == ([&"strike"] as Array[StringName]) and tree.state(&"strike") == GraphViewModel.NodeState.TAKEN, "clicking an available node takes it")
	_check_equal(view.button_for(&"strike").theme_type_variation, UISkin.GRAPH_NODE_TAKEN, "and it shows taken")
	_check_equal(view.button_for(&"cleave").theme_type_variation, UISkin.GRAPH_NODE_AVAILABLE, "and the next one available")
	_check(view.button_for(&"focus").text.contains("0/3"), "a ranked node shows its ranks")
	var whole := Rect2(view.to_view(Vector2.ZERO), Vector2.ZERO)
	for id in [&"strike", &"cleave", &"focus", &"whirl"]:
		var button := view.button_for(id)
		whole = whole.merge(Rect2(view.to_view(button.position), button.size * view.zoom))
	_check(Rect2(Vector2.ZERO, view.size).encloses(whole), "framing fits the whole graph in view")
	var anchor := Vector2(100, 80)
	var under := (anchor - view.to_view(Vector2.ZERO)) / view.zoom
	view.set_zoom(view.zoom * 1.5, anchor)
	_check(view.to_view(under).distance_to(anchor) < 0.5, "zooming keeps the point under the pointer where it is")
	view.set_zoom(100.0)
	_check_near(view.zoom, view.max_zoom, 0.001, "zoom stops at its limit")
	var before := view.to_view(Vector2.ZERO)
	view.pan(Vector2(30, -20))
	_check(view.to_view(Vector2.ZERO).is_equal_approx(before + Vector2(30, -20)), "panning moves the graph")
	view.queue_free()
