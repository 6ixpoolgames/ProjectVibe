# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A graph on a canvas the player pans and zooms: a skill tree, a tech tree, a map. Nodes are buttons styled by their state (the skin's
## [constant UISkin.GRAPH_NODE_LOCKED], [constant UISkin.GRAPH_NODE_AVAILABLE] and [constant UISkin.GRAPH_NODE_TAKEN]) with rich
## tooltips; links are drawn between them, lit once the node they lead from is started. Clicking an available node takes it.
##
## Drag empty space to pan (left or middle button); the wheel zooms around the pointer. [method fit_view] frames the whole graph.
class_name NodeGraphView
extends Control

## A node was clicked (whether or not it could be taken).
signal node_pressed(id: StringName)

## The gap between grid cells, in pixels at zoom 1: a node at (2, 1) sits 2 cells across and 1 down.
@export var cell_size := Vector2(140, 90)
## A node's size, in pixels at zoom 1.
@export var node_size := Vector2(112, 52)
## Nodes show their titles (and ranks). Off: icons only, the title in the tooltip.
@export var show_titles := true
## A lit link's width, in pixels at zoom 1 (an unlit one is two thirds of it).
@export var link_width := 3.0
## How far out and in the player can zoom.
@export var min_zoom := 0.4
@export var max_zoom := 2.5

## The graph it shows.
var graph: GraphViewModel
## The zoom: 1 is the cell size as set.
var zoom := 1.0

var _world: Control
var _buttons := {}
var _panning := false
# Until the player pans or zooms, the view keeps the whole graph framed as its size changes (a window opening, a resize).
var _auto_fit := true


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(200, 160)
	_world = Control.new()
	_world.name = "World"
	_world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_world.draw.connect(_draw_links)
	add_child(_world)
	resized.connect(func() -> void:
		if _auto_fit:
			fit_view())


## Shows [param shown_graph], following its changes, and frames it.
func bind(shown_graph: GraphViewModel) -> void:
	if graph:
		graph.node_changed.disconnect(_on_node_changed)
		graph.changed.disconnect(_on_changed)
	graph = shown_graph
	graph.node_changed.connect(_on_node_changed)
	graph.changed.connect(_on_changed)
	_build()
	fit_view.call_deferred()


## The button showing node [param id], or null.
func button_for(id: StringName) -> Button:
	return _buttons.get(id)


## Zooms to [param new_zoom] (within the limits), keeping the point [param around] (in this view's coordinates) where it is.
func set_zoom(new_zoom: float, around := Vector2(-1, -1)) -> void:
	_auto_fit = false
	var pivot := around if around.x >= 0.0 else size / 2.0
	var before := (pivot - _world.position) / zoom
	zoom = clampf(new_zoom, min_zoom, max_zoom)
	_world.scale = Vector2(zoom, zoom)
	_world.position = pivot - before * zoom


## Moves the graph by [param offset] pixels.
func pan(offset: Vector2) -> void:
	_auto_fit = false
	_world.position += offset


## Where the graph's point [param at] (in its pixels at zoom 1) shows in this view.
func to_view(at: Vector2) -> Vector2:
	return _world.position + at * zoom


## Zooms and pans so the whole graph fits, centred; it keeps doing so as the view's size changes, until the player pans or zooms.
func fit_view() -> void:
	_auto_fit = true
	if graph == null or graph.nodes.is_empty() or size.x <= 0.0:
		return
	var bounds := _bounds()
	var fit := minf(size.x / (bounds.size.x + node_size.x), size.y / (bounds.size.y + node_size.y)) * 0.9
	zoom = clampf(fit, min_zoom, 1.0)
	_world.scale = Vector2(zoom, zoom)
	_world.position = size / 2.0 - bounds.get_center() * zoom


func _bounds() -> Rect2:
	var bounds := Rect2(_place(graph.nodes[0]), node_size)
	for node in graph.nodes:
		bounds = bounds.merge(Rect2(_place(node), node_size))
	return bounds


func _place(node: GraphNodeView) -> Vector2:
	return node.position * cell_size


func _build() -> void:
	for button in _buttons.values():
		button.queue_free()
	_buttons.clear()
	for node in graph.nodes:
		var button := Button.new()
		button.name = String(node.id)
		button.position = _place(node)
		button.size = node_size
		button.custom_minimum_size = node_size
		button.icon = node.icon
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if show_titles else HORIZONTAL_ALIGNMENT_CENTER
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.pressed.connect(_on_pressed.bind(node.id))
		_world.add_child(button)
		_buttons[node.id] = button
	_refresh_all()


func _refresh_all() -> void:
	for node in graph.nodes:
		_refresh(node)
	_world.queue_redraw()


func _refresh(node: GraphNodeView) -> void:
	var button: Button = _buttons.get(node.id)
	if button == null:
		return
	var state := graph.state(node.id)
	button.icon = node.locked_icon if state == GraphViewModel.NodeState.LOCKED and node.locked_icon else node.icon
	var variation: StringName = [UISkin.GRAPH_NODE_LOCKED, UISkin.GRAPH_NODE_AVAILABLE, UISkin.GRAPH_NODE_TAKEN][state]
	button.theme_type_variation = StringName(String(variation) + String(node.style)) if node.style != &"" else variation
	button.text = "" if not show_titles else (node.title if node.max_rank <= 1 else "%s %d/%d" % [node.title, node.rank, node.max_rank])
	var tooltip := UITooltipData.make(node.title, node.description, node.stats.duplicate())
	tooltip.icon = node.icon
	var needs := PackedStringArray()
	for needed in graph.requirements(node.id):
		var before := graph.node(needed)
		if before and not before.is_started():
			needs.append(before.title)
	tooltip.footer = ["Locked%s" % (": needs " + ", ".join(needs) if not needs.is_empty() else ": not enough points"),
		"Cost %d. Click to take." % node.cost, "Taken"][state]
	if node.max_rank > 1:
		tooltip.footer += "  (rank %d of %d)" % [node.rank, node.max_rank]
	UITooltipData.set_for(button, tooltip)


func _draw_links() -> void:
	if graph == null:
		return
	var skin := UIManager.preset.skin_in_use()
	var half := node_size / 2.0
	for each in graph.links:
		var from := graph.node(each[0])
		var to := graph.node(each[1])
		if from == null or to == null:
			continue
		var lit := from.is_started()
		var lit_color := to.link_color if to.link_color.a > 0.0 else skin.accent_color
		var color := lit_color if lit else Color(skin.muted_text_color, 0.45)
		_world.draw_line(_place(from) + half, _place(to) + half, color, link_width if lit else link_width * 0.66, true)


func _on_pressed(id: StringName) -> void:
	node_pressed.emit(id)
	if not graph.take(id):
		UIManager.play_sound(&"error")


func _on_node_changed(_id: StringName) -> void:
	# A rank taken can unlock the nodes after it, and points spent can lock others: refresh them all.
	_refresh_all()


func _on_changed(_what: StringName) -> void:
	_refresh_all()


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button:
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					set_zoom(zoom * 1.1, button.position)
					accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					set_zoom(zoom / 1.1, button.position)
					accept_event()
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				_panning = button.pressed
				accept_event()
	elif event is InputEventMouseMotion and _panning:
		pan((event as InputEventMouseMotion).relative)
		accept_event()
