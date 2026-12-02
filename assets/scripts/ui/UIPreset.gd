# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A game's UI setup: its skin and its screens by name. The GameMode hands one to [UIManagerSingleton] ([method
## UIManagerSingleton.apply_preset]); with none, the base preset is used, so a game gets a working pause and options menu with nothing set.
class_name UIPreset
extends Resource

## The base screens every preset starts with, by name. A preset's [member screens] adds to them or replaces them.
const BASE_SCREENS := {
	&"pause_menu": "res://assets/scenes/ui/pause_menu.tscn",
	&"options_menu": "res://assets/scenes/ui/options_menu.tscn",
	&"dialogue": "res://assets/scenes/dialogue/dialogue_screen.tscn",
}

## The look. Empty: the game's default skin, or the base skin if there's none.
@export var skin: UISkin

var _fallback_skin: UISkin = null
## The game's screens by name: what [method UIManagerSingleton.open] opens. Added to [constant BASE_SCREENS], replacing any with the
## same name (a game's own pause menu, say).
@export var screens: Dictionary[StringName, PackedScene] = {}
## The screen Escape opens when nothing is open to close. Empty: Escape opens nothing.
@export var pause_screen := &"pause_menu"
## The pause menu's entries, top to bottom ([MenuEntry]). Empty: [method base_pause_entries] (Resume, Settings, Quit). A game lists
## the base entries it keeps and adds its own (Equipment, Quit to Title).
@export var pause_entries: Array[MenuEntry] = []
## The options menu's pages, in order: scripts extending [OptionsPage]. Empty: [constant BASE_OPTION_PAGES]. A game lists the base
## pages it keeps and adds its own.
@export var option_pages: Array[Script] = []

## The base options pages: the UI's, audio's and dialogue's.
const BASE_OPTION_PAGES := [
	"res://assets/scripts/ui/options/InterfaceOptionsPage.gd",
	"res://assets/scripts/audio/AudioOptionsPage.gd",
	"res://assets/scripts/dialogue/DialogueOptionsPage.gd",
]


## The scene for the screen [param screen_name], or null if there's none by that name.
func scene_for(screen_name: StringName) -> PackedScene:
	if screens.has(screen_name):
		return screens[screen_name]
	if BASE_SCREENS.has(screen_name):
		return load(BASE_SCREENS[screen_name])
	return null


## The skin, or the game's default skin ([constant UISkin.DEFAULT_PATH]) if none is set, or the base skin if there's no default.
func skin_in_use() -> UISkin:
	if skin:
		return skin
	# Kept apart from skin, so skin stays empty when the game set none: a level can tell "no skin chosen" from a chosen one.
	if _fallback_skin == null:
		_fallback_skin = load(UISkin.DEFAULT_PATH) if ResourceLoader.exists(UISkin.DEFAULT_PATH) else UISkin.new()
	return _fallback_skin


## The options menu's pages in use: [member option_pages], or the base ones.
func option_pages_in_use() -> Array[Script]:
	if not option_pages.is_empty():
		return option_pages
	var base: Array[Script] = []
	for page_path in BASE_OPTION_PAGES:
		base.append(load(page_path))
	return base


## The pause menu's entries in use: [member pause_entries], or the base ones.
func pause_entries_in_use() -> Array[MenuEntry]:
	return pause_entries if not pause_entries.is_empty() else base_pause_entries()


## The base pause menu's entries: Resume, Settings (the options menu) and Quit (asking first). New ones each call, so a game can
## change its copies.
static func base_pause_entries() -> Array[MenuEntry]:
	var quit := MenuEntry.make("Quit", MenuEntry.Action.QUIT_GAME)
	quit.confirm_title = "Quit the game?"
	quit.confirm_text = "Anything unsaved is lost."
	return [MenuEntry.make("Resume", MenuEntry.Action.CLOSE), MenuEntry.make("Settings", MenuEntry.Action.OPEN_SCREEN, &"options_menu"), quit]
