# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 4 (docs/ui/UI_V0_PROPOSAL.md 4.6): skins
# with art (painted nine-slice frames for panels, windows and buttons, tinted per state; an overlay over windows), the toggle graphics
# drawn in the skin's colours, UI sounds (which play, when, on the UI bus), and open transitions. Uses the sample skin
# (assets/ui/skins/sample_framed.tres) made by tools/ui/make_sample_art.gd.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_skin_art_selftest.tscn"
extends SelfTest

const SAMPLE_SKIN := "res://assets/ui/skins/sample_framed.tres"


func _ready() -> void:
	print("--- UI skin art self-test ---")
	UIManager.window_layout_path = "user://ui_skin_art_selftest_layout.cfg"
	UIManager.forget_window_placements()
	_test_toggles()
	_test_frames()
	_test_sounds_and_overlay()
	await _test_transitions()
	for screen in UIManager.open_screens():
		UIManager.close(screen)
	UIManager.apply_preset(null)
	DirAccess.remove_absolute(UIManager.window_layout_path)
	UIManager.window_layout_path = "user://ui_layout.cfg"
	UIManager.forget_window_placements()
	await get_tree().process_frame
	# The audio server lets a finished sound's playback go on its own thread, in real time: give it that, or it's reported leaked.
	OS.delay_msec(300)
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _test_toggles() -> void:
	var skin := UISkin.new()
	var theme := skin.build_theme()
	var on := theme.get_icon(&"checked", &"CheckButton")
	var off := theme.get_icon(&"unchecked", &"CheckButton")
	_check(on != null and off != null and on != off, "switches are drawn for on and off")
	_check_equal(on.get_width(), on.get_height() * 2, "a switch is twice as wide as it's tall")
	_check(theme.get_icon(&"checked_disabled", &"CheckButton") != null and theme.get_icon(&"checked_mirrored", &"CheckButton") != null, "with disabled and mirrored versions")
	var box := theme.get_icon(&"checked", &"CheckBox")
	var radio := theme.get_icon(&"radio_checked", &"CheckBox")
	_check(box != null and radio != null and box != radio, "checkboxes and radio buttons are drawn")
	var corner := radio.get_image().get_pixel(0, 0)
	_check(corner.a < 0.1, "a radio button is round (its corner is clear)")
	var centre := on.get_image().get_pixel(on.get_width() - on.get_height() / 2, on.get_height() / 2)
	var difference := absf(centre.r - skin.text_color.r) + absf(centre.g - skin.text_color.g) + absf(centre.b - skin.text_color.b)
	_check(difference < 0.06, "the switch's knob is in the text colour, at its 'on' end")
	skin.body_size = 30
	_check_equal(skin.build_theme().get_icon(&"checked", &"CheckBox").get_height(), 30, "toggle graphics grow with the text")


