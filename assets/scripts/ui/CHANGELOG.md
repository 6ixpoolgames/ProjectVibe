<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the ui system's running changelog. History leaves the code comments and lives here,
next to the code. Newest first. -->

# UI changelog

UI is this folder: the UI framework (`UIManager`, screens, skins, player settings) and `MatchOptionsPanel`. Overview: [README.md](README.md). Design: [docs/ui/UI_V0_PROPOSAL.md](../../../docs/ui/UI_V0_PROPOSAL.md).

## Refactor candidates

None.

## 2026-11-30

- **More fonts and shape dials** (the owner: "Download more font types... make an option to change around borders in the UI sample. The rounded design feels a bit 2015 dated"). `UIFonts`, a catalog of the base's fonts; five more fonts fetched (Inter, Space Grotesk, Literata, Cinzel, Silkscreen; OFL 1.1). `UISkin`: `heading_font`, `corner_style` (rounded or bevelled), `border_width`, `button_border_width`, `border_color`, `button_skew`, `shadow_size`, `shadow_color`; the default is now near-square (corner 2) with a 1-pixel border (was rounded 6, no border). Toggles no longer pick up the button background (a custom theme falls back from CheckButton to Button); text fields and tabs follow the skin; colour swatches stay upright under a slant. `ui_sample`: the Skin and Widgets windows. Not yet: the toggle switch's own graphic is Godot's (low contrast on dark panels): it needs art, with step 4.
- **Step 2, windows, and the owner's requests from trying the dialogue sample.** `UIWindow` (drag, close, resize, front on click, kept on screen, placement remembered; content scrolls both ways when bigger than the window; the frame built around a scene's own content, styled by the skin's `WindowFrame`, `WindowTitle`, `WindowCloseButton`, `WindowGrip`). `UIManager`: `bring_to_front`, `window_at`, remembered placements (`window_layout_path`), `fade_layer` for context fades. `OptionsPage` and the options menu as tabs from the preset's `option_pages` (Interface, Audio, Dialogue), every row with a tooltip. `UIPlayerSettings`: panel opacity and fade text too (the owner: a transparency slider, and a flag that fades text too). Tooltips styled by the skin. The `dialogue` screen in the base preset.
- **UI framework step 1: the foundation** (the proposal, agreed with the owner the same day). `UIManager` as an autoload (the owner's call: the GameMode hands it a `UIPreset`), `UILayers`, `UIScreen`, `UIPreset`, `UISkin` (the look as dials, built into a theme; font roles as type variations; a hand-made theme laid over it), `UIPlayerSettings` (UI scale and font, saved), and the base `pause_menu` and `options_menu`. Menus are a stack where only the newest shows. The UI never pauses a networked game. Fonts: JetBrains Mono and Atkinson Hyperlegible (OFL 1.1) in `assets/fonts/`. `project.godot`: the `UIManager` autoload, and a 1280 × 720 base size with `canvas_items` stretch and `expand` aspect (was Godot's 1152 × 648 default with no stretch). `ui_sample` and `ui_framework_selftest`.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): the `MatchOptionsPanel` class comment shortened. `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup.

## 2026-11-16

- **`MatchOptionsPanel`** (the owner's request, to prove out the GameMode's modularity): a start menu's options built from the settings each GameMode module names (`get_match_options`), plus a level's and the autoloads' (`add_from_autoloads`). An audit fix reads only the new row's value as each row is added, rather than every row.
