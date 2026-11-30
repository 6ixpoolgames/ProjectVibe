# Written by Claude (claude-opus-5-5), 2026-11-30: a test of how far the UI framework can copy a look (with the owner's generated
# panel frame and tab plate from assets/ui/art/ when they're there): the owner's concept images of a
# dark-fantasy game menu (tabs across the top; a radial skill tree in a rune circle with a detail panel; a quest journal on parchment
# beside a drawn map). Built from the framework (UIManager, a UISkin with painted frames, a hand-made theme laid over it, NodeGraphView,
# ItemSlots, rich tooltips) with art drawn in code (ConceptArt, ConceptMap). Cheap features work: Q and E cycle the tabs; clicking a
# skill takes a rank, R resets what isn't confirmed, Enter confirms; [ and ] switch main and side quests; the map zooms (slider, wheel,
# + and -) and pans; Escape closes the menu and Tab opens it again. A test bed: what it does for convenience isn't a rule of the base.
extends Control

const TABS := ["Character", "Inventory", "Skills", "Map", "Journal"]
## The owner's generated art (docs/ui/ART_REQUESTS.md), used when present.
const PANEL_ART := "res://assets/ui/art/panel_frame.png"
const TAB_ART := "res://assets/ui/art/tab_normal.png"
## A skill node's size on screen.
const NODE_SIZE := 60.0
## The generated icon for each drawn glyph kind (flame depends on the branch, in _skill_icon).
const SKILL_ICONS := {"sword": "icon_sword", "shield": "icon_shield", "gem": "icon_crystal", "spiral": "icon_vortex", "arrow": "icon_lightning",
	"leaf": "icon_leaf", "eye": "icon_arcane", "star": "icon_arcane"}

## The skin and the menu screen.
var skin: UISkin
var screen: UIScreen
var skills := GraphViewModel.new()
var graph_view: NodeGraphView
var map: ConceptMap

