# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
# Makes the art skins: skin presets built from the generated art in assets/ui/art/ (the owner's request), saved where the skin
# editor lists skins (Load), to design from. Two runs, as the filled frames are new images that must be imported first:
#   bash tools/godot_run.sh --headless --path . --script res://tools/ui/make_art_skins.gd -- --frames
#   bash tools/godot_run.sh --headless --import --path .
#   bash tools/godot_run.sh --headless --path . --script res://tools/ui/make_art_skins.gd -- --skins
# --frames bakes a "_filled" copy of each frame whose middle is see-through (the iron and wood frames), the middle painted in the
# skin's panel colour, as a nine-slice draws nothing behind its texture.
extends SceneTree

const ART := "res://assets/ui/art/"
const PAINTED := "res://assets/ui/art/fantasy/"
const SKINS := "res://assets/ui/skins/"
const SOUNDS := "res://assets/ui/samples/"

## Frames to fill: the piece, and the colour its middle gets.
const FILLS := {"frame_iron": Color(0.07, 0.075, 0.085), "frame_wood": Color(0.11, 0.075, 0.05), "panel_frame_tall": Color(0.07, 0.08, 0.09)}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if "--frames" in args:
		for piece in FILLS:
			_fill_middle(piece, FILLS[piece])
		print("make_art_skins: filled frames written; import, then run again with --skins")
	if "--skins" in args:
		_save(_gilded_night(), "art_gilded_night")
		_save(_ironbound(), "art_ironbound")
		_save(_tavern(), "art_tavern")
		_save(_parchment(), "art_parchment")
		_save(_runic(), "art_runic")
		_save(_meridian(), "art_meridian")
	quit()


# Dark navy and gold, as the concept images: the ornate gold panel frame, gold-trimmed button plates, gold tabs.
func _gilded_night() -> UISkin:
	var skin := _base()
	skin.panel_frame = load(ART + "panel_frame.png")
	skin.frame_margin = 116
	skin.frame_scale = 0.25
	skin.text_color = Color(0.93, 0.89, 0.8)
	skin.muted_text_color = Color(0.66, 0.62, 0.55)
	skin.panel_color = Color(0.05, 0.075, 0.115, 0.96)
	skin.button_color = Color(0.11, 0.14, 0.19)
	skin.accent_color = Color(0.86, 0.68, 0.36)
	skin.border_color = Color(0.42, 0.31, 0.15)
	_plates(skin)
	return skin


# Blackened iron with teal runes: the iron frame, cold grey text, a teal accent.
func _ironbound() -> UISkin:
	var skin := _base()
	skin.panel_frame = load(PAINTED + "frame_iron_filled.png")
	skin.frame_margin = 112
	skin.frame_scale = 0.3
	# Its header band (about 110 pixels) and rune band (about 95) are deep; its sides are thin.
	skin.frame_content_left = 44
	skin.frame_content_right = 44
	skin.frame_content_top = 112
	skin.frame_content_bottom = 98
	skin.body_font = UIFonts.font(&"inter")
	skin.text_color = Color(0.86, 0.88, 0.9)
	skin.muted_text_color = Color(0.58, 0.62, 0.66)
	skin.panel_color = Color(0.07, 0.075, 0.085, 0.97)
	skin.button_color = Color(0.13, 0.14, 0.16)
	skin.accent_color = Color(0.3, 0.8, 0.85)
	skin.border_color = Color(0.3, 0.32, 0.35)
	_plates(skin)
	skin.button_hover_frame = load(PAINTED + "button_plate_hover.png") # the teal-lit plate suits the accent
	return skin


# Dark wood and brass: the wooden frame, warm text, an amber accent.
func _tavern() -> UISkin:
	var skin := _base()
	skin.panel_frame = load(PAINTED + "frame_wood_filled.png")
	skin.frame_margin = 150
	skin.frame_scale = 0.22
	skin.text_color = Color(0.95, 0.88, 0.74)
	skin.muted_text_color = Color(0.72, 0.62, 0.48)
	skin.panel_color = Color(0.11, 0.075, 0.05, 0.97)
	skin.button_color = Color(0.2, 0.14, 0.09)
	skin.accent_color = Color(0.95, 0.65, 0.25)
	skin.border_color = Color(0.45, 0.32, 0.18)
	_plates(skin)
	return skin


