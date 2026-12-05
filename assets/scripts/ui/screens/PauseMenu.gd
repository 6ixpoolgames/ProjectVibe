# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base pause menu: a column down the left over a shade, the title over a rule, the preset's entries ([member
## UIPreset.pause_entries]: Resume, Settings and Quit unless the game lists its own), the keys at the bottom left ([KeyPromptBar]) and
## the player's objectives at the bottom right ([ObjectivePanel]). The game shows through on the right. Escape opens it when nothing
## else is open ([member UIPreset.pause_screen]).
## [br][br]
## A game changes its entries in its preset, not here: an Equipment entry opening its own screen, a Quit to Title the game handles
## ([signal UIManagerSingleton.menu_action]). A game wanting another layout gives its own scene the same name in its preset.
class_name PauseMenu
extends UIScreen

## The title over the entries.
@export var title := "Paused"
## How far across the screen the shade behind the column reaches, as a share of its width.
@export_range(0.2, 1.0, 0.05) var shade_share := 0.5

## The entries' list.
var menu: MenuList
## The keys at the bottom left.
var prompts: KeyPromptBar
## The objectives at the bottom right.
var objectives: ObjectivePanel


func _init() -> void:
	pauses_game = true
	hides_hud = true


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var skin := UIManager.preset.skin_in_use()
	var dim := Panel.new() # the game behind, darkened a little
	dim.theme_type_variation = UISkin.DIM
	dim.modulate.a = 0.45
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP # clicks beside the menu don't reach the game
	add_child(dim)
	var shade := TextureRect.new() # the column's shade, from the panel colour on the left to nothing
	var gradient := Gradient.new()
	gradient.set_color(0, Color(skin.panel_color, 0.95))
	gradient.set_color(1, Color(skin.panel_color, 0.0))
	gradient.set_offset(0, 0.25)
	var ramp := GradientTexture2D.new()
	ramp.gradient = gradient
	ramp.width = 256
	ramp.height = 4
	shade.texture = ramp
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.anchor_bottom = 1.0
	shade.anchor_right = shade_share
	add_child(shade)
	var page := MarginContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		page.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		page.add_theme_constant_override("margin_" + side, 40)
	add_child(page)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_theme_constant_override(&"separation", 10)
	page.add_child(column)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override(&"separation", 0)
	if skin.title_ornament:
		var ornament := TextureRect.new()
		ornament.texture = skin.title_ornament
		ornament.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ornament.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ornament.custom_minimum_size = Vector2(0, skin.title_size * 0.8)
		heading.add_child(ornament)
	var title_label := Label.new()
	title_label.theme_type_variation = UISkin.TITLE
	title_label.text = title
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_child(title_label)
	var rule := Divider.new()
	rule.custom_minimum_size = Vector2(0, 14)
	heading.add_child(rule)
	column.add_child(heading)
	# The entries scroll between the title and the keys when the screen is short for them (a large UI scale on a small window).
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	# A scroll area clips what's drawn past it, which would cut the chosen entry's glow: it reaches out by the glow's reach and its
	# entries are inset by as much, so they sit where they would and the glow has room.
	var reach := UIGlow.reach(UIManager.preset.skin_in_use().glow_size)
	var bleed := MarginContainer.new()
	bleed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		bleed.add_theme_constant_override("margin_" + side, -reach)
		inset.add_theme_constant_override("margin_" + side, reach)
	bleed.add_child(scroll)
	column.add_child(bleed)
	scroll.add_child(inset)
	menu = MenuList.new()
	menu.custom_minimum_size = Vector2(380, 0)
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.entries = UIManager.preset.pause_entries_in_use()
	inset.add_child(menu)
	prompts = KeyPromptBar.new()
	prompts.add_prompt(&"ui_cancel", "Back")
	prompts.add_prompt(&"ui_accept", "Select")
	column.add_child(prompts)
	objectives = ObjectivePanel.new()
	objectives.align = HORIZONTAL_ALIGNMENT_RIGHT
	objectives.size_flags_horizontal = Control.SIZE_SHRINK_END
	objectives.size_flags_vertical = Control.SIZE_SHRINK_END
	page.add_child(objectives)
	first_focus = menu.first_button()