var _tab_buttons: Array[Button] = []
var _pages := {}
var _current := "Skills"
var _pending: Array[StringName] = []
var _selected := &""
var _detail := {}
var _quest := "main"
var _quest_card: VBoxContainer
var _quest_tabs: Array[Button] = []
var _hints: Label
var _reopen: Label
var _points: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_Backdrop.new())
	skin = _make_skin()
	var preset := UIPreset.new()
	preset.skin = skin
	preset.pause_screen = &""
	UIManager.apply_preset(preset)
	_reopen = Label.new()
	_reopen.text = "Press Tab to open the menu."
	_reopen.theme = UIManager.theme
	_reopen.set_anchors_preset(Control.PRESET_CENTER)
	_reopen.visible = false
	add_child(_reopen)
	_make_skills()
	_open_menu()
	UIManager.screen_closed.connect(func(closed: UIScreen) -> void:
		if closed == screen:
			_reopen.visible = true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--page="):
			_show(arg.trim_prefix("--page=").capitalize())


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_TAB and not UIManager.is_open(&"concept_menu"):
		_open_menu()
		get_viewport().set_input_as_handled()
		return
	if not UIManager.is_open(&"concept_menu"):
		return
	match key.keycode:
		KEY_Q:
			_show(TABS[(TABS.find(_current) + TABS.size() - 1) % TABS.size()])
		KEY_E:
			_show(TABS[(TABS.find(_current) + 1) % TABS.size()])
		KEY_R:
			_reset_pending()
		KEY_ENTER, KEY_KP_ENTER:
			_confirm_pending()
		KEY_BRACKETLEFT:
			_show_quest("main")
		KEY_BRACKETRIGHT:
			_show_quest("side")
		_:
			return
	get_viewport().set_input_as_handled()


# ---- The skin: the framework's dials, painted frames, and a hand-made theme for what's this game's own.

func _make_skin() -> UISkin:
	var made := UISkin.new()
	made.body_font = UIFonts.font(&"literata")
	made.heading_font = UIFonts.font(&"cinzel")
	made.body_size = 17
	made.small_size = 14
	made.heading_size = 24
	made.text_color = ConceptArt.TEXT
	made.muted_text_color = ConceptArt.MUTED
	made.panel_color = ConceptArt.PANEL
	made.button_color = Color(0.11, 0.14, 0.19)
	made.accent_color = ConceptArt.GOLD
	made.border_color = ConceptArt.GOLD_DARK
	made.slot_color = Color(0.06, 0.08, 0.11)
	# The owner's generated art, when it's there (assets/ui/art/): the panel frame, sliced outside its corner ornaments (measured: they
	# reach 113 of 512 pixels), drawn at a quarter size so its gold trim (16 px in the image) is about the tabs' (4 px on screen).
	# Otherwise the frame drawn in code.
	var painted: Texture2D = load(PANEL_ART) if ResourceLoader.exists(PANEL_ART) else null
	made.panel_frame = painted if painted else ConceptArt.ornate_frame()
	made.frame_margin = 116 if painted else 20
	made.frame_scale = 0.25 if painted else 1.0
	made.panel_margin = 18
	# The generated tab plate, drawn at the tabs' height (46 of 96 pixels). Its end caps sit inside 24 of 384 pixels and its top and
	# bottom edges inside 8 of 96. There's no gold one yet: the chosen tab is it with its dark interior gilded. Otherwise drawn ones.
	var tab_art: Texture2D = load(TAB_ART) if ResourceLoader.exists(TAB_ART) else null
	made.tab_frame = tab_art if tab_art else ConceptArt.tab_frame(false)
	made.tab_selected_frame = _gilded(tab_art) if tab_art else ConceptArt.tab_frame(true)
	made.tab_frame_margin_x = 30 if tab_art else 10
	made.tab_frame_margin_y = 10
	made.tab_frame_scale = 46.0 / 96.0 if tab_art else 1.0
	# The generated button plates (463 x 119: end caps inside 48 pixels, edges inside 24), at about a third.
	var plate := ConceptArt.painted("button_plate")
	if plate:
		made.button_frame = plate
		made.button_hover_frame = ConceptArt.painted("button_plate_hover")
		made.button_pressed_frame = ConceptArt.painted("button_plate_pressed")
		made.button_frame_margin_x = 48
		made.button_frame_margin_y = 24
		made.button_frame_scale = 0.3
		made.button_content_left = 72
		made.button_content_right = 72
		made.button_content_top = 26
		made.button_content_bottom = 26
	var gem := ConceptArt.painted("gem")
	if gem:
		made.slider_handle = gem
		made.slider_handle_size = 20
		made.scroll_track_frame = ConceptArt.painted("scroll_track")
		made.scroll_grip_frame = ConceptArt.painted("scroll_grip")
		made.scroll_frame_margin = 30
	made.corner_radius = 2
	made.open_transition = UISkin.Transition.FADE
	made.theme_overrides = _make_overrides(made)
	return made


func _make_overrides(base: UISkin) -> Theme:
	var theme := Theme.new()
	var cinzel := UIFonts.font(&"cinzel")
	var literata := UIFonts.font(&"literata")
	var semibold := FontVariation.new()
	semibold.base_font = literata
	semibold.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 620}
	var textured := func(texture: Texture2D, margin: int, padding: Vector2) -> StyleBoxTexture:
		var box := StyleBoxTexture.new()
		box.texture = texture
		box.set_texture_margin_all(margin)
		box.content_margin_left = padding.x
		box.content_margin_right = padding.x
		box.content_margin_top = padding.y
		box.content_margin_bottom = padding.y
		return box
	# Tabs: the skin's tab frames (UISkin.TAB and TAB_SELECTED); this only sets their fonts, and smaller ones for the quest tabs.
	for variation in [UISkin.TAB, UISkin.TAB_SELECTED, &"ConceptTabSmall", &"ConceptTabSmallSelected", &"ConceptButton"]:
		var selected: bool = String(variation).ends_with("Selected")
		var small: bool = String(variation).contains("Small") or variation == &"ConceptButton"
		if small:
			theme.set_type_variation(variation, &"Button" if variation == &"ConceptButton" else (UISkin.TAB_SELECTED if selected else UISkin.TAB))
		theme.set_font(&"font", variation, cinzel if variation != &"ConceptButton" else literata)
		theme.set_font_size(&"font_size", variation, 15 if small else 21)
		for color_name in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
			theme.set_color(color_name, variation, ConceptArt.GOLD_BRIGHT.lerp(Color.WHITE, 0.4) if selected else ConceptArt.TEXT)
	# Parchment cards and their ink.
	theme.set_type_variation(&"Parchment", &"PanelContainer")
	var page := ConceptArt.painted("parchment_page")
	theme.set_stylebox(&"panel", &"Parchment", textured.call(page, 40, Vector2(24, 22)) if page else textured.call(ConceptArt.parchment(), 24, Vector2(18, 16)))
	theme.set_type_variation(&"Ink", &"Label")
	theme.set_color(&"font_color", &"Ink", ConceptArt.INK)
	theme.set_type_variation(&"InkHeading", &"Label")
	theme.set_color(&"font_color", &"InkHeading", ConceptArt.INK)
	theme.set_font(&"font", &"InkHeading", cinzel)
	theme.set_font_size(&"font_size", &"InkHeading", 19)
	theme.set_type_variation(&"PanelTitle", &"Label")
	theme.set_font(&"font", &"PanelTitle", cinzel)
	theme.set_font_size(&"font_size", &"PanelTitle", 21)
	theme.set_color(&"font_color", &"PanelTitle", ConceptArt.TEXT)
	theme.set_type_variation(&"DetailTitle", &"Label")
	theme.set_font(&"font", &"DetailTitle", semibold)
	theme.set_font_size(&"font_size", &"DetailTitle", 24)
	theme.set_type_variation(&"KeyHint", &"Label")
	theme.set_font_size(&"font_size", &"KeyHint", 17)
	theme.set_color(&"font_color", &"KeyHint", ConceptArt.TEXT)
	theme.set_type_variation(&"Legend", &"Label")
	theme.set_font(&"font", &"Legend", cinzel)
	theme.set_font_size(&"font_size", &"Legend", 16)
	# Skill nodes: round, branch-coloured, glowing once taken.
	var branches := {&"Red": Color(0.62, 0.1, 0.12), &"Blue": Color(0.15, 0.3, 0.75), &"Green": Color(0.15, 0.55, 0.2),
		&"Gold": Color(0.62, 0.45, 0.15), &"Grey": Color(0.3, 0.32, 0.36)}
	var glow_ring := ConceptArt.painted("node_ring_taken")
	for branch in branches:
		var tone: Color = branches[branch]
		if glow_ring:
			_painted_nodes(theme, branch, glow_ring)
			continue
		var looks := {
			&"GraphNodeTaken": _node_box(tone, ConceptArt.GOLD_BRIGHT, 3, tone.lightened(0.3), 12),
			&"GraphNodeAvailable": _node_box(ConceptArt.NAVY.lerp(tone, 0.35), tone.lightened(0.35), 2, Color(tone, 0.5), 6),
			&"GraphNodeLocked": _node_box(Color(0.07, 0.08, 0.1), Color(0.3, 0.31, 0.34), 2, Color.TRANSPARENT, 0),
		}
		for state in looks:
			var variation := StringName(String(state) + String(branch))
			theme.set_type_variation(variation, state)
			for box_state in [&"normal", &"hover", &"pressed", &"focus"]:
				var box: StyleBoxFlat = looks[state].duplicate()
				if box_state == &"hover":
					box.border_color = box.border_color.lightened(0.3)
				theme.set_stylebox(box_state, variation, box)
	return theme


