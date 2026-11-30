# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## One node of a [GraphViewModel] as the UI shows it: a skill in a tree, a technology, a stop on a run's map. A game's adapter makes
## these from its own data.
class_name GraphNodeView
extends RefCounted

## Its id: links name nodes by it.
var id := &""
## Its name.
var title := ""
## Its picture.
var icon: Texture2D
## Where it sits, in grid cells ([member NodeGraphView.cell_size] apart): (0, 0) top left, x across, y down.
var position := Vector2.ZERO
## What taking a rank costs, in the graph's points.
var cost := 1
## Ranks taken so far, and the most there are. Taken once [member rank] reaches [member max_rank].
var rank := 0
var max_rank := 1
## What it does: BBCode.
var description := ""
## Stats as rows, name to value.
var stats: Dictionary[String, String] = {}
## A style name added to its state's skin variation (a branch's colour): "Red" draws it as [code]GraphNodeTakenRed[/code] and so
## on, which a skin or a hand-made theme defines. Empty: the plain state styles.
var style := &""
## The icon shown while it's locked (a padlock, say). Empty: its own icon.
var locked_icon: Texture2D
## The colour of a lit link leading to it. Transparent: the skin's accent.
var link_color := Color.TRANSPARENT


## A node made in code.
static func make(node_id: StringName, node_title: String, at: Vector2, node_cost := 1, ranks := 1) -> GraphNodeView:
	var node := GraphNodeView.new()
	node.id = node_id
	node.title = node_title
	node.position = at
	node.cost = node_cost
	node.max_rank = ranks
	return node


## Whether any rank is taken.
func is_started() -> bool:
	return rank > 0
