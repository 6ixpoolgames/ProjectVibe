# Written by Claude (claude-opus-5-5), 2026-11-30: the UI tester (docs/ui/UI_V0_PROPOSAL.md): a stand-in game screen with the skin
# editor (every UISkin setting live, saved skins, style presets, Undo, "Use as game default"); a Widgets window to see a skin on (text
# roles, buttons, toggles, a slider, a dropdown, a text field, a rich tooltip, a confirm dialog, a right-click menu, the options menu);
# a HUD (health and mana bars, a notice, a hotbar); and Inventory, Stash, Quests and Skills windows on made-up data (drag items between
# them, right-click for actions, spend skill points). Escape opens the pause menu. The owner designs the UI here. A test bed: what it
# does for convenience isn't a rule of the base.
extends Control

## The skin editor.
var editor: SkinEditor
## The made-up game data the windows show.
var backpack := InventoryViewModel.make(40, "Backpack")
var stash := InventoryViewModel.make(300, "Stash")
var hotbar := InventoryViewModel.make(8, "Hotbar")
var skills := GraphViewModel.new()
var health: StatBar
var mana: StatBar
var _preset := UIPreset.new()
var _notice: Label
var _state: Label
var _icons := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UIManager.apply_preset(_preset)
	var game := ColorRect.new()
	game.color = Color(0.2, 0.32, 0.26)
	game.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(game)
	_make_data()
	_build_hud()
	editor = SkinEditor.new(_preset.skin_in_use())
	UIManager.open_screen(editor, null, &"skin_editor")
	_open_widgets_window()
	# For screenshots: -- --open=pause_menu,options_menu opens those screens in order; --style=Bevelled picks a style;
	# --skin=res://assets/ui/skins/sample_framed.tres loads a skin.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--open="):
			for screen_name in arg.trim_prefix("--open=").split(","):
				UIManager.open(StringName(screen_name))
		elif arg.begins_with("--style="):
			editor.apply_style(arg.trim_prefix("--style="))
		elif arg.begins_with("--skin="):
			editor.load_skin(arg.trim_prefix("--skin="))
		elif arg.begins_with("--demo="):
			for demo in arg.trim_prefix("--demo=").split(","):
				_open_demo(demo)


func _process(_delta: float) -> void:
	var names := PackedStringArray()
	for screen in UIManager.open_screens():
		names.append(String(screen.screen_name))
	_state.text = "paused: %s   game input blocked: %s   open: %s" % [get_tree().paused, UIManager.blocks_game_input(),
		", ".join(names) if not names.is_empty() else "nothing"]


