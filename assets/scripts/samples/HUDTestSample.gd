# Written by Claude (claude-opus-5-5), 2026-11-30: runs hud_test_sample.tscn, the HUD test (the owner's request): the arena (this
# extends ArenaSample, so hosting, joining, a dedicated server, respawning, possession and the debug keys all work as there) with the
# UI framework's start menu and HUD in front, fed by the real game. A test bed: what it does for convenience isn't a rule of the base.
#
#   - The start menu (a UIScreen made here): Play offline, Host, Dedicated server, Join an address, Settings (the base options
#     menu), Match options (the arena's MatchOptionsPanel) and Quit. It comes back when a session ends.
#   - One goblin per player: the server gives each player their own PawnSpawner keeping one goblin alive, on a ring around the
#     player start, removed when they leave. Goblins still fight whoever is nearest.
#   - The HUD, on every machine, for the pawn this machine's player has, laid out as the owner's HUD concept
#     (art/ready/ui/runic/concepts/hud.webp), its HP area as the Runeglass sheet's design A (runeglass_hud.webp): bottom left, the
#     Duelist portrait, the name in spaced capitals with Health as numbers, HP and Mana meters with their icons and labels inside
#     (Mana shown for pawns with a Mana stat), the effects above; bottom right, the abilities that
#     answer to a key, keys boxed under them, a cooldown ring with the seconds left (ItemSlots on an InventoryViewModel); top
#     right, the objective with the count slain; a bar alone over each enemy; a red flash when hurt and a notice on dying; floating
#     damage and heal numbers (PawnWorldHUD).
#   - The arena's debug readouts and status lines are off; F3 brings them back.
#   - The characters: the player draws as the Courier and the enemies as Nightshade (CharacterLooks on the PawnAnimator, as the VFX
#     and arena samples use: their clips, sockets and cues, so the abilities' effects play), when art's exports are copied into
#     assets/vfx/samples/characters/ (not committed); without them, the usual capsules. --look=<name> still draws everyone as one.
#   - The look: the Runic skin (art_runic, Codex's set from the art nexus) unless the game has its own, its ability icons on the
#     hotbar.
#   - Sound: a SoundManager and PawnAudio with the placeholder set (assets/audio/placeholder): swings, hits, deaths, jumps, dashes and
#     footsteps, placed in the world, on every machine.
#   - T: the nearest enemy talks, its voice coming from where it stands (the dialogue voice in the world): walk round it, or away.
extends "res://assets/scripts/samples/ArenaSample.gd"

const START_MENU := &"hud_test_start_menu"
const PAWN_SOUNDS := "res://assets/audio/placeholder/pawn_sounds.tres"
## How far from the player start each player's goblin spawner stands, in metres.
const ENEMY_RING := 16.0
## Abilities that don't belong on the hotbar.
const HIDDEN_ACTIONS: Array[StringName] = [&"kill_self"]
## A glyph per action, drawn by the concept mockup's art.
const GLYPHS := {&"primary": "sword", &"secondary": "flame", &"special": "flame", &"jump": "star", &"dash": "arrow", &"sprint": "spiral"}
## Runic's ability icons by action (assets/ui/art/runic); the drawn glyphs above stand in without them.
const RUNIC_ICONS := {&"primary": "sword_slash", &"secondary": "celestial_vortex", &"special": "arcane_burst", &"jump": "arcane_flare",
	&"dash": "rune_bolt", &"sprint": "sprint"}
const RUNIC := "res://assets/ui/art/runic/runic_"
const RUNIC_SKIN := "res://assets/ui/skins/art_runic.tres"
## The characters, from art's exports (assets/vfx/samples/characters/, not committed): [look, rig, portrait, name] for the player's
## pawns and for the enemies.
## The stat the second meter shows (design A's Mana); pawns without it show Health alone.
const MANA := &"Mana"
## The objective tracker's heading (the concept's place name).
const OBJECTIVE_TITLE := "The Arena"
## The pause menu entry's name for going back to the start menu.
const QUIT_TO_TITLE := &"quit_to_title"
const CHARACTERS := "res://assets/vfx/samples/characters/"
const PLAYER_CHARACTER := ["res://assets/scripts/resources/animation/courier_look.tres", "courier_rig.glb", "courier_portrait.png", "Courier"]
const ENEMY_CHARACTER := ["res://assets/scripts/resources/animation/nightshade_look.tres", "nightshade_rig.glb", "nightshade_portrait.png", "Nightshade"]

