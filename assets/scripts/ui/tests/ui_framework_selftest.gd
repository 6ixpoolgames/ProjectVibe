# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework steps 1 and 2 (docs/ui/UI_V0_PROPOSAL.md):
# the UIManager's layers, opening and closing screens by name, Back's order, pausing, blocking the game's input, the player's settings
# (scale, font, panel opacity and fading text too, saved and loaded), context fades, skins, the options menu's pages and their
# tooltips, windows (their frame, placement, staying on screen, front, remembered placement), the dialogue screen, and the base menus
# fitting on screen at several window sizes and UI scales.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_framework_selftest.tscn"
extends SelfTest

const SETTINGS_PATH := "user://ui_framework_selftest_settings.cfg"
const LAYOUT_PATH := "user://ui_framework_selftest_layout.cfg"
const AUDIO_PATH := "user://ui_framework_selftest_audio.cfg"
const DIALOGUE_PATH := "user://ui_framework_selftest_dialogue.cfg"


func _ready() -> void:
	print("--- UI framework self-test ---")
	# Never touch the player's own saved settings: closing the options menu saves them.
	UIManager.player_settings_path = SETTINGS_PATH
	UIManager.window_layout_path = LAYOUT_PATH
	UIManager.forget_window_placements()
	AudioPlayerSettings.path = AUDIO_PATH
	DialoguePlayerSettings.path = DIALOGUE_PATH
	UIManager.set_player_settings(UIPlayerSettings.new())
	UIManager.apply_preset(null)
	_test_layers()
	_test_open_and_close()
	_test_back_order()
	_test_pause_and_input()
	_test_settings()
	_test_skins()
	_test_opacity_and_fades()
	_test_options_pages()
	await _test_windows()
	await _test_dialogue_screen()
	await _test_layout()
	await _test_text_fit()
	_test_cursor()
	await _test_review_fixes()
	await _test_menus()
	_close_all()
	for path in [SETTINGS_PATH, LAYOUT_PATH, AUDIO_PATH, DIALOGUE_PATH]:
		DirAccess.remove_absolute(path)
	UIManager.player_settings_path = UIPlayerSettings.PATH
	UIManager.window_layout_path = "user://ui_layout.cfg"
	UIManager.forget_window_placements()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


