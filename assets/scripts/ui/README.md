<!-- Written by Claude (claude-opus-5-5), 2026-11-17; rewritten 2026-11-30 for the UI framework: the ui system's overview, beside its code. -->

# UI

The UI framework every game builds its interface from: layers and screens opened by name, windows, menus, popups and dialogs, a HUD, inventories, graphs, skins that restyle everything (art, sounds, transitions), the player's UI settings, and a skin editor to design it all while the game runs.

**Status:** built, tier 0: every step of [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md), plus the skin editor. The look is "60% there" (the owner): working first, fine-tuned later. Tier 1: gamepad navigation, split screen, localisation, and moving other areas' overlays onto it with their owners.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py ui`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md) | The design and its decisions |

## Designing the UI: the skin editor

Open `assets/scenes/samples/ui_sample.tscn` (F6). The **Skin editor** window has a row for every setting of the skin (fonts, sizes, colours, corners, borders, slant, shadow, rarity colours, painted frames, a window overlay, sounds, transitions), each with its description as a tooltip; every change shows at once on everything. **Save** writes the skin into the project (`res://assets/ui/skins/`, when run from the editor), **Load** opens a saved one, **Style** starts from a preset, **Undo** takes back changes, and **Use as game default** makes it what every game without its own skin starts from. The **Widgets** window shows the skin on every kind of control and opens the demos (Inventory, Stash, Quests, Skills); the HUD shows bars and a hotbar. `hud_test_sample` is the HUD on the real game: the arena behind a start menu (offline, host, dedicated, join, settings, match options), with one goblin per player. `sample_framed` (Load) shows an art skin: painted frames, corner ornaments, Cinzel and Literata, sounds.

**Making UI art** (frames, buttons, icons, by hand or with an image generator): follow [docs/ui/UI_ART_STANDARDS.md](../../../docs/ui/UI_ART_STANDARDS.md). It covers sizes, where ornaments may go so frames stretch cleanly, states on one canvas, cutting sheets, measuring margins and handing over. Agents have the workspace skill `ui-art-authoring`.

**Designing a screen** (what players can read and reach): follow [docs/ui/UI_DESIGN_GUIDELINES.md](../../../docs/ui/UI_DESIGN_GUIDELINES.md). `UIGuidelineCheck` tests the measurable rules on a skin or an open screen; `tools/ui_guideline_report.tscn` reports on every skin.

A setting added to `UISkin` appears in the editor by itself.

## The pieces

```
UIManager (autoload)  ── preset: UIPreset (the game's skin and screens by name)
├── HUD        canvas layer 10   HUDScreen: ScreenRegions (nine regions), StatBars, a hotbar...
├── Windows    20                UIWindows: drag, resize, close, front, remembered; content scrolls
├── Menus      30                a stack: only the newest shows (pause, then options)
├── Popups     40                rich tooltips, context menus
├── Modal      50                ConfirmDialog
└── Debug      90                (the diagnostics panels sit above, at 100)
```

**Screens and the manager**
- **`UIManager`** (autoload; class `UIManagerSingleton`): opens screens by name (`open`, `close`, `toggle`), Back and Escape in a fixed order, pausing for screens that ask (never in a networked game), `blocks_game_input()`, the skin and the player's settings, layer fades (`fade_layer`), rich tooltips, UI sounds, open transitions, `confirm`, `context_menu`, `hud()`, `debug_keys`.
- **`UIPreset`**: a game's setup: its skin (or the game's default skin), its screens by name, its pause screen, its options pages.
- **`UIScreen`**: the base of every window and menu: its layer, input mode, pausing, Back; `_on_opened` reads its `view_model`.
- **`UIWindow`**: a floating window (title bar, close, resize grip, front on click, kept on screen, placement remembered, content scrolling both ways), its frame built around a scene's own content.
- **`ConfirmDialog`**: a question on the Modal layer: `var choice: int = await UIManager.confirm("Sell it?", "...", ["Sell", "Keep"]).chosen`.
- **`UITooltipData`** and **`RichTooltip`**: a rich tooltip (title in an accent, icon, body, stats, footer) on any control: `UITooltipData.set_for(control, data)`.
- **`UILayers`**: the layers and their canvas layer values.

