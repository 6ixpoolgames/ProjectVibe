# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The UI: every window and menu opens through it (the [code]UIManager[/code] autoload). It keeps one canvas layer per
## [enum UILayers.Layer], opens screens by name from the game's [UIPreset], decides what Back (Escape) closes, pauses the game for
## screens that ask, says when the game shouldn't take input, and styles everything with the preset's skin and the player's settings.
## Menus are a stack: only the newest shows. Windows, popups and dialogs all show at once, newest in front.
##
## A game sets it up once, usually from its GameMode: [code]UIManager.apply_preset(preload("res://my_game/ui_preset.tres"))[/code].
## With no preset, the base one gives a pause menu and an options menu.
## [codeblock]
## UIManager.open(&"inventory", inventory_view_model)
## UIManager.close(&"inventory")
## if UIManager.blocks_game_input(): return   # in a player's input handling
## [/codeblock]
class_name UIManagerSingleton
extends Node

## A screen opened.
signal screen_opened(screen: UIScreen)
## A screen closed.
signal screen_closed(screen: UIScreen)
## A menu entry asked the game to do something only it knows how to ([constant MenuEntry.Action.SEND]): [param action] is the
## entry's target ("quit_to_title", "save"). The game connects to it.
signal menu_action(action: StringName)
## [member objectives] was set to another view model (or none).
signal objectives_changed

## The layers the player's opacity fades whole when [member UIPlayerSettings.fade_text_too] is on. Menus and dialogs stay solid.
const FADING_LAYERS: Array[UILayers.Layer] = [UILayers.Layer.HUD, UILayers.Layer.WINDOWS]

## The layers whose screens animate as they open and play the open and close sounds: not the HUD or debug overlays.
const ANIMATED_LAYERS: Array[UILayers.Layer] = [UILayers.Layer.WINDOWS, UILayers.Layer.MENUS, UILayers.Layer.MODAL]

## Back's order: the top screen of the first of these layers that has one is what Back closes.
const BACK_ORDER: Array[UILayers.Layer] = [UILayers.Layer.MODAL, UILayers.Layer.POPUPS, UILayers.Layer.MENUS, UILayers.Layer.WINDOWS]

## The game's UI setup.
var preset: UIPreset
## What the player is doing now, for every [ObjectivePanel] (the HUD's tracker, the pause menu's corner). The game sets it; a new
## scene clears it, as it belonged to the level that set it. Null: none shown.
var objectives: ObjectiveViewModel = null:
	set(value):
		if value != objectives:
			objectives = value
			objectives_changed.emit()
## The player's UI settings (scale and font), loaded from the user folder.
var player_settings: UIPlayerSettings
## Where the player's UI settings are saved. Tests point it elsewhere, so they never change the player's own.
var player_settings_path := UIPlayerSettings.PATH
## Where windows' remembered placements are saved. Tests point it elsewhere too.
var window_layout_path := "user://ui_layout.cfg"

## The theme every screen is drawn with: the skin's, with the player's font.
var theme: Theme

var _layers := {}
var _roots := {}
# Open screens, oldest first.
var _open: Array[UIScreen] = []
var _paused_by_ui := false
var _window_layout: ConfigFile = null
# Each layer's context fade (fade_layer), multiplied with the player's opacity, and the tween moving it.
var _context_alpha := {}
var _fade_tweens := {}
# The rich tooltip: the panel, the control it's for, and how long the pointer has rested there.
var _tooltip: RichTooltip = null
var _tooltip_control: Control = null
var _tooltip_rest := 0.0
## Debug keys as input actions, in one registry that warns when two share a key.
var debug_keys := DebugKeys.new()
## The last UI sound played, by kind (hover, click, open, close, error); empty before any.
var last_sound := &""
## Auto-sizes and aligns the text of every button in the UI's screens, by the skin's settings.
var text_fit := UITextFit.new()
var _sound_player: AudioStreamPlayer = null # the one that played last
var _sound_players: Array[AudioStreamPlayer] = []
var _next_sound_player := 0
var _project_scale_mode := -1
var _cursor_held := false # the cursor is shown for open screens
var _mode_before := Input.MOUSE_MODE_VISIBLE # the game's mouse mode to give back when they close
var _game_mode := Input.MOUSE_MODE_VISIBLE # the game's mouse mode, as last seen with no such screen open # the window's stretch mode from the project, kept to go back to from manual scaling
var _hovered_button: BaseButton = null


