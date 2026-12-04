<!-- Written by Claude, 2026-12-04: the plan to bring the 2D shader face to production quality. Proposal, not built. -->

# Shader face v2: layered parts, in the game

**Status:** agreed (the owner, 2026-12-04); a first version is built as a proof on the base head with a placeholder
set (steps 2 to 4 in part: see the face system's [README](../../assets/scripts/face/README.md) and
[changelog](../../assets/scripts/face/CHANGELOG.md)). The Blender version is in [SHADER_FACE.md](SHADER_FACE.md).

**Decided by the owner (2026-12-04):**
- Face parts are **layered** (eyes, irises, brows and mouth drawn separately and combined), not whole drawn frames.
- Mouth movement while talking is a simple **flap** for prototyping. It is not the final answer; proper mouth shapes
  per sound come later.
- The camera gets **close**: cutscenes and in-game portraits (inventory and the like). Faces must hold up there.

## 1. Why change

**Today:** a face set is twelve whole-face frames (eyes, brows and mouth baked together), placed as three parts, unlit,
in Blender only.

| Limit today | What production faces do |
|---|---|
| An expression is one drawn frame; eyes and brows cannot change apart from each other | Parts are separate layers; an expression is a combination, written as data |
| No gaze: the iris is part of the eye drawing | The iris is its own layer, slid inside the eye opening, which masks it |
| A blink replaces the whole face, so the mouth resets | Blink swaps the eye layer only |
| Decals are unlit: the face glows in a dark scene | Decals take the scene's shadow tint |
| 1024 px across the whole face: about 200 px per eye, soft in a close-up | Each part has its own texture at higher density |
| Not in the game | One engine shader, driven by gameplay |

## 2. The layers

Drawn back to front. Each part is its own image stack (a texture array, one layer per shape).