# The tab art with its dark interior recoloured to a warm gold gradient, keeping the painted border (the chosen tab, until there's
# art for one).
func _gilded(texture: Texture2D) -> Texture2D:
	var image := texture.get_image().duplicate() as Image # a copy, so the plain tab art isn't recoloured too
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	for y in image.get_height():
		var gold := Color(0.78, 0.58, 0.24).lerp(Color(0.4, 0.26, 0.09), float(y) / image.get_height())
		for x in image.get_width():
			var pixel := image.get_pixel(x, y)
			var light := (pixel.r + pixel.g + pixel.b) / 3.0
			if pixel.a > 0.5 and light < 0.3:
				image.set_pixel(x, y, Color(gold.lerp(pixel, light), pixel.a))
	return ImageTexture.create_from_image(image)


# Skill nodes with the generated art: the icons carry their own rings, so a node draws nothing behind its icon but, once taken, the
# glowing gold ring a little larger; one that can be taken is dimmed until the pointer is over it.
func _painted_nodes(theme: Theme, branch: StringName, glow_ring: Texture2D) -> void:
	var empty := StyleBoxEmpty.new()
	var glow := StyleBoxTexture.new()
	glow.texture = glow_ring
	glow.set_expand_margin_all(9)
	var looks := {&"GraphNodeTaken": [glow, Color.WHITE, Color.WHITE], &"GraphNodeAvailable": [empty, Color(0.62, 0.62, 0.66), Color.WHITE],
		&"GraphNodeLocked": [empty, Color(0.85, 0.85, 0.85), Color(0.85, 0.85, 0.85)]}
	for state in looks:
		var variation := StringName(String(state) + String(branch))
		theme.set_type_variation(variation, state)
		for box_state in [&"normal", &"hover", &"pressed", &"focus"]:
			theme.set_stylebox(box_state, variation, empty if box_state == &"focus" else looks[state][0])
		theme.set_color(&"icon_normal_color", variation, looks[state][1])
		theme.set_color(&"icon_focus_color", variation, looks[state][1])
		theme.set_color(&"icon_hover_color", variation, looks[state][2])
		theme.set_color(&"icon_pressed_color", variation, looks[state][2])


func _node_box(fill: Color, border: Color, width: int, glow: Color, glow_size: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(40)
	box.corner_detail = 16
	box.shadow_color = glow
	box.shadow_size = glow_size
	box.set_content_margin_all(12)
	return box


# ---- The menu.

func _open_menu() -> void:
	_reopen.visible = false
	screen = UIScreen.new()
	screen.name = "ConceptMenu"
	screen.layer = UILayers.Layer.MENUS
	screen.input_mode = UIScreen.InputMode.UI_ONLY
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tab_buttons.clear()
	_pages.clear()
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 6)
	bar.position = Vector2(244, 6)
	screen.add_child(bar)
	for tab in TABS:
		var button := Button.new()
		button.text = tab
		button.custom_minimum_size = Vector2(156, 46)
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "%s (Q and E cycle the tabs)" % tab
		button.pressed.connect(_show.bind(tab))
		bar.add_child(button)
		_tab_buttons.append(button)
	screen.add_child(_Emblem.new())
	_pages["Skills"] = _skills_page()
	_pages["Map"] = _map_page()
	_pages["Journal"] = _pages["Map"]
	_pages["Inventory"] = _inventory_page()
	_pages["Character"] = _character_page()
	for page in _pages.values():
		if page.get_parent() == null:
			screen.add_child(page)
	_hints = Label.new()
	_hints.theme_type_variation = &"KeyHint"
	_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hints.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hints.position = Vector2(560, 680)
	_hints.size = Vector2(690, 30)
	screen.add_child(_hints)
	UIManager.open_screen(screen, null, &"concept_menu")
	_show(_current)


func _show(tab: String) -> void:
	if not tab in TABS:
		return
	_current = tab
	for i in TABS.size():
		_tab_buttons[i].theme_type_variation = UISkin.TAB_SELECTED if TABS[i] == tab else UISkin.TAB
	for name in _pages:
		_pages[name].visible = false
	_pages[tab].visible = true
	_hints.visible = tab != "Map" and tab != "Journal"
	_hints.text = "[R] Reset      [Enter] Confirm      [ESC] Close" if tab == "Skills" else "[Q] [E] Tabs      [ESC] Close"
	UIManager.play_sound(&"click")


# ---- Skills: a radial tree in a rune circle, and the chosen skill's details.

