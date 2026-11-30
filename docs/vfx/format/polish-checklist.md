# Polish checklist

Use this with the contact sheet open. Answer each question from what you see in the frames, not from what the
spec says it should do. Do two passes: the stills (pass 1), then the motion strip on its own (pass 2). Vision
reads still frames better than timing, which is why timing gets its own pass.

## Reading the sheet

- **Header:** the effect's name, 2D or 3D, its play duration (hit-stop holds included), the style, and where the
  motion strip starts.
- **Frame rows:** 12 frames at even steps through the whole effect, from the 3D front camera (from the +Z side,
  18 degrees above). In 3D a third row repeats every other frame from a high camera (52 degrees above, from the
  other side). Frame `i` is taken at `(i + 0.35) / 12` of the play duration, so the first frame is not at 0, and a
  beat of one to three frames can fall between two samples.
- **Motion strip (last row):** 12 consecutive frames at 60 fps, half size. It starts two frames before the first
  event or screen_flash, or at 0 when there are none. One tile is 1/60 s: count tiles to measure timing. When
  that puts it where nothing happens (an effect with no events whose hit comes later, a `cue` at 0, a
  charge-up's release, the busy part of a loop), move it with `scripts/render.sh <spec> --strip-at <seconds>`
  (play time; the header says where the strip starts).
- **Labels** are play time. After a hit-stop, play time runs ahead of effect time by the hold.
- **Scale:** a 2D frame shows about `2.2 x preview.extent` pixels top to bottom. In 3D the grid's cells are 1 m
  (fine lines every 0.25 m) and the grid is at `preview.ground`. The ground (3D) and backdrop (2D) show the pool
  of an effect's `light` layers.
- **A model** (`preview.model`): drawn in every frame, posed at the motion's clip. With `--anchors`, each track
  is a line with a cross every 1/30 s: crosses far apart are the fast part of the swing.
- **A comparison sheet** (`--reference`): the reference's frames on the top row, yours below at the same
  milliseconds from each one's hit, both timing reports printed underneath. Compare the numbers, not your
  count of the tiles.
- To see a moment the rows skip: `scripts/render.sh <spec> --frame <t> --size 960x540` (`t` in play time).

Write one line per failed check: what you see, and the field you will change. Fix the worst one or two, render,
and check again.

## Pass 1: the stills

### 1. Anatomy: anticipation, a sharp hit, dissipation

Ask:
- Do the first frames show a small or building start, rather than the effect already at full size?
- Is there one clearly strongest frame (the hit: biggest, brightest)?
- Do the last frames break up or fade, so the last visible frame is weaker than the hit?

A failing sheet: frame 1 is already at peak size and brightness; the effect holds one intensity and then is
gone; or the last frames of the rows are empty for a third of the sheet (a dead tail).

Fix in the spec:
- Start `scale` or `size` small and curve it to the peak with `expo_out` or `back_out`.
- Give `emission` an early peak: `{"curve": [[0, 2], [0.1, 5], [1, 1]]}`.
- Dissipate: an erode `amount` that rises to 1, an `opacity` curve that ends at 0, a size that shrinks.
- A dead tail: the sheet runs until the last particle dies, so long particle lifetimes that have already faded
  leave empty frames. Shorten `lifetime[1]`, or end `alpha_over_life` later so the particles stay visible as
  long as they live. A non-burst layer cut off while still bright: lengthen `duration`, or shorten its `life`.

### 2. Layering: a primary shape, secondary elements, tertiary detail

Ask:
- In the strongest frame, can you name the primary shape (a crescent, a ring, a star)?
- Are there secondary elements (sparks, a flare, a flash) that start at the hit?
- Is there tertiary detail (dust, embers, smoke, distortion) that lingers after the rest?
- Do the layers differ in size and speed: a big slow shape, small fast sparks, slow drifting dust?
- Does each layer's `role` (the validator's `roles:` line) say what it is in the frames? A style treats layers
  by role, so a hot center left as `glow`, or chips left as `sparks`, are drawn wrong under a style.

A failing sheet: one shape alone; sparks as big and bright as the main shape, competing with it; every layer
appearing on frame 1 and leaving together.

Fix in the spec:
- Add a `burst` at the hit (`start` = the hit time): 12 to 40 particles, `shape` `spark`, `stretch` 0.03,
  `drag` 4 to 7.
- Add a slow tertiary layer: a `burst` with `shape` `smoke`, `blend` `mix`, low `speed`, longer `lifetime`; or a
  `distortion` ring at the hit.
- Stagger `start` times. Secondary elements smaller, faster and shorter than the primary.
- Set `role` on every layer: `core` for the main shape, `debris` for chips that fall (never inferred).

