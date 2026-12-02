<!-- Written by Claude (claude-opus-5-5), 2026-11-30: generated UI art. -->

# UI art

Art made with an image generation model from the prompts in [docs/ui/ART_REQUESTS.md](../../../docs/ui/ART_REQUESTS.md), for the dark-fantasy concept test (`ui_concept_sample`).

| File | What | How it's cut |
|---|---|---|
| `panel_frame.png` | Ornate gold panel frame with teal gems, 512 × 512 | Nine-slice at 116 px (corner ornaments reach 113 px; edges are a 16 px band). Drawn at frame scale 0.25 in the concept test, so its trim (4 px) matches the tabs' |
| `tab_normal.png` | Tab plate, dark navy with gold border and end caps, 384 × 96 | Nine-slice at 24 px left and right, 8 px top and bottom |

Load them in the skin editor (Art: Panel Frame, Button Frame, Tab Frame) to try them on any skin.

## `runic/`: Codex's set (50 pieces)

Made to the UI art standards (`docs/ui/UI_ART_STANDARDS.md`); the set, its sheets and its measurements live in the art nexus, `art/ready/ui/runic/` (`BC_MEASURE.md`). The skin preset `art_runic` uses its frames, plates, tabs, close button, slider handle and scroll bar.

## `fantasy/`: the second round (60 pieces)

Three sheets on a white background, cut with `tools/ui/slice_sheet.gd` (white made transparent, glows faded out, one PNG per piece), then named. `ConceptArt.painted(name)` loads one; the concept test uses them where they exist and its drawn art where they don't.

- **Skill tree:** `skill_medallion`; node rings `node_ring` (can be taken), `node_ring_taken` (glowing), `node_ring_locked` (with a padlock); icons `icon_sword`, `icon_shield`, `icon_crystal`, `icon_lightning`, `icon_leaf`, `icon_arcane`, `icon_vortex` (each in its own ring; the vortex is the second sheet's, without the wide glow that didn't cut cleanly); `rank_full`, `rank_bonus`, `rank_empty`; links `link_gold`, `link_green`, `link_grey`; `padlock`, `padlock_shield`, `padlock_ornate`.
- **Frames and plates:** `panel_frame_tall`, `frame_wood`, `frame_iron`, `plate_gold`, `plate_dark`; `tab_ornate`, `tab_ornate_hover`, `tab_ornate_selected`; `button_plate` (nine-slice at 48 px across and 24 down), `button_plate_hover`, `button_plate_pressed`.
- **Buttons:** `close_button`, `close_button_hover`, `round_plus`, `round_minus`, `round_left`, `round_right`, `round_filter`, `round_menu`.
- **Bars and rules:** `scroll_track`, `scroll_grip`, `bar_track`, `divider_gem`, `divider_gem_small`, `divider_thin`, `corner_ornament`, `gem`.
- **Journal and map:** `parchment_page` (nine-slice at 40 px), `parchment_card`, `wax_seal`, `compass`, `map_pin`, `map_pin_lit`, `map_marker`, `map_marker_lit`.
- **Rewards and emblems:** `reward_pouch`, `reward_ring`, `reward_shield`, `emblem_gold`, `emblem_silver`.


**Skins from this art:** `tools/ui/make_art_skins.gd` makes `assets/ui/skins/art_gilded_night`, `art_ironbound`, `art_tavern` and `art_parchment` (load them in the skin editor). The `*_filled.png` frames are copies with their see-through middles painted in, as a nine-slice draws nothing behind its texture.
