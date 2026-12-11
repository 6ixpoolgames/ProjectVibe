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

## How much of a painted button frame's margin its focus ring keeps, from the outside in (0 to 1).
const RING_WIDTH := 0.5
## The glow round a focused painted button (unless the skin's glow follows the outline): its reach in pixels and its strength. The focus has
## to stand out from the panel round the button too, not just from the button at rest (guideline F2).
const FOCUS_GLOW_SIZE := 8.0
const FOCUS_GLOW_STRENGTH := 1.0
## The type variations, by role.
const SMALL := &"Small"
const HEADING := &"Heading"
const MONO := &"Mono"
## Text drawn straight over the game (a HUD's labels): outlined so it reads over a bright sky or dark ground. Small text over the
## game is [constant HUD_SMALL].
const HUD_TEXT := &"HudText"
const HUD_SMALL := &"HudSmall"
## Floating combat text by kind ([FloatingCombatText]): damage, a critical (or heavy) hit, a heal, and words ("Blocked").
const COMBAT_DAMAGE := &"CombatDamage"
const COMBAT_CRITICAL := &"CombatCritical"
const COMBAT_HEAL := &"CombatHeal"
const COMBAT_INFO := &"CombatInfo"
## The backdrop behind a menu: a [Panel] with this variation darkens the game under it.
const DIM := &"Dim"
## A window's parts ([UIWindow]): its frame (a [PanelContainer]), title (a [Label]), close button (a [Button]) and resize grip (a
## [Panel]). Kept here, not in UIWindow, so a skin is plain data that loads without the UI running (in tools, say).
const WINDOW_FRAME := &"WindowFrame"
const WINDOW_TITLE := &"WindowTitle"
const WINDOW_CLOSE_BUTTON := &"WindowCloseButton"
const WINDOW_GRIP := &"WindowGrip"
## An item slot's background ([ItemSlot], a [PanelContainer]).
const ITEM_SLOT := &"ItemSlot"
## An item slot under the pointer, and the chosen one ([member ItemSlot.selected]).
const ITEM_SLOT_HOVER := &"ItemSlotHover"
const ITEM_SLOT_SELECTED := &"ItemSlotSelected"
## A graph's nodes by state ([NodeGraphView], buttons): not yet, can be taken, taken.
const GRAPH_NODE_LOCKED := &"GraphNodeLocked"
const GRAPH_NODE_AVAILABLE := &"GraphNodeAvailable"
const GRAPH_NODE_TAKEN := &"GraphNodeTaken"
## Buttons drawn as tabs (a menu's page tabs made of buttons rather than a [TabBar]): the other pages, and the chosen one. They
## look like tab bars' tabs, painted frames included.
## A screen's big title ("Paused"): the heading font at [member title_size].
const TITLE := &"Title"
## A menu's entry ([MenuList]): large text, bare; [constant MENU_ITEM_SELECTED] for the chosen one, on the selection plate.
const MENU_ITEM := &"MenuItem"
const MENU_ITEM_SELECTED := &"MenuItemSelected"
## A key in a key prompt ([KeyPromptBar], the HUD's ability keys): small text in a box edged in the accent.
const KEY_CAP := &"KeyCap"
const TAB := &"Tab"
const TAB_SELECTED := &"TabSelected"
## A screen's main action (Resume, Equip, Confirm): a [Button] with this variation draws the skin's primary button frames, or is a
## plain button when the skin has none.
const PRIMARY_BUTTON := &"PrimaryButton"
## The readable font players may choose instead of the skin's ([member UIPlayerSettings.font]).
const READABLE_FONT_PATH := "res://assets/fonts/atkinson_hyperlegible/AtkinsonHyperlegible-Regular.ttf"
## The skin every game without its own starts from, once one is saved there (the skin editor's "Use as game default").
const DEFAULT_PATH := "res://assets/ui/skins/default_skin.tres"
## The monospaced font the base skin uses for numbers and tables.
const MONO_FONT_PATH := "res://assets/fonts/jetbrains_mono/JetBrainsMono-Regular.ttf"

## How a screen appears as it opens. Closing is always at once, so a closing screen never takes a click.
enum Transition { NONE, FADE, SLIDE_UP, SCALE }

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
## Screens' big titles ([constant TITLE]: "Paused").
@export_range(16, 128, 1) var title_size := 52
## Menu entries ([constant MENU_ITEM]).
@export_range(12, 64, 1) var menu_item_size := 30

@export_group("Colours")
## Text.
@export var text_color := Color(0.92, 0.93, 0.95)
## Text that matters less: hints, disabled items.
@export var muted_text_color := Color(0.62, 0.65, 0.7)
## Text on buttons, for skins whose buttons are much darker or lighter than their panels. Transparent: [member text_color].
@export var button_text_color := Color(0, 0, 0, 0)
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

@export_group("Items")
## Items' edge colours by rarity, from common up: grey, green, blue, purple, orange by default.
@export var rarity_colors := PackedColorArray([Color(0.62, 0.64, 0.68), Color(0.4, 0.8, 0.4), Color(0.35, 0.6, 1.0),
	Color(0.7, 0.45, 0.95), Color(1.0, 0.6, 0.2)])
## An item slot's background.
@export var slot_color := Color(0.07, 0.08, 0.1, 0.9)

@export_group("Combat text")
## Damage numbers' colour.
@export var damage_color := Color(1.0, 0.92, 0.8)
## Critical (or heavy) hits' colour; they're bigger too.
@export var critical_color := Color(1.0, 0.55, 0.15)
## Heals' colour.
@export var heal_color := Color(0.45, 1.0, 0.45)
## Damage numbers' size, in pixels; criticals are a third bigger, words smaller.
@export_range(8, 72, 1) var combat_text_size := 24

@export_group("Meters")
## A meter's track (health, mana, progress): drawn the bar's height, stretched along its length with [member meter_cap] kept at
## each end. Empty: flat bars in the skin's colours.
@export var meter_track: Texture2D
## The fill drawn inside the track, the same height, cut to the value. A bar can have its own ([member StatBar.fill_texture]: mana
## blue, say). Empty: flat fills in each bar's colour.
@export var meter_fill: Texture2D
## How far in the track's and fill's end caps reach, in pixels of the image: kept unstretched.
@export_range(0, 256, 1) var meter_cap := 32
## Where the fill starts and ends inside the track, from its left and right edges, in pixels of the image.
@export_range(0, 256, 1) var meter_fill_left := 14
@export_range(0, 256, 1) var meter_fill_right := 32
## A tick marking a threshold on a meter ([member StatBar.thresholds]), drawn the bar's height. Empty: a thin line.
@export var meter_tick: Texture2D

