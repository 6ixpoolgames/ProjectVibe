# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The UI's layers, bottom to top, and the [CanvasLayer] value each one sits at: one place that orders everything drawn over the game.
##
## [UIManagerSingleton] makes one canvas layer per layer. Something drawn outside it (the diagnostics panels) picks a value from
## here too, so nothing has to guess what's above what.
class_name UILayers
extends RefCounted

## The layers, bottom to top.
enum Layer {
	HUD, ## The player's HUD: always on, never takes the game's input.
	WINDOWS, ## Floating windows, several open at once (inventory, character, skill tree).
	MENUS, ## Full-screen menus, one on top of another (pause, then options).
	POPUPS, ## Dropdowns, context menus and tooltips: above whatever opened them.
	MODAL, ## Dialogs that must be answered before anything below.
	DEBUG, ## Debug overlays.
}

## Each layer's [member CanvasLayer.layer] value, by [enum Layer].
const VALUES := {Layer.HUD: 10, Layer.WINDOWS: 20, Layer.MENUS: 30, Layer.POPUPS: 40, Layer.MODAL: 50, Layer.DEBUG: 90}
## The diagnostics panels' value, above every UI layer.
const DIAGNOSTICS := 100
## Fades, loading screens and fatal errors: above everything.
const TOP := 120


## A layer's name, for messages ("MENUS").
static func name_of(layer: Layer) -> String:
	return Layer.keys()[layer]