func _ready() -> void:
	# Menus work while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(close_all)
	get_tree().scene_changed.connect(func() -> void: objectives = null)
	preset = UIPreset.new()
	set_player_settings(UIPlayerSettings.load_settings(player_settings_path))


## Uses [param new_preset] from now on (null: the base preset), restyling what's open.
func apply_preset(new_preset: UIPreset) -> void:
	preset = new_preset if new_preset else UIPreset.new()
	restyle()


## Uses [param settings] as the player's settings, restyling now and whenever they change.
func set_player_settings(settings: UIPlayerSettings) -> void:
	if player_settings and player_settings.changed.is_connected(restyle):
		player_settings.changed.disconnect(restyle)
	player_settings = settings
	player_settings.changed.connect(restyle)
	restyle()


## Saves the player's UI settings to [member player_settings_path].
func save_player_settings() -> Error:
	return player_settings.save_settings(player_settings_path)


## Builds the theme again from the skin and the player's settings, and applies it and the UI scale.
func restyle() -> void:
	# With text fading too, the whole layer fades instead, so backgrounds stay solid within it rather than fading twice.
	var whole := player_settings.fade_text_too
	theme = preset.skin_in_use().build_theme(player_settings.font == UIPlayerSettings.UIFont.READABLE,
		1.0 if whole else player_settings.panel_opacity, player_settings.backdrop_opacity)
	for root: Control in _roots.values():
		root.theme = theme
	for layer in _roots:
		_apply_alpha(layer)
	var skin := preset.skin_in_use()
	text_fit.alignment = skin.button_text_alignment as HorizontalAlignment
	text_fit.min_share = skin.button_text_min_share
	text_fit.min_size = skin.button_text_min_size
	text_fit.fixed_width = skin.fixed_button_width if skin.fixed_size_buttons else 0
	for root: Control in _roots.values():
		text_fit.refresh(root)
	_apply_scale()


func _process(delta: float) -> void:
	_update_cursor()
	var viewport := get_viewport()
	var hovered: Control = viewport.call(&"gui_get_hovered_control") if viewport and viewport.has_method(&"gui_get_hovered_control") else null
	update_tooltip(hovered, viewport.get_mouse_position() if viewport else Vector2.ZERO, delta)
	var button := hovered as BaseButton
	if button != _hovered_button:
		_hovered_button = button
		if button and not button.disabled:
			play_sound(&"hover")


