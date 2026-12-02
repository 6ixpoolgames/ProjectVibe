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
	_test_art_presets()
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
	# Content margins: in pixels of the image, scaled with it, each side its own; unset, the frame margin (clearing the corners).
	skin.frame_content_top = 100
	var blocked := skin.build_theme().get_stylebox(&"panel", &"PanelContainer") as StyleBoxTexture
	_check_near(blocked.content_margin_top, 100 * 0.5 + 4.0, 0.01, "a content margin keeps content clear of the frame's drawing, scaled")
	_check_near(blocked.content_margin_left, maxf(skin.panel_margin, skin.frame_margin * 0.5 + 4.0), 0.01, "an unset side clears the corners")
	skin.frame_content_top = -1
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
	skin.tab_content_top = 22
	skin.tab_content_bottom = 30
	var spaced := skin.build_theme().get_stylebox(&"tab_selected", &"TabBar")
	var shift := UISkin.optical_shift(skin.body_font if skin.body_font else ThemeDB.fallback_font, skin.body_size)
	_check_near(spaced.content_margin_bottom - spaced.content_margin_top, (30 - 22) * 0.5 - shift * 2.0, 0.01,
		"a tab's own content margins put its text in the plate's body (then centred on its letters)")
	skin.tab_content_top = -1
	skin.tab_content_bottom = -1
	skin.tab_frame = null
	skin.tab_frame_scale = -1.0
	# Buttons: their own margins and scale, and a state with its own frame drawn untinted.
	skin.button_hover_frame = skin.panel_frame
	skin.button_frame_margin_x = 30
	skin.button_frame_margin_y = 10
	skin.button_frame_scale = 0.5
	var buttons := skin.build_theme()
	var plain := buttons.get_stylebox(&"normal", &"Button") as StyleBoxTexture
	var over := buttons.get_stylebox(&"hover", &"Button") as StyleBoxTexture
	_check_near(plain.texture_margin_left, 15.0, 0.01, "a button frame keeps its own end margins, scaled")
	_check_near(plain.texture_margin_top, 5.0, 0.01, "and its own top and bottom")
	_check(over.texture.get_width() == roundi(skin.panel_frame.get_width() * 0.5) and over.modulate_color == Color.WHITE,
		"a hover frame of its own is used as it is")
	skin.button_content_left = 60
	var padded := skin.build_theme().get_stylebox(&"normal", &"Button") as StyleBoxTexture
	_check_near(padded.content_margin_left, 30.0, 0.01, "a button's content margin keeps text off its end caps, scaled")
	_check(skin.build_theme().get_stylebox(&"focus", &"Button") is StyleBoxTexture, "painted buttons show focus as their own frame, not a flat box")
	_check(is_equal_approx((skin.build_theme().get_stylebox(&"disabled", &"Button") as StyleBoxTexture).modulate_color.a, 0.45),
		"a disabled painted button fades rather than darkens")
	skin.button_content_left = -1
	# The small pieces: a slider handle at its size, upright scroll art the bar's width, the close button drawn whole.
	skin.slider_handle = skin.button_frame
	skin.slider_handle_size = 20
	skin.scroll_track_frame = skin.button_frame
	skin.scroll_bar_width = 12
	skin.close_button_frame = skin.button_frame
	var pieces := skin.build_theme()
	var handle := pieces.get_icon(&"grabber", &"HSlider")
	_check(maxi(handle.get_width(), handle.get_height()) == 20, "the slider handle art is drawn at the handle size, though the same art was scaled before (%d)" % handle.get_width())
	var track := pieces.get_stylebox(&"scroll", &"VScrollBar") as StyleBoxTexture
	_check(track != null and track.texture.get_width() == 12, "scroll art is drawn the bar's width")
	_check(pieces.get_stylebox(&"normal", UISkin.WINDOW_CLOSE_BUTTON) is StyleBoxTexture
		and pieces.get_color(&"font_color", UISkin.WINDOW_CLOSE_BUTTON).a == 0.0, "close button art replaces its x")
	skin.slider_handle = null
	skin.scroll_track_frame = null
	skin.close_button_frame = null
	skin.button_hover_frame = null
	skin.button_frame_margin_x = -1
	skin.button_frame_margin_y = -1
	skin.button_frame_scale = -1.0


# The art skins (tools/ui/make_art_skins.gd): each loads and builds a theme drawn from its painted frames.
func _test_art_presets() -> void:
	for file in ["art_gilded_night", "art_ironbound", "art_tavern", "art_parchment", "art_runic"]:
		var path := "res://assets/ui/skins/%s.tres" % file
		var skin := load(path) as UISkin if ResourceLoader.exists(path) else null
		_check(skin != null and skin.panel_frame != null and skin.button_frame != null and skin.tab_frame != null, "%s loads with its art" % file)
		if skin == null:
			continue
		var theme := skin.build_theme()
		var panel := theme.get_stylebox(&"panel", &"PanelContainer") as StyleBoxTexture
		var button := theme.get_stylebox(&"normal", &"Button") as StyleBoxTexture
		var tab := theme.get_stylebox(&"tab_selected", &"TabBar") as StyleBoxTexture
		_check(panel != null and button != null and tab != null, "%s: panels, buttons and tabs are painted" % file)
		_check(panel.content_margin_left < 40.0 and button.get_minimum_size().y < 60.0, "%s: sized for 1280 x 720 (padding %d, button %d tall)" % [file, panel.content_margin_left, button.get_minimum_size().y])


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
	_check(menu.modulate.a < 0.6 and menu.scale.x < 1.0, "a menu starts its open transition faded and small")
	for i in 12:
		await get_tree().process_frame
	_check(is_equal_approx(menu.modulate.a, 1.0) and menu.scale.is_equal_approx(Vector2.ONE), "and ends solid at full size")
	# Options over the pause menu: the backdrop stays as it was, and only the panel in front moves.
	var options := UIManager.open(&"options_menu")
	var dim := options.get_node(^"Dim") as Control
	var front := options.get_node(^"Center") as Control
	_check(is_equal_approx(options.modulate.a, 1.0) and is_equal_approx(dim.modulate.a, 1.0), "a menu replacing another keeps the backdrop solid")
	_check(front.modulate.a < 1.0, "while what's in front fades in")
	UIManager.close(options)
	skin.transition_strength = 0.0
	options = UIManager.open(&"options_menu")
	_check(is_equal_approx((options.get_node(^"Center") as Control).modulate.a, 1.0), "strength 0: it just appears")
	UIManager.close(options)
	skin.transition_strength = 0.5
	UIManager.close(menu)
	_check(not UIManager.is_open(&"pause_menu"), "closing is at once")
	skin.open_transition = UISkin.Transition.NONE
	menu = UIManager.open(&"pause_menu")
	_check(is_equal_approx(menu.modulate.a, 1.0), "with no transition it opens solid")
	UIManager.close(menu)
