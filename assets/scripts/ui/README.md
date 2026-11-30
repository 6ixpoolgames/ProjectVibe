<!-- Written by Claude (claude-opus-5-5), 2026-11-17; rewritten 2026-11-30 for the UI framework: the ui system's overview, beside its code. -->

# UI

The UI framework every game builds its menus from: layers, screens opened by name, Back and pause, the player's UI settings, and skins that restyle everything. Also the start menu's match options.

**Status:** partly built, tier 0: steps 1 and 2 of [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md) (the foundation, windows), plus the options menu's pages, panel opacity, context fades and tooltips. Not yet: rich tooltips and the confirm dialog, skins with art and sounds, view models and the inventory, the skill tree, the HUD's regions. Gamepad navigation, split screen and localisation are tier 1.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py ui`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md) | The design and the build order |

## The pieces

```
UIManager (autoload)  ── preset: UIPreset (the game's skin and screens by name)
├── HUD        canvas layer 10
├── Windows    20
├── Menus      30   a stack: only the newest shows
├── Popups     40
├── Modal      50
└── Debug      90   (the diagnostics panels sit above, at 100)
```

- **`UIManager`** (the autoload; class `UIManagerSingleton`): opens screens by name (`open`, `close`, `toggle`), decides what Back (Escape) closes, pauses the game for screens that ask (never in a networked game), says when the game shouldn't take input (`blocks_game_input()`), and styles everything with the preset's skin and the player's settings.
- **`UIPreset`**: a game's UI setup: its skin, its screens by name (added to the base pause and options menus, or replacing them), and the screen Escape opens. The GameMode hands it to the `UIManager` (`apply_preset`).
- **`UIScreen`**: the base of every window and menu. Its layer, whether it takes the game's input, whether it pauses, whether Back closes it, what gets focus; `_on_opened` reads its `view_model` (the data it shows).
- **`UISkin`**: the look as dials, built into the theme every screen uses: fonts (text, heading, numbers) and sizes; colours; corners (size, rounded or bevelled), borders (panels and buttons, their colour), a button slant and a shadow; margins. The base default is near-square with a thin border. Font roles are type variations: `Body` (default), `Small`, `Heading`, `Mono`. `theme_overrides` lays a hand-made theme (painted frames, anything else) over it.
- **`UIWindow`**: a floating window: a title bar to drag it by, a close button, a resize grip, and content that scrolls when it's bigger than the window. Several open at once; a click brings one to the front; they stay on screen (on resizes and UI scale changes too) and open where the player last left them (`user://ui_layout.cfg`). A window's scene is a `UIWindow` root with its content as children: the frame is added around them, so nothing is inherited.
- **`OptionsPage`**: one tab of the options menu, rows of settings each with a label and a tooltip (`add_slider`, `add_choice`, `add_toggle`). The base pages: Interface (`InterfaceOptionsPage`: UI scale, panel opacity, fade text too, font), Audio (`audio/AudioOptionsPage`: a volume per bus) and Dialogue (`dialogue/DialogueOptionsPage`: text speed, instant text, character voices). A preset lists its pages (`option_pages`).
- **`UIPlayerSettings`**: the player's UI scale (0.75 to 2), panel opacity (0.2 to 1: how solid backgrounds are), whether the opacity fades text too (the HUD and windows fade whole; menus never do), and font (the skin's, or Atkinson Hyperlegible), saved in `user://ui_settings.cfg`.
- **`UILayers`**: the layers and their canvas layer values: one place that orders everything drawn over the game.
- **Base screens** (`assets/scenes/ui/`): `pause_menu` (Resume, Options, Quit) and `options_menu` (a tab per options page). The base preset also names `dialogue` ([dialogue/DialogueScreen](../dialogue/README.md)).
- **`MatchOptionsPanel`**: rows built from the GameMode modules' settings, for a start menu.

- **`UIFonts`**: the fonts the base ships with, by id (Inter, Space Grotesk, Atkinson Hyperlegible, Literata, Cinzel, Silkscreen, JetBrains Mono), each with what it suits. In `assets/fonts/` with their licences (all SIL Open Font License 1.1): [assets/fonts/README.md](../../fonts/README.md).

