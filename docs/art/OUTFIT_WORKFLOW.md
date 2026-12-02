<!-- Written by Claude (claude-fable-5-2), 2026-12-02: the art department's handbook for making and adjusting outfits and body proportions on the shared base body. -->

# Outfit and body workflow

How an outfit is built in code on the shared base body, how a character's proportions are set, and how both are checked against a concept sheet. It is for an artist, or another Claude session, who has not seen the work and is asked to make or adjust an outfit, a proportion or a check picture.

**Status:** in use (the first character built this way is Nightshade). This page is the published copy of the handbook kept in the pipeline folder as `OUTFIT_WORKFLOW.md`; when the method changes there, this page is updated. Character art itself (concepts, renders, model files) is not in the repository: see [the art home](README.md).

**Where things are, as this page names them:**

- **The art hub:** the art folder beside the project (working files, concepts, renders; not in git).
- **The pipeline folder:** `tools/blender_pipeline/` beside the project (the Blender scripts; not in git). Paths such as `nightshade/outfit_build.py` and `proportions/proportions.py` are inside it.

## 1. Rules

- **Never save over the shared base scene** (`props_scene.blend` in the art hub). Every build opens it, works in memory and saves a NEW file. The same goes for any `.blend` another artist or agent owns.
- **Blender runs in the background:** `blender -b <file> --python <script> -- <arguments>` (Blender 5.3).
- **Your own files** go in the asset's folder in the art hub (`wip/characters/<name>/source`, `renders`, `textures`), renders named `<who>_<what>.png`. Log what changed in the asset's `BC_STATUS.md` (one line, kept under 15 lines) and the matching topic note.
- **Nothing is published by a build.** Exports go into the game only when the owner or the department taking them says so.
- **Patches:** long shell heredocs break on quotes. Write a patch as a small Python file doing asserted string replacement, run it, delete it. The system Python has no numpy: do array and image work inside Blender.
- A full rebuild takes about a minute. Give the command a generous timeout anyway.

## 2. What exists

One base body and skeleton for every character (VRoid humanoid, `J_Bip_*` bones), one model file per character, no visibility switching. A character is the base body, her own head, hair, outfit pieces, a hat, and a proportion profile applied on top.

| Thing | Where |
|---|---|
| Shared base scene (never saved over) | the art hub's `props_scene.blend`, root object `Courier_Outfit` |
| A character's build chain | `nightshade/build_all.sh` |
| Her outfit, as code | `nightshade/outfit_build.py` |
| Her head and its face layer | `nightshade/head_volume_build.py`, key points in `nightshade/trace/face_landmarks.json` |
| Her hair | `nightshade/hair_volume_build.py` |
| Proportions for any character | `proportions/proportions.py`, `proportions/assemble.py` |
| A character's proportion profile and sheet marks | `proportions/profiles/<name>.json`, `<name>.concept.json` |
| Checks | `proportions/body_compare.py`, `body_fit.py`, `landmark_fit.py`, `concept_grid.py`; `nightshade/render_sheet.py`, `head_views.py`, `face_compare.py` |
| The output: her model file | the art hub's `wip/characters/<name>/source/<name>.blend` |
| Notes | the asset's `BC_STATUS.md` (live state) and topic notes; script index in `nightshade/README.md`; tools in `proportions/README.md` |

The chain, in order: head, hair, outfit and hat, then `assemble.py` (her parts only, her profile applied), then the check renders. Temporary files are removed at the end.

    bash build_all.sh          # everything, then the hair overlay and close-ups
    bash build_all.sh all      # the same, plus the four-view turnaround

## 3. The loop for any change

1. **Find what the request is about on the concept.** Cut a zoomed, gridded piece of the sheet and look at it: `blender -b --python proportions/concept_grid.py -- <sheet> <out.png> x0 y0 x1 y1 zoom`. Read positions off the grid; do not work from the small sheet or from memory of it.
2. **Find the piece in the code** (section 4) or the profile key (section 5). Change the smallest thing that does it.
3. **Rebuild.** Outfit or head change: `bash build_all.sh`. Profile-only change: apply it to the built file in place, `blender -b <character.blend> --python proportions/proportions.py -- apply proportions/profiles/<name>.json save`, then run the full build once at the end to confirm it reproduces.
4. **Render the comparison and look at it** (section 6). Open every picture before sending it.
5. **Fix what you see, at most two or three rounds,** then check in with the pictures.
6. **Write it down:** one line in `BC_STATUS.md`, the detail in the topic note (current state first, open faults, a dated line under History). How a script works goes in its header.

Keep a copy of the "before" picture when the owner will want to compare.

## 4. How an outfit is made (`outfit_build.py`)

Everything is built in the base's **rest pose**: a T-pose, in metres, in the armature's own space. **Front is +Y, her right is +X, up is +Z.** (In the finished file she is posed, scaled and turned.) Outfits are always built on the base as it is; the profile rescales body and clothes together afterwards. Never build on a body that already has the `Proportions` shape key applied.

