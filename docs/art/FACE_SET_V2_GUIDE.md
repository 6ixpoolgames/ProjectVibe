<!-- Written by Claude, 2026-12-04: the standard for layered 2D face sets (shader face v2), for whoever draws them. -->

# Face set v2: concept sheet and layer guide

What to deliver when a character's 2D face is drawn for the layered shader face: first a **face concept sheet** for
approval, then the **layers** the game uses. Written for Codex (our 2D asset generator); it applies to anyone drawing a
face set.

**Status:** in use for new face sets from 2026-12-04. It replaces section 2 of
[REQUESTS_CONCEPT_AND_FACE.md](REQUESTS_CONCEPT_AND_FACE.md) (the twelve whole-face frames) for new work; old sets keep
working. The design behind it: [SHADER_FACE_V2_PROPOSAL.md](SHADER_FACE_V2_PROPOSAL.md). The numbers below are also in
[FACE_SET_V2_LAYOUT.json](FACE_SET_V2_LAYOUT.json), which the build tool reads: if the two differ, the JSON wins.

**The idea in one paragraph.** The 3D head has skin, a nose and eye sockets but no drawn features. The game draws the
eyes, irises, brows and mouth on it as separate transparent images, and builds every expression by choosing one shape
per part: a blink swaps only the eyes, talking swaps only the mouth, the irises slide to look around. So each part is
drawn once per shape, alone, in a fixed place.

**Target:** high visual fidelity. Faces are seen in close-up (cutscenes, inventory portraits), so line quality and clean
edges matter more than anywhere else on the character.

---

## 1. Two stages

| Stage | What | Why |
|---|---|---|
| **A. Face concept sheet** | One labelled picture showing the neutral face and every shape of every part | The owner approves the look before 40-odd files are cut |
| **B. Layers** | The transparent PNGs, the manifest, a preview | What the game loads |

Do not start stage B before stage A is approved.

## 2. Stage A: the face concept sheet

One PNG, `face-concept-sheet.png`, at least 3072 px wide, on the character's light skin tone (so it reads as it will on
the head), with labels outside the drawings. Front view, orthographic, flat light, matching the character's approved
front concept.

| Block | Contents |
|---|---|
| **Neutral face** | The whole face, large: eyes `open`, brows `neutral`, mouth `closed`. This fixes the eye shape, lash profile, brow weight, iris and lip shape for everything else. |
| **Eyes** | One row of the seven eye shapes (section 4.1), both eyes each, at the same scale as the neutral face |
| **Brows** | One row of the four brow shapes (4.2), both brows each |
| **Mouths** | One row of the eight mouth shapes (4.3) |
| **Iris** | The iris and pupil alone, whole (a full circle, nothing hidden by a lid), and the catchlight alone |
| **Mixes** | Four assembled faces to prove the parts combine: `hurt` (one eye squeezed, the other half shut), `wink`, `laugh`, `callout` |
| **Palette** | Swatches with hex values: skin, skin shadow, line, eye white, eye white shadow, iris main, iris dark, pupil, brow, lip, mouth interior, teeth, tongue |

Put it in `art/wip/characters/<name>/concepts/codex/` and add one line to the character's `BC_STATUS.md`.

## 3. Stage B: the canvas

Every layer is drawn **in place** on the same canvas. Never crop, recentre or rescale a layer.

| | |
|---|---|
| Canvas | **2048 x 2048 px**, RGBA PNG, sRGB, straight (unpremultiplied) alpha, origin top left |
| Projection | Front view of the face, orthographic |
| Sides | **As drawn:** `l` is the viewer's left (the character's right), `r` is the viewer's right |

The template [FACE_SET_V2_TEMPLATE.png](FACE_SET_V2_TEMPLATE.png) shows the canvas with every box and anchor marked
(made by `python tools/face/make_template.py <out.png>`). Draw over it; deliver the layers without it.

**Anchors** (the neutral face must sit exactly here):

