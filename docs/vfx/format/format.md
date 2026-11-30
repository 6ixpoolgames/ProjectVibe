# The effect format: a guided tour

[catalog.md](catalog.md) lists every field, type, default and limit. This file teaches how the pieces fit and
which combinations look good. Every JSON fragment here passes the validator when placed in a spec.

## 1. The file

One effect is one JSON file, `vfx/<name>.vfx.json`. Top-level fields:

| Field | What it is |
|---|---|
| `format` | `"maneki-vfx/0"`. Optional: a file without it is `maneki-vfx/0`. A newer tag fails and names the release that reads it. |
| `name` | A short name. The sheet's header shows it. |
| `space` | `"2d"` or `"3d"`. Required. Sets units, shaders, defaults and which fields are allowed. |
| `duration` | Seconds, 0.01 to 60. Required. The effect's length, not counting hit-stop holds or particles still in flight (section 2). |
| `loop` | `true` for ambient effects that are always on. |
| `sustain` | `{"start": 1.2, "end": 2.4}`: a loop inside a one-shot effect, for something that lasts as long as the game holds it (section 2, "Sustain"). Not with `loop`. |
| `style` | One of the twelve built-in style names or a path to a style file (see [styles.md](styles.md)). |
| `palette` | The effect's colors by name (section 4). |
| `assets` | `name -> path` for textures, meshes, motion files and preview models used by this spec only (see [user-assets.md](user-assets.md)). Kit textures (`"kit:smoke"`) need no entry. |
| `motion` | `{"asset": <motion file>, "offset": <clip seconds at effect time 0>}`: the animation the effect follows ([models.md](models.md)). |
| `points` | Named places several layers share, such as a beam's two ends: `{"from": [0, 1, 0], "to": [6, 1, 0]}`. A beam's `from`/`to`, a layer's `follow` and a layer's `span` name them, and a game moves them all with one call ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "Points"). |
| `anchors` | Names for the motion file's tracks: `{"blade": ["blade_base", "blade_tip"]}` (two tracks, base first, for a blade), `{"palm": "hand"}`, or a group of a surface's points for an anchor burst. A layer can also name a track directly ([models.md](models.md)). |
| `glow` | The HDR glow the effect expects (section 10). |
| `events` | Timed gameplay beats: `hit_stop`, `shake`, `cue` (section 8). |
| `preview` | How the render command frames the effect (section 9). Changes nothing in a game. |
| `layers` | The drawing, in list order: a later layer draws over an earlier one, in 2D and 3D. In 3D three kinds stay under every other layer wherever they are listed: `distortion`, a `dim` screen_flash and `decal` (in that order among themselves). Required, at least one. |

Unknown fields are errors, with a "did you mean" suggestion. Keys that start with `_`, and `comment`, are
ignored anywhere, so `"comment": "..."` is a safe place for a note in a spec, a layer or a node.

A complete 3D spec, a ground shockwave with sparks:

```json
{
  "format": "maneki-vfx/0",
  "name": "ground_pound",
  "space": "3d",
  "duration": 0.6,
  "palette": { "core": "#ffffff", "primary": "#ffcf6b", "secondary": "#ff6a1f", "dark": "#1a0a04" },
  "preview": { "extent": 2.5, "ground": -0.05 },
  "events": [
    { "type": "hit_stop", "at": 0.05, "duration": 0.06 },
    { "type": "shake", "at": 0.05, "amplitude": 0.25, "duration": 0.3 }
  ],
  "layers": [
    { "id": "shockwave", "type": "mesh_shell", "role": "core", "start": 0.05, "life": 0.4,
      "mesh": { "shape": "ring", "inner": 0.8, "outer": 1.0 },
      "scale": { "curve": [[0, 0.3], [1, 2.2]], "ease": "expo_out" },
      "material": {
        "nodes": [
          { "id": "band", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.8, "feather_end": 0.05 },
          { "id": "grain", "op": "noise", "scale": [16, 2], "speed": [0.5, 0] },
          { "id": "body", "op": "math", "fn": "multiply", "a": "band", "b": "grain" },
          { "id": "cut", "op": "erode", "in": "body", "amount": { "curve": [[0, 0], [1, 1]], "ease": "in" }, "softness": 0.2 }
        ],
        "color": { "curve": [[0, "$core"], [0.4, "$primary"], [1, "$secondary"]] },
        "alpha": "cut",
        "emission": { "curve": [[0, 4], [1, 1]] }
      } },
    { "id": "sparks", "type": "burst", "role": "sparks", "start": 0.05, "count": 40, "seed": 7,
      "speed": [4, 10], "drag": 5, "gravity": -9, "direction": [0, 1, 0], "spread": 0.35,
      "lifetime": [0.2, 0.5], "size": [0.03, 0.06], "stretch": 0.04, "shape": "spark",
      "color": [[0, "$core"], [0.3, "$primary"], [1, "$secondary"]], "emission": 3 }
  ]
}
```

## 2. Time: three clocks

| Clock | Runs | What uses it |
|---|---|---|
| Play time | Wall-clock seconds since the effect began, hit-stop holds included. | The sheet's frame labels, `player.seek(t)`, `player.duration()`. |
| Effect time | Play time with the holds taken out. | `duration`, every layer's `start` and `life`, every event's `at`. |
| Layer life | 0 to 1 across one layer's life. | Every curve key's `t`. Path `points`. |

**Curve times are 0..1 of the layer's life, never seconds.** A layer with `"life": 0.4` that should peak 0.05 s
after it starts has its peak key at `0.05 / 0.4 = 0.125`. The validator rejects a `t` above 1, but keys written
in seconds that happen to stay below 1 pass and finish early. Check every curve against its layer's `life`.

A hit-stop freezes effect time. With `{"type": "hit_stop", "at": 0.1, "duration": 0.06}`, play time 0.10 to
0.16 shows effect time 0.1, and play time 0.30 shows effect time 0.24. The sheet's labels are play time.

Other clocks, each for one job:

- A particle's own life (0..1): `size_over_life`, `alpha_over_life` and the `color` gradient of a burst.
- A trail's length: `width_along` runs from the head (0) to the tail (1).
- Material built-ins: `"time"` is seconds since the layer started (noise and scroll `speed` and flipbook `fps`
  use it); `"life"` is the layer's life 0..1.
- An effect with a `motion`: its anchors read the clip at `motion.offset` plus effect time, so a hit-stop holds
  them too ([models.md](models.md), "Timing").
- In a looping effect, scrolling, flipbooks by `fps`, light flicker, a jagged beam's strikes and `rate` streams
  keep counting across the wrap, so they never jump; curves (and flipbooks spread over life) wrap, so give them
  the same first and last value (a `Loops:` warning names any that does not; a value that must snap back while
  hidden ends on a `hold` key and a last key at its first value:
  [beams-lights-screens-decals.md](beams-lights-screens-decals.md)). Check a seam with the frames each side of the loop point,
  not the loop's first and last frames ([polish-checklist.md](polish-checklist.md), "Loops").

