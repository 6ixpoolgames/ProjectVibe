# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A floating window inside the game's screen: a title bar to drag it by, a close button, an optional resize grip, and content that
## scrolls when it's bigger than the window. Several are open at
## once (inventory, character, skill tree); clicking one brings it to the front, and they always stay on screen.
##
## A window's scene is a [UIWindow] root with its content as children: the frame, title bar and grip are added around them when it
## opens, so no base scene has to be inherited. The skin styles them through type variations: [constant FRAME] (a [PanelContainer]),
## [constant TITLE] (a [Label]), [constant CLOSE_BUTTON] (a [Button]) and [constant GRIP] (a [Panel]).[br]
## It opens at [member placement], or where the player last left it ([member remember_placement]).
class_name UIWindow
extends UIScreen

## The skin's type variations for a window's parts (defined on [UISkin]).
const FRAME := UISkin.WINDOW_FRAME
const TITLE := UISkin.WINDOW_TITLE
const CLOSE_BUTTON := UISkin.WINDOW_CLOSE_BUTTON
const GRIP := UISkin.WINDOW_GRIP
## The resize grip's size, in pixels.
const GRIP_SIZE := 14.0

## Where a window first opens.
enum Placement { CENTER, LEFT, RIGHT, TOP_LEFT, TOP_RIGHT, BOTTOM_LEFT, BOTTOM_RIGHT }

## The title on its bar.
@export var title := "Window":
	set(value):
		title = value
		if _title_label:
			_title_label.text = value
## Its size when it first opens (and the smallest it starts at; its content may make it bigger).
@export var default_size := Vector2(360, 280)
## The smallest the player can resize it to.
@export var min_size := Vector2(200, 120)
## Where it first opens.
@export var placement := Placement.CENTER
## The gap kept between the window and the screen's edge when placed, in pixels.
@export var edge_margin := 24.0
## The player can drag it by its title bar.
@export var draggable := true
## The player can resize it from its corner.
@export var resizable := true
## It has a close button.
@export var closable := true
## It opens where the player last left it, and at that size, even between sessions.
@export var remember_placement := true

## The container its content was moved into: add content here in code.
var content: Control
## The scroll area around [member content]: scrollbars appear when the content is bigger than the window.
var scroll: ScrollContainer

var _title_label: Label
var _frame: PanelContainer
var _dragging := false
var _resizing := false
var _grab_offset := Vector2.ZERO


func _init() -> void:
	layer = UILayers.Layer.WINDOWS
	input_mode = InputMode.GAME_AND_UI


func _ready() -> void:
	_build_chrome()


func _enter_tree() -> void:
	get_viewport().size_changed.connect(keep_on_screen)


# A closed window is out of the tree before it's freed: it stops following the screen's size then.
func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(keep_on_screen)


## Called by [UIManagerSingleton] as it opens: placed, then kept on screen.
func _on_opened() -> void:
	size = default_size
	var remembered: Rect2 = UIManager.window_placement(screen_name) if remember_placement else Rect2()
	if remembered.size != Vector2.ZERO:
		position = remembered.position
		size = remembered.size
	else:
		position = _placed_position()
	keep_on_screen()


func _on_closed() -> void:
	_remember()


## Moves and shrinks it as needed so it's wholly on screen, never below [member min_size].
func keep_on_screen() -> void:
	var visible_rect := get_viewport().get_visible_rect()
	size = Vector2(clampf(size.x, min_size.x, visible_rect.size.x), clampf(size.y, min_size.y, visible_rect.size.y))
	position = position.clamp(visible_rect.position, visible_rect.end - size)