# Auto-size text: a row too narrow for its buttons' text gives them all one smaller size, the largest where all fit; with room
# they keep their usual size; a named group shares one size across rows.
func _test_text_fit() -> void:
	var screen := _screen("TextFit", UILayers.Layer.MENUS)
	var row := HBoxContainer.new()
	row.size = Vector2(240, 40)
	screen.add_child(row)
	var texts := ["Ok", "Inventory", "Character sheet"]
	var buttons: Array[Button] = []
	for text in texts:
		var button := Button.new()
		button.text = text
		button.clip_text = true # the room it's given, not its text, sets its width
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
		buttons.append(button)
	UIManager.open_screen(screen)
	for i in 4:
		await get_tree().process_frame
	var usual := UIManager.theme.get_font_size(&"font_size", &"Button") if UIManager.theme.has_font_size(&"font_size", &"Button") else UIManager.theme.default_font_size
	var sizes := buttons.map(func(button: Button) -> int: return UITextFit.size_of(button))
	_check(sizes[0] == sizes[1] and sizes[1] == sizes[2], "buttons in a row share one text size (%s)" % [sizes])
	_check(sizes[0] < usual, "smaller than usual when the row is too narrow (%d, usual %d)" % [sizes[0], usual])
	var all_fit := buttons.all(func(button: Button) -> bool: return UITextFit.text_width(button, sizes[0]) <= UITextFit.room_for_text(button) + 0.5)
	_check(all_fit or sizes[0] == roundi(usual * UIManager.text_fit.min_share), "the largest size where all fit, or the smallest allowed")
	_check(buttons.all(func(button: Button) -> bool: return button.alignment == HORIZONTAL_ALIGNMENT_CENTER), "button text is centred")
	row.size = Vector2(900, 40)
	for i in 4:
		await get_tree().process_frame
	_check(UITextFit.size_of(buttons[2]) == usual and not buttons[2].has_theme_font_size_override(&"font_size"), "with room, the usual size again")
	# A named group: one button in another row joins the narrow ones.
	row.size = Vector2(240, 40)
	var other := Button.new()
	other.text = "Go"
	screen.add_child(other)
	for button in [buttons[2], other]:
		UITextFit.set_group(button, &"test_group")
	UIManager.text_fit.fit(UITextFit.group_of(other))
	_check(UITextFit.size_of(other) == UITextFit.size_of(buttons[2]), "a named group shares one size across rows")
	# Fixed size: the button keeps its width whatever its text; the text fits inside, never below the smallest size.
	var fixed := Button.new()
	fixed.text = "Inventory"
	screen.add_child(fixed)
	UITextFit.set_fixed_size(fixed, Vector2(90, 0))
	for i in 4:
		await get_tree().process_frame
	_check(is_equal_approx(fixed.size.x, 90.0), "a fixed-size button keeps its width (%d)" % fixed.size.x)
	_check(UITextFit.text_width(fixed, UITextFit.size_of(fixed)) <= UITextFit.room_for_text(fixed) + 0.5, "its text fits inside it")
	fixed.text = "A far too long label for any button"
	for i in 4:
		await get_tree().process_frame
	_check(is_equal_approx(fixed.size.x, 90.0) and UITextFit.size_of(fixed) >= UIManager.text_fit.min_size,
		"text too long stays readable (%d px), cut short, the button its size" % UITextFit.size_of(fixed))
	UITextFit.set_fixed_size(fixed, Vector2.ZERO)
	_check(not UITextFit.is_fixed_size(fixed) and not fixed.clip_text, "and back to growing with its text")
	# Optical centring: button text moves so its capitals are centred, keeping the margins' total.
	var skin := UISkin.new()
	var shift := UISkin.optical_shift(ThemeDB.fallback_font, skin.body_size)
	var themed := skin.build_theme()
	var box := themed.get_stylebox(&"normal", &"Button")
	_check_near(box.content_margin_top - box.content_margin_bottom, shift * 2.0, 0.01, "button text is centred on its capitals (shift %.1f)" % shift)
	skin.button_text_nudge = 2.0
	var nudged := skin.build_theme().get_stylebox(&"normal", &"Button")
	_check_near(nudged.content_margin_top - box.content_margin_top, 2.0, 0.01, "and nudged by the skin's setting")
	# Dropdowns: room on the left to match their arrow, so centred text is centred on the whole button.
	var drop := themed.get_stylebox(&"normal", &"OptionButton")
	_check(drop.content_margin_left > box.content_margin_left + 8.0, "a dropdown's text is balanced against its arrow")
	# The skin's fixed-size flag: plain buttons get its width; dropdowns and buttons with a role don't.
	var flagged := UISkin.new()
	flagged.fixed_size_buttons = true
	flagged.fixed_button_width = 150
	var preset := UIPreset.new()
	preset.skin = flagged
	UIManager.apply_preset(preset)
	var plain := Button.new()
	plain.text = "Plain"
	var dropdown := OptionButton.new()
	dropdown.add_item("A dropdown")
	screen.add_child(plain)
	screen.add_child(dropdown)
	for i in 3:
		await get_tree().process_frame
	_check(UITextFit.is_fixed_size(plain) and is_equal_approx(plain.size.x, 150.0), "the skin's flag fixes plain buttons' width")
	_check(not UITextFit.is_fixed_size(dropdown), "but not dropdowns")
	UIManager.apply_preset(null)
	_check(not UITextFit.is_fixed_size(plain), "and off again with the flag")
	# UIButton: the same as flags in the inspector.
	var placed := UIButton.new()
	placed.text = "Placed"
	placed.fixed_size = true
	placed.fixed_width = 130
	_check(UITextFit.is_fixed_size(placed) and placed.custom_minimum_size.x == 130.0, "a UIButton's fixed size flag")
	placed.free()
	# Manual scaling: the window's stretch off, the player's scale alone.
	var settings := UIManager.player_settings
	settings.scale_with_window = false
	_check(get_tree().root.content_scale_mode == Window.CONTENT_SCALE_MODE_DISABLED, "manual scaling turns the window stretch off")
	settings.scale_with_window = true
	_check(get_tree().root.content_scale_mode != Window.CONTENT_SCALE_MODE_DISABLED, "and back to scaling with the window")
	UIManager.close(screen)