## How to use it

**Open a screen.** Make a scene whose root extends `UIScreen`, add it to the game's preset under a name, then:
```gdscript
UIManager.open(&"inventory", inventory_view_model)
UIManager.toggle(&"map")
```

**Set up a game's UI.** Make a `UIPreset` (`.tres`), set its skin and screens, and from the GameMode: `UIManager.apply_preset(preload("res://my_game/ui_preset.tres"))`. With none, the base preset gives the pause and options menus.

**Restyle.** Change the skin's dials in the inspector, or give it a `theme_overrides` theme. Screens never set colours or fonts: a label picks a role with `theme_type_variation = &"Small"` (or `Heading`, `Mono`); a menu's backdrop is a `Panel` with `&"Dim"`.

**Make a window.** A scene whose root is a `UIWindow`, its content as children; set `title`, `default_size`, `placement`. Or in code: `var window := UIWindow.new()`, add children, `UIManager.open_screen(window, data, &"my_window")`.

**Fade the HUD for the game's context** (idle, a cutscene): `UIManager.fade_layer(UILayers.Layer.HUD, 0.3, 0.5)`, and `fade_layer(..., 1.0)` to bring it back. It multiplies with the player's opacity setting.

**Add an options page.** Extend `OptionsPage`, set `title` in `_init`, fill it in `_build` (each row with a tooltip), save in `save`; list it in the preset's `option_pages` with the base pages to keep.

**Keep the game from taking input under a menu.** In a player's input handling: `if UIManager.blocks_game_input(): return`.

## Settings worth knowing

| Setting | Where | Default | What it does |
|---|---|---|---|
| `layer`, `input_mode`, `pauses_game`, `closes_on_back` | `UIScreen` | menus, UI only, off, on | How a screen behaves |
| `pause_screen` | `UIPreset` | `pause_menu` | What Escape opens when nothing is open to close; empty for nothing |
| `body_size`, `small_size`, `heading_size`, `mono_size` | `UISkin` | 18, 14, 26, 16 | Text sizes at 1280 × 720 and UI scale 1 |
| `corner_radius`, `corner_style`, `border_width`, `button_border_width`, `button_skew`, `shadow_size` | `UISkin` | 2, rounded, 1, 0, 0, 0 | The shapes: corner size and cut, borders, slant, shadow |
| `text_color`, `panel_color`, `button_color`, `accent_color`, `dim_color` | `UISkin` | dark panels, light text, blue accent | The base look |
| `ui_scale`, `panel_opacity`, `fade_text_too`, `font` | `UIPlayerSettings` | 1, 1, off, the skin's | The player's own (Options > Interface) |
| `default_size`, `placement`, `resizable`, `remember_placement` | `UIWindow` | 360 × 280, centre, on, on | How a window opens and behaves |

The project's base size is 1280 × 720, stretch mode `canvas_items`, aspect `expand` (`project.godot`): the UI scales with the window.

## Tests

`tests/ui_framework_selftest`: the layers and their order; opening, closing and toggling by name; Back's order (dialogs, popups, menus, windows; a dialog Back can't close holds it; with nothing open, the pause menu); only the top menu showing; pausing and blocking the game's input; the player's settings (scale, font, saving and loading, kept apart from the player's own file); skins (dials, a hand-made theme over them, a preset replacing a base screen); panel opacity, fading text too and context fades; the options pages (in order, every row with a tooltip, saving on close); windows (frame, placement, staying on screen, front, remembered placement, content scrolling both ways); the dialogue screen (HUD layer, pausing, Escape, closing itself, a very long line scrolling within its share of the screen); and the base menus fitting on screen at five window sizes and three UI scales. Every test file goes to its own `user://` path, never the player's.

`ui_sample` (`assets/scenes/samples/`) shows it: Escape for the pause menu, then Options; a **Skin** window changes the look live (style presets Sharp, Rounded, Thin line, Bevelled, Slanted; every shape dial; fonts from the catalog; sizes; colours; Save skin to the user folder), and a **Widgets** window shows the changes. `-- --open=pause_menu,options_menu` opens screens at start and `--style=Bevelled` picks a style (for screenshots).