# A click on an enabled button (or Enter on a focused one) plays the click sound. Watched, not taken: the button still gets it.
func _input(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
		if _hovered_button and not _hovered_button.disabled:
			play_sound(&"click")
	elif event.is_action_pressed(&"ui_accept") and not event.is_echo():
		var focused := get_viewport().gui_get_focus_owner() as BaseButton
		if focused and not focused.disabled:
			play_sound(&"click")


# The UI scale: with the window (the project's stretch mode: the UI keeps its share of the screen at any resolution) times the
# player's scale, or manual (no stretch: the UI keeps its pixel size, so a bigger screen shows more around it) at the player's
# scale alone.
func _apply_scale() -> void:
	var root := get_tree().root
	if _project_scale_mode < 0:
		_project_scale_mode = root.content_scale_mode
	root.content_scale_mode = _project_scale_mode as Window.ContentScaleMode if player_settings.scale_with_window \
		else Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_factor = player_settings.ui_scale
	var hud_screen := get_screen(&"hud") as HUDScreen
	if hud_screen:
		hud_screen.hud_scale = player_settings.hud_scale


## True while an open screen wants the mouse cursor ([member UIScreen.shows_cursor]): a menu, a dialog, a window.
func wants_cursor() -> bool:
	for screen in _open:
		if screen.shows_cursor and screen.visible:
			return true
	return false


# Shows the cursor while a screen wants it, and gives the game back its mouse mode after. It runs each frame, so a game that
# captures the mouse while a menu is open (possessing a pawn, say) is corrected at once, and that capture is what comes back.
# The mode given back is the one seen the frame before the first screen opened: a key that freed the mouse as it opened the menu
# (Escape) doesn't count, so Resume returns to mouse-look.
func _update_cursor() -> void:
	if wants_cursor():
		if not _cursor_held:
			_cursor_held = true
			_mode_before = _game_mode
		elif Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			_mode_before = Input.mouse_mode # the game asked for this meanwhile
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if _cursor_held:
		_cursor_held = false
		Input.mouse_mode = _mode_before
	_game_mode = Input.mouse_mode


## The game's mouse mode the UI gives back when the last screen wanting the cursor closes, or the game's own now when none is open.
func mouse_mode_after_menus() -> Input.MouseMode:
	return _mode_before if _cursor_held else Input.mouse_mode


# Every button that joins one of the UI's layers gets its text fitted and aligned.
func _on_node_added(node: Node) -> void:
	var button := node as Button
	if button == null:
		return
	for root: Control in _roots.values():
		if root.is_ancestor_of(button):
			text_fit.watch(button)
			return


## Plays one of the skin's UI sounds on the UI bus: [code]hover[/code], [code]click[/code], [code]open[/code], [code]close[/code] or
## [code]error[/code]. False if the skin has none for it.
func play_sound(kind: StringName) -> bool:
	var skin := preset.skin_in_use()
	var stream: AudioStream = skin.get(String(kind) + "_sound")
	if stream == null:
		return false
	# A few players taking turns: setting a playing player's stream stops it, so one player cut each sound off with the next.
	if _sound_players.is_empty():
		for i in 4:
			var player := AudioStreamPlayer.new()
			player.name = "Sounds" if i == 0 else "Sounds%d" % i
			add_child(player)
			_sound_players.append(player)
	_sound_player = _sound_players[_next_sound_player]
	_next_sound_player = (_next_sound_player + 1) % _sound_players.size()
	_sound_player.bus = AudioBuses.name_or_master(AudioBuses.UI)
	_sound_player.volume_db = skin.sound_volume_db
	_sound_player.stream = stream
	_sound_player.play()
	last_sound = kind
	return true


## Shows the rich tooltip ([UITooltipData]) of [param hovered] once the pointer has rested on it for Godot's tooltip delay, at
## [param pointer]; hides it when the pointer leaves. What each frame does; a gamepad's focus can call it the same way.
func update_tooltip(hovered: Control, pointer: Vector2, delta: float) -> void:
	# A tooltip's own control, or the nearest parent that has one (an icon inside a slot).
	var target := hovered
	while target and UITooltipData.of(target) == null:
		target = target.get_parent() as Control
	if target != _tooltip_control:
		_tooltip_control = target
		_tooltip_rest = 0.0
		if _tooltip:
			_tooltip.visible = false
	if target == null:
		return
	_tooltip_rest += delta
	var delay: float = ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.5)
	if _tooltip_rest < delay:
		return
	if _tooltip == null:
		_ensure_layers()
		_tooltip = RichTooltip.new()
		_roots[UILayers.Layer.POPUPS].add_child(_tooltip)
	if not _tooltip.visible:
		_tooltip.show_for(UITooltipData.of(target), pointer)
	else:
		_tooltip.place(pointer)


## The rich tooltip panel showing now, or null.
func shown_tooltip() -> RichTooltip:
	return _tooltip if _tooltip and _tooltip.visible else null


## Asks a question on the Modal layer, above everything, and gives back the dialog: [code]var choice: int = await
## UIManager.confirm("Quit?", "Unsaved progress is lost.").chosen[/code]. [param choices] are its buttons, left to right; Back (Escape)
## picks [param cancel_choice] (-1: the last).
func confirm(title: String, text: String, choices := PackedStringArray(["OK", "Cancel"]), cancel_choice := -1) -> ConfirmDialog:
	var dialog: ConfirmDialog = load(ConfirmDialog.SCENE).instantiate()
	dialog.setup(title, text, choices, cancel_choice if cancel_choice >= 0 else choices.size() - 1)
	open_screen(dialog, null, &"confirm_dialog")
	return dialog


## A right-click menu at [param at] (the pointer, by default): [param items] are labels, or "-" for a separator. It reports the
## chosen item's index through its [signal PopupMenu.index_pressed] and frees itself once closed.
func context_menu(items: PackedStringArray, at := Vector2(-1, -1)) -> PopupMenu:
	_ensure_layers()
	var menu := PopupMenu.new()
	for item in items:
		if item == "-":
			menu.add_separator()
		else:
			menu.add_item(item)
	menu.theme = theme
	menu.popup_hide.connect(menu.queue_free)
	_roots[UILayers.Layer.POPUPS].add_child(menu)
	var position := at if at.x >= 0.0 else get_viewport().get_mouse_position()
	menu.popup(Rect2i(Vector2i(position), Vector2i.ZERO))
	return menu


