# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## An inventory as the UI sees it: a row of slots, each empty or holding an [ItemView], and what the UI may ask (move an item, use one).
## [ItemGrid]s show it; dragging between grids, even between inventories, asks [method move].
##
## The defaults work on their own (moving swaps, same items merge into stacks), so a sample needs no game code. A game's adapter
## extends it: [method can_move] and [method move] call the game's inventory and then update the slots, and [signal action_requested]
## carries "Use", "Drop" and the rest to the game.
class_name InventoryViewModel
extends UIViewModel

## One slot changed (its item, count or cooldown).
signal slot_changed(index: int)
## The player picked an action on an item ([method actions]): the game does it.
signal action_requested(index: int, action: String)

## Its title, for the window showing it.
var title := "Inventory"
## Its slots: an [ItemView], or null for an empty one.
var slots: Array[ItemView] = []


## An inventory of [param slot_count] empty slots.
static func make(slot_count: int, inventory_title := "Inventory") -> InventoryViewModel:
	var inventory := InventoryViewModel.new()
	inventory.title = inventory_title
	inventory.slots.resize(slot_count)
	return inventory


## How many slots it has.
func size() -> int:
	return slots.size()


## The item in slot [param index], or null.
func item(index: int) -> ItemView:
	return slots[index] if index >= 0 and index < slots.size() else null


## Puts [param new_item] (or null) in slot [param index], and says so.
func set_item(index: int, new_item: ItemView) -> void:
	slots[index] = new_item
	slot_changed.emit(index)


## Says slot [param index] changed in place (a count or a cooldown).
func refresh(index: int) -> void:
	slot_changed.emit(index)


## The first empty slot, or -1.
func first_empty() -> int:
	return slots.find(null)


## Whether the item in [param from]'s slot [param from_index] may go to this inventory's slot [param to_index]. Overridden by a game
## (an equipment slot only takes armour, say). The default: anything goes.
func can_move(from: InventoryViewModel, from_index: int, to_index: int) -> bool:
	return from.item(from_index) != null and (from != self or from_index != to_index)


## Moves the item in [param from]'s slot [param from_index] into this inventory's slot [param to_index]: onto an empty slot, it moves;
## onto the same kind of item, the stacks merge (what doesn't fit stays behind); onto anything else, the two swap. True if anything
## moved. A game overrides it to ask its own inventory first.
func move(from: InventoryViewModel, from_index: int, to_index: int) -> bool:
	if not can_move(from, from_index, to_index):
		return false
	var moving := from.item(from_index)
	var target := item(to_index)
	if target and target.id == moving.id and target.max_stack > 1:
		var room := target.max_stack - target.count
		if room <= 0:
			return false
		var taken := mini(room, moving.count)
		target.count += taken
		moving.count -= taken
		refresh(to_index)
		if moving.count <= 0:
			from.set_item(from_index, null)
		else:
			from.refresh(from_index)
		return true
	from.set_item(from_index, target)
	set_item(to_index, moving)
	return true


## The actions offered for the item in slot [param index], in order: the right-click menu's items. The first is what a double-click
## does. Overridden by a game. The default: Use and Drop.
func actions(index: int) -> PackedStringArray:
	return PackedStringArray(["Use", "Drop"]) if item(index) else PackedStringArray()


## Asks for [param action] on slot [param index]: emits [signal action_requested] for the game.
func request_action(index: int, action: String) -> void:
	action_requested.emit(index, action)