func _placed_position() -> Vector2:
	var screen := get_viewport().get_visible_rect()
	var free := screen.size - size
	var left := screen.position.x + edge_margin
	var right := screen.end.x - size.x - edge_margin
	var top := screen.position.y + edge_margin
	var bottom := screen.end.y - size.y - edge_margin
	var middle := screen.position + free / 2.0
	match placement:
		Placement.LEFT:
			return Vector2(left, middle.y)
		Placement.RIGHT:
			return Vector2(right, middle.y)
		Placement.TOP_LEFT:
			return Vector2(left, top)
		Placement.TOP_RIGHT:
			return Vector2(right, top)
		Placement.BOTTOM_LEFT:
			return Vector2(left, bottom)
		Placement.BOTTOM_RIGHT:
			return Vector2(right, bottom)
		_:
			return middle


func _remember() -> void:
	if remember_placement and screen_name != &"":
		UIManager.remember_window_placement(screen_name, Rect2(position, size))


# The frame, title bar, content area and grip, around the content the scene came with.
func _build_chrome() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var own_content := get_children()
	_frame = PanelContainer.new()
	_frame.name = "Frame"
	_frame.theme_type_variation = FRAME
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_frame)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	_frame.add_child(rows)
	var bar := HBoxContainer.new()
	bar.name = "TitleBar"
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.mouse_default_cursor_shape = Control.CURSOR_MOVE if draggable else Control.CURSOR_ARROW
	bar.gui_input.connect(_on_bar_input)
	rows.add_child(bar)
	_title_label = Label.new()
	_title_label.name = "Title"
	_title_label.theme_type_variation = TITLE
	_title_label.text = title
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_title_label)
	if closable:
		var close_button := Button.new()
		close_button.name = "Close"
		close_button.theme_type_variation = CLOSE_BUTTON
		close_button.text = "x"
		close_button.tooltip_text = "Close"
		close_button.focus_mode = Control.FOCUS_NONE
		close_button.pressed.connect(close)
		# Square, whatever its skin: as wide as the title bar makes it tall (painted close buttons would stretch otherwise).
		close_button.resized.connect(func() -> void:
			if not is_equal_approx(close_button.custom_minimum_size.x, close_button.size.y):
				close_button.custom_minimum_size.x = close_button.size.y)
		bar.add_child(close_button)
	# Content bigger than the window scrolls, either way as needed: a window can be resized smaller than what it shows.
	scroll = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(scroll)
	content = MarginContainer.new()
	content.name = "Content"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	for child in own_content:
		child.reparent(content, false)
	var overlay_scene := UIManager.preset.skin_in_use().window_overlay
	if overlay_scene:
		var overlay := overlay_scene.instantiate() as Control
		if overlay:
			overlay.name = "Overlay"
			overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
			overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(overlay)
	if resizable:
		var grip := Panel.new()
		grip.name = "Grip"
		grip.theme_type_variation = GRIP
		grip.custom_minimum_size = Vector2(GRIP_SIZE, GRIP_SIZE)
		grip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		grip.offset_left = -GRIP_SIZE
		grip.offset_top = -GRIP_SIZE
		grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
		grip.gui_input.connect(_on_grip_input)
		grip.tooltip_text = "Drag to resize"
		add_child(grip)


func _on_bar_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button and button.button_index == MOUSE_BUTTON_LEFT:
		_dragging = button.pressed and draggable
		_grab_offset = button.global_position - global_position
		if not button.pressed:
			_remember()
	elif event is InputEventMouseMotion and _dragging:
		global_position = (event as InputEventMouseMotion).global_position - _grab_offset
		keep_on_screen()


func _on_grip_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button and button.button_index == MOUSE_BUTTON_LEFT:
		_resizing = button.pressed
		if not button.pressed:
			_remember()
	elif event is InputEventMouseMotion and _resizing:
		size = ((event as InputEventMouseMotion).global_position - global_position).max(min_size)
		keep_on_screen()


# A click anywhere on a window brings it to the front: the topmost window under the pointer takes it. Watched here rather than in
# gui_input, since the window's own controls take the click first.
func _input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed or not is_visible_in_tree():
		return
	if not get_global_rect().has_point(button.global_position):
		return
	if UIManager.window_at(button.global_position) == self:
		UIManager.bring_to_front(self)
