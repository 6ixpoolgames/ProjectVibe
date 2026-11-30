# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base of a screen's data (a view model): what it shows, and the actions it can ask for. The UI reads and binds to it; the game
## fills it and acts on its requests. So the UI never owns game data, and the same data shows in any look.
##
## A game's adapter builds one from its own state (an inventory, a skill tree) and calls [method notify] when that changes; screens
## listening to [signal changed] update. The UI asks for changes through the view model's methods; whether they happen is the game's
## call.
class_name UIViewModel
extends RefCounted

## Something it shows changed. [param what] names the part ("slots", "points"), or is empty for everything.
signal changed(what: StringName)


## Says it changed, so the screens showing it update.
func notify(what := &"") -> void:
	changed.emit(what)