func _test_frames() -> void:
	_check(ResourceLoader.exists(SAMPLE_SKIN) and load(SAMPLE_SKIN) is UISkin, "the sample art skin loads")
	var skin: UISkin = load(SAMPLE_SKIN)
	_check(skin.panel_frame != null and skin.button_frame != null, "it has a panel frame and a button frame")
	var theme := skin.build_theme(false, 0.5)
	var panel := theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxTexture
	_check(panel != null and panel.texture == skin.panel_frame, "panels are the painted frame")
	_check(theme.get_stylebox(&"panel", UISkin.WINDOW_FRAME) is StyleBoxTexture, "windows too")
	_check_equal(panel.texture_margin_left, float(skin.frame_margin), "as a nine-slice keeping the corners")
	_check_near(panel.modulate_color.a, 0.5, 0.001, "and the player's panel opacity fades it")
	var normal := theme.get_stylebox(&"normal", &"Button") as StyleBoxTexture
	var hover := theme.get_stylebox(&"hover", &"Button") as StyleBoxTexture
	_check(normal != null and hover != null and normal.texture == skin.button_frame, "buttons are the painted button frame")
	_check(normal.modulate_color != hover.modulate_color, "tinted differently under the pointer")
	var full_width := skin.panel_frame.get_width()
	skin.frame_scale = 0.5
	var half := skin.build_theme().get_stylebox(&"panel", &"PanelContainer") as StyleBoxTexture
	_check_equal(half.texture.get_width(), roundi(full_width * 0.5), "frame scale 0.5 draws the frame at half its size")
	_check_near(half.texture_margin_left, skin.frame_margin * 0.5, 0.01, "with its slice margin halved to match")
	_check(skin.build_theme().get_stylebox(&"panel", &"PanelContainer").texture == half.texture, "and the resized frame is kept for the next restyle")
	skin.frame_scale = 1.0
	# Tabs: flat until there's tab art; then painted, at their own scale, the chosen one tinted when it has no frame of its own.
	_check(theme.get_stylebox(&"normal", UISkin.TAB) is StyleBoxFlat, "tab buttons look like flat tabs without tab art")
	skin.tab_frame = skin.button_frame
	skin.tab_frame_margin_x = 20
	skin.tab_frame_scale = 0.5
	var tabbed := skin.build_theme()
	var tab := tabbed.get_stylebox(&"tab_unselected", &"TabBar") as StyleBoxTexture
	var chosen := tabbed.get_stylebox(&"tab_selected", &"TabContainer") as StyleBoxTexture
	_check(tab != null and chosen != null, "tab art frames tab bars and tab containers")
	_check_equal(tab.texture.get_width(), roundi(skin.button_frame.get_width() * 0.5), "at the tab frame scale")
	_check_near(tab.texture_margin_left, 10.0, 0.01, "its end caps kept, scaled")
	_check(chosen.modulate_color != tab.modulate_color, "the chosen tab is tinted without a frame of its own")
	_check(tabbed.get_stylebox(&"normal", UISkin.TAB_SELECTED) == chosen and tabbed.get_stylebox(&"normal", UISkin.TAB) == tab,
		"tab buttons use the same frames")
	skin.tab_frame = null
	skin.tab_frame_scale = -1.0


func _test_sounds_and_overlay() -> void:
	var skin: UISkin = load(SAMPLE_SKIN)
	var preset := UIPreset.new()
	preset.skin = skin
	UIManager.apply_preset(preset)
	_check(UIManager.play_sound(&"click") and UIManager.last_sound == &"click", "a skin's sound plays")
	var player := UIManager.get_node_or_null(^"Sounds") as AudioStreamPlayer
	_check(player != null and player.bus == AudioBuses.UI, "on the UI bus")
	UIManager.open(&"pause_menu")
	_check_equal(UIManager.last_sound, &"open", "opening a menu plays the open sound")
	UIManager.close(&"pause_menu")
	_check_equal(UIManager.last_sound, &"close", "closing it plays the close sound")
	UIManager.last_sound = &""
	var hud := UIScreen.new()
	hud.layer = UILayers.Layer.HUD
	UIManager.open_screen(hud)
	UIManager.close(hud)
	_check_equal(UIManager.last_sound, &"", "a HUD screen opens and closes quietly")
	var window := UIWindow.new()
	UIManager.open_screen(window, null, &"art_window")
	_check(window.get_node_or_null(^"Overlay") != null, "a window gets the skin's overlay")
	_check(window.get_node(^"Overlay").mouse_filter == Control.MOUSE_FILTER_IGNORE, "which takes no clicks")
	UIManager.close(window)
	UIManager.apply_preset(UIPreset.new())
	_check(not UIManager.play_sound(&"click"), "the base skin has no sounds")


func _test_transitions() -> void:
	var skin := UISkin.new()
	skin.open_transition = UISkin.Transition.SCALE
	skin.transition_seconds = 0.1
	var preset := UIPreset.new()
	preset.skin = skin
	UIManager.apply_preset(preset)
	var menu := UIManager.open(&"pause_menu")
	_check(menu.modulate.a < 0.5 and menu.scale.x < 1.0, "a menu starts its open transition faded and small")
	for i in 12:
		await get_tree().process_frame
	_check(is_equal_approx(menu.modulate.a, 1.0) and menu.scale.is_equal_approx(Vector2.ONE), "and ends solid at full size")
	UIManager.close(menu)
	_check(not UIManager.is_open(&"pause_menu"), "closing is at once")
	skin.open_transition = UISkin.Transition.NONE
	menu = UIManager.open(&"pause_menu")
	_check(is_equal_approx(menu.modulate.a, 1.0), "with no transition it opens solid")
	UIManager.close(menu)
