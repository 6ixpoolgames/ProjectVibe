# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The UI's look: fonts, sizes, colours and panel styles, as dials, turned into the [Theme] every screen is drawn with. Swapping the
## skin restyles every screen; no screen sets its own colours or fonts.
##
## A game's skin is a copy of the base skin with the dials it wants changed, or it sets [member theme_overrides]: a hand-made theme
## (painted nine-slice frames, its own button styles) laid over the theme built from the dials, so it only needs what it changes.
## [br][br]
## Font roles are theme type variations: a label picks one with [code]theme_type_variation = &"Small"[/code] (or
## [constant HEADING], [constant MONO]); a plain label is [code]Body[/code], the default.
class_name UISkin
extends Resource

## The type variations, by role.
const SMALL := &"Small"
const HEADING := &"Heading"
const MONO := &"Mono"
## The backdrop behind a menu: a [Panel] with this variation darkens the game under it.
const DIM := &"Dim"
## The readable font players may choose instead of the skin's ([member UIPlayerSettings.font]).
const READABLE_FONT_PATH := "res://assets/fonts/atkinson_hyperlegible/AtkinsonHyperlegible-Regular.ttf"
## The monospaced font the base skin uses for numbers and tables.
const MONO_FONT_PATH := "res://assets/fonts/jetbrains_mono/JetBrainsMono-Regular.ttf"

## How corners are cut: rounded arcs, or straight bevels (chamfers, a harder, more technical look). A [member corner_radius] of 0
## gives square corners either way.
enum CornerStyle { ROUNDED, BEVELLED }

@export_group("Fonts")
## The font for text. Empty: Godot's default. [UIFonts] lists the ones the base ships with.
@export var body_font: Font
## The font for headings and window titles. Empty: the text font.
@export var heading_font: Font
## The font for numbers and tables. Empty: JetBrains Mono.
@export var mono_font: Font
## Body text's size, at 1280 × 720 and a UI scale of 1.
@export_range(8, 64, 1) var body_size := 18
## Small text: notes, hints, secondary numbers.
@export_range(8, 64, 1) var small_size := 14
## Headings: window and menu titles.
@export_range(8, 96, 1) var heading_size := 26
## Numbers and tables.
@export_range(8, 64, 1) var mono_size := 16

@export_group("Colours")
## Text.
@export var text_color := Color(0.92, 0.93, 0.95)
## Text that matters less: hints, disabled items.
@export var muted_text_color := Color(0.62, 0.65, 0.7)
## Panels and windows.
@export var panel_color := Color(0.09, 0.1, 0.12, 0.94)
## The backdrop that darkens the game behind a menu.
@export var dim_color := Color(0.0, 0.0, 0.0, 0.5)
## Buttons at rest.
@export var button_color := Color(0.18, 0.2, 0.24)
## Buttons under the pointer or focused, and other highlights.
@export var accent_color := Color(0.36, 0.55, 0.85)

@export_group("Shapes")
## How big panels' and buttons' corners are, in pixels: rounded or bevelled by [member corner_style]. 0 is square.
@export_range(0, 32, 1) var corner_radius := 2
## Rounded arcs or straight bevels.
@export var corner_style := CornerStyle.ROUNDED
## The line around panels and windows, in pixels. 0: none.
@export_range(0, 8, 1) var border_width := 1
## The line around buttons, in pixels. 0: none.
@export_range(0, 8, 1) var button_border_width := 0
## The border's colour.
@export var border_color := Color(0.3, 0.33, 0.38)
## Slants buttons sideways, for an angular, action-game look (0.2 is a clear slant). 0: upright.
@export_range(-0.5, 0.5, 0.01) var button_skew := 0.0
## A shadow under panels and windows, in pixels. 0: none.
@export_range(0, 32, 1) var shadow_size := 0
## The shadow's colour.
@export var shadow_color := Color(0, 0, 0, 0.45)
## Space inside panels, in pixels.
@export_range(0, 64, 1) var panel_margin := 14
## Space inside buttons, in pixels (left and right; half of it above and below).
@export_range(0, 64, 1) var button_padding := 12

@export_group("Overrides")
## A hand-made theme laid over the one built from these dials: whatever it defines wins. For art (nine-slice frames) and anything
## the dials don't cover.
@export var theme_overrides: Theme

# The opacity the theme being built uses for backgrounds.
var _opacity := 1.0


