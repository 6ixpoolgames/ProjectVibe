# Written by Claude (claude-opus-5-5), 2026-11-30: runs hud_test_sample.tscn, the HUD test (the owner's request): the arena (this
# extends ArenaSample, so hosting, joining, a dedicated server, respawning, possession and the debug keys all work as there) with the
# UI framework's start menu and HUD in front, fed by the real game. A test bed: what it does for convenience isn't a rule of the base.
#
#   - The start menu (a UIScreen made here): Play offline, Host, Dedicated server, Join an address, Settings (the base options
#     menu), Match options (the arena's MatchOptionsPanel) and Quit. It comes back when a session ends.
#   - One goblin per player: the server gives each player their own PawnSpawner keeping one goblin alive, on a ring around the
#     player start, removed when they leave. Goblins still fight whoever is nearest.
#   - The HUD, on every machine, for the pawn this machine's player has: Health (StatBar), the abilities that answer to a key with
#     their key and a cooldown sweep (ItemSlots on an InventoryViewModel), the nearest goblin's Health at the top, goblins slain, a
#     red flash when hurt and a notice on dying. A name and Health over each goblin (WorldLabels).
#   - The arena's debug readouts and status lines are off; F3 brings them back.
#   - Sound: a SoundManager and PawnAudio with the placeholder set (assets/audio/placeholder): swings, hits, deaths, jumps, dashes and
#     footsteps, placed in the world, on every machine.
#   - T: the nearest goblin talks, its voice coming from where it stands (the dialogue voice in the world): walk round it, or away.
extends "res://assets/scripts/samples/ArenaSample.gd"

const START_MENU := &"hud_test_start_menu"
const PAWN_SOUNDS := "res://assets/audio/placeholder/pawn_sounds.tres"
## How far from the player start each player's goblin spawner stands, in metres.
const ENEMY_RING := 16.0
## Abilities that don't belong on the hotbar.
const HIDDEN_ACTIONS: Array[StringName] = [&"kill_self"]
## A glyph per action, drawn by the concept mockup's art.
const GLYPHS := {&"primary": "sword", &"secondary": "flame", &"special": "flame", &"jump": "star", &"dash": "arrow", &"sprint": "spiral"}

var _enemy_spawners := {} # peer -> PawnSpawner (server or offline)
var _labels := {} # Pawn -> Label3D over each goblin
var _slain := 0
var _dead_seen := {} # instance ids of goblins already counted as slain

var _options_filled := false
var _start_status: Label
var _address_field: LineEdit
var _health_bar: StatBar
var _target_bar: StatBar
var _target_name: Label
var _target_box: VBoxContainer
var _slain_label: Label
var _notice: Label
var _hint: Label
var _flash: ColorRect
var _hotbar := InventoryViewModel.make(0, "Abilities")
var _hotbar_box: HBoxContainer
var _hotbar_abilities: Array[AbilityBase] = []
var _last_health := -1.0
var _hud_pawn: Pawn = null
var _added_modules: Array[GameModeModule] = [] # the sound modules this level added, removed when it closes


func _ready() -> void:
	super()
	_add_sound()
	_show_readouts = false
	_debug_draw.visible = false
	_menu.hide()
	NetworkSession.disconnected.connect(_on_session_ended)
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
	for module in _added_modules:
		if is_instance_valid(module):
			GameMode.remove_module(module)
	UIManager.close(START_MENU) # takes the match options out of it first (see _show_start_menu)
	UIManager.close(&"hud")
	if is_instance_valid(_options) and _options.get_parent() == null:
		_options.free()


