# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 7 (docs/ui/UI_V0_PROPOSAL.md 4.5, 4.7):
# the HUD (opened by UIManager.hud(), beside play), its screen regions (each in its place, panels stacking in order, none
# overlapping at several window sizes), the stat bar (value, readout, low colour, the trail catching up), debug keys (InputMap
# actions, clashes found) and world labels.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_hud_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- UI HUD self-test ---")
	UIManager.apply_preset(null)
	await _test_hud_and_regions()
	_test_stat_bar()
	_test_debug_keys()
	_test_world_labels()
	UIManager.close(&"hud")
	await get_tree().process_frame
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _panel(text: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = text.to_pascal_case()
	var label := Label.new()
	label.text = text
	panel.add_child(label)
	return panel


func _test_hud_and_regions() -> void:
	var hud := UIManager.hud()
	_check(hud != null and UIManager.is_open(&"hud") and UIManager.hud() == hud, "UIManager.hud() opens the HUD once")
	_check(hud.layer == UILayers.Layer.HUD and not UIManager.blocks_game_input() and not get_tree().paused, "on the HUD layer, beside play")
	var Region := ScreenRegions.Region
	var regions := hud.regions
	var health := regions.add(_panel("Health 96 / 120"), Region.TOP_LEFT, 0)
	var buffs := regions.add(_panel("Buffs"), Region.TOP_LEFT, 5)
	var mana := regions.add(_panel("Mana"), Region.TOP_LEFT, 1)
	_check(regions.region_node(Region.TOP_LEFT).get_children() == [health, mana, buffs], "panels in a region stack by their order")
	for region: int in Region.values():
		if region != Region.TOP_LEFT:
			regions.add(_panel("%s panel with some text" % Region.keys()[region]), region)
	var window := get_tree().root
	for size in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(800, 600)]:
		window.size = size
		await get_tree().process_frame
		await get_tree().process_frame
		var screen := hud.get_viewport().get_visible_rect().grow(0.5)
		var rects: Array[Rect2] = []
		var outside := PackedStringArray()
		for region: int in Region.values():
			var box := regions.region_node(region)
			if not screen.encloses(box.get_global_rect()):
				outside.append(Region.keys()[region])
			rects.append(box.get_global_rect())
		var overlaps := 0
		for i in rects.size():
			for j in range(i + 1, rects.size()):
				if rects[i].grow(-1.0).intersects(rects[j].grow(-1.0)):
					overlaps += 1
		_check(outside.is_empty() and overlaps == 0, "at %dx%d every region is on screen and none overlap%s" % [size.x, size.y,
			"" if outside.is_empty() and overlaps == 0 else " (outside: %s; overlaps: %d)" % [", ".join(outside), overlaps]])
		var corner := regions.region_node(Region.BOTTOM_RIGHT).get_global_rect()
		_check(corner.end.x > screen.end.x - 40.0 and corner.end.y > screen.end.y - 40.0, "the bottom right region sits in the bottom right corner")
	window.size = Vector2i(1280, 720)


func _test_stat_bar() -> void:
	var bar := StatBar.new()
	bar.max_value = 120.0
	bar.value = 96.0
	add_child(bar)
	_check(bar.find_child("*", false, false) is Label and (bar.get_child(0) as Label).text == "96 / 120", "the readout shows value and most")
	_check(bar.current_fill_color() == bar.fill_color, "above the low share, the normal colour")
	bar.value = 20.0
	_check(bar.current_fill_color() == bar.low_color, "at or below a quarter, the low colour")
	_check_near(bar.trail(), 96.0, 0.001, "a loss leaves a trail where the bar was")
	bar.advance(bar.trail_hold * 0.5)
	_check_near(bar.trail(), 96.0, 0.001, "which waits a moment")
	for i in 60:
		bar.advance(1.0 / 60.0)
	_check_near(bar.trail(), 20.0, 0.001, "then catches up")
	bar.value = 110.0
	_check_near(bar.trail(), 110.0, 0.001, "a gain moves the trail with it")
	bar.value = 500.0
	_check_near(bar.value, 120.0, 0.001, "the value stays within the most")
	bar.queue_free()


func _test_debug_keys() -> void:
	var keys := DebugKeys.new()
	keys.register(&"selftest_debug_a", KEY_F5, "First")
	_check(InputMap.has_action(&"selftest_debug_a") and keys.is_registered(&"selftest_debug_a"), "a debug key becomes an InputMap action")
	var event := InputEventKey.new()
	event.keycode = KEY_F5
	event.pressed = true
	_check(InputMap.event_is_action(event, &"selftest_debug_a"), "on its key")
	keys.register(&"selftest_debug_b", KEY_F5, "Second (clashes, with a warning)")
	keys.register(&"selftest_debug_c", KEY_F5, "On Shift+F5: no clash", KEY_MASK_SHIFT)
	var clashes := keys.clashes()
	_check(clashes.size() == 1 and clashes[0][0] == &"selftest_debug_a" and clashes[0][1] == &"selftest_debug_b", "two actions on one key are found; a modifier keeps them apart")
	_check_equal(keys.describe().size(), 3, "every key can be listed for help")
	_check(UIManager.debug_keys is DebugKeys, "the UI manager has the game's registry")
	for action in [&"selftest_debug_a", &"selftest_debug_b", &"selftest_debug_c"]:
		InputMap.erase_action(action)


func _test_world_labels() -> void:
	var label := WorldLabels.make("Goblin", 2.2)
	_check(label.billboard == BaseMaterial3D.BILLBOARD_ENABLED and label.fixed_size and label.no_depth_test, "a world label faces the camera, keeps its size, draws over the world")
	_check(label.outline_size > 0 and is_equal_approx(label.position.y, 2.2), "outlined, above its owner")
	_check_near(label.visibility_range_end, WorldLabels.HIDE_BEYOND, 0.001, "and hides past a distance")
	label.free()
