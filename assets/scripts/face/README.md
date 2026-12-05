# Face

A character's 2D face drawn on a 3D head by a shader: the anime look, where the eyes, brows and mouth are flat drawings that change shape rather than geometry that deforms. Design and research: [SHADER_FACE_V2_PROPOSAL.md](../../../docs/art/SHADER_FACE_V2_PROPOSAL.md). History: [CHANGELOG.md](CHANGELOG.md). Every class and function: [REFERENCE.md](REFERENCE.md).

Status: a first version, proven on the base head with a placeholder set. It isn't wired into pawns yet.

## The pieces

| Piece | What it does |
|---|---|
| `FaceSet` (resource) | One character's drawn face: six texture arrays (eye whites, eye lines, brows, mouth, irises, catchlights) with one shape per layer, where each part sits, the skin and line colours, and the expressions. |
| `FaceAnimator` (node) | Put beside a head's mesh. Gives it the face shader and each frame picks one shape per part. |
| `assets/shaders/face/face.gdshader` | Draws the skin in two tones and the layers over it. |
| `assets/shaders/face/face_outline.gdshader` | The head's outline (a second pass). |
| `tools/face/build_face_set.py` | Checks an artist's layered set and builds the arrays and the `FaceSet` from it. |

## How a face is put together

Parts change apart from each other. An expression is a row of data naming a shape for each part (`eye_l`, `eye_r`, `brow_l`, `brow_r`, `mouth`), optionally with a slide and tilt for each brow. Sides are as drawn: `l` is the viewer's left, the character's right.

Each frame `FaceAnimator` works out the shapes, later rows winning:

1. the **mood** (`mood`): what shows when nothing else does;
2. a **reaction** (`play_expression(name, ticks)`): an expression over the mood for a time;
3. a **blink**: the eyes only, and only eyes that are open;
4. **talking** (`talking`): the mouth only, cycling the set's talking shapes. This flap is the prototype's stand-in; mouth shapes from the dialogue voice replace it.

The irises are separate images behind the eye openings, so `gaze` moves them without new drawings, and the catchlights stay put.

Everything is worked out from `TickDriver.tick` alone (a blink's place comes from the tick and `blink_seed`), so every client and a replay show the same face. Nothing here is gameplay state.

## The skin's light and shadow

The skin has two tones with a hard edge. Where the edge falls doesn't come from the surface's normals (which give blotches on a face) but from the head's **face shadow map**: for each point, how far round to either side the main light can go before the point falls into shadow (red for light from her left, green from her right). The shader compares that with where the directional light is round the head (`head_forward`, `head_left`, set by `FaceAnimator` from the head bone or the mesh). The ears take the real light through their normal map; omni and spot lights add a flat amount.

A head without a shadow map (`FaceAnimator` sets `use_shadow_map` from whether the material has one) is split by where each point is round the head's middle instead: a clean edge that sweeps across the face as the light goes round, with none of the mesh's surface detail in it. The nose's shadow is drawn either way: a wedge beside `nose_tip` on the side away from the light.

## Dialogue

`FaceDialogueLink` sits beside a `DialogueBox` and makes the speaker's face act the line. Tell it whose face is whose:

```gdscript
link.box = dialogue_box
link.mood_expressions = {&"angry": &"callout"}   # dialogue mood -> expression, for every face
link.add_face(inez_speaker, inez_face)            # a third argument gives her own table
```

| In the line | The face |
|---|---|
| The line's mood, `[mood=angry]…[/mood]` | takes that mood's expression, and the line's own again after the tag |
| `[face=smirk]` | holds the expression until the next mood or cue |
| `[face=wink,1.5]` | plays it over the mood for 1.5 seconds |
| Each syllable of the voice | opens the mouth while it is heard (wide if loud) |
| No voice | the mouth flaps while the text reveals |

The face returns to how it was when the player moves past the line. The face runs on the game's tick, so it holds still while ticks are held. Try it: `face_reel.tscn -- --dialogue`.

## Squash and stretch

A head can carry blend shapes for the jaw (`jaw_open`, `jaw_squash`) and the skin under each brow (`brow_up_l`, `brow_up_r`, `brow_down_l`, `brow_down_r`; l is the viewer's left). The set says how far each drawn shape moves them (`FaceSet.jaw_by_mouth`, `brow_by_shape`, -1 to 1), and `FaceAnimator` eases every change over `stretch_settle_ticks` with an overshoot, so an opening mouth drops the chin a little too far and settles. The drawn parts are placed by the mesh's face layout, so they ride the moving skin: the mouth stretches with the jaw and the brows slide with the forehead. A head without the shapes simply doesn't move. The art pipeline's head export makes the shapes from the fitted landmarks (a jaw hinge by the ears, the brows above the eyes).

## What a head needs

The mesh comes from the base head's export: `UV` for the shadow and normal maps, `UV2` following the face layout (origin top left), and vertex colours (red: how far the point faces forward, which fades the layers out toward the ears; green: the ears; blue: outline width). The model faces +Z.

A character's own head is exported by the art pipeline's `export_face_head.py` (outside this repository), which places the face from the owner's marks on her front concept: the head is pitched by the concept's tilt, lined up by the chin and the face's width on the eye row, and each mark is cast onto it. It writes the head with its face layout and a small JSON with the set's placement (`eye_scale`, `mouth_scale`, `mouth_offset`, `nose_tip`). Such a head needs only `UV2` and the vertex colours.

## Making a set

Artists follow [FACE_SET_V2_GUIDE.md](../../../docs/art/FACE_SET_V2_GUIDE.md). Then:

```
python tools/face/build_face_set.py check <the artist's folder>
python tools/face/build_face_set.py build <the artist's folder> assets/face/sets/<name>
```

and import once (`--headless --import`). The arrays are imported as `CompressedTexture2DArray`, so `FaceSet` types them `TextureLayered`.

A first-standard set (one whole-face picture per expression) can be tried with `python tools/face/convert_v1_set.py <expressions folder> assets/face/sets/<name> --neutral <expression>`. It has no gaze, brow moves or mixing of parts: each expression is one eye shape and one mouth shape.

## Trying it

`assets/scenes/samples/face_sample.tscn`: keys 1 to 0 pick the mood, R plays a wince, T talks, B blinks, the mouse moves the gaze, the arrows swing the light and turn the head, C steps the camera. V steps the view mode. `-- --shots=<folder>` saves a set of check pictures and quits; `-- --angles=<folder>` saves every view mode at a grid of turns and tilts; `-- --view=N --sweep=<folder>` saves a turning head; `-- --head=inez` uses Inez's Meshy body's own head and her converted set instead of the base head; `-- --head=inez_sculpted` the retopologized mannequin head, with the nose from the mesh and squash and stretch (`-- --stretch-demo=<folder>` saves a run through every mood).

Test: `bash tools/run_tests.sh face_selftest`.