# The cursor: menus want it, the HUD and dialogue beside play don't. (Headless Godot can't capture the mouse, so this checks which
# screens want it; the mode itself is seen in a window.)
func _test_cursor() -> void:
	_close_all()
	_check(not UIManager.wants_cursor(), "with nothing open the game keeps its mouse")
	UIManager.hud()
	_check(not UIManager.wants_cursor(), "nor with the HUD, beside play")
	var menu := UIManager.open(&"pause_menu")
	_check(UIManager.wants_cursor(), "a menu shows the cursor")
	UIManager.close(menu)
	_check(not UIManager.wants_cursor(), "and gives it back when it closes")
	var talk := UIManager.open(&"dialogue") as DialogueScreen
	_check(talk != null and UIManager.wants_cursor(), "dialogue that stops play shows it")
	talk.blocks_game = false
	_check(not UIManager.wants_cursor(), "dialogue beside play doesn't")
	UIManager.close(talk)
	_close_all()


# The code review of 2026-12-02: screens gone without close(), reopening a lower menu, clicks under a modal, UI sounds taking
# turns, settings files that aren't trusted, and a cancelled confirm dialog's answer.
func _test_review_fixes() -> void:
	_close_all()
	# A screen freed directly is forgotten: no pause, no blocked input, no freed screen read.
	var stray := _screen("Stray", UILayers.Layer.MENUS)
	stray.pauses_game = true
	UIManager.open_screen(stray)
	_check(get_tree().paused and UIManager.blocks_game_input(), "a pausing menu pauses and takes the input")
	stray.get_parent().remove_child(stray)
	stray.free()
	_check(not get_tree().paused and not UIManager.blocks_game_input() and UIManager.open_screens().is_empty(),
		"freed without close(), it's forgotten: the game plays on")
	# close_all (what a scene change does).
	UIManager.open(&"pause_menu")
	UIManager.hud()
	UIManager.close_all()
	_check(UIManager.open_screens().is_empty() and not get_tree().paused, "close_all closes everything (a scene change)")
	# Reopening a menu lower in the stack goes back to it.
	UIManager.open(&"pause_menu")
	UIManager.open(&"options_menu")
	UIManager.open(&"pause_menu")
	_check(UIManager.is_open(&"pause_menu") and not UIManager.is_open(&"options_menu") and UIManager.top_screen().screen_name == &"pause_menu",
		"reopening the pause menu from options goes back to it, closing options")
	_close_all()
	# A click on a window under a dialog doesn't move it.
	var window_a := _screen("WindowA", UILayers.Layer.WINDOWS, UIScreen.InputMode.GAME_AND_UI)
	var window_b := _screen("WindowB", UILayers.Layer.WINDOWS, UIScreen.InputMode.GAME_AND_UI)
	UIManager.open_screen(window_a)
	UIManager.open_screen(window_b)
	var dialog := UIManager.confirm("Sure?", "Really.")
	UIManager.bring_to_front(window_a)
	var order := UIManager.open_screens()
	_check(order.find(window_a) < order.find(window_b), "a window under a dialog isn't brought to the front")
	# A cancelled dialog answers at once, so an await on it ends.
	var answers: Array[int] = []
	dialog.chosen.connect(func(index: int) -> void: answers.append(index))
	UIManager.back()
	_check(answers == [1], "Back on a confirm dialog answers its cancel choice at once (%s)" % [answers])
	_close_all()
	# UI sounds take turns on several players.
	var skin := UISkin.new()
	skin.click_sound = AudioStreamWAV.new()
	skin.hover_sound = AudioStreamWAV.new()
	var preset := UIPreset.new()
	preset.skin = skin
	UIManager.apply_preset(preset)
	UIManager.play_sound(&"click")
	var first := UIManager.get_node_or_null(^"Sounds") as AudioStreamPlayer
	UIManager.play_sound(&"hover")
	_check(first != null and first.stream == skin.click_sound, "a UI sound isn't cut off by the next (another player takes it)")
	for player in UIManager.find_children("Sounds*", "AudioStreamPlayer", false, false):
		(player as AudioStreamPlayer).stop()
	OS.delay_msec(100) # under --fixed-fps the audio thread needs real time to drop the stopped playbacks, or they're reported leaked
	UIManager.apply_preset(null)
	# Settings files aren't trusted.
	var path := "user://ui_settings_review_test.cfg"
	var file := ConfigFile.new()
	file.set_value("ui", "scale", NAN)
	file.set_value("ui", "panel_opacity", "solid")
	file.set_value("ui", "fade_text_too", 3)
	file.set_value("ui", "font", 7)
	file.set_value("ui", "backdrop_opacity", INF)
	file.save(path)
	var loaded := UIPlayerSettings.load_settings(path)
	_check(loaded.ui_scale == 1.0 and loaded.panel_opacity == 1.0 and not loaded.fade_text_too and loaded.font == UIPlayerSettings.UIFont.SKIN
		and loaded.backdrop_opacity == 1.0, "a damaged UI settings file gives the defaults, not a broken UI or a script error")
	DirAccess.remove_absolute(path)
	var settings := UIPlayerSettings.new()
	settings.ui_scale = NAN
	_check_equal(settings.ui_scale, 1.0, "a scale of NaN is refused, never saved back")
	var talk := DialoguePlayerSettings.new()
	talk.text_speed = 0.0
	_check_equal(talk.text_speed, DialoguePlayerSettings.TEXT_SPEED_MIN, "a text speed of 0 is the slowest, not instant")
	var file_values := ConfigFile.new()
	file_values.set_value("windows", "w", "nonsense")
	_check(SettingsFileReader.rect(file_values, "windows", "w", Rect2()) == Rect2(), "a window placement that isn't a rectangle is ignored")
	await get_tree().process_frame