var _enemy_spawners := {} # peer -> PawnSpawner (server or offline)
var _labels := {} # the goblins, as keys (their plates and numbers are PawnWorldHUD's)
var _slain := 0
var _dead_seen := {} # instance ids of goblins already counted as slain

var _options_filled := false
var _start_status: Label
var _address_field: LineEdit
var _health_bar: StatBar
var _mana_bar: StatBar # the pawn's MANA stat; its row hidden on pawns without one
var _mana_row: Control
var _mana_text: Label
var _health_text: Label
var _objectives := ObjectiveViewModel.new() # the tracker's and the pause menu's
var _tracker: ObjectivePanel
var _objective_back: PanelContainer # the tracker's wash, shown with it
var _notice: Label
var _hint: Label
var _flash: ColorRect
var _hotbar := InventoryViewModel.make(0, "Abilities")
var _hotbar_box: HBoxContainer
var _hotbar_abilities: Array[AbilityBase] = []
var _last_health := -1.0
var _hud_pawn: Pawn = null
var _added_modules: Array[GameModeModule] = [] # the sound modules this level added, removed when it closes
var _preset_before: UIPreset = null # the game's UI preset, given back when this level closes
var _effects: StatusEffectBar
var _player_name: Label
var _portrait: PortraitFrame


func _ready() -> void:
	_use_level_preset() # before anything is drawn
	super()
	_add_sound()
	_show_readouts = false
	_debug_draw.visible = false
	_menu.hide()
	NetworkSession.disconnected.connect(_on_session_ended)
	UIManager.menu_action.connect(_on_menu_action)
	NetworkSession.refused.connect(func(reason: String) -> void: _show_start_menu("Refused: %s" % reason))
	NetworkSession.player_left.connect(_remove_enemy_spawner)
	_build_hud()
	_show_start_menu()


func _process(delta: float) -> void:
	super(delta)
	_status.visible = _show_readouts
	_update_hud()
	_update_labels()


func _exit_tree() -> void:
	super()
	# The match options first: their rows hold the modules they set, which go next.
	UIManager.close(START_MENU) # takes the match options out of it first (see _show_start_menu)
	if is_instance_valid(_options) and _options.get_parent() == null:
		_options.free()
	if _preset_before:
		UIManager.apply_preset(_preset_before)
	if UIManager.objectives == _objectives:
		UIManager.objectives = null
	for module in _added_modules:
		if is_instance_valid(module):
			GameMode.remove_module(module)
	UIManager.close(&"hud")


# The Runic skin for this level, unless the game's preset already has a skin of its own.
func _use_level_preset() -> void:
	_preset_before = UIManager.preset
	var preset := _preset_before.duplicate() as UIPreset
	if preset.skin == null and ResourceLoader.exists(RUNIC_SKIN):
		preset.skin = load(RUNIC_SKIN)
	# The pause menu's entries, as the pause menu concept's: the base Resume, Settings and Quit, with Quit to Title (back to the
	# start menu, which only this level knows how to do) before Quit.
	var entries := UIPreset.base_pause_entries()
	var to_title := MenuEntry.make("Quit to Title", MenuEntry.Action.SEND, QUIT_TO_TITLE)
	to_title.confirm_title = "Quit to the start menu?"
	to_title.confirm_text = "The match ends."
	entries.insert(entries.size() - 1, to_title)
	preset.pause_entries = entries
	UIManager.apply_preset(preset)


