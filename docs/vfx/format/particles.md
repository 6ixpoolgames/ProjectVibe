# Particles: weather, debris, auras and splashes

Read this before writing rain, snow, dust, leaves, petals, bubbles, coins, a ground splash, an aura that circles
a character, a charge-up that gathers, or anything that lands, bounces, swirls or fills the view.
[format.md](format.md) section 7 covers the basic burst (speed, drag, gravity, emitters, rates);
[catalog.md](catalog.md) lists every field with its default.

## How a burst moves

A burst is never simulated. Each particle's place at any moment is a formula of its index and its age: launch
speed under drag and gravity, then landing, bouncing, swaying, circling and pulling, all in closed form. That is
why `seek(t)` shows any frame, why two runs are identical, and why another engine could reproduce the motion. The
only thing a particle reads from outside is this frame's camera (the camera volume wraps around it).

What that rules out: collisions with anything but one flat ground, and forces that depend on other particles.
Particles move with their layer, unless they are told to stay where they were born: `leave_behind` with a
`position` curve (below), or a burst born on an anchor (section "Born on an anchor", below), where each particle
reads the anchor's place at its own birth.

## A wake: `leave_behind`

A burst whose `position` is a curve moves its emitter along it. By default the particles already born move with
it, as if carried. With `"leave_behind": true` each one stays where the emitter was when it was born, so a stream
on a moving emitter leaves a wake: sparks hanging behind a missile, dust behind a dash, embers along a swing.
The place is read from the position curve at the particle's birth (baked once into a small texture), so it is
still a formula of time and any frame is exact. It works in a one-shot effect, not with `follow`, `span`,
`parent` or an anchor emitter; the layer's `rotation` and `scale` still turn the whole wake.

```json 3d
{ "id": "wake", "type": "burst", "role": "sparks", "life": 0.6, "rate": 160, "leave_behind": true,
  "position": { "curve": [[0, [-2, 0.6, 0]], [0.5, [0, 1.1, 0.4]], [1, [2, 0.6, 0]]], "ease": "in_out" },
  "speed": [0.1, 0.4], "drag": 2, "lifetime": [0.4, 0.6], "size": [0.03, 0.06], "emission": 3 }
```

`tests/fixtures/particles/leave_behind_3d.vfx.json` puts it beside the same stream without it.

## Turning, shape and color