func _open_widgets_window() -> void:
	var window := UIWindow.new()
	window.title = "Widgets"
	window.default_size = Vector2(440, 560)
	window.placement = UIWindow.Placement.TOP_RIGHT
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	window.add_child(rows)
	var heading := Label.new()
	heading.theme_type_variation = UISkin.HEADING
	heading.text = "Inventory"
	rows.add_child(heading)
	var body := Label.new()
	body.text = "Body text: the quick brown fox jumps over the lazy dog."
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(body)
	var small := Label.new()
	small.theme_type_variation = UISkin.SMALL
	small.text = "Small text: a hint or a secondary note."
	rows.add_child(small)
	var numbers := Label.new()
	numbers.theme_type_variation = UISkin.MONO
	numbers.text = "Gold 1,280   HP 96/120   12:04"
	rows.add_child(numbers)
	var buttons := HBoxContainer.new()
	rows.add_child(buttons)
	var sword := Button.new()
	sword.text = "Iron Sword"
	var sword_tip := UITooltipData.make("Iron Sword", "A plain blade, [i]well balanced[/i].", {"Damage": "12-18", "Speed": "1.2", "Weight": "3.5"}, "Right-click for actions")
	sword_tip.accent = Color(0.45, 0.75, 1.0)
	UITooltipData.set_for(sword, sword_tip)
	sword.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT:
			UIManager.context_menu(PackedStringArray(["Equip", "Compare", "-", "Drop"])))
	buttons.add_child(sword)
	var sell := Button.new()
	sell.text = "Sell"
	sell.tooltip_text = "Asks first: a confirm dialog."
	sell.pressed.connect(func() -> void:
		var choice: int = await UIManager.confirm("Sell the Iron Sword?", "You'll get 40 gold. You can't buy it back.", PackedStringArray(["Sell", "Keep"])).chosen
		sell.text = "Sold!" if choice == 0 else "Sell")
	buttons.add_child(sell)
	var disabled := Button.new()
	disabled.text = "Locked"
	disabled.disabled = true
	disabled.tooltip_text = "A disabled button."
	buttons.add_child(disabled)
	var toggle := CheckButton.new()
	toggle.text = "A toggle"
	toggle.tooltip_text = "A sample on/off switch."
	rows.add_child(toggle)
	var check := CheckBox.new()
	check.text = "A checkbox"
	check.tooltip_text = "A sample checkbox."
	rows.add_child(check)
	var slider := HSlider.new()
	slider.value = 40
	slider.tooltip_text = "A sample slider."
	rows.add_child(slider)
	var choice := OptionButton.new()
	for item in ["A dropdown", "Second item", "Third item"]:
		choice.add_item(item)
	choice.tooltip_text = "A sample dropdown."
	rows.add_child(choice)
	var field := LineEdit.new()
	field.placeholder_text = "A text field"
	field.tooltip_text = "A sample text field."
	rows.add_child(field)
	# Fixed-size buttons: all 140 pixels wide, their text fitted inside, one size for the row. Off, they grow to their text.
	var fixed_row := HBoxContainer.new()
	var fixed_buttons: Array[Button] = []
	for label in ["Accept", "Inventory", "Character sheet"]:
		var fixed := Button.new()
		fixed.text = label
		fixed.tooltip_text = "A fixed-size button: its text fits inside rather than widening it."
		fixed_row.add_child(fixed)
		fixed_buttons.append(fixed)
	var fixed_toggle := CheckButton.new()
	fixed_toggle.text = "Fixed-size buttons"
	fixed_toggle.tooltip_text = "On: the buttons below keep one width and their text shrinks to fit (never below the skin's smallest size). Off: they grow with their text."
	fixed_toggle.toggled.connect(func(on: bool) -> void:
		for fixed in fixed_buttons:
			UITextFit.set_fixed_size(fixed, Vector2(140, 0) if on else Vector2.ZERO))
	rows.add_child(fixed_toggle)
	rows.add_child(fixed_row)
	fixed_toggle.button_pressed = true
	var hints := Label.new()
	hints.theme_type_variation = UISkin.SMALL
	hints.text = "Hover the Iron Sword for a rich tooltip; right-click it for a menu. Sell asks first."
	hints.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(hints)
	var demos := HBoxContainer.new()
	rows.add_child(demos)
	for demo in ["Inventory", "Stash", "Quests", "Skills"]:
		var opener := Button.new()
		opener.text = demo
		opener.tooltip_text = "Open (or close) the %s window, on made-up data." % demo
		opener.pressed.connect(_open_demo.bind(demo.to_lower()))
		demos.add_child(opener)
	var bars := HBoxContainer.new()
	rows.add_child(bars)
	var hurt := Button.new()
	hurt.text = "Take damage"
	hurt.tooltip_text = "The health bar drops; its trail shows the loss, then catches up."
	hurt.pressed.connect(func() -> void: health.value -= 23.0)
	bars.add_child(hurt)
	var heal := Button.new()
	heal.text = "Heal"
	heal.tooltip_text = "The health bar fills back up."
	heal.pressed.connect(func() -> void: health.value += 40.0)
	bars.add_child(heal)
	var open_options := Button.new()
	open_options.text = "Open Options"
	open_options.tooltip_text = "The game's options menu, in this skin."
	open_options.pressed.connect(func() -> void: UIManager.open(&"options_menu"))
	rows.add_child(open_options)
	UIManager.open_screen(window, null, &"ui_sample_widgets")