| Anchor | Pixel |
|---|---|
| Iris centre, `l` | (554, 564) |
| Iris centre, `r` | (1494, 564) |
| Nose tip (guide only: the nose is never drawn) | (1024, 1006) |
| Closed mouth seam, midpoint | (1024, 1308) |
| Face centre line | x = 1024 |

**Boxes.** Each part must stay inside its box in every shape; anything outside is cut off. Left, top, width, height:

| Part | Box (px) | Holds |
|---|---|---|
| `eye_l` | 234, 308, 640 x 512 | The left eye: opening, lashes, lid line |
| `eye_r` | 1174, 308, 640 x 512 | The right eye |
| `brow_l` | 234, 150, 640 x 384 | The left brow |
| `brow_r` | 1174, 150, 640 x 384 | The right brow |
| `mouth` | 640, 1052, 768 x 512 | The mouth |

Keep at least 24 px clear between the artwork and its box edge: brows are slid and tilted a little by the game, and
filtering needs a margin.

## 4. The layers

Each file is the full canvas, transparent except for that one layer of that one part.

| Layer | Files | What is painted | What is not |
|---|---|---|---|
| **Eye white** | `eye_l_white_<shape>.png`, `eye_r_white_<shape>.png` | The eye opening filled solid: the white of the eye with its soft shading under the upper lid. Its outline is the opening the iris shows through. | No iris, no pupil, no lashes, no lines |
| **Eye line** | `eye_l_line_<shape>.png`, `eye_r_line_<shape>.png` | Upper eyeline and lashes, lower eyeline, the lid crease | No white, no iris |
| **Iris** | `iris_l.png`, `iris_r.png` (512 x 512 each, not the canvas) | The whole iris and pupil as a full circle, centred in the image, at canvas scale (as large as on the neutral face) | No catchlight, no lid shadow, nothing cut off |
| **Catchlight** | `catchlight.png` (canvas) | The highlights of both eyes, in place for the neutral face | Nothing else |
| **Brow** | `brow_l_<shape>.png`, `brow_r_<shape>.png` | The brow | |
| **Mouth** | `mouth_<shape>.png` | Lips and lip line; for open shapes the interior, teeth and tongue, fully painted | No nose, no chin shadow, no cheek lines |

Rules for every layer:
- **Never paint skin,** nose, nostrils, cheeks, eyelid flesh or hair. The head and its shader provide those.
- **No cast shadows or lighting gradients** across a part. Local colour and restrained internal shading only; the
  game shades the face.
- **Edges:** antialiased, with the fringe pixels the same hue as the edge they belong to (no white or black halo).
  No stray pixels: every pixel with alpha above zero belongs to the drawing.
- **Line weight** is constant across shapes of the same part: a blink must not make the lashes thicker.
- **The iris is hidden by the eye white's outline**, so draw the white's edge cleanly: it is the eye's silhouette.
- Shapes with no opening (`closed`, `happy_closed`, usually `squeeze`) have **no white file**.
- Draw `l` and `r` separately, even if the face is symmetric. Natural asymmetries of the approved concept are kept.

### 4.1 Eye shapes (each eye, white and line)

| Shape | Draw |
|---|---|
| `open` | The neutral, relaxed eye. The reference for all others. |
| `half` | Upper lid halfway down (mid-blink, sleepy, half-lidded). The lower lid stays. |
| `closed` | Fully shut and relaxed: one downward-curving lash line. |
| `narrow` | Lids drawn together from above and below, focused. Still clearly open. |
| `wide` | Opened wider than neutral, the upper lid raised: surprise, alarm. The white shows above the iris's neutral place. |
| `happy_closed` | Shut in a smile: one upward-arching line. Must read differently from `closed`. |
| `squeeze` | Screwed shut in pain or effort: a tight line with pinch marks at the outer corner. |

The game mixes shapes between the two eyes (a wink is `open` and `happy_closed`; hurt is `squeeze` and `half`), so
each eye's shapes must stand alone.

### 4.2 Brow shapes (each brow)

| Shape | Draw |
|---|---|
| `neutral` | The resting brow of the approved concept. |
| `raised` | Lifted and more arched. |
| `lowered` | Pulled down and inward toward the nose: focus, anger. |
| `pinched_up` | The inner end pulled up, the outer end down: pain, worry. |

