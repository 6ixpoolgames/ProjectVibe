<!-- Written by Claude, 2026-12-02: the standard for concept-art and face-shader art requests, from the Night Courier head work. -->

# Concept art and face-shader requests

What to deliver when a character's concept art or 2D face (the shader face's decals) is made or requested, in what
layout and where, so the art drops into the pipeline without being measured, cut up or redrawn. For anyone making or
requesting it: Codex, Astra, Claude, Antigravity, a human artist.

**Status:** in use (2026-12-02). Update it when a rule changes; the art hub keeps a working copy that follows this one.

**Paths:** `art/...` is the art hub, the shared art folder beside the project (not in git); `tools/blender_pipeline/...`
is the Blender pipeline, also beside the project. Neither is published; this page is.

How the shader face itself works: [SHADER_FACE.md](SHADER_FACE.md).

Two kinds of request:
1. **Concept art**: the pictures a character is modelled and fitted from (body, head, bust).
2. **Face-shader art**: the 2D face drawn onto the 3D head (eyes, brows, mouth and their expressions).

---

## 1. Concept art

### 1.1 Rules for every sheet
| Rule | Why |
| :--- | :--- |
| **PNG** (lossless), sRGB. No JPEG or WebP. | Compression smears edges and colours; marks and outlines are read by colour and by edge. |
| **Orthographic**, no perspective, no lens distortion. | Views are measured against each other in pixels. |
| **One scale per sheet**: every view the same size, standing on the same ground line, the same head height. | Front and side are read together; a view drawn larger breaks the fit. |
| **Plain flat background**, light grey or white, no gradient, no floor shadow. | The outline is found by contrast with the background. |
| **Even, flat light**; no strong cast shadows on the face or body. | Shadows read as shape. |
| **Neutral pose**: A-pose (arms about 45 degrees down), feet shoulder-width, looking straight ahead, mouth closed, eyes open. | Matches the base rig; limbs clear of the body so their outline can be traced. |
| **Symmetric** unless the design is not (say which parts are not). | The fit mirrors one side onto the other. |
| Views **labelled** (FRONT, SIDE, BACK, THREE-QUARTER), labels outside the figures. | |
| Character only: no props in the hands, no effects, no text over the figure. Props get their own sheet. | |

### 1.2 Sheets per character
| Sheet | Contents | Size |
| :--- | :--- | :--- |
| **Body turnaround** (required) | Front, side (her left), back; three-quarter optional. Full body, head to feet. | At least 1536 px tall per figure. |
| **Head sheet** (required) | Front and profile of the head and neck, same scale, eyes on the same row in both views. | Eye line to chin at least 250 px. |
| **Head, hair off** (required for a new head) | The same front and profile with the hair removed or slicked flat (a bald cap), ears showing. The hair hides the skull, temples and ears, which the head is built from. | As the head sheet. |
| **Bust angle study** (optional, recommended) | The bust from about 25 degrees above and 10-15 below, each front, three-quarter one side, three-quarter the other. | 512 px per view or more. |
| **Clean bust for mesh generation** (when a generated mesh is wanted) | One front view of the bust: bald, symmetric, smooth skin, **no eyes, no mouth, no brows** (the shader face draws them), ears showing, neck and a little of the shoulders. This is what made the courier's base head (see `art/wip/characters/night_courier/BC_FACE.md`, "New base head"). | 1024 px or more. |
| **Expression sheet** | See section 2: face-shader art. | |

### 1.3 Where to put it
- `art/wip/characters/<name>/concepts/codex/` (or `concepts/<author>/`), lower-case file names with hyphens, e.g. `head-turnaround.png`, `head-angle-study.png`.
- Add one line to the character's `BC_STATUS.md` naming the new files; add the character to `art/INDEX.md` if it is new.

### 1.4 Marking up a sheet (owner or reviewer)
To point out anatomy on a sheet, draw in MS Paint on a copy (`art/wip/characters/night_courier/concepts/markup/markup_legend.png`):

