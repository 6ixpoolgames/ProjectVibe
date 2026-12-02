# UI Framework Proposal v0.2 (UI v0: agreed and built 2026-11-30, with the skin editor)

*Written by Claude (claude-opus-5-5, ui-dialogue), 2026-11-30. v0.1 the same day covered ROADMAP item 8 (readable text and panels). The owner widened it: "a modular extensible UI system that can accommodate multiple windows and drop downs for various in-game menus like inventory or a skill tree, that will easily accept art overlay or other visual modification to fit whatever games needs. This is a base that will be reused by different games. A foundation we will be building many features off of." UI is now this instance's main focus, with lots of iteration expected since it's what players touch.*

## 1. Decided

| Question | Answer | Whose call |
|---|---|---|
| What it is | A UI **framework**, not a set of screens: layers, screens, windows, popups, reusable widgets, skins, and a clean way for game data to reach the UI. Each game builds its menus from it | the owner |
| Look | Skinnable throughout: a game restyles it (art, nine-slice frames, fonts, colours, sounds, animations) without changing framework code. The base ships a plain, readable default skin; the look waits for a game | the owner; the default skin, Claude |
| Font | Godot's default font for text, plus a monospaced open-licence (OFL) font in the repo for numbers and tables | the owner |
| Resolution | Base 1280 × 720, stretch mode `canvas_items`, aspect `expand`, plus a player UI-scale setting (accessibility) | the owner |
| Players | Single player for now: one UI per screen. Split screen later | the owner |
| Gamepad | Navigation by gamepad is tier 1. Tier 0 keeps it possible (focus works, nothing mouse-only by design) but doesn't finish it | the owner |
| `UIManager` | **An autoload** (the owner: "Can we not do it as an autoload as well? Gamemode can just pass data to it to tell the UI what setup/preset to take"). The GameMode hands it a `UIPreset` (which skin, which screens, the HUD layout). With no display (a headless server) it builds nothing | the owner, over rule 7's default of few autoloads |
| Fonts | JetBrains Mono (numbers and tables) and Atkinson Hyperlegible (a readability choice), both OFL 1.1, in `assets/fonts/` with their licences, fetched from their official repositories | the owner |
| Font setting | Players choose the UI font in the settings (the skin's font, or Atkinson Hyperlegible), beside the UI scale | the owner |
| Game data | View models (a screen's data and actions; not its look), built by a thin adapter per game, so gameplay code stays UI-free | the owner |
| Player settings (added 2026-11-30) | Options is tabs of pages each system provides (Interface, Audio, Dialogue), every row with a tooltip. Interface has a **panel opacity** slider (the owner: "a transparency slider") and **fade text too** (the owner: "a flag that fades them both, like with context dependent UI transitions"); the game fades layers by context with `fade_layer`, multiplied with the player's setting | the owner |
| Scrolling (added 2026-11-30) | Anything bigger than its frame scrolls: window content both ways, options pages, the dialogue box past its share of the screen (the owner: "Scrolling for display objects that exceed the frame bounds needs to be in as well especially with resizing") | the owner |
| Look (added 2026-11-30) | More fonts in the base (`UIFonts`); the skin's shapes as dials (corner size and bevel, borders, slant, shadow), tried live in `ui_sample`'s Skin window. The default is near-square with a thin border (the owner: rounded "feels a bit 2015 dated") | the owner |
| Skin editor (added 2026-11-30) | The UI tester's skin window grew into `SkinEditor`, the owner's main design tool: every skin setting, saved and loaded skins, styles, Undo, a game default (the owner: "I want to do most UI design using that interface") | the owner |
| The dialogue sample | Built on the framework: the dialogue is a screen, its panels are windows, tooltips everywhere, the voice tuner heard live | the owner |
| Other areas' screens | Diagnostics, replay, AI debug and the net bench stay with their owners; moving them onto the framework is offered later, with each owner's agreement | Claude, following the owner's "stay UI mainly" |

## 2. Before (2026-11-30)

Every screen builds its own UI in code, with no shared theme, no scaling, layer numbers picked by hand, and debug keys that clash (F5 is both the diagnostics projectile trace and the net bench's "worst network"). Details: v0.1's survey, kept in section 9. The only reusable UI pieces are `MatchOptionsPanel` and the dialogue box.

## 3. The shape of it

Standard practice, borrowed from Unreal's CommonUI and UMG (the closest proven design for a game UI that many games reuse), built from Godot's own `Control` nodes:

```
UIManager  (one per game: a GameMode module; owns the layers and the skin)
├── layer HUD          the player's HUD in screen regions (health, hotbar, dialogue)
├── layer Windows      floating windows, several open at once (inventory, character, skill tree)
├── layer Menus        full-screen menus as a stack (pause > options > audio)
├── layer Popups       dropdowns, context menus, tooltips: above whatever opened them
├── layer Modal        confirm dialogs: block everything below until answered
└── layer Debug        debug overlays (diagnostics keeps its own, above all)

Each window or menu is a UIScreen (a scene): opened by name, it gets a view model (its data), and the skin styles it.
```

**Three rules hold it together:**
1. **The UI never owns game data.** Game code (gameplay-net's area: inventory, skills) exposes a **view model**, the data a screen shows plus the actions it can ask for. Screens read and bind to it, and call its actions ("equip item 4"). The same inventory works with a grid, a list, or a game's own art, and gameplay never touches UI code.
2. **Screens are scenes, styled by the skin.** A game makes an inventory by making a scene from the framework's widgets, or by inheriting the base inventory scene and dressing it. Nothing in a screen's script sets colours, fonts or textures.
3. **Everything opens through the `UIManager`.** It decides the layer and order, routes input (the top menu or modal gets it first; the game gets the rest), handles Escape and Back, and pauses the game when a screen asks it to.

## 4. The pieces

### 4.1 `UIManager` and layers

An autoload (the owner's call). The GameMode tells it the game's setup through a `UIPreset` (a resource: the skin, the screens by name, the HUD's layout, the pause menu); a default preset works with nothing set. With no display (a headless server) it builds nothing. It creates one `CanvasLayer` per layer at fixed values (`UILayers`). It registers screens by name (`open(&"inventory", view_model)`, `close`, `toggle`, `is_open`). It also handles:
- **Input modes:** game only, UI only, or both. With a menu open, movement keys don't move the pawn, but a HUD doesn't block anything.
- **Back and Escape:** these close the top modal, popup, window or menu, in that order. With nothing open, Escape opens the pause menu.
- **Pausing:** a screen with `pauses_game` pauses the tree while it's open (single player).

### 4.2 `UIScreen`

The base of every window and menu (Unreal's "activatable widget"). Settings: its layer, input mode, whether it pauses, and whether Back closes it. Hooks: `opened(view_model)`, `closed()`, `focused()`, `unfocused()`. An open and close **transition** comes from the skin (fade, slide or scale; duration and easing as data), so screens don't animate themselves.

### 4.3 Windows: `UIWindow` and its manager

Floating windows inside the game's screen, several open at once:
- a title bar with a close button; drag to move, optional resize
- clicking brings a window to the front
- windows are kept on screen when the window resizes or the UI scale changes
- a default place per window (centre, left, right), and the player's last placement remembered between sessions (`user://ui_layout.cfg`)

Built as a skinnable `Control` rather than Godot's own embedded `Window` node, which is harder to restyle fully and has its own input handling. Most games do theirs this way.

### 4.4 Popups and modals

Dropdowns and context menus come from Godot's own `OptionButton`, `MenuButton` and `PopupMenu`, styled by the skin and placed on the Popups layer. Additions on top:
- **Tooltips:** rich ones (title, body, an item's stats, an icon) through Godot's custom tooltip hook, with a delay and placement that stays on screen.
- **A confirm dialog** on the Modal layer, made through `UIManager.confirm(text, choices)`, which returns the choice.

### 4.5 Widget library

Godot's controls are used wherever they fit: buttons, labels, sliders, tabs, scroll containers. Added only where games keep needing the same thing:

| Widget | For | Notes |
|---|---|---|
| `ItemSlot`, `ItemGrid` | Inventory, hotbar, equipment, shop | Slots bound to a view model's items; drag and drop between grids and windows (Godot's drag-and-drop hooks); a stack count, a cooldown sweep, rarity frames from the skin; only visible slots built, so a 500-slot stash stays cheap |
| `ListView` | Quest log, chat, crafting lists | Rows from a view model, built only for what's visible |
| `NodeGraphView` | Skill tree, tech tree, map of a run | A pannable, zoomable canvas of nodes and links from a view model; node states (locked, available, taken) styled by the skin |
| `StatBar` | Health, mana, progress | Value, change animation, colour by threshold |
| `ScreenRegions` | The HUD | Nine regions where panels stack instead of overlapping (v0.1 2.4) |

### 4.6 Skins: how games change the look

A `UISkin` resource bundles everything about the look, so swapping a skin restyles every screen:
- **A theme:** Godot's `Theme`, with font sizes by role (`Body`, `Small`, `Heading`, `Mono`) as type variations, and styles for every widget. Art goes in as `StyleBoxTexture` nine-slice frames: a game's painted panel borders and buttons drop in without code. A game's skin starts from the base skin and changes only what it needs (`Theme.merge_with`).
- **Decorations:** named slots where a game adds its own art (a window's corner ornaments, a title banner), filled by the skin, empty in the base.
- **Sounds:** hover, click, open, close, error. They play on a new `UI` bus (`default_bus_layout.tres`), so the player gets a separate volume.
- **Transitions:** open and close animations per kind of screen.

### 4.7 Base settings

- **Player UI settings** (`UIPlayerSettings`, saved in `user://`): the UI scale (0.75 to 2) and the font (the skin's own, or Atkinson Hyperlegible, a font made to be easy to read). Changing either restyles every open screen at once. They're in the sample's options menu.
- **Scaling:** `display/window/stretch` settings in `project.godot` (shared: claimed first), and the player's UI scale through the root window's `content_scale_factor`.
- **Text:** every label wraps or clips (`autowrap_mode`, `text_overrun_behavior`) by default in the base skin. Text goes through `tr()`, so localisation is possible later.
- **Debug keys as input actions:** a small `DebugKeys` registry that warns when two share a key (v0.1 2.5).
- **World labels:** one `Label3D` preset (v0.1 2.6).

## 5. Samples and tests

- **`ui_sample`:** a stand-in game screen with a HUD, an inventory window with drag and drop between two grids, a character window, a skill tree, a pause menu with an options menu, dropdowns, tooltips and a confirm dialog, all fed by fake view models. It has a **skin switcher** between the base skin and a second "dressed" sample skin (nine-slice frames, other fonts and colours, sounds), which proves a restyle needs no code changes. It also has a UI-scale slider.
- **Tests:** layout (no overlaps, nothing off screen at 720p, 1080p, 4K, a narrow window and UI scales 0.75 to 2), the screen stack and input modes, Back and Escape order, windows (dragging, bringing to the front, staying on screen, placement remembered), drag and drop between grids, and view-model binding (a change in the data shows; an action reaches the view model). The UI's own self-tests only, while it touches no other system.

## 6. Build order (proposed)

Each step ends with the sample showing it and its tests passing.
1. **Foundation:** the base skin with font roles and the fonts, scaling, `UILayers`, the `UIManager` autoload with `UIPreset`, screens, input modes, Back and pause, `UIPlayerSettings` (scale and font); `ui_sample` with a pause menu and an options menu; the layout test.
2. **Windows:** `UIWindow` and its manager (dragging, front, staying on screen, placement remembered).
3. **Popups and modals:** themed dropdowns and context menus, tooltips, the confirm dialog.
4. **Skins:** `UISkin` with theme merging, nine-slice art, decorations, UI sounds and the `UI` bus, transitions, and the sample's dressed skin and switcher.
5. **Data and the inventory:** view models, `ItemSlot` and `ItemGrid` with drag and drop, `ListView`, an inventory window on fake data.
6. **Skill tree:** `NodeGraphView` and a skill tree window.
7. **HUD:** `ScreenRegions`, `StatBar`, debug keys, world labels; the dialogue box on the HUD layer.

**Tier 1:** gamepad navigation, split screen, localisation, and moving other areas' overlays onto the framework with their owners.

## 7. Open questions

None open. Settled 2026-11-30 (section 1): `UIManager` is an autoload taking a preset from the GameMode; view models come from a thin adapter per game, to be agreed with gameplay-net before step 5; the fonts are JetBrains Mono and Atkinson Hyperlegible.

## 8. Coordination

`ui/` is this instance's. Shared files it needs: `project.godot` (stretch settings, the `UIManager` autoload, debug-key actions) and `default_bus_layout.tres` (the new `UI` bus; mine). Each `project.godot` change is claimed first and kept small.

## 9. Survey (from v0.1)

| Screen | Where | Owner | How it's built |
|---|---|---|---|
| Diagnostics panels (F1 to F12) | `diagnostics/DiagnosticsPanels.gd` | not listed | `CanvasLayer` 100, labels in two corners, its own small font |
| AI debug timeline | `ai/debug/AIDebugTimeline.gd` | gameplay-net | Its own `CanvasLayer`, a label at size 15, world labels at 48 |
| Replay viewer | `replay/ReplayViewer.gd` | not listed | Its own `CanvasLayer`, slider and strip along the bottom |
| Network test bench | `netcode/debug/NetTestBench.gd` | gameplay-net | A label at a fixed position; keys F1 to F5 |
| Match options | `ui/MatchOptionsPanel.gd` | ui-dialogue | Rows built from settings |
| Dialogue box | `dialogue/` | ui-dialogue | A restylable scene |
| Sample overlays | `samples/` | test beds | Labels at fixed positions |

No `project.godot` stretch settings and no theme today; the default window is 1152 × 648.