# The game's sound for this level: a SoundManager, and pawns' sounds from the placeholder set (unless the game has its own).
func _add_sound() -> void:
	if GameMode.get_module(SoundManager) == null:
		var manager := SoundManager.new()
		manager.name = "SoundManager"
		GameMode.add_module(manager)
		_added_modules.append(manager)
	if GameMode.get_module(PawnWorldHUD) == null:
		var world_hud := PawnWorldHUD.new()
		world_hud.name = "PawnWorldHUD"
		GameMode.add_module(world_hud)
		_added_modules.append(world_hud)
	if GameMode.get_module(PawnAudio) == null:
		var audio := PawnAudio.new()
		audio.name = "PawnAudio"
		audio.sounds = load(PAWN_SOUNDS)
		GameMode.add_module(audio)
		_added_modules.append(audio)


# --- Starting: the arena's, with the start menu closed and a goblin spawner per player ---


func _start_offline() -> void:
	UIManager.close(START_MENU)
	super()
	_add_enemy_spawner(0)


func _host(dedicated: bool = false) -> void:
	UIManager.close(START_MENU)
	super(dedicated)
	if not NetworkSession.is_server():
		_show_start_menu(_status.text) # couldn't host: the arena wrote why


func _join(address: String) -> void:
	UIManager.close(START_MENU)
	super(address)


func _on_player_connected(peer: int) -> void:
	super(peer)
	_add_enemy_spawner(peer)


# The pause menu's Quit to Title: leave the match, back to the start menu.
func _on_menu_action(action: StringName) -> void:
	if action != QUIT_TO_TITLE:
		return
	UIManager.close(&"pause_menu")
	var was_offline := NetworkSession.get_mode() == NetworkSessionSingleton.Mode.OFFLINE
	NetworkSession.leave()
	if was_offline: # leaving an offline match ends no connection, so nothing else says it ended
		_on_session_ended()


func _on_session_ended() -> void:
	_menu.hide() # the arena's own menu shows on disconnecting; this one's start menu replaces it
	for peer in _enemy_spawners.keys():
		_remove_enemy_spawner(peer)
	_show_start_menu("The session ended.")


# Server or offline: a spawner keeping one goblin alive for this player, on a ring around the player start.
func _add_enemy_spawner(peer: int) -> void:
	if NetworkSession.is_client() or _enemy_spawners.has(peer):
		return
	var spawner := PawnSpawner.new()
	spawner.name = "EnemiesFor%d" % peer
	spawner.pawn_type = "goblin"
	spawner.keep_alive = 1
	spawner.respawn_ticks = 180
	spawner.scatter_radius = 2.0
	var angle := _enemy_spawners.size() * 2.39996 # the golden angle, so players' spawners spread out
	var start: Node3D = $Spawning/PlayerStart
	spawner.position = start.position + Vector3(sin(angle), 0.0, cos(angle)) * ENEMY_RING
	$Spawning.add_child(spawner)
	spawner.look_at(start.global_position, Vector3.UP)
	_enemy_spawners[peer] = spawner


func _remove_enemy_spawner(peer: int) -> void:
	var spawner: PawnSpawner = _enemy_spawners.get(peer)
	_enemy_spawners.erase(peer)
	if not is_instance_valid(spawner):
		return
	spawner.active = false
	if NetworkSession.is_server():
		for pawn in spawner.get_alive():
			var entity := pawn.get_network_entity()
			if entity:
				NetworkSession.despawn(entity.entity_id)
	spawner.queue_free()


# --- The start menu ---