| Field | Does |
|---|---|
| `orient` | `camera` (default): faces the camera; `spin` rolls it. `velocity`: its length lies along its motion (rain streaks). `flat` (3D): lies on the ground (or the layer's XZ plane without a ground), `spin` turns it there (ripples, puddles, footprints). `tumble`: turns in 3D around its own random axis at `spin` degrees a second (leaves, coins, debris); in 2D a card flipping over. |
| `aspect` | A range: each particle's length over its width. Its quad is `size` across and `size x aspect` along x (along its motion with `velocity`). 3 to 6 for streaks, 1.5 for a leaf. |
| `stretch` | With `camera` or `velocity`: also lengthens it by the distance it covers in that many seconds. |
| `mesh` | Draws each particle as a mesh, scaled by `size`: a built-in shape (`"disc"`, `{"shape": "disc", "radius": 1}`, `"sphere"`, a thin ring `{"shape": "ring", "inner": 0.85, "outer": 1}`) or a mesh asset. Give meshes a unit size and set the real size with `size`; in 2D that matters, since a 2D disc defaults to 100 px. `size` scales the mesh's own units, so a radius-1 disc at `size` 0.1 is 0.2 across, twice a card of the same `size`. `shape` is ignored, except `texture`, sampled at the mesh's UVs. With `blend` `mix` a mesh writes depth, so solid things (coins, leaves) overlap correctly; cards never write depth and draw in index order. |
| `shade` | 0..1: darkens a mesh or a turned card where it faces away from the camera, so it reads as solid and glints as it turns. 0.5 to 0.7 for coins and leaves. Things lying on the ground seen from a low camera darken too (about half at 18 degrees with 0.7). |
| `color_random` | Each particle picks one color from this ramp and keeps it, multiplied by `color`. Set `color` to `"#ffffff"` to show the pick alone. |
| `tiles`, `frames`, `fps`, `random_frame` | With `shape` `texture`: a flipbook. `tiles` is `[columns, rows]`, frames read left to right, top to bottom. `fps` 0 plays the frames once across each particle's life; above 0 it loops at that rate. `random_frame` starts each particle on its own frame. |
| `ribbon` | Draws each particle as a ribbon along the last that-many seconds of its own path, as wide as the particle, fading to its tail. Comet tails, swirling aura lines. Not with `mesh`; `stretch` is then ignored. `ribbon_segments` sets its joints (8 is smooth for gentle curves; 16 for tight orbits). |

On the ground a tumbling particle stands on its lowest point, not its center (a coin bounces on its rim), and
eases flat as it settles: over its bounces, or in 0.12 s when it sticks. Anything lying on the ground is lifted
off it by 3% of its size, so it does not flicker against the floor; a camera-facing particle resting on it
stands on it.

The `shape` `ring` is a soft band about a quarter of the particle wide: a thin rim at bubble or ripple sizes is
a ring `mesh` instead. Two bursts with the same `seed`, `count` (or `rate`) and motion draw the same particles,
so a second burst can ride the first: a highlight on each bubble, a glow behind each coin.

## Motion beyond flight

- `sway` (distance) and `sway_rate` (swings a second, a range): side-to-side drift. In 3D each particle swings
  along its own horizontal direction, in 2D along x. With `orient` `tumble` the particle also rocks, tilting the
  way it swings: the falling-leaf motion. Snow: sway 0.1 to 0.3 m at 0.3 to 0.6 Hz.
- `orbit` (degrees a second, a range) around `orbit_axis` (3D, default up) through the emitter's center. In 2D
  around the screen's normal, positive clockwise. A ring emitter plus orbit plus a little upward speed is a
  rising vortex.
- `attract` (0..1) pulls each particle to `attract_to` (relative to the emitter's center) over its life: 1
  arrives exactly as it dies, 0.5 gets halfway. `attract_power` shapes the pull: 2 (default) is slow then fast,
  a suck-in. A sphere emitter with `speed` 0, `attract` 1 and a little orbit is a gathering charge.
- `turbulence`: a wander, in the layer's units.

## The ground

`ground` is a height in the effect's space (3D: meters, +y up; 2D: pixels down the screen, the ground below the
effect). A particle that reaches it does what `on_ground` says; nothing sinks through it.

- `die`: gone where it lands. Rain, sparks that should not slide.
- `stick`: stays where it landed until its lifetime ends. Leaves, petals, debris; end it with `alpha_over_life`.
- `bounce`: bounces, keeping `bounce` (0..0.95) of its speed into the ground and losing `friction` of its speed
  along it at each bounce, then rests. Coins, pebbles, shell casings. Needs `drag` 0: the validator refuses
  bounce with drag, because only then are the bounces a closed formula.

Set `preview.ground` to the same height so the sheet shows the contact. Where a particle lands is worked out from
its launch, drag and gravity; sway, orbit and turbulence move it along the ground but never into it, and
`attract` with a ground draws a warning.

## Child bursts: splashes, ripples, fireworks

A burst with `parent` (the id of an earlier burst) is born from that burst's particles: `count` children per
parent particle, starting where and when it lands (`spawn_on` `land`, the default) or dies (`death`). Children
take their parent's `start`, `life`, place and timing, so leave those out; their own `position` offsets them
(lift a ripple, shift a splash). `inherit_velocity` (0..1) adds that share of the parent particle's velocity at
that moment to their launch. Everything else is a normal burst: shape, color, gravity, their own `ground`.

Rain landing in a puddle, as three layers (the drops, droplets thrown up, a ring spreading on the ground):

```json
[
  { "id": "drops", "type": "burst", "role": "ambient", "rate": 600, "seed": 3, "emit_shape": "box", "emit_size": [3, 0, 3],
    "position": [0, 4, 0], "speed": [9, 11], "direction": [0, -1, 0], "spread": 0.01, "lifetime": [0.5, 0.5],
    "ground": 0, "on_ground": "die", "orient": "velocity", "stretch": 0.02, "shape": "spark",
    "size": [0.012, 0.018], "size_over_life": [[0, 1], [1, 1]], "alpha_over_life": [[0, 0], [0.1, 1], [1, 1]],
    "color": "#b8d4ff", "emission": 1.3 },
  { "id": "splash", "type": "burst", "role": "sparks", "parent": "drops", "count": 3, "seed": 4,
    "speed": [0.8, 1.6], "direction": [0, 1, 0], "spread": 0.3, "gravity": -9.8, "ground": 0,
    "lifetime": [0.2, 0.3], "size": [0.01, 0.02], "color": "#e6f0ff", "emission": 1.5 },
  { "id": "ripple", "type": "burst", "role": "ground", "parent": "drops", "count": 1, "seed": 5, "speed": 0,
    "lifetime": [0.45, 0.6], "orient": "flat", "shape": "ring", "size": [0.25, 0.4],
    "size_over_life": [[0, 0.1], [1, 1]], "alpha_over_life": [[0, 0.8], [1, 0]],
    "color": "#b8d4ff", "emission": 1 }
]
```

`inherit_velocity` takes what the parent particle has at that moment: on a landing, a parent that dies hands on
the velocity it hit the ground with, a bouncing one its rebound, one that sticks nothing; on a death, its
velocity then. Children take neither their parent's size nor its color pick. For a pop on death, keep the
parent fully visible until it dies (`alpha_over_life` ending at 1), or the pop comes where it had already
faded.

`spawn_on` `land` needs the parent to have a `ground`. A child's parent cannot itself be a child, and the child
of a disabled parent is disabled. A child burst draws parent particles x `count` x, for a parent with a `rate`,
the parent's cycles a child can outlive (at least 2: ceil(child lifetime / parent lifetime) + 1); the validator
stops it at 16000. A one-shot effect with children plays until its parents' longest lifetime plus the children's
has passed, so keep a parent's `lifetime` close to when its particles land, or the sheet ends on empty frames.

## The camera volume: weather that fills the view

`emit_shape` `volume` scatters particles through a box, `emit_size` its half extents. With `follow_camera` (the
default) the box moves with the camera: a particle that leaves it comes back on the far side, fading over
`volume_fade` of the way in from each face, so rain and snow fill the view wherever the camera goes and never
pop. Two cameras (the sheet's front and high rows) each see their own box.

- 3D: `emit_size` needs x and z above 0, and y too without a ground. `volume_ahead` pushes the box that far
  ahead of the camera along where it looks, so fewer particles are spent behind it.
- With a `ground`, the box follows the camera only sideways: particles start at the layer's height (`position`
  y, plus or minus `emit_size` y) and fall to the ground. For even rain, set `emit_size` y to 0 and the
  `position` at the top; a `lifetime` long enough for the fall (height / speed).
- Without a ground every axis wraps: snow or dust drifting in a box that travels with the camera.
- Without a ground the box also follows the camera's height: a camera looking down puts part of it under the
  floor, where those particles are wasted (and hidden).
- 2D: the box is the viewport (an axis of `emit_size` left at 0 takes the viewport's half size).
- `follow_camera` false keeps the box around the emitter, still wrapping: dust in a room, motes in a beam.
- The box keeps the layer's axes: it does not turn with the camera, and a turned layer tilts it (the validator
  warns). `volume_ahead` moves it along the camera's view, so at a diagonal its corner, not a face, is nearest.

Density is `rate x lifetime` particles over the box's volume, and `rate` stops at 2000 a second (a burst at
4000 particles). Rain lives about as long as its fall, so one layer holds about 2000 drops: the density you see
is `rate / (box area x fall speed)`. A taller box costs particles without adding density; heavier rain needs a
second layer (thinner, fainter streaks without splashes) or a smaller box.

