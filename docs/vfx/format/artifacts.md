# Artifacts: what you see, why, and the fix

A lookup for the fix step. Find the symptom on the sheet, check the cause in the spec, apply the fix, render
again. Each entry is tied to how the runtime works; the ones marked *seen* were reproduced with the render
command.

## Nothing, or too little, shows

| You see | Likely cause | Fix |
|---|---|---|
| Render warns "nothing shows in any frame" | The camera frames the wrong area (`preview.extent`, `preview.center`); `opacity` or the material's `alpha` at 0; an erode `amount` that starts near 1; a mask whose `start` and `end` leave nothing between them. | Check each in that order. Render one frame with `--frame` at the time the layer should be strongest. |
| Render warns "covers under 1% of the frame at its largest and stays within a small part of it" | `preview.extent` much larger than the effect. Sparse effects whose pixels reach across 30% or more of the frame (a few motes, rain) are not warned: zooming in would only cut them off. | Lower `preview.extent`. |
| Render warns "runs off the frame" | `preview.extent` smaller than the effect's reach, glow included. | Raise `preview.extent`. It changes only the framing, never the game. |
| A layer never appears | Its `start` is at or after `duration` (a validator error), or `enabled` is false. | Move `start` inside the effect. |
| A layer never appears under a style, though it does without | The style drops that layer's role (toon drops `distortion`, hologram drops `smoke` and `debris`...). | Expected, if the role is right. If the role is wrong, set it; if the layer carried the hit, rebuild the hit with roles the style keeps. |
| A layer stops early | `start + life` runs past `duration` and is cut there (a validator warning). | Shorten `life` or lengthen `duration`. |
| A `decal` shows nothing | Nothing opaque inside its box: it sits above the ground, or its box (`size` y) is too short to reach it. It lands on opaque surfaces only, never on the effect's own layers. | Put its `position` at the ground's height (`preview.ground` on the sheet) and give `size` y some reach. |
| A `light` changes nothing on the effect | A light lights the game's lit surfaces; the effect's layers are unshaded and glow by emission. | Expected. Judge it on the sheet's ground (3D) or backdrop (2D). |

## Shape and pattern

| You see | Likely cause | Fix |
|---|---|---|
| A 3D slash or ring reads as a thin line in the front rows but full in the high row (*seen*) | Flat meshes (`arc`, `ring`, `disc`, `quad`) and `plane` `xz` sprites lie in the ground plane; the front camera is only 18 degrees above it. | `"rotation": [90, 0, 0]` stands the shape up facing the front camera. Lean with x, tilt with z, check with `--frame`. If it should lie on the ground, keep it flat and judge it from the high row. |
| A hard seam across a ring, disc or radial pattern (*seen*) | `noise` or `voronoi` `scale` is not a whole number on the axis that wraps (u around a ring, x of `polar`), or a `uv_transform` rotates or scales the UVs before it. On a `polar` angle, some whole numbers still leave a seam along one ray. | Whole-number `scale` on the wrapping axis, a power of two (16, 32, 64) on a `polar` angle; `polar` `angular_scale` whole too. |
| The pattern swims or jumps when its scale animates | The noise only tiles at whole-number scales, so a curve on `scale` steps the tiling. | Keep `scale` constant; animate with `speed`, a `scroll` node, or `uv_transform` `offset`. |
| Noise flows far faster (or slower) than its `speed` suggests | `noise` and `voronoi` `speed` is in cells per second: the same speed at a larger `scale` crosses the shape in less time. | Divide by the scale: to cross the shape once a second at `scale` 8, use speed 8. |
| A beam turns into a bright blob | It points toward the camera, so it is seen end on, as wide as its `width`. | Run beams across the view; keep wide glow beams moderate. |
| A post or log made from a `cylinder` is hollow at the ends | `cylinder` is an open tube. | A small sphere (or disc) at each end. |
| A smoke flipbook puff comes out half the size you set | The shipped `smoke_puff_8x8.png` fills only about 35 to 60% of each tile. | Make the sprite about twice the size you want the puff. |
| The silhouette is mush | Too much noise: several octaves, small cells, used as alpha directly. | Fewer `octaves`, a lower `scale`, and multiply the noise into a clear mask or shape instead of using it alone. |
| A wobble only moves along the diagonal | `distort` was given one number, which pushes both UV axes the same way. | Two noises into a `combine` node, then `distort` by that ([format.md](format.md), "Wobble with distort"). |
| A trail shrinks to a dot at the end | `length` is seconds of path behind the head; with `ease` `out` the head slows, so the last seconds cover little distance. | Usually right for a swing. Otherwise use `linear` ease or a longer `length`. |
| A trail or shape vanishes in one frame | Non-burst layers hide the moment their life ends. | Fade `opacity` to 0 over the last 15 to 20% of the life, or let `width` (trail) or `size` fall to 0. |
| Distortion does not bend the slash or sparks | A distortion layer bends the scene behind the effect, drawn before it, not the effect's own layers. | Expected. Judge it against the stage's grid. |
| You cannot tell whether a distortion does anything | A tile is too small to show a bend. | Render the frame where it is strongest at full size (`--frame <t> --size 960x540`), again with `"enabled": false` on it (a copy of the spec), and compare the grid lines. |
| A distortion near the ground is cut off in a straight line | Its camera-facing quad goes under the floor, and the floor hides that part. | `"depth_test": false` in its material. |
| Sparks on a slash burst from one spot, or appear all along the arc at once | A point emitter, or a `ring` emitter without `emit_sweep`. | `emit_shape` `ring` with the arc's radius, `emit_angle` set to the arc's angle, `emit_sweep` true, and the burst's `life` set to the time the blade takes to cross ([format.md](format.md), "Sparks that leave a blade"). On an animated model: `emit_shape` `anchor` on the blade ([models.md](models.md), section 11). |