| # | Layer | Per character | Shapes (first list) | Moves |
|---|---|---|---|---|
| 1 | Skin | from the head | two tones from the face shadow map (as today) | with the light |
| 2 | Eye white | drawn | one per eye shape; its alpha is the eye opening | never |
| 3 | Iris and pupil | one image | one | offset for gaze, scale for pupil size; shown only inside the eye opening |
| 4 | Catchlight | one image | one | stays with the opening, not the iris |
| 5 | Eye line | drawn | `open`, `half`, `closed`, `narrow`, `wide`, `happy_closed`, `squeeze` | never |
| 6 | Brows | drawn | `neutral`, `raised`, `lowered`, `pinched_up`, `one_raised` | small offset and tilt |
| 7 | Mouth | drawn | `closed`, `smirk`, `smile`, `laugh`, `small_o`, `clench`, `shout`, `hurt` | never |
| 8 | Effects | optional masks | blush, sweat (as today's optional effects) | never |

- Layers 2 and 5 are a pair: every eye shape ships a white (the opening) and a line (lashes and lid line).
- Left and right eyes are separate stacks. A set may declare the right eye as the left mirrored.
- The talking flap uses `closed`, `small_o` and `shout`; no new art.
- **Expressions become data.** The twelve expression names stay, each as a row naming its parts, so gameplay and
  existing notes keep working:

| Expression | Eyes | Brows | Mouth |
|---|---|---|---|
| `neutral` | open | neutral | closed |
| `aim_focus` | narrow | lowered | closed |
| `smirk` | open | one_raised | smirk |
| `smile` | open | neutral | smile |
| `laugh` | happy_closed | raised | laugh |
| `surprise` | wide | raised | small_o |
| `effort` | narrow | lowered | clench |
| `callout` | open | lowered | shout |
| `hurt` | squeeze | pinched_up | hurt |

`half_blink`, `full_blink` and `side_eye` stop being expressions: blinks are the eye layer on a timer, side-eye is an
iris offset.

## 3. Face set v2 (what an artist delivers)

- **Canvas:** the same registration as today at twice the size, **2048 px**, irises at (554, 564) and (1494, 564). The
  build tool cuts each part's region out, so textures hold only what they need.
- **Files:** one transparent PNG per shape per layer, drawn in place on the canvas, named `<layer>_<shape>.png`
  (`eye_l_line_open.png`, `brow_raised.png`, `mouth_smile.png`), plus `iris.png`, `catchlight.png` and `face_set.json`
  (version 2: the layer and shape lists, the expression table, colours, the measured iris centres).
- **Build tool** (new, in the Blender pipeline's `face/`): checks registration and names, crops each layer to its region,
  premultiplies alpha and pads edges (no dark fringes under filtering), writes one texture array per layer with
  mipmaps, and writes the game's `FaceSet` resource.
- **Old sets:** a converter cuts a v1 set's frames into v2 layers (eyes and brows stay joined, no gaze), so the
  courier's, Briar's and Inez's sets keep working until redrawn.
- The request page ([REQUESTS_CONCEPT_AND_FACE.md](REQUESTS_CONCEPT_AND_FACE.md) section 2) is rewritten to this once
  agreed.

**Close-up budget.** At 2048, an eye is about 400 px wide. A portrait whose face fills a 1440p screen's height shows an
eye at roughly 350 px, so the art is at or above screen size there; at 4K it is slightly under. If that proves soft,
the fallback is storing the line layers as distance fields, which stay sharp at any size. Gameplay quality presets can
load a half-size copy.

## 4. The shader (Godot)

One spatial shader for the face surface; every character shares the material, with per-character values as instance
uniforms (shape indices, iris offset, head basis, placement from the face profile).

- **Skin:** two tones from the face shadow map, as in Blender. The split comes from the main directional light against
  the head's forward and right vectors, flattened to the head's horizontal plane; the map is mirrored for light from the
  other side. Other lights add flat, so a torch never draws a second split.
- **Shadow map format:** the standard threshold encoding (one channel, light angle 0 to 90 degrees per side), so a map
  generated from our egg shape and one merged from hand-painted masks are interchangeable.
- **Decals:** layers 2 to 8 composited over the skin in order, each placed by the face profile (as the three-part
  decal is today), masked by `FaceFront`.
- **Decals in shadow:** multiplied by the scene's shadow tint by how lit the face is, with the catchlight kept bright.
- **Nose:** the shadow wedge and the turn-away line, as today.
- **Outline:** the inverted hull, with a per-vertex width so it thins at the nose and chin.
- **Later, not in the first build:** brows and eyes showing through a fringe (stencil), distance-field line layers.

Reference to read, not copy: the MIT `Face_Toon_Shader` project for Godot 4 (shadow map sampling and mirroring).

## 5. The face driver (game side)

A small component beside the animator that owns the face's state and sets the instance uniforms. Cosmetic only:
nothing goes on the wire; it reads what is already replicated.

| Source | Sets | Priority |
|---|---|---|
| Blink timer (2 to 6 s apart, three shapes, about 0.15 s) | eye shape | lowest; skipped when eyes are already closed |
| Mood (a default expression per character or state) | all parts | base |
| Gameplay (hit taken, an ability's clip, aiming) | all parts, for a time | over mood |
| Talking (the dialogue's reveal of characters) | mouth only | over the mouth of whatever is showing |
| Head look (where the pawn looks) | iris offset | always |

- Blink times come from the tick and the entity's id, so replays and every client show the same blinks.
- Beyond a set distance the face holds `neutral` with no blink (level of detail).
- It also works with no pawn, for portraits and cutscenes: the same component on a bare head.

## 6. Who owns what

**Proposal:** a new small system, `assets/scripts/face/` with its shader in `assets/shaders/face/`, owned by `art`.
`PawnAnimator` gets one hook to create the driver when a `CharacterLook` names a face set; that change is
gameplay-net's to review. The talking hook listens to dialogue's existing signal; portraits are the UI session's to wire
in.

## 7. Steps

| # | Step | Done when |
|---|---|---|
| 1 | Port today's face to Godot: skin split, three-part decal, front mask, nose, on the Night Courier head in a sample scene | Godot renders match the Blender check sheets under the same three lights |
| 2 | Layers in the shader, fed by a v1 set through the converter | A blink keeps the mouth; expressions switch by name |
| 3 | Face set v2 standard, build tool, request page; first redrawn set (one character) | The set builds with no manual steps and passes the registration check |
| 4 | Face driver: blink, mood, gameplay expressions, talking flap, gaze | Arena sample: characters blink, react to hits, look where they aim; the dialogue sample flaps |
| 5 | Close-up pass: portrait and cutscene framing, shadow tint, mip and filtering, outline widths | A portrait at 1440p shows no blur, fringe or glow against the concept |
| 6 | Painted shadow masks: a tool that merges key-angle masks into the threshold map | An artist's painted shadow shape replaces the generated one with no shader change |
| 7 | Later: brows through hair, proper mouth shapes per sound, distance-field lines | |

## 8. Open points, as answered (the owner, 2026-12-04)

1. **Brows:** both drawn shapes and a small slide and tilt; the target is high visual fidelity, so drawn shapes lead
   and the slide and tilt only add range between them.
2. **Asymmetric eyes:** yes, in the first set (`hurt`, `wink`).
3. **Who draws v2 sets:** Codex, the 2D asset generation tool for now, following
   [FACE_SET_V2_GUIDE.md](FACE_SET_V2_GUIDE.md).
4. **Ownership:** approved as in section 6: a small `face/` system owned by art; the hook into `PawnAnimator` is
   reviewed by gameplay-net.
