# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 1 (docs/ui/UI_V0_PROPOSAL.md): the
# UIManager's layers, opening and closing screens by name, Back's order, pausing, blocking the game's input, the player's settings
# (scale and font, saved and loaded), skins, and the base menus fitting on screen at several window sizes and UI scales.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_framework_selftest.tscn"
extends SelfTest

const SETTINGS_PATH := "user://ui_framework_selftest_settings.cfg"


func _ready() -> void:
	print("--- UI framework self-test ---")
	# Never touch the player's own saved settings: closing the options menu saves them.
	UIManager.player_settings_path = SETTINGS_PATH
	UIManager.set_player_settings(UIPlayerSettings.new())
	UIManager.apply_preset(null)
	_test_layers()
	_test_open_and_close()
	_test_back_order()
	_test_pause_and_input()
	_test_settings()
	_test_skins()
	await _test_layout()
	_close_all()
	DirAccess.remove_absolute(SETTINGS_PATH)
	UIManager.player_settings_path = UIPlayerSettings.PATH
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _close_all() -> void:
	for screen in UIManager.open_screens():
		UIManager.close(screen)


# A screen made in code, for the cases the base screens don't cover.
func _screen(screen_name: String, layer: UILayers.Layer, input := UIScreen.InputMode.UI_ONLY, back_closes := true) -> UIScreen:
	var screen := UIScreen.new()
	screen.name = screen_name
	screen.layer = layer
	screen.input_mode = input
	screen.closes_on_back = back_closes
	return screen


func _test_layers() -> void:
	for layer: UILayers.Layer in UILayers.Layer.values():
		var canvas := UIManager.layer_node(layer)
		_check(canvas != null and canvas.layer == UILayers.VALUES[layer], "layer %s sits at %d" % [UILayers.name_of(layer), UILayers.VALUES[layer]])
	_check(UILayers.VALUES[UILayers.Layer.MODAL] > UILayers.VALUES[UILayers.Layer.MENUS] and UILayers.DIAGNOSTICS > UILayers.VALUES[UILayers.Layer.DEBUG], "layers stack in order, diagnostics above all")


func _test_open_and_close() -> void:
	var opened: Array[StringName] = []
	var on_open := func(screen: UIScreen) -> void: opened.append(screen.screen_name)
	UIManager.screen_opened.connect(on_open)
	var pause := UIManager.open(&"pause_menu", "some data")
	_check(pause is PauseMenu and UIManager.is_open(&"pause_menu"), "the base preset opens its pause menu by name")
	_check(pause.get_parent().get_parent() == UIManager.layer_node(UILayers.Layer.MENUS), "on the menus layer")
	_check_equal(pause.view_model, "some data", "with the data it was given")
	_check_equal(opened, [&"pause_menu"] as Array[StringName], "screen_opened fires")
	_check(UIManager.open(&"pause_menu") == pause and UIManager.open_screens().size() == 1, "opening it again gives the same one")
	_check(UIManager.open(&"no_such_screen") == null, "an unknown name opens nothing (with a warning)")
	_check(UIManager.close(&"pause_menu") and not UIManager.is_open(&"pause_menu"), "closing by name")
	_check(not UIManager.close(&"pause_menu"), "closing what isn't open says so")
	_check(UIManager.toggle(&"options_menu") != null and UIManager.toggle(&"options_menu") == null and not UIManager.is_open(&"options_menu"), "toggle opens, then closes")
	UIManager.screen_opened.disconnect(on_open)


func _test_back_order() -> void:
	UIManager.open(&"pause_menu")
	UIManager.open(&"options_menu")
	var window := UIManager.open_screen(_screen("Window", UILayers.Layer.WINDOWS, UIScreen.InputMode.GAME_AND_UI))
	_check_equal(UIManager.top_screen().screen_name, &"options_menu", "a menu is above a window for Back, though the window opened last")
	var pause_menu := UIManager.get_screen(&"pause_menu")
	_check(not pause_menu.visible and UIManager.get_screen(&"options_menu").visible, "only the top menu of the stack shows")
	_check(window.visible, "windows show whatever menu is open")
	UIManager.back()
	_check(not UIManager.is_open(&"options_menu") and UIManager.is_open(&"pause_menu"), "Back closes the newest menu first")
	_check(pause_menu.visible, "and the menu below shows again")
	UIManager.back()
	_check(not UIManager.is_open(&"pause_menu") and UIManager.is_open(&"Window"), "then the next menu")
	var dialog := UIManager.open_screen(_screen("Dialog", UILayers.Layer.MODAL, UIScreen.InputMode.UI_ONLY, false))
	_check(UIManager.back() and UIManager.is_open(&"Dialog") and UIManager.is_open(&"Window"), "a dialog Back can't close holds Back: nothing below closes")
	UIManager.close(dialog)
	UIManager.back()
	_check(not UIManager.is_open(&"Window"), "then a window")
	_check(UIManager.back() and UIManager.is_open(&"pause_menu"), "with nothing open, Back opens the pause menu")
	UIManager.close(&"pause_menu")
	var no_pause := UIPreset.new()
	no_pause.pause_screen = &""
	UIManager.apply_preset(no_pause)
	_check(not UIManager.back() and UIManager.open_screens().is_empty(), "with no pause screen in the preset, Back does nothing")
	UIManager.apply_preset(null)
	_check(window.is_queued_for_deletion() or not is_instance_valid(window), "closed screens are freed")