@export_group("Art")
## A painted frame for panels and windows, stretched as a nine-slice (its corners kept, its edges and middle stretched). Empty: the
## flat panels above.
@export var panel_frame: Texture2D
## Where button text sits, dropdowns' included: left, centre or right.
@export_enum("Left", "Centre", "Right") var button_text_alignment := 1
## How small button text may get to fit its button, as a share of its size; the buttons beside it get the same size
## ([UITextFit]). Below that it's cut short, and a warning says to reword it.
@export_range(0.4, 1.0, 0.05) var button_text_min_share := 0.7
## The smallest button text may get to fit, in pixels, whatever the share: text stays readable.
@export_range(6, 32, 1) var button_text_min_size := 12
## Buttons have one fixed width (dropdowns, tabs and buttons with a role of their own excepted): their text fits inside, never
## widening them ([UITextFit]). Off: buttons grow with their text.
@export var fixed_size_buttons := false
## The width of fixed-size buttons, in pixels.
@export_range(40, 600, 1) var fixed_button_width := 160
## Moves button and tab text down (or up, below 0) by this many pixels, after centring its capitals: for art whose plate
## isn't centred in its image.
@export_range(-12.0, 12.0, 0.5) var button_text_nudge := 0.0
## A painted frame for buttons, the same way; tinted per state (the accent under the pointer and when pressed) unless the states
## below have their own.
@export var button_frame: Texture2D
## The button frame under the pointer. Empty: the button frame tinted.
@export var button_hover_frame: Texture2D
## The button frame while pressed. Empty: the button frame tinted in the accent.
@export var button_pressed_frame: Texture2D
## The button frame while disabled. Empty: the button frame faded.
@export var button_disabled_frame: Texture2D
## How far in the button frame's ends reach, in pixels of the image. -1: [member frame_margin].
@export_range(-1, 256, 1) var button_frame_margin_x := -1
## How far in its top and bottom edges reach. -1: [member frame_margin].
@export_range(-1, 256, 1) var button_frame_margin_y := -1
## Draws the button frames at this share of their image's size. -1: [member frame_scale].
@export_range(-1.0, 2.0, 0.01) var button_frame_scale := -1.0
## The button frame's content margins: how far in from each edge a button's text and icon start, in pixels of the image (scaled
## with it), so they stay clear of its end caps and trim. -1: the button frame's margins.
@export_range(-1, 512, 1) var button_content_left := -1
## The top content margin, in pixels of the image. -1: three quarters of the frame's top and bottom margin.
@export_range(-1, 512, 1) var button_content_top := -1
## The right content margin, in pixels of the image. -1: the frame's end margin.
@export_range(-1, 512, 1) var button_content_right := -1
## The bottom content margin, in pixels of the image. -1: three quarters of the frame's top and bottom margin.
@export_range(-1, 512, 1) var button_content_bottom := -1
## A painted frame for primary buttons ([constant PRIMARY_BUTTON]), a screen's main action. Empty: they're plain buttons. Uses the
## button frame's margins, scale and content margins unless the settings below are set.
@export var primary_button_frame: Texture2D
## The primary button under the pointer. Empty: its frame tinted.
@export var primary_button_hover_frame: Texture2D
## The primary button while pressed. Empty: its frame tinted in the accent.
@export var primary_button_pressed_frame: Texture2D
## The primary button while disabled. Empty: its frame faded.
@export var primary_button_disabled_frame: Texture2D
## How far in the primary frame's ends reach, in pixels of the image. -1: the button frame's.
@export_range(-1, 256, 1) var primary_button_margin_x := -1
## How far in its top and bottom edges reach. -1: the button frame's.
@export_range(-1, 256, 1) var primary_button_margin_y := -1
## Where a primary button's text starts from the left, in pixels of the image. -1: the button's.
@export_range(-1, 512, 1) var primary_button_content_left := -1
## Where a primary button's text ends from the right, in pixels of the image. -1: the button's.
@export_range(-1, 512, 1) var primary_button_content_right := -1
## How far in from each edge a frame's corners reach, in pixels of the image: what a nine-slice keeps unstretched.
@export_range(0, 256, 1) var frame_margin := 12
## Draws painted frames at this share of their image's size (0.5 is half), their margins scaled with them: to match a frame's trim
## to the rest of the UI, or to use high-resolution art small.
@export_range(0.05, 2.0, 0.01) var frame_scale := 1.0
## The panel frame's content margins: how far in from each edge content starts, in pixels of the image (scaled with it), so the
## frame's drawn features (corner ornaments, a header band, runes along the bottom) stay clear of what's inside. -1: the frame
## margin, which clears the corners. Content also keeps at least [member panel_margin] from the edge.
@export_range(-1, 512, 1) var frame_content_left := -1
## The top content margin, in pixels of the image. -1: the frame margin.
@export_range(-1, 512, 1) var frame_content_top := -1
## The right content margin, in pixels of the image. -1: the frame margin.
@export_range(-1, 512, 1) var frame_content_right := -1
## The bottom content margin, in pixels of the image. -1: the frame margin.
@export_range(-1, 512, 1) var frame_content_bottom := -1
## A painted frame for tabs (tab bars, tab containers, [constant TAB] buttons): the unchosen ones, lighter under the pointer.
## Empty: flat tabs.
@export var tab_frame: Texture2D
## The chosen tab's frame. Empty: [member tab_frame] tinted in the accent.
@export var tab_selected_frame: Texture2D
## A tab's frame under the pointer. Empty: [member tab_frame] lightened.
@export var tab_hover_frame: Texture2D
## How far in a tab frame's end caps reach, in pixels of the image: what its nine-slice keeps at each end.
@export_range(0, 256, 1) var tab_frame_margin_x := 12
## How far in a tab frame's top and bottom edges reach, in pixels of the image.
@export_range(0, 256, 1) var tab_frame_margin_y := 12
## The tab frame's content margins: where a tab's text starts from each edge, in pixels of the image (scaled with it), so it sits
## in the plate's body (art often keeps room under a tab for its selected marker). -1: worked out from the frame's margins.
@export_range(-1, 512, 1) var tab_content_left := -1
## The top content margin, in pixels of the image. -1: worked out from the frame's margins.
@export_range(-1, 512, 1) var tab_content_top := -1
## The right content margin, in pixels of the image. -1: worked out from the frame's margins.
@export_range(-1, 512, 1) var tab_content_right := -1
## The bottom content margin, in pixels of the image. -1: worked out from the frame's margins.
@export_range(-1, 512, 1) var tab_content_bottom := -1
## Draws tab frames at this share of their image's size. -1: [member frame_scale]. Tabs are often drawn larger than panel trim.
@export_range(-1.0, 2.0, 0.01) var tab_frame_scale := -1.0
## A window's close button, drawn whole (not sliced) in place of its "x". Empty: a small plain button.
@export var close_button_frame: Texture2D
## Draws the close button at this share of its image's size, so its detail matches the frames' (-1: [member frame_scale]), as
## long as that's within [member close_button_tolerance] of the window title's height.
@export_range(-1.0, 2.0, 0.01) var close_button_scale := -1.0
## How far the close button's size may stray from the window title's height, as a share of it.
@export_range(0.0, 1.0, 0.05) var close_button_tolerance := 0.25
## The close button under the pointer. Empty: the close button tinted lighter.
@export var close_button_hover_frame: Texture2D
## A slider's handle, drawn at the slider handle size. Empty: a round knob in the skin's colours.
@export var slider_handle: Texture2D
## How big a slider's handle is, in pixels on screen.
@export_range(8, 64, 1) var slider_handle_size := 18
## A scroll bar's track, upright, as a nine-slice stretched along its length; drawn [member scroll_bar_width] wide. Empty: a
## flat track in the skin's colours. Sideways scroll bars always use the flat one.
@export var scroll_track_frame: Texture2D
## A scroll bar's grip (the part dragged), upright, the same way. Empty: a flat grip in the skin's colours.
@export var scroll_grip_frame: Texture2D
## How far in the scroll art's ends reach, in pixels of the image: what its nine-slice keeps unstretched.
@export_range(0, 256, 1) var scroll_frame_margin := 24
## How wide scroll bars are, in pixels on screen.
@export_range(4, 32, 1) var scroll_bar_width := 10
## An item slot's frame, drawn whole at the slot's size. Empty: a flat slot in [member slot_color].
@export var slot_frame: Texture2D
## An item slot under the pointer. Empty: the slot frame lightened.
@export var slot_hover_frame: Texture2D
## The chosen item slot. Empty: the slot frame tinted in the accent.
@export var slot_selected_frame: Texture2D
## A portrait's frame ([PortraitFrame]), drawn over the portrait. Empty: none.
@export var portrait_frame: Texture2D
## Where a portrait shows inside its frame (its alpha). Empty: the whole square.
@export var portrait_mask: Texture2D
## The plate behind a menu's chosen entry ([constant MENU_ITEM_SELECTED]), sliced as the button frame is. Empty: the button hover
## frame, else a box in the accent.
@export var menu_item_frame: Texture2D
## A rule ([Divider]: between menu entries, under titles), drawn its control's height and stretched along its length with
## [member divider_cap] kept at each end. Empty: a line in the accent fading out at both ends.
@export var divider: Texture2D
## How far in the divider's end caps reach, in pixels of the image.
@export_range(0, 512, 1) var divider_cap := 32
## Drawn at a divider's middle. Empty: a small diamond in the accent.
@export var divider_emblem: Texture2D
## Drawn over screens' big titles (a crest, a sunburst). Empty: none.
@export var title_ornament: Texture2D
## A scene drawn over every window: corner ornaments, a banner, wear. Full size, taking no input. Empty: none.
@export var window_overlay: PackedScene