## Fades a whole layer (text and all) to [param alpha] over [param seconds], for the game's context: the HUD fading while the player
## is idle or in a cutscene, windows fading in combat. It multiplies with the player's own opacity setting, never replacing it.
## [code]fade_layer(UILayers.Layer.HUD, 1.0)[/code] brings it back.
func fade_layer(layer: UILayers.Layer, alpha: float, seconds := 0.25) -> void:
	_ensure_layers()
	var target := clampf(alpha, 0.0, 1.0)
	if _fade_tweens.has(layer) and is_instance_valid(_fade_tweens[layer]):
		(_fade_tweens[layer] as Tween).kill()
	if seconds <= 0.0:
		_set_context_alpha(target, layer)
		return
	var tween := create_tween()
	tween.tween_method(_set_context_alpha.bind(layer), float(_context_alpha.get(layer, 1.0)), target, seconds)
	_fade_tweens[layer] = tween


## A layer's context fade, from [method fade_layer] (1 when it hasn't been faded).
func layer_fade(layer: UILayers.Layer) -> float:
	return _context_alpha.get(layer, 1.0)


## Opens the screen named [param screen_name] in the preset, with [param view_model] as its data. If it's already open, brings it to
## the front of its layer instead. Null, with a warning, if the preset has no screen by that name.
func open(screen_name: StringName, view_model: Variant = null) -> UIScreen:
	var already := get_screen(screen_name)
	if already:
		if already.layer == UILayers.Layer.MENUS:
			# A menu lower in the stack (the pause menu, from options): back to it, closing the menus above it, as Back would.
			for screen in _open.duplicate():
				if screen != already and screen.layer == UILayers.Layer.MENUS and _open.find(screen) > _open.find(already):
					close(screen)
		else:
			bring_to_front(already)
		return already
	var scene := preset.scene_for(screen_name)
	var screen := scene.instantiate() as UIScreen if scene else null
	if screen == null:
		push_warning("UIManager: no screen named '%s' in the preset (or its scene isn't a UIScreen)" % screen_name)
		return null
	return open_screen(screen, view_model, screen_name)


## Opens a screen made in code. [param screen_name] defaults to the node's name.
func open_screen(screen: UIScreen, view_model: Variant = null, screen_name := &"") -> UIScreen:
	_ensure_layers()
	screen.screen_name = screen_name if screen_name != &"" else StringName(screen.name)
	screen.view_model = view_model
	_roots[screen.layer].add_child(screen)
	_open.append(screen)
	# A screen freed or taken out any other way than close() is forgotten too, so it never holds the pause or the input.
	screen.tree_exited.connect(_on_screen_gone.bind(screen), CONNECT_ONE_SHOT)
	screen._on_opened()
	if screen.first_focus:
		_focus_later(screen.first_focus)
	_update_pause()
	_show_top_menu()
	_update_cursor()
	if screen.layer in ANIMATED_LAYERS:
		_play_open_transition(screen)
		play_sound(&"open")
	screen_opened.emit(screen)
	return screen


## Closes every open screen: a scene change does this, as the screens belonged to the scene that opened them (the pause menu's
## Quit to the title, say). The HUD opens again on its next use.
func close_all() -> void:
	for screen in _open.duplicate():
		close(screen)


# A screen that left the tree without close() (freed directly, or its layer emptied): forget it as close() would.
func _on_screen_gone(screen: UIScreen) -> void:
	if not _open.has(screen):
		return # close() took it out first
	if not is_inside_tree() or multiplayer == null:
		_open.erase(screen) # the game is shutting down and taking everything with it: nothing to update
		return
	_open.erase(screen)
	_update_pause()
	_show_top_menu()
	_update_cursor()
	screen_closed.emit(screen)


## Closes a screen, given itself or its name. False if it isn't open.
func close(target: Variant) -> bool:
	var screen: UIScreen = target if target is UIScreen else get_screen(target)
	if screen == null or not _open.has(screen):
		return false
	_open.erase(screen)
	screen._on_closed()
	screen.get_parent().remove_child(screen)
	screen.queue_free()
	if screen.layer in ANIMATED_LAYERS:
		play_sound(&"close")
	_update_pause()
	_show_top_menu()
	_update_cursor()
	var top := top_screen()
	if top and top.first_focus:
		_focus_later(top.first_focus)
	screen_closed.emit(screen)
	return true