### 3. Color: a hot core to a cooler edge, brighter than white where it should glow

Ask:
- In the strongest frame, is the core (or the leading edge) the brightest and whitest, falling to the primary
  color and then the secondary toward the edges?
- Is there a bloom halo, and only around the hottest parts? (An effect that only veils or covers the scene,
  every layer blend `mix`, such as fog, smoke, dust, leaves or coins, needs no halo; the validator asks for
  glow only when something draws with `add`.)
- As it fades, does the color shift toward the secondary or dark color?

A failing sheet: one flat color; everything white and blown out, the shape lost in bloom; no halo anywhere; a
fading white shape that turns into a gray ghost; dark smoke that does not darken anything.

Fix in the spec:
- `gradient_map` the shape's own falloff through `$secondary`, `$primary`, `$core` ([format.md](format.md),
  "A hot core to a cool edge").
- Emission 2 to 5 on the core, 1 to 1.5 on the body. The glow threshold is 1.0: only emission times color above
  it blooms.
- Blown out: lower the body's emission, or `glow.intensity` and `glow.bloom`.
- Cool it down over its life with the `life` built-in ([format.md](format.md), "Cool down over the layer's
  life").
- Smoke that should darken: `blend` `mix`. Additive blending can only brighten.

### 4. Readability: reads at gameplay distance, at half speed, clear in one frame

Ask:
- Squint at the strongest frame, or look at the half-size strip tiles: is the silhouette still a clear shape?
- In 3D, does it read from both camera rows?
- Does one frame show direction: which way the slash travels, where the impact landed?
- At the size it will appear in the game (from your plan), will the detail survive or turn to noise?

A failing sheet: noise fills the whole silhouette; a flat arc that is a thin line from the front camera; low
contrast against the dark stage; the effect fills the whole frame or is a speck.

Fix in the spec:
- Fewer noise `octaves`, larger cells (a lower `scale`), a stronger mask edge (a small `feather_end`).
- Stand flat shapes up: `"rotation": [90, 0, 0]` faces the front camera ([format.md](format.md), mesh_shell).
- More contrast between core and body: a wider ramp, a higher core emission.
- Low contrast against a busy game scene: a short `dim` screen_flash at the hit darkens behind the effect.
- Frame it: `preview.extent` to the effect's reach (the render warns when it runs off the frame, or when it
  covers under 1% while staying within a small part of it).

## Pass 2: motion and timing, on the strip

Look only at the motion strip. Count tiles (1/60 s each). Then use the frame rows for the slower decay.

Ask:
- **Attack:** how many tiles from first visible to the peak? A hit should peak within 1 to 4 tiles. A charge-up
  may take longer on purpose.
- **Hold:** is there at least one held or stepped beat? A hit-stop shows as identical consecutive tiles; a
  `frame_step` style shows runs of five identical tiles (12 drawings a second on a 60 fps strip). Stylized looks
  need one.
- **Easing:** does the main shape move in big steps at first and small steps at the end? Equal steps are linear
  and read as mechanical.
- **Decay:** is the decay clearly longer than the attack (two to five times is common)?
- **Pops:** does anything appear or vanish between two tiles with no in-between, at full strength?
- **Flash:** is a screen_flash on screen for 1 to 3 tiles, at the hit?

Fix in the spec:
- Slow, even growth: an `out` or `expo_out` ease, and an earlier peak key.
- No hold: a `hit_stop` of 0.04 to 0.08 s at the hit (with a shake and a short flash), or a style with
  `frame_step` 12.
- Decay as short as the attack: longer `life` on the fading layers, an erode curve with ease `in`, longer
  particle `lifetime`.
- Pops: fade `opacity` over the last 15 to 20% of the layer's life; let a trail's `width` fall to 0.
- A flash that lasts more than 4 tiles: shorten its `life` to 0.03 to 0.05 s. A flash you cannot find:
  `--frame` at its start ([artifacts.md](artifacts.md)).

With a reference clip, compare the two timing reports under the comparison sheet: `frame_step`, the holds
after the hit, when each flash comes, how long each is on screen and when each is largest. Fix the biggest
difference first ([reference-matching.md](reference-matching.md)).

"Reads at half speed" is a check for the user's eyes: the previewer plays at slow speeds, and
`scripts/movie.sh <spec>` writes a clip.

## 2D polish

- **Smear frames:** for 1 to 3 frames at the hit, a stretched shape along the motion reads as speed. There is no
  smear layer: make one from a wide `arc` mesh_shell or a sprite with the `streak` shape, `life` 0.03 to 0.05 s.