**Look**
- **HUD over the world:** `FloatingCombatText` (damage and heal numbers rising off whoever took them; quick hits add up), `Nameplates` (names and Health bars over characters, shown when hurt or picked out) and `PawnWorldHUD`, a GameMode module that feeds both from pawns' Health on every machine.
- **The cursor:** a screen with `shows_cursor` (the default; not the HUD or dialogue beside play) shows the mouse cursor while open; the game's mouse mode (mouse-look) comes back when the last one closes. Games needn't free or capture the mouse for menus.
- **`UIButton`**: a button with the text settings in the inspector (fixed size and width, text group), for buttons placed in scenes.
- **`UITextFit`**: auto-size button text. A button too narrow for its text gets smaller text, and buttons of a group (siblings, or a named group) share the size the tightest needs, so buttons of a kind read alike. It runs on every button in the UI's screens.
- **`UISkin`**: the look as settings, built into the theme every screen uses: fonts and sizes by role (`Body`, `Small`, `Heading`, `Mono`), colours, shapes (corners rounded or bevelled, borders, button slant, shadow), rarity colours, art (nine-slice panel, button and tab frames, each drawn at a set share of its image size so high-resolution art matches the trim around it, and a window overlay); buttons used as tabs take the `Tab` and `TabSelected` variations, sounds (hover, click, open, close, error), the open transition, and a hand-made theme laid over it all. Toggle graphics are drawn in its colours.
- **`UIFonts`**: the fonts the base ships with (Inter, Space Grotesk, Atkinson Hyperlegible, Literata, Cinzel, Silkscreen, JetBrains Mono): [assets/fonts/README.md](../../fonts/README.md).
- **`SkinEditor`** (`tools/`): the editor above, a window any scene can open on any skin.

**Data**
- **`UIViewModel`**: the base of a screen's data (a `changed` signal). The UI never owns game data: a game's adapter fills a view model and acts on its requests.
- **`InventoryViewModel`**, **`ItemView`** (`inventory/`): slots of items; moving (swap, stacks merging, refusals) and actions, with defaults that work alone.
- **`ItemSlot`**, **`ItemGrid`** (`inventory/`): a slot (icon, count, rarity edge, cooldown sweep, tooltip; drag and drop; right-click actions; double-click uses) and a grid that builds only the slots in view.
- **`ListView`**: a list that builds only the rows in view, with custom rows and selection.
- **`GraphViewModel`**, **`GraphNodeView`**, **`NodeGraphView`** (`graph/`): a graph (skill tree, tech tree, map) on a canvas that pans and zooms; nodes styled by state; clicking takes.

**HUD and the rest**
- **`HUDScreen`**, **`ScreenRegions`**, **`StatBar`**, **`PortraitFrame`**, **`StatusEffectBar`**, **`WorldLabels`** (`hud/`): the HUD with nine regions where panels stack, drawn at the player's HUD scale; bars with a trail, a low colour, the skin's meter art and an icon and label inside; a framed or round portrait; the effects on a pawn; labels over things in the world. A screen with `hides_hud` (the pause menu) hides the HUD while it's open.
- **Menus** (`menus/`): `MenuEntry` (an entry as data: its text and what it does: close, open a screen, send a name to the game through `UIManager.menu_action`, quit; asking first if it has a question), `MenuList` (a column of entries, dividers between, the chosen one on the skin's selection plate; hover and keys choose alike), `KeyPromptBar` (key caps and what they do, read from the input map: "[Esc] Back"), `Divider` (the skin's rule art, or a drawn one).
- **Objectives** (`objectives/`): `ObjectiveViewModel` (a heading and objectives, done or not) set by the game on `UIManager.objectives`, and `ObjectivePanel`, which shows it: the HUD's tracker and the pause menu's corner are both one.
- **`DebugKeys`**: debug keys as input actions, warning when two share a key (`UIManager.debug_keys.register(...)`).
- **`UIPlayerSettings`**, **`OptionsPage`** (`options/`): the player's UI settings (scale, panel opacity, fade text too, font) and the options menu's pages (Interface; Audio and Dialogue live with their systems).
- **Base screens** (`assets/scenes/ui/`): `pause_menu` (a column on the left: title, the preset's `pause_entries` or Resume, Settings and Quit, the keys; the objectives bottom right; Quit asks first), `options_menu` (a tab per page), `confirm_dialog`; the preset also names `dialogue` ([dialogue/DialogueScreen](../dialogue/README.md)).
- **`MatchOptionsPanel`**: rows built from the GameMode modules' settings, for a start menu.

## How to use it

**Set up a game's UI.** Make a `UIPreset`, set its skin (or leave it for the game's default) and screens, and from the GameMode: `UIManager.apply_preset(preload("res://my_game/ui_preset.tres"))`.