# Menus as data: the pause menu built from the preset's entries, entries running their actions, key prompts from the input map, the
# objectives every ObjectivePanel shows, and the HUD hidden while the pause menu is open.
func _test_menus() -> void:
	_close_all()
	var pause := UIManager.open(&"pause_menu") as PauseMenu
	await get_tree().process_frame
	var texts := pause.menu.buttons().map(func(button: Button) -> String: return button.text)
	_check_equal(texts, ["Resume", "Settings", "Quit"], "the base pause menu lists the base entries")
	_check(UIManager.get_screen(&"pause_menu").first_focus == pause.menu.buttons()[0], "and focuses the first")
	UIManager.close(pause)
	var preset := UIPreset.new()
	var entries := UIPreset.base_pause_entries()
	entries.insert(1, MenuEntry.make("Equipment", MenuEntry.Action.OPEN_SCREEN, &"options_menu"))
	entries.insert(2, MenuEntry.make("Quit to Title", MenuEntry.Action.SEND, &"quit_to_title"))
	preset.pause_entries = entries
	UIManager.apply_preset(preset)
	var hud := UIManager.hud()
	pause = UIManager.open(&"pause_menu") as PauseMenu
	_check_equal(pause.menu.buttons().size(), 5, "a preset's own entries replace the base ones")
	_check(not hud.is_visible_in_tree(), "the HUD hides while the pause menu is open")
	var sent: Array[StringName] = []
	var on_action := func(action: StringName) -> void: sent.append(action)
	UIManager.menu_action.connect(on_action)
	pause.menu.buttons()[2].pressed.emit()
	await get_tree().process_frame
	_check_equal(sent, [&"quit_to_title"] as Array[StringName], "a Send entry hands its name to the game")
	UIManager.menu_action.disconnect(on_action)
	pause.menu.buttons()[1].pressed.emit()
	await get_tree().process_frame
	_check(UIManager.is_open(&"options_menu"), "an Open entry opens its screen")
	UIManager.close(&"options_menu")
	pause.menu.buttons()[0].grab_focus()
	await get_tree().process_frame
	_check_equal(pause.menu.buttons()[0].theme_type_variation, UISkin.MENU_ITEM_SELECTED, "the focused entry sits on the selection plate")
	pause.menu.buttons()[0].pressed.emit()
	await get_tree().process_frame
	_check(not UIManager.is_open(&"pause_menu") and hud.is_visible_in_tree(), "Resume closes it, and the HUD comes back")
	UIManager.apply_preset(null)
	# Key prompts read the input map.
	_check_equal(KeyPromptBar.key_text(&"ui_cancel"), "Esc", "a key prompt names the key bound to its action")
	_check_equal(KeyPromptBar.key_text(&"no_such_action"), "", "and nothing for an action that isn't there")
	# Objectives: every panel follows UIManager.objectives.
	var panel := ObjectivePanel.new()
	UIManager.hud().regions.add(panel, ScreenRegions.Region.TOP_RIGHT)
	_check(not panel.visible, "an objective panel hides while there are no objectives")
	var tracker := ObjectiveViewModel.new()
	tracker.title = "Marsh Sanctum"
	tracker.set_objectives(PackedStringArray(["Clear the boardwalk"]))
	UIManager.objectives = tracker
	_check(panel.visible, "and shows the game's objectives once it sets them")
	tracker.set_done(0, true)
	_check(tracker.done[0], "an objective can be marked done")
	UIManager.objectives = null
	_check(not panel.visible, "and hides again when they're cleared")
	panel.queue_free()
	_close_all()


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
	settings.hud_scale = 0.8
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
	_check_near(loaded.hud_scale, 0.8, 0.001, "the HUD scale saves and loads back")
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