When layers show:

- A non-burst layer shows from `start` to `start + life`, then disappears in one frame. `life` defaults to the
  rest of the effect. `start` at or after `duration` is an error; `start + life` past `duration` is a warning.
- A burst's `life` is its emission window. A one-shot burst (no `rate`) defaults to 0, all particles at once; a
  burst with a `rate` defaults to emitting until the effect's end. Its particles then live out their `lifetime`.
- A one-shot burst's layer curves (`opacity`, `emission`, `position`) run over its particles' longest lifetime.
- A one-shot effect plays past `duration` until its last particle is gone: the game's player emits `finished`
  and frees itself then, and the sheet covers that time too. A looping effect lasts exactly `duration`.

### Sustain: an intro, a loop and an outro

`"sustain": {"start": S, "end": E}` marks a window on the effect's clock. The effect plays from 0 (the intro), and
on reaching `E` goes back to `S` for as long as the game holds it; when the game calls `release()` it finishes
the pass it is in, plays on from `E` (the outro) and frees itself like a one-shot. A held beam, a crater that
burns until released, a fire that is lit and put out, a shield that is up while a button is down, a channeled
spell. Write the effect as one straight timeline, as if it played the window once; the runtime does the rest:

- A curve keyed on a layer's life wraps at `E` back to its value at `S`. A layer that runs through the whole
  window must have the same value at both: keep its curves flat inside the window, or let them rise and fall
  once per loop (a throb). The validator's `Loops:` lint names any curve whose values at `S` and `E` differ, and
  any layer that starts or ends inside the window (it would pop in or be cut at every wrap).
- Scrolling, flipbooks by `fps`, light flicker, a jagged beam's strikes and particle streams keep counting
  across every pass: they never jump.
- A stream (`rate`) whose emission runs to `E` or past keeps emitting for as long as the effect is held, then
  stops where its `life` says, counted from the release.
