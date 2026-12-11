<!-- Written by Claude (claude-opus-5-5), 2026-12-02: the rules every piece of UI art follows, for every agent and person who makes it. History: assets/scripts/ui/CHANGELOG.md. -->

# UI art: standards

Every piece of UI art made for this project (frames, buttons, tabs, bars, icons) follows these rules, whoever makes it: an image
generator (GPT, Astra), Codex, Antigravity, Claude or a person. The UI framework draws frames and buttons as **nine-slices**: the
four corners are kept as drawn, the edges stretch along their length, the middle stretches both ways. Most rules below follow from
that. The workspace skill `ui-art-authoring` is the short version for agents; this page wins if they disagree.

They come from the first two rounds of generated art (2026-11-30, `docs/ui/ART_REQUESTS.md`): a glow that joined two pieces on the
sheet, a selected tab taller than the normal one, runes in the middle of a frame's edge that smeared when stretched, and plates
delivered without their measurements, which had to be guessed.

## 1. Who does what

| Who | Owns |
|---|---|
| **The owner** | Approving looks |
| **Art makers** (image generators driven by the owner, Codex, Antigravity, the Claude art session) | Drawing the pieces to these rules, cutting sheets into pieces, measuring them, handing them over |
| **The UI lead** (the `ui-dialogue` instance) | Moving pieces into the game (`ProjectBase/assets/ui/art/`), skins built from them (`tools/ui/make_art_skins.gd`), the skin settings, these standards |

Nobody outside the UI lead edits `ProjectBase/assets/ui/` or `ProjectBase/assets/scripts/ui/`; hand over as in section 8.

## 2. The background and the sheet

- **Best: one piece per image, on a transparent background** (PNG with alpha).
- **If the generator can't do transparency:** a flat pure white (#FFFFFF) background, nothing else: no off-white, no gradient, no
  paper texture, no shadow on it. `tools/ui/slice_sheet.gd` turns white into transparency and keeps soft edges.
- **Several pieces on one sheet:** at least **48 px of clear background** between any two pieces, glows included. A glow that
  touches a neighbour joins them into one piece.
- **Glows** stay within 24 px of the piece's solid edge. Wider halos don't separate cleanly from a white background: ask for the
  piece without the halo (the game can add a glow).
- **No drop shadow** outside a piece, and **no text or letters** anywhere (the game writes its own, in any language).
- **Seen straight on:** no perspective, no tilt, light from the **top left** on every piece of a set.

## 3. Frames (panels, windows, cards)

- **Size:** square, **512 × 512** (or 1024 × 1024 for a large ornate one).
- **Corners:** every corner ornament fits inside a square in its corner, the **corner reach**: at most a quarter of the side
  (128 px at 512). All four corners are mirror images.
- **Edges:** between the corners, each edge is the **same along its whole length**: a band of trim that can be stretched. No
  ornament, rune or gem in the middle of an edge: it smears when stretched. A centre ornament belongs in a separate piece (a crest,
  a banner) laid over the frame.
- **Trim thickness:** the band along the edges is about **3% of the side** (16 px at 512), the same on all four edges unless the
  design needs a header band, which then is the same across its width.
- **Middle:** **flat**, one colour, or **transparent** (the skin fills it with its panel colour). No gradient, vignette or texture:
  it stretches and smears.
- **Variants:** a frame with a header band (a title bar) or a footer band says so, with each band's depth in pixels.

## 4. Buttons, tabs and plates

- **Size:** **512 × 128** (4 : 1). A plate that must be squarer says so.
- **End caps** fit inside **64 px** from each end, the **top and bottom trim** inside **24 px**. The middle is flat.
- **States are separate images of exactly the same size and silhouette**, only their colour and light differing:
  - buttons: `normal`, `hover`, `pressed`, and `disabled` if it isn't simply greyed;
  - tabs: `normal`, `hover`, `selected`.
