<!-- Written by Claude, 2026-12-04: the asset request for the first layered (version 2) face set, Briar's. -->

# Asset request: Briar's face set v2

**For:** Codex. **From:** art (shader face). **Standard:** [FACE_SET_V2_GUIDE.md](FACE_SET_V2_GUIDE.md), followed
exactly; this page only adds what is specific to Briar and to this first run.

## Why this set

It is the second character on the default sculpted head and the first set drawn as layers, so it proves three things
Inez's converted set could not: the gaze moves (separate irises), the brows slide and tilt, and one head serves a
character with a different skin tone, fuller lips and a level chin.

## References

| Use | File (under `art/wip/characters/briar/`) |
|---|---|
| The face to match: front view | `concepts/codex/head.png`, the FRONT bust |
| Acting range | `concepts/codex/facial-acting.png`, `concepts/codex/facial-expression-preview.png` |
| Look reference only | `textures/codex/expressions/` (the twelve whole-face frames) |

The twelve old frames are **not** on the version 2 canvas: their brows and lashes run past the version 2 boxes. Do not
resize or cut them into layers; redraw to the guide's anchors and boxes.

## What to deliver

1. **Stage A, the face concept sheet** (guide section 2), for the owner's approval. Stop there until it is approved.
2. **Stage B, the layers, manifest and preview** (guide sections 3 to 6), passing the check in section 8.

Deliver each stage as a drop into the art hub with the studio's push tool (`art/DELIVERING.md`): asset
`wip/characters/briar`, kind `concepts` for stage A and `textures` for stage B, the sheet or the preview as the cover.
This replaces the fixed folder in the guide's section 7.

## Specific to Briar

- **Level head.** Draw the face front-on with the chin level. (Inez's concept was drawn chin-up, which had to be
  corrected for; do not repeat it.)
- **Style: flat cel.** Clean lines and two or three flat tones per part, like Inez's set, because the head is
  toon-shaded with a hard light-to-shadow edge. The old frames' painted lash hairs, brow hair texture and soft lip
  gradients are too fine: keep Briar's shapes (heavy winged upper lash line, thick tapered brows, full lips) and drop
  the texture.
- **No nose at all.** The head has a sculpted nose and takes its shadow from the mesh: no nostrils, no nose line.
- **Lips.** The head has sculpted lips of an average size. Draw Briar's full lips at their concept size on the mouth
  anchor; the game scales the mouth to the head.
- **Dark skin.** Take the palette from the concept. Check on her skin tone, not on white:
  - the line colour must still read against the skin (a near-black warm brown, not the skin's shadow tone);
  - the eye white is a warm off-white, with its lid shadow clearly darker;
  - the lip colour must separate from the skin in both light and shadow.
  Give `skin` and `skin_shadow` in the manifest: the head is coloured from them.
- **Asymmetry.** Her concept has a side-swept hairline, not an asymmetric face: draw `l` and `r` separately but keep
  them matched.
- **Earrings, hair, cornrows:** not part of this set.

## Not asked for yet

Side-view shapes (an eye drawn for near-profile views) wait for the owner's decision on the view mode.

## Done when

- The stage A sheet is approved by the owner.
- `python tools/face/build_face_set.py check <the set's folder>` prints `OK`.
- The preview, assembled from the delivered layers, shows every expression in the layout file reading as Briar.