func _make_skills() -> void:
	skills.points = 4
	var add := func(id: String, title: String, angle: float, radius: float, style: StringName, kind: String, rank := 0, max_rank := 1, cost := 1) -> GraphNodeView:
		var at := Vector2.from_angle(deg_to_rad(angle)) * radius - Vector2(NODE_SIZE, NODE_SIZE) / 2.0
		var node := skills.add(GraphNodeView.make(StringName(id), title, at, cost, max_rank))
		node.rank = rank
		node.style = style
		node.icon = _skill_icon(kind, style)
		var tones := {&"Red": Color(1.0, 0.55, 0.45), &"Blue": Color(0.5, 0.7, 1.0), &"Green": Color(0.5, 0.95, 0.45), &"Gold": ConceptArt.GOLD_BRIGHT, &"Grey": Color(0.6, 0.6, 0.65)}
		node.link_color = ConceptArt.GOLD if style in [&"Red", &"Gold"] else tones[style]
		node.description = "A made-up %s skill for the concept mockup." % String(style).to_lower()
		return node
	add.call("core", "Heart of the Weave", 0, 0, &"Gold", "star", 1)
	add.call("r1", "Blade Rite", -135, 120, &"Red", "sword", 1)
	add.call("r2", "Crimson Edge", -150, 215, &"Red", "sword", 1)
	add.call("r3", "Bulwark", -125, 230, &"Red", "shield", 1)
	add.call("r4", "Rend", -165, 300, &"Red", "flame", 1)
	add.call("r5", "Bloodlust", -140, 320, &"Red", "sword", 0)
	add.call("t1", "Warcry", -90, 140, &"Red", "flame", 1)
	add.call("t2", "Sundering Blow", -90, 250, &"Red", "sword", 1)
	add.call("b1", "Astral Tempest", -45, 130, &"Blue", "spiral", 2, 3)
	add.call("b2", "Starlight", -40, 235, &"Blue", "gem", 0)
	add.call("b3", "Void Ward", -55, 320, &"Blue", "eye", 0)
	add.call("b4", "Celestial Lance", -25, 320, &"Blue", "arrow", 0)
	add.call("g1", "Verdant Pulse", 30, 140, &"Green", "leaf", 1)
	add.call("g2", "Thornwall", 20, 245, &"Green", "leaf", 1)
	add.call("g3", "Bloom", 50, 235, &"Green", "flame", 1)
	add.call("g4", "Wild Rite", 40, 330, &"Green", "eye", 1)
	add.call("y1", "Golden Aegis", 90, 140, &"Gold", "shield", 1)
	add.call("y2", "Sunfall", 90, 260, &"Gold", "sword", 0)
	add.call("y3", "Radiance", 110, 230, &"Gold", "star", 0)
	add.call("y4", "Dawnward", 70, 230, &"Gold", "gem", 0)
	add.call("s1", "Frost Arrow", 150, 140, &"Grey", "arrow", 0)
	add.call("s2", "Glacier", 160, 250, &"Grey", "gem", 0)
	add.call("s3", "Shatter", 135, 260, &"Grey", "arrow", 0)
	for link in [["core", "r1"], ["r1", "r2"], ["r1", "r3"], ["r2", "r4"], ["r3", "r5"], ["core", "t1"], ["t1", "t2"], ["core", "b1"],
			["b1", "b2"], ["b2", "b3"], ["b2", "b4"], ["core", "g1"], ["g1", "g2"], ["g1", "g3"], ["g3", "g4"], ["core", "y1"],
			["y1", "y2"], ["y1", "y3"], ["y1", "y4"], ["core", "s1"], ["s1", "s2"], ["s1", "s3"]]:
		skills.link(StringName(link[0]), StringName(link[1]))
	skills.node(&"b1").description = "Unleashes a swirling celestial vortex that pulls nearby enemies inward and deals Arcane damage over 4 seconds."
	skills.node(&"b1").stats = {"+15%": "Arcane Spell Damage", "+20%": "Vortex Radius & Duration"}
	var locked: Texture2D = ConceptArt.painted("node_ring_locked")
	for node in skills.nodes:
		node.locked_icon = locked if locked else ConceptArt.padlock()
	_selected = &"b1"


# The generated icon for a glyph kind, or the drawn glyph.
func _skill_icon(kind: String, style: StringName) -> Texture2D:
	var piece: String = SKILL_ICONS.get(kind, "")
	if kind == "flame":
		piece = "icon_leaf" if style == &"Green" else "icon_sword"
	var art := ConceptArt.painted(piece)
	return art if art else ConceptArt.glyph(kind)


func _skills_page() -> Control:
	var page := Control.new()
	page.name = "Skills"
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var circle := _RuneCircle.new()
	circle.position = Vector2(50, 64)
	circle.size = Vector2(880, 620)
	page.add_child(circle)
	graph_view = NodeGraphView.new()
	graph_view.position = circle.position
	graph_view.size = circle.size
	graph_view.cell_size = Vector2.ONE
	graph_view.node_size = Vector2(NODE_SIZE, NODE_SIZE)
	graph_view.show_titles = false
	graph_view.link_width = 5.0
	graph_view.min_zoom = 0.6
	page.add_child(graph_view)
	graph_view.bind(skills)
	graph_view.node_pressed.connect(_on_skill_pressed)
	_points = Label.new()
	_points.theme_type_variation = &"DetailTitle"
	_points.position = Vector2(1000, 62)
	page.add_child(_points)
	var panel := PanelContainer.new()
	panel.position = Vector2(968, 96)
	panel.custom_minimum_size = Vector2(290, 580)
	panel.size = panel.custom_minimum_size
	page.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 5)
	panel.add_child(rows)
	var icon := _GlowIcon.new()
	icon.custom_minimum_size = Vector2(0, 112)
	rows.add_child(icon)
	var title := Label.new()
	title.theme_type_variation = &"DetailTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(title)
	var ranks := HBoxContainer.new()
	ranks.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_child(ranks)
	var rank_text := Label.new()
	rank_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(rank_text)
	var description := Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(220, 0)
	description.theme_type_variation = UISkin.SMALL
	description.add_theme_color_override(&"font_color", ConceptArt.TEXT)
	rows.add_child(description)
	rows.add_child(_divider())
	var bonus := RichTextLabel.new()
	bonus.bbcode_enabled = true
	bonus.fit_content = true
	bonus.scroll_active = false
	rows.add_child(bonus)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(spacer)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 10)
	rows.add_child(buttons)
	for action in ["Reset", "Confirm"]:
		var button := Button.new()
		button.text = action
		button.theme_type_variation = &"ConceptButton"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "Take back the ranks not yet confirmed (R)." if action == "Reset" else "Keep the ranks taken (Enter)."
		button.pressed.connect(_reset_pending if action == "Reset" else _confirm_pending)
		buttons.add_child(button)
	_detail = {"icon": icon, "title": title, "ranks": ranks, "rank_text": rank_text, "description": description, "bonus": bonus}
	skills.changed.connect(func(_what: StringName) -> void: _refresh_detail())
	# A rank the graph view takes on a click stays pending until confirmed (Enter) or reset (R).
	skills.node_changed.connect(func(id: StringName) -> void: _pending.append(id))
	_refresh_detail()
	return page