On the render stage the front camera sits about `3.4 x preview.extent` from `preview.center`: a volume around the
camera has to reach the subject (a big enough box, or `volume_ahead` about that distance) for the grid's area to
show particles. If the render says the effect "runs off the frame", that means nothing for a volume, which
fills the frame by design.

A stream in a looping effect runs on a clock that keeps counting across loops: it does not restart at the
wrap, so it never jumps there. The particles at the start of the first loop are therefore not the ones the
end of that loop leads into, so do not compare those two frames. Check a seam with the frames each side of the
loop point (`--frame <duration - 0.017>` and `--frame <duration + 0.017>`): they should look like neighboring
moments.

In an effect with a `sustain` window, a stream that runs to the window's end keeps emitting for as long as the
effect is held, a burst born before the window lives out its lifetime across the wraps, and a burst born inside
the window fires on every pass while last pass's particles fly on ([format.md](format.md), section 2,
"Sustain").

## Copies out of step

A game's `spawn()` gives each copy its own particle seed, so two torches side by side do not flicker in step.
`options.seed` picks one (`Vfx.spawn(path, parent, at, {"seed": 7})`); `0` shows the authored particles, which is
what the render and the previewer show.

## Recipes

- **Rain**: the three layers above, with the drops in a `volume` (`emit_size` [11, 0, 11], `position` y 8,
  `volume_ahead` about the camera's distance), `rate` near 2000, and a `lifetime` that covers the fall (8 m at
  10 m/s: 0.8 s or more; shorter and no drop lands, so nothing splashes). Hex colors, so a style does not turn
  rain neon. `examples/environment/rain_3d.vfx.json` is the worked version.