- **Stepped animation:** a style with `frame_step` 12 (animating on twos), or `hold` eases on key curves.
- **Hard-edged shapes:** low `softness` on masks, shapes and erodes, `posterize` bands, a style with high
  `edge_hardness`.
- **Pixel art:** the `pixel_art` style puts every layer on one grid of 4-game-pixel blocks with a fixed
  palette. Author for it (thick shapes, no stretch, hard edges), starting from its own examples; small particles
  and thin lines vanish between blocks. The blocks are game pixels, whatever the effect's size, so a small
  render shows them small: judge the grid at the game's size ([styles.md](styles.md)). To match a game's own
  pixel art, read a screenshot with `scripts/read-picture.sh` and size `pixelate` to its art pixel.
- **Weather and ambience over the screen:** a `screen` layer draws in screen UVs over everything (rain sheets,
  speed lines, an edge pulse); a burst with `emit_shape` `volume` fills the viewport and wraps.
- **Glow in the game** needs HDR 2D in the project (the sheet always has it): see SKILL.md, section 1.

## 3D polish

- **Both cameras:** check the high row as carefully as the front rows. A flat shape that reads from above can
  vanish from the front.
- **Ground contact:** for an effect on the ground, set `preview.ground` near 0 so you see the contact. A scorch,
  a crack or a rune circle is a `decal` (it follows slopes and steps) or a flat sprite (`"billboard": false,
  "plane": "xz"`). Particles meet one flat ground when you give the burst `ground` and `on_ground` (`die`,
  `stick`, `bounce`); without it they pass through, so end them first (short `lifetime`, `drag`).
- **Sparks off a blade:** a ring burst with `emit_angle` and `emit_sweep` sheds sparks along the arc as the blade
  passes ([format.md](format.md), "Sparks that leave a blade"). On an animated model, emit from the blade's
  anchor instead, so the sparks stay where the blade was ([models.md](models.md), section 11).
- **Soft edges:** multiply a `depth_fade` node into the alpha of big smoke, fog, light shafts and shield domes,
  so no hard line shows where they cut the ground or a wall
  ([beams-lights-screens-decals.md](beams-lights-screens-decals.md)).
- **Distortion:** a `distortion` ring at the hit adds weight. It bends the scene behind the effect, and a tile
  is too small to show it: render the frame where it is strongest at full size (`--frame <t> --size 960x540`),
  again with `"enabled": false` on the distortion (in a copy of the spec), and compare the grid lines between
  the two. A camera-facing distortion near the ground is cut off where its quad goes under the floor:
  `"depth_test": false` in its material fixes it.
- **Light from the effect:** a `light` layer lights the floor and walls around it: a few frames of high
  `energy` for a strike or a muzzle flash, a low flickering one for a torch. Check the pool on the sheet's
  ground; a light that floods the whole floor hides the effect's own shape.
- **Camera shake:** a `shake` event at the hit, amplitude 0.1 to 0.4 m.

## Effects on a model

- The ribbon rides the blade from base to tip, the glint sits on the tip, and the trail is born before the
  swing is fast. With `--anchors`, the base and tip lines run along the blade.
- The fast frames carry the trail; it fades out (opacity) rather than vanishing in one frame.
- The model is posed, not in its rest pose (a rest pose means no clip with the motion's name: the render warns).
- [models.md](models.md), "Checking your work".

## Bright backgrounds

- If the game shows the effect over a sky, snow or a lit wall, render once with `preview.background` set to that
  color. A glow that turns into a flat white shape there needs `backing` (0.8 to 1) and `keep_hue` on its colored
  layers, and a thin white core ([format.md](format.md), section 10, "Over a bright background").

## Loops

For a sustain window, read "the loop point" below as the wrap from the window's end back to its start, and check
the outro too: release in the sheet is at the end of the last pass `preview.loops` asks for.

- **The frames each side of the loop point** should look like neighboring moments: `scripts/render.sh <spec>
  --frame <duration - 0.017>` and `--frame <duration + 0.017>` (a looping effect takes a time past its duration:
  that frame is in its second loop). Do not compare the first frame of the first loop with its last: a stream,
  scrolling noise, a flipbook by `fps` and a flicker keep counting across loops, so the first loop's start never
  showed the particles or the pattern its end leads into.
- **Curves keyed on a whole-loop layer's life** start and end on the same value; the validator's `Loops:`
  warning names any that does not, with both values. A value that must snap back while hidden ends on a `hold`
  key and a last key at its first value ([beams-lights-screens-decals.md](beams-lights-screens-decals.md),
  "Looping effects with these").
- A stream (`rate`) has `prewarm`, so the first loop is not sparse.
