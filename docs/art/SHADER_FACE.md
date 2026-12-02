<!-- Written by Claude, 2026-12-02: how a character's head and 2D shader face are built, from the Night Courier work. -->

# The shader face

How a character gets a head with a drawn (2D) face: one shared base head, a face shader that lays the eyes, brows and
mouth on it as images, and data files that make any face set fit any character. Expressions change by swapping images,
not by moving the mesh.

**Status:** built in Blender and in use on the Night Courier (2026-12-02). Not yet in the game: the Godot version of the
face shader is the next step (see "In the game" below).

**Paths:** `art/...` is the art hub, the shared art folder beside the project; `tools/blender_pipeline/...` is the
Blender pipeline, also beside the project. Neither is in git.

| Page | What it holds |
|---|---|
| This page | How the shader face works and how to give a character one |
| [REQUESTS_CONCEPT_AND_FACE.md](REQUESTS_CONCEPT_AND_FACE.md) | What concept art and face sets must look like when requested (layout, expression list, manifest, face profile) |
| `tools/blender_pipeline/face/README.md` | The hooks, for script writers |

## The pieces

```
base head (mesh, quads, rigged)          face set (decal PNGs + face_set.json)
   │ head anchors (eye sockets,                │ measured: where the set draws its eyes and mouth
   │ nose tip, chin, forward)                  │
   ▼                                           ▼
 FaceUV ──── face material (CO_BaseHeadFace) ◄── character face profile (face_profile.json)
 front          skin: flat, two tones, from the face shadow map and FaceLightAngle
 projection     ears: the real light through a normal map
                decal: left eye, right eye, mouth, each placed by the profile, unlit
                nose: its shadow and a line where it turns away; no drawn nostrils
                outline: inverted hull, like the rest of the character
```

- **Base head.** One clean head mesh (about 12,000 quads) shared by characters. It has eye sockets and a nose but no
  modelled eyes or mouth. Made from a generated bust: voxel remesh, repair, decimate, QuadriFlow, then every point snapped
  back onto the bust (`base_head_build.py`). Fine forms (ear folds) come from a normal map baked from the bust
  (`base_head_bake.py`); the face's skin keeps no normal map, so its light stays flat.
- **Head anchors.** Where the head's eyes (the middle of each socket, found as the hollow below a smoothed copy of the
  head), nose tip and chin are. Measured, never typed (`face_rig.head_anchors`).
- **FaceUV.** A front projection that puts the head's eyes on the shared decal layout's iris points (1024 px canvas,
  irises at (277,282) and (747,282)): `face_rig.build_face_uv`.
- **Face shadow map.** Where light turns to shadow on the skin comes from a texture made from a smooth egg shape inside the
  head, not from the mesh, so no bump can blotch the face; a soft wedge beside the nose is the nose's shadow. One number,
  `FaceLightAngle` (degrees; 0 = light from the front, + = from her left), picks the split. The game sets it from the light
  and the head's forward.
- **Face set.** A folder of decals (one transparent PNG per expression) plus `face_set.json`, its manifest: name, where the
  set draws the irises, the expression list and the default. Any set fits any head.
- **Face profile.** Per character, measured once on the front concept: iris centres, eye width, nose, mouth line, mouth
  width, chin. It decides where the character's eyes and mouth sit and how big the eyes are; the set is only the drawing.
  Widths follow the iris spacing, heights the eye line to chin.
- **Three-part decal.** The shader draws a set's left eye with its brow, right eye with its brow, and mouth as three parts,
  each moved and scaled to the profile. The set's nose area belongs to no part, so drawn nostrils never show.
- **Nose.** No nostrils: it reads by its shadow (the shadow map's wedge), plus a thin line in the outline colour where the
  nose's side turns away from the camera (three-quarter views). The outline draws it in profile.
- **Outline.** The same inverted hull as the body and clothes (a Solidify pushed out with flipped normals, in the outline
  material), following the rig.
- **FaceFront.** A colour attribute on the head: how much each point faces forward at rest. The decal shows only where it
  is high, so the front projection never comes through on the ears or the back of the head, and the mask turns with the
  head.

## How to give a character a shader face

1. **Concept art.** Get the front concept (and the sheets in the request standard), lossless, flat lit, orthographic.
2. **Face profile.** Measure the front face on a grid: iris centres (the iris colour's centroid is accurate), one eye's
   width, nose tip, mouth line and width, chin. Save it as `face_profile.json` (example:
   `tools/blender_pipeline/courier/trace/face_profile.json`).
3. **Face set.** Request it per the standard, or use another character's set as a placeholder: it takes this character's
   placement from the profile.
4. **Build.** `face_shader_base.py` (FaceUV, shadow map, material, the set placed by the profile), then
   `base_head_attach.py` (the head cut under the jaw and blended onto the body's neck, weights from the old head,
   parented to the rig, the outline).
5. **Headgear.** `face/head_warp.py` moves hair, hats and clips made for the old head: a full warp by the head's change,
   or `push_only` (keep the shape, only clear the new skull). Hair whose fringe hangs in front of the face takes
   `push_only`; a hat on the skull takes the full warp.
6. **Check** (below), and show the owner the overlay.

## Checks

| Script | Shows |
|---|---|
| `face/face_overlay_concept.py` | The head beside and over the front concept, lined up by eye line and chin: do the eyes, brows and lips sit on the concept's? |
| `nightshade/face_expression_sheet.py` | Every expression of a set on the head, front and three-quarter (`--profile` for the character's placement) |
| `nightshade/face_shader_views.py` | The face under light from three directions, four views |
| `nightshade/assembled_views.py` | The whole character as she renders: full body four ways, head close-ups |

## What we learned (2026-12-02)

- **Measure the head, don't read it off a picture.** Eyes placed from points read by eye sat 7 mm low; the sockets found
  on the mesh are right.
- **Placement belongs to the character, not the set.** One set on several characters needs each character's eye size and
  mouth height; hence the profile and the three-part decal.
- **Rest-pose inverse must use weights that sum to 1.** The armature rescales a point's weights to 1; skipping that when
  moving a head into the rest pose put points 28 mm out.
- **Blender 5.3's QuadriFlow refuses a voxel-remeshed surface** even when every manifold check passes; decimating first
  gets it through.
- **Blender's Mix node has an A, B and Result per data type:** by name you get the first one; take the enabled one.
- **A full warp drags a fringe with the face.** Hair that hangs in front of the face only needs clearing off the skull.

## In the game

Not built yet. The Godot shader needs: the base head's UV maps (`UVMap`, `FaceUV`) and the `FaceFront` attribute (as a
vertex colour); the face shadow map, the ears' normal map and detail mask; the decal texture (or an array of the set's
expressions) and the three parts' scale and offset from the set and profile; the two split heights; the nose zone; and
`FaceLightAngle` computed each frame from the light's direction and the head bone's forward and right vectors.
