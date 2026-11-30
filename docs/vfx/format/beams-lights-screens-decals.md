# Beams, lights, screen layers, decals, flipbooks, soft edges, strips

Four layer types (`beam`, `light`, `screen`, `decal`), two shader nodes (`flipbook`, `depth_fade`) and one
mesh (`strip`): [catalog.md](catalog.md) lists every field and default; this page says what each is
for, how it behaves, and the idioms that look good. Every fragment here validates when placed in a spec of the
space its fence names. Worked effects that use all of them: `addons/maneki_vfx/examples/energy/` (lightning,
chain lightning, laser, shield, portal, speed lines) and `addons/maneki_vfx/examples/environment/` (torch,
campfire, rain, fog, god rays, waterfall).

| You want | Use |
|---|---|
| Lightning, a laser, a tether, a rope of energy between two points | `beam` |
| The effect to light the floor and walls around it (a torch, a muzzle flash, a strike) | `light` |
| Rain over the whole screen, anime speed lines, a pulse at the screen's edges, a tint | `screen` |
| A scorch, a glowing rune circle, a crater's glow on the ground under the effect | `decal` |
| Drawn or simulated frames (fire, smoke, an explosion) played back | the `flipbook` node |
| Smoke, fog or a light shaft with no hard line where it cuts the ground | the `depth_fade` node |
| A waterfall, a river, a road of light along a path | the `strip` mesh on a `mesh_shell` |

## beam

A ribbon from `from` to `to` (point names, below; positions in the layer's space, meters or pixels; or anchor
names of an animated model, [models.md](models.md) section 11). In 3D it turns to face the camera. u runs 0 at `from` to 1 at `to`;
v runs across, 0 to 1. So:

- a `mask` on axis `v` with feathers 0.5 and 0.5 is a soft core line; a narrower `start`/`end` makes it thinner;
- a `mask` on axis `u` whose `end` runs from 0 to 1 over the layer's life sends the beam out from `from` (a
  strike reaching the ground, a laser firing), and a rising `start` retracts it;
- noise or scroll with a speed on x flows along the beam (noise `speed` is in the pattern's cells a second: at
  scale 8 along the beam, speed 8 runs its whole length once a second).

`shape`:

- `straight`, with `segments` points.
- `sag`: droops in the middle by `sag` (world down, so it stays down when the effect turns). A tether, a vine,
  a whip (curve `sag`).
- `jagged`: lightning by midpoint displacement. `jitter` is the largest sideways step as a part of the length,
  `detail` the number of halvings (2^detail segments), `roughness` how much each halving keeps of the step
  before. `strike_rate` is new shapes a second: the shape comes from hashing `floor(time x strike_rate)`, so it
  holds for 1/strike_rate s and scrubs exactly. `branches` forks leave from points of the beam, take their u
  from there (a u mask sweeping the strike reaches them as it passes) and taper to a point.

```json 3d
{ "id": "bolt", "type": "beam", "role": "core", "shape": "jagged", "start": 0.1, "life": 0.4,
  "from": [0, 4, 0], "to": [0, -1, 0], "width": { "curve": [[0, 0.12], [1, 0.03]] },
  "jitter": 0.12, "detail": 6, "strike_rate": 20, "branches": 3, "branch_length": 0.3, "seed": 4,
  "opacity": { "curve": [[0, 1], [0.7, 1], [1, 0]] },
  "material": {
    "nodes": [
      { "id": "reach", "op": "mask", "axis": "u", "start": -1, "end": { "curve": [[0, 0], [0.08, 1.05]] }, "feather_end": 0.05 },
      { "id": "core", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.5, "feather_end": 0.5 },
      { "id": "a", "op": "math", "fn": "multiply", "a": "reach", "b": "core" }
    ],
    "color": "$core", "alpha": "a", "emission": 4 } }
```

What reads well: two or three beams on the same ends (named points, below), a wide dim glow beam (`width` 3-5
times the core, emission about 1.5) under a thin white core, each with its own `seed` and `strike_rate`. A beam that points
toward the camera shrinks to a bright blob as wide as the beam: keep glow widths moderate and run beams across
the view. Several hops (chain lightning) are several beams with staggered `start`.

