# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The fonts that ship with the base, by id: what skins and the player's font setting choose from. Each is in
## [code]assets/fonts/<folder>/[/code] with its licence (all SIL Open Font License 1.1).
##
## A game adds its own fonts by setting them on its skin directly ([member UISkin.body_font] and the others); this list is the base's
## choice, for designers trying looks and for players choosing a readable font.
class_name UIFonts
extends RefCounted

## Godot's built-in font: the default when a skin sets none.
const DEFAULT := &"default"

## The catalog: id, name shown, file (empty for Godot's default), and what it suits.
const CATALOG := [
	[&"default", "Godot default (Open Sans)", "", "A neutral sans-serif, Godot's built-in font."],
	[&"inter", "Inter", "res://assets/fonts/inter/Inter-Variable.ttf", "A modern sans-serif made for screens: clean UI text."],
	[&"space_grotesk", "Space Grotesk", "res://assets/fonts/spacegrotesk/SpaceGrotesk-Variable.ttf", "A geometric sans-serif with a slightly technical, sci-fi feel."],
	[&"atkinson", "Atkinson Hyperlegible", "res://assets/fonts/atkinson_hyperlegible/AtkinsonHyperlegible-Regular.ttf", "Designed so letters are hard to mix up: the readable choice."],
	[&"literata", "Literata", "res://assets/fonts/literata/Literata-Variable.ttf", "A book serif: story text, journals, letters."],
	[&"cinzel", "Cinzel", "res://assets/fonts/cinzel/Cinzel-Variable.ttf", "Classical Roman capitals: fantasy titles and headings (capitals only)."],
	[&"silkscreen", "Silkscreen", "res://assets/fonts/silkscreen/Silkscreen-Regular.ttf", "A pixel font: retro and pixel-art games. Best at sizes that are multiples of 8."],
	[&"jetbrains_mono", "JetBrains Mono", "res://assets/fonts/jetbrains_mono/JetBrainsMono-Regular.ttf", "Monospaced: numbers, tables, timers."],
]


## Every font's id, in the catalog's order.
static func ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for entry in CATALOG:
		result.append(entry[0])
	return result


## The name shown for a font.
static func display_name(id: StringName) -> String:
	var entry := _entry(id)
	return entry[1] if not entry.is_empty() else String(id)


## What a font suits, for a tooltip.
static func description(id: StringName) -> String:
	var entry := _entry(id)
	return entry[3] if not entry.is_empty() else ""


## The font itself, or null for Godot's default (or an unknown id, with a warning).
static func font(id: StringName) -> Font:
	var entry := _entry(id)
	if entry.is_empty():
		push_warning("UIFonts: no font '%s' in the catalog" % id)
		return null
	return load(entry[2]) if not String(entry[2]).is_empty() else null


## The id of a font loaded from the catalog, or [constant DEFAULT] if it's null or not one of them.
static func id_of(loaded: Font) -> StringName:
	if loaded == null:
		return DEFAULT
	for entry in CATALOG:
		if entry[2] == loaded.resource_path:
			return entry[0]
	return DEFAULT


static func _entry(id: StringName) -> Array:
	for entry in CATALOG:
		if entry[0] == id:
			return entry
	return []
