<!-- Written by Claude (claude-fable-5-2), 2026-12-04: the face system's running changelog. Newest first. -->

# Face changelog

The face is this folder: a character's drawn face as layers (`FaceSet`) and what shows and animates it on a head (`FaceAnimator`), with the shaders in `assets/shaders/face/`. Overview: [README.md](README.md). Design: [SHADER_FACE_V2_PROPOSAL.md](../../../docs/art/SHADER_FACE_V2_PROPOSAL.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals. Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M
a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| The parts' places on the head don't follow a skinned head | `FaceAnimator._place_anchors` | The hybrid and billboard views place parts from points found in the mesh's rest space. On a rigged character they must ride the head bone. Do it with whichever view is picked. | S |
| The nose's shadows are smoothed away instead of drawn | `FaceAnimator._build` (the code is in `assets/shaders/face/face.gdshader`, `nose_calm`) | The computed shadow map's nose shadows are ragged blobs, so the shader swaps the split round the nose for a smooth one worked out from the layout. A painted shadow mask (the proposal's step 6) gives the nose a drawn shadow and removes this. | M |

## 2026-12-05

- **The reel character has Inez's base head** (the owner: the new head is in). `assets/face/inez_reel/` is re-exported from art's rig with the base head (retopo v3, relaxed where the owner painted: 18k triangles, a dense band along the jaw so the chin's outline is a smooth curve) and the trimmed hair. The face layout comes out 2% larger on it (irises 68.7 mm apart). Known: the sculpted nostrils draw as two small dark ticks in the nose's shading.

## 2026-12-04

- **Dialogue drives the face** (the owner: hook the expressions up to dialogue cues and markers through the dialogue system; agreed with ui-dialogue, whose side is the `[face]` tag, `face_cue_reached`, `mood_changed` and `DialogueVoice.seconds_until`).
  - `FaceDialogueLink`: a node beside a dialogue box that listens to it and moves the speaker's face (`add_face(speaker, face, own moods)`). A line's mood and each `[mood]` edge set the face's mood through a mood-to-expression table (the character's own, then the link's, then an expression of the mood's own name); `[face=smirk]` holds an expression, `[face=wink,1.5]` plays one as a reaction; the face goes back to how it was when the player moves past the line. The dialogue system knows nothing of faces.
  - The mouth follows the voice: each syllable the voice sounds opens the mouth for as long as it is heard, timed on the voice's audio clock (`FaceAnimator.open_mouth`, `close_mouth`); a loud syllable opens wide; a line with no voice flaps while its text reveals. Two shapes only for now: shapes per sound wait for the voice to say which sound it makes.
  - Layered sets on the sculpted head: the sample's `-- --set=<folder>` shows another set on the same head; a layered set keeps its drawn eye-to-mouth proportion (`mouth_scale = eye_scale`). `assets/face/sets/inez_v2/` is Inez's set built from Codex's approved layers.
  - Sample `face_reel.tscn`: the whole rigged character (body, joined head, hair on spring bones) acting through a clip while the face runs; `-- --dialogue` has her speak lines through a dialogue box instead. Its character comes from the art pipeline's `reel_export.py` (`export_face_head.py` gained a `rigged` mode that leaves a skinned head in place).
  - Test: `face_dialogue_selftest`.
- **A sculpted, retopologized head with squash and stretch** (the owner: a sculpted head; the drawn nose off now that the nose is in the mesh; a game-ready size; squash and stretch for the jaw and brows to match the 2D).
  - The owner's Meshy faceless mannequin head, retopologized by the art pipeline's `retopo_head.py` to about 5,000 faces (9.6k triangles; an even quad grid, twice as dense round the nose), carries the profile the drawn parts can't: `-- --head=inez_sculpted` (`assets/face/inez_sculpted/`). Its export lines the concept up by the chin and the nose tip.
  - `FaceAnimator.nose_from_mesh`: nothing of the nose is drawn (no line, drawn shadow or mark), and the nose takes the real light's shadow from its own shape; the export marks the nose in the vertex colours' green. `convert_v1_set.py --no-nose` leaves the drawn nostrils out of a converted set (`assets/face/sets/inez_v1_no_nose/`).
  - Squash and stretch: the head's export adds blend shapes (`jaw_open`, `jaw_squash`, `brow_up_l/r`, `brow_down_l/r`) made from the fitted landmarks; `FaceSet.jaw_by_mouth` and `brow_by_shape` say how far each drawn shape moves them; `FaceAnimator.stretch_at` eases every change with an overshoot (`stretch`, `stretch_overshoot`, `stretch_settle_ticks`), worked out from the tick alone. The drawn parts ride the skin, so a set with no brow layers still gets moving brows.
  - Fixed: a cleared reaction could still show at ticks before zero.
  - Sample: `-- --stretch-demo=<folder>` (with `--no-stretch` for the comparison).
- **A real character's head, placed from her concept** (the owner: test on the new Inez model with current assets; place the face by landmark targeting from the concept art, minding that her concept's head is tilted slightly up).
  - A head no longer needs a face shadow map: without one the skin's split comes from where each point is round the head's middle (`use_shadow_map`, `head_centre`), which also keeps a mesh's own surface detail out of the shading.
  - `FaceAnimator.nose_tip`, `nose_shadow` and `nose_under_mark`: the drawn nose shadow sits where the character's nose is. The nose's line fades out toward profile (`nose_line_until`), where it filled the whole nose with line colour.
  - `_place_anchors` finds each part's place on the head by looking its layout place up in the mesh's face layout triangles, so it works on a coarse mesh.
  - `tools/face/convert_v1_set.py` turns a first-standard set (one whole-face picture per expression) into a `FaceSet`, for testing with art that exists. Each expression becomes one eye shape (brows included) and one mouth shape, so such a set has no gaze, brow moves or mixing of parts.
  - The head itself is exported outside the repository by the art pipeline's `export_face_head.py`: it pitches the head by the concept's tilt, lines it up by the chin and the face's width on the eye row, casts the owner's marks onto it, and writes the head with its face layout plus the set's placement (`eye_scale`, `mouth_scale`, `mouth_offset`, `nose_tip`).
  - Sample: `-- --head=inez` shows Inez's head with her converted set (`assets/face/inez/`, `assets/face/sets/inez_v1/`).