# Light: parchment panels with ink text and a wax-red accent, gold plates for buttons and tabs.
func _parchment() -> UISkin:
	var skin := _base()
	skin.panel_frame = load(PAINTED + "parchment_page.png")
	skin.frame_margin = 40
	skin.frame_scale = 0.8
	skin.text_color = Color(0.23, 0.16, 0.1)
	skin.muted_text_color = Color(0.42, 0.33, 0.24)
	# The buttons are dark gilt art on light paper: their text goes light.
	skin.button_text_color = Color(0.96, 0.92, 0.82)
	skin.panel_color = Color(0.86, 0.78, 0.6)
	skin.button_color = Color(0.75, 0.62, 0.38)
	skin.accent_color = Color(0.55, 0.1, 0.09)
	skin.border_color = Color(0.45, 0.33, 0.2)
	skin.slot_color = Color(0.78, 0.69, 0.5, 0.9)
	skin.dim_color = Color(0.1, 0.07, 0.04, 0.45)
	# Ink reads on the gold plates; the dark ones would hide it.
	skin.button_frame = load(PAINTED + "plate_gold.png")
	skin.button_hover_frame = null
	skin.button_pressed_frame = load(PAINTED + "button_plate_pressed.png")
	skin.button_frame_margin_x = 40
	skin.button_frame_margin_y = 22
	skin.button_frame_scale = 0.38
	skin.button_content_left = 60
	skin.button_content_right = 60
	skin.button_content_top = 20
	skin.button_content_bottom = 20
	# Tabs: paper cards, the chosen one a gold plate, so ink reads on both.
	skin.tab_frame = load(PAINTED + "parchment_card.png")
	skin.tab_selected_frame = load(PAINTED + "plate_gold.png")
	skin.tab_frame_margin_x = 40
	skin.tab_frame_margin_y = 22
	skin.tab_frame_scale = 0.38
	return skin


# Runic (Codex's set from the art nexus, art/ready/ui/runic, the owner's pick): navy panels, plum plates, brass trim, teal
# gems. Margins from its BC_MEASURE.md; about 4 px of trim at 1280 x 720, so the panel at a quarter, plates a little larger.
func _runic() -> UISkin:
	var runic := "res://assets/ui/art/runic/runic_"
	var skin := _base()
	skin.panel_frame = load(runic + "panel_frame.png")
	skin.frame_margin = 88
	skin.frame_scale = 0.25
	for side in ["left", "top", "right", "bottom"]:
		skin.set("frame_content_" + side, 56)
	skin.text_color = Color("#E9DFC8")
	skin.muted_text_color = Color("#A89C86")
	skin.panel_color = Color("#121C28")
	skin.button_color = Color("#241524")
	skin.accent_color = Color("#DBAD5C")
	skin.border_color = Color("#6B4F26")
	skin.slot_color = Color("#0A1018")
	skin.button_frame = load(runic + "button.png")
	skin.button_hover_frame = load(runic + "button_hover.png")
	skin.button_pressed_frame = load(runic + "button_pressed.png")
	skin.button_disabled_frame = load(runic + "button_disabled.png")
	skin.button_frame_margin_x = 56
	skin.button_frame_margin_y = 22
	skin.button_frame_scale = 0.3
	skin.button_content_left = 62
	skin.button_content_right = 62
	skin.button_content_top = 22
	skin.button_content_bottom = 22
	skin.tab_frame = load(runic + "tab.png")
	skin.tab_hover_frame = load(runic + "tab_hover.png")
	skin.tab_selected_frame = load(runic + "tab_selected.png")
	skin.tab_frame_margin_x = 56
	skin.tab_frame_margin_y = 24
	skin.tab_frame_scale = 0.3
	# Its tabs keep room underneath for the selected marker: text sits higher (BC_MEASURE: 62 22 62 30).
	skin.tab_content_left = 62
	skin.tab_content_top = 22
	skin.tab_content_right = 62
	skin.tab_content_bottom = 30
	skin.close_button_frame = load(runic + "close_button.png")
	skin.close_button_hover_frame = load(runic + "close_button_hover.png")
	skin.slider_handle = load(runic + "slider_handle.png")
	skin.scroll_track_frame = load(runic + "scroll_track.png")
	skin.scroll_grip_frame = load(runic + "scroll_grip.png")
	skin.scroll_frame_margin = 28
	# The HUD: Runeglass meters (track and health fill; mana's fill is the bar's own), threshold ticks, slots, the Duelist portrait.
	skin.meter_track = load(runic + "bar_track.png")
	skin.meter_fill = load(runic + "bar_fill_health.png")
	skin.meter_cap = 32
	skin.meter_fill_left = 14
	skin.meter_fill_right = 32
	skin.meter_tick = load(runic + "icon_threshold_tick.png")
	skin.slot_frame = load(runic + "item_slot.png")
	skin.slot_hover_frame = load(runic + "item_slot_hover.png")
	skin.slot_selected_frame = load(runic + "item_slot_selected.png")
	skin.portrait_frame = load(runic + "portrait_frame.png")
	skin.portrait_mask = load(runic + "portrait_mask.png")
	# Menus: the hover plate behind the chosen entry, the rule with its diamonds between entries and under titles.
	skin.menu_item_frame = load(runic + "button_hover.png")
	skin.divider = load(runic + "divider.png")
	skin.divider_cap = 40
	skin.divider_emblem = load(runic + "emblem_divider.png")
	return skin