func _test_opacity_and_fades() -> void:
	var settings := UIManager.player_settings
	var solid := (UIManager.theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxFlat).bg_color.a
	settings.panel_opacity = 0.5
	var panel := UIManager.theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxFlat
	_check_near(panel.bg_color.a, solid * 0.5, 0.001, "panel opacity 50%: panels are half as solid")
	var button := UIManager.theme.get_stylebox(&"normal", &"Button") as StyleBoxFlat
	_check_near(button.bg_color.a, 1.0, 0.001, "buttons stay solid")
	_check_near(UIManager.layer_node(UILayers.Layer.HUD).get_child(0).modulate.a, 1.0, 0.001, "text stays solid")
	settings.fade_text_too = true
	_check_near(UIManager.layer_node(UILayers.Layer.HUD).get_child(0).modulate.a, 0.5, 0.001, "fading text too: the HUD fades whole")
	_check_near(UIManager.layer_node(UILayers.Layer.WINDOWS).get_child(0).modulate.a, 0.5, 0.001, "and windows")
	_check_near(UIManager.layer_node(UILayers.Layer.MENUS).get_child(0).modulate.a, 1.0, 0.001, "menus stay solid")
	_check_near((UIManager.theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxFlat).bg_color.a, solid, 0.001, "and panels within aren't faded twice")
	UIManager.fade_layer(UILayers.Layer.HUD, 0.4, 0.0)
	_check_near(UIManager.layer_fade(UILayers.Layer.HUD), 0.4, 0.001, "a context fade is kept")
	_check_near(UIManager.layer_node(UILayers.Layer.HUD).get_child(0).modulate.a, 0.2, 0.001, "and multiplies with the player's opacity")
	UIManager.fade_layer(UILayers.Layer.HUD, 1.0, 0.0)
	settings.fade_text_too = false
	settings.panel_opacity = 1.0
	_check_near(UIManager.layer_node(UILayers.Layer.HUD).get_child(0).modulate.a, 1.0, 0.001, "all back to solid")
	settings.panel_opacity = 0.0
	_check_near(settings.panel_opacity, UIPlayerSettings.OPACITY_MIN, 0.001, "opacity never goes below its floor")
	settings.panel_opacity = 1.0
	var dark := (UIManager.theme.get_stylebox(&"panel", UISkin.DIM) as StyleBoxFlat).bg_color.a
	settings.backdrop_opacity = 0.5
	_check_near((UIManager.theme.get_stylebox(&"panel", UISkin.DIM) as StyleBoxFlat).bg_color.a, dark * 0.5, 0.001, "the menu backdrop 50%: half as dark")
	settings.backdrop_opacity = 1.0