@export_group("Glow")
## How far painted frames glow around them, in pixels on screen at 1280 x 720 (a soft bloom from their bright parts, in their own
## colours: lit trim, a neon edge). 0: no glow.
@export_range(0.0, 48.0, 0.5) var glow_size := 0.0
## How bright the glow is on pieces at rest: panels, buttons, tabs, slots. 1 is about as bright as the art.
@export_range(0.0, 3.0, 0.05) var glow_rest := 0.4
## How bright it is on pieces that are lit up: under the pointer, pressed, the chosen tab or slot, the chosen menu entry.
@export_range(0.0, 3.0, 0.05) var glow_lit := 1.2
## Only parts of the art brighter than this glow (0 to 1): higher keeps dark plates from glowing, so only trim and lights do.
@export_range(0.0, 1.0, 0.01) var glow_threshold := 0.35
## The glow's colour, as far as its alpha says: at 0 the art's own colours, at 1 this colour throughout.
@export var glow_tint := Color(1, 1, 1, 0)
## On: the glow comes evenly from the art's outline, in its own colours, instead of from its bright parts. For frames whose only
## bright spots are their corners, which would otherwise glow only there. [member glow_threshold] is then unused.
@export var glow_from_outline := false

@export_group("Sounds")
## Played when the pointer moves onto a button.
@export var hover_sound: AudioStream
## Played when a button is pressed.
@export var click_sound: AudioStream
## Played when a menu, window or dialog opens.
@export var open_sound: AudioStream
## Played when one closes.
@export var close_sound: AudioStream
## Played on a refusal: a drop that isn't allowed, a locked choice.
@export var error_sound: AudioStream
## The sounds' volume, before the player's Interface sounds volume.
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var sound_volume_db := -6.0

@export_group("Transitions")
## How menus, windows and dialogs appear as they open.
@export var open_transition := Transition.FADE
## How long it takes.
@export_range(0.0, 1.0, 0.01, "suffix:s") var transition_seconds := 0.12
## How strong it is, 0 to 1: how faint a screen starts, how far it slides and how small it starts. 0: it just appears.
@export_range(0.0, 1.0, 0.01) var transition_strength := 0.5

@export_group("Overrides")
## A hand-made theme laid over the one built from these dials: whatever it defines wins. For art (nine-slice frames) and anything
## the dials don't cover.
@export var theme_overrides: Theme

# The opacity the theme being built uses for backgrounds.
var _opacity := 1.0
# Frames resized to frame_scale, by texture and scale, so a restyle doesn't resize them again. An instance's, not static (see
# SkinEditor.folder_override).
var _scaled_frames := {}
# Glowing frames, by texture, scale and glow settings, kept the same way.
var _glow_frames := {}
# Focus rings (a lit frame with its middle cleared), by texture and margins, kept the same way.
var _ring_frames := {}