# A gold rule: the generated divider, or a thin line.
func _divider() -> Control:
	var art := ConceptArt.painted("divider_gem")
	if art == null:
		var line := ColorRect.new()
		line.color = Color(ConceptArt.GOLD, 0.45)
		line.custom_minimum_size = Vector2(0, 1)
		return line
	var rule := TextureRect.new()
	rule.texture = art
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rule.custom_minimum_size = Vector2(0, 22)
	return rule


# A round button from the generated art (close, plus, minus; its "_hover" piece under the pointer), or a plain one with
# [param text].
func _art_button(piece: String, text: String, tip: String, side := 30.0) -> BaseButton:
	var art := ConceptArt.painted(piece)
	if art == null:
		var plain := Button.new()
		plain.text = text
		plain.tooltip_text = tip
		plain.focus_mode = Control.FOCUS_NONE
		return plain
	var button := TextureButton.new()
	button.texture_normal = art
	button.texture_hover = ConceptArt.painted(piece + "_hover")
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.custom_minimum_size = Vector2(side, side)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	return button


func _on_skill_pressed(id: StringName) -> void:
	_selected = id
	_refresh_detail()


func _refresh_detail() -> void:
	if _detail.is_empty():
		return
	_points.text = "Skill Points: %d" % skills.points
	var node := skills.node(_selected)
	if node == null:
		return
	(_detail["icon"] as _GlowIcon).texture = node.icon
	(_detail["title"] as Label).text = node.title
	var ranks: HBoxContainer = _detail["ranks"]
	for child in ranks.get_children():
		child.queue_free()
	for i in node.max_rank:
		var diamond := TextureRect.new()
		var art := ConceptArt.painted("rank_full" if i < node.rank else "rank_empty")
		diamond.texture = art if art else ConceptArt.rank_diamond(i < node.rank)
		diamond.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		diamond.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		diamond.custom_minimum_size = Vector2(26, 26)
		ranks.add_child(diamond)
	(_detail["rank_text"] as Label).text = "%d/%d" % [node.rank, node.max_rank]
	(_detail["description"] as Label).text = node.description
	var lines := PackedStringArray(["Arcane Mastery Bonus:" if not node.stats.is_empty() else "Click an available skill to take a rank."])
	for stat in node.stats:
		lines.append("[color=#%s]◆[/color] [color=#%s]%s[/color] %s" % [ConceptArt.GOLD.to_html(false), ConceptArt.BONUS.to_html(false), stat, node.stats[stat]])
	(_detail["bonus"] as RichTextLabel).text = "\n".join(lines)


func _reset_pending() -> void:
	for id in _pending:
		var node := skills.node(id)
		if node and node.rank > 0:
			node.rank -= 1
			skills.points += node.cost
	_pending.clear()
	skills.notify(&"points")


func _confirm_pending() -> void:
	_pending.clear()
	UIManager.play_sound(&"open")


# ---- Map: the quest journal on parchment, and the map.

const QUESTS := {
	"main": ["The Sunken Citadel", "Active Main Quest", "Journey across the Whispering Peaks to reach the coastal citadel and recover the lost arcane relic.",
		["Travel to the Whispering Peaks waystone", "Investigate the Coastal Citadel gates"]],
	"side": ["The Herbalist's Errand", "Side Quest", "Old Maren needs moonpetal from the northern woods before the frost takes it.",
		["Gather moonpetal in the northern woods (0/5)", "Return to Maren in Ashford"]],
}