- A burst born before `S` (an impact's sparks, a rock that falls) is born once; its particles live out their
  lifetime across the wraps.
- A burst born inside the window fires again on every pass, and last pass's particles fly on while the next
  pass fires (a pulse of sparks with each throb). One with `parent` children or an anchor emitter cannot keep
  them: its particles are cut at the wrap (a `Loops:` warning says so).
- Events inside the window (`at` from `S` up to `E`) fire on every pass: a `cue` there is a damage tick, a
  `hit_stop` holds every pass. Events before `S` fire once; events from `E` on fire once, in the outro.
- A layer that starts at `E` or later is outro only.

Keep the window short when a release must answer fast: the outro begins at the end of the pass under way, so
the wait is at most `E - S`. Since everything that runs on time keeps counting, the window only needs to be as
long as the slowest curve that changes inside it; a held beam's can be 0.3 s. A longer window suits a fire
whose flicker curves are keyed over seconds.

`preview.loops` (default 2) is how many passes the sheet and the previewer show, as a game holding the effect
that long would; the sheet then covers the intro, those passes and the outro. Check the seam with frames each
side of a wrap: the first wrap is at play time `S + (the hit-stops before S) + (E - S) + (the hit-stops inside
the window)`. `examples/combat/meteor_crater_3d`, `examples/energy/held_beam_3d` and
`examples/environment/campfire_3d` are built this way.

Styles change how time is read, not the keys: `frame_step` holds each drawing for a step (screen flashes and
events keep the smooth clock), and `exaggeration` above 1 makes curves race through their start and linger at
their end. A style can give one role its own `frame_step` (smoke at 8 drawings a second under the style's 12)
([styles.md](styles.md)).

## 3. Values and curves

A field typed `value` takes a number or a curve:

```json
{ "curve": [[0, 0.2], [0.15, 1.2, "out"], [1, 1]], "ease": "in_out" }
```

Keys are `[t, v]` in time order. `ease` is the default for every segment; a third item on a key sets the ease of
the segment that starts at that key. Before the first key the curve holds the first value; after the last, the
last. `value2` and `value3` fields take `[x, y]` or `[x, y, z]` in place of each number (a single number means the
same on every axis).

| Ease | Shape |
|---|---|
| `linear` | Constant speed. |
| `in` | Starts slow, ends fast. |
| `out` | Starts fast, slows into the key. The usual choice for a hit's expansion. |
| `in_out` | Slow at both ends. |
| `hold` | Stays at the key's value until the next key, then jumps. Stepped animation. |
| `expo_in` | Almost still, then very fast at the end. |
| `expo_out` | Very fast start, long settle. Shockwaves, flares. |
| `back_out` | Overshoots the next key by about 10%, then settles. A pop. |

Not every number can be a curve. Fields typed `number`, `int`, `vec2`, `vec3` or `range` are constants (for
example noise and scroll `speed`, path `from` and `to`, and most burst fields); the validator says "this field
cannot be a curve". [catalog.md](catalog.md) gives each field's type.

`position` and a 3D `rotation` need every axis: `[0, 1, 0]`, not `1`. A lone non-zero number there is an error.
`scale` may be one number.

## 4. Color and the palette

A color is one of:

- `"#rrggbb"` or `"#rrggbbaa"`: sRGB, as an artist picks it. At most 1.0 in each channel.
- `[r, g, b]` or `[r, g, b, a]`: linear, and may exceed 1 for HDR. Above 1 a pixel blooms, but on screen each
  channel stops at 1 on its own: `[3, 2.4, 1.6]` shows as white with a warm bloom, and `[3, 1.2, 0.3]` shows as
  yellow-white `[1, 1, 0.3]`, not orange. To keep a hot color's hue, set `keep_hue` on the layer (section 10).
- `"$name"`: a palette name.

Palette names resolve in layers, each overriding the one before: the built-in palette (`core #ffffff`,
`primary #ffb347`, `secondary #ff5a1f`, `accent #fff1a8`, `dark #2a0d05`), then the project's palette in
`vfx/assets.json` ([user-assets.md](user-assets.md)), then the spec's own `palette`, then any names a style
replaces. A spec's palette may add names; its values must be literal colors:

```json
{ "palette": { "core": "#ffffff", "primary": "#7fd4ff", "secondary": "#2b6bff", "accent": "#d8f4ff", "dark": "#06122e", "rim": [2.0, 3.0, 4.0] } }
```

A style grades or replaces palette names. Hex and array colors written directly in a layer never change. So
write `$names` everywhere a color should follow the style, and use a literal only where it must not (gray dust
should not turn neon under a cyberpunk style). The validator warns when a spec has no palette names at all.

Glow comes from brightness above the glow threshold (1.0 by default): a material's `emission` multiplies its
color, so `"$core"` (1.0) at emission 3 blooms and at emission 1 does not. Keep emission above 1 only where the
effect should be hot. Emission above 1 keeps its color only against a dark background, and only in the channel
that is above 1: a bright sky turns added light white whatever its emission (section 10, "Over a bright
background").

Colors can be animated too. A color curve:

```json
{ "curve": [[0, "$core"], [0.3, "$primary"], [1, "$secondary"]] }
```

A gradient, for `gradient_map` and a burst's `color`, is `[[position, color], ...]` with positions 0..1. Two
stops at the same position make a hard step.

## 5. Layers

Every layer has `type`, an optional `id` (shown in errors; a game can find the layer by it), `start`, `life`,
`position`, `rotation`, `scale`, `opacity`, `enabled`, `role`, `follow` and `span`. `position`, `rotation`, `scale` and
`opacity` can be curves. In 2D, `rotation` is one number (degrees, clockwise on screen); in 3D it is
`[x, y, z]` degrees.

- `role` says what the layer is, so a style can treat it: `core` (the main shape), `glow`, `smoke`, `sparks`,
  `debris`, `flash`, `distortion`, `ground`, `ambient`, `trail`, `light`. Left out, it is inferred from the
  type and blend, and the validator's `roles:` line marks it `(inferred)`. Set it on every layer anyway: the
  inference cannot tell chips from sparks (`debris` is never inferred), nor a hot center from a halo
  ([styles.md](styles.md), "Roles").
- `follow` names a point of the effect's `points` or an anchor (or a track of the motion file): the layer's
  origin rides on it, and `position` offsets it from there. An impact on a beam's far end, an aura on a hand, a
  glint on a blade ([models.md](models.md), "`follow`").
- `span` puts the layer on the segment between two points: `{"from": "from", "to": "to", "at": 0.5}` sits
  halfway, turned along it; `"stretch": true` scales its x by the segment's length. A sheath or coil along a
  beam, dust along it, a head that runs out to the target ([beams-lights-screens-decals.md](beams-lights-screens-decals.md),
  "Points").
- Two or more layers that share a place (a beam's ends, an impact) name it in `points` instead of repeating the
  numbers, so a game can move them together.

Sizes have defaults in both spaces: where the catalog lists a `default_2d`, a 2D effect gets that pixel value
(a sprite is 120 px, a ring 60 to 100 px) and a 3D effect the meter value.

### mesh_shell: the main shape

A procedural mesh carrying a material. Slashes (`arc`), shockwaves (`ring`, `disc`), pillars (`cylinder`,
`cone`), shields (`sphere`). The `ground_pound` spec above has one. Mesh facts the material depends on:

| Mesh | UVs | Placement |
|---|---|---|
| `arc` (`"arc_170"` is an arc of 170 degrees) | u along the arc, v from inner (0) to outer (1) edge | 3D: flat in XZ, centered on -Z, u from left to right. 2D: centered on +X, u runs clockwise. |
| `ring` | as arc, all the way around | as arc |
| `disc` | u around, v from center (0) to rim (1) | flat in XZ in 3D |
| `quad` | plain 0..1 | flat in XZ in 3D |
| `cylinder` (`"cone"` = `radius_top` 0), 3D only | u around, v bottom (0) to top (1) | base at y 0, up to `height` |
| `sphere`, 3D only | u around Y, v bottom (0) to top (1) | centered |
| `strip` | u along its `path`, v across | a ribbon laid along an `arc` or `points` path: waterfalls, rivers ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "strip") |
| an asset (`"mesh": "<name>"`) | the mesh's own | as modeled ([user-assets.md](user-assets.md)) |

`cylinder` is an open tube: a solid post needs a cap at each end (a small sphere works).

Flat 3D shapes lie on the ground. The preview's front camera looks from the +Z side and slightly above, so a flat
arc reads as a thin line there; `"rotation": [90, 0, 0]` stands it up facing that side, arching over its origin.
Then adjust x to lean it and z to tilt it, and check with `scripts/render.sh <spec> --frame <t>`.

In 2D, radii are pixels (defaults: arc and ring `inner` 60, `outer` 100; disc `radius` 100; quad 100 x 100).

### sprite: flares, glows, smears, procedural shapes

A flat quad with a material. In 3D it faces the camera (`billboard` true); `rotation`'s z rolls it. With
`"billboard": false` it stands in XY facing +Z and uses the full rotation, or, with `"plane": "xz"`, lies flat
like the arc, ring and disc meshes (a ground decal, a flat flash under a slash). `size` is meters (default 1) or
pixels (default 120).

```json
{
  "id": "flare", "type": "sprite", "role": "glow", "life": 0.15,
  "size": { "curve": [[0, 0.4], [0.2, 1.6], [1, 0.9]], "ease": "out" },
  "opacity": { "curve": [[0, 1], [0.5, 1], [1, 0]] },
  "material": {
    "nodes": [ { "id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.6 } ],
    "color": "$core",
    "emission": { "curve": [[0, 5], [1, 1]] }
  }
}
```

A flat 3D ground mark (a `decal`, below, also follows slopes and steps):

```json 3d
{
  "id": "scorch", "type": "sprite", "role": "ground", "billboard": false, "plane": "xz", "size": 2.5, "start": 0.05, "life": 0.5,
  "position": [0, -0.95, 0],
  "material": {
    "nodes": [
      { "id": "disc", "op": "shape", "shape": "circle", "radius": 0.8, "softness": 0.4 },
      { "id": "cut", "op": "erode", "in": "disc", "amount": { "curve": [[0, 0], [1, 1]], "ease": "in" }, "softness": 0.3 }
    ],
    "color": "$secondary", "alpha": "cut", "emission": 1.5
  }
}
```

### burst: particles

See section 7.

### trail: a ribbon behind a moving point

A path, a length in seconds and a width (default 0.2 m or 18 px). The path is an `arc`, `points`, or an
`anchor` of an animated model (a weapon on a swinging arm). See section 7.

```json
{
  "id": "tip", "type": "trail", "role": "trail", "life": 0.25, "length": 0.1,
  "width": 0.25, "width_along": [[0, 1], [0.3, 0.8], [1, 0]],
  "path": { "type": "arc", "radius": 1.4, "from": -110, "to": 110, "ease": "out" },
  "material": {
    "nodes": [
      { "id": "edge", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.5, "feather_end": 0.5 },
      { "id": "fade", "op": "mask", "axis": "u", "start": 0, "end": 1, "feather_start": 0.02, "feather_end": 0.9 },
      { "id": "a", "op": "math", "fn": "multiply", "a": "edge", "b": "fade" }
    ],
    "color": "$core", "alpha": "a", "emission": 3
  },
  "opacity": { "curve": [[0, 1], [0.8, 1], [1, 0]] }
}
```

### screen_flash: impact frames

A full-screen beat for one to a few frames. Every mode but `dim` is drawn over everything in the viewport and
reads the screen, so it includes the effect itself.

| `mode` | Does |
|---|---|
| `flash` | Blends the screen toward `color` by `amount` (1 = solid color). |
| `invert` | Inverts the screen. |
| `impact` | Two tones: pixels brighter than `threshold` become `color`, the rest `color_dark`; `lines` adds radial speed lines centered on the effect. |
| `chroma` | Splits red and blue away from the effect's screen position by `offset` (a fraction of the screen) times `amount`. |
| `dim` | Darkens toward `color_dark` behind the effect, so the effect stands out. In 3D it sits behind every layer of the effect. In 2D it darkens what was drawn before it, including layers listed above it, so list it first. |

```json
{ "id": "impact_frame", "type": "screen_flash", "role": "flash", "start": 0.08, "life": 0.05, "mode": "impact", "color": "$core", "color_dark": "$dark", "threshold": 0.3, "lines": 0.7 }
```

Pair it with a `hit_stop` at the same moment. A flash that is on when a hit-stop begins (one that starts
exactly at its `at`, say) stays on screen for the whole hold, because effect time stands still. The validator
warns about it, since it is often a mistake; keep it when a held flash is what you want. Keep a flash's `life`
at 0.03 s or more: at 60 fps a shorter one can fall between two frames in a game (the validator warns under
1/60 s). Styles with `frame_step` leave flashes on the smooth clock.

### distortion: shockwave bends, heat haze

Bends what is behind it. The material's alpha is the strength at each point; `amount` is the bend as a fraction
of the screen. `radial` pushes away from the quad's center (shockwaves), `wobble` pushes along the alpha's own
slope (haze: feed it scrolling noise). It bends the scene behind the effect (on the render stage, the grid), not
the effect's own other layers. `size` defaults to 2 m or 240 px; `"billboard": false` with `"plane": "xz"` lays
it on the ground. A camera-facing distortion near the ground is cut off where its quad goes under the floor:
`"depth_test": false` in its material fixes it. A bend is hard to see in a sheet's tile: to check one, compare a
full-size `--frame` render with and without it ([polish-checklist.md](polish-checklist.md), "3D polish").

```json
{
  "id": "bend", "type": "distortion", "role": "distortion", "start": 0.05, "life": 0.4,
  "size": { "curve": [[0, 0.5], [1, 4]], "ease": "expo_out" },
  "amount": { "curve": [[0, 0.04], [1, 0]] },
  "mode": "radial",
  "material": {
    "nodes": [ { "id": "r", "op": "shape", "shape": "ring", "radius": 0.7, "thickness": 0.2, "softness": 0.15 } ]
  }
}
```

### beam, light, screen, decal

Four layer types for what the six above cannot draw. [beams-lights-screens-decals.md](beams-lights-screens-decals.md) has
each one's behavior, fragments and the idioms that read well; [catalog.md](catalog.md) every field.

| Layer | What it is | Main fields | Role to set |
|---|---|---|---|
| `beam` | A ribbon from `from` to `to`, facing the camera in 3D. u runs from `from` (0) to `to` (1), v across. Lightning, lasers, tethers, chain lightning (several beams). | `from` and `to` (positions, or anchor names: [models.md](models.md), section 11), `shape` (`straight`, `sag`, `jagged`), `width`, `width_along`; jagged: `jitter`, `detail`, `roughness`, `strike_rate`, `branches` | `core` (a wide dim copy under it: `glow`) |
| `light` | A point light (OmniLight3D, PointLight2D) that lights the game's own surfaces around the effect. It changes nothing on the effect's other layers, which glow by emission. | `energy`, `color` (curves), `range`, `flicker`, `flicker_rate`, `seed`; 3D `attenuation`; `shadows` (off) | `light` |
| `screen` | A material over the whole screen, in screen UVs (u left to right, v top to bottom), over the scene and the effect, under screen flashes. Rain sheets, speed lines, an edge pulse, a tint. | `origin` (`effect` centers the UVs on the effect), `square` (keeps circles round) | `ambient` for rain, `flash` for a beat |
| `decal` | 3D only. A material projected straight down onto whatever opaque surface is under it, read from this frame's depth. u along x, v along z, as on a sprite laid flat. | `size` (the box: x and z the footprint, y its reach), `fade`, `normal_fade` | `ground` |

A game moves a beam's ends by moving the points they name: `player.set_point("to", world_position)` moves every
layer on that point ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "Points"). A `screen`
layer's material is always a 2D one, in a 3D effect too, so it cannot use `depth_fade`. The render's ground
(3D) and backdrop (2D) take the effect's lights, so the sheet shows the pool of light.

## 6. Materials and nodes

A material is `nodes` (a list, in order), `color`, `alpha`, `emission`, `blend` (`add`, the default, or `mix`)
and, in 3D, `depth_test`. Rules:

- A node has an `op` and an `id` (lowercase letters, digits and `_`, starting with a letter). It may read only
  nodes above it. `uv`, `life` and `time` are reserved.
- An input (`in`, `a`, `b`, `t`, `by`, `x`, `y`, most numeric params) takes a node id, one part of a node, a
  built-in (`"uv"`, `"life"`, `"time"`) or a value (number or curve).
- Parts: `"uv.x"` and `"uv.y"` are u and v as numbers; `"<id>.x"` and `"<id>.y"` read a UV node; `"<id>.r"`,
  `.g`, `.b` and `.a` read a color node (a `gradient_map`, an `rgba` texture).
- A `uv` param takes `"uv"` (the mesh's own) or a node that outputs UVs: `scroll` without a texture,
  `uv_transform`, `polar`, `distort`, `combine`.
- `color` takes a color, a color curve, or a node id. A number node used as a color shows as gray: feed it
  through `gradient_map` instead.
- `alpha` defaults to the last node that outputs a number (1 when none does). Set it anyway: it says which node
  is the shape. If you point it at a color node, it reads that node's red channel (the validator warns): name a
  number node, or a channel such as `"ramp.a"`.

The vocabulary, nineteen nodes by job:

| Job | Nodes |
|---|---|
| Sources | `noise` (soft cloud), `voronoi` (cells), `texture` (an asset or a kit texture), `flipbook` (frames of an atlas played back), `shape` (circle, ring, crescent, star, diamond, box, streak, rays, glow), `fresnel` (rim) |
| UV ops | `scroll` (moves UVs; with a texture it samples it), `uv_transform` (scale, offset, rotate), `polar` (angle, radius), `distort` (push UVs by a node), `combine` (UVs from two numbers) |
| Shaping | `mask` (a feathered band on u, v or radial), `erode` (dissolve by a rising threshold), `remap` (range and power), `posterize` (flat steps) |
| The scene | `depth_fade` (3D only: fades out where the surface nears the opaque scene behind it, or the camera: soft particles) |
| Color | `gradient_map` (number to ramp), `mix` (with colors, outputs color) |
| Combine | `math` (multiply, add, subtract, min, max, pow, screen), `mix` |

Facts about a few nodes:

- `erode` returns a mask from 0 to 1, not its input: 0 where the input is at or below `amount`, 1 where it is
  above `amount + softness`, a smooth ramp between. An input of 0 is always hidden, so a masked value can be
  eroded directly. At amount 0 everything above 0 shows; at 1 nothing does. To keep the input's own shading,
  multiply the erode by the input. Two erodes a little apart, one subtracted from the other, make a band along
  the dissolving edge (a burning rim).
- `mask`'s feathers sit inside `start..end`: it rises from 0 at `start` to 1 at `start + feather_start`, and
  falls from 1 at `end - feather_end` to 0 at `end`. Outside `start..end` it is always 0, so a band with
  `start` 0, `end` 1 and both feathers 0.5 peaks only at its middle.
- `noise` and `voronoi` tile only on whole-number `scale`. On a ring, disc or `polar` UVs, a fractional scale on
  the axis that wraps leaves a hard seam. On a `polar` angle, use a power of two (16, 32, 64): some other whole
  numbers still leave a seam along one ray. Animate them with `speed`, not by curving `scale`.
- `noise` and `voronoi` `speed` is in the pattern's own cells per second, not UVs: with `scale` 8 on x, a speed
  of 8 crosses the shape once a second, and a speed of 2 a quarter of it. `scroll`'s `speed` is in its own
  scaled UVs the same way: at `scale` 1, UVs per second.
- `texture` and `scroll` take an asset name, or a kit texture with no asset entry: `kit:streak`,
  `kit:noise`, `kit:stroke` (masks: read any channel), `kit:smoke`, `kit:spark`, `kit:puff`, `kit:star` (white
  shapes, the shape in alpha: read channel `a`), `kit:ramp`. The style in use supplies its own version
  (flipbook_drawn's shapes are painted gray: read channel `r`) ([styles.md](styles.md), "Passes and kit
  textures").
- `flipbook` reads an atlas of frames left to right, then top to bottom (`tiles` columns and rows), by `fps`
  (looping) or, with `fps` 0, spread over the layer's life; give its asset `"tiles": "none"`. The addon ships a
  looping flame and a smoke puff ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "flipbook").
- `depth_fade` is 1 in the open and falls to 0 within `distance` meters of the opaque scene (and, with `near`,
  of the camera). Multiply it into alpha. It reads this frame's depth, so it softens against the game's solid
  surfaces, never against the effect's own layers
  ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "depth_fade").
- `shape` `star` is a star polygon with straight edges and a tip pointing up. `thickness` is the inner radius as
  a part of the outer: 0.4 is a classic star, 0.1 a thin spiked sparkle. `points` sets the tips.
- `shape` `streak` is a thin horizontal line of light that fades out before the quad's edges.

### Idioms that look good

**Scroll noise along u, then erode.** The body of a slash or beam: streaks flow along the shape and break up as
it dies.

```json
[
  { "id": "streaks", "op": "noise", "scale": [3, 12], "speed": [-2, 0], "octaves": 2 },
  { "id": "band", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.6, "feather_end": 0.05 },
  { "id": "body", "op": "math", "fn": "multiply", "a": "band", "b": "streaks" },
  { "id": "cut", "op": "erode", "in": "body", "amount": { "curve": [[0, 0], [1, 1]], "ease": "in" }, "softness": 0.2 }
]
```

**Sweep a mask along an arc.** `end` is the hard head, `start` the soft tail. Both start at or below 0, so
nothing shows at the first frame; the head runs ahead of the tail.

```json
[
  { "id": "sweep", "op": "mask", "axis": "u",
    "start": { "curve": [[0, -0.4], [1, 1]], "ease": "out" },
    "end": { "curve": [[0, 0], [0.4, 1.05]], "ease": "out" },
    "feather_start": 0.4, "feather_end": 0.03 }
]
```

**A hot outer edge from `uv.y`.** On an arc, v runs from the inner edge (0) to the outer (1); `"uv.y"` is that
number, so a power curve on it makes the cutting edge the hottest part.

```json
[
  { "id": "edge", "op": "remap", "in": "uv.y", "from": [0, 1], "to": [0, 1], "power": 3 },
  { "id": "ramp", "op": "gradient_map", "in": "edge", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$core"]] }
]
```

**Polar plus noise for radial streaks.** On a sprite: 32 streaks around the center, moving outward (a negative y
speed moves them out). A power-of-two x scale keeps the angle's wrap seamless.

```json
[
  { "id": "p", "op": "polar" },
  { "id": "rays", "op": "noise", "uv": "p", "scale": [32, 1], "speed": [0, -3] },
  { "id": "disc", "op": "shape", "shape": "circle", "radius": 0.9, "softness": 0.3 },
  { "id": "streaks", "op": "math", "fn": "multiply", "a": "rays", "b": "disc" }
]
```

**A hot core to a cool edge.** `gradient_map` the shape's own falloff: the center picks the ramp's end.

```json
{
  "nodes": [
    { "id": "heat", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.4 },
    { "id": "ramp", "op": "gradient_map", "in": "heat",
      "gradient": [[0, "$dark"], [0.35, "$secondary"], [0.7, "$primary"], [1, "$core"]] }
  ],
  "color": "ramp",
  "alpha": "heat",
  "emission": 3
}
```

**Cool down over the layer's life.** Scale the heat by `life` so the core shifts from white to the edge color as
it fades, instead of fading white to gray.

```json
[
  { "id": "heat", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.5 },
  { "id": "cool", "op": "remap", "in": "life", "from": [0, 1], "to": [1, 0.35] },
  { "id": "hot", "op": "math", "fn": "multiply", "a": "heat", "b": "cool" },
  { "id": "ramp", "op": "gradient_map", "in": "hot", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$core"]] }
]
```

**Toon bands.** `posterize` before the ramp. With 3 steps the values are 0, 0.5 and 1; when the same node is the
alpha, the lowest band is transparent.

```json
{
  "nodes": [
    { "id": "heat", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.3 },
    { "id": "bands", "op": "posterize", "in": "heat", "steps": 3 },
    { "id": "ramp", "op": "gradient_map", "in": "bands", "gradient": [[0, "$secondary"], [0.5, "$primary"], [1, "$core"]] }
  ],
  "color": "ramp",
  "alpha": "bands",
  "emission": 2.5
}
```

**Wobble with distort.** `combine` builds UVs from two numbers, so two noises push the two axes on their own.
(One number given to `distort` pushes both axes by the same amount, a diagonal wobble.)

```json
[
  { "id": "wx", "op": "noise", "scale": [3, 3], "speed": [0, 1.5] },
  { "id": "wy", "op": "noise", "scale": [3, 3], "speed": [1.5, 0], "seed": 7 },
  { "id": "push", "op": "combine", "x": "wx", "y": "wy" },
  { "id": "warped", "op": "distort", "by": "push", "amount": 0.25 },
  { "id": "orb", "op": "shape", "uv": "warped", "shape": "circle", "radius": 0.6, "softness": 0.2 }
]
```

**Cracks and energy lines.** `voronoi` is 0 at each cell's point and rises toward the walls; remap the top of its
range to bright lines.

```json
[
  { "id": "cells", "op": "voronoi", "scale": [6, 6], "speed": [0.3, 0] },
  { "id": "walls", "op": "remap", "in": "cells", "from": [0.35, 0.6], "to": [0, 1], "power": 2 }
]
```

**A flicker that is the same across the whole shape.** Noise read along time alone: `combine` makes UVs whose x
is time and whose y is a constant, so every pixel reads the same value at a moment. Noise repeats every 1 unit of
its UVs, so slow time first: x at a tenth of time and `scale` 80 give 8 changes a second that repeat only every
10 s. Multiply the result into alpha (a candle, a failing light, a nervous glow).

```json
[
  { "id": "slow", "op": "math", "fn": "multiply", "a": "time", "b": 0.1 },
  { "id": "t", "op": "combine", "x": "slow", "y": 0.5 },
  { "id": "flick", "op": "noise", "uv": "t", "scale": [80, 1], "octaves": 1 },
  { "id": "level", "op": "remap", "in": "flick", "from": [0, 1], "to": [0.55, 1] },
  { "id": "halo", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.6 },
  { "id": "a", "op": "math", "fn": "multiply", "a": "halo", "b": "level" }
]
```

**A shield rim.** `fresnel` on a sphere is bright where the surface turns away from the camera.

```json
{
  "nodes": [
    { "id": "rim", "op": "fresnel", "power": 3 },
    { "id": "cells", "op": "voronoi", "scale": [10, 5], "jitter": 0.2 },
    { "id": "lines", "op": "remap", "in": "cells", "from": [0.3, 0.5] },
    { "id": "shield", "op": "math", "fn": "max", "a": "rim", "b": "lines" }
  ],
  "color": "$primary",
  "alpha": "shield",
  "emission": 2
}
```

## 7. Particles and trails

### How a burst moves

A burst is not simulated. Each particle's birth, direction, speed, size and color come from hashing its index
and the `seed`, and its position at any age is a closed formula: launch speed slowed by `drag`, plus `gravity`
(and, when you ask for them, a ground it lands on, bounces, sway, orbits and pulls). That is why any frame can
be shown directly and why two runs are identical. This section covers the basic burst; the other fields are
listed at its end and explained in [particles.md](particles.md). What the basic fields do:

- `speed` (a `[min, max]` range) and `drag`: with drag, a particle travels at most about `speed / drag` before it
  hangs (speed 8, drag 4: about 2 m). Drag 3 to 8 gives sparks their fast-then-hang motion.
- `gravity`: a number pulls along the vertical. Negative falls in 3D; positive falls in 2D (+y is down). A small
  positive number in 3D makes embers rise. A vector pulls any way. Gravity is in world space: rotating the layer
  or the whole effect turns the launch cone but not the pull, so sparks still fall down. With drag, falling speed
  tops out near `gravity / drag`.
- `direction` and `spread`: the cone's axis, and how wide it opens. In 3D, 0 is a line, 0.5 a half sphere, 1
  every direction. In 2D the cone is an arc in the screen plane (0.5 is a half circle). The default direction
  `[0, 1, 0]` is up in 3D and **down** in 2D.
- `emit_shape` (`point`, `sphere`, `ring`, `box`, `volume`, `anchor`) and `emit_size` (radius in x for sphere
  and ring; half extents for box and volume). In 2D a sphere is a disc. `radial` 1 launches each particle
  straight out from the emitter's center. A `volume` is a box around the camera that particles wrap through:
  weather that fills the view ([particles.md](particles.md), "The camera volume"). An `anchor` emitter gives
  each particle the place an animated anchor had at its birth: sparks left behind a blade, an aura off a body
  ([models.md](models.md), section 11).
- A `ring` lies like an arc mesh (3D: flat in XZ, centered on -Z; 2D: centered on +X). `emit_angle` keeps only that
  many degrees of it, and `emit_sweep` moves the births along it, from one end to the other, over the layer's
  `life` (see "Sparks that leave a blade" below).
- `size` (a range), `size_over_life`, `color` (a color or a gradient over the particle's life),
  `alpha_over_life`, `emission` (a value over the emission window, or over the longest lifetime in a one-shot
  burst).
- `shape`: `dot`, `spark` (long and thin), `diamond`, `ring`, `smoke` (noisy, erodes as it ages), `texture`
  (with `texture`, an asset or a kit texture such as `"kit:star"`).
- `stretch`: draws each particle as long as the distance it covers in that many seconds, along its motion.
  0.02 to 0.06 for sparks. Stretched particles ignore spin.
- `spin` (degrees per second, a range), `turbulence` (sideways wander, in the layer's distance unit), `flicker`
  (0..1), `blend` (`add`, or `mix` for smoke and dust that should darken), `seed`.

Every range gives each particle its own pick. Single numbers make every particle identical. Two bursts with the
same `seed` and `count` launch in the same directions: give each burst its own seed. (In a game each spawned
copy also gets its own seed, so two copies side by side differ; the render shows seed 0.)

In 2D, sizes and speeds are pixels; the defaults (`size` 5 to 12 px, `speed` 120 to 320 px/s) are a modest
spark. Set them to the effect's scale.

The other burst fields, each explained with recipes in [particles.md](particles.md):

| You want | Fields |
|---|---|
| Streaks along the motion, cards that tumble or lie flat | `orient` (`camera`, `velocity`, `flat` (3D), `tumble`), `aspect`, `shade` |
| Leaves, petals, snow that drift; vortices; charge-ups that gather | `sway`, `sway_rate`; `orbit`, `orbit_axis`; `attract`, `attract_to`, `attract_power` |
| Things that land: rain that dies, leaves that stick, coins that bounce | `ground`, `on_ground` (`die`, `stick`, `bounce`), `bounce`, `friction` (bounce needs `drag` 0) |
| Splashes, ripples, fireworks born where a particle lands or dies | a second burst with `parent`, `spawn_on`, `inherit_velocity` |
| Weather that fills the view wherever the camera goes | `emit_shape` `volume`, `follow_camera`, `volume_ahead`, `volume_fade` |
| Particles left behind a moving blade or born on a model's surface | `emit_shape` `anchor`, `emit_anchor`, `emit_along`, `inherit_velocity` ([models.md](models.md), section 11) |
| Solid particles (coins, leaves, debris) | `mesh` (a built-in shape or a mesh asset), `blend` `mix` so they overlap correctly |
| Leaves and petals | a `mesh` disc with `aspect` 1.4 to 2 (an ellipse), `orient` `tumble`, `sway`, `shade`: there is no leaf or petal shape ([particles.md](particles.md), "Recipes") |
| Each particle its own color | `color_random` (a ramp each particle picks from) |
| Animated sprites per particle | `shape` `texture` with `tiles`, `frames`, `fps`, `random_frame` |
| Comet tails, swirling aura lines | `ribbon`, `ribbon_segments` |

### One-shot, stream and loop

- One-shot: `count` particles. `life` 0 (the default) fires them all at once; a `life` above 0 spreads their
  births across it.
- Stream: `rate` particles per second for the layer's `life`, which defaults to the rest of the effect. `count`
  is ignored.
- Loop: in a looping effect a stream never stops. `prewarm` starts it full, as if it had been running; without
  it, the first loop starts sparse.

An ambient loop:

```json
{
  "format": "maneki-vfx/0",
  "name": "embers",
  "space": "3d",
  "duration": 4,
  "loop": true,
  "palette": { "core": "#fff4d6", "primary": "#ffb347", "secondary": "#ff4d1a" },
  "preview": { "extent": 2, "ground": -1.2 },
  "layers": [
    { "id": "embers", "type": "burst", "role": "ambient", "rate": 25, "prewarm": true, "seed": 3,
      "lifetime": [2, 3.5], "speed": [0.2, 0.6], "direction": [0, 1, 0], "spread": 0.3,
      "gravity": 0.4, "drag": 0.5, "turbulence": 0.25, "flicker": 0.6,
      "emit_shape": "box", "emit_size": [2, 0.1, 1], "position": [0, -1.1, 0],
      "size": [0.04, 0.09], "size_over_life": [[0, 0], [0.1, 1], [0.8, 1], [1, 0]],
      "color": [[0, "$core"], [0.4, "$primary"], [1, "$secondary"]], "emission": 3 }
  ]
}
```

Dust in 2D, darkening rather than glowing (hex on purpose, so no style turns it neon):

```json 2d
{
  "id": "dust", "type": "burst", "role": "smoke", "start": 0.05, "count": 10, "seed": 4,
  "speed": [60, 160], "drag": 3, "direction": [0, -1, 0], "spread": 0.35,
  "emit_shape": "sphere", "emit_size": [30, 0, 0],
  "lifetime": [0.5, 0.9], "size": [40, 80], "size_over_life": [[0, 0.5], [1, 1.4]],
  "shape": "smoke", "blend": "mix", "emission": 1,
  "color": [[0, "#8a7f74"], [1, "#4a443e"]],
  "alpha_over_life": [[0, 0], [0.15, 0.7], [1, 0]]
}
```

### Sparks that leave a blade

A ring emitter with `emit_angle` set to the slash's arc and `emit_sweep` on sheds particles along the arc as the
blade passes, from its left end to its right (the same direction as the arc's u, an arc path from -90 to 90, and
a mask sweeping u from 0 to 1). Give the burst the arc's radius, rotation and timing: `life` is how long the
sweep takes.

```json
{
  "format": "maneki-vfx/0",
  "name": "blade_sparks",
  "space": "3d",
  "duration": 0.35,
  "palette": { "core": "#ffffff", "primary": "#9fdcff", "secondary": "#3a7bff" },
  "preview": { "extent": 1.6, "center": [0, 0.7, 0] },
  "layers": [
    { "id": "blade", "type": "mesh_shell", "role": "core", "life": 0.25, "rotation": [70, 0, 0],
      "mesh": { "shape": "arc", "angle": 150, "inner": 1.0, "outer": 1.4, "taper": 0.8 },
      "material": {
        "nodes": [
          { "id": "sweep", "op": "mask", "axis": "u",
            "start": { "curve": [[0, -0.4], [1, 1]], "ease": "out" },
            "end": { "curve": [[0, 0], [0.6, 1.05]], "ease": "out" },
            "feather_start": 0.4, "feather_end": 0.03 },
          { "id": "edge", "op": "remap", "in": "uv.y", "power": 2 },
          { "id": "body", "op": "math", "fn": "multiply", "a": "sweep", "b": "edge" },
          { "id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$core"]] }
        ],
        "color": "ramp", "alpha": "body", "emission": { "curve": [[0, 4], [1, 1.5]] }
      } },
    { "id": "shed", "type": "burst", "role": "sparks", "life": 0.15, "count": 60, "seed": 11, "rotation": [70, 0, 0],
      "emit_shape": "ring", "emit_size": [1.4, 0, 0], "emit_angle": 150, "emit_sweep": true, "radial": 1,
      "speed": [1, 3], "spread": 0.15, "drag": 4, "gravity": -6,
      "lifetime": [0.15, 0.35], "size": [0.03, 0.06], "stretch": 0.05, "shape": "spark",
      "color": [[0, "$core"], [0.5, "$primary"], [1, "$secondary"]], "emission": 3 }
  ]
}
```

The mask's head (`end`) reaches the far end at 0.6 of the blade's 0.25 s life, about 0.15 s, so the burst's
`life` is 0.15. This replaces placing several small bursts along the arc by hand.

### Trails and paths

A trail draws the last `length` seconds of a moving point's path. A fast head draws a long ribbon; a head that
slows (`ease` `out`) draws a shrinking one. `width` can be a curve over the layer's life; `width_along` shapes it
from head (0) to tail (1). The material's u runs from the head (0) to the tail (1), v across. In 3D, `facing`
`camera` turns the ribbon to the camera; `plane` lays it flat in an arc path's plane.

Paths:

- `arc`: the point swings around `center` at `radius` (default 1 m or 100 px) from angle `from` to `to`
  (degrees), with `ease`. In 3D, `axis` `y` (the default) swings in the ground plane: angle 0 is -Z, -90 is -X,
  90 is +X; `rise` lifts it along the axis as it goes. In 2D angle 0 is +X and angles grow clockwise on screen
  (90 is straight down).
- `points`: `[[t, position], ...]` with t 0..1 over the layer's life, joined by a smooth curve.
- `anchor`: `{"type": "anchor", "anchor": "blade"}` draws where an anchor of the effect's motion has been: a
  weapon on a swinging arm. On a two-point anchor (a blade) the ribbon runs from the first point (v 0) to the
  second (v 1) and the blade sets its width; `width`, `width_along`, `facing` and the layer's transform do
  nothing (the validator warns). On a one-point anchor it keeps `width`, `width_along` and `facing`
  ([models.md](models.md), "Trails on anchors").

```json 2d
{
  "id": "swoosh", "type": "trail", "role": "trail", "life": 0.3, "length": 0.12, "width": 40,
  "path": { "type": "points", "points": [[0, [-200, 80]], [0.5, [0, -120]], [1, [200, 60]]], "ease": "out" },
  "material": { "color": "$primary", "emission": 2.5 },
  "opacity": { "curve": [[0, 1], [0.85, 1], [1, 0]] }
}
```

A trail disappears in one frame when its life ends; fade `opacity` over the last part of its life, as above.

Nothing can follow a trail's head on an `arc` or `points` path: a sprite, light or burst that should ride it
needs its own `position` curve sampled along the same path (`combat/magic_missile_3d` keys its light that way).
On an `anchor` path, `follow` the same anchor: it is the same point.

## 8. Events

```json
[
  { "type": "hit_stop", "at": 0.08, "duration": 0.06 },
  { "type": "shake", "at": 0.08, "amplitude": 0.25, "duration": 0.3 },
  { "type": "cue", "at": 0.08, "name": "hit" }
]
```

- `hit_stop`: the effect holds on its frame for `duration` (default 0.06, at most 1). A game hears the
  `hit_stop` signal and freezes its own gameplay for the same time.
- `shake`: a decaying shake, `amplitude` in meters (3D, default 0.3) or pixels (2D, default 12), `frequency` in
  Hz (default 28). The render and the previewer move their own camera; in a game the player emits the `shake`
  signal.
- `cue`: a named moment, emitted as the `cue` signal, for sound or gameplay.

A `shake` has no direction field. Nothing pulses on its own either: there is no periodic node, so a beat
that repeats is a looping effect whose curves rise and fall once per loop, or a curve with keys for each beat
(`screen/low_health_pulse_2d` beats this way).

`at` is effect time and must not be after `duration`; an event at 0 or exactly at the end fires. Each event plays
after every hold that began before it, whatever order the list is in. A looping effect fires each event once per
loop.

The validator's Impact warnings: a hit_stop with no shake or screen_flash (a `dim` does not count) within 0.1 s
of it; an `impact` or `invert` flash with no hit_stop near it; a flash shorter than one frame at 60 fps; and a
flash (other than `dim`) that is on when a hit_stop begins, so it holds for the whole hold.

## 9. Preview framing

```json 3d
{ "extent": 2.5, "ground": -1.2, "center": [0, 0.4, 0], "background": "#101218" }
```

- `extent`: how far the effect reaches from its origin, in meters (default 2) or pixels (default 300). The camera
  frames it. The render warns when the effect runs off the frame (raise it), or when it covers under 1% of the
  frame and stays within a small part of it (lower it; a sparse effect spread across 30% or more of the frame is
  not warned).
- `ground` (3D): the grid's height relative to the origin. Default -1, the origin at chest height. Use about
  -0.05 for an effect that sits on the ground.
- `center`: where the camera looks, relative to the origin.
- `background`: the stage color. A comparison sheet (`render.sh --reference`) draws on the reference's own
  background color instead.
- `model` (3D): a rigged model from the assets, drawn at the effect's origin and posed at the motion's clip in
  every frame; `model_hide` lists its nodes to hide (props it holds in other clips); `live` previews through
  the live path, as a game bound to the skeleton plays it. With a model, set `ground` to 0
  ([models.md](models.md)).

The 3D sheet shows a front camera (from the +Z side, a little to the right and 18 degrees above) and a high
camera (from the other side, 52 degrees above). `preview` never changes the effect in a game. Two render flags
go with a motion: `--anchors` draws each track over the frames, `--live` renders through the live path.

## 10. Glow

```json
{ "intensity": 1.0, "strength": 1.0, "bloom": 0.1, "threshold": 1.0 }
```

The glow the effect was authored for (defaults: intensity 0.9, strength 1.0, bloom 0.08, threshold 1.0). The
render applies it to its stage; a game applies it once to its own Environment with `apply_glow` (see SKILL.md).
`threshold` is the brightness above which a pixel blooms. A style multiplies these numbers.

### Over a bright background

`add` only brightens, and the screen stops each channel at 1 on its own. Measured with a red glow beam
(`$primary` #ff4a3d at emission 2.6) under a white core: over black, the glow reads red (sRGB 255, 157, 165 at
its flank); over a mid sky (#7a94b8) it reads pink (255, 230, 255); over a near-white sky (#e6edf5) every pixel
of the beam is 255, 255, 255, and the bloom spreads the white further. The sky alone is already near 1 in every
channel (about 0.86, 0.92, 1.0 linear), so added light of any color clips all three, and lowering emission
changes nothing. The same clipping turns an HDR color in a `mix` layer toward white: `[3, 1.2, 0.3]` draws as
255, 255, 174 on every background.

Two material fields (and the same two on a `burst`) fix it, and change nothing where they are left out:

- `backing` (0 to 1, with `blend` `add`): the layer first darkens what is behind it by its own alpha times
  `backing`, then adds its light. The beam above with `backing` 1 on its colored layers keeps its red over the
  near-white sky (255, 208, 202 at the flank). Over black a lone layer looks the same as without it; in a stack
  it also darkens the layers listed before it, so the order of the stack matters.
- `keep_hue` (true): the color times emission is scaled down until its brightest channel is 1, so it keeps its
  hue instead of clipping toward white: `[3, 1.2, 0.3]` draws as orange (255, 173, 92). The layer then adds no
  bloom of its own.

The recipe for a glow that reads on a sky or snow: `backing` 0.8 to 1 and `keep_hue` on the colored layers (a
haze, a glow, a colored band), and a thin white core with neither, which stays white on purpose. With both on,
the beam above reads saturated red with a white core over black, the mid sky and the near-white sky alike
(255, 133, 132 at the flank over the near-white sky). Set `preview.background` to the brightest backdrop the
game shows the effect on to check it: the validator warns (`Color:`) about colored `add` layers with no backing
when that background is bright, and about five or more beams added on the same ends at once on any background.

## 11. 2D and 3D side by side

| | 2D | 3D |
|---|---|---|
| Units | pixels, +y down | meters, +y up |
| `rotation` | one number, degrees, clockwise | `[x, y, z]` degrees |
| `position`, `preview.center` | `[x, y]` | `[x, y, z]` |
| Size defaults | pixels: sprite 120, distortion 240, ring 60 to 100, trail width 18, burst size 5 to 12 and speed 120 to 320, beam width 14 and `to` `[200, 0]`, light range 300, strip width 100 | meters: sprite 1, distortion 2, ring 0.6 to 1, trail width 0.2, burst size 0.05 to 0.12 and speed 2 to 5, beam width 0.15 and `to` `[0, 2, 0]`, light range 4, strip width 1 |
| Burst `gravity` | positive falls | negative falls |
| Default burst `direction` `[0, 1, 0]` | down | up |
| `dim` flash | darkens what is listed before it | behind the whole effect |
| A burst's `ground` | pixels down the screen, below the effect | meters, up is +y |
| A `light` | PointLight2D: lights the game's sprites and tiles | OmniLight3D: lights the game's lit surfaces |
| 3D-only | | layer `decal`; node `depth_fade`; meshes `cylinder`, `cone`, `sphere`; `billboard`, `plane`, trail `facing`, `depth_test`, mesh `bow`, path `axis`, strip `normal`, burst `orient` `flat`, `orbit_axis` and `volume_ahead`, light `attenuation`, `preview.model` and `preview.model_hide` |
| Glow in a game | needs HDR 2D on the viewport | needs glow on the Environment |

A `screen` layer's material is a 2D one in either space.
