# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## One item as the UI shows it: name, icon, stack count, rarity, description, stats, a cooldown. Part of an [InventoryViewModel]; a
## game's adapter makes these from its own items. Nothing here is the game's item itself.
class_name ItemView
extends RefCounted

## What kind of item it is: stacks only merge with the same id.
var id := &""
## Its name.
var name := ""
## Its picture.
var icon: Texture2D
## How many are in this stack.
var count := 1
## The most a stack holds (1: it doesn't stack).
var max_stack := 1
## Its rarity, from 0 (common) up: picks its edge colour from the skin's [member UISkin.rarity_colors].
var rarity := 0
## A description: BBCode.
var description := ""
## Stats as rows, name to value ("Damage": "12-18").
var stats: Dictionary[String, String] = {}
## How much of its cooldown is left, from 0 (ready) to 1 (just used): drawn as a sweep over the slot.
var cooldown := 0.0
## Its cooldown's time left, in seconds: shown as a number in the slot ([member ItemSlot.cooldown_style] RING). 0: no number.
var cooldown_seconds := 0.0


## An item made in code.
static func make(item_id: StringName, item_name: String, item_icon: Texture2D = null, item_count := 1, item_max_stack := 1, item_rarity := 0) -> ItemView:
	var item := ItemView.new()
	item.id = item_id
	item.name = item_name
	item.icon = item_icon
	item.count = item_count
	item.max_stack = item_max_stack
	item.rarity = item_rarity
	return item


## Its rich tooltip: the name in its rarity's colour, the description, the stats, and how many if it stacks.
func tooltip(skin: UISkin = null) -> UITooltipData:
	var data := UITooltipData.make(name, description, stats.duplicate())
	data.icon = icon
	if max_stack > 1:
		data.footer = "%d / %d" % [count, max_stack]
	if skin:
		data.accent = skin.rarity_color(rarity)
	return data