### Points: one beam from many layers

A beam that reads well is several layers: two or three `beam`s on the same ends, a flare at each end, a light,
sparks where it lands, a sheath or a coil along it, dust along it. Write the ends once, in the effect's
`points`, and name them everywhere:

- a beam's `from` and `to` take a point name;
- `follow` takes a point name: the layer's origin sits on that point, and `position` offsets it from there (a
  flare, a light, a spark burst or a decal on the far end);
- `span` puts a layer on the segment between two points: `at` is where along it (0 at `from`, 1 at `to`; a
  curve moves it over the layer's life), `align` (on by default) turns the layer's +x along the segment with
  its +y kept up, and `stretch` scales its x by the segment's length, so a layer built one unit long along +x
  (from x 0 to 1) runs the whole beam. On a burst, `stretch` stretches the emitter (`emit_size` x times the
  length) and leaves the particles' size and speed alone.

```json 3d
{
  "points": { "from": [-1.7, 0.45, 0.25], "to": [1.6, -0.35, -0.3] },
  "layers": [
    { "id": "sheath", "type": "beam", "role": "glow", "from": "from", "to": "to", "width": 0.5,
      "material": { "color": "$secondary", "emission": 1.8 } },
    { "id": "core", "type": "beam", "role": "core", "from": "from", "to": "to", "width": 0.08,
      "material": { "color": "$core", "emission": 4 } },
    { "id": "coil", "type": "mesh_shell", "role": "glow", "span": { "from": "from", "to": "to", "stretch": true },
      "rotation": [0, 0, -90], "mesh": { "shape": "cylinder", "radius_bottom": 0.11, "radius_top": 0.11, "height": 1 },
      "material": { "color": "$primary", "emission": 2 } },
    { "id": "head", "type": "sprite", "role": "glow", "life": 0.12, "size": 0.5,
      "span": { "from": "from", "to": "to", "at": { "curve": [[0, 0], [1, 1]], "ease": "out" } },
      "material": { "color": "$accent", "emission": 4 } },
    { "id": "impact", "type": "sprite", "role": "glow", "follow": "to", "size": 0.9,
      "material": { "color": "$core", "emission": 4 } },
    { "id": "dust", "type": "burst", "role": "ambient", "rate": 90, "emit_shape": "box", "emit_size": [0.5, 0.06, 0.06],
      "span": { "from": "from", "to": "to", "at": 0.5, "stretch": true } }
  ]
}
```

A cylinder stands along +y from 0 to its `height`; `rotation` [0, 0, -90] lays it along +x, so with `height` 1
and `stretch` it runs from one point to the other. `examples/energy/charged_beam_3d.vfx.json` is the whole
effect, and `laser_3d`, `lightning_strike_3d` and `chain_lightning_3d` (four points, three hops) are built the
same way. A point is a constant `[x, y, z]` (or `[x, y]`) in the effect's space; a point and an anchor cannot
share a name. The validator warns about a point no layer uses, and the `Points:` lint names beams stacked on the
same ends written as numbers in each.

**A game moves the points.** `fx.set_point("to", world_position)` (a `Vector3` in 3D, a `Vector2` in 2D) moves
the point and everything on it: every beam's end, the impact, the far end of each span. Call it every frame to
track a moving target, or once with a raycast's hit to stop the beam at a wall; `null` hands the point back to
the spec. `fx.bind_point("from", hand)` makes a point follow a node every frame (an offset in the node's own
space is an optional third argument), so "from the hand to the target" is two lines:

```gdscript
var fx := Vfx.spawn("res://vfx/charged_beam.vfx.json", get_tree().current_scene)
fx.bind_point("from", hand)
fx.bind_point("to", enemy)
```

The effect is then a pure function of its time and those positions. To move one beam's end alone, the
three-argument call still works: `fx.set_point("bolt", "to", position)` moves the end of the beam with id
`"bolt"`, and wins over the point that end names.

## light

An `OmniLight3D` in 3D, a `PointLight2D` in 2D, at the layer's `position`. It lights the game's own lit
surfaces; the effect's other layers are unshaded and glow by emission, so a light changes nothing on them.
`energy` (a curve over life, times `opacity` and the style's `emission_scale`), `color` (a color curve; a
color above 1 adds to the energy), `range` (meters or pixels), `flicker` 0..1 at `flicker_rate` changes a
second (smooth noise of time: it scrubs, and two lights with different `seed`s flicker apart), 3D
`attenuation` (1 natural, higher hugs the source), `shadows` (off by default; costly).

The render command's ground takes the light (only an effect's point lights), so the sheet shows the pool. Its
coverage measure leaves lights out, so a big pool does not count as the effect running off the frame.