| Colour (Paint palette) | Mark |
| :--- | :--- |
| Red (237,28,36) | Face outline you can see |
| Orange (255,127,39) | Face outline behind hair (best guess) |
| Green (34,177,76) | Under the jaw, where it meets the neck |
| Turquoise (0,162,232) | Ear outline |
| Purple (163,73,164) | Brow, along its middle |
| Lime (181,230,29) | Neck side edges |
| Black dot | Jaw angle; ear lobe and top of the ear where they join |
| White dot | Cheekbone high point (optional) |

Lines 2-3 px, dots about 6 px; **save the PNG into the character's `concepts/markup/` folder** (a chat attachment arrives as a
small WebP). `tools/blender_pipeline/nightshade/markup_extract.py` reads it.

---

## 2. Face-shader art (the 2D face)

The base head has no modelled eyes or mouth: the face is drawn. The shader lays a **decal** (one transparent image per
expression) over flat two-tone skin, unlit, through a front projection. Expressions change by swapping the decal. Every
character shares one layout, so any set fits any head built the same way.

### 2.1 The layout (all decals, every character)
| | |
| :--- | :--- |
| Canvas | **1024 x 1024 px**, RGBA PNG, sRGB, **straight (unpremultiplied) alpha**, top-left pixel is (0,0) |
| Iris centres, looking ahead | **(277, 282)** and **(747, 282)**: 470 px apart, level |
| Nose tip | (512, 503) |
| Mouth seam (closed) | (512, 654) |
| Middle line | x = 512 |

Keep to these points in **every** expression: the eyes may look aside (side-eye) or close, but the eye **openings** stay
where the neutral's are, the brows start from the same places, and the closed mouth's seam stays on row 654. A blink
frame must line up with the neutral exactly, or the face jumps when it blinks.

### 2.2 What goes in a decal, and what does not
| Draw | Do not draw |
| :--- | :--- |
| Eye whites, irises, pupils, highlights | Skin: anything outside the features is fully transparent (alpha 0) |
| Upper and lower eyelines, lashes | Eyelid skin, lid creases painted as skin, eye-socket shading (the head mesh supplies the lids) |
| Brows | Anything on the nose: no nostrils, no outline, no shading (the nose reads by its shadow alone; the shader also hides decal pixels round the nose tip) |
| Mouth: lips, the line between them; open mouths with teeth, tongue, inside | Cheek blush, sweat, lines (they are effects, section 2.4) |
| | Hair, hair shadows, anything crossing the features |
| | Shadows from the light: the decal is unlit and must read the same in any light |

Edges anti-aliased (soft by a pixel or two), no halo: the colour under semi-transparent edge pixels should be the
feature's own colour, not white or black.

### 2.3 The expression set
One PNG per expression, lower-case snake case, in this order (the atlas follows it):

| # | Name | Notes |
| :--- | :--- | :--- |
| 1 | `neutral` | Required. Eyes open, looking ahead, mouth closed and relaxed. |
| 2 | `half_blink` | Required. Lids halfway, matches `neutral`. |
| 3 | `full_blink` | Required. Lids closed, matches `neutral`. |
| 4 | `aim_focus` | Narrowed eyes, brows slightly down. |
| 5 | `side_eye` | Irises to one side; openings unchanged. |
| 6 | `smirk` | One mouth corner up. |
| 7 | `smile` | |
| 8 | `laugh` | Eyes closed upward, mouth open. |
| 9 | `surprise` | Eyes wide, small open mouth. |
| 10 | `effort` | Brows down and together, teeth clenched. |
| 11 | `callout` | Mouth open (shouting). |
| 12 | `hurt` | One eye squeezed, brows up in the middle. |

A character may add its own (name them in `BC_STATUS.md`). Optional: an atlas of the same frames, `facial-expression-atlas.png`,
4096 x 3072, 4 columns x 3 rows of 1024 cells, row-major in the order above.

### 2.4 Effects (optional)
Separate **greyscale** masks in the same layout: `blush.png`, `sweat.png`, `dread_lines.png`, `anger.png` (white = full),
and optionally one packed RGBA image `effects_packed_rgba.png` (R blush, G dread lines, B sweat, A anger). The shader tints
each and sets its strength; do not colour them.