## The theme for this skin. [param use_readable_font] swaps the text font for Atkinson Hyperlegible, and [param panel_opacity]
## scales how solid panels, windows and tooltips are, and [param backdrop_opacity] how dark the backdrop behind menus is (all player
## settings). Text and buttons stay solid.
func build_theme(use_readable_font := false, panel_opacity := 1.0, backdrop_opacity := 1.0) -> Theme:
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
		# Check boxes draw no button behind their text, so their text stays the panel's.
		var on_button := text_on_buttons() if type in [&"Button", &"OptionButton", &"MenuButton"] else text_color
		theme.set_color(&"font_color", type, on_button)
		theme.set_color(&"font_hover_color", type, on_button)
		theme.set_color(&"font_pressed_color", type, on_button)
		theme.set_color(&"font_focus_color", type, on_button)
		theme.set_color(&"font_disabled_color", type, muted_text_color)
	theme.set_color(&"default_color", &"RichTextLabel", text_color)

	theme.set_type_variation(SMALL, &"Label")
	theme.set_font_size(&"font_size", SMALL, small_size)
	theme.set_color(&"font_color", SMALL, muted_text_color)
	theme.set_type_variation(HEADING, &"Label")
	theme.set_font_size(&"font_size", HEADING, heading_size)
	if heading_font:
		theme.set_font(&"font", HEADING, heading_font)
	for variation in [HUD_TEXT, HUD_SMALL]:
		theme.set_type_variation(variation, &"Label")
		theme.set_constant(&"outline_size", variation, maxi(roundi(body_size / 4.5), 3))
		theme.set_color(&"font_outline_color", variation, Color(0, 0, 0, 0.85))
	theme.set_font_size(&"font_size", HUD_SMALL, small_size)
	var combat := {COMBAT_DAMAGE: [damage_color, combat_text_size], COMBAT_CRITICAL: [critical_color, roundi(combat_text_size * 1.33)],
		COMBAT_HEAL: [heal_color, combat_text_size], COMBAT_INFO: [muted_text_color.lerp(text_color, 0.5), roundi(combat_text_size * 0.75)]}
	for variation in combat:
		theme.set_type_variation(variation, &"Label")
		theme.set_color(&"font_color", variation, combat[variation][0])
		theme.set_font_size(&"font_size", variation, combat[variation][1])
		theme.set_constant(&"outline_size", variation, maxi(roundi(combat[variation][1] / 4.0), 3))
		theme.set_color(&"font_outline_color", variation, Color(0, 0, 0, 0.9))
		if heading_font:
			theme.set_font(&"font", variation, heading_font)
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
	dim.bg_color.a *= backdrop_opacity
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
	theme.set_type_variation(WINDOW_FRAME, &"PanelContainer")
	theme.set_stylebox(&"panel", WINDOW_FRAME, _panel_box(panel_color, panel_margin, panel_margin))
	theme.set_type_variation(WINDOW_TITLE, &"Label")
	theme.set_font_size(&"font_size", WINDOW_TITLE, roundi(lerpf(body_size, heading_size, 0.35)))
	if heading_font:
		theme.set_font(&"font", WINDOW_TITLE, heading_font)
	theme.set_type_variation(WINDOW_CLOSE_BUTTON, &"Button")
	for state in [&"normal", &"hover", &"pressed"]:
		var box := (theme.get_stylebox(state, &"Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
		box.content_margin_left = button_padding / 2
		box.content_margin_right = button_padding / 2
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		box.skew = Vector2.ZERO
		theme.set_stylebox(state, WINDOW_CLOSE_BUTTON, box)
	theme.set_type_variation(WINDOW_GRIP, &"Panel")
	var grip := StyleBoxFlat.new()
	grip.bg_color = muted_text_color
	grip.bg_color.a = 0.5
	grip.corner_radius_bottom_right = corner_radius
	theme.set_stylebox(&"panel", WINDOW_GRIP, grip)

	# Tooltips: Godot's own, styled as a small panel.
	var tooltip := _panel_box(panel_color.lightened(0.08), 10, 6)
	tooltip.bg_color.a = 0.97 * _opacity
	tooltip.border_color = accent_color
	tooltip.set_border_width_all(maxi(border_width, 1))
	theme.set_stylebox(&"panel", &"TooltipPanel", tooltip)
	theme.set_color(&"font_color", &"TooltipLabel", text_color)
	theme.set_font_size(&"font_size", &"TooltipLabel", small_size)

	theme.set_type_variation(ITEM_SLOT, &"PanelContainer")
	var slot := _box(slot_color, 2, 2)
	slot.border_color = border_color
	slot.set_border_width_all(1)
	theme.set_stylebox(&"panel", ITEM_SLOT, slot)
	var slot_hover := slot.duplicate() as StyleBoxFlat
	slot_hover.border_color = accent_color.lerp(border_color, 0.5)
	var slot_chosen := slot.duplicate() as StyleBoxFlat
	slot_chosen.border_color = accent_color
	slot_chosen.set_border_width_all(2)
	theme.set_type_variation(ITEM_SLOT_HOVER, &"PanelContainer")
	theme.set_stylebox(&"panel", ITEM_SLOT_HOVER, slot_hover)
	theme.set_type_variation(ITEM_SLOT_SELECTED, &"PanelContainer")
	theme.set_stylebox(&"panel", ITEM_SLOT_SELECTED, slot_chosen)
	if slot_frame:
		var whole := func(texture: Texture2D, tint: Color, glow: float) -> StyleBoxTexture:
			var box := StyleBoxTexture.new()
			# At about a usual slot's size (52 px), so the glow is measured as drawn.
			box.texture = _scaled_frame(texture, 52.0 / maxf(texture.get_width(), 1.0)) if glow_size > 0.0 else texture
			box.modulate_color = tint
			box.set_content_margin_all(maxf(2.0, 0.08 * 52.0)) # the icon inside its border, at a usual slot size
			_glow(box, glow)
			return box
		theme.set_stylebox(&"panel", ITEM_SLOT, whole.call(slot_frame, Color.WHITE, glow_rest))
		theme.set_stylebox(&"panel", ITEM_SLOT_HOVER, whole.call(slot_hover_frame, Color.WHITE, glow_lit) if slot_hover_frame else whole.call(slot_frame, Color(1.25, 1.25, 1.25), glow_lit))
		theme.set_stylebox(&"panel", ITEM_SLOT_SELECTED, whole.call(slot_selected_frame, Color.WHITE, glow_lit) if slot_selected_frame else whole.call(slot_frame, Color.WHITE.lerp(accent_color, 0.5), glow_lit))
	_add_graph_nodes(theme)
	_add_toggle_icons(theme)
	if panel_frame:
		for type in [&"PanelContainer", WINDOW_FRAME, &"PopupMenu"]:
			theme.set_stylebox(&"panel", type, _frame_box(panel_frame, Color(1, 1, 1, _opacity), panel_margin))
		# A painted frame's corner says "drag here" itself; the plain grip square would sit over its ornament.
		theme.set_stylebox(&"panel", WINDOW_GRIP, StyleBoxEmpty.new())
	theme.set_type_variation(PRIMARY_BUTTON, &"Button")
	if button_frame:
		_add_button_frames(theme, [&"Button", &"OptionButton", &"MenuButton"],
			[button_frame, button_hover_frame, button_pressed_frame, button_disabled_frame], -1, -1, -1, -1)
	if primary_button_frame:
		_add_button_frames(theme, [PRIMARY_BUTTON],
			[primary_button_frame, primary_button_hover_frame, primary_button_pressed_frame, primary_button_disabled_frame],
			primary_button_margin_x, primary_button_margin_y, primary_button_content_left, primary_button_content_right)
	_add_tab_buttons(theme)
	if tab_frame:
		_add_tab_frames(theme)
	_add_sliders(theme)
	_add_scroll_bars(theme)
	if close_button_frame:
		_add_close_button_art(theme)
	_add_menu_styles(theme)
	_centre_text(theme, body)
	_balance_dropdowns(theme)
	if theme_overrides:
		theme.merge_with(theme_overrides)
	return theme


# Titles, menu entries and key caps.
func _add_menu_styles(theme: Theme) -> void:
	theme.set_type_variation(TITLE, &"Label")
	theme.set_font_size(&"font_size", TITLE, title_size)
	if heading_font:
		theme.set_font(&"font", TITLE, heading_font)
	theme.set_color(&"font_shadow_color", TITLE, Color(0, 0, 0, 0.6))
	theme.set_constant(&"shadow_offset_y", TITLE, 2)
	theme.set_constant(&"shadow_outline_size", TITLE, 4)
	# Menu entries: bare text with room on the left for the plate's trim and on the right for the arrow.
	var room := Vector2(maxf(button_padding * 2.0, menu_item_size * 0.9), menu_item_size * 0.3)
	var bare := StyleBoxEmpty.new()
	bare.content_margin_left = room.x
	bare.content_margin_right = menu_item_size * 1.6
	bare.content_margin_top = room.y
	bare.content_margin_bottom = room.y
	var plate_art: Texture2D = menu_item_frame if menu_item_frame else (button_hover_frame if button_hover_frame else button_frame)
	var plate: StyleBox
	if plate_art:
		var scale_by := button_frame_scale if button_frame_scale > 0.0 else frame_scale
		var margins := Vector2(button_frame_margin_x if button_frame_margin_x >= 0 else frame_margin,
			button_frame_margin_y if button_frame_margin_y >= 0 else frame_margin) * scale_by
		plate = _sliced(plate_art, scale_by, margins, Vector2.ZERO, Color.WHITE, glow_lit)
	else:
		var flat := _box(accent_color, 0, 0)
		flat.bg_color.a = 0.22
		flat.border_color = accent_color
		flat.set_border_width_all(1)
		plate = flat
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		plate.set_content_margin(side, bare.get_content_margin(side))
	for variation in [MENU_ITEM, MENU_ITEM_SELECTED]:
		theme.set_type_variation(variation, &"Button")
		theme.set_font_size(&"font_size", variation, menu_item_size)
		if heading_font:
			theme.set_font(&"font", variation, heading_font)
		var look: StyleBox = plate if variation == MENU_ITEM_SELECTED else bare
		for state in [&"normal", &"hover", &"pressed", &"hover_pressed"]:
			theme.set_stylebox(state, variation, look)
		theme.set_stylebox(&"disabled", variation, bare)
		theme.set_stylebox(&"focus", variation, StyleBoxEmpty.new()) # the plate is the focus
		theme.set_color(&"font_shadow_color", variation, Color(0, 0, 0, 0.55))
		theme.set_constant(&"shadow_outline_size", variation, 3)
	# Key caps.
	theme.set_type_variation(KEY_CAP, &"Label")
	var cap := StyleBoxFlat.new()
	cap.bg_color = Color(panel_color.darkened(0.2), 0.88)
	cap.border_color = accent_color
	cap.set_border_width_all(1)
	cap.set_corner_radius_all(4)
	cap.content_margin_left = 7
	cap.content_margin_right = 7
	cap.content_margin_top = 1
	cap.content_margin_bottom = 2
	theme.set_stylebox(&"normal", KEY_CAP, cap)
	theme.set_font_size(&"font_size", KEY_CAP, small_size)


# Optical centring: Godot centres a button's line box (the font's ascent and descent), so a font with tall ascenders draws its
# capitals off centre. This moves button and tab text by the difference (and the nudge), keeping each box's total margin.
func _centre_text(theme: Theme, font: Font) -> void:
	var shift := optical_shift(font if font else ThemeDB.fallback_font, body_size) + button_text_nudge
	if is_zero_approx(shift):
		return
	var moved := {} # a style box shared by several types is moved once
	var places := []
	for type in [&"Button", &"OptionButton", &"MenuButton", TAB, TAB_SELECTED]:
		for state in [&"normal", &"hover", &"pressed", &"disabled", &"focus", &"hover_pressed"]:
			places.append([state, type])
	for type in [&"TabBar", &"TabContainer"]:
		for state in [&"tab_selected", &"tab_unselected", &"tab_hovered", &"tab_disabled", &"tab_focus"]:
			places.append([state, type])
	for place in places:
		if not theme.has_stylebox(place[0], place[1]):
			continue
		var box := theme.get_stylebox(place[0], place[1])
		if moved.has(box):
			continue
		moved[box] = true
		var top := box.content_margin_top
		var bottom := box.content_margin_bottom
		box.content_margin_top = maxf(top + shift, 0.0)
		box.content_margin_bottom = maxf(bottom - shift, 0.0)


# Horizontal optical centring for dropdowns: Godot centres a dropdown's text in the room left of its arrow, so centred text sat
# left of the button's middle. Matching room on the left centres it on the whole button.
func _balance_dropdowns(theme: Theme) -> void:
	if button_text_alignment != HORIZONTAL_ALIGNMENT_CENTER:
		return
	var arrow: Texture2D = theme.get_icon(&"arrow", &"OptionButton") if theme.has_icon(&"arrow", &"OptionButton") \
		else ThemeDB.get_default_theme().get_icon(&"arrow", &"OptionButton")
	var gap := ThemeDB.get_default_theme().get_constant(&"arrow_margin", &"OptionButton")
	var extra := float(arrow.get_width() + gap) if arrow else 0.0
	for state in [&"normal", &"hover", &"pressed", &"disabled", &"focus", &"hover_pressed"]:
		if not theme.has_stylebox(state, &"OptionButton"):
			continue
		var box := theme.get_stylebox(state, &"OptionButton").duplicate() as StyleBox # shared with Button: a copy
		box.content_margin_left += extra
		theme.set_stylebox(state, &"OptionButton", box)


## How far (pixels, down positive) [param font]'s text sits from the middle of its line box at [param size]: what centring it
## needs. Text is centred midway between its capitals and its x-height (the typographer's compromise): labels are mostly
## lowercase, whose weight sits lower than the capitals', and centring on the capitals alone left them looking low. From the
## heights of the font's capital H and lowercase x.
static func optical_shift(font: Font, size: int) -> float:
	var cap_height := _glyph_height(font, size, "H")
	var x_height := _glyph_height(font, size, "x")
	if cap_height <= 0.0:
		return 0.0
	if x_height <= 0.0:
		x_height = cap_height
	return roundf((font.get_descent(size) - font.get_ascent(size)) / 2.0 + (cap_height + x_height) / 4.0)


# How far a glyph reaches above the baseline, in pixels at size: 0 if the font hasn't it.
static func _glyph_height(font: Font, size: int, letter: String) -> float:
	var server := TextServerManager.get_primary_interface()
	if font == null or server == null or font.get_rids().is_empty():
		return 0.0
	var rid: RID = font.get_rids()[0]
	var glyph := server.font_get_glyph_index(rid, size, letter.unicode_at(0), 0)
	if glyph == 0:
		return 0.0
	var at := Vector2i(size, 0)
	server.font_render_glyph(rid, at, glyph)
	return -server.font_get_glyph_offset(rid, at, glyph).y


# Sliders: a thin sunken track, the part up to the handle filled in the accent, and a handle (the skin's art, or a knob drawn in
# its colours). Godot's default handle and track are grey on every skin.
func _add_sliders(theme: Theme) -> void:
	var track := _box(panel_color.darkened(0.35), 0, 0)
	track.bg_color.a = 1.0
	track.border_color = border_color
	track.set_border_width_all(1)
	track.set_corner_radius_all(3)
	var filled := track.duplicate() as StyleBoxFlat
	filled.bg_color = accent_color.darkened(0.15)
	filled.border_color = accent_color
	var filled_hover := filled.duplicate() as StyleBoxFlat
	filled_hover.bg_color = accent_color
	var handle: Texture2D = _scaled_to(slider_handle, slider_handle_size) if slider_handle else _knob_image(slider_handle_size, false)
	var handle_hover: Texture2D = handle if slider_handle else _knob_image(slider_handle_size, true)
	for type in [&"HSlider", &"VSlider"]:
		var thick := track.duplicate() as StyleBoxFlat
		var across := &"content_margin_top" if type == &"HSlider" else &"content_margin_left"
		var across_other := &"content_margin_bottom" if type == &"HSlider" else &"content_margin_right"
		for box in [thick, filled, filled_hover]:
			box.set(across, 3)
			box.set(across_other, 3)
		theme.set_stylebox(&"slider", type, thick)
		theme.set_stylebox(&"grabber_area", type, filled)
		theme.set_stylebox(&"grabber_area_highlight", type, filled_hover)
		theme.set_icon(&"grabber", type, handle)
		theme.set_icon(&"grabber_highlight", type, handle_hover)
		theme.set_icon(&"grabber_disabled", type, handle)
		theme.set_constant(&"center_grabber", type, 0)


# A round slider handle: the text colour with an accent ring (brighter under the pointer).
func _knob_image(size: int, lit: bool) -> ImageTexture:
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var centre := Vector2(size, size) / 2.0
	var radius := size / 2.0 - 0.5
	var ring := accent_color.lightened(0.25) if lit else accent_color
	for y in size:
		for x in size:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(centre)
			var color := _over(Color.TRANSPARENT, Color(0, 0, 0, 0.35), radius - d + 0.5)
			color = _over(color, ring, radius - 1.0 - d)
			color = _over(color, text_color, radius * 0.62 - d)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


# A texture resized (smoothly) to fit a square of size pixels, keeping its shape.
func _scaled_to(texture: Texture2D, size: int) -> Texture2D:
	return _scaled_frame(texture, float(size) / maxf(texture.get_width(), texture.get_height()))


# Scroll bars: thin, a faint track and a grip in the muted text colour (the accent while held or under the pointer); upright ones
# can be the skin's art.
func _add_scroll_bars(theme: Theme) -> void:
	var half := scroll_bar_width / 2.0
	var track := StyleBoxFlat.new()
	track.bg_color = Color(panel_color.darkened(0.4), 0.55)
	track.set_corner_radius_all(roundi(half))
	var grip := StyleBoxFlat.new()
	grip.bg_color = Color(muted_text_color, 0.6)
	grip.set_corner_radius_all(roundi(half))
	var grip_hover := grip.duplicate() as StyleBoxFlat
	grip_hover.bg_color = Color(accent_color, 0.85)
	var grip_held := grip.duplicate() as StyleBoxFlat
	grip_held.bg_color = accent_color
	for type in [&"VScrollBar", &"HScrollBar"]:
		var across := [&"content_margin_left", &"content_margin_right"] if type == &"VScrollBar" else [&"content_margin_top", &"content_margin_bottom"]
		var boxes := {&"scroll": track.duplicate(), &"scroll_focus": track.duplicate(), &"grabber": grip.duplicate(),
			&"grabber_highlight": grip_hover.duplicate(), &"grabber_pressed": grip_held.duplicate()}
		if type == &"VScrollBar" and scroll_track_frame:
			boxes[&"scroll"] = _scroll_art(scroll_track_frame, Color.WHITE)
			boxes[&"scroll_focus"] = boxes[&"scroll"]
		if type == &"VScrollBar" and scroll_grip_frame:
			boxes[&"grabber"] = _scroll_art(scroll_grip_frame, Color.WHITE)
			boxes[&"grabber_highlight"] = _scroll_art(scroll_grip_frame, Color(1.25, 1.25, 1.25))
			boxes[&"grabber_pressed"] = _scroll_art(scroll_grip_frame, Color.WHITE.lerp(accent_color, 0.4))
		for style in boxes:
			var box: StyleBox = boxes[style]
			box.set(across[0], half)
			box.set(across[1], half)
			theme.set_stylebox(style, type, box)
		for arrow in [&"increment", &"increment_highlight", &"increment_pressed", &"decrement", &"decrement_highlight", &"decrement_pressed"]:
			theme.set_icon(arrow, type, ImageTexture.new())


# Upright scroll art as a nine-slice the bar's width, its ends kept.
func _scroll_art(texture: Texture2D, tint: Color) -> StyleBoxTexture:
	var scale_by := float(scroll_bar_width) / texture.get_width()
	var box := StyleBoxTexture.new()
	box.texture = _scaled_frame(texture, scale_by)
	box.modulate_color = tint
	box.texture_margin_top = scroll_frame_margin * scale_by
	box.texture_margin_bottom = scroll_frame_margin * scale_by
	return box


# The skin's close button art on windows' close buttons, drawn whole, its "x" hidden. Its size matches the frames' pixel density
# (the art drawn at the same share of its size), kept within the tolerance of the title's height.
func _add_close_button_art(theme: Theme) -> void:
	var title_size := roundi(lerpf(body_size, heading_size, 0.35))
	var title_font: Font = heading_font if heading_font else (body_font if body_font else ThemeDB.fallback_font)
	var title_height := title_font.get_height(title_size)
	var density := close_button_scale if close_button_scale > 0.0 else frame_scale
	var natural := maxf(close_button_frame.get_width(), close_button_frame.get_height()) * density
	var side := roundi(clampf(natural, title_height * (1.0 - close_button_tolerance), title_height * (1.0 + close_button_tolerance)))
	var looks := {&"normal": [close_button_frame, Color.WHITE],
		&"hover": [close_button_hover_frame, Color.WHITE] if close_button_hover_frame else [close_button_frame, Color(1.2, 1.2, 1.2)],
		&"pressed": [close_button_frame, Color(0.8, 0.8, 0.8)]}
	for state in looks:
		var box := StyleBoxTexture.new()
		box.texture = _scaled_to(looks[state][0], side)
		box.modulate_color = looks[state][1]
		box.set_content_margin_all(side / 2.0) # the size comes from the margins; the hidden "x" takes no room (size 1)
		theme.set_stylebox(state, WINDOW_CLOSE_BUTTON, box)
	theme.set_font_size(&"font_size", WINDOW_CLOSE_BUTTON, 1)
	theme.set_stylebox(&"focus", WINDOW_CLOSE_BUTTON, StyleBoxEmpty.new())
	for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		theme.set_color(color_name, WINDOW_CLOSE_BUTTON, Color.TRANSPARENT)


# Painted button frames for [param types]: [param frames] is normal, hover, pressed, disabled, each its own frame or the normal one
# tinted. The margin and content settings override the button frame's where 0 or more (primary buttons).
func _add_button_frames(theme: Theme, types: Array, frames: Array, margin_x: int, margin_y: int, content_left: int,
		content_right: int) -> void:
	var normal: Texture2D = frames[0]
	var scale_by := button_frame_scale if button_frame_scale > 0.0 else frame_scale
	var mx := margin_x if margin_x >= 0 else (button_frame_margin_x if button_frame_margin_x >= 0 else frame_margin)
	var my := margin_y if margin_y >= 0 else (button_frame_margin_y if button_frame_margin_y >= 0 else frame_margin)
	var margins := Vector2(mx, my) * scale_by
	var sides := [
		_button_side(content_left if content_left >= 0 else button_content_left, margins.x / scale_by, scale_by, button_padding),
		_button_side(button_content_top, margins.y * 0.75 / scale_by, scale_by, button_padding / 2.0),
		_button_side(content_right if content_right >= 0 else button_content_right, margins.x / scale_by, scale_by, button_padding),
		_button_side(button_content_bottom, margins.y * 0.75 / scale_by, scale_by, button_padding / 2.0),
	]
	var looks := {
		&"normal": [normal, Color.WHITE, glow_rest],
		&"hover": [frames[1], Color.WHITE, glow_lit] if frames[1] else [normal, Color.WHITE.lerp(accent_color, 0.35), glow_lit],
		&"pressed": [frames[2], Color.WHITE, glow_lit] if frames[2] else [normal, accent_color, glow_lit],
		# Faded rather than darkened, so it reads as unavailable on light skins too.
		&"disabled": [frames[3], Color.WHITE, 0.0] if frames[3] else [normal, Color(1, 1, 1, 0.45), 0.0],
	}
	for type in types:
		for state in looks:
			var box := _sliced(looks[state][0], scale_by, margins, Vector2.ZERO, looks[state][1], looks[state][2])
			box.content_margin_left = sides[0]
			box.content_margin_top = sides[1]
			box.content_margin_right = sides[2]
			box.content_margin_bottom = sides[3]
			theme.set_stylebox(state, type, box)
		# Focus (keyboard and controller): the lit frame a pointer shows, as a ring. Godot draws focus over the button's text, so the
		# ring's middle is cleared; a whole frame, or even a tint, over the label hides or greys it.
		var lit := _sliced(looks[&"hover"][0], scale_by, margins, Vector2.ZERO, looks[&"hover"][1], glow_lit)
		theme.set_stylebox(&"focus", type, _focus_ring(lit))


# One side of a painted button's content margin, on screen: its own (in pixels of the image), or the default, never under least.
func _button_side(side: int, default: float, scale_by: float, least: float) -> float:
	return maxf(least, (float(side) if side >= 0 else default) * scale_by)


# Buttons as tabs, in the tab bar's flat styles (painted frames go over them in _add_tab_frames).
func _add_tab_buttons(theme: Theme) -> void:
	for variation in [TAB, TAB_SELECTED]:
		var chosen: bool = variation == TAB_SELECTED
		theme.set_type_variation(variation, &"Button")
		theme.set_stylebox(&"normal", variation, theme.get_stylebox(&"tab_selected" if chosen else &"tab_unselected", &"TabBar"))
		theme.set_stylebox(&"hover", variation, theme.get_stylebox(&"tab_selected" if chosen else &"tab_hovered", &"TabBar"))
		theme.set_stylebox(&"pressed", variation, theme.get_stylebox(&"tab_selected", &"TabBar"))
		theme.set_stylebox(&"focus", variation, StyleBoxEmpty.new())
		var colour := text_color if chosen else muted_text_color
		theme.set_color(&"font_color", variation, colour)
		theme.set_color(&"font_focus_color", variation, colour)
		theme.set_color(&"font_hover_color", variation, text_color)
		theme.set_color(&"font_pressed_color", variation, text_color)


# Painted tab frames on tab bars, tab containers and tab buttons.
func _add_tab_frames(theme: Theme) -> void:
	var scale_by := tab_frame_scale if tab_frame_scale > 0.0 else frame_scale
	var margins := Vector2(tab_frame_margin_x, tab_frame_margin_y) * scale_by
	var padding := Vector2(maxf(button_padding, margins.x), maxf(button_padding / 3.0, margins.y * 0.8))
	var chosen_texture := tab_selected_frame if tab_selected_frame else tab_frame
	var chosen_tint := Color.WHITE if tab_selected_frame else Color.WHITE.lerp(accent_color, 0.6)
	var other := _sliced(tab_frame, scale_by, margins, padding, Color.WHITE, glow_rest)
	var hovered := _sliced(tab_hover_frame, scale_by, margins, padding, Color.WHITE, glow_lit) if tab_hover_frame \
		else _sliced(tab_frame, scale_by, margins, padding, Color(1.25, 1.25, 1.25), glow_lit)
	var chosen := _sliced(chosen_texture, scale_by, margins, padding, chosen_tint, glow_lit)
	# Each side's own content margin where the skin gives one.
	var sides := [tab_content_left, tab_content_top, tab_content_right, tab_content_bottom]
	for box in [other, hovered, chosen]:
		for i in 4:
			if sides[i] >= 0:
				box.set_content_margin(i, sides[i] * scale_by)
	for type in [&"TabContainer", &"TabBar"]:
		theme.set_stylebox(&"tab_selected", type, chosen)
		theme.set_stylebox(&"tab_unselected", type, other)
		theme.set_stylebox(&"tab_hovered", type, hovered)
	theme.set_stylebox(&"normal", TAB, other)
	theme.set_stylebox(&"hover", TAB, hovered)
	theme.set_stylebox(&"pressed", TAB, chosen)
	for state in [&"normal", &"hover", &"pressed"]:
		theme.set_stylebox(state, TAB_SELECTED, chosen)


# A graph's node buttons by state: locked faded into the panel (on light skins and dark alike), available outlined in the accent,
# taken filled with it.
func _add_graph_nodes(theme: Theme) -> void:
	var locked := _button_box(button_color.lerp(Color(panel_color, 1.0), 0.6))
	var available := _button_box(button_color)
	available.border_color = accent_color
	available.set_border_width_all(2)
	var available_hover := _button_box(button_color.lerp(accent_color, 0.35))
	available_hover.border_color = accent_color
	available_hover.set_border_width_all(2)
	var taken := _button_box(accent_color.darkened(0.15))
	var looks := {GRAPH_NODE_LOCKED: [locked, locked, muted_text_color], GRAPH_NODE_AVAILABLE: [available, available_hover, text_color],
		GRAPH_NODE_TAKEN: [taken, taken, text_color]}
	for variation in looks:
		theme.set_type_variation(variation, &"Button")
		theme.set_stylebox(&"normal", variation, looks[variation][0])
		theme.set_stylebox(&"hover", variation, looks[variation][1])
		theme.set_stylebox(&"pressed", variation, looks[variation][1])
		theme.set_font_size(&"font_size", variation, small_size)
		for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
			theme.set_color(color_name, variation, looks[variation][2])


# A nine-slice of a painted frame at scale_by, keeping margins (on screen, across and down), its content inset by padding.
func _sliced(texture: Texture2D, scale_by: float, margins: Vector2, padding: Vector2, tint: Color, glow := 0.0) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = _scaled_frame(texture, scale_by)
	box.modulate_color = tint
	box.texture_margin_left = margins.x
	box.texture_margin_right = margins.x
	box.texture_margin_top = margins.y
	box.texture_margin_bottom = margins.y
	box.content_margin_left = padding.x
	box.content_margin_right = padding.x
	box.content_margin_top = padding.y
	box.content_margin_bottom = padding.y
	_glow(box, glow)
	return box


# Swaps the box's texture for a glowing one at strength (0: left as it is), grown on every side and drawn out past the box by as
# much, so the art stays where it was and only the glow spills over.
func _glow(box: StyleBoxTexture, strength: float) -> void:
	if glow_size <= 0.0 or strength <= 0.0 or box.texture == null:
		return
	var key := [box.texture.get_instance_id(), snappedf(glow_size, 0.5), snappedf(strength, 0.05), snappedf(glow_threshold, 0.01), glow_tint,
		glow_from_outline]
	if not _glow_frames.has(key):
		_glow_frames[key] = UIGlow.bake(box.texture, glow_size, strength, glow_threshold, glow_tint, glow_from_outline)
	var lit: UIGlow = _glow_frames[key]
	box.texture = lit.texture
	for side in 4:
		box.set_texture_margin(side, box.get_texture_margin(side) + lit.pad)
		box.set_expand_margin(side, box.get_expand_margin(side) + lit.pad)


# A lit button frame as a focus ring: its edges and glow kept, everything inside its nine-slice margins cleared. Without a glow the
# lit frame barely differs from the frame at rest, so the ring is lit in the accent instead.
func _focus_ring(lit: StyleBoxTexture) -> StyleBoxTexture:
	var halo := _focus_glow_colour()
	if glow_size <= 0.0 or not glow_from_outline:
		# Unless the skin's own glow already follows the whole outline, one is baked round it for the focus, in a colour that stands
		# out from the panel: a glow from the art's bright parts can be missing along an edge, or too pale for a light panel.
		var glow_key := [lit.texture.get_instance_id(), FOCUS_GLOW_SIZE, FOCUS_GLOW_STRENGTH, halo]
		if not _glow_frames.has(glow_key):
			_glow_frames[glow_key] = UIGlow.bake(lit.texture, FOCUS_GLOW_SIZE, FOCUS_GLOW_STRENGTH, 0.0, Color(halo, 1.0), true)
		var glowing: UIGlow = _glow_frames[glow_key]
		lit = lit.duplicate() as StyleBoxTexture
		lit.texture = glowing.texture
		for side in 4:
			lit.set_texture_margin(side, lit.get_texture_margin(side) + glowing.pad)
			lit.set_expand_margin(side, lit.get_expand_margin(side) + glowing.pad)
	var key := [lit.texture.get_instance_id(), lit.texture_margin_left, lit.texture_margin_top, lit.texture_margin_right,
		lit.texture_margin_bottom]
	if not _ring_frames.has(key):
		var image := lit.texture.get_image().duplicate() as Image
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		# Cleared from partway into the frame's own margin (past any glow padding): the margins hold the frame's border and some
		# of its fill, and fill drawn twice (a see-through fill most of all) shows as a dark band inside the ring.
		var keep := func(side: int) -> int:
			return ceili(lit.get_expand_margin(side) + (lit.get_texture_margin(side) - lit.get_expand_margin(side)) * RING_WIDTH)
		var inner := Rect2i(keep.call(SIDE_LEFT), keep.call(SIDE_TOP),
			image.get_width() - keep.call(SIDE_LEFT) - keep.call(SIDE_RIGHT),
			image.get_height() - keep.call(SIDE_TOP) - keep.call(SIDE_BOTTOM))
		if inner.size.x > 0 and inner.size.y > 0:
			image.fill_rect(inner, Color(0, 0, 0, 0))
		_ring_frames[key] = ImageTexture.create_from_image(image)
	var ring := lit.duplicate() as StyleBoxTexture
	ring.texture = _ring_frames[key]
	ring.draw_center = false
	# The frame's edge lit in the accent too, unless the glow had to turn dark to show on a light panel.
	if glow_size <= 0.0 and halo == accent_color:
		var lift := Color.WHITE.lerp(accent_color, 0.6) * 1.2
		lift.a = 1.0
		ring.modulate_color = lift
	return ring


# The focus glow's colour: the accent where it stands out from the panel (3:1), else the text colour, which always does.
func _focus_glow_colour() -> Color:
	return accent_color if contrast_ratio(accent_color, Color(panel_color, 1.0)) >= 3.0 else text_color


## The WCAG 2 contrast ratio between two opaque colours, 1 to 21.
static func contrast_ratio(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _luminance(c: Color) -> float:
	var channel := func(v: float) -> float: return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * channel.call(c.r) + 0.7152 * channel.call(c.g) + 0.0722 * channel.call(c.b)


## The colour of text on buttons: [member button_text_color], or [member text_color] when that's transparent.
func text_on_buttons() -> Color:
	return button_text_color if button_text_color.a > 0.0 else text_color


# A nine-slice of a painted frame, tinted, at frame_scale.
func _frame_box(texture: Texture2D, tint: Color, padding: int) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = _scaled_frame(texture, frame_scale)
	box.modulate_color = tint
	var margin := frame_margin * frame_scale
	box.texture_margin_left = margin
	box.texture_margin_right = margin
	box.texture_margin_top = margin
	box.texture_margin_bottom = margin
	# The content margins clear the frame's drawn features, with a little room after them.
	var gap := 4.0
	box.content_margin_left = maxf(padding, _content_side(frame_content_left) * frame_scale + gap)
	box.content_margin_right = maxf(padding, _content_side(frame_content_right) * frame_scale + gap)
	box.content_margin_top = maxf(padding / 2.0, _content_side(frame_content_top) * frame_scale + gap)
	box.content_margin_bottom = maxf(padding / 2.0, _content_side(frame_content_bottom) * frame_scale + gap)
	_glow(box, glow_rest)
	return box


# One side's content margin in pixels of the image: its own, or the frame margin.
func _content_side(side: int) -> float:
	return float(side) if side >= 0 else float(frame_margin)


## [param texture] resized (smoothly) to [param scale_by] of its size, kept for the next time: the art itself at 1. Meters and other
## art drawn at a size of their own use it, so art is resized once, not every frame.
func scaled_art(texture: Texture2D, scale_by: float) -> Texture2D:
	return _scaled_frame(texture, scale_by)


# The frame resized to scale_by (smoothly), kept for the next restyle; the frame itself at a scale of 1.
func _scaled_frame(texture: Texture2D, scale_by: float) -> Texture2D:
	if is_equal_approx(scale_by, 1.0):
		return texture
	var key := [texture.get_instance_id(), snappedf(scale_by, 0.01)]
	if not _scaled_frames.has(key):
		# A copy: get_image() can hand back the texture's own cached image, which resizing in place would shrink for every later use.
		var image := texture.get_image().duplicate() as Image
		if image.is_compressed():
			image.decompress()
		image.resize(maxi(roundi(image.get_width() * scale_by), 1), maxi(roundi(image.get_height() * scale_by), 1), Image.INTERPOLATE_LANCZOS)
		_scaled_frames[key] = ImageTexture.create_from_image(image)
	return _scaled_frames[key]


# Toggle graphics drawn in the skin's colours, sized to its text: a switch for CheckButton, a box and a dot for CheckBox. Godot's
# defaults are faint on dark panels. A hand-made theme in theme_overrides can replace them.
func _add_toggle_icons(theme: Theme) -> void:
	var height := maxi(roundi(body_size * 1.0), 12)
	# Off: the text colour half faded into the panel, which reads on light skins and dark ones alike.
	var off_track := text_color.lerp(Color(panel_color, 1.0), 0.55)
	var on_track := accent_color
	var knob := text_color
	var faded := func(color: Color) -> Color: return Color(color, color.a * 0.4)
	var switches := {
		&"unchecked": _switch_image(height, off_track, knob, false), &"checked": _switch_image(height, on_track, knob, true),
		&"unchecked_disabled": _switch_image(height, faded.call(off_track), faded.call(knob), false),
		&"checked_disabled": _switch_image(height, faded.call(on_track), faded.call(knob), true),
	}
	for icon in switches:
		theme.set_icon(icon, &"CheckButton", switches[icon])
		theme.set_icon(String(icon) + "_mirrored", &"CheckButton", switches[icon])
	var boxes := {
		&"unchecked": _box_image(height, off_track, Color.TRANSPARENT, false), &"checked": _box_image(height, on_track, knob, false),
		&"unchecked_disabled": _box_image(height, faded.call(off_track), Color.TRANSPARENT, false),
		&"checked_disabled": _box_image(height, faded.call(on_track), faded.call(knob), false),
		&"radio_unchecked": _box_image(height, off_track, Color.TRANSPARENT, true), &"radio_checked": _box_image(height, on_track, knob, true),
		&"radio_unchecked_disabled": _box_image(height, faded.call(off_track), Color.TRANSPARENT, true),
		&"radio_checked_disabled": _box_image(height, faded.call(on_track), faded.call(knob), true),
	}
	for icon in boxes:
		theme.set_icon(icon, &"CheckBox", boxes[icon])


# A switch: a pill-shaped track with a round knob at one end.
func _switch_image(height: int, track: Color, knob: Color, on: bool) -> ImageTexture:
	var width := height * 2
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var radius := height / 2.0
	var knob_centre := Vector2(width - radius if on else radius, radius)
	for y in height:
		for x in width:
			var point := Vector2(x + 0.5, y + 0.5)
			var nearest := Vector2(clampf(point.x, radius, width - radius), radius)
			var color := Color.TRANSPARENT
			color = _over(color, track, radius - point.distance_to(nearest))
			color = _over(color, knob, radius * 0.72 - point.distance_to(knob_centre))
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


# A checkbox (square, with a smaller filled square when checked) or a radio button (round, with a dot), in the skin's corners.
func _box_image(size: int, frame: Color, mark: Color, is_round: bool) -> ImageTexture:
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := size / 2.0
	var centre := Vector2(half, half)
	var line := maxf(size * 0.1, 1.5)
	for y in size:
		for x in size:
			var point := Vector2(x + 0.5, y + 0.5)
			var edge := half - (point.distance_to(centre) if is_round else maxf(absf(point.x - half), absf(point.y - half)))
			var color := Color.TRANSPARENT
			color = _over(color, frame, minf(edge, line - edge + 1.0))
			if mark.a > 0.0:
				color = _over(color, mark, edge - line * 2.2)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


# [param color] laid over [param under], covering as much as [param inside] (a signed distance in pixels) says: smooth edges.
static func _over(under: Color, color: Color, inside: float) -> Color:
	var cover := clampf(inside + 0.5, 0.0, 1.0) * color.a
	if cover <= 0.0:
		return under
	var alpha := cover + under.a * (1.0 - cover)
	var mixed := (Color(color.r, color.g, color.b) * cover + Color(under.r, under.g, under.b) * under.a * (1.0 - cover)) / alpha
	return Color(mixed.r, mixed.g, mixed.b, alpha)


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


## The edge colour for an item of rarity [param rarity]: the last one for any rarity past the list.
func rarity_color(rarity: int) -> Color:
	if rarity_colors.is_empty():
		return border_color
	return rarity_colors[clampi(rarity, 0, rarity_colors.size() - 1)]