# Meridian (Codex's restrained sci-fi set, art/ready/ui/meridian, Minimal direction): graphite panels, hairline steel trim, a pale
# cyan accent for focus, burnt-orange tips on primary buttons. Margins from its BC_MEASURE.md; its 4 px source trim is meant as
# 1 to 2 px at 1280 x 720, so frames at about a third and plates at about 0.3.
func _meridian() -> UISkin:
	var meridian := "res://assets/ui/art/meridian/meridian_"
	var skin := _base()
	skin.body_font = UIFonts.font(&"inter")
	skin.heading_font = UIFonts.font(&"space_grotesk")
	skin.mono_font = UIFonts.font(&"jetbrains_mono")
	skin.corner_style = UISkin.CornerStyle.BEVELLED
	skin.panel_frame = load(meridian + "panel_frame.png")
	skin.frame_margin = 36
	skin.frame_scale = 0.35
	for side in ["left", "top", "right", "bottom"]:
		skin.set("frame_content_" + side, 34)
	skin.text_color = Color("#D5DEE8")
	skin.muted_text_color = Color("#8A96A6")
	skin.panel_color = Color("#161B22")
	skin.button_color = Color("#1E2530")
	skin.accent_color = Color("#6FD3E6")
	skin.border_color = Color("#3A4350")
	skin.slot_color = Color("#0E1116")
	skin.button_frame = load(meridian + "button.png")
	skin.button_hover_frame = load(meridian + "button_hover.png")
	skin.button_pressed_frame = load(meridian + "button_pressed.png")
	skin.button_disabled_frame = load(meridian + "button_disabled.png")
	skin.button_frame_margin_x = 40
	skin.button_frame_margin_y = 23
	skin.button_frame_scale = 0.3
	skin.button_content_left = 48
	skin.button_content_right = 48
	skin.button_content_top = 25
	skin.button_content_bottom = 25
	# Primary actions: its own plates, asymmetric ends (56 left, 64 right: the orange tip); sliced at the wider end.
	skin.primary_button_frame = load(meridian + "primary_button.png")
	skin.primary_button_hover_frame = load(meridian + "primary_button_hover.png")
	skin.primary_button_pressed_frame = load(meridian + "primary_button_pressed.png")
	skin.primary_button_disabled_frame = load(meridian + "primary_button_disabled.png")
	skin.primary_button_margin_x = 64
	skin.primary_button_margin_y = 24
	skin.primary_button_content_left = 60
	skin.primary_button_content_right = 68
	skin.tab_frame = load(meridian + "tab.png")
	skin.tab_hover_frame = load(meridian + "tab_hover.png")
	skin.tab_selected_frame = load(meridian + "tab_selected.png")
	skin.tab_frame_margin_x = 32
	skin.tab_frame_margin_y = 20
	skin.tab_frame_scale = 0.3
	skin.tab_content_left = 36
	skin.tab_content_top = 24
	skin.tab_content_right = 36
	skin.tab_content_bottom = 25
	skin.close_button_frame = load(meridian + "close_button.png")
	skin.close_button_hover_frame = load(meridian + "close_button_hover.png")
	skin.slider_handle = load(meridian + "slider_handle.png")
	skin.scroll_track_frame = load(meridian + "scroll_track.png")
	skin.scroll_grip_frame = load(meridian + "scroll_grip.png")
	skin.scroll_frame_margin = 22
	skin.meter_track = load(meridian + "bar_track.png")
	skin.meter_fill = load(meridian + "bar_fill_health.png")
	skin.meter_cap = 32
	skin.meter_fill_left = 10
	skin.meter_fill_right = 10
	skin.meter_tick = load(meridian + "icon_threshold_tick.png")
	skin.slot_frame = load(meridian + "item_slot.png")
	skin.slot_hover_frame = load(meridian + "item_slot_hover.png")
	skin.slot_selected_frame = load(meridian + "item_slot_selected.png")
	skin.portrait_frame = load(meridian + "portrait_frame.png")
	skin.portrait_mask = load(meridian + "portrait_mask.png")
	skin.menu_item_frame = load(meridian + "button_hover.png")
	skin.divider = load(meridian + "divider.png")
	skin.divider_cap = 96
	skin.divider_emblem = load(meridian + "emblem_divider.png")
	# A soft bloom off the trim and lights (the owner: a bit of glow to spice it up); dark plates stay dark.
	skin.glow_size = 10.0
	skin.glow_rest = 0.25
	skin.glow_lit = 1.1
	skin.glow_threshold = 0.3
	# The frames' only bright spots are their corners: the glow follows the whole outline instead.
	skin.glow_from_outline = true
	return skin