# The arena calls this from its _ready: the match options go in the start menu instead of under its own buttons. The panel outlives
# each start menu (the arena refreshes it when a session ends), moving into each new one.
func _build_match_options() -> void:
	_options = MatchOptionsPanel.new()
	_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _show_start_menu(message := "") -> void:
	if UIManager.is_open(START_MENU):
		_start_status.text = message
		return
	var screen := UIScreen.new()
	screen.name = "HUDTestStartMenu"
	screen.layer = UILayers.Layer.MENUS
	screen.closes_on_back = false
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := Panel.new()
	dim.theme_type_variation = UISkin.DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(centre)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.text = "HUD test"
	title.theme_type_variation = UISkin.HEADING
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var about := Label.new()
	about.text = "The arena: you are the Courier, with a Nightshade (a goblin drawn as her) for each player."
	about.theme_type_variation = UISkin.SMALL
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(about)
	var offline := _menu_button(box, "Play offline", "Play alone on this machine.", _start_offline)
	_menu_button(box, "Host", "Host a game others can join (port %d)." % _port, func() -> void: _host())
	_menu_button(box, "Dedicated server", "Host with no player of your own, as a game's server would run.", func() -> void: _host(true))
	var join_row := HBoxContainer.new()
	box.add_child(join_row)
	_address_field = LineEdit.new()
	_address_field.text = _address.text
	_address_field.placeholder_text = "Server address"
	_address_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_address_field)
	var join := Button.new()
	join.text = "Join"
	join.tooltip_text = "Join the game hosted at this address."
	join.pressed.connect(func() -> void:
		_address.text = _address_field.text
		_join(_address_field.text))
	join_row.add_child(join)
	_menu_button(box, "Settings", "Interface, audio and dialogue settings.", func() -> void: UIManager.open(&"options_menu"))
	var options_toggle := _menu_button(box, "Match options", "The host's settings for the match.", Callable())
	options_toggle.toggle_mode = true
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(420, 260)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.visible = false
	box.add_child(scroll)
	scroll.add_child(_options)
	options_toggle.toggled.connect(func(on: bool) -> void:
		scroll.visible = on
		if on:
			_options.refresh())
	_menu_button(box, "Quit", "Close the game.", func() -> void: get_tree().quit())
	_start_status = Label.new()
	_start_status.text = message
	_start_status.theme_type_variation = UISkin.SMALL
	_start_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_start_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_start_status)
	screen.first_focus = offline
	# The match options outlive the screen: taken out before it's freed.
	screen.tree_exiting.connect(func() -> void:
		if _options.get_parent():
			_options.get_parent().remove_child(_options))
	UIManager.open_screen(screen, null, START_MENU)
	# Its sections once it's in the tree: they look up the autoloads by path.
	if not _options_filled:
		_options_filled = true
		_options.add_section("This level (host and offline)", self, _level_match_options())
		_options.add_from_game_mode()
		_options.add_from_autoloads()


