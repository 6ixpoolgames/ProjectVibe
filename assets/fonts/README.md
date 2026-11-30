<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the fonts the base ships with. -->

# Fonts

The fonts the base ships with, for skins ([UISkin](../scripts/ui/README.md)) and the player's font setting. Each folder has the font and its licence: all are under the **SIL Open Font License 1.1** (free to use, embed and ship in games; the licence file must stay with the font). Fetched from the fonts' official repositories (Google Fonts' `google/fonts`, and JetBrains for JetBrains Mono). `UIFonts` lists them by id.

| Folder | Font | Suits |
|---|---|---|
| `inter/` | Inter (variable: every weight in one file) | Modern UI text |
| `spacegrotesk/` | Space Grotesk (variable) | A geometric, slightly technical, sci-fi feel |
| `atkinson_hyperlegible/` | Atkinson Hyperlegible | Letters hard to mix up: the player's readable choice |
| `literata/` | Literata (variable) | Book text: story, journals, letters |
| `cinzel/` | Cinzel (variable) | Classical Roman capitals: fantasy titles (capitals only) |
| `silkscreen/` | Silkscreen | Pixel art; best at multiples of 8 px |
| `jetbrains_mono/` | JetBrains Mono | Monospaced: numbers, tables, timers |

Godot's own default font (Open Sans) needs no file. A game adds its own fonts by setting them on its skin; add a row to `UIFonts.CATALOG` to offer one in the base's lists.