func _test_pause_and_input() -> void:
	_check(not get_tree().paused and not UIManager.blocks_game_input(), "nothing open: the game runs and takes input")
	var hud := UIManager.open_screen(_screen("Hud", UILayers.Layer.HUD, UIScreen.InputMode.GAME_AND_UI))
	_check(not UIManager.blocks_game_input(), "a HUD doesn't block the game's input")
	UIManager.open(&"pause_menu")
	_check(get_tree().paused and UIManager.blocks_game_input(), "the pause menu pauses the game and takes its input")
	UIManager.open(&"options_menu")
	UIManager.close(&"pause_menu")
	_check(not get_tree().paused and UIManager.blocks_game_input(), "options alone don't pause, but still take input")
	UIManager.close(&"options_menu")
	UIManager.close(hud)
	_check(not get_tree().paused and not UIManager.blocks_game_input(), "all closed: back to normal")
	get_tree().paused = true
	UIManager.open(&"pause_menu")
	UIManager.close(&"pause_menu")
	_check(get_tree().paused, "a pause the UI didn't make, it doesn't undo")
	get_tree().paused = false


func _test_settings() -> void:
	var settings := UIManager.player_settings
	settings.ui_scale = 1.5
	_check_near(get_tree().root.content_scale_factor, 1.5, 0.001, "the UI scale applies at once")
	settings.ui_scale = 9.0
	_check_near(settings.ui_scale, UIPlayerSettings.SCALE_MAX, 0.001, "and is kept within its limits")
	settings.font = UIPlayerSettings.UIFont.READABLE
	_check(UIManager.theme.default_font != null and UIManager.theme.default_font.resource_path == UISkin.READABLE_FONT_PATH, "the readable font replaces the text font")
	var mono: Font = UIManager.theme.get_font(&"font", UISkin.MONO)
	_check(mono != null and mono.resource_path == UISkin.MONO_FONT_PATH, "numbers keep the monospaced font")
	var open := UIManager.open(&"pause_menu")
	_check(open.get_theme_default_font() == UIManager.theme.default_font, "open screens take the new font")
	UIManager.close(open)
	_check_equal(settings.save_settings(SETTINGS_PATH), OK, "settings save")
	var loaded := UIPlayerSettings.load_settings(SETTINGS_PATH)
	_check(is_equal_approx(loaded.ui_scale, UIPlayerSettings.SCALE_MAX) and loaded.font == UIPlayerSettings.UIFont.READABLE, "and load back the same")
	_check_near(UIPlayerSettings.load_settings("user://no_such_settings.cfg").ui_scale, 1.0, 0.001, "no saved settings: the defaults")
	DirAccess.remove_absolute(SETTINGS_PATH)
	UIManager.set_player_settings(UIPlayerSettings.new())
	_check_near(get_tree().root.content_scale_factor, 1.0, 0.001, "new settings apply")


func _test_skins() -> void:
	var big := UISkin.new()
	big.body_size = 30
	big.heading_size = 40
	var preset := UIPreset.new()
	preset.skin = big
	UIManager.apply_preset(preset)
	_check_equal(UIManager.theme.default_font_size, 30, "a preset's skin sets the text size")
	_check_equal(UIManager.theme.get_font_size(&"font_size", UISkin.HEADING), 40, "and the heading size")
	var art := Theme.new()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color.RED
	art.set_stylebox(&"panel", &"PanelContainer", frame)
	big.theme_overrides = art
	UIManager.restyle()
	_check(UIManager.theme.get_stylebox(&"panel", &"PanelContainer") == frame, "a skin's hand-made theme wins over its dials")
	_check_equal(UIManager.theme.default_font_size, 30, "while the dials still fill the rest")
	var own := PackedScene.new()
	var replacement := UIScreen.new()
	replacement.name = "MyPause"
	own.pack(replacement)
	replacement.free()
	preset.screens[&"pause_menu"] = own
	var opened := UIManager.open(&"pause_menu")
	_check(opened != null and not opened is PauseMenu, "a preset can replace a base screen with its own")
	UIManager.close(opened)
	UIManager.apply_preset(null)


# Every visible control of every open screen inside the screen, at several window sizes and UI scales.
func _test_layout() -> void:
	var window := get_tree().root
	var sizes := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160), Vector2i(800, 720), Vector2i(1280, 600)]
	for size in sizes:
		for scale in [0.75, 1.0, 2.0]:
			window.size = size
			UIManager.player_settings.ui_scale = scale
			for screen_name in [&"pause_menu", &"options_menu"]:
				var screen := UIManager.open(screen_name)
				await get_tree().process_frame
				await get_tree().process_frame
				var visible := screen.get_viewport().get_visible_rect().grow(1.0)
				var outside := PackedStringArray()
				for control in _controls(screen):
					if not visible.encloses(control.get_global_rect()):
						outside.append(control.name)
				_check(outside.is_empty(), "%s fits a %dx%d window at UI scale %s%s" % [screen_name, size.x, size.y, scale,
					"" if outside.is_empty() else " (outside: %s)" % ", ".join(outside)])
				UIManager.close(screen)
	UIManager.player_settings.ui_scale = 1.0
	window.size = Vector2i(1280, 720)


func _controls(node: Node) -> Array[Control]:
	var found: Array[Control] = []
	for child in node.get_children():
		if child is Control and child.is_visible_in_tree():
			found.append(child)
			found.append_array(_controls(child))
	return found