**Open a screen.** A scene whose root extends `UIScreen` (or `UIWindow`), listed in the preset by name: `UIManager.open(&"inventory", inventory_view_model)`.

**Show an inventory.** Make an `InventoryViewModel` from your items (or extend it so `move` and `actions` ask your game), then `var grid := ItemGrid.new(); grid.bind(inventory)`. Connect `action_requested` to do Use and Drop.

**Show a skill tree.** Fill a `GraphViewModel` (nodes, links, points; extend it for your rules), then `var view := NodeGraphView.new(); view.bind(graph)`.

**Put something on the HUD.** `UIManager.hud().regions.add(panel, ScreenRegions.Region.TOP_LEFT)`.

**Ask the player.** `var choice: int = await UIManager.confirm("Quit?", "Unsaved progress is lost.", ["Quit", "Cancel"]).chosen`.

**Fade the HUD for the game's context** (idle, a cutscene): `UIManager.fade_layer(UILayers.Layer.HUD, 0.3, 0.5)`.

**Keep the game from taking input under a menu.** In a player's input handling: `if UIManager.blocks_game_input(): return`.

## Settings worth knowing

| Setting | Where | Default | What it does |
|---|---|---|---|
| `layer`, `input_mode`, `pauses_game`, `closes_on_back` | `UIScreen` | menus, UI only, off, on | How a screen behaves |
| `default_size`, `placement`, `resizable`, `remember_placement` | `UIWindow` | 360 × 280, centre, on, on | How a window opens and behaves |
| `pause_screen`, `option_pages` | `UIPreset` | `pause_menu`, the base pages | What Escape opens; the options menu's tabs |
| Everything in the skin | `UISkin` | a plain dark look | Tune it in the skin editor |
| `ui_scale`, `hud_scale`, `panel_opacity`, `fade_text_too`, `font` | `UIPlayerSettings` | 1, 1, 1, off, the skin's | The player's own (Options > Interface) |

The project's base size is 1280 × 720, stretch mode `canvas_items`, aspect `expand`: the UI scales with the window.

## Tests

Every test writes settings, window layouts and saved skins to its own `user://` files, never the player's or the project's.

- `tests/ui_framework_selftest`: layers, screens by name, Back's order, pausing and input, player settings, skins, opacity and fades, options pages and their tooltips, windows, the dialogue screen, and the base menus fitting at five window sizes and three UI scales.
- `tests/ui_popups_selftest`: rich tooltips, the confirm dialog, context menus.
- `tests/ui_skin_editor_selftest`: a row per skin setting with its description, changes restyling at once, Undo, styles, saving and loading, the game default.
- `tests/ui_skin_art_selftest`: painted frames as nine-slices with state tints, frame scale, tab frames, toggle graphics, sounds (which, when, on the UI bus), the window overlay, open transitions.
- `tests/ui_inventory_selftest`: moves, stacks and refusals; slots' drag and drop, tooltips and actions; the grid and the list building only what's in view.
- `tests/ui_graph_selftest`: the skill-tree rules; the graph view's nodes, tooltips, taking, zoom, pan and framing.
- `tests/ui_hud_selftest`: the HUD and its regions at several window sizes, stat bars, debug keys, world labels.

`tools/ui/make_sample_art.gd` makes the sample art and the `sample_framed` skin, drawn in code.
