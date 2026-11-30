# Written by Claude (claude-opus-5-5), 2026-11-30: the UI framework sample (docs/ui/UI_V0_PROPOSAL.md), step 1: a stand-in game
# screen with the base preset's pause and options menus. Escape opens the pause menu; Options has the UI scale and font. Later steps
# add windows, popups, skins, the inventory and the skill tree here. A test bed: what it does for convenience isn't a rule of the base.
extends Control


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UIManager.apply_preset(null)
	var game := ColorRect.new()
	game.color = Color(0.2, 0.32, 0.26)
	game.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(game)
	var hint := Label.new()
	hint.text = "A stand-in game. Press Escape for the pause menu; Options has the UI scale and font."
	hint.position = Vector2(24, 20)
	add_child(hint)
	var state := Label.new()
	state.name = "State"
	state.theme_type_variation = UISkin.MONO
	state.position = Vector2(24, 56)
	add_child(state)
	# The sample's own labels sit outside the UIManager's layers, so they take its theme here.
	hint.theme = UIManager.theme
	state.theme = UIManager.theme
	UIManager.player_settings.changed.connect(func() -> void:
		hint.theme = UIManager.theme
		state.theme = UIManager.theme)
	# For screenshots: -- --open=pause_menu,options_menu opens those screens in order.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--open="):
			for screen_name in arg.trim_prefix("--open=").split(","):
				UIManager.open(StringName(screen_name))


func _process(_delta: float) -> void:
	var names := PackedStringArray()
	for screen in UIManager.open_screens():
		names.append(String(screen.screen_name))
	$State.text = "paused: %s   game input blocked: %s   open: %s" % [get_tree().paused, UIManager.blocks_game_input(),
		", ".join(names) if not names.is_empty() else "nothing"]