- **Every state has the same canvas.** A state with extra ornament (a selected tab's point underneath) keeps that ornament's space
  in every state, transparent where unused. A taller selected tab squashes in the game.
- **No symbol or text** on a plate; symbols are icons (section 6).
- **Small square buttons** (close, plus, minus, arrows, menu): **128 × 128**, the symbol centred, with `normal` and `hover` states.

## 5. Bars, sliders and scroll bars

| Piece | Size | Stretches along | Caps inside |
|---|---|---|---|
| Bar track (health, progress), and its fill | 512 × 64 | its length | 32 px each end |
| Scroll track, and its grip | 64 × 256 (upright) | its height | 32 px top and bottom |
| Slider handle | 128 × 128 | nothing (drawn whole) | |
| Divider (a rule between sections) | 1024 × 64 | its length | its end flourishes, 96 px each end; any centre ornament in a separate piece |

A fill is drawn **without** its track's border, the same height, so it sits inside the track.

## 6. Icons and small pieces

- **Size:** **256 × 256**, square.
- **Safe area:** the subject inside the middle **80%** (205 px), so icons line up.
- **A set is consistent:** every icon framed the same way (all in a ring, all on a plate, or all frameless), lit from the top
  left, the same outline weight.
- **Round icons** have **transparent corners**.
- **Item slots**, **node rings** (a skill tree's states: can be taken, taken, locked) and **rank gems** (full, empty) are sets of
  states, each the same size and silhouette, as buttons are.

## 7. Pixel density, palette, names

- **One set, one density.** Every piece of a set is drawn as if seen at the same size: a frame's trim and a button's trim are
  the same thickness in the images when they're meant to look the same in the game. Say the intended on-screen size of the main
  trim in the hand-over (for example "panel trim 4 px at 1280 × 720"), and the UI lead sets the skin's scales from it.
- **Palette:** each set names its colours as hex values (dark, mid, light, metal, metal highlight, metal shadow, accent glow) and
  keeps to them. The dark-fantasy set: night navy #0A1018 to #121C28; antique gold #DBAD5C, highlights #FFD780, shadows #6B4F26;
  teal glow #4DCCD9; parchment #DBC79A; ink #3B2919; wax red #8C1A17.
- **Names:** `<set>_<piece>[_<state>].png`, snake_case: `gilded_panel_frame.png`, `gilded_button_hover.png`,
  `gilded_tab_selected.png`, `gilded_icon_sword.png`. Pieces: `panel_frame`, `window_frame`, `card_frame`, `button`, `tab`,
  `close_button`, `round_plus`, `round_minus`, `round_left`, `round_right`, `bar_track`, `bar_fill`, `scroll_track`,
  `scroll_grip`, `slider_handle`, `divider`, `item_slot`, `node_ring`, `rank_gem`, `icon_<what>`, `emblem`. States: `hover`,
  `pressed`, `disabled`, `selected`, `taken`, `locked`, `full`, `empty`.

## 8. Handing over

Every set lives in the **art nexus**, the shared art hub beside the project (`art/`, rules in `art/CONVENTIONS.md`): its sheets, its pieces and its measurements stay there for good. The game holds copies of the pieces it uses.


1. **Drafts:** `art/ui/<set>/`, with the generator's sheets in `source/` and the cut pieces in `exports/`.
2. **Cut sheets** into pieces with the slicer, from `ProjectBase/` (it takes the shared run lock; never run Godot yourself):
   ```bash
   export TEST_LOCK_WHO=<your name>
   bash tools/godot_run.sh --headless --path . --script res://tools/ui/slice_sheet.gd -- <sheet> <output folder> <prefix> [reach]
   ```
   It prints each piece's box on the sheet. `reach` (default 40 px) is how far from the background pale pixels fade: raise it for
   soft glows, keep it low for pale art such as parchment. Rename the pieces to section 7's names.
3. **Measure each piece** and list it in `BC_STATUS.md` (at most 15 lines; a `BC_MEASURE.md` beside it if the table is longer):

   | Piece | Size | Slice margins (L T R B) | Content margins (L T R B) | Notes |
   |---|---|---|---|---|
   | `gilded_panel_frame` | 512 × 512 | 116 116 116 116 | 64 64 64 64 | ornaments in the corners only |
   | `gilded_button` (and its states) | 512 × 128 | 48 24 48 24 | 72 26 72 26 | |

   - **Slice margins:** how far in from each edge the corner ornaments and caps reach: what the nine-slice keeps.
   - **Content margins:** how far in from each edge text and contents may start without touching the drawing (a header band, the
     end caps, a corner flourish, room kept under a tab for its selected marker). Give all four sides: text is centred in the
     area they leave, so a plate whose body isn't centred in its canvas needs uneven top and bottom margins.
4. **Ready:** set the set's tier to validated (its `BC_STATUS.md` and its `art/INDEX.md` row; the folder stays where it is), and tell the UI lead (a `BC_HANDOFF_<you>_to_ui-dialogue.md`, or the owner
   tells it). The UI lead copies the pieces into `ProjectBase/assets/ui/art/<set>/`, builds a skin preset from them, and sends the
   owner screenshots.

No local paths (anything under a user folder), keys or emails in anything that goes into `ProjectBase/`: the repository is public.

## 9. A prompt that works

Fill in the brackets. One piece (or one set of states) per image where the generator allows it.

> A [piece: square ornate panel frame / horizontal button plate / tab] for a [genre] game's interface, [size] pixels, seen
> straight on, no perspective. [Look: dark navy (#0E1620) with antique gold (#DBAD5C) filigree, lit from the top left.]
> [Frames: all four corner ornaments identical mirror images, each inside [reach] pixels of its corner; between the corners every
> edge is a plain band of trim [thickness] pixels thick, the same along its whole length, with no ornament in the middle of an
> edge; the centre is flat [colour] / fully transparent.] [Plates: end caps inside 64 pixels of each end, top and bottom trim
> inside 24 pixels, flat middle, no symbol.] [States: [n] versions, side by side with 48 pixels of empty space between them, the
> same size and outline, only their light and colour differing: normal, hover (brighter), pressed (darker, inset), selected
> (warm gold glow inside the outline).] Transparent background (or flat pure white, #FFFFFF, with nothing else on it). No text,
> no letters, no drop shadow, no glow beyond 24 pixels of the piece. Game UI asset, crisp, high detail.

The prompts for the concept test's pieces are in [ART_REQUESTS.md](ART_REQUESTS.md); what came back and how it was cut is in
`ProjectBase/assets/ui/art/README.md`.