# Focus at the end of the frame, once the screen is laid out; skipped if by then it's gone, hidden or can't take focus (a screen
# closed in the same frame it opened, say). The control goes by id to a bound method, not held in a lambda: a level closing its
# screens as the game quits queued a focus whose control was freed before it ran ("Lambda capture at index 0 was freed" at exit).
func _focus_later(control: Control) -> void:
	_focus_now.bind(control.get_instance_id()).call_deferred()


func _focus_now(control_id: int) -> void:
	var control := instance_from_id(control_id) as Control
	if control and control.is_visible_in_tree() and control.focus_mode != Control.FOCUS_NONE:
		control.grab_focus()


## The player's HUD, opened on first use: its [member HUDScreen.regions] take the HUD's panels.
func hud() -> HUDScreen:
	var existing := get_screen(&"hud") as HUDScreen
	return existing if existing else open_screen(HUDScreen.new(), null, &"hud") as HUDScreen


## Opens the screen if it's closed, closes it if it's open. The screen if it's now open, else null.
func toggle(screen_name: StringName, view_model: Variant = null) -> UIScreen:
	if close(screen_name):
		return null
	return open(screen_name, view_model)


## True if a screen of that name is open.
func is_open(screen_name: StringName) -> bool:
	return get_screen(screen_name) != null


## The open screen of that name, or null.
func get_screen(screen_name: StringName) -> UIScreen:
	for screen in _open:
		if screen.screen_name == screen_name:
			return screen
	return null


## The screens open, oldest first.
func open_screens() -> Array[UIScreen]:
	return _open.duplicate()


## The screen Back would close: the newest on the highest of [constant BACK_ORDER]'s layers that has one. Null if none.
func top_screen() -> UIScreen:
	for layer in BACK_ORDER:
		for i in range(_open.size() - 1, -1, -1):
			if _open[i].layer == layer:
				return _open[i]
	return null


## What Back (Escape) does: closes the top screen (or, if it can't be closed by Back, does nothing, as a dialog waits for its
## answer); with nothing open, opens the preset's pause screen. True if Back was used.
func back() -> bool:
	var top := top_screen()
	if top:
		if top.closes_on_back:
			close(top)
		return true
	if preset.pause_screen != &"" and preset.scene_for(preset.pause_screen):
		open(preset.pause_screen)
		return true
	return false


## True while an open screen takes all input ([constant UIScreen.InputMode.UI_ONLY]): a player's input handling skips the game then.
func blocks_game_input() -> bool:
	for screen in _open:
		if screen.input_mode == UIScreen.InputMode.UI_ONLY:
			return true
	return false


## The window in front at [param point] (in the viewport's coordinates), or null.
func window_at(point: Vector2) -> UIWindow:
	for i in range(_open.size() - 1, -1, -1):
		var window := _open[i] as UIWindow
		if window and window.is_visible_in_tree() and window.get_global_rect().has_point(point):
			return window
	return null


## Where the window named [param screen_name] was last left (position and size), or an empty rectangle if it never was.
func window_placement(screen_name: StringName) -> Rect2:
	return SettingsFileReader.rect(_layout(), "windows", String(screen_name), Rect2())


## Remembers where the window named [param screen_name] is, for the next time it opens, and saves it.
func remember_window_placement(screen_name: StringName, rect: Rect2) -> void:
	_layout().set_value("windows", String(screen_name), rect)
	_window_layout.save(window_layout_path)


## Forgets every window's placement (and loads them again from [member window_layout_path] when next asked).
func forget_window_placements() -> void:
	_window_layout = null


## The canvas layer for [param layer], made on first use.
func layer_node(layer: UILayers.Layer) -> CanvasLayer:
	_ensure_layers()
	return _layers[layer]


# Escape reaches it last: autoloads are first in the tree, and unhandled input goes to the last nodes first, so a scene that uses
# Escape itself still gets it.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not event.is_echo() and back():
		get_viewport().set_input_as_handled()


# Bound with the layer last, as tween_method passes the value first.
func _set_context_alpha(alpha: float, layer: UILayers.Layer) -> void:
	_context_alpha[layer] = alpha
	_apply_alpha(layer)