func _test_options_pages() -> void:
	var menu := UIManager.open(&"options_menu") as OptionsMenu
	var titles := PackedStringArray()
	for page in menu.pages:
		titles.append(page.title)
	_check_equal(titles, PackedStringArray(["Interface", "Audio", "Dialogue"]), "the options menu has the base pages, in order")
	var untipped := PackedStringArray()
	for page in menu.pages:
		for control in _controls(page):
			var settable: bool = control is Range or control is BaseButton or (control is Label and control.theme_type_variation != UISkin.MONO)
			if settable and control.tooltip_text.is_empty():
				untipped.append("%s/%s" % [page.title, control.name])
	_check(untipped.is_empty(), "every setting and its label has a tooltip%s" % ("" if untipped.is_empty() else " (missing: %s)" % ", ".join(untipped)))
	var voices := menu.page("Audio").find_child("Voices", true, false) as HSlider
	voices.value = 0.5
	_check_near(AudioBuses.volume_linear(AudioBuses.VOICE), 0.5, 0.01, "the Audio page sets a bus's volume at once")
	var speed := menu.page("Dialogue").find_child("TextSpeed", true, false) as HSlider
	speed.value = 2.0
	_check_near(DialoguePlayerSettings.shared().text_speed, 2.0, 0.001, "the Dialogue page sets the text speed")
	_check(menu.page("Interface").find_child("PanelOpacity", true, false) is HSlider, "the Interface page has the panel opacity")
	UIManager.close(menu)
	_check(FileAccess.file_exists(AUDIO_PATH) and FileAccess.file_exists(DIALOGUE_PATH), "closing the menu saves every page (to the test's files)")
	_check_near(AudioPlayerSettings.load_settings().volume(AudioBuses.VOICE), 0.5, 0.01, "and they load back")
	AudioPlayerSettings.shared().set_volume(AudioBuses.VOICE, 1.0)
	DialoguePlayerSettings.shared().text_speed = 1.0
	var preset := UIPreset.new()
	preset.option_pages = [load("res://assets/scripts/audio/AudioOptionsPage.gd")]
	UIManager.apply_preset(preset)
	menu = UIManager.open(&"options_menu") as OptionsMenu
	_check(menu.pages.size() == 1 and menu.pages[0].title == "Audio", "a preset chooses the pages")
	UIManager.close(menu)
	UIManager.apply_preset(null)


func _window(window_name: String, placement: UIWindow.Placement) -> UIWindow:
	var window := UIWindow.new()
	window.name = window_name
	window.title = window_name
	window.default_size = Vector2(300, 200)
	window.placement = placement
	var label := Label.new()
	label.name = "Body"
	label.text = "Content"
	window.add_child(label)
	return window


