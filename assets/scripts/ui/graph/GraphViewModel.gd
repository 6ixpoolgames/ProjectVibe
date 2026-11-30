# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A graph as the UI sees it: nodes ([GraphNodeView]), links between them, and points to spend. A skill tree, a tech tree, a map.
## [NodeGraphView] shows it.
##
## The default rules suit a skill tree, so a sample needs no game code: a node is available once every node linked into it has a rank
## and there are points enough, and taking a rank spends its cost. A game's adapter extends it: [method state] and [method take] ask
## the game.
class_name GraphViewModel
extends UIViewModel

## What a node can be, for how it's drawn.
enum NodeState {
	LOCKED, ## Not yet: a node before it has no rank, or there aren't points enough.
	AVAILABLE, ## Can take a rank now.
	TAKEN, ## Every rank taken.
}

## A node changed (a rank taken): the view redraws it and those after it.
signal node_changed(id: StringName)

## Its title, for the window showing it.
var title := "Skills"
## The nodes.
var nodes: Array[GraphNodeView] = []
## The links, each [code][from id, to id][/code]: "to" needs "from" first.
var links: Array = []
## Points to spend.
var points := 0


## Adds a node.
func add(node: GraphNodeView) -> GraphNodeView:
	nodes.append(node)
	return node


## Links [param from] to [param to]: [param to] needs [param from] first.
func link(from: StringName, to: StringName) -> void:
	links.append([from, to])


## The node with id [param id], or null.
func node(id: StringName) -> GraphNodeView:
	for each in nodes:
		if each.id == id:
			return each
	return null


## The nodes linked into [param id]: what it needs first.
func requirements(id: StringName) -> Array[StringName]:
	var found: Array[StringName] = []
	for each in links:
		if each[1] == id:
			found.append(each[0])
	return found


## How the node is now. Overridden by a game; the default is the skill-tree rule above.
func state(id: StringName) -> NodeState:
	var each := node(id)
	if each == null:
		return NodeState.LOCKED
	if each.rank >= each.max_rank:
		return NodeState.TAKEN
	for needed in requirements(id):
		var before := node(needed)
		if before == null or not before.is_started():
			return NodeState.LOCKED
	return NodeState.AVAILABLE if points >= each.cost else NodeState.LOCKED


## Takes a rank of the node if it's available: spends its cost. True if it did. Overridden by a game to ask its own rules first.
func take(id: StringName) -> bool:
	if state(id) != NodeState.AVAILABLE:
		return false
	var each := node(id)
	points -= each.cost
	each.rank += 1
	node_changed.emit(id)
	notify(&"points")
	return true