# Made-up game data: items with drawn icons, and a small skill tree.
func _make_data() -> void:
	var kinds := [["sword", "Iron Sword", Color(0.75, 0.78, 0.85), 1, 2], ["potion", "Health Potion", Color(0.85, 0.2, 0.25), 20, 1],
		["mana", "Mana Potion", Color(0.25, 0.4, 0.95), 20, 1], ["gem", "Ruby", Color(0.95, 0.15, 0.35), 10, 3],
		["shield", "Oak Shield", Color(0.6, 0.42, 0.22), 1, 1], ["scroll", "Scroll of Haste", Color(0.95, 0.85, 0.55), 5, 2],
		["crown", "Old Crown", Color(1.0, 0.8, 0.2), 1, 4]]
	for kind in kinds:
		_icons[kind[0]] = _icon(kind[2], kind[0] in ["potion", "mana", "gem"])
	var item := func(kind: Array, count: int) -> ItemView:
		var made := ItemView.make(StringName(kind[0]), kind[1], _icons[kind[0]], count, kind[3], kind[4])
		made.description = "A made-up item for the UI tester."
		made.stats = {"Value": str(10 * (kind[4] + 1))}
		return made
	backpack.set_item(0, item.call(kinds[0], 1))
	backpack.set_item(1, item.call(kinds[1], 12))
	backpack.set_item(2, item.call(kinds[2], 7))
	backpack.set_item(5, item.call(kinds[3], 3))
	backpack.set_item(9, item.call(kinds[4], 1))
	backpack.set_item(12, item.call(kinds[5], 2))
	var cooling := item.call(kinds[1], 5) as ItemView
	cooling.cooldown = 0.6
	hotbar.set_item(0, cooling)
	hotbar.set_item(1, item.call(kinds[5], 1))
	for i in range(0, 300, 7):
		stash.set_item(i, item.call(kinds[(i / 7) % kinds.size()], 1))
	for inventory in [backpack, stash, hotbar]:
		inventory.action_requested.connect(_on_item_action.bind(inventory))
	skills.title = "Skills"
	skills.points = 4
	var tree := [["strike", "Strike", Vector2(1, 0), 1, 1], ["guard", "Guard", Vector2(3, 0), 1, 1], ["cleave", "Cleave", Vector2(0, 1), 1, 3],
		["lunge", "Lunge", Vector2(2, 1), 1, 1], ["parry", "Parry", Vector2(3, 1), 1, 2], ["whirl", "Whirlwind", Vector2(1, 2), 2, 1],
		["bulwark", "Bulwark", Vector2(3, 2), 2, 1], ["master", "Weapon Master", Vector2(2, 3), 3, 1]]
	for entry in tree:
		var node := skills.add(GraphNodeView.make(StringName(entry[0]), entry[1], entry[2], entry[3], entry[4]))
		node.description = "A made-up skill. Costs %d point%s." % [entry[3], "" if entry[3] == 1 else "s"]
	for link in [["strike", "cleave"], ["strike", "lunge"], ["guard", "parry"], ["cleave", "whirl"], ["lunge", "whirl"],
			["parry", "bulwark"], ["whirl", "master"], ["bulwark", "master"]]:
		skills.link(StringName(link[0]), StringName(link[1]))


# A drawn icon: a rounded square, or a round one for potions and gems, with a highlight.
func _icon(color: Color, round_shape: bool) -> ImageTexture:
	var size := 48
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var centre := Vector2(size, size) / 2.0
	for y in size:
		for x in size:
			var point := Vector2(x + 0.5, y + 0.5)
			var inside := point.distance_to(centre) < size * 0.4 if round_shape else maxf(absf(point.x - centre.x), absf(point.y - centre.y)) < size * 0.36
			if inside:
				var light := clampf(1.2 - point.distance_to(centre + Vector2(-6, -6)) / size, 0.0, 1.0)
				image.set_pixel(x, y, color.lerp(Color.WHITE, light * 0.45))
	return ImageTexture.create_from_image(image)