Rest-pose heights worth knowing (z, metres): hips joint 0.910, waist (spine joint) 0.963, chest joint 1.077, bust 1.17, upper chest joint 1.201, shoulder joint 1.273, neck joint 1.315, chin 1.344, eyes 1.449, top of the skull 1.59.

**Skin-tight pieces** (bodysuit, collar, gloves, boots, cuffs) are cut out of the body's own skin:

- A piece is a function `f(m)` that is **negative inside the piece**. `m` is the skin mesh with `m.x`, `m.y`, `m.z`, `m.ax` (the distance from the middle, so pieces are symmetric for free), `m.aw` (how much a vertex belongs to the arms, 0 to 1) and `m.lw` (the legs). Combine conditions with `np.maximum.reduce([...])` for "all of these" and `np.minimum` for "any of these". Helpers: `pw(z, [(z, value), ...])` a line through points, `seg(px, pz, a, b)` the distance to a segment, `sstep(a, b, x)` a smooth step from 0 to 1.
- `clip(SKIN, f(SKIN))` cuts exactly where `f` is zero, so edges are clean lines however coarse the body is. `pushed(piece, off)` moves the piece out along the normals (2 to 8 mm). `edged(f, width, off, "Plum")` gives the piece plus a gold strip along its edge.
- The piece keeps the skin's weights, so it follows every pose and every proportion change with no extra work.
- Skin under a piece is hidden through a vertex group on the body (for its Mask modifier), not deleted.

**Loose and hard pieces** (skirt, sash, belt, ring, gems, heels, hat) are lofted from rings of points:

- `loft(rings)` joins rings of equal point count; `tube(path, r)`, `torus(c, n, R, r)`, `circle(c, n, r)`, `blob(c, radii, axes)` (an ellipsoid, good for leaves and beads), `gem(c, sx, sy, sz)` (an octahedron).
- `body_r(angle, z)` is the body's radius at that angle and height (angle 0 is the front, positive toward her right): keep cloth outside it by a few millimetres or the body pokes through.
- Weights: `onehot("J_Bip_C_Hips")` for something rigid on one bone, `w_near(p)` for the skin's weights under a point, or a mix (a skirt is the hips at the waist and more of the thighs toward the hem).

**Making the object:** `make(name, [(V, T, W, material), ...], OUTFIT, thick=, subsurf=, recalc=)`. `thick` adds cloth thickness, `subsurf=1` smooths, `recalc=True` fixes normals for closed solids. Colours are a dictionary near the top of the script; a new entry gives a flat cel material with the standard outline.

**Naming:** a character's outfit objects share a prefix (`NS_` for the first character) and the build deletes every object with that prefix before it starts. Anything that is not outfit must not use it: her own head is `Head_<name>`, her hair has its own prefix.

**The shading is flat.** A ripple of a few millimetres does not show. Folds, seams and embroidery have to be drawn: thin dark or gold tubes lying on the surface, flat shapes cut from the skin, or a texture.

**Embroidery on a skin-tight piece:** the pattern is a function too, drawn in the flat plane of distance-from-the-middle and height, so it is symmetric. Lines a few millimetres wide are much finer than the body's triangles, so the piece's area is subdivided three more times before the cut (about 1 mm edges), then the pattern is cut and pushed out past the cloth it lies on. Keep it inside the piece's gold edge.

## 5. Proportions (`proportions/`)

A profile is a small JSON of factors (the keys are listed at the top of `proportions.py`): the standing `height`, `body` (the body's size against the head), lengths per segment, section widths and depths (`neck`, `shoulder_w`, `chest_w`, `waist`, `hip_w`, `thigh`, `calf`, and the arm's), `bust`, `butt`, where the head sits on the neck (`neck_up`, `head_fwd`), `heel`, and the stance.

Lengths and joint positions go through the bones. Widths are one smooth warp of rest-pose space, stored as the shape key `Proportions` on every skinned mesh, the same warp for body and clothes, so the clothes keep fitting. Both are rebuilt from the profile on every apply.

**Fitting a character to her sheet is measured, in this order** (`proportions/README.md` has the run lines and what to mark where): `landmark_fit.py` sets the lengths from points marked on the sheet (shoulders, elbows, wrists, navel, crotch, knees, ankles); `body_fit.py` sets the widths from edges marked on it; `body_compare.py` says how big the head should be; then `landmark_fit.py` once more to settle. Look at the picture of the marks on the sheet before trusting a fit: one misplaced mark moves the whole result.

What was learned the hard way:

- **Scaling a region must not drag its neighbours' shape.** The torso's length used to stretch everything above the waist: the bust came out a quarter too tall for its width and the hanging arms a sixth too long. Now the extra length is taken up below the bust, and the chest, bust and arms ride up unstretched. The bust takes only a small share of the chest's width factor. When a part "looks stretched", look for a factor it is inheriting before changing its own size.
- **`body` sets the head against the body.** A head that is 30 pixels tall on the sheet gives a range, not a number: say the range.
- **Heel height belongs to the shoes** (a constant in the outfit build) and the profile's `heel` must equal it.
- **The fit reads silhouettes.** Anything that is not body (a skirt, hair, a hat) must be named in the marks file's `hide_for_fit`, or the fit measures that instead. Run it without `write` first and read the table.
- **Animation clips are baked per character:** bake them again after any profile change.

## 6. Checks, and how to read them

    blender -b <character.blend> --python proportions/body_compare.py -- proportions/profiles/<name>.concept.json <renders>/<who>_body_compare

writes the whole figure from the front and the side, and larger pictures of the head, the neck and shoulders, and the hips. Each is **the concept, the model, and the two mixed with the model's outline in red**, at one scale. Registration: the floor and the tip of the chin (so chin-to-floor agrees by construction), the front view centred on the body's middle, the side view lined up at the waist. With the body registered, a part of the wrong size or in the wrong place shows directly.

    blender -b <character.blend> --python nightshade/render_sheet.py -- turn <out.png>      # four views
    blender -b <character.blend> --python nightshade/head_views.py -- <out.png> [nohair | neck]

Before saying a change is done:

- The changed part against the concept, from the front AND the side, and the turnaround for the back.
- Nothing poking through: skin through cloth, cloth through cloth, the neck through a collar.
- The parts next to the change: a longer torso moves the bust, shoulders and arms; a bigger head moves the hat and hair.
- Numbers where there are any (the scripts print them): quote them, with the value before.

## 7. Recipes

| Asked for | Do |
|---|---|
| A hem, neckline or cut-out higher or lower | Change the height numbers in that piece's function (rest-pose z, in metres) |
| A piece thicker, or skin showing through it | Raise its push-out, or the margin over `body_r` for lofted cloth |
| A new skin-tight piece | Write `f_new(m)` negative inside it, `make("<prefix>New", edged(f_new, 0.005, 0.003, "Plum"), OUTFIT, subsurf=1)`, add its cover to the hide group |
| A trim line | `edged` for an edge; a thin `tube` on the surface for a line across a piece |
| Embroidery, a motif, a seam on a skin-tight piece | Add a shape to the piece's pattern function (section 4) |
| An accessory | Loft it, weight it to the bone it hangs from or to the cloth under it, add it to an existing `make` |
| A colour | Add it to the colour dictionary, use the name |
| Folds | Draw them (thin tubes), or request a texture (section 9) |
| Taller, shorter, longer legs, narrower waist | Against a sheet: mark the landmark or section and run the fit (section 5). By hand: the profile key, applied in place |
| A new character from a concept sheet | Mark the front and side registration, landmarks, sections and head in `profiles/<name>.concept.json`; run the fits in the order of section 5 |
| Head bigger or smaller against the body | `body` in the profile (a smaller `body` is a bigger head); check the hat and collar afterwards |
| Head higher, lower, further forward | `neck_up`, `head_fwd`; then check where the head meets the neck |
| "It looks stretched" | Find which factor the part inherits (section 5) before changing its own size |

## 8. Working with the owner

- **Overall shape before detail.** Silhouette and proportion first; strands, trim and embroidery after.
- **Key points and smooth curves, not strict tracing,** when matching a shape to a concept: mark a few named points (anatomical landmarks for a head), draw the curve through them over the concept, get a yes, then build.
- **Measure, do not reason.** A position worked out from the profile's numbers was 1 cm off where measuring the built file was exact. If the file can tell you, ask the file.
- **Generated sheets disagree between views.** Decide which view owns which part and say so.
- **Every check-in on size or proportion carries the overlay pictures.** The owner judges from the images and may mark them up: marks drawn on a fixed-frame overlay can be read back as coordinates.
- **Say what is rough or unverified,** including pictures you did not open. Lead with what changed and by how much.
- **Plain words.** Name things as the owner would ("the skirt's hem"), not by the script's variable.
- **One question at the end, with its choices,** when there is a real decision. Otherwise just report.
- **When told to leave something alone, leave it alone,** even if the sheet disagrees: say what the difference is.
- Ask before anything destructive, before changing a value the owner has already accepted, and before touching another artist's files.

## 9. Textures from another agent

An agent that generates images can paint a texture to order. Write the request as a hand-off note in the asset's folder: the exact file name and folder to drop it in, the size and format, a template image in the exact framing, the pixel positions of what must land where, what to leave out, and a status section the other side adds a line to. Make the build pick the file up by name when it exists and fall back to a stand-in until then. Once it is delivered and confirmed, archive the note.

A face drawn this way works as a projected layer: the head carries a UV layer that is the concept's front view projected straight on, so anything painted at a pixel of that view lands at the same place on the face. It reads well from the front and three-quarters and smears in pure profile.
