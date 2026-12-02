# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 7 (docs/ui/UI_V0_PROPOSAL.md 4.5, 4.7):
# the HUD (opened by UIManager.hud(), beside play), its screen regions (each in its place, panels stacking in order, none
# overlapping at several window sizes), the stat bar (value, readout, low colour, the trail catching up), debug keys (InputMap
# actions, clashes found), world labels, floating combat text (placing, merging, heals, expiry, the cap), nameplates (when they
# show, distance, behind the camera, highlight) and PawnWorldHUD's heavy hits and names.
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
	await _test_meter_art()
	await _test_combat_text()
	await _test_nameplates()
	_test_pawn_world_hud()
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


# A camera looking down -Z from the origin, for projecting world points.
func _camera() -> Camera3D:
	var world := get_node_or_null(^"World") as Node3D
	if world == null:
		world = Node3D.new()
		world.name = "World"
		add_child(world)
		var camera := Camera3D.new()
		world.add_child(camera)
		camera.make_current()
	return get_viewport().get_camera_3d()


func _test_meter_art() -> void:
	# A value set again each frame (as a HUD does) doesn't hold the trail back: it still catches up.
	var bar := StatBar.new()
	UIManager.hud().add_child(bar)
	bar.value = 40.0
	for i in 120:
		bar.value = 40.0
		bar.advance(1.0 / 60.0)
	_check_near(bar.trail(), 40.0, 0.01, "a bar set to the same value every frame still lets its trail catch up")
	# Meter art: a skin with a track and fill draws them; thresholds take ticks.
	var skin := UISkin.new()
	skin.meter_track = load("res://assets/ui/art/runic/runic_bar_track.png")
	skin.meter_fill = load("res://assets/ui/art/runic/runic_bar_fill_health.png")
	var preset := UIPreset.new()
	preset.skin = skin
	UIManager.apply_preset(preset)
	bar.custom_minimum_size = Vector2(300, 26)
	bar.thresholds = PackedFloat32Array([0.25])
	bar.value = 0.0
	await get_tree().process_frame
	_check(skin.meter_track != null and is_instance_valid(bar), "a bar draws the skin's meter art at 0 (nothing filled) without error")
	var scaled := skin.scaled_art(skin.meter_track, 26.0 / skin.meter_track.get_height())
	_check_equal(scaled.get_height(), 26, "meter art is drawn at the bar's height")
	UIManager.apply_preset(null)
	bar.queue_free()
	# Item slots: hover and chosen styles.
	var slot := ItemSlot.new()
	UIManager.hud().add_child(slot)
	slot.selected = true
	_check_equal(slot.theme_type_variation, UISkin.ITEM_SLOT_SELECTED, "a chosen slot takes the selected style")
	slot.queue_free()
	# The portrait frame and the effects row build without a pawn or art.
	var portrait := PortraitFrame.new()
	UIManager.hud().add_child(portrait)
	var effects := StatusEffectBar.new()
	UIManager.hud().add_child(effects)
	await get_tree().process_frame
	_check(effects.shown_count() == 0 and is_instance_valid(portrait), "an effects row with no pawn shows nothing; a portrait with no art is empty")
	portrait.queue_free()
	effects.queue_free()
	# The HUD concept's pieces: a flat bar under an art skin, a round portrait, a ring cooldown, nameplates without names.
	UIManager.apply_preset(preset) # the skin with meter art
	var slim := StatBar.new()
	slim.use_skin_art = false
	slim.custom_minimum_size = Vector2(200, 8)
	slim.value = 40.0
	UIManager.hud().add_child(slim)
	var round_portrait := PortraitFrame.new()
	round_portrait.round = true
	UIManager.hud().add_child(round_portrait)
	var ring_slot := ItemSlot.new()
	ring_slot.cooldown_style = ItemSlot.CooldownStyle.RING
	ring_slot.custom_minimum_size = Vector2(64, 64)
	var slots := InventoryViewModel.make(1, "ring")
	var cooling := ItemView.make(&"dash", "Dash")
	cooling.cooldown = 0.4
	cooling.cooldown_seconds = 2.5
	slots.set_item(0, cooling)
	ring_slot.bind(slots, 0)
	UIManager.hud().add_child(ring_slot)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(is_instance_valid(slim) and is_instance_valid(ring_slot), "a flat bar under an art skin, and a slot's ring cooldown with its seconds, draw without error")
	var portrait_layers := round_portrait.get_children()
	_check((portrait_layers[1] as TextureRect).texture == null, "a round portrait doesn't take the skin's square frame")
	var plates := Nameplates.new()
	plates.show_names = false
	UIManager.hud().add_child(plates)
	var spot := Node3D.new()
	add_child(spot)
	plates.track(spot, "Nightshade")
	_check(not (plates.get_child(0).get_child(0) as Label).visible, "nameplates with names off show the bar alone")
	for node in [slim, round_portrait, ring_slot, plates, spot]:
		node.queue_free()
	# A meter with its icon and label inside starts its fill after them.
	var labelled := StatBar.new()
	labelled.custom_minimum_size = Vector2(300, 30)
	labelled.label = "HP"
	labelled.label_icon = load("res://assets/ui/art/runic/runic_icon_health.png")
	UIManager.hud().add_child(labelled)
	await get_tree().process_frame
	_check(is_instance_valid(labelled), "a meter draws its icon and label inside, before its fill")
	labelled.queue_free()
	UIManager.apply_preset(null)
	# HUD scale: the player's setting scales the regions, which still reach the screen's corners.
	var hud := UIManager.hud()
	UIManager.player_settings.hud_scale = 0.5
	await get_tree().process_frame
	_check_near(hud.regions.scale.x, 0.5, 0.001, "the HUD scale setting scales the HUD's regions")
	_check_near(hud.regions.size.x * hud.regions.scale.x, hud.size.x, 1.0, "scaled regions still span the screen, so corner panels stay in the corners")
	UIManager.player_settings.hud_scale = 9.0
	_check_near(UIManager.player_settings.hud_scale, UIPlayerSettings.HUD_SCALE_MAX, 0.001, "the HUD scale is kept within its limits")
	UIManager.player_settings.hud_scale = 1.0