## Color and glow

| You see | Likely cause | Fix |
|---|---|---|
| No bloom anywhere; validator warns "nothing gets brighter than glow.threshold" | `emission` times color (times a burst's `color_random` pick) never exceeds the glow threshold (1.0). Hex colors top out at 1.0. The lint fires only for an effect that gives off light: some layer draws with blend `add` and `glow.intensity` is above 0. | Emission 2 to 5 on the hot core, or an HDR color such as `[3, 2.4, 1.6]`. An effect that only veils or covers (fog, smoke, dust, leaves, coins: every layer `mix`) needs no glow. |
| Everything white and blown out, the shape lost in bloom (*seen*) | High emission on a white color across the whole shape. | Keep the high emission for the core: ramp the body through `$primary` and `$secondary` with `gradient_map`, and lower the body's emission. Lower `glow.intensity` or `glow.bloom` if needed. |
| A fading white shape turns into a gray ghost (*seen*) | Additive white at low opacity looks gray on a dark background. | Shift the color toward `$secondary` as it fades (the `life` built-in into a remap, [format.md](format.md)), or erode or shrink it away instead of fading it. |
| A colored layer is faint or invisible, and the validator warns "Alpha: ... a node that outputs a color, so alpha reads its red channel" | `alpha` names a color node (a `gradient_map`, an `rgba` texture); a color used as a number is its red channel, which is near 0 for a blue or green ramp. | Point `alpha` at the number node the ramp reads, or at one channel: `"ramp.a"`. |
| A layer is gray, with no color | `color` names a node that outputs a number (noise, mask, shape); a number shown as color is gray. | Put the number through `gradient_map` and use that as `color`, or use a palette color and the node as `alpha`. |
| Dark smoke or dust does not darken the scene | `blend` is `add` (the default), which can only brighten. | `"blend": "mix"` on that burst or material. |
| A restyle does not change some colors | They are hex or array literals; styles change only palette names. The validator warns when no palette names are used. | Write `$core`, `$primary`... and put the colors in `palette`. Keep literals only where a color must not follow the style. |
| 2D glows on the sheet but not in the game | The project has HDR 2D off, or the game has no WorldEnvironment with glow. The render stage turns HDR 2D on by itself, so the sheet cannot show this. | Ask the user, then `scripts/install-addon.sh --hdr-2d`; a WorldEnvironment whose Environment has background mode Canvas; `apply_glow` (SKILL.md, section 4). |
| In 2D, a `dim` flash darkens part of the effect (*seen*) | In 2D a dim darkens everything drawn before it, which includes the layers listed above it. | List the `dim` layer first. (In 3D a dim is always behind the whole effect.) |
| Flat bands or steps in a soft gradient | A `posterize` node, the style's `alpha_steps` or `dither` pass, or `hold` eases. | Intended for toon and pixel looks. For a smooth look remove them, or render with a style that has none. |
| A light floods the whole floor, and decals and the effect's shape wash out | `range` too large or `energy` too high for too long. | Lower `range`, raise `attenuation` (3D), or keep the high `energy` to a few frames. |
| A light near the floor makes a white dome on it | Within about 0.7 m of the floor a light blows out the spot under it. | Hold it higher (1 m or more), and keep its sustained `energy` near 2 to 3.5; one or two frames above that read as a flash. |
| A faint pool of light stays where the light should be off | A light at even 0.03 energy still shows on a dark floor. | End the `energy` curve at 0. |
| A 2D light floods the whole sheet | In 2D the light also lights the render's backdrop, and its `range` is wider than the frame. | A `range` smaller than the frame (`preview.extent` is half its height). |
| Smoke, fog or a light shaft cuts the ground in a hard line | A big see-through shape crossing opaque geometry. | Multiply a `depth_fade` node into its alpha (3D). |

## Timing

| You see | Likely cause | Fix |
|---|---|---|
| A curve seems to do nothing, or finishes far too early | Keys written in seconds. The validator rejects `t` above 1, but seconds below 1 pass and end early. | `t = seconds into the layer / life`. |
| The sheet (and the game) run well past `duration`, with near-empty frames at the end; the validator may warn "Timing: this one-shot effect plays for ... s" | A one-shot effect plays until its last particle is gone, so a long `lifetime[1]` stretches it, even when the particles have already faded through `alpha_over_life`. | Shorten `lifetime`, or let `alpha_over_life` reach 0 only at the end of the particle's life. |
| A flash or one-frame beat is missing from the sheet | It falls between the evenly spaced frames, and the motion strip covers only 12 frames from just before the first event or flash. | `scripts/render.sh <spec> --frame <t>` at its start. |
| A flash is missing in the game sometimes; the validator warns "under one frame at 60 fps" | Its `life` is shorter than a frame (1/60 s), so a frame can step over it. | `life` 0.03 s or more. |
| A flash stays on far longer than its `life`; the validator warns "stays on for the whole ... hold" | The flash is on when a hit-stop begins, and the hold freezes effect time, so the flash holds too (*seen*). | End the flash before the hit-stop's `at` or start it after, unless a held flash is what you want. |
| The effect looks choppy | The style's `frame_step` (12 = on twos). | Intended: anime, toon, pixel_art, ink, painterly, flipbook_drawn and storybook step their frames. Use a style with `frame_step` 0 for smooth motion. |
| Everything feels mechanical | Linear curves: equal steps between strip tiles. | `out` or `expo_out` on growth, `in` on erode and fade-out. |
| The hit-stop lasts twice as long in the game | The game freezes with `Engine.time_scale = 0`, which also freezes the effect; the effect then holds again on its own clock. | Freeze the gameplay nodes instead (animation players, physics), not the time scale. |

## Styles

| You see | Likely cause | Fix |
|---|---|---|
| Under a style with `alpha_steps` (toon) faint glows and soft edges disappear (*seen*) | `alpha_steps` rounds opacity to the nearest step, so anything under half a step (1/6 with 3 steps) vanishes. | Intended: toon shapes are flat. If a glow must stay, raise its opacity in the faint part (a `remap` with a lower `power`), or use a shape with a clear edge. |
| Under toon a faint wash or haze becomes a hard flat plate | The same rounding works upward: opacity above about a sixth snaps to a third, so a soft fill at 0.2 shows as a solid shape at 0.33. | Keep fills either clearly visible or under a sixth, or drop the fill under that style; author for the style from its own examples. |
| The validator warns `Style rule (<style>): ...` | The effect breaks one of the style's rules (too soft, stretch under pixel_art, add blend under ink...). The warning names the field and the fix. | Fix it: the rules say what the style needs. `scripts/validate.sh --style <name>` prints them all. |
| The validator warns `Style: ... under one drawing` | Under a stepped style, a layer lives less than one drawing. It shows for its whole life, but its curves are read at one or two drawings: their first values, at most a jump to their last, nothing between. | Give it a life of at least one drawing (the warning says how long), or its role its own `frame_step` in a house style. A sprite, mesh_shell or screen layer that is a one-frame flare can become a screen_flash, which keeps the smooth clock. |
| Small particles or thin lines vanish under pixel_art or retro_3d | `pixelate` samples once per block and `vertex_snap` collapses anything smaller than its grid. | Bigger particles and thicker shapes: author for the style from its own examples. |
| An ink line or outline does not show | The `outline` pass needs blend `mix` for a dark line and shapes with a falloff (softness 0.15 to 0.3); a hard shape gets only a hairline. | Soften the shape's edge a little, and keep the style's `mix` blend. |
| A restyle changes nothing about the shapes | A style cannot change a shape: it changes edges, timing, textures, passes and which layers show. | Author for the style ([styles.md](styles.md), sections 1 and 2). |

## Particles

| You see | Likely cause | Fix |
|---|---|---|
| Two bursts make the same pattern, or particles mirror each other | Same `seed` and `count`: the same hash gives the same directions. | A different `seed` per burst. |
| Every particle the same size, speed or lifetime | A single number where a `[min, max]` range belongs. | Ranges for `size`, `speed`, `lifetime`, `spin`. |
| Sparks look like blobs or dots | `stretch` 0 and `shape` `dot`. | `"shape": "spark"`, `stretch` 0.02 to 0.06, `drag` 3 to 8. |
| Sparks fly out of the frame | Travel is about `speed / drag`. | More `drag` or less `speed`. |
| The spray is too wide or too narrow | `spread` is the cone: 0.5 is a half sphere in 3D, a half circle in 2D; 1 is every direction (the default). | 0.2 to 0.4 for a directed spray. |
| Particles pass through the ground | The burst has no `ground`. | `"ground": <height>` and `on_ground` `die`, `stick` or `bounce`, with `preview.ground` at the same height. Or end them first: shorter `lifetime`, more `drag`. |
| Rain falls but nothing splashes | The drops' `lifetime` ends before they reach the ground, so no drop lands and no child is born. | A `lifetime` that covers the fall (height / speed), and a ground on the drops. |
| The sheet ends on empty frames after a splash or firework | A one-shot effect with children plays until its parents' longest lifetime plus the children's. | Keep the parent's `lifetime` close to when its particles land. |
| Rain or snow in a `volume` covers only part of the frame | The box does not reach the subject: the front camera sits about `3.4 x preview.extent` from it. | A bigger box, or `volume_ahead` about that distance. A "runs off the frame" warning means nothing for a volume. |
| Leaves or coins draw over each other in the wrong order | Cards never write depth. | `mesh` particles with `blend` `mix` write depth. |
| Two copies of an effect flicker in step in the game | Both were given the same `options.seed`. | Leave `seed` out of `spawn`: each copy then gets its own. |

## Loops

| You see | Likely cause | Fix |
|---|---|---|
| A pop at the loop point; the validator warns `Loops: ...` | A curve on a layer that runs the whole loop has different first and last values, so the value jumps when the loop wraps. | Make the first and last keys equal, or keep looping layers constant and let `speed` scroll the detail. For a snap that must happen while hidden, end on a `hold` key and a last key back to the first value. |
| A burst fires again with a jump each loop | A one-shot burst restarts every cycle. | Use a `rate` burst: in a looping effect it emits all the time. |
| The loop starts sparse and fills up | A `rate` burst without `prewarm`. | `"prewarm": true`. |
| The loop's first frame and its last frame show different particles or patterns | Streams, scrolling noise, flipbooks by `fps` and flicker keep counting across loops: the first loop's start was never the continuation of its end. | Expected. Check the seam with the frames each side of the loop point: `--frame <duration - 0.017>` and `--frame <duration + 0.017>`. |

## Effects on a model

| You see | Likely cause | Fix |
|---|---|---|
| A trail on an anchor draws nothing, or the anchor stays at the origin | The effect has no `motion` (an anchor then sits at the origin until a game binds it), or the anchor name is a track the motion file lacks (a validator error that lists the real ones). | Bake a motion file and set `motion` ([models.md](models.md)). |
| The model stands in its rest pose | The model has no clip with the motion file's name (the render warns). | Bake the motion from the same model and clip as `preview.model`. |
| The trail rides beside the blade, not along it | The tracks' offsets in the bake are wrong. | Render with `--anchors`; bake again with the offsets `rig.gd` prints. |
| The trail is short at first, then full length | A trail on an anchor never reaches back before the layer's start. | Start the trail a few frames before the swing is fast (rig.gd suggests the offset). |
| Anchors freeze near the end | The effect reads the clip past its end; a clip that does not loop holds its last pose (the validator warns). | Shorten the effect, lower `motion.offset`, or bake a looping clip with `--loop`. |
| In the game, the model runs ahead of the trail after a hit | A hit-stop holds the effect, and the baked anchors with it, while the character's animation runs on. | Pause the character's animation for the hold in the `hit_stop` handler. |
| Sparks born on the blade ride along with the character instead of staying behind | The effect is a child of the moving character: baked births lie in the effect's space and move with its node. | Spawn the effect under the world at the model's transform from the clip's start ([models.md](models.md), section 8). |
| Sparks on an anchor all come out in one place | A one-shot burst (`count`, no `life`) is born all at once where the anchor is at `start`. | Give the burst a `life` over the swing's fast window and a `rate`. |
| An aura off the body looks thin | Points on the far side of the body are hidden by it, and small particles are a pixel or two at the sheet's size. | More particles than seems needed, sized for the frame. |

## 2D

| You see | Likely cause | Fix |
|---|---|---|
| 2D particles fly down when they should rise | +y is down in 2D, and the default `direction` `[0, 1, 0]` points down. | `"direction": [0, -1, 0]` for up. Positive `gravity` falls. |
| A 2D shape turns the wrong way | Positive 2D `rotation` is clockwise on screen, and an arc's u runs clockwise. | Negate the angle. |
| A 2D layer is the wrong size | Without a `size`, radius or `scale`, a 2D layer takes the pixel default (a 120 px sprite, a 60 to 100 px ring, 5 to 12 px particles). | Set the size from the game's sprites: a hit spark is roughly as big as the character it hits. |

## Validator messages that look odd

| Message | Meaning |
|---|---|
| "a comma before ']' (a trailing comma)" or "has a leading zero" | Godot reads it, other engines' JSON readers do not. Remove it. |
| "appears twice in the same object" | A key written twice: the last one wins. Keep one. |
| "this field cannot be a curve" or "this color cannot be a curve" | The field is a constant in the catalog ([catalog.md](catalog.md)). |
| "t is 2.0; curve times run 0..1 across the layer's life, not seconds" | A curve key in seconds. See Timing. |
| "write every axis" or "a 3D rotation is [x, y, z] in degrees" | A lone number for `position` or a 3D `rotation`. Write `[0, 1, 0]`, `[90, 0, 0]`. |
| "node \"b\" is defined below this one ... move \"b\" up" | A node reads only nodes above it in the list. |
| "\"n\" outputs one number and has no parts" | A part (`.x`, `.r`) on a node that outputs a number. Parts exist on UV nodes (`.x`, `.y`) and color nodes (`.r`, `.g`, `.b`, `.a`). |
| "a burst with a rate needs a life" | An explicit `"life": 0` on a stream. Remove it (a stream defaults to the rest of the effect) or give it seconds. |
| "only valid in a 3d effect" | A 3D-only field in a 2D spec: `billboard`, `plane`, `facing`, `depth_test`, `bow`, `axis`, `normal`, `orbit_axis`, `volume_ahead`, `attenuation`, `preview.model` ([format.md](format.md), section 11). |
| "a sphere mesh needs a 3d effect" | `cylinder`, `cone` and `sphere` exist only in 3D. In 2D use `disc`, `ring`, `arc` or a sprite with a `shape` node. |
| "a decal layer needs a 3d effect" | Decals project onto 3D surfaces. In 2D use a sprite. |
| "\"depth_fade\" works only in a 3d material" | `depth_fade` in a 2D effect, or in a `screen` layer, whose material is 2D in either space. |
| "orient: \"flat\" lays a particle on the ground in 3D" | `orient` `flat` in a 2D spec. Use `camera`, `velocity` or `tumble`. |
| "bounce is a closed formula only without drag" | `on_ground` `bounce` with `drag` above 0. Set drag 0, or use `die` or `stick`, which work with drag. |
| "names that start with \"kit:\" are kit textures" | An asset of yours named `kit:...`. Kit names are the style's; rename the asset. |
| "\"land\" needs the parent ... to have a ground" | A child burst with `spawn_on` `land` whose parent has no `ground`. Give the parent one, or use `death`. |
| "is not in anchors and the effect has no motion file" (a warning) | A `follow` or anchor name with nothing behind it: it stays at the origin until a game calls `bind_anchor`. |
| "a .obj mesh must be imported by the Godot editor first" | Only `.glb` and `.gltf` (and Godot's own `.tres`, `.res`) meshes load directly. Ask the user to open the project in the editor once, or use a `.glb`. |