The game also slides and tilts a brow slightly, so in-between positions are not needed.

### 4.3 Mouth shapes

| Shape | Draw |
|---|---|
| `closed` | The neutral closed mouth, seam on the anchor. |
| `smirk` | Closed, one corner raised (the viewer's right). |
| `smile` | Closed or barely parted friendly smile, both corners lifted. |
| `laugh` | Open smiling mouth, upper teeth showing. |
| `small_o` | A small rounded opening: surprise, and the half-open talking shape. |
| `clench` | Teeth shown and clenched, lips pulled back: effort. |
| `shout` | Firmly, widely open: a bark or shout, and the fully open talking shape. |
| `hurt` | Corners pulled back and down, teeth may show. |

Talking in the prototype cycles `closed`, `small_o`, `shout`: check that those three read as one mouth opening and
closing (same centre, same lip colour, the interior consistent).

## 5. The manifest

`face_set.json`, beside the layers:

```json
{
  "version": 2,
  "name": "inez",
  "author": "codex",
  "layout": "FACE_SET_V2_LAYOUT.json",
  "colours": {
    "skin": "#F7E1D8", "skin_shadow": "#D9B0A8", "line": "#2A1414",
    "eye_white": "#FBF7F4", "iris": "#D99A2B", "brow": "#4A2A22", "lip": "#C9736B"
  },
  "iris_radius_px": 118,
  "missing": [],
  "extra_expressions": {}
}
```

- `iris_radius_px`: the iris's radius on the canvas, measured on the neutral face.
- `missing`: shape files left out on purpose (the white of `closed` and the like are implied; list anything else).
- `extra_expressions`: character-specific mixes, in the form used by the layout file's `expressions`.

## 6. Preview

`face-set-preview.png`: the layers assembled over the skin tone for every expression in the layout file's
`expressions` list, labelled, in a grid. It must be assembled **from the delivered layer files**, not redrawn: it is
the proof that the layers register.

## 7. Where the files go

```
art/wip/characters/<name>/textures/face_v2/
    face_set.json
    face-set-preview.png
    eye_l_white_open.png  eye_l_line_open.png  ...      (canvas, 2048 x 2048)
    brow_l_neutral.png  ...
    mouth_closed.png  ...
    iris_l.png  iris_r.png                              (512 x 512)
    catchlight.png                                      (canvas)
```

Lower-case names, underscores, exactly as in the tables. Add one line to the character's `BC_STATUS.md`.

## 8. Checks before handing over

Run the build tool's check (from the project folder); it must print `OK` with no errors:

```
python tools/face/build_face_set.py check art/wip/characters/<name>/textures/face_v2
```

It verifies what a person would otherwise have to measure:

| Check | Fails when |
|---|---|
| Files | A required shape is missing or misnamed; a size or mode is wrong |
| Boxes | Any painted pixel of a part lies outside its box, or within 8 px of its edge |
| Registration | The middle of an `open` white is more than 14 px left or right of its iris anchor, or the anchor's row is outside the opening; the `closed` mouth's middle is more than 8 px left or right of its seam anchor, or the anchor's row is more than 8 px off the mouth |
| Layers | A white contains dark line pixels, or a line file contains a filled opening |
| Stray pixels | Faint alpha far from the artwork |
| Iris | The iris image is not centred, is cut off by its edge, or its radius differs from the manifest by more than 5% |

Then look at the preview yourself: do the mixes (`hurt`, `wink`) read as one face, and does the talking cycle read as
one mouth?

## 9. Common mistakes

- Painting a little skin or eyelid colour around the eye "to help it blend". It shows as a patch when the face is lit.
- Drawing the iris into the eye white, or the catchlight into the iris. Gaze then drags them along.
- Recentring a shape in its box. The blink then jumps.
- A different line weight or colour between shapes of one part.
- Mirroring the catchlight. Both eyes' highlights sit on the same side (the light's).
- JPEG or WebP anywhere in the chain. Deliver lossless PNG only.
