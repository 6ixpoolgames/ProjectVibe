# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for UI framework step 5 (docs/ui/UI_V0_PROPOSAL.md 4.5): view
# models (an inventory's moves: onto empty slots, swaps, stacks merging with what doesn't fit left behind, refusals; actions), item
# slots (drag and drop through their own methods, tooltips, the right-click menu, double-click), the item grid building only the
# slots in view and rebinding as it scrolls, and the list view doing the same for a thousand rows.
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/ui/tests/ui_inventory_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- UI inventory self-test ---")
	UIManager.apply_preset(null)
	_test_moves()
	await _test_slots()
	await _test_grid()
	await _test_list()
	await get_tree().process_frame
	await get_tree().process_frame
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _potions(count: int) -> ItemView:
	return ItemView.make(&"potion", "Potion", null, count, 20, 1)


func _test_moves() -> void:
	var bag := InventoryViewModel.make(6, "Bag")
	var chest := InventoryViewModel.make(4, "Chest")
	var sword := ItemView.make(&"sword", "Sword", null, 1, 1, 2)
	bag.set_item(0, sword)
	bag.set_item(1, _potions(15))
	chest.set_item(0, _potions(10))
	var changes: Array[int] = []
	bag.slot_changed.connect(func(index: int) -> void: changes.append(index))
	_check(bag.move(bag, 0, 3) and bag.item(3) == sword and bag.item(0) == null, "an item moves onto an empty slot")
	_check(changes.has(0) and changes.has(3), "and both slots say they changed")
	_check(not bag.move(bag, 3, 3), "moving onto itself does nothing")
	_check(not bag.move(bag, 5, 2), "an empty slot has nothing to move")
	_check(chest.move(bag, 1, 0) and chest.item(0).count == 20 and bag.item(1).count == 5, "potions merge into another inventory's stack, up to 20; the rest stays")
	_check(not chest.move(bag, 1, 0), "a full stack takes no more")
	_check(bag.move(chest, 0, 3) and bag.item(3).id == &"potion" and chest.item(0).id == &"sword", "different items swap, across inventories")
	bag.item(3).count = 18
	_check(bag.move(bag, 1, 3) and bag.item(3).count == 20 and bag.item(1).count == 3, "merging a stack that doesn't all fit leaves the rest")
	_check_equal(bag.first_empty(), 0, "the first empty slot")
	_check_equal(bag.actions(3), PackedStringArray(["Use", "Drop"]), "the default actions")
	var asked: Array = []
	bag.action_requested.connect(func(index: int, action: String) -> void: asked.append([index, action]))
	bag.request_action(3, "Drop")
	_check_equal(asked, [[3, "Drop"]], "an action goes to the game as a request")


func _test_slots() -> void:
	var bag := InventoryViewModel.make(4)
	var gem := ItemView.make(&"gem", "Ruby", null, 3, 10, 3)
	gem.description = "A deep red stone."
	gem.stats = {"Value": "120"}
	bag.set_item(0, gem)
	var holder := Control.new()
	add_child(holder)
	var from := ItemSlot.new()
	var to := ItemSlot.new()
	holder.add_child(from)
	holder.add_child(to)
	from.bind(bag, 0)
	to.bind(bag, 2)
	await get_tree().process_frame
	var tip := UITooltipData.of(from)
	_check(tip != null and tip.title == "Ruby" and tip.stats.has("Value") and tip.footer == "3 / 10", "a slot's tooltip comes from its item, with the stack")
	_check(tip.accent == UIManager.preset.skin_in_use().rarity_color(3), "titled in its rarity's colour")
	_check(UITooltipData.of(to) == null, "an empty slot has none")
	var data: Variant = from.drag_data()
	_check(data is Dictionary and data["index"] == 0, "dragging a slot carries its inventory and index")
	_check(to._can_drop_data(Vector2.ZERO, data), "another slot accepts it")
	_check(not to._can_drop_data(Vector2.ZERO, "not a slot"), "but not anything else")
	to._drop_data(Vector2.ZERO, data)
	_check(bag.item(2) == gem and bag.item(0) == null, "dropping moves the item")
	_check(UITooltipData.of(to) != null and UITooltipData.of(from) == null, "and the tooltips follow")
	_check(from.drag_data() == null, "an empty slot can't be dragged")
	var asked: Array[String] = []
	bag.action_requested.connect(func(_index: int, action: String) -> void: asked.append(action))
	var double := InputEventMouseButton.new()
	double.button_index = MOUSE_BUTTON_LEFT
	double.pressed = true
	double.double_click = true
	to._gui_input(double)
	_check_equal(asked, ["Use"] as Array[String], "a double-click does the first action")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	to._gui_input(right)
	var menu: PopupMenu = null
	for child in UIManager.layer_node(UILayers.Layer.POPUPS).get_child(0).get_children():
		if child is PopupMenu:
			menu = child
	_check(menu != null and menu.item_count == 2, "a right-click opens the actions menu")
	if menu:
		menu.index_pressed.emit(1)
		_check_equal(asked, ["Use", "Drop"] as Array[String], "and picking one asks for it")
		menu.hide()
	holder.queue_free()


func _test_grid() -> void:
	var stash := InventoryViewModel.make(500, "Stash")
	for i in 500:
		if i % 3 == 0:
			stash.set_item(i, ItemView.make(StringName("thing_%d" % i), "Thing %d" % i))
	var grid := ItemGrid.new()
	grid.columns = 10
	grid.slot_size = 40.0
	grid.size = Vector2(440, 300)
	add_child(grid)
	grid.bind(stash)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(grid.slot_node_count() < 120, "a 500-slot stash builds only the slots in view (%d)" % grid.slot_node_count())
	_check(grid.slot_node(0) != null and grid.slot_node(0).item().name == "Thing 0", "the first slots are shown")
	_check(grid.slot_node(480) == null, "the far end isn't built")
	var before := grid.slot_node_count()
	grid.scroll_to_slot(480)
	await get_tree().process_frame
	_check(grid.slot_node(480) != null and grid.slot_node(480).index == 480, "scrolling there binds slots to it")
	_check(grid.slot_node(0) == null, "and lets the top go")
	_check(grid.slot_node_count() <= before + 20, "reusing slot nodes rather than adding more (%d, was %d)" % [grid.slot_node_count(), before])
	stash.set_item(480, ItemView.make(&"new", "Fresh"))
	_check(grid.slot_node(480).item().name == "Fresh", "a changed slot shows its new item")
	grid.queue_free()


func _test_list() -> void:
	var list := ListView.new()
	list.size = Vector2(300, 300)
	add_child(list)
	var entries: Array = []
	for i in 1000:
		entries.append("Quest %d" % i)
	list.set_items(entries)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(list.row_node_count() < 30, "a thousand entries build only the rows in view (%d)" % list.row_node_count())
	_check((list.row_node(0) as Label).text == "Quest 0", "rows show their entries")
	var picked: Array[int] = []
	list.item_selected.connect(func(index: int) -> void: picked.append(index))
	list.select(900)
	await get_tree().process_frame
	_check(picked == ([900] as Array[int]) and list.row_node(900) != null, "selecting a far entry scrolls it into view")
	_check((list.row_node(900) as Label).text == "Quest 900", "showing the right entry")
	list.fill_row = func(row: Control, entry: Variant, index: int) -> void: (row as Label).text = "#%d %s" % [index, entry]
	list.refresh()
	_check((list.row_node(900) as Label).text == "#900 Quest 900", "a custom fill shows rows its way")
	list.queue_free()