func _test_windows() -> void:
	var screen := get_viewport().get_visible_rect()
	var left := UIManager.open_screen(_window("Left", UIWindow.Placement.TOP_LEFT)) as UIWindow
	var right := UIManager.open_screen(_window("Right", UIWindow.Placement.BOTTOM_RIGHT)) as UIWindow
	_check(left.get_node_or_null(^"Frame/Rows/TitleBar") != null and left.content.get_node_or_null(^"Body") != null, "a window gets a frame and title bar, its content moved inside")
	_check(left.layer == UILayers.Layer.WINDOWS and left.input_mode == UIScreen.InputMode.GAME_AND_UI and not UIManager.blocks_game_input(), "windows sit beside play")
	_check_near(left.position.x, screen.position.x + left.edge_margin, 0.5, "top left is placed at the top left")
	_check_near(right.get_global_rect().end.x, screen.end.x - right.edge_margin, 0.5, "bottom right at the bottom right")
	left.position = Vector2(-500, 5000)
	left.keep_on_screen()
	_check(screen.grow(0.5).encloses(left.get_global_rect()), "a window moved off screen comes back on")
	left.size = Vector2(5, 5)
	left.keep_on_screen()
	_check(left.size.x >= left.min_size.x and left.size.y >= left.min_size.y, "and never shrinks below its smallest")
	right.position = left.position
	_check(UIManager.window_at(left.get_global_rect().get_center()) == right, "the newest window is in front")
	UIManager.bring_to_front(left)
	_check(UIManager.window_at(left.get_global_rect().get_center()) == left, "bringing one to the front puts it on top")
	left.position = Vector2(200, 150)
	left.size = Vector2(320, 240)
	UIManager.close(left)
	var again := UIManager.open_screen(_window("Left", UIWindow.Placement.TOP_LEFT)) as UIWindow
	_check(again.position.is_equal_approx(Vector2(200, 150)) and again.size.is_equal_approx(Vector2(320, 240)), "a window opens where it was last left")
	UIManager.forget_window_placements()
	_check_equal(UIManager.window_placement(&"Left"), Rect2(200, 150, 320, 240), "and the placement was saved to the file")
	UIManager.close(again)
	UIManager.close(right)
	var tall := _window("Tall", UIWindow.Placement.CENTER)
	var block := Control.new()
	block.custom_minimum_size = Vector2(900, 1400)
	tall.add_child(block)
	UIManager.open_screen(tall)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(tall.size.y < 1400.0 and get_viewport().get_visible_rect().grow(0.5).encloses(tall.get_global_rect()), "a window with content bigger than the screen stays on screen")
	_check(tall.scroll.get_v_scroll_bar().visible and tall.scroll.get_h_scroll_bar().visible, "and its content scrolls both ways")
	UIManager.close(tall)


func _test_dialogue_screen() -> void:
	var speaker := DialogueSpeaker.make("Tester")
	speaker.has_voice = false
	var screen := DialogueScreen.say([DialogueLine.make("Hello there.", speaker)] as Array[DialogueLine])
	_check(screen != null and UIManager.is_open(&"dialogue"), "DialogueScreen.say opens the dialogue screen")
	_check(screen.layer == UILayers.Layer.HUD and screen.process_mode == Node.PROCESS_MODE_PAUSABLE, "on the HUD layer, pausing with the game")
	_check(UIManager.blocks_game_input(), "while someone talks, the game takes no input")
	_check(UIManager.back() and UIManager.is_open(&"pause_menu") and UIManager.is_open(&"dialogue"), "Escape opens the pause menu over it rather than closing it")
	UIManager.close(&"pause_menu")
	screen.box.set_process(false)
	screen.box.revealer.reveal_all()
	screen.box.advance_time(0.5)
	screen.box.press_advance()
	_check(not UIManager.is_open(&"dialogue"), "and it closes itself when its lines are done")
	var long_text := " ".join(PackedStringArray(range(400).map(func(i: int) -> String: return "word%d" % i)))
	screen = DialogueScreen.say([DialogueLine.make(long_text, speaker)] as Array[DialogueLine])
	screen.box.set_process(false)
	for i in 4:
		await get_tree().process_frame
	var limit := get_viewport().get_visible_rect().size.y * screen.box.max_height_share
	_check(screen.box.size.y <= limit + 1.0, "a very long line keeps the box within its share of the screen (%d of %d)" % [screen.box.size.y, limit])
	_check(screen.box.text_label.scroll_active, "and its text scrolls")
	var short := DialogueLine.make("Short.", speaker)
	screen.box.show_line(short)
	for i in 3:
		await get_tree().process_frame
	_check(not screen.box.text_label.scroll_active and screen.box.size.y < limit * 0.6, "a short line shrinks it back")
	UIManager.close(screen)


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
