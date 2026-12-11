# Written by Claude (claude-sonnet-5-5), 2026-12-08: headless self-test of UIGuidelineCheck itself, with made-up skins and small
# control trees (the project's real skins are the report tool's job, not this suite's).
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_guideline_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- UI guideline checker self-test ---")
	_test_skin_rules()
	_test_translucent_and_painted()
	_test_focus_ring()
	await _test_screen_rules()
	_finish()


# A skin that breaks nothing: light text on dark panels and buttons, a bright accent.
func _good_skin() -> UISkin:
	var skin := UISkin.new()
	skin.text_color = Color(1, 1, 1)
	skin.muted_text_color = Color(0.75, 0.75, 0.78)
	skin.panel_color = Color(0.05, 0.05, 0.07, 1.0)
	skin.button_color = Color(0.15, 0.15, 0.2)
	skin.accent_color = Color(0.95, 0.85, 0.3)
	skin.body_size = 20
	return skin


# The distinct rule IDs of some findings, sorted.
func _rules(findings: Array) -> Array:
	var ids := []
	for finding in findings:
		if not ids.has(finding.rule):
			ids.append(finding.rule)
	ids.sort()
	return ids


func _test_skin_rules() -> void:
	_check_equal(_rules(UIGuidelineCheck.check_skin(_good_skin())), [], "a good skin has no findings")
	var skin := _good_skin()
	skin.text_color = Color(0.2, 0.2, 0.2)
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), ["F1"], "dim text breaks F1 only")
	skin = _good_skin()
	skin.accent_color = skin.button_color
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), ["F2"], "a focus highlight the colour of the button breaks F2 only")
	skin = _good_skin()
	skin.small_size = 8
	var findings := UIGuidelineCheck.check_skin(skin)
	_check_equal(_rules(findings), ["F3"], "a tiny font breaks F3 only")
	_check_equal(findings[0].value, 8.0, "and the finding carries the size")
	skin = _good_skin()
	skin.muted_text_color = skin.panel_color
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), ["F9", "R2"], "muted text lost in the panel breaks F9 (and R2 with it)")
	skin = _good_skin()
	skin.panel_color = Color.BLACK
	skin.muted_text_color = Color(0.42, 0.42, 0.42)
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), ["R2"], "muted text between 3:1 and 4.5:1 breaks R2 only")
	skin = _good_skin()
	skin.body_size = 16
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), ["R1"], "body text under 18 px breaks R1 only")
	_check_equal(UIGuidelineCheck.check_skin(skin)[0].tier, "default", "R1 is a reflex rule")
	_check(UIGuidelineCheck.report(UIGuidelineCheck.check_skin(skin)).begins_with("R1"), "the report starts with the rule")
	_check_equal(UIGuidelineCheck.report([]), "", "the report of nothing is empty")


func _test_translucent_and_painted() -> void:
	var skin := _good_skin()
	skin.panel_color = Color(0, 0, 0, 0.5)
	var findings := UIGuidelineCheck.check_skin(skin)
	_check(_rules(findings).has("F1"), "a half-clear black panel fails: white could sit behind it")
	skin.panel_color = Color(0, 0, 0, 1)
	_check(not _rules(UIGuidelineCheck.check_skin(skin)).has("F1"), "the same panel opaque passes")
	skin.panel_color = Color(0, 0, 0, 0.5)
	for finding in findings:
		if finding.rule == "F1":
			_check_near(finding.value, 3.98, 0.1, "the ratio reported is the worse one, over white")
	# Painted frames: the centre of the picture counts, not panel_color.
	skin = _good_skin()
	skin.panel_frame = _frame(Color(0.9, 0.9, 0.9), Color.BLACK)
	skin.frame_margin = 8
	_check(_rules(UIGuidelineCheck.check_skin(skin)).has("F1"), "a painted frame with a pale centre fails even over a dark panel_color")
	skin = _good_skin()
	skin.panel_color = Color(0.9, 0.9, 0.9)
	skin.panel_frame = _frame(Color(0.05, 0.05, 0.07), Color.WHITE)
	skin.frame_margin = 8
	_check_equal(_rules(UIGuidelineCheck.check_skin(skin)), [], "a painted frame with a dark centre passes though its border is white")
	skin = _good_skin()
	skin.button_frame = _frame(Color(0.9, 0.9, 0.9), Color.BLACK)
	skin.frame_margin = 8
	var on_button := UIGuidelineCheck.check_skin(skin).filter(func(f: Dictionary) -> bool: return f.rule == "F1")
	_check(on_button.size() == 1 and on_button[0].what == "body text on buttons", "a painted button with a pale centre fails F1 on buttons")
	skin = _good_skin()
	skin.text_color = Color(0.1, 0.1, 0.1)
	skin.panel_color = Color(0.9, 0.9, 0.9)
	var dark_buttons := func(f: Dictionary) -> bool: return f.rule == "F1" and f.what == "body text on buttons"
	_check(UIGuidelineCheck.check_skin(skin).any(dark_buttons), "dark text on dark buttons fails F1 on buttons")
	skin.button_text_color = Color(1, 1, 1)
	_check(not UIGuidelineCheck.check_skin(skin).any(dark_buttons), "and passes once button_text_color is light")