```json 3d
{ "id": "glow", "type": "light", "role": "light", "position": [0, 0.3, 0], "color": "$primary",
  "energy": { "curve": [[0, 0], [0.05, 3.5], [0.3, 1.5], [1, 0]] }, "range": 4, "flicker": 0.3 }
```

(The render's ground is 1 m below the origin by default, so that light hangs 1.3 m above the floor.)

- **Torch:** energy 2 to 4, range 3 to 5, flicker 0.25 to 0.4.
- **Strike, explosion, muzzle flash:** energy 2 to 3.5 at the peak, then falling. One or two frames higher
  (up to about 8) read as a flash; 6 to 12 held for longer floods the floor.
- **Height:** hold the light 1 m or more above the floor. Within about 0.7 m of it, the spot under the light
  blows out into a white dome.
- **Going dark:** end the energy curve at 0. A light at even 0.03 still leaves a visible pool on a dark floor.
- A light that floods the whole floor hides decals and the effect's own shape: lower the range or raise
  `attenuation`.
- **2D:** a light lights what the game draws (sprites, tiles), on every z index, and on the sheet it lights
  the render's backdrop: keep its `range` inside the frame, or it floods the whole sheet.
- A light cannot follow a particle; one light per moving point, with a `position` curve or `follow`, is the
  way (`nature/fireflies_3d` moves three on keyed paths).

## screen

A material drawn over the whole viewport in screen UVs (u left to right, v top to bottom), over the scene and
the effect, under screen flashes. Its material is always a 2D one, in a 3D effect too (no `depth_fade`).

- `origin: "effect"` moves the UVs so (0.5, 0.5) sits on the effect's origin on screen: speed lines and pulses
  centered on a hit.
- `square: true` stretches u by the screen's aspect around the origin, so `polar` gives true angles and a
  radial mask is a circle.

Rain is two or three screen layers of streaky noise (a large x scale, a small y scale) at different scales,
speeds and brightness, tilted with `uv_transform`. Speed lines:

```json 2d
{ "id": "lines", "type": "screen", "role": "core", "origin": "effect", "square": true, "start": 0.02, "life": 0.4,
  "opacity": { "curve": [[0, 1], [0.6, 1], [1, 0]] },
  "material": {
    "nodes": [
      { "id": "p", "op": "polar" },
      { "id": "rays", "op": "noise", "uv": "p", "scale": [64, 1], "speed": [0, -1], "octaves": 1 },
      { "id": "thin", "op": "remap", "in": "rays", "from": [0.55, 0.8] },
      { "id": "clear", "op": "mask", "axis": "radial", "start": 0.35, "end": 4, "feather_start": 0.5 },
      { "id": "a", "op": "math", "fn": "multiply", "a": "thin", "b": "clear" }
    ],
    "color": "$core", "alpha": "a", "emission": 1.2 } }
```

On a polar angle, use a noise or voronoi scale on x that is a power of two (16, 32, 64): some other whole
numbers leave a seam along one ray. The render counts a frame with a screen layer on as full coverage, like a
flash.

## decal (3D)

A material projected straight down (along the layer's -y) onto whatever opaque surface is under it: the
ground, a slope, a character. u runs along x and v along z, as on a sprite laid flat, so `shape`, `polar`,
`noise` and `voronoi` work as they do there. `size` is the box it projects in (x and z the footprint, y how far
above and below its origin it reaches); `fade` softens it toward the box's top and bottom; `normal_fade` fades
it on surfaces turned away from straight up (0 paints walls too). It reads this frame's depth, so it lands only
on opaque surfaces, never on the effect's other see-through layers. It is unshaded like every other layer: the
scene's lights do not fall on it.

```json 3d
{ "id": "scorch", "type": "decal", "role": "ground", "position": [0, -1, 0], "size": [1.6, 1, 1.6], "start": 0.1, "life": 0.9,
  "material": {
    "nodes": [
      { "id": "burn", "op": "shape", "shape": "circle", "radius": 0.7, "softness": 0.35 },
      { "id": "grain", "op": "noise", "scale": [6, 6] },
      { "id": "body", "op": "math", "fn": "multiply", "a": "burn", "b": "grain" },
      { "id": "cut", "op": "erode", "in": "body", "amount": { "curve": [[0, 0], [0.7, 0.1], [1, 1]], "ease": "in" }, "softness": 0.3 }
    ],
    "color": "#120806", "alpha": "cut", "blend": "mix" } }
```

`blend: "mix"` with a dark color darkens the ground (scorch, char, a wet patch); `add` with emission glows
(runes, a magic circle, a molten spot). Put it at the ground's height.

Why not Godot's `Decal` node: it cannot run a custom shader. Driving its modulate and emission by curves would
lose the material (no erode, scroll, flipbook or ramp over life); drawing the material into a texture each
frame would cost a viewport per decal and pass through Godot's decal atlas. Drawing the material each frame
straight onto the surface, from the depth buffer, keeps the whole format and is what Unity's URP decal
projector and Unreal's deferred decals do with a material.

## flipbook (node)

Plays an atlas of frames in a grid, read left to right, then top to bottom. `tiles` [columns, rows]
(default 8 x 8), `frames` (0 = all of them), `fps` (frames a second, looping) or, with `fps` 0, spread over
the layer's life `loops` times (once holds the last frame), `start` (a frame offset: copies with different
starts do not play in step), `blend` (cross-fade between frames), `channel` as on `texture`. Give the atlas's
asset `"tiles": "none"` so frames do not bleed at the quad's edge.

The addon ships two, made by `addons/maneki_vfx/tools/make_flipbooks.gd` (procedural): in
`addons/maneki_vfx/textures/flipbooks/`, `fire_loop_8x8.png` (a flame licking upward, 64 frames that loop with
no seam: play it by `fps`, 16-30) and `smoke_puff_8x8.png` (a puff from birth to gone: spread it over a
layer's life). Gray is density and alpha the same; color them through `gradient_map`. The puff fills only
about 35 to 60% of each tile, so make its sprite about twice the size you want the smoke.

```json 3d
{
  "format": "maneki-vfx/0", "name": "flame", "space": "3d", "duration": 4, "loop": true,
  "assets": { "fire": { "path": "res://addons/maneki_vfx/textures/flipbooks/fire_loop_8x8.png", "tiles": "none" } },
  "layers": [
    { "id": "flame", "type": "sprite", "role": "core", "size": 0.8, "position": [0, -0.6, 0],
      "material": {
        "nodes": [
          { "id": "f", "op": "flipbook", "texture": "fire", "fps": 24, "start": 17 },
          { "id": "ramp", "op": "gradient_map", "in": "f", "gradient": [[0, "$dark"], [0.4, "$secondary"], [0.75, "$primary"], [1, "$core"]] }
        ],
        "color": "ramp", "alpha": "f", "emission": 2.5 } }
  ]
}
```

(A `res://` path finds the addon's flipbook from any folder, so a spec copied into your own `vfx/` keeps working.
A path without `res://` is relative to the spec's own folder.)

## depth_fade (node, 3D)

1 in the open, falling to 0 where the surface comes within `distance` meters of the opaque scene behind it,
and, with `near`, within `near` meters of the camera. Multiply it into alpha: a big smoke sprite, a fog card, a
light shaft or a shield dome then meets the ground with no hard line. It reads this frame's depth and keeps
nothing.

```json 3d
[
  { "id": "fog", "op": "noise", "scale": [3, 2], "speed": [0.2, 0], "octaves": 3 },
  { "id": "soft", "op": "depth_fade", "distance": 1.2 },
  { "id": "a", "op": "math", "fn": "multiply", "a": "fog", "b": "soft" }
]
```

`1 - depth_fade` (a `remap` from [0, 1] to [1, 0]) is bright where the surface meets the ground: the glowing
seam where a shield dome cuts the floor.

## strip (mesh)

A ribbon laid along a `path` (an `arc`, or `points` whose t is the u of each point; the path's ease is not
used). u runs along it, v across. The width lies across the path and square to `normal` ([0, 1, 0] by
default), so a level path lies flat (a river) and a path that runs over a ledge and falls keeps its width level
(a waterfall). `width_along` tapers it; `tile` makes u count meters (pixels) instead of 0..1, so a long strip
repeats its noise at one scale.

```json 3d
{ "id": "fall", "type": "mesh_shell", "role": "core",
  "mesh": { "shape": "strip", "width": 1.2, "segments": 40,
    "path": { "type": "points", "points": [[0, [0, 2, -0.6]], [0.2, [0, 2, 0]], [0.35, [0, 1.6, 0.15]], [1, [0, -1, 0.3]]] } },
  "material": {
    "nodes": [
      { "id": "flow", "op": "noise", "scale": [2, 6], "speed": [-6, 0], "octaves": 2 },
      { "id": "streaks", "op": "remap", "in": "flow", "from": [0.35, 0.8] }
    ],
    "color": "$primary", "alpha": "streaks", "emission": 1.2 } }
```

## Looping effects with these

Scrolling, flipbooks by `fps`, light flicker, jagged strikes and `rate` streams run on a clock that keeps
counting across the loop (it does not restart at the wrap), so they never jump. What wraps is anything keyed on
the layer's life: curves, and flipbooks with `fps` 0. Give such curves the same first and last value. For a
layer that runs the whole loop (or longer), the validator prints a `Loops:` warning naming each curve whose
ends differ and both values; a rotation that ends a whole number of turns from where it started counts as
seamless.

A value that has to jump at the wrap while the thing is hidden (a band that climbs a dome and starts again
under the floor) ends its curve on a `hold` key followed by a last key back to its first value. The hold says
where the snap is, and the first and last values stay equal (`examples/energy/shield_3d.vfx.json` does this):

```json 3d
{ "id": "band", "op": "mask", "axis": "v",
  "start": { "curve": [[0, 0.2], [0.999, 1.0, "hold"], [1, 0.2]] },
  "end": { "curve": [[0, 0.45], [0.999, 1.25, "hold"], [1, 0.45]] },
  "feather_start": 0.1, "feather_end": 0.1 }
```

Check a seam with the frames each side of the loop point: `scripts/render.sh <spec> --frame <duration - 0.017>`
and `--frame <duration + 0.017>` (a looping effect takes a time past its duration: that frame is in its second
loop). They should look like neighboring moments. Comparing the first frame of the first loop with its last
frame does not work: the clocks above kept counting, so a stream's particles and a scroll's pattern at the
start of the first loop are not the ones its end leads into.

## Gaps

- `cylinder` is an open tube: a solid log or post needs caps (a small sphere at each end works).
- No billboard that turns around y only: camera-facing sprites tilt back from a high camera.
- A burst cannot be pinned to the screen like a screen layer (rain splashes along the screen's bottom).
- A light cannot follow particles, and nothing (a sprite, a light, a burst) can follow a trail's head or a path
  other than through sampled `position` keys.
- `depth_fade` is a material node, so a burst cannot use it: big smoke particles still cut the ground in a
  line.
- A `screen` layer draws a material over the screen; it cannot desaturate or color-grade what is under it.
- No solid mesh shell: every material layer is drawn as a see-through surface that writes no depth, so a
  `mesh_shell` cannot stand in for a solid object that hides what is behind it.
