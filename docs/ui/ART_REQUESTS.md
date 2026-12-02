# UI art requests (for an image generation model)

*Written by Claude (claude-opus-5-5), 2026-11-30, after copying the owner's dark-fantasy concept images in `ui_concept_sample` with art drawn in code. These are the pieces where painted art would beat drawn art. Each prompt says what the image is for, so it comes back usable: how it's cut (nine-slice or icon), its size, a transparent background, and the palette.*

**The rules for all UI art now:** [UI_ART_STANDARDS.md](UI_ART_STANDARDS.md) (sizes, nine-slice rules, matching states, density, names, handing over, a prompt template). The requests below came first.

**For every request:** a PNG with a transparent background (or a flat magenta #FF00FF background to key out, if the model can't do transparency), seen straight on (no perspective, no tilt), no text or letters, no drop shadow outside the object, even lighting from the top left.

**Palette:** night navy #0A1018 to #121C28; antique gold #DBAD5C with highlights #FFD780 and shadows #6B4F26; teal rune glow #4DCCD9; parchment #DBC79A; ink #3B2919; wax red #8C1A17.

---

## 1. Ornate panel frame (nine-slice)

> A square ornate UI panel frame for a dark fantasy game menu, 512×512 pixels, seen straight on. A dark navy (#0E1620) panel with a thin double border of antique gold (#DBAD5C) metal filigree, slightly bevelled and catching light from the top left. Each of the four corners has an identical ornate gold flourish with a small glowing teal (#4DCCD9) gemstone, all four corners mirror images of each other. The corner ornaments must fit inside 96 pixels from each edge. Between the corners, the four edges are a simple, even gold line that looks the same along its whole length, so it can be stretched. The centre is plain, flat dark navy with no pattern or texture. No text, no symbols in the middle, transparent background outside the frame, orthographic, game UI asset, high detail.

*Used as:* `UISkin.panel_frame`, with `frame_margin` = 96 scaled to the image.

## 2. Tab button, normal and selected (nine-slice, two images)

> A horizontal game UI tab button, 384×96 pixels, seen straight on, for a dark fantasy menu. Normal state: a dark slate-navy (#141B26) rounded-rectangle plate with a thin antique gold (#B08A4A) bevelled border and a faint inner line. The left and right ends each have a small identical gold end-cap ornament within 32 pixels of the edge; the top and bottom edges are an even gold line that can be stretched. Flat centre with no symbols. No text. Transparent background.

> The same tab button, selected state: the plate is a warm glowing gold-amber gradient (#8C6223 at the bottom to #C9963F at the top) with a bright gold (#FFD780) border and a soft inner glow; a small downward-pointing gold ornament under the bottom centre. Same shape, size and end-caps as the normal one. No text. Transparent background.

*Used as:* `UISkin.tab_frame` and `tab_selected_frame`, with `tab_frame_margin_x` = 30 and `tab_frame_margin_y` = 10.

## 3. Skill node rings (three images)

> A circular skill-node frame for a fantasy skill tree, 256×256 pixels, seen straight on: a thick antique gold (#DBAD5C) ring with fine engraved filigree and four small notches at the top, bottom, left and right, around an empty, fully transparent circular centre (about 60% of the width) where an icon will go. Metallic, bevelled, lit from the top left. Transparent background. No text.

> The same ring, unlocked-but-not-taken version: the gold is dimmer and cooler (#9C7C45), no glow.

> The same ring, locked version: dark gunmetal grey (#4A4E56) instead of gold, dull, no glow.

## 4. Skill icons (one per skill, same style)

> A fantasy skill icon, 256×256 pixels, a single bold symbol centred in a circle, seen straight on: [SUBJECT: e.g. "a crimson sword slash", "a blue swirling celestial vortex", "a green sprouting vine", "a golden radiant shield"]. Painted style with strong rim light, rich saturated colour on a deep vignetted background of the same hue, fitting inside a circle (corners transparent). No text, no border ring (a ring is laid over it).

*Branch colours:* red #A01A1F, blue #2650C0, green #268C33, gold #9E7326.

## 5. Central medallion

> A large circular gold medallion emblem for the centre of a skill tree, 512×512 pixels, seen straight on: concentric antique gold rings with engraved runes, a stylised tree of life with spreading branches in the middle, radiating short spikes around the outer ring. Dark navy enamel between the gold. Transparent background. No letters.

## 6. Rune ring

> A thin circular band of glowing ancient runes (Elder Futhark style, not real words), 1024×1024 pixels, seen straight on, the band about 40 pixels wide at the edge of the circle, runes in pale gold (#DBAD5C) with every eighth rune glowing teal (#4DCCD9). Everything inside and outside the band transparent.

## 7. Parchment (tiling)

> Seamless tiling texture of aged parchment paper, 512×512 pixels, warm beige (#DBC79A) with subtle fibres, faint stains and slightly darker blotches, evenly lit, no edges, no burns, no writing. Must tile seamlessly in both directions.

> A parchment card frame (nine-slice), 512×512 pixels: the same parchment with burnt, slightly darker edges and softly rounded corners, within 64 pixels of each edge; plain even parchment in the centre. Transparent outside the card.

## 8. Wax seal

> A red wax seal (#8C1A17) with a gold-stamped leaf sigil, hanging from a short dark red ribbon, 256×320 pixels, seen straight on, glossy wax with a soft highlight. Transparent background. No text.

## 9. Small pieces

> A small square close button for a fantasy menu, 128×128 pixels: dark red (#6E1512) plate with a gold border and a gold "X" made of two crossed blade-like strokes. Transparent background.

> A horizontal ornamental divider, 1024×64 pixels: a thin antique gold line that fades out at both ends, with a small gold diamond flourish in the centre. Transparent background.

> A compass rose, 512×512 pixels, in brown ink and muted gold on transparent, eight-pointed star, engraved map style, cardinal points without letters.

---

**Back so far (2026-11-30):** 1 (the panel frame, 512 × 512: edges a 16 px band, corner ornaments reaching 113 px, so it slices at 116 px, used at a quarter size (`frame_scale` 0.25), content kept clear of its corners) and the normal tab of 2 (384 × 96: end caps inside 24 px, top and bottom edges inside 8 px). The selected tab is the normal one with its dark interior recoloured gold until there's art for it. Both are in `assets/ui/art/` and used by `ui_concept_sample`.

**When they come back:** put them in `assets/ui/art/` with plain names (`panel_frame.png`, `tab_normal.png`...). Load them into the skin in the skin editor (Art: Panel Frame, Button Frame, Tab Frame, Tab Selected Frame), or tell me and I'll wire the concept mockup to use them.
