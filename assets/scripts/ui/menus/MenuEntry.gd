# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## One entry of a menu ([MenuList]): its text and what choosing it does. Menus are lists of these, so a game adds, removes or
## reorders a menu's entries as data, in the inspector ([member UIPreset.pause_entries] for the pause menu), without a new scene.
## [br][br]
## What it does: closes the menu, opens a screen by name, sends its [member id] to the game ([signal UIManagerSingleton.menu_action],
## for what only the game knows how to do: back to the title, save, load), or quits. With [member confirm_title] set it asks first.
## [codeblock]
## var equipment := MenuEntry.make("Equipment", MenuEntry.Action.OPEN_SCREEN, &"equipment")
## var to_title := MenuEntry.make("Quit to Title", MenuEntry.Action.SEND, &"quit_to_title")
## to_title.confirm_title = "Quit to the title screen?"
## [/codeblock]
class_name MenuEntry
extends Resource

## What choosing it does.
enum Action {
	CLOSE,        ## closes the menu it's in (Resume)
	OPEN_SCREEN,  ## opens the screen named [member target] (Settings: options_menu)
	SEND,         ## sends [member target] to the game through [signal UIManagerSingleton.menu_action]
	QUIT_GAME,    ## quits the game
}

## Its text.
@export var text := ""
## A line saying what it does, as its tooltip. Empty: none.
@export_multiline var tooltip := ""
## What choosing it does.
@export var action := Action.CLOSE
## The screen it opens ([constant Action.OPEN_SCREEN]) or the name it sends ([constant Action.SEND]).
@export var target := &""
## Asks before doing it, with this title ("Quit the game?"). Empty: no question.
@export var confirm_title := ""
## The question's detail ("Anything unsaved is lost.").
@export var confirm_text := ""
## Shown but can't be chosen (a Load with no saves).
@export var disabled := false


## An entry made in code.
static func make(entry_text: String, entry_action := Action.CLOSE, entry_target := &"") -> MenuEntry:
	var entry := MenuEntry.new()
	entry.text = entry_text
	entry.action = entry_action
	entry.target = entry_target
	return entry


## Does what it does, from the screen [param menu] it was chosen in: asking first if it has a question. True if it went ahead.
func run(menu: UIScreen) -> bool:
	if confirm_title != "":
		var choice: int = await UIManager.confirm(confirm_title, confirm_text, PackedStringArray([text, "Cancel"])).chosen
		if choice != 0:
			return false
	match action:
		Action.CLOSE:
			if is_instance_valid(menu):
				menu.close()
		Action.OPEN_SCREEN:
			UIManager.open(target)
		Action.SEND:
			UIManager.menu_action.emit(target)
		Action.QUIT_GAME:
			UIManager.get_tree().quit()
	return true