- **Snow**: `volume` with no ground, `direction` down, `speed` 0.5 to 1, `lifetime` 4 to 6, `sway` 0.2,
  `alpha_over_life` fading in and out, `prewarm`.
- **Leaves and petals**: there is no leaf or petal shape (in the shape node, the particle shapes or the kit),
  and an `arc` mesh does not make one, since its notch cuts to the center. A leaf or a petal is an ellipse that
  tumbles: a `mesh` disc of radius 1 with `aspect` 1.4 to 2, `orient` `tumble`, `spin` [30, 120] (faster for
  near, big ones), `sway` with a slow `sway_rate`, `shade` 0.45 to 0.6 so it glints as it turns, `blend` `mix`
  (so they overlap correctly), `color_random` through the leaf or petal colors, and `size_over_life`
  [[0, 1], [1, 1]] (the default shrinks them). Falling leaves add `ground` with `stick` and an
  `alpha_over_life` that fades them out on the ground (`examples/environment/leaves_3d.vfx.json`). Petals on a
  breeze are three `volume` streams at different sizes and speeds for depth
  (`examples/nature/petals_2d.vfx.json`).
- **Coins**: `mesh` `{"shape": "disc", "radius": 1}`, `orient` `tumble`, `spin` [400, 800], `shade` 0.7,
  `gravity` -9.8 to -12, `ground` with `bounce` 0.4, `drag` 0, `blend` `mix`, a gold `color_random`,
  `size_over_life` [[0, 1], [0.9, 1], [1, 0]] (the default shrinks them all their flight), plus a small glint
  burst at the pop. `examples/feedback/coin_burst_3d.vfx.json`.
- **An aura or a heal**: a `ring` emitter at the feet, `orbit` [220, 300], speed up the column, `ribbon` 0.3 to
  0.4 with 16 segments for swirling lines, plus slow motes rising with `sway`. `examples/feedback/heal_aura_3d.vfx.json`.
