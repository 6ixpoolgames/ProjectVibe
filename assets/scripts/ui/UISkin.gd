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

@export_group("Fonts")
## The font for text. Empty: Godot's default.
@export var body_font: Font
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
## How round panels' and buttons' corners are, in pixels.
@export_range(0, 32, 1) var corner_radius := 6
## Space inside panels, in pixels.
@export_range(0, 64, 1) var panel_margin := 14
## Space inside buttons, in pixels (left and right; half of it above and below).
@export_range(0, 64, 1) var button_padding := 12

@export_group("Overrides")
## A hand-made theme laid over the one built from these dials: whatever it defines wins. For art (nine-slice frames) and anything
## the dials don't cover.
@export var theme_overrides: Theme


## The theme for this skin. [param use_readable_font] swaps the text font for Atkinson Hyperlegible (a player setting).
func build_theme(use_readable_font := false) -> Theme:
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
	theme.set_type_variation(MONO, &"Label")
	theme.set_font(&"font", MONO, mono)
	theme.set_font_size(&"font_size", MONO, mono_size)

	var panel := _box(panel_color, panel_margin, panel_margin)
	theme.set_stylebox(&"panel", &"PanelContainer", panel)
	theme.set_stylebox(&"panel", &"Panel", panel)
	theme.set_stylebox(&"panel", &"PopupMenu", _box(panel_color, 6, 6))
	theme.set_type_variation(DIM, &"Panel")
	var dim := StyleBoxFlat.new()
	dim.bg_color = dim_color
	theme.set_stylebox(&"panel", DIM, dim)
	var normal := _box(button_color, button_padding, button_padding / 2)
	var hover := _box(button_color.lerp(accent_color, 0.45), button_padding, button_padding / 2)
	var pressed := _box(accent_color, button_padding, button_padding / 2)
	var disabled := _box(button_color.darkened(0.35), button_padding, button_padding / 2)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = accent_color
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(corner_radius)
	for type in [&"Button", &"OptionButton", &"MenuButton"]:
		theme.set_stylebox(&"normal", type, normal)
		theme.set_stylebox(&"hover", type, hover)
		theme.set_stylebox(&"pressed", type, pressed)
		theme.set_stylebox(&"disabled", type, disabled)
		theme.set_stylebox(&"focus", type, focus)
	theme.set_color(&"font_hover_color", &"PopupMenu", text_color)
	theme.set_stylebox(&"hover", &"PopupMenu", _box(accent_color, 6, 3))

	if theme_overrides:
		theme.merge_with(theme_overrides)
	return theme


func _box(color: Color, horizontal: int, vertical: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner_radius)
	box.content_margin_left = horizontal
	box.content_margin_right = horizontal
	box.content_margin_top = vertical
	box.content_margin_bottom = vertical
	return box
