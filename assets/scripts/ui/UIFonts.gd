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
	# Sci-fi and tech.
	[&"orbitron", "Orbitron", "res://assets/fonts/orbitron/Orbitron-Variable.ttf", "Wide geometric capitals: sci-fi titles and HUD headings."],
	[&"rajdhani", "Rajdhani", "res://assets/fonts/rajdhani/Rajdhani-Regular.ttf", "A narrow, squared sans-serif: compact technical labels."],
	[&"exo_2", "Exo 2", "res://assets/fonts/exo_2/Exo2-Variable.ttf", "A futuristic sans-serif that still reads well as body text."],
	[&"oxanium", "Oxanium", "res://assets/fonts/oxanium/Oxanium-Variable.ttf", "Squared, cut corners: mechs, terminals, sci-fi menus."],
	[&"chakra_petch", "Chakra Petch", "res://assets/fonts/chakra_petch/ChakraPetch-Regular.ttf", "A squared sans-serif with angled cuts: techy UI text."],
	[&"michroma", "Michroma", "res://assets/fonts/michroma/Michroma-Regular.ttf", "Wide, rounded-square letters: clean sci-fi headings."],
	[&"audiowide", "Audiowide", "res://assets/fonts/audiowide/Audiowide-Regular.ttf", "Rounded, retro-future capitals: racing and arcade titles."],
	[&"share_tech_mono", "Share Tech Mono", "res://assets/fonts/share_tech_mono/ShareTechMono-Regular.ttf", "A narrow technical monospace: readouts and terminals."],
	# Cyberpunk and neon.
	[&"tilt_neon", "Tilt Neon", "res://assets/fonts/tilt_neon/TiltNeon-Variable.ttf", "Letters drawn as neon tubes: signs, cyberpunk headings."],
	[&"monoton", "Monoton", "res://assets/fonts/monoton/Monoton-Regular.ttf", "Multi-line neon display capitals: big titles only."],
	[&"bungee", "Bungee", "res://assets/fonts/bungee/Bungee-Regular.ttf", "Heavy street-sign capitals: urban, loud headings."],
	[&"vt323", "VT323", "res://assets/fonts/vt323/VT323-Regular.ttf", "An old terminal's pixel font: hacking screens, logs."],
	[&"major_mono_display", "Major Mono Display", "res://assets/fonts/major_mono_display/MajorMonoDisplay-Regular.ttf", "A geometric monospace display face: stylish codes and titles."],
	# Fantasy and medieval.
	[&"cinzel_decorative", "Cinzel Decorative", "res://assets/fonts/cinzel_decorative/CinzelDecorative-Regular.ttf", "Cinzel with flourished capitals: grand fantasy titles."],
	[&"im_fell_english", "IM Fell English", "res://assets/fonts/im_fell_english/IMFellEnglish-Regular.ttf", "An old printed book face: lore, letters, journals."],
	[&"medieval_sharp", "MedievalSharp", "res://assets/fonts/medieval_sharp/MedievalSharp-Regular.ttf", "A broad-pen medieval hand: signs, quest titles."],
	[&"uncial_antiqua", "Uncial Antiqua", "res://assets/fonts/uncial_antiqua/UncialAntiqua-Regular.ttf", "Celtic uncial letters: druids, old runes, ancient places."],
	[&"pirata_one", "Pirata One", "res://assets/fonts/pirata_one/PirataOne-Regular.ttf", "A blackletter face: dark fantasy and pirate titles."],
	# Cozy and rounded.
	[&"nunito", "Nunito", "res://assets/fonts/nunito/Nunito-Variable.ttf", "A soft, rounded sans-serif: friendly UI text."],
	[&"fredoka", "Fredoka", "res://assets/fonts/fredoka/Fredoka-Variable.ttf", "Round and bubbly: cozy and kids' game headings."],
	[&"baloo_2", "Baloo 2", "res://assets/fonts/baloo_2/Baloo2-Variable.ttf", "Chunky and rounded: playful titles and buttons."],
	[&"quicksand", "Quicksand", "res://assets/fonts/quicksand/Quicksand-Variable.ttf", "Light, rounded geometry: calm, airy UI text."],
	# Readable text.
	[&"noto_sans", "Noto Sans", "res://assets/fonts/noto_sans/NotoSans-Variable.ttf", "A plain sans-serif covering many languages (Latin, Greek, Cyrillic)."],
	[&"source_serif_4", "Source Serif 4", "res://assets/fonts/source_serif_4/SourceSerif4-Variable.ttf", "A clear serif for long reading: books, codex entries."],
	[&"lexend", "Lexend", "res://assets/fonts/lexend/Lexend-Variable.ttf", "Widely spaced for easy reading: another readable choice."],
	# Horror, military, handwritten.
	[&"creepster", "Creepster", "res://assets/fonts/creepster/Creepster-Regular.ttf", "Dripping horror capitals: titles only."],
	[&"black_ops_one", "Black Ops One", "res://assets/fonts/black_ops_one/BlackOpsOne-Regular.ttf", "Heavy military stencil-style capitals."],
	[&"stardos_stencil", "Stardos Stencil", "res://assets/fonts/stardos_stencil/StardosStencil-Regular.ttf", "A stencilled serif: crates, maps, wartime papers."],
	[&"caveat", "Caveat", "res://assets/fonts/caveat/Caveat-Variable.ttf", "Casual handwriting: notes, diaries, margins."],
	# Pixel and monospaced.
	[&"press_start_2p", "Press Start 2P", "res://assets/fonts/press_start_2p/PressStart2P-Regular.ttf", "An 8-bit arcade pixel font. Best at multiples of 8 px."],
	[&"pixelify_sans", "Pixelify Sans", "res://assets/fonts/pixelify_sans/PixelifySans-Variable.ttf", "A readable pixel font with several weights."],
	[&"ibm_plex_mono", "IBM Plex Mono", "res://assets/fonts/ibm_plex_mono/IBMPlexMono-Regular.ttf", "A clean, corporate monospace: data, tables."],
	[&"fira_code", "Fira Code", "res://assets/fonts/fira_code/FiraCode-Variable.ttf", "A monospace made for code: consoles, debug text."],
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