func _map_page() -> Control:
	var page := Control.new()
	page.name = "Map"
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var journal := PanelContainer.new()
	journal.position = Vector2(40, 80)
	journal.size = Vector2(410, 580)
	journal.custom_minimum_size = journal.size
	page.add_child(journal)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	journal.add_child(rows)
	var top := HBoxContainer.new()
	rows.add_child(top)
	var title := Label.new()
	title.text = "QUEST JOURNAL"
	title.theme_type_variation = &"PanelTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var close := _art_button("close_button", "x", "Close (Escape)", 32.0)
	if close is Button:
		close.add_theme_color_override(&"font_color", Color(1.0, 0.85, 0.8))
		var red := StyleBoxFlat.new()
		red.bg_color = Color(0.55, 0.12, 0.1)
		red.border_color = ConceptArt.GOLD
		red.set_border_width_all(1)
		red.set_content_margin_all(4)
		close.add_theme_stylebox_override(&"normal", red)
	close.pressed.connect(func() -> void: UIManager.close(screen))
	top.add_child(close)
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	rows.add_child(tabs)
	tabs.add_child(_tag("LB"))
	_quest_tabs.clear()
	for quest in ["main", "side"]:
		var tab := Button.new()
		tab.text = "MAIN QUESTS" if quest == "main" else "SIDE QUESTS"
		tab.custom_minimum_size = Vector2(140, 34)
		tab.focus_mode = Control.FOCUS_NONE
		tab.tooltip_text = "[ and ] switch quests"
		tab.pressed.connect(_show_quest.bind(quest))
		tabs.add_child(tab)
		_quest_tabs.append(tab)
	tabs.add_child(_tag("RB"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows.add_child(scroll)
	var card := PanelContainer.new()
	card.theme_type_variation = &"Parchment"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(card)
	_quest_card = VBoxContainer.new()
	_quest_card.add_theme_constant_override(&"separation", 10)
	card.add_child(_quest_card)
	var frame := PanelContainer.new()
	frame.position = Vector2(478, 80)
	frame.size = Vector2(772, 580)
	frame.custom_minimum_size = frame.size
	page.add_child(frame)
	map = ConceptMap.new()
	frame.add_child(map)
	page.add_child(_legend())
	_show_quest("main")
	return page


func _tag(text: String) -> Label:
	var tag := Label.new()
	tag.text = text
	tag.theme_type_variation = UISkin.SMALL
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.08, 0.1, 0.13)
	box.border_color = ConceptArt.GOLD_DARK
	box.set_border_width_all(1)
	box.set_content_margin_all(4)
	tag.add_theme_stylebox_override(&"normal", box)
	return tag


func _show_quest(quest: String) -> void:
	_quest = quest
	for i in _quest_tabs.size():
		_quest_tabs[i].theme_type_variation = &"ConceptTabSmallSelected" if ["main", "side"][i] == quest else &"ConceptTabSmall"
	if _quest_card == null:
		return
	for child in _quest_card.get_children():
		child.queue_free()
	var data: Array = QUESTS[quest]
	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 12)
	_quest_card.add_child(header)
	var seal := _Seal.new()
	seal.custom_minimum_size = Vector2(64, 76)
	header.add_child(seal)
	var names := VBoxContainer.new()
	header.add_child(names)
	var title := Label.new()
	title.text = data[0]
	title.theme_type_variation = &"InkHeading"
	names.add_child(title)
	var kind := Label.new()
	kind.text = data[1]
	kind.theme_type_variation = &"Ink"
	names.add_child(kind)
	var thin := ConceptArt.painted("divider_thin")
	if thin:
		var rule := TextureRect.new()
		rule.texture = thin
		rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rule.stretch_mode = TextureRect.STRETCH_SCALE
		rule.custom_minimum_size = Vector2(0, 10)
		_quest_card.add_child(rule)
	else:
		var rule := ColorRect.new()
		rule.color = Color(ConceptArt.INK, 0.4)
		rule.custom_minimum_size = Vector2(0, 1)
		_quest_card.add_child(rule)
	var body := Label.new()
	body.text = data[2]
	body.theme_type_variation = &"Ink"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(320, 0)
	_quest_card.add_child(body)
	for objective in data[3]:
		var row := HBoxContainer.new()
		var mark := TextureRect.new()
		var gem := ConceptArt.painted("rank_full")
		mark.texture = gem if gem else ConceptArt.rank_diamond(true)
		mark.custom_minimum_size = Vector2(18, 18)
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(mark)
		var text := Label.new()
		text.text = objective
		text.theme_type_variation = &"Ink"
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		_quest_card.add_child(row)
	var rewards_title := Label.new()
	rewards_title.text = "◆  Rewards  ◆"
	rewards_title.theme_type_variation = &"Ink"
	rewards_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quest_card.add_child(rewards_title)
	var rewards := InventoryViewModel.make(3, "Rewards")
	var gold := ItemView.make(&"gold", "Pouch of Gold", _reward_icon("reward_pouch", Color(0.62, 0.42, 0.22), "gem"), 250, 999, 0)
	gold.description = "250 gold coins."
	rewards.set_item(0, gold)
	var ring := ItemView.make(&"ring", "Ring of the Tides", _reward_icon("reward_ring", Color(0.4, 0.55, 1.0), "eye"), 1, 1, 3)
	ring.description = "A sapphire ring, cold to the touch."
	ring.stats = {"Arcane Power": "+12"}
	rewards.set_item(1, ring)
	var xp := ItemView.make(&"xp", "Experience", _reward_icon("reward_shield", Color(0.4, 0.75, 0.3), "star"), 1, 1, 1)
	xp.description = "1,200 experience."
	rewards.set_item(2, xp)
	var slots := HBoxContainer.new()
	slots.alignment = BoxContainer.ALIGNMENT_CENTER
	slots.add_theme_constant_override(&"separation", 10)
	_quest_card.add_child(slots)
	for i in 3:
		var slot := ItemSlot.new()
		slot.custom_minimum_size = Vector2(64, 64)
		slots.add_child(slot)
		slot.bind(rewards, i)


func _reward_icon(piece: String, color: Color, kind: String) -> Texture2D:
	var art := ConceptArt.painted(piece)
	return art if art else ConceptArt.reward_icon(color, kind)