## The theme for this skin. [param use_readable_font] swaps the text font for Atkinson Hyperlegible, and [param panel_opacity]
## scales how solid panels, windows and tooltips are (both player settings). Text and buttons stay solid.
func build_theme(use_readable_font := false, panel_opacity := 1.0) -> Theme:
	_opacity = panel_opacity
	var theme := Theme.new()
	var body: Font = load(READABLE_FONT_PATH) if use_readable_font else body_font
	if body:
		theme.default_font = body
	theme.default_font_size = body_size
	var mono: Font = mono_font if mono_font else load(MONO_FONT_PATH)

	for type in [&"Label", &"Button", &"CheckBox", &"CheckButton", &"OptionButton", &"MenuButton", &"LineEdit", &"PopupMenu",
			&"TabBar", &"ItemList", &"Tree", &"RichTextLabel"]:
		theme.set_color(&"font_color", type, text_color)
	for type in [&"Button", &"OptionButton", &"MenuButton", &"CheckBox", &"CheckButton"]:
		theme.set_color(&"font_hover_color", type, text_color)
		theme.set_color(&"font_pressed_color", type, text_color)
		theme.set_color(&"font_focus_color", type, text_color)
		theme.set_color(&"font_disabled_color", type, muted_text_color)
	theme.set_color(&"default_color", &"RichTextLabel", text_color)

	theme.set_type_variation(SMALL, &"Label")
	theme.set_font_size(&"font_size", SMALL, small_size)
	theme.set_color(&"font_color", SMALL, muted_text_color)
	theme.set_type_variation(HEADING, &"Label")
	theme.set_font_size(&"font_size", HEADING, heading_size)
	if heading_font:
		theme.set_font(&"font", HEADING, heading_font)
	theme.set_type_variation(MONO, &"Label")
	theme.set_font(&"font", MONO, mono)
	theme.set_font_size(&"font_size", MONO, mono_size)

	var panel := _panel_box(panel_color, panel_margin, panel_margin)
	theme.set_stylebox(&"panel", &"PanelContainer", panel)
	theme.set_stylebox(&"panel", &"Panel", panel)
	theme.set_stylebox(&"panel", &"PopupMenu", _panel_box(panel_color, 6, 6))
	theme.set_type_variation(DIM, &"Panel")
	var dim := StyleBoxFlat.new()
	dim.bg_color = dim_color
	theme.set_stylebox(&"panel", DIM, dim)
	var normal := _button_box(button_color)
	var hover := _button_box(button_color.lerp(accent_color, 0.45))
	var pressed := _button_box(accent_color)
	var disabled := _button_box(button_color.darkened(0.35))
	var focus := _button_box(Color.TRANSPARENT)
	focus.draw_center = false
	focus.border_color = accent_color
	focus.set_border_width_all(2)
	for type in [&"Button", &"OptionButton", &"MenuButton"]:
		theme.set_stylebox(&"normal", type, normal)
		theme.set_stylebox(&"hover", type, hover)
		theme.set_stylebox(&"pressed", type, pressed)
		theme.set_stylebox(&"disabled", type, disabled)
		theme.set_stylebox(&"focus", type, focus)
	# Toggles draw their own switch or box: no button background (a custom theme would otherwise give them Button's), just a light
	# highlight under the pointer and the focus line.
	var none := StyleBoxEmpty.new()
	var highlight := _box(accent_color, 4, 2)
	highlight.bg_color.a = 0.15
	for type in [&"CheckBox", &"CheckButton"]:
		theme.set_stylebox(&"normal", type, none)
		theme.set_stylebox(&"pressed", type, none)
		theme.set_stylebox(&"disabled", type, none)
		theme.set_stylebox(&"hover", type, highlight)
		theme.set_stylebox(&"hover_pressed", type, highlight)
		theme.set_stylebox(&"focus", type, focus)
	# A colour swatch stays upright however buttons slant.
	for state in [&"normal", &"hover", &"pressed", &"disabled"]:
		var upright := (theme.get_stylebox(state, &"Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
		upright.skew = Vector2.ZERO
		theme.set_stylebox(state, &"ColorPickerButton", upright)
	# Text fields: a sunken box, its border lit when typing.
	var field := _box(panel_color.darkened(0.35), 8, 4)
	field.border_color = border_color
	field.set_border_width_all(maxi(border_width, 1))
	var field_focus := field.duplicate() as StyleBoxFlat
	field_focus.border_color = accent_color
	theme.set_stylebox(&"normal", &"LineEdit", field)
	theme.set_stylebox(&"focus", &"LineEdit", field_focus)
	theme.set_stylebox(&"read_only", &"LineEdit", field)
	theme.set_color(&"font_placeholder_color", &"LineEdit", muted_text_color)
	# Tabs: the chosen tab like a button in the accent, the others quiet; the page area itself plain.
	var tab_selected := _box(button_color.lerp(accent_color, 0.25), button_padding, button_padding / 3)
	tab_selected.border_color = accent_color
	tab_selected.border_width_bottom = 2
	var tab_other := _box(button_color.darkened(0.25), button_padding, button_padding / 3)
	var tab_hover := _box(button_color, button_padding, button_padding / 3)
	for type in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", type, tab_selected)
		theme.set_stylebox(&"tab_unselected", type, tab_other)
		theme.set_stylebox(&"tab_hovered", type, tab_hover)
		theme.set_color(&"font_selected_color", type, text_color)
		theme.set_color(&"font_unselected_color", type, muted_text_color)
		theme.set_color(&"font_hovered_color", type, text_color)
	theme.set_stylebox(&"panel", &"TabContainer", StyleBoxEmpty.new())
	theme.set_color(&"font_hover_color", &"PopupMenu", text_color)
	theme.set_stylebox(&"hover", &"PopupMenu", _box(accent_color, 6, 3))

	# Windows (UIWindow): a framed panel, its title, a small close button, a resize grip.
	theme.set_type_variation(UIWindow.FRAME, &"PanelContainer")
	theme.set_stylebox(&"panel", UIWindow.FRAME, _panel_box(panel_color, panel_margin, panel_margin))
	theme.set_type_variation(UIWindow.TITLE, &"Label")
	theme.set_font_size(&"font_size", UIWindow.TITLE, roundi(lerpf(body_size, heading_size, 0.35)))
	if heading_font:
		theme.set_font(&"font", UIWindow.TITLE, heading_font)
	theme.set_type_variation(UIWindow.CLOSE_BUTTON, &"Button")
	for state in [&"normal", &"hover", &"pressed"]:
		var box := (theme.get_stylebox(state, &"Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
		box.content_margin_left = button_padding / 2
		box.content_margin_right = button_padding / 2
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		box.skew = Vector2.ZERO
		theme.set_stylebox(state, UIWindow.CLOSE_BUTTON, box)
	theme.set_type_variation(UIWindow.GRIP, &"Panel")
	var grip := StyleBoxFlat.new()
	grip.bg_color = muted_text_color
	grip.bg_color.a = 0.5
	grip.corner_radius_bottom_right = corner_radius
	theme.set_stylebox(&"panel", UIWindow.GRIP, grip)

	# Tooltips: Godot's own, styled as a small panel.
	var tooltip := _panel_box(panel_color.lightened(0.08), 10, 6)
	tooltip.bg_color.a = 0.97 * _opacity
	tooltip.border_color = accent_color
	tooltip.set_border_width_all(maxi(border_width, 1))
	theme.set_stylebox(&"panel", &"TooltipPanel", tooltip)
	theme.set_color(&"font_color", &"TooltipLabel", text_color)
	theme.set_font_size(&"font_size", &"TooltipLabel", small_size)

	if theme_overrides:
		theme.merge_with(theme_overrides)
	return theme


# A panel's background: the player's panel opacity, the border, the shadow.
func _panel_box(color: Color, horizontal: int, vertical: int) -> StyleBoxFlat:
	var box := _box(color, horizontal, vertical, true)
	box.border_color = border_color
	box.border_color.a *= _opacity
	box.set_border_width_all(border_width)
	box.shadow_size = shadow_size
	box.shadow_color = shadow_color
	box.shadow_color.a *= _opacity
	return box


# A button's background: solid (buttons ignore the panel opacity, so they stay easy to see), with its border and slant.
func _button_box(color: Color) -> StyleBoxFlat:
	var box := _box(color, button_padding, button_padding / 2)
	box.border_color = border_color.lerp(accent_color, 0.35)
	box.set_border_width_all(button_border_width)
	box.skew = Vector2(button_skew, 0.0)
	return box


# A background box with the skin's corners. [param see_through]: it takes the player's panel opacity.
func _box(color: Color, horizontal: int, vertical: int, see_through := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	if see_through:
		box.bg_color.a *= _opacity
	box.set_corner_radius_all(corner_radius)
	# One segment per corner draws a straight bevel; the default draws an arc.
	box.corner_detail = 1 if corner_style == CornerStyle.BEVELLED else 8
	box.content_margin_left = horizontal
	box.content_margin_right = horizontal
	box.content_margin_top = vertical
	box.content_margin_bottom = vertical
	return box