func _menu_button(box: Container, text: String, tooltip: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	if action.is_valid():
		button.pressed.connect(action)
	box.add_child(button)
	return button


# --- The HUD ---


func _build_hud() -> void:
	var regions := UIManager.hud().regions
	_flash = ColorRect.new()
	_flash.color = Color(0.8, 0.05, 0.05, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	UIManager.hud().add_child(_flash)
	UIManager.hud().move_child(_flash, 0)
	# Laid out as the HUD concept (art/ready/ui/runic/concepts/hud.webp). Top right: the objective, a title over a gold rule.
	var objective_back := PanelContainer.new() # a dark wash behind it, so it reads over a bright sky
	var wash := StyleBoxFlat.new()
	wash.bg_color = Color(0.04, 0.05, 0.08, 0.32)
	wash.set_corner_radius_all(16)
	wash.set_content_margin_all(10)
	wash.shadow_color = Color(0.04, 0.05, 0.08, 0.22)
	wash.shadow_size = 18
	objective_back.add_theme_stylebox_override(&"panel", wash)
	objective_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tracker := ObjectivePanel.new() # shows UIManager.objectives, as the pause menu's corner does
	tracker.title_size = 24
	tracker.rule_width = 280
	objective_back.add_child(tracker)
	_objective_back = objective_back
	_tracker = tracker
	_objectives.title = OBJECTIVE_TITLE
	_objectives.set_objectives(PackedStringArray(["Clear the arena"]))
	UIManager.objectives = _objectives
	regions.add(objective_back, ScreenRegions.Region.TOP_RIGHT)
	# Top left, faint: the test's keys (the concept keeps the screen clear; a game would put them in its menus).
	_hint = Label.new()
	_hint.theme_type_variation = UISkin.HUD_SMALL
	_hint.text = "Esc: menu    T: the nearest enemy talks    Tab: possess an enemy    U: let go and fly    F3: debug readouts"
	_hint.modulate.a = 0.75
	regions.add(_hint, ScreenRegions.Region.TOP_LEFT)
	_notice = Label.new()
	_notice.theme_type_variation = UISkin.HUD_TEXT
	_notice.add_theme_font_size_override(&"font_size", 34)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	regions.add(_notice, ScreenRegions.Region.CENTER)
	# Bottom left: the player, as the Runeglass HUD sheet's design A (art/ready/ui/runic/concepts/runeglass_hud.webp): the Duelist
	# portrait; the name in spaced capitals with Health as numbers over the bars; the HP and Mana meters in the Runeglass art with
	# their icon and label inside, overlapping the frame's edge, Mana set a little further left with its numbers beside it. The
	# effects on the pawn above.
	_effects = StatusEffectBar.new()
	_effects.badge_size = 22
	regions.add(_effects, ScreenRegions.Region.BOTTOM_LEFT)
	var panel := HBoxContainer.new()
	panel.add_theme_constant_override(&"separation", -30) # the meters' frames lie over the portrait frame's right edge
	_portrait = PortraitFrame.new()
	_portrait.custom_minimum_size = Vector2(124, 124)
	panel.add_child(_portrait)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 2)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(column)
	var heading := HBoxContainer.new()
	_player_name = Label.new()
	_player_name.theme_type_variation = UISkin.HUD_TEXT
	_player_name.add_theme_font_size_override(&"font_size", 24)
	_player_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_player_name)
	_health_text = Label.new()
	_health_text.theme_type_variation = UISkin.HUD_TEXT
	_health_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heading.add_child(_health_text)
	column.add_child(_indented(heading, 44, 16))
	_health_bar = _meter("HP", "icon_health", "bar_fill_health", Vector2(330, 30))
	column.add_child(_indented(_health_bar, 14, 0))
	var mana_row := HBoxContainer.new()
	mana_row.add_theme_constant_override(&"separation", 10)
	_mana_bar = _meter("MANA", "icon_mana", "bar_fill_mana", Vector2(300, 30))
	mana_row.add_child(_mana_bar)
	_mana_text = Label.new()
	_mana_text.theme_type_variation = UISkin.HUD_TEXT
	mana_row.add_child(_mana_text)
	column.add_child(mana_row)
	_mana_row = mana_row
	regions.add(panel, ScreenRegions.Region.BOTTOM_LEFT, 1)
	# Bottom right: the abilities, keys boxed under them.
	_hotbar_box = HBoxContainer.new()
	_hotbar_box.add_theme_constant_override(&"separation", 10)
	regions.add(_hotbar_box, ScreenRegions.Region.BOTTOM_RIGHT)
	# Over enemies: a bar alone, no name.
	var world_hud: PawnWorldHUD = GameMode.get_module(PawnWorldHUD)
	if world_hud and world_hud.nameplates:
		world_hud.nameplates.show_names = false
		world_hud.nameplates.meter_art = false
		world_hud.nameplates.bar_width = 120.0
		world_hud.nameplates.bar_height = 8.0


# A Runeglass meter: the set's fill art, its icon and label inside, no readout (the numbers sit beside it).
func _meter(label: String, icon: String, fill: String, bar_size: Vector2) -> StatBar:
	var bar := StatBar.new()
	bar.custom_minimum_size = bar_size
	bar.show_readout = false
	bar.label = label
	if ResourceLoader.exists(RUNIC + icon + ".png"):
		bar.label_icon = load(RUNIC + icon + ".png")
	if ResourceLoader.exists(RUNIC + fill + ".png"):
		bar.fill_texture = load(RUNIC + fill + ".png")
	return bar