func _apply_alpha(layer: UILayers.Layer) -> void:
	if not _roots.has(layer):
		return
	var alpha: float = _context_alpha.get(layer, 1.0)
	if player_settings.fade_text_too and layer in FADING_LAYERS:
		alpha *= player_settings.panel_opacity
	(_roots[layer] as Control).modulate.a = alpha


# The skin's open transition: a fade, a short slide up, or a slight scale up, all with a fade, as strong as its transition_strength.
# A menu replacing another (Options from the pause menu) keeps the backdrop as it was: only what's in front of it moves, so the
# game behind doesn't flash undimmed. Tweened on the screen itself, so it stops if the screen closes first.
func _play_open_transition(screen: UIScreen) -> void:
	var skin := preset.skin_in_use()
	var strength := skin.transition_strength
	if skin.open_transition == UISkin.Transition.NONE or skin.transition_seconds <= 0.0 or strength <= 0.0:
		return
	var replacing := false
	for other in _open:
		if other != screen and other.layer == screen.layer and screen.layer == UILayers.Layer.MENUS:
			replacing = true
	var moving: Array[Control] = []
	if replacing:
		for child in screen.get_children():
			if child is Control and (child as Control).theme_type_variation != UISkin.DIM:
				moving.append(child)
	else:
		moving.append(screen)
	var seconds := skin.transition_seconds
	var tween := screen.create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	for control in moving:
		control.modulate.a = 1.0 - strength
		tween.tween_property(control, ^"modulate:a", 1.0, seconds)
		match skin.open_transition:
			UISkin.Transition.SLIDE_UP:
				var resting := control.position
				control.position.y += 48.0 * strength
				tween.tween_property(control, ^"position", resting, seconds)
			UISkin.Transition.SCALE:
				control.pivot_offset = control.size / 2.0
				control.scale = Vector2.ONE * (1.0 - 0.12 * strength)
				tween.tween_property(control, ^"scale", Vector2.ONE, seconds)


func _layout() -> ConfigFile:
	if _window_layout == null:
		_window_layout = ConfigFile.new()
		_window_layout.load(window_layout_path)
	return _window_layout


func _ensure_layers() -> void:
	if not _layers.is_empty():
		return
	for layer: UILayers.Layer in UILayers.Layer.values():
		var canvas := CanvasLayer.new()
		canvas.name = UILayers.name_of(layer).capitalize().replace(" ", "")
		canvas.layer = UILayers.VALUES[layer]
		add_child(canvas)
		var root := Control.new()
		root.name = "Root"
		root.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.theme = theme
		canvas.add_child(root)
		_layers[layer] = canvas
		_roots[layer] = root
		_apply_alpha(layer)


## Moves an open screen in front of the others on its layer (and newest, for Back).
func bring_to_front(screen: UIScreen) -> void:
	for other in _open:
		if other.layer > screen.layer and other.input_mode == UIScreen.InputMode.UI_ONLY and other.visible:
			return # a menu or dialog above it has the input: it stays where it is
	_open.erase(screen)
	_open.append(screen)
	screen.get_parent().move_child(screen, -1)
	_show_top_menu()


# Menus are a stack: only the newest shows, so options don't draw over a half-hidden pause menu. The ones below come back as it closes.
func _show_top_menu() -> void:
	var top_menu: UIScreen = null
	for screen in _open:
		if screen.layer == UILayers.Layer.MENUS:
			top_menu = screen
	for screen in _open:
		if screen.layer == UILayers.Layer.MENUS:
			screen.visible = screen == top_menu
	# The HUD's layer hides while a screen that asks is open (the pause menu), and comes back when the last closes.
	var hide_hud := false
	for screen in _open:
		hide_hud = hide_hud or screen.hides_hud
	if _roots.has(UILayers.Layer.HUD):
		(_roots[UILayers.Layer.HUD] as Control).visible = not hide_hud


# The game is paused while a screen that asks is open, unless the game is networked: the UI never pauses a network game.
func _update_pause() -> void:
	var wanted := false
	for screen in _open:
		wanted = wanted or screen.pauses_game
	var peer := multiplayer.multiplayer_peer
	if peer and not peer is OfflineMultiplayerPeer:
		wanted = false
	var tree := get_tree()
	if wanted and not tree.paused:
		tree.paused = true
		_paused_by_ui = true
	elif not wanted and _paused_by_ui:
		tree.paused = false
		_paused_by_ui = false