- **A charge-up**: a `sphere` emitter of radius 1.2 (it fills the ball, not its surface), `speed` 0, `attract` 1,
  `attract_power` 2.5, `orbit` 120, `stretch` 0.04 (sparks streak inward as they speed up). `rate` is one number,
  so build the intensity with several streams that start later and live shorter, all timed to arrive by the
  release, and an `emission` curve over each window; then a flash at the release.
  `examples/feedback/charge_up_3d.vfx.json`.
- **Debris that lands and bounces**: `orient` `tumble`, `ground` with `bounce` and `drag` 0, `role` `debris`
  (`examples/combat/ground_slam_3d.vfx.json`, `examples/nature/footstep_dust_3d.vfx.json`).
- **A splash**: drops that die on the ground, and children born where they land
  (`examples/nature/water_splash_3d.vfx.json`).
- **Snow, a sandstorm, dust, fireflies, bubbles**: `examples/environment/snow_3d.vfx.json`,
  `examples/nature/snow_2d.vfx.json`, `examples/nature/sandstorm_3d.vfx.json`,
  `examples/environment/dust_motes_3d.vfx.json`, `examples/nature/fireflies_3d.vfx.json`,
  `examples/environment/bubbles_2d.vfx.json`.

## Limits

- One flat ground per burst; no walls, no collisions between particles.
- No `depth_fade` on a burst (it is a material node), and no light that follows a particle.
- Landing is worked out from launch, drag and gravity; sway, orbit and turbulence do not change when a particle
  lands, and a pull along the ground is not followed after the first bounce.
- `bounce` needs `drag` 0. `die` and `stick` work with drag (the landing is found in 10 exact steps).
- Particles move with their layer, unless `leave_behind` (on a `position` curve) or an anchor emitter keeps each
  where it was born. A `rotation` or `scale` curve on the layer still turns its whole wake.
- The motion exists as a Godot shader. Every formula is one function in `addons/maneki_vfx/runtime/burst.gd`
  (`MOTION`), written to port line for line to HLSL; `tests/lib/particle_port.gd` follows it in GDScript.

## Born on an anchor

`"emit_shape": "anchor"` with `emit_anchor` gives each particle the place an anchor had at its birth: a point of a
character's motion file, a blade (two points: `emit_along` picks where between them), or a group of points scattered
over a mesh (`tools/bake_motion.gd --surface`). The particle stays there while the anchor moves on, and
`inherit_velocity` adds that share of the anchor's velocity at the birth to its launch. Everything else in this file
applies on top: drag and gravity for sparks that fly on along a swing and fall, `ground` for sparks that die on the
floor, `sway` and `ribbon` for an aura's wisps. Births come from `start`, `life` and `rate` as on any stream, so the
particles trace the anchor's path through the emission window. [models.md](models.md) section 11 has the fields,
the bake and worked examples; the fixtures are `tests/fixtures/follow/blade_sparks_3d.vfx.json` (sparks off a blade)
and `body_aura_3d.vfx.json` (an aura off a body's surface).

```json 3d
{ "id": "trail_dust", "type": "burst", "role": "smoke", "start": 0.05, "life": 0.15, "rate": 200,
  "emit_shape": "anchor", "emit_anchor": "blade_tip", "emit_size": [0.04, 0, 0], "speed": [0, 0.2], "drag": 2,
  "lifetime": [0.4, 0.7], "shape": "smoke", "size": [0.05, 0.1], "blend": "mix", "color": "#6b6b78" }
```

That is dust that only hangs where the blade's tip passed (no `inherit_velocity`); with `"inherit_velocity": 0.3`
and some `gravity` it becomes sparks thrown along the swing.

- `orbit` and `attract` turn around and pull toward the layer's origin (its `position`), not each particle's birth
  point; `position` offsets every birth from the anchor; `emit_size` x scatters births around it (with `radial`,
  outward from there). `follow` is an error on such a burst.
- It cannot have child bursts, nor be one.
- Particles born before the effect's node moved stay where they were born in the effect (baked) or in the world
  (bound live with `bind_skeleton` or `bind_anchor`).