# [param control] moved in from the left by [param left] and from the right by [param right], in pixels.
func _indented(control: Control, left: int, right: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", left)
	margin.add_theme_constant_override(&"margin_right", right)
	margin.add_child(control)
	return margin


func _update_hud() -> void:
	var hud := UIManager.hud()
	var pawn := GameMode.possession_coordinator.get_pawn_of() if GameMode.possession_coordinator else null
	hud.visible = pawn != null and not UIManager.is_open(START_MENU)
	if pawn == null:
		_hud_pawn = null
		return
	if pawn != _hud_pawn:
		_hud_pawn = pawn
		_last_health = -1.0
		_rebuild_hotbar(pawn)
		_effects.pawn = pawn
		var character: Array = ENEMY_CHARACTER if _is_npc(pawn) else PLAYER_CHARACTER
		_player_name.text = character[3].to_upper() + (" (POSSESSED)" if _is_npc(pawn) else "")
		if not _player_name.has_theme_font_override(&"font"): # spaced capitals, as drawn
			var spaced := FontVariation.new()
			spaced.base_font = _player_name.get_theme_font(&"font")
			spaced.spacing_glyph = 2
			_player_name.add_theme_font_override(&"font", spaced)
		var picture: String = CHARACTERS + character[2]
		_portrait.portrait = load(picture) if ResourceLoader.exists(picture) else (load(RUNIC + "portrait_briar.png")
			if ResourceLoader.exists(RUNIC + "portrait_briar.png") else null)
		_health_bar.snap()
		_mana_bar.snap()
	# Health, and a red flash when it drops.
	var health := pawn.status_manager.get_stat(StatusManager.HEALTH) if pawn.status_manager else null
	if health:
		_health_bar.max_value = health.value
		_health_bar.value = health.current
		if _last_health >= 0.0 and health.current < _last_health - 0.01:
			_flash.color.a = clampf(0.15 + (_last_health - health.current) / maxf(health.value, 1.0), 0.0, 0.45)
		_last_health = health.current
		_health_text.text = "%d / %d" % [roundi(health.current), roundi(health.value)]
	var mana := pawn.status_manager.get_stat(MANA) if pawn.status_manager else null
	_mana_row.visible = mana != null
	if mana:
		_mana_bar.max_value = mana.value
		_mana_bar.value = mana.current
		_mana_text.text = "%d / %d" % [roundi(mana.current), roundi(mana.value)]
	_flash.color.a = move_toward(_flash.color.a, 0.0, get_process_delta_time() * 0.9)
	_notice.text = "You fell. Reviving..." if pawn.is_dead() else ""
	_update_hotbar()
	_objectives.set_text(0, "Clear the arena    %d slain" % _slain)
	# Read each frame, not on the tracker's visibility_changed: a lambda holding the wash outlived it as the game quit (the HUD
	# outlives this level), an error at exit.
	_objective_back.visible = _tracker.visible


# A slot per ability that answers to a key, on this pawn.
func _rebuild_hotbar(pawn: Pawn) -> void:
	for child in _hotbar_box.get_children():
		child.queue_free()
	_hotbar_abilities.clear()
	if pawn.ability_manager == null:
		return
	for ability in pawn.ability_manager.get_abilities():
		var action := ability.settings.trigger_action if ability.settings else &""
		if action != &"" and not action in HIDDEN_ACTIONS:
			_hotbar_abilities.append(ability)
	_hotbar = InventoryViewModel.make(_hotbar_abilities.size(), "Abilities")
	for i in _hotbar_abilities.size():
		var ability := _hotbar_abilities[i]
		var action := ability.settings.trigger_action
		var view := ItemView.new()
		view.id = StringName(ability.name)
		view.name = String(ability.name).capitalize()
		var runic_icon: String = RUNIC + "icon_" + String(RUNIC_ICONS.get(action, "")) + ".png"
		view.icon = load(runic_icon) if RUNIC_ICONS.has(action) and ResourceLoader.exists(runic_icon) \
			else ConceptArt.glyph(GLYPHS.get(action, "gem"), Color(0.95, 0.9, 0.8))
		view.description = "Key: %s" % _key_text(action)
		_hotbar.set_item(i, view)
		var column := VBoxContainer.new()
		var slot := ItemSlot.new()
		slot.custom_minimum_size = Vector2(56, 56)
		slot.cooldown_style = ItemSlot.CooldownStyle.RING
		slot.show_rarity = false
		slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		slot.bind(_hotbar, i)
		column.add_child(slot)
		var key := KeyPromptBar.key_cap({"Left click": "LMB", "Right click": "RMB"}.get(_key_text(action), _key_text(action)))
		key.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(key)
		_hotbar_box.add_child(column)


# Each slot's cooldown sweep (and charges as its count).
func _update_hotbar() -> void:
	for i in _hotbar_abilities.size():
		var ability := _hotbar_abilities[i]
		if not is_instance_valid(ability):
			continue
		var view := _hotbar.item(i)
		var total := maxi(ability.cooldown_ticks, 1)
		var share := clampf(float(ability.cooldown_ticks_left()) / total, 0.0, 1.0)
		var count := ability.charges_left() if ability.uses_charges() else 1
		if not is_equal_approx(share, view.cooldown) or count != view.count:
			view.cooldown = share
			view.cooldown_seconds = ability.cooldown_ticks_left() * TickDriver.get_tick_dt()
			view.count = count
			view.max_stack = 9 if ability.uses_charges() else 1
			_hotbar.refresh(i)


# The key the player's controller reads for an ability's action, as text ("Space", "Left Mouse Button").
func _key_text(action: StringName) -> String:
	var controller: PlayerController = GameMode.possession_coordinator.controller if GameMode.possession_coordinator else null
	var input_action: StringName = controller.action_keys.get(action, &"") if controller else &""
	if input_action == &"" or not InputMap.has_action(input_action):
		return String(action)
	var events := InputMap.action_get_events(input_action)
	if events.is_empty():
		return String(action)
	var text := events[0].as_text().replace(" (Physical)", "").replace(" - Physical", "")
	return {"Left Mouse Button": "Left click", "Right Mouse Button": "Right click"}.get(text, text)


# --- Goblins: a label each, and counting the slain ---


func _on_entity_spawned(entity: NetworkEntity) -> void:
	super(entity)
	var pawn := entity.get_parent() as Pawn
	if pawn == null:
		return
	if _look_override == null:
		var character: Array = ENEMY_CHARACTER if _is_npc(pawn) else PLAYER_CHARACTER
		if ResourceLoader.exists(CHARACTERS + character[1]): # the look needs art's rig; without it, the capsule
			_draw_as(pawn, load(character[0]))
			pawn.set_meta(PawnWorldHUD.NAME_META, character[3])
	if not _is_npc(pawn):
		return
	_labels[pawn] = true
	# By id through a bound method, not a lambda holding the pawn: as a game quits, a pawn can say it's leaving while it's being
	# freed, and a lambda's hold on it is gone by then (an error at quit).
	pawn.tree_exiting.connect(_forget_goblin.bind(pawn.get_instance_id()))


func _forget_goblin(pawn_id: int) -> void:
	for key in _labels.keys():
		if not is_instance_valid(key) or key.get_instance_id() == pawn_id:
			_labels.erase(key)


func _update_labels() -> void:
	for pawn: Pawn in _labels.keys():
		if not is_instance_valid(pawn):
			_labels.erase(pawn)
			continue
		if pawn.is_dead() and not _dead_seen.has(pawn.get_instance_id()):
			_dead_seen[pawn.get_instance_id()] = true
			_slain += 1


func _display_name(pawn: Pawn) -> String:
	return PawnWorldHUD.display_name(pawn)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_T:
		_goblin_talks()
		return
	super(event)


# The nearest goblin says something, its voice placed at it.
func _goblin_talks() -> void:
	var pawn := GameMode.possession_coordinator.get_pawn_of() if GameMode.possession_coordinator else null
	var nearest: Pawn = null
	for other: Pawn in _labels:
		if is_instance_valid(other) and not other.is_dead() and pawn and (nearest == null or
				other.global_position.distance_squared_to(pawn.global_position) < nearest.global_position.distance_squared_to(pawn.global_position)):
			nearest = other
	if nearest == null:
		return
	var speaker := DialogueSpeaker.make(ENEMY_CHARACTER[3], Color(0.75, 0.5, 0.9))
	speaker.voice = VoiceProfile.new()
	speaker.voice.base_pitch_hz = 230.0
	var lines: Array[DialogueLine] = [DialogueLine.make("A courier, this far out? Whatever you carry, it's mine now.", speaker),
		DialogueLine.make("Turn round and you'll still hear me. Walk off and I'll be a whisper.", speaker)]
	DialogueScreen.say(lines, nearest)


func _keys_text() -> String:
	return super() + "    Esc: menu"