# What every art skin shares: book serif text, Roman capitals for headings, the sample UI sounds, a gentle fade.
func _base() -> UISkin:
	var skin := UISkin.new()
	skin.body_font = UIFonts.font(&"literata")
	skin.heading_font = UIFonts.font(&"cinzel")
	skin.body_size = 18
	skin.small_size = 14
	skin.heading_size = 24
	skin.corner_radius = 2
	skin.open_transition = UISkin.Transition.FADE
	skin.transition_strength = 0.4
	for kind in ["hover", "click", "open", "close", "error"]:
		skin.set(kind + "_sound", load(SOUNDS + kind + ".wav"))
	# The small pieces every art skin shares: the red close button, the teal gem as the slider handle, the gold scroll bar.
	skin.close_button_frame = load(PAINTED + "close_button.png")
	skin.close_button_hover_frame = load(PAINTED + "close_button_hover.png")
	skin.slider_handle = load(PAINTED + "gem.png")
	skin.slider_handle_size = 20
	skin.scroll_track_frame = load(PAINTED + "scroll_track.png")
	skin.scroll_grip_frame = load(PAINTED + "scroll_grip.png")
	skin.scroll_frame_margin = 30
	skin.scroll_bar_width = 10
	return skin


# The dark gold-trimmed button plates (normal, teal-lit hover, glowing gold pressed) and tabs (dark plate, gold plate chosen).
func _plates(skin: UISkin) -> void:
	skin.button_frame = load(PAINTED + "button_plate.png")
	skin.button_hover_frame = load(PAINTED + "button_plate_hover.png")
	skin.button_pressed_frame = load(PAINTED + "button_plate_pressed.png")
	skin.button_frame_margin_x = 48
	skin.button_frame_margin_y = 24
	skin.button_frame_scale = 0.3
	# Text clear of the end caps (they reach about 55 pixels in) and the trim (about 24), with room to spare.
	skin.button_content_left = 72
	skin.button_content_right = 72
	skin.button_content_top = 26
	skin.button_content_bottom = 26
	skin.tab_frame = load(PAINTED + "plate_dark.png")
	skin.tab_selected_frame = load(PAINTED + "plate_gold.png")
	skin.tab_frame_margin_x = 40
	skin.tab_frame_margin_y = 22
	skin.tab_frame_scale = 0.38


func _save(skin: UISkin, file: String) -> void:
	var path := SKINS + file + ".tres"
	print("make_art_skins: %s (%s)" % [path, error_string(ResourceSaver.save(skin, path))])


# Paints the see-through middle of a frame (everything reachable from its centre through pixels that aren't solid) in a colour,
# under what's there, so soft inner edges blend into it. Saved beside it as <piece>_filled.png.
func _fill_middle(piece: String, fill: Color) -> void:
	var image := Image.load_from_file(ProjectSettings.globalize_path(PAINTED + piece + ".png"))
	image.convert(Image.FORMAT_RGBA8)
	var w := image.get_width()
	var h := image.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack := PackedInt32Array([(h / 2) * w + w / 2])
	seen[stack[0]] = 1
	while not stack.is_empty():
		var i := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var x := i % w
		var y := i / w
		var pixel := image.get_pixel(x, y)
		var under := Color(fill, 1.0)
		image.set_pixel(x, y, under.lerp(Color(pixel, 1.0), pixel.a))
		if pixel.a > 0.95:
			continue # the frame's own solid edge: filled up to, not past
		for n in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1, i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
			if n >= 0 and seen[n] == 0:
				seen[n] = 1
				stack.append(n)
	image.save_png(ProjectSettings.globalize_path(PAINTED + piece + "_filled.png"))
