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

## The layers the player's opacity fades whole when [member UIPlayerSettings.fade_text_too] is on. Menus and dialogs stay solid.
const FADING_LAYERS: Array[UILayers.Layer] = [UILayers.Layer.HUD, UILayers.Layer.WINDOWS]

## Back's order: the top screen of the first of these layers that has one is what Back closes.
const BACK_ORDER: Array[UILayers.Layer] = [UILayers.Layer.MODAL, UILayers.Layer.POPUPS, UILayers.Layer.MENUS, UILayers.Layer.WINDOWS]

## The game's UI setup.
var preset: UIPreset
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


func _ready() -> void:
	# Menus work while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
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
		1.0 if whole else player_settings.panel_opacity)
	for root: Control in _roots.values():
		root.theme = theme
	for layer in _roots:
		_apply_alpha(layer)
	get_tree().root.content_scale_factor = player_settings.ui_scale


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
	screen._on_opened()
	if screen.first_focus:
		screen.first_focus.grab_focus.call_deferred()
	_update_pause()
	_show_top_menu()
	screen_opened.emit(screen)
	return screen


## Closes a screen, given itself or its name. False if it isn't open.
func close(target: Variant) -> bool:
	var screen: UIScreen = target if target is UIScreen else get_screen(target)
	if screen == null or not _open.has(screen):
		return false
	_open.erase(screen)
	screen._on_closed()
	screen.get_parent().remove_child(screen)
	screen.queue_free()
	_update_pause()
	_show_top_menu()
	var top := top_screen()
	if top and top.first_focus:
		top.first_focus.grab_focus.call_deferred()
	screen_closed.emit(screen)
	return true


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
	return _layout().get_value("windows", String(screen_name), Rect2())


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