func _legend() -> HBoxContainer:
	var legend := HBoxContainer.new()
	legend.position = Vector2(440, 676)
	legend.add_theme_constant_override(&"separation", 14)
	for entry in [["Fast Travel", "star", Color(0.5, 0.75, 1.0), "map_pin_lit"], ["Waypoint", "gem", Color(0.4, 0.65, 1.0), "map_pin"],
			["Quest Marker", "eye", ConceptArt.GOLD, "map_marker_lit"]]:
		var icon := TextureRect.new()
		var art := ConceptArt.painted(entry[3])
		icon.texture = art if art else ConceptArt.glyph(entry[1], entry[2])
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(26, 26)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		legend.add_child(icon)
		var label := Label.new()
		label.text = String(entry[0]).to_upper()
		label.theme_type_variation = &"Legend"
		legend.add_child(label)
	var minus := _art_button("round_minus", "-", "Zoom out")
	legend.add_child(minus)
	var zoom := HSlider.new()
	zoom.min_value = 1.0
	zoom.max_value = 3.0
	zoom.step = 0.05
	zoom.custom_minimum_size = Vector2(150, 0)
	zoom.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	zoom.tooltip_text = "Zoom the map (or use the wheel over it; drag to pan)."
	zoom.focus_mode = Control.FOCUS_NONE
	legend.add_child(zoom)
	var plus := _art_button("round_plus", "+", "Zoom in")
	legend.add_child(plus)
	var filter := Label.new()
	filter.text = "FILTER"
	filter.theme_type_variation = &"Legend"
	legend.add_child(filter)
	zoom.value_changed.connect(func(value: float) -> void: map.zoom = value)
	minus.pressed.connect(func() -> void: zoom.value -= 0.25)
	plus.pressed.connect(func() -> void: zoom.value += 0.25)
	(func() -> void: map.zoom_changed.connect(func(value: float) -> void: zoom.set_value_no_signal(value))).call_deferred()
	return legend


func _inventory_page() -> Control:
	var panel := PanelContainer.new()
	panel.name = "Inventory"
	panel.position = Vector2(340, 90)
	panel.size = Vector2(600, 560)
	panel.custom_minimum_size = panel.size
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	var title := Label.new()
	title.text = "INVENTORY"
	title.theme_type_variation = &"PanelTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(title)
	var bag := InventoryViewModel.make(48, "Inventory")
	var kinds := [["sword", Color(0.8, 0.8, 0.9), 2], ["shield", Color(0.7, 0.5, 0.3), 1], ["gem", Color(0.9, 0.2, 0.3), 3],
		["leaf", Color(0.4, 0.8, 0.4), 0], ["eye", Color(0.5, 0.6, 1.0), 4], ["flame", Color(1.0, 0.6, 0.2), 2]]
	for i in 14:
		var kind: Array = kinds[i % kinds.size()]
		var item := ItemView.make(StringName("%s_%d" % [kind[0], i]), String(kind[0]).capitalize(), ConceptArt.glyph(kind[0], kind[1]), 1, 1, kind[2])
		item.description = "A made-up item."
		bag.set_item(i * 3 % 48, item)
	var grid := ItemGrid.new()
	grid.columns = 8
	grid.slot_size = 60.0
	grid.bind(bag)
	rows.add_child(grid)
	return panel


func _character_page() -> Control:
	var panel := PanelContainer.new()
	panel.name = "Character"
	panel.position = Vector2(390, 110)
	panel.size = Vector2(500, 500)
	panel.custom_minimum_size = panel.size
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	panel.add_child(rows)
	var title := Label.new()
	title.text = "CHARACTER"
	title.theme_type_variation = &"PanelTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(title)
	var name_label := Label.new()
	name_label.text = "Aria of the Weave, Level 14 Spellblade"
	name_label.theme_type_variation = &"DetailTitle"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(name_label)
	var stats := GridContainer.new()
	stats.columns = 2
	stats.add_theme_constant_override(&"h_separation", 40)
	rows.add_child(stats)
	for stat in [["Health", "820 / 820"], ["Mana", "410 / 460"], ["Strength", "34"], ["Arcana", "58"], ["Agility", "27"], ["Armour", "112"], ["Crit chance", "14%"], ["Arcane damage", "+35%"]]:
		var key := Label.new()
		key.text = stat[0]
		key.theme_type_variation = UISkin.SMALL
		stats.add_child(key)
		var value := Label.new()
		value.text = stat[1]
		value.theme_type_variation = UISkin.MONO
		stats.add_child(value)
	return panel


# ---- Drawn pieces.

# The night sky behind everything: a navy gradient, faint nebulae, stars, a vignette, and the gold flourishes around the tabs.
class _Backdrop extends Control:
	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var area := get_viewport_rect().size
		for i in 24:
			var t := i / 24.0
			draw_rect(Rect2(0, area.y * t, area.x, area.y / 24.0 + 1), ConceptArt.NAVY.lerp(Color(0.02, 0.03, 0.05), absf(t - 0.4)))
		var random := RandomNumberGenerator.new()
		random.seed = 5
		for blob in [[Vector2(0.55, 0.35), Color(0.2, 0.4, 0.55, 0.05)], [Vector2(0.75, 0.6), Color(0.35, 0.25, 0.5, 0.04)]]:
			for k in 6:
				draw_circle(area * blob[0], 90.0 + k * 40.0, blob[1])
		for i in 260:
			var p := Vector2(random.randf() * area.x, random.randf() * area.y)
			draw_circle(p, random.randf_range(0.5, 1.6), Color(1, 1, 1, random.randf_range(0.15, 0.7)))
		for k in 10:
			var inset := k * 14.0
			draw_rect(Rect2(Vector2(inset, inset), area - Vector2(inset, inset) * 2.0), Color(0, 0, 0, 0.06), false, 14.0)
		var gold := ConceptArt.GOLD
		draw_line(Vector2(140, 52), Vector2(236, 52), gold, 2.0, true)
		draw_line(Vector2(1048, 52), Vector2(1144, 52), gold, 2.0, true)
		for x in [150.0, 1134.0]:
			draw_arc(Vector2(x, 42), 10.0, 0.0, PI, 12, gold, 2.0, true)
		draw_line(Vector2(0, 60), Vector2(area.x, 60), Color(gold, 0.25), 1.0)


