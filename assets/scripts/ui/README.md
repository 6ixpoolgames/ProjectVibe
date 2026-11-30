<!-- Written by Claude (claude-opus-5-5), 2026-11-17; rewritten 2026-11-30 for the UI framework: the ui system's overview, beside its code. -->

# UI

The UI framework every game builds its menus from: layers, screens opened by name, Back and pause, the player's UI settings, and skins that restyle everything. Also the start menu's match options.

**Status:** partly built, tier 0: step 1 of [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md) (the foundation). Not yet: windows, popups and tooltips, skins with art and sounds, view models and the inventory, the skill tree, the HUD. Gamepad navigation, split screen and localisation are tier 1.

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
- **`UISkin`**: the look as dials (fonts, sizes, colours, corners, margins), built into the theme every screen uses. Font roles are type variations: `Body` (default), `Small`, `Heading`, `Mono`. `theme_overrides` lays a hand-made theme (painted frames, anything else) over it.
- **`UIPlayerSettings`**: the player's UI scale (0.75 to 2) and font (the skin's, or Atkinson Hyperlegible), saved in `user://ui_settings.cfg`.
- **`UILayers`**: the layers and their canvas layer values: one place that orders everything drawn over the game.
- **Base screens** (`assets/scenes/ui/`): `pause_menu` (Resume, Options, Quit) and `options_menu` (UI scale, font).
- **`MatchOptionsPanel`**: rows built from the GameMode modules' settings, for a start menu.

Fonts are in `assets/fonts/` with their licences (both SIL Open Font License 1.1): JetBrains Mono (numbers and tables) and Atkinson Hyperlegible (the readable choice).

## How to use it

**Open a screen.** Make a scene whose root extends `UIScreen`, add it to the game's preset under a name, then:
```gdscript
UIManager.open(&"inventory", inventory_view_model)
UIManager.toggle(&"map")
```

**Set up a game's UI.** Make a `UIPreset` (`.tres`), set its skin and screens, and from the GameMode: `UIManager.apply_preset(preload("res://my_game/ui_preset.tres"))`. With none, the base preset gives the pause and options menus.

**Restyle.** Change the skin's dials in the inspector, or give it a `theme_overrides` theme. Screens never set colours or fonts: a label picks a role with `theme_type_variation = &"Small"` (or `Heading`, `Mono`); a menu's backdrop is a `Panel` with `&"Dim"`.

**Keep the game from taking input under a menu.** In a player's input handling: `if UIManager.blocks_game_input(): return`.

## Settings worth knowing

| Setting | Where | Default | What it does |
|---|---|---|---|
| `layer`, `input_mode`, `pauses_game`, `closes_on_back` | `UIScreen` | menus, UI only, off, on | How a screen behaves |
| `pause_screen` | `UIPreset` | `pause_menu` | What Escape opens when nothing is open to close; empty for nothing |
| `body_size`, `small_size`, `heading_size`, `mono_size` | `UISkin` | 18, 14, 26, 16 | Text sizes at 1280 × 720 and UI scale 1 |
| `text_color`, `panel_color`, `button_color`, `accent_color`, `dim_color` | `UISkin` | dark panels, light text, blue accent | The base look |
| `ui_scale`, `font` | `UIPlayerSettings` | 1, the skin's | The player's own |

The project's base size is 1280 × 720, stretch mode `canvas_items`, aspect `expand` (`project.godot`): the UI scales with the window.

## Tests

`tests/ui_framework_selftest`: the layers and their order; opening, closing and toggling by name; Back's order (dialogs, popups, menus, windows; a dialog Back can't close holds it; with nothing open, the pause menu); only the top menu showing; pausing and blocking the game's input; the player's settings (scale, font, saving and loading, kept apart from the player's own file); skins (dials, a hand-made theme over them, a preset replacing a base screen); and the base menus fitting on screen at five window sizes and three UI scales.

`ui_sample` (`assets/scenes/samples/`) shows it: Escape for the pause menu, then Options. `-- --open=pause_menu,options_menu` opens screens at start (for screenshots).
