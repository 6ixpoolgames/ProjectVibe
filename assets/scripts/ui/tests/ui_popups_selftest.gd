# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 3 (docs/ui/UI_V0_PROPOSAL.md 4.4): rich
# tooltips (shown after the delay, filled from their data, found on a parent, kept on screen, hidden when the pointer leaves), the
# confirm dialog (choices, Back picks cancel, it holds Back over what's below, it closes itself) and context menus.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_popups_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- UI popups self-test ---")
	UIManager.player_settings_path = "user://ui_popups_selftest_settings.cfg"
	UIManager.set_player_settings(UIPlayerSettings.new())
	UIManager.apply_preset(null)
	# Hovering is driven by hand: the real pointer isn't over anything headless.
	UIManager.set_process(false)
	_test_tooltips()
	await _test_confirm()
	_test_context_menu()
	for screen in UIManager.open_screens():
		UIManager.close(screen)
	UIManager.player_settings_path = UIPlayerSettings.PATH
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _test_tooltips() -> void:
	var holder := Control.new()
	holder.position = Vector2(100, 100)
	holder.size = Vector2(60, 60)
	add_child(holder)
	var icon := Control.new()
	icon.size = Vector2(30, 30)
	holder.add_child(icon)
	var data := UITooltipData.make("Iron Sword", "A plain blade. [i]Well balanced.[/i]", {"Damage": "12-18", "Speed": "1.2"}, "Right-click to equip")
	data.accent = Color.ORANGE
	UITooltipData.set_for(holder, data)
	_check(UITooltipData.of(holder) == data, "a control carries its rich tooltip")
	var delay: float = ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5)
	UIManager.update_tooltip(icon, Vector2(110, 110), delay * 0.5)
	_check(UIManager.shown_tooltip() == null, "nothing before the delay")
	UIManager.update_tooltip(icon, Vector2(110, 110), delay * 0.6)
	var tip := UIManager.shown_tooltip()
	_check(tip != null, "after the delay, the tooltip of the control's parent shows over a child without one")
	if tip:
		_check(tip.find_child("*", true, false) != null and _has_text(tip, "Iron Sword") and _has_text(tip, "12-18") and _has_text(tip, "Right-click to equip"), "filled with its title, stats and footer")
		var screen := tip.get_viewport_rect()
		UIManager.update_tooltip(icon, screen.end - Vector2(4, 4), 0.1)
		_check(screen.grow(0.5).encloses(tip.get_global_rect()), "near the screen's corner it flips to stay on screen")
	UIManager.update_tooltip(null, Vector2.ZERO, 0.1)
	_check(UIManager.shown_tooltip() == null, "the pointer leaving hides it")
	UITooltipData.set_for(holder, null)
	_check(UITooltipData.of(holder) == null, "and it can be removed")
	holder.queue_free()


func _has_text(node: Node, text: String) -> bool:
	if (node is Label and node.text == text) or (node is RichTextLabel and node.text.contains(text)):
		return true
	for child in node.get_children():
		if _has_text(child, text):
			return true
	return false


func _test_confirm() -> void:
	var answers: Array[int] = []
	var dialog := UIManager.confirm("Sell it?", "You won't get it back.", PackedStringArray(["Sell", "Keep", "Cancel"]))
	dialog.chosen.connect(func(index: int) -> void: answers.append(index))
	_check(dialog.layer == UILayers.Layer.MODAL and UIManager.is_open(&"confirm_dialog"), "a confirm dialog opens on the Modal layer")
	_check(UIManager.blocks_game_input(), "and takes all input")
	var buttons := dialog.find_children("*", "Button", true, false)
	_check_equal(buttons.size(), 3, "a button per choice")
	(buttons[1] as Button).pressed.emit()
	_check(answers == ([1] as Array[int]) and not UIManager.is_open(&"confirm_dialog"), "a button answers with its index, and the dialog closes")
	answers.clear()
	UIManager.open(&"pause_menu")
	dialog = UIManager.confirm("Quit?", "Really?", PackedStringArray(["Quit", "Stay"]))
	dialog.chosen.connect(func(index: int) -> void: answers.append(index))
	UIManager.back()
	await get_tree().process_frame
	_check(answers == ([1] as Array[int]), "Back picks the cancel choice (the last)")
	_check(UIManager.is_open(&"pause_menu"), "and only closes the dialog, not the menu below")
	UIManager.close(&"pause_menu")
	dialog = UIManager.confirm("Delete?", "", PackedStringArray(["Delete", "Cancel"]), 1)
	dialog.answer(0)
	dialog.answer(1)
	await get_tree().process_frame
	_check(not UIManager.is_open(&"confirm_dialog"), "answering twice is harmless")


func _test_context_menu() -> void:
	var menu := UIManager.context_menu(PackedStringArray(["Use", "-", "Drop", "Inspect"]), Vector2(200, 200))
	_check(menu != null and menu.item_count == 4 and menu.is_item_separator(1), "a context menu has its items and separators")
	_check(menu.visible, "and opens at once")
	var picked: Array[int] = []
	menu.index_pressed.connect(func(index: int) -> void: picked.append(index))
	menu.index_pressed.emit(2)
	_check(picked == ([2] as Array[int]), "it reports the item chosen")
	menu.hide()
	_check(menu.is_queued_for_deletion(), "and frees itself once closed")