func _build_hud() -> void:
	var regions := UIManager.hud().regions
	var hint := Label.new()
	hint.text = "The UI tester: design a skin in the Skin editor; the Widgets window opens the demos. Escape: the pause menu."
	regions.add(hint, ScreenRegions.Region.TOP)
	_state = Label.new()
	_state.theme_type_variation = UISkin.MONO
	regions.add(_state, ScreenRegions.Region.TOP)
	health = StatBar.new()
	health.max_value = 120.0
	health.value = 96.0
	regions.add(health, ScreenRegions.Region.BOTTOM_LEFT, 0)
	mana = StatBar.new()
	mana.max_value = 80.0
	mana.value = 55.0
	mana.fill_color = Color(0.25, 0.45, 0.95)
	mana.low_color = Color(0.5, 0.35, 0.9)
	regions.add(mana, ScreenRegions.Region.BOTTOM_LEFT, 1)
	_notice = Label.new()
	_notice.theme_type_variation = UISkin.SMALL
	regions.add(_notice, ScreenRegions.Region.BOTTOM_RIGHT)
	var bar := ItemGrid.new()
	bar.columns = 8
	bar.slot_size = 48.0
	bar.custom_minimum_size = Vector2(8 * 52, 50)
	bar.bind(hotbar)
	regions.add(bar, ScreenRegions.Region.BOTTOM)


# Opens (or closes) one of the demo windows.
func _open_demo(demo: String) -> void:
	var screen_name := StringName("ui_sample_" + demo)
	if UIManager.close(screen_name):
		return
	var window := UIWindow.new()
	match demo:
		"inventory", "stash":
			var inventory := backpack if demo == "inventory" else stash
			window.title = inventory.title
			window.default_size = Vector2(520, 340) if demo == "inventory" else Vector2(520, 420)
			window.placement = UIWindow.Placement.CENTER if demo == "inventory" else UIWindow.Placement.BOTTOM_RIGHT
			var grid := ItemGrid.new()
			grid.columns = 8
			grid.bind(inventory)
			window.add_child(grid)
		"quests":
			window.title = "Quests"
			window.default_size = Vector2(360, 360)
			window.placement = UIWindow.Placement.LEFT
			var list := ListView.new()
			var quests: Array = []
			for i in 500:
				quests.append("%s %d: %s" % [["Find", "Deliver", "Defeat", "Escort", "Gather"][i % 5], i + 1, ["the lost ring", "the letter", "the wolf king", "the merchant", "ten herbs"][i % 5]])
			list.set_items(quests)
			list.item_selected.connect(func(index: int) -> void: _say("Quest picked: " + quests[index]))
			window.add_child(list)
		"skills":
			window.title = "Skills"
			window.default_size = Vector2(520, 440)
			var column := VBoxContainer.new()
			var points := Label.new()
			points.text = "Points: %d" % skills.points
			skills.changed.connect(func(_what: StringName) -> void: points.text = "Points: %d" % skills.points)
			column.add_child(points)
			var view := NodeGraphView.new()
			view.bind(skills)
			column.add_child(view)
			window.add_child(column)
		_:
			window.queue_free()
			return
	UIManager.open_screen(window, null, screen_name)


# What the made-up game does with item actions: a use spends one, a drop clears the slot.
func _on_item_action(index: int, action: String, inventory: InventoryViewModel) -> void:
	var held := inventory.item(index)
	if held == null:
		return
	match action:
		"Use":
			held.count -= 1
			if held.id == &"potion":
				health.value += 25.0
			elif held.id == &"mana":
				mana.value += 25.0
			if held.count <= 0:
				inventory.set_item(index, null)
			else:
				inventory.refresh(index)
			_say("Used %s." % held.name)
		"Drop":
			inventory.set_item(index, null)
			_say("Dropped %s." % held.name)


func _say(text: String) -> void:
	_notice.text = text
