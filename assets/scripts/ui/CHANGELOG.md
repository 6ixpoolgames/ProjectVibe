<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the ui system's running changelog. History leaves the code comments and lives here,
next to the code. Newest first. -->

# UI changelog

UI is this folder: the UI framework (`UIManager`, screens, skins, player settings) and `MatchOptionsPanel`. Overview: [README.md](README.md). Design: [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md).

## Refactor candidates

None.

## 2026-11-30

- **UI framework step 1: the foundation** (the proposal, agreed with the owner the same day). `UIManager` as an autoload (the owner's call: the GameMode hands it a `UIPreset`), `UILayers`, `UIScreen`, `UIPreset`, `UISkin` (the look as dials, built into a theme; font roles as type variations; a hand-made theme laid over it), `UIPlayerSettings` (UI scale and font, saved), and the base `pause_menu` and `options_menu`. Menus are a stack where only the newest shows. The UI never pauses a networked game. Fonts: JetBrains Mono and Atkinson Hyperlegible (OFL 1.1) in `assets/fonts/`. `project.godot`: the `UIManager` autoload, and a 1280 × 720 base size with `canvas_items` stretch and `expand` aspect (was Godot's 1152 × 648 default with no stretch). `ui_sample` and `ui_framework_selftest`.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): the `MatchOptionsPanel` class comment shortened. `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup.

## 2026-11-16

- **`MatchOptionsPanel`** (the owner's request, to prove out the GameMode's modularity): a start menu's options built from the settings each GameMode module names (`get_match_options`), plus a level's and the autoloads' (`add_from_autoloads`). An audit fix reads only the new row's value as each row is added, rather than every row.
