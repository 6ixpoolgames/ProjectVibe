# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for the skin editor (docs/ui/UI_V0_PROPOSAL.md, the owner's
# design tool): a row for every exported skin setting with its description as the tooltip, changes restyling the UI at once, Undo,
# style presets, saving and loading named skins (to a test folder, never the project), and a preset falling back to the game's
# default skin.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_skin_editor_selftest.tscn"
extends SelfTest

const FOLDER := "user://ui_skin_editor_selftest"


func _ready() -> void:
	print("--- UI skin editor self-test ---")
	UIManager.window_layout_path = "user://ui_skin_editor_selftest_layout.cfg"
	UIManager.forget_window_placements()
	UIManager.apply_preset(UIPreset.new())
	var editor := SkinEditor.new(UIManager.preset.skin_in_use())
	editor.folder_override = FOLDER
	UIManager.open_screen(editor, null, &"skin_editor")
	_test_rows(editor)
	_test_changes(editor)
	_test_save_and_load(editor)
	UIManager.close(editor)
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	DirAccess.remove_absolute(FOLDER)
	DirAccess.remove_absolute(UIManager.window_layout_path)
	UIManager.window_layout_path = "user://ui_layout.cfg"
	UIManager.forget_window_placements()
	UIManager.apply_preset(null)
	# Closed screens free at the end of a frame: let them, so nothing is left alive at exit.
	await get_tree().process_frame
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _row(editor: SkinEditor, property: String) -> HBoxContainer:
	return editor.content.find_child(property, true, false) as HBoxContainer


func _test_rows(editor: SkinEditor) -> void:
	var missing := PackedStringArray()
	var untipped := PackedStringArray()
	for property in editor.skin.get_property_list():
		var usage: int = property["usage"]
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_EDITOR):
			continue
		var row := _row(editor, property["name"])
		if row == null:
			missing.append(property["name"])
		elif (row.get_child(1) as Control).tooltip_text == String(property["name"]).capitalize():
			untipped.append(property["name"])
	_check(missing.is_empty(), "a row for every exported skin setting%s" % ("" if missing.is_empty() else " (missing: %s)" % ", ".join(missing)))
	_check(untipped.is_empty(), "each with the code's description as its tooltip%s" % ("" if untipped.is_empty() else " (none for: %s)" % ", ".join(untipped)))
	var corner := _row(editor, "corner_radius").get_child(1) as Control
	_check(corner is HSlider and corner.tooltip_text.contains("corners"), "a range is a slider, its tooltip from the doc comment")
	_check(_row(editor, "corner_style").get_child(1) is OptionButton, "an enum is a dropdown")
	_check(_row(editor, "accent_color").get_child(1) is ColorPickerButton, "a colour is a colour picker")
	_check(_row(editor, "body_font").get_child(1) is OptionButton, "a font is a choice from the catalog")
	_check(_row(editor, "theme_overrides").get_child(1) is Button, "a resource is a file picker")


func _test_changes(editor: SkinEditor) -> void:
	var size_before := editor.skin.body_size
	editor.set_value(&"body_size", 24)
	_check_equal(UIManager.theme.default_font_size, 24, "a change restyles the UI at once")
	editor.set_value(&"corner_radius", 12)
	_check(editor.undo() and editor.skin.corner_radius != 12, "Undo takes back the last change")
	_check(editor.undo() and editor.skin.body_size == size_before, "and the one before")
	_check(not editor.undo(), "with nothing left, Undo says so")
	editor.apply_style("Bevelled")
	_check(editor.skin.corner_style == UISkin.CornerStyle.BEVELLED and editor.skin.border_width == 2, "a style preset sets the shape settings")
	var slider := _row(editor, "corner_radius").get_child(1) as HSlider
	_check_equal(slider.value, float(editor.skin.corner_radius), "and the rows show the new values")
	slider.value = 4
	_check_equal(editor.skin.corner_radius, 4, "moving a slider sets the setting")
	var font := UIFonts.font(&"inter")
	editor.set_value(&"heading_font", font)
	_check(UIManager.theme.get_font(&"font", UISkin.HEADING) == font, "a heading font from the catalog applies")


func _test_save_and_load(editor: SkinEditor) -> void:
	editor.skin.accent_color = Color.ORANGE
	_check_equal(editor.save("Test Skin"), OK, "saving a skin by name")
	var path := FOLDER.path_join("test_skin.tres")
	_check(FileAccess.file_exists(path) and editor.skin_path == path, "into the folder, under its name in snake case")
	_check(editor.saved_skins().has(path), "and it's listed among the saved skins")
	editor.edit(UISkin.new())
	_check(editor.skin.accent_color != Color.ORANGE, "New starts from the base defaults")
	_check_equal(editor.load_skin(path), OK, "loading it back")
	_check(editor.skin.accent_color.is_equal_approx(Color.ORANGE) and editor.skin.corner_radius == 4, "with its settings")
	_check(UIManager.preset.skin == editor.skin, "and the UI uses it")
	_check(ResourceLoader.exists(UISkin.DEFAULT_PATH) == (load(UISkin.DEFAULT_PATH) is UISkin if ResourceLoader.exists(UISkin.DEFAULT_PATH) else false), "a game default, if there is one, is a skin")
	var preset := UIPreset.new()
	var expected_default := ResourceLoader.exists(UISkin.DEFAULT_PATH)
	_check(preset.skin_in_use() != null and (preset.skin_in_use().resource_path == UISkin.DEFAULT_PATH) == expected_default, "a preset with no skin uses the game default when there is one, else the base skin")