# Painted focus rings: a picture with a transparent centre drawn over the normal frame, judged by the share of a 2 px outline's area
# that stands out. Built as themes, so the skin builder doesn't matter here.
func _test_focus_ring() -> void:
	var dark := _frame(Color(0.1, 0.1, 0.12), Color(0.15, 0.15, 0.2))
	var bright := _frame(Color(0.1, 0.1, 0.12), Color(0.95, 0.9, 0.7))
	var dim := _frame(Color(0.1, 0.1, 0.12), Color(0.2, 0.19, 0.18))
	_check(_coverage(dark, _ring(bright, 8), Color.WHITE) >= 1.0, "a ring of a much brighter frame passes F2")
	_check(_coverage(dark, _ring(dark, 8), Color.WHITE) < 1.0, "a ring identical to the normal frame fails F2")
	_check(_coverage(dark, _ring(dim, 8), Color.WHITE) < 1.0, "a dim ring fails F2 without the modulate")
	var lit := _coverage(dark, _ring(dim, 8), Color(1.9, 1.6, 1.1))
	_check(lit >= 1.0, "a ring with modulate_color above 1 over a dark frame passes F2 (got %.2f)" % lit)
	_check(_coverage(dark, _ring(_frame(Color(0.1, 0.1, 0.12), Color(0.2, 0.2, 0.26)), 1), Color.WHITE) < 1.0,
		"a thin faint ring fails F2")
	_check(_coverage(dark, _ring(bright, 1), Color.WHITE) < 1.0, "a bright ring only 1 px wide fails F2")
	var big_dark := _frame(Color(0.1, 0.1, 0.12), Color(0.15, 0.15, 0.2), 64)
	_check(_coverage(big_dark, _ring(bright, 8), Color.WHITE) >= 1.0, "a ring picture of another size than the normal frame is resized to it")


# The focus coverage of a painted [param ring] over a painted [param normal] frame, tinted by [param tint].
func _coverage(normal: ImageTexture, ring: ImageTexture, tint: Color) -> float:
	var theme := _ring_theme(normal, ring, tint)
	return UIGuidelineCheck._ring_coverage(theme.get_stylebox(&"focus", &"Button"), theme.get_stylebox(&"normal", &"Button"),
		[Color.BLACK, Color.WHITE])


# [param frame] with everything inside its [param margin] cleared to transparent.
func _ring(frame: ImageTexture, margin: int) -> ImageTexture:
	var image := frame.get_image().duplicate() as Image
	image.fill_rect(Rect2i(margin, margin, image.get_width() - 2 * margin, image.get_height() - 2 * margin), Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(image)


# A theme whose Button has a painted normal frame and a painted ring as its focus, tinted by [param tint].
func _ring_theme(normal: ImageTexture, ring: ImageTexture, tint: Color) -> Theme:
	var theme := Theme.new()
	var normal_box := StyleBoxTexture.new()
	normal_box.texture = normal
	normal_box.set_texture_margin_all(8)
	var focus_box := StyleBoxTexture.new()
	focus_box.texture = ring
	focus_box.set_texture_margin_all(8)
	focus_box.draw_center = false
	focus_box.modulate_color = tint
	theme.set_stylebox(&"normal", &"Button", normal_box)
	theme.set_stylebox(&"focus", &"Button", focus_box)
	return theme


# A square picture (32 pixels by default): [param centre] inside, [param border] on the outer 8 pixels.
func _frame(centre: Color, border: Color, size := 32) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(border)
	image.fill_rect(Rect2i(8, 8, size - 16, size - 16), centre)
	return ImageTexture.create_from_image(image)


# A button with no margins and a small font, so it can be as short as a test wants.
func _button(parent: Node, height: float, text := "") -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override(&"font_size", 8)
	for state in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	parent.add_child(button)
	button.size = Vector2(100, height)
	return button


func _screen() -> Control:
	var root := Control.new()
	root.size = Vector2(400, 300)
	add_child(root)
	root.get_viewport().gui_release_focus()
	return root


func _test_screen_rules() -> void:
	var root := _screen()
	var good := _button(root, 40)
	good.grab_focus()
	_check_equal(_rules(UIGuidelineCheck.check_screen(root)), [], "a good screen has no findings")
	root.free()

	root = _screen()
	var unreachable := _button(root, 40)
	unreachable.focus_mode = Control.FOCUS_NONE
	_check_equal(_rules(UIGuidelineCheck.check_screen(root)), ["F4", "F5"], "a FOCUS_NONE button breaks F4 (and leaves nothing focused)")
	unreachable.disabled = true
	_check(not _rules(UIGuidelineCheck.check_screen(root)).has("F4"), "a disabled button is let off F4")
	unreachable.disabled = false
	unreachable.visible = false
	_check(not _rules(UIGuidelineCheck.check_screen(root)).has("F4"), "and so is a hidden one")
	root.free()

	root = _screen()
	_button(root, 40)
	_check_equal(_rules(UIGuidelineCheck.check_screen(root)), ["F5"], "no focus breaks F5 only")
	root.free()

	root = _screen()
	var short := _button(root, 20)
	short.grab_focus()
	var findings := UIGuidelineCheck.check_screen(root)
	_check_equal(_rules(findings), ["R3"], "a 20 px button breaks R3 only")
	_check_near(findings[0].value, 20.0, 0.01, "and the finding carries the height")
	root.free()

	root = _screen()
	var first := _button(root, 40)
	var second := _button(root, 40)
	first.theme_type_variation = UISkin.PRIMARY_BUTTON
	first.grab_focus()
	_check_equal(_rules(UIGuidelineCheck.check_screen(root)), [], "one primary button is fine")
	second.theme_type_variation = UISkin.PRIMARY_BUTTON
	_check_equal(_rules(UIGuidelineCheck.check_screen(root)), ["R4"], "two primary buttons break R4 only")
	root.free()
	await get_tree().process_frame