# The emblem at the top right: a gold-ringed medallion.
class _Emblem extends Control:
	func _init() -> void:
		position = Vector2(1180, 4)
		size = Vector2(84, 84)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size / 2.0
		var art := ConceptArt.painted("emblem_gold")
		if art:
			draw_texture_rect(art, Rect2(Vector2.ZERO, size), false)
			return
		draw_circle(centre, 38.0, Color(0.06, 0.09, 0.13))
		draw_arc(centre, 38.0, 0.0, TAU, 48, ConceptArt.GOLD, 3.0, true)
		draw_arc(centre, 31.0, 0.0, TAU, 48, Color(ConceptArt.GOLD, 0.5), 1.5, true)
		for i in 8:
			var dir := Vector2.UP.rotated(i * TAU / 8.0)
			draw_line(centre + dir * 38.0, centre + dir * 44.0, ConceptArt.GOLD, 2.0, true)
		draw_texture_rect(ConceptArt.glyph("shield", ConceptArt.GOLD_BRIGHT), Rect2(centre - Vector2(18, 18), Vector2(36, 36)), false)


# The rune circle behind the skill tree: rings, a band of rune-like marks, and the left and bottom rune strips.
class _RuneCircle extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size / 2.0
		var gold := ConceptArt.GOLD
		for ring in [[330.0, 0.35, 2.0], [300.0, 0.25, 1.0], [210.0, 0.2, 1.0], [130.0, 0.15, 1.0]]:
			draw_arc(centre, ring[0], 0.0, TAU, 128, Color(gold, ring[1]), ring[2], true)
		var random := RandomNumberGenerator.new()
		random.seed = 21
		for i in 72:
			var angle := TAU * i / 72.0
			var at := centre + Vector2.from_angle(angle) * 315.0
			var up := Vector2.from_angle(angle)
			var side := up.orthogonal()
			var color := Color(ConceptArt.TEAL if i % 9 == 0 else gold, 0.45)
			for stroke in 2:
				var a := at + side * random.randf_range(-4, 4) + up * random.randf_range(-6, 6)
				var b := at + side * random.randf_range(-4, 4) + up * random.randf_range(-6, 6)
				draw_line(a, b, color, 1.5, true)
		var medallion := ConceptArt.painted("skill_medallion")
		if medallion:
			var across := 190.0
			var tall := across * medallion.get_height() / medallion.get_width()
			draw_texture_rect(medallion, Rect2(centre - Vector2(across, tall) / 2.0, Vector2(across, tall)), false)
		else:
			draw_circle(centre, 64.0, Color(0.05, 0.07, 0.1))
			draw_arc(centre, 64.0, 0.0, TAU, 64, gold, 3.0, true)
			draw_arc(centre, 56.0, 0.0, TAU, 64, Color(gold, 0.5), 1.5, true)
			for i in 12:
				var dir := Vector2.UP.rotated(i * TAU / 12.0)
				draw_line(centre + dir * 64.0, centre + dir * 76.0, Color(gold, 0.7), 2.0, true)
		draw_rect(Rect2(-40, 180, 24, 420), Color(0.04, 0.06, 0.09))
		draw_rect(Rect2(-40, 180, 24, 420), Color(gold, 0.5), false, 1.5)
		for k in 14:
			var y := 200.0 + k * 28.0
			draw_line(Vector2(-33, y), Vector2(-24, y + 8), Color(ConceptArt.TEAL, 0.7), 1.5, true)
			draw_line(Vector2(-24, y), Vector2(-30, y + 12), Color(ConceptArt.TEAL, 0.5), 1.5, true)


# The chosen skill's icon: a glowing ring with the glyph inside.
class _GlowIcon extends Control:
	var texture: Texture2D:
		set(value):
			texture = value
			queue_redraw()

	func _draw() -> void:
		var centre := size / 2.0
		# Generated icons (imported files) carry their own ring and glow: drawn as they are.
		if texture and texture.resource_path != "":
			var side := size.y
			draw_texture_rect(texture, Rect2(centre - Vector2(side, side) / 2.0, Vector2(side, side)), false)
			return
		for k in 6:
			draw_circle(centre, 62.0 - k * 4.0, Color(0.3, 0.5, 1.0, 0.05))
		draw_circle(centre, 48.0, Color(0.04, 0.07, 0.16))
		draw_arc(centre, 48.0, 0.0, TAU, 64, ConceptArt.GOLD, 3.0, true)
		draw_arc(centre, 54.0, 0.0, TAU, 64, Color(ConceptArt.GOLD, 0.4), 1.5, true)
		if texture:
			draw_texture_rect(texture, Rect2(centre - Vector2(32, 32), Vector2(64, 64)), false, Color(0.6, 0.75, 1.0))


# A red wax seal with a gold glyph, hanging from a dark ribbon.
class _Seal extends Control:
	func _draw() -> void:
		var art := ConceptArt.painted("wax_seal")
		if art:
			var side := minf(size.x, size.y)
			draw_texture_rect(art, Rect2((size - Vector2(side, side)) / 2.0, Vector2(side, side)), false)
			return
		var centre := Vector2(size.x / 2.0, 34.0)
		draw_rect(Rect2(centre.x - 14, 0, 28, size.y), Color(0.25, 0.08, 0.08))
		for k in 10:
			var a := k * TAU / 10.0
			draw_circle(centre + Vector2.from_angle(a) * 26.0, 7.0, Color(0.55, 0.08, 0.08))
		draw_circle(centre, 28.0, Color(0.62, 0.1, 0.1))
		draw_arc(centre, 20.0, 0.0, TAU, 32, Color(0.85, 0.3, 0.25), 2.0, true)
		draw_texture_rect(ConceptArt.glyph("leaf", ConceptArt.GOLD_BRIGHT), Rect2(centre - Vector2(14, 14), Vector2(28, 28)), false)