- **View prototypes, a drawn nose shadow, and placement** (the owner: the face must hold up from the side and three-quarter views; compare a hybrid with a billboard; a nose shadow; eyes and mouth 30% larger and the eyes lower).
  - `FaceAnimator.view_mode`: on the surface (as before: fine to about 30 degrees of turn, gone in profile), **hybrid** (each part's projection turns part of the way toward the camera, the mouth slides toward the near cheek, side shapes take over in profile) and **billboard** (every part faces the camera at its place on the head, with a drawn view per band of angles). Both are prototypes for the owner to pick from; the shader's dials for each are at its top. The parts' places on the head are found from the mesh's face layout (`_place_anchors`).
  - `FaceSet.side_parts` (an eye open and shut, a mouth closed and open, drawn in profile) and `open_mouth_shapes`; `tools/face/make_placeholder_side.py` draws the placeholder's. Not in the artists' standard yet: that waits for the pick.
  - `FaceSet` placement: `eye_scale`, `eye_offset`, `mouth_scale`, `mouth_offset`, for fitting a set to a head.
  - The nose's shadow is drawn by the shader: a wedge beside the nose on the side away from the light, wider as the light goes round, and a small mark under the tip (`nose_shadow` and the dials beside it).
  - Sample: V steps the view mode; `-- --angles=<folder>` saves every mode at a grid of turns and tilts; `-- --view=N --sweep=<folder>` saves a turning head, and `make_demo_clip.py` joins several runs side by side.
- **The layered shader face, first version in Godot** (the owner: layered parts; prove the system out). A proof on the Night Courier base head with a placeholder set drawn by code.
  - `FaceSet`: the eye whites, eye lines, brows, mouth, irises and catchlights as texture arrays, one shape per layer; expressions are rows naming one shape per part, so the two sides can differ (a wink, a wince).
  - `FaceAnimator`: mood, a reaction for a time, blinks (eyes only) and the talking flap (mouth only, the prototype's stand-in for real mouth shapes), all worked out from the tick; gaze moves the irises behind the eye openings.
  - `face.gdshader`: two-tone skin split by the head's face shadow map and the directional light's place round the head; the ears take the real light; other lights add flat. `face_outline.gdshader`: the inverted-hull outline, its width from the mesh's vertex colours.
  - Tools (`tools/face/`): `build_face_set.py` checks an artist's layered set against the standard and builds the arrays and the `FaceSet`; `make_placeholder_set.py` draws the stand-in set; `pad_shadow_map.py` spreads a shadow map past its UV islands' edges; `make_template.py` draws the registration template (`docs/art/FACE_SET_V2_TEMPLATE.png`).
  - The standard for drawn sets: `docs/art/FACE_SET_V2_GUIDE.md` and `FACE_SET_V2_LAYOUT.json`.
  - Sample: `face_sample.tscn` (keys in its script; `-- --shots=<folder>` saves check pictures; `-- --demo=<folder>` plays a scripted demonstration and saves its frames, which `tools/face/make_demo_clip.py` joins into an MP4). Test: `face_selftest`.
  - Not yet: the hook into `PawnAnimator`, mouth shapes from the dialogue voice, gaze from head look, level of detail, per-character placement, brows over hair.