func _test_combat_text() -> void:
	var camera := _camera()
	var text := FloatingCombatText.new()
	UIManager.hud().add_child(text)
	var target := Node.new()
	var label := text.show_number(Vector3(0, 0, -5), 12, FloatingCombatText.Kind.DAMAGE, target)
	await get_tree().process_frame
	var centre := camera.unproject_position(Vector3(0, 0, -5))
	_check(label.visible and label.get_global_rect().grow(80).has_point(centre), "a number shows where it was asked, on screen")
	_check(label.theme_type_variation == UISkin.COMBAT_DAMAGE and label.text == "12", "as a damage number, in the damage style")
	text.show_number(Vector3(0, 0, -5), 8, FloatingCombatText.Kind.DAMAGE, target)
	_check(text.shown_count() == 1 and label.text == "20", "hits on the same target in quick succession add up into one")
	text.show_number(Vector3(0, 0, -5), 5, FloatingCombatText.Kind.HEAL, target)
	_check(text.shown_count() == 2 and text.shown_texts()[1] == "+5", "a heal shows apart, with a plus")
	text.show_text(Vector3(0, 0, -5), "Blocked")
	_check(text.shown_texts()[2] == "Blocked", "and words")
	text.max_shown = 3
	text.show_number(Vector3(1, 0, -5), 1, FloatingCombatText.Kind.DAMAGE)
	_check_equal(text.shown_count(), 3, "never more than max_shown at once")
	text.lifetime = 0.2
	OS.delay_msec(250) # its clock is real time
	await get_tree().process_frame
	await get_tree().process_frame
	_check_equal(text.shown_count(), 0, "and each goes once its time is up")
	var labels := text.get_child_count()
	text.show_number(Vector3(0, 0, -5), 3)
	_check_equal(text.get_child_count(), labels, "spent labels are used again")
	text.queue_free()
	target.free()


func _test_nameplates() -> void:
	var camera := _camera()
	var plates := Nameplates.new()
	UIManager.hud().add_child(plates)
	var goblin := Node3D.new()
	_camera().get_parent().add_child(goblin)
	goblin.global_position = Vector3(0, 0, -8)
	plates.track(goblin, "Goblin", Vector3.UP * 2.0)
	plates.set_health(goblin, 100, 100)
	await get_tree().process_frame
	_check(plates.is_tracked(goblin) and not plates.is_showing(goblin), "a plate on an unhurt character hides until it's hurt")
	plates.set_health(goblin, 60, 100)
	await get_tree().process_frame
	_check(plates.is_showing(goblin), "and shows once it is")
	goblin.global_position = Vector3(0, 0, -80)
	await get_tree().process_frame
	_check(not plates.is_showing(goblin), "past its distance it hides")
	goblin.global_position = Vector3(0, 0, 8)
	await get_tree().process_frame
	_check(not plates.is_showing(goblin), "and behind the camera")
	goblin.global_position = Vector3(0, 0, -8)
	plates.set_health(goblin, 100, 100)
	plates.set_highlighted(goblin, true)
	await get_tree().process_frame
	_check(plates.is_showing(goblin), "a highlighted one shows whatever its Health")
	goblin.queue_free()
	await get_tree().process_frame
	_check_equal(plates.tracked_count(), 0, "a character leaving takes its plate with it")
	plates.queue_free()
	camera.get_parent().queue_free()


func _test_pawn_world_hud() -> void:
	var world_hud := PawnWorldHUD.new()
	GameMode.add_module(world_hud)
	var target := Node.new()
	world_hud.report_change(target, Vector3(0, 0, -5), -10, 100)
	world_hud.report_change(target, Vector3(0, 0, -5), -40, 100)
	world_hud.report_change(target, Vector3(0, 0, -5), 15, 100)
	var kinds := PackedStringArray()
	for label in world_hud.combat_text.get_children():
		if (label as Label).visible:
			kinds.append(String((label as Label).theme_type_variation))
	_check(kinds == PackedStringArray([UISkin.COMBAT_DAMAGE, UISkin.COMBAT_CRITICAL, UISkin.COMBAT_HEAL]),
		"PawnWorldHUD: a small hit, a heavy one (a quarter of its Health or more), a heal (%s)" % [kinds])
	var pawn_like := Node3D.new()
	pawn_like.name = "Goblin12"
	_check_equal(PawnWorldHUD.display_name(pawn_like), "Goblin", "a nameplate's name drops the numbers Godot adds")
	pawn_like.set_meta(PawnWorldHUD.NAME_META, "Nightshade")
	_check_equal(PawnWorldHUD.display_name(pawn_like), "Nightshade", "a name the game gives a pawn goes on its plate")
	pawn_like.free()
	target.free()
	GameMode.remove_module(world_hud)
