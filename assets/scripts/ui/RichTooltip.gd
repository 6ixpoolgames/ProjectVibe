# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The panel that shows a [UITooltipData]: [UIManagerSingleton] keeps one on the Popups layer and fills it as the pointer rests on a
## control that has one. Styled by the skin like Godot's own tooltips ([code]TooltipPanel[/code]).
class_name RichTooltip
extends PanelContainer

## The widest it grows, in pixels, before its body wraps.
const MAX_WIDTH := 340.0
## How far from the pointer it sits.
const OFFSET := Vector2(16, 18)

var _icon: TextureRect
var _title: Label
var _body: RichTextLabel
var _stats: GridContainer
var _footer: Label


func _init() -> void:
	name = "RichTooltip"
	theme_type_variation = &"TooltipPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rows)
	var top := HBoxContainer.new()
	rows.add_child(top)
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(32, 32)
	top.add_child(_icon)
	_title = Label.new()
	_title.theme_type_variation = UIWindow.TITLE
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_title)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.scroll_active = false
	_body.custom_minimum_size = Vector2(MAX_WIDTH - 40.0, 0)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(_body)
	_stats = GridContainer.new()
	_stats.columns = 2
	_stats.add_theme_constant_override(&"h_separation", 18)
	rows.add_child(_stats)
	_footer = Label.new()
	_footer.theme_type_variation = UISkin.SMALL
	_footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_footer.custom_minimum_size = Vector2(MAX_WIDTH - 40.0, 0)
	rows.add_child(_footer)


## Fills it from [param data] and shows it by [param pointer] (in the viewport's coordinates), kept on screen.
func show_for(data: UITooltipData, pointer: Vector2) -> void:
	_icon.texture = data.icon
	_icon.visible = data.icon != null
	_title.text = data.title
	_title.visible = not data.title.is_empty()
	if data.accent.a > 0.0:
		_title.add_theme_color_override(&"font_color", data.accent)
	else:
		_title.remove_theme_color_override(&"font_color")
	_body.text = data.body
	_body.visible = not data.body.is_empty()
	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	for stat in data.stats:
		var stat_name := Label.new()
		stat_name.text = stat
		stat_name.theme_type_variation = UISkin.SMALL
		_stats.add_child(stat_name)
		var value := Label.new()
		value.text = data.stats[stat]
		value.theme_type_variation = UISkin.MONO
		_stats.add_child(value)
	_stats.visible = not data.stats.is_empty()
	_footer.text = data.footer
	_footer.visible = not data.footer.is_empty()
	visible = true
	reset_size()
	place(pointer)


## Puts it by [param pointer], flipped to the other side where it would leave the screen.
func place(pointer: Vector2) -> void:
	var screen := get_viewport_rect()
	var at := pointer + OFFSET
	if at.x + size.x > screen.end.x:
		at.x = pointer.x - OFFSET.x - size.x
	if at.y + size.y > screen.end.y:
		at.y = pointer.y - OFFSET.y - size.y
	position = at.clamp(screen.position, (screen.end - size).max(screen.position))