# The game's sound for this level: a SoundManager, and pawns' sounds from the placeholder set (unless the game has its own).
func _add_sound() -> void:
	if GameMode.get_module(SoundManager) == null:
		var manager := SoundManager.new()
		manager.name = "SoundManager"
		GameMode.add_module(manager)
		_added_modules.append(manager)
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
	about.text = "The arena, with a goblin for each player."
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
	_hint = Label.new()
	_hint.theme_type_variation = UISkin.HUD_SMALL
	_hint.text = "Esc: menu    T: the nearest goblin talks    Tab: possess a goblin    U: let go and fly    F3: debug readouts"
	regions.add(_hint, ScreenRegions.Region.TOP_LEFT)
	_slain_label = Label.new()
	_slain_label.theme_type_variation = UISkin.HUD_TEXT
	regions.add(_slain_label, ScreenRegions.Region.TOP_RIGHT)
	_target_box = VBoxContainer.new()
	_target_name = Label.new()
	_target_name.theme_type_variation = UISkin.HUD_TEXT
	_target_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_box.add_child(_target_name)
	_target_bar = StatBar.new()
	_target_bar.custom_minimum_size = Vector2(320, 14)
	_target_box.add_child(_target_bar)
	regions.add(_target_box, ScreenRegions.Region.TOP)
	_notice = Label.new()
	_notice.theme_type_variation = UISkin.HUD_TEXT
	_notice.add_theme_font_size_override(&"font_size", 34)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	regions.add(_notice, ScreenRegions.Region.CENTER)
	_health_bar = StatBar.new()
	_health_bar.custom_minimum_size = Vector2(280, 22)
	regions.add(_health_bar, ScreenRegions.Region.BOTTOM_LEFT)
	_hotbar_box = HBoxContainer.new()
	_hotbar_box.add_theme_constant_override(&"separation", 6)
	regions.add(_hotbar_box, ScreenRegions.Region.BOTTOM)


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
	# Health, and a red flash when it drops.
	var health := pawn.status_manager.get_stat(StatusManager.HEALTH) if pawn.status_manager else null
	if health:
		_health_bar.max_value = health.value
		_health_bar.value = health.current
		if _last_health >= 0.0 and health.current < _last_health - 0.01:
			_flash.color.a = clampf(0.15 + (_last_health - health.current) / maxf(health.value, 1.0), 0.0, 0.45)
		_last_health = health.current
	_flash.color.a = move_toward(_flash.color.a, 0.0, get_process_delta_time() * 0.9)
	_notice.text = "You fell. Reviving..." if pawn.is_dead() else ""
	_update_hotbar()
	# The nearest living goblin.
	var nearest: Pawn = null
	for other: Pawn in _labels:
		if is_instance_valid(other) and not other.is_dead() and (nearest == null or
				other.global_position.distance_squared_to(pawn.global_position) < nearest.global_position.distance_squared_to(pawn.global_position)):
			nearest = other
	_target_box.visible = nearest != null
	if nearest:
		var target_health := nearest.status_manager.get_stat(StatusManager.HEALTH)
		_target_name.text = "%s    %d m" % [_display_name(nearest), roundi(nearest.global_position.distance_to(pawn.global_position))]
		_target_bar.max_value = target_health.value
		_target_bar.value = target_health.current
	_slain_label.text = "Goblins slain %d" % _slain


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
		view.icon = ConceptArt.glyph(GLYPHS.get(action, "gem"), Color(0.95, 0.9, 0.8))
		view.description = "Key: %s" % _key_text(action)
		_hotbar.set_item(i, view)
		var column := VBoxContainer.new()
		var slot := ItemSlot.new()
		slot.custom_minimum_size = Vector2(52, 52)
		slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		slot.bind(_hotbar, i)
		column.add_child(slot)
		var key := Label.new()
		key.text = _key_text(action)
		key.theme_type_variation = UISkin.HUD_SMALL
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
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
	if pawn == null or not _is_npc(pawn):
		return
	var label := WorldLabels.make(_display_name(pawn), 2.3)
	pawn.add_child(label)
	_labels[pawn] = label
	pawn.tree_exiting.connect(func() -> void: _labels.erase(pawn))


func _update_labels() -> void:
	for pawn: Pawn in _labels.keys():
		if not is_instance_valid(pawn):
			_labels.erase(pawn)
			continue
		var label: Label3D = _labels[pawn]
		var health := pawn.status_manager.get_stat(StatusManager.HEALTH) if pawn.status_manager else null
		if pawn.is_dead():
			label.visible = false
			if not _dead_seen.has(pawn.get_instance_id()):
				_dead_seen[pawn.get_instance_id()] = true
				_slain += 1
			continue
		label.visible = true
		if health:
			label.text = "%s\n%d / %d" % [_display_name(pawn), roundi(health.current), roundi(health.value)]


func _display_name(pawn: Pawn) -> String:
	return "Goblin" if _is_npc(pawn) else String(pawn.name)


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
	var goblin := DialogueSpeaker.make("Goblin", Color(0.9, 0.45, 0.35))
	goblin.voice = VoiceProfile.new()
	goblin.voice.base_pitch_hz = 150.0
	var lines: Array[DialogueLine] = [DialogueLine.make("Oi! You there. This is our hill, and nobody walks on it without paying.", goblin),
		DialogueLine.make("Turn round and I'll still be shouting. Walk off and you'll barely hear me.", goblin)]
	DialogueScreen.say(lines, nearest)


func _keys_text() -> String:
	return super() + "    Esc: menu"