### 2.5 Also give
- The character's **skin colour** (light tone, hex) and the **iris colour**, in `BC_STATUS.md`: the shader's skin is flat
  and set from this.
- If the set was drawn before this standard and its irises are elsewhere (Briar's current set: (287,313) and (740,313)),
  give them in the manifest's `iris`: the set is moved onto the layout, but new sets should hit it.

### 2.6 The manifest: face_set.json (required)
Every set ships one small file beside its PNGs, `face_set.json`. It is how the pipeline and the game find and line up a set;
nothing about a set is written into code.

```json
{
 "name": "Night Courier (Codex)",
 "author": "Codex",
 "iris": [[277, 282], [747, 282]],
 "expressions": {"neutral": "neutral.png", "half_blink": "half_blink.png", "full_blink": "full_blink.png"},
 "default": "neutral",
 "effects": {"blush": "../effects/blush.png"},
 "skin": "#f7e1d8",
 "iris_colour": "#d99a2b"
}
```

- `iris`: where **this set** draws the iris centres (neutral, looking ahead). The layout's values when drawn to standard;
  other values are allowed (the set is moved onto the layout) but say so.
- `expressions`: every expression the set has, name to file (names per 2.3). `default`: the resting face.
- `effects`, `skin`, `iris_colour`: optional.

Sets made before this rule have manifests kept in `tools/blender_pipeline/face/sets/` (Briar, Inez).
The hooks that read it: `tools/blender_pipeline/face/face_rig.py` (`load_set`, `apply_set`, `set_expression`).

### 2.7 Where to put it
`art/wip/characters/<name>/textures/codex/expressions/` (or `textures/<author>/expressions/`), effects in `.../effects/`,
the atlas beside the folder; one line in `BC_STATUS.md`.

### 2.8 How it is checked
`tools/blender_pipeline/nightshade/face_expression_sheet.py` puts every decal of a set on the base head, front and
three-quarter, and `face_shader_views.py` turns the light round it; both take the set by its manifest. A set passes when the eyes, brows and mouth sit on
the head's eye areas and middle in every frame, blinks line up with the neutral, and nothing shows outside the features.

### 2.9 The character's face profile (placement)
Where a character's eyes and mouth sit, and how big the eyes are, come from that character's front concept, not from
the decal set: `face_profile.json`, measured once per character on the front face (concept px): iris centres, one eye's
width (inner corner to the tip of the eyeline), nose tip, the middle of the line between the lips, the mouth's width,
the chin. Widths are taken relative to the iris spacing, heights relative to eye line to chin, so the profile fits any
head. The shader draws the decal in three parts (left eye with brow, right eye with brow, mouth), each moved and scaled
to the profile; the set's nose area belongs to no part. Example: `tools/blender_pipeline/courier/trace/face_profile.json`.
Check: `tools/blender_pipeline/face/face_overlay_concept.py` (the head beside and over the concept, by eye line and chin).
A set may give `eye_part_end` / `mouth_part_start` in its manifest (fractions of eye line to mouth) if its nose or open
mouths sit unusually high or low.

---

## 3. Writing a request

A request (for Codex, Astra or a human) states:
1. The character and the sheet or set wanted, by the names above.
2. Which source to follow (the approved concept files, by path).
3. This file, by path: `docs/art/REQUESTS_CONCEPT_AND_FACE.md` in the project, and any departures from it.
4. The folder to deliver into, and the file names.
5. Anything to leave out (props, hair, effects).

Put it in the character's folder as `BC_HANDOFF_<from>_to_<to>.md` (see `art/CONVENTIONS.md`) and remove it once delivered.

Example:
> Night Courier, face-shader set. Follow `art/wip/characters/night_courier/concepts/courier_head_ortho.jpg` (front) and
> `concepts/codex/head-angle-study.png` for her eyes (amber), brows (navy) and mouth. Layout and content per
> `docs/art/REQUESTS_CONCEPT_AND_FACE.md` section 2; the twelve expressions of 2.3; no effects yet. Deliver to
> `art/wip/characters/night_courier/textures/codex/expressions/`, one PNG each, the atlas, and `face_set.json` (2.6).
