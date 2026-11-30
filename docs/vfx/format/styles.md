# Styles

A style is a JSON file that restyles any effect without touching the effect's file. It does more than
recolor: it can drop, scale, retime, reblend and reskin each kind of layer, draw passes over every material
(an ink line, halftone dots, pixel blocks, dithering, glitch slices), swap the kit textures, and it tells you
what to build for it and checks that you did.

A filter cannot change a shape. A slash written as a soft noisy smear stays a soft noisy smear under
`pixel_art`, only on a grid. So when the user wants a look, **author for the style** (sections 1 and 2) and
use the style's own examples as your starting point. Restyling an existing effect (section 7) is for trying
looks and for effects that already have the right shapes.

## 1. Before you author for a style

1. Read its brief: `scripts/validate.sh --style <name>` (no file). It prints the style's direction (shapes,
   values and edges, timing in frames, palette, layers, what looks wrong), its rules, its roles and its
   passes.
2. Start from the style's own examples, named in its direction: `addons/maneki_vfx/examples/styles/<name>/`
   holds a slash and an impact for pixel_art, ink, painterly, flipbook_drawn, hologram, retro_3d and
   storybook. Anime, toon, realistic, dark_fantasy and cyberpunk have no folder there: start from the
   examples their direction names.
3. Set `"style": "<name>"` in the spec and give every layer a `"role"` (section 3).
4. Validate. A broken rule is a `WARNING: Style rule (<name>): ...` line that names the field and says what
   to change; fix every one. The `<file>: roles: ...` line says which role each layer has, `(inferred)` where
   you gave none.
5. Render and look, as always. Flag what is weak; the user judges the art.

## 2. The twelve built-in styles

Each lives in `addons/maneki_vfx/styles/<name>.json`; read it for its exact numbers. Besides color:

| Style | Shapes, edges, timing it asks for | What it does to every effect |
|---|---|---|
| `anime` | A few big pointed shapes, 2-3 flat values with a white core, on twos, a held hit with 1-3 impact frames | Hard edges (0.7), on twos, exaggeration 1.8; smoke on threes with fully hard edges; fewer, bigger sparks |
| `toon` | Big round simple shapes, three values, action done by a quarter of the life then erode; few layers | Fully hard edges, on twos, exaggeration 2.5, opacity in 3 steps, color in 5 flat bands; glows one step under the core (glow opacity 0.8), so the core is the only full-value shape; drops distortion; bigger, fewer sparks; no bloom |
| `realistic` | Many small soft shapes, smooth time, long fades, sparks that fall, smoke | Soft edges, smooth; 1.6x more sparks at 0.65 size with longer streaks; 1.5x more smoke; dimmer glows; faint flashes, wide bloom |
| `dark_fantasy` | Dark translucent cores inside bright magic, lingering, no primaries | Replaces the palette (bone, moss, bruise-violet); cores drawn translucent (mix) and dark; 1.6x more mist; fewer sparks; slow starts |
| `cyberpunk` | Thin lines and grids, stepped glitch beats | Replaces the palette (cyan, magenta, violet); scanlines, a color split and glitch slices on every shape; smoke faded; longer spark streaks |
| `pixel_art` | Chunky shapes that survive a 4 px grid, 3-5 colors, smear frames, no motion blur | Every layer on one 4 px grid, alpha on or off through a dither, color in 6 flat levels; five fixed colors; sparks as pixel crosses, smoke as pixel puffs (nearest filtered); no glow; 12 drawings a second, smoke on 8 |
| `ink` | Brush strokes with a falloff to draw the line on, blots, a vermilion accent | Replaces the palette (paper, ink, vermilion); everything mix; an ink line round every shape and a line boil; glows as screentone dots; sparks as brush dabs, smoke as blots; no glow; on twos |
| `painterly` | Soft washes, dabs, slow blooming | Replaces the palette (ocher, vermilion, plum); everything mix; edges pool darker, paper grain; dabs and wash blots; no glow; on threes, slow starts |
| `flipbook_drawn` | Painted gray cards colored by a ramp, hard drawn edges, ~16 drawings | Hard edges (0.85), on twos; a dark band where alpha falls off and a light line boil; sparks and smoke as painted cards |
| `hologram` | Hollow shells with rims, slices, a faint body, flicker | Replaces the palette (cyan, blue); bright rims where shapes thin out, glitch slices, traveling scanlines; drops smoke and debris; sparks as dots |
| `retro_3d` | Low-poly meshes (few segments), low-res textures, diamond sparks | Vertices snap to a 6 px screen grid (shapes wobble), 2 px blocks, 5-bit dithered color, opacity in 4 steps; low-res nearest textures; drops distortion; no bloom |
| `storybook` | Round puffs and fat stars, pastel, a bouncy pop (back_out eases) | Replaces the palette (pastels and plum); everything mix; a plum outline round every shape; sparks as fat stars, smoke as round puffs; drops debris; no glow |

The first five keep their own color and clock.

## 3. Roles

Every layer has a role, so a style can treat it: `core`, `glow`, `smoke`, `sparks`, `debris`, `flash`,
`distortion`, `ground`, `ambient`, `trail`, `light`. Write it on the layer (`"role": "debris"`). Left out, it is
inferred:

| Layer | Inferred role |
|---|---|
| `mesh_shell` | `core` (`smoke` with blend mix) |
| `sprite` | `glow`; `ground` laid flat (billboard false, plane xz); `smoke` with blend mix |
| `burst` | `sparks`; `smoke` with shape smoke or blend mix; `ambient` with a rate in a looping effect |
| `trail` | `trail` |
| `screen_flash` | `flash` |
| `distortion` | `distortion` |
| `light` | `light` |
| `decal` | `ground` |
| `beam` | `core` |
| `screen` | `flash` in a one-shot effect, `ambient` in a looping one |

`debris` is never inferred: a hot white impact center drawn as a sprite is inferred `glow`, and chips that fall
are inferred `sparks`. Set the role on every layer; it decides what a style does to the layer.

Roles for layers that fit none of the names at first sight:

| Layer | Role |
|---|---|
| Speed lines or anticipation lines drawn as a burst (streaks along the motion) | `trail`. As `sparks` they are asked to fall under `realistic` (`spark_gravity`) and get the sparks' count, size and kit texture. |
| A burst with `ribbon` (swirls, comet tails) | `trail` |
| Speed lines, rain sheets, a vignette on a `screen` layer | `ambient` for what lasts, `flash` for a beat, `core` or `glow` for the shape the eye should read |
| A burst that is the main body (a fireball of particles) | `core` |
| A beam's wide dim copy under its core | `glow` |

What a style does to a burst depends on its role. The built-in styles change particle count, size, stretch,
shape and kit texture only for `sparks`, `smoke`, `debris` and `ambient` (see each style's roles in its brief).
A burst with another role (`core`, `glow`, `trail`, `flash`, `ground`, `light`) keeps its own particles and
gets only that role's opacity, emission, blend and passes (`glow` is dimmed by several styles; ink draws glows
as halftone dots). The style-wide rules (`max_stretch`, `forbid_shapes`, `no_add`, `max_emission`) apply
to every burst whatever its role; `spark_gravity` applies to `sparks` only.

## 4. What a style file holds

| Field | Effect |
|---|---|
| `name`, `summary` | Shown in the brief and on sheets. |
| `direction` | What to build, in words: `shapes`, `values`, `edges`, `timing`, `palette`, `layers`, `wrong`, `examples`. Not checked; the brief prints it. |
| `rules` | What the validator checks in an effect played with the style (section 6). |
| `palette` | Names set here replace the effect's own colors outright. Leave it out to keep the effect's hues. |
| `grade` | `saturation`, `value`, `hue_shift` (degrees) and `tint` on every palette color the style does not replace. HDR colors keep their brightness above 1. |
| `edge_hardness` | 0 to 1. Multiplies every softness (erode, mask, shape, the particle shapes) by `1 - edge_hardness`. |
| `frame_step` | Holds each drawing for one step of this many per second (12 is on twos, 0 smooth). Each drawing shows the middle of its step. Screen flashes and events keep the smooth clock. No single layer can opt out; a role can have its own (below). |
| `exaggeration` | Curves are read through `1 - (1 - u)^exaggeration`: above 1 a faster attack and a longer settle. |
| `alpha_steps`, `scanlines` | They are the passes `alpha_steps` and `scanlines` (spacing 4), drawn first. |
| `emission_scale`, `flash_scale`, `shake_scale` | Multiply every emission, screen_flash `amount` and shake amplitude. |
| `glow` | Multipliers on the effect's `intensity`, `strength`, `bloom`, `threshold`. Intensity 0 turns glow off (the validator then drops its "nothing blooms" lint). |
| `blend` | `add` or `mix` for every material and burst. mix lets dark colors and lines show; add only brightens. |
| `roles` | A rule per role (below). Roles it does not name are drawn as written. |
| `passes` | What is drawn over every material and burst, in order (section 5). |
| `kit` | The style's own kit textures (section 5). |

A role rule (`"roles": {"sparks": {...}}`):

| Field | Effect |
|---|---|
| `enabled` | false drops every layer of the role. |
| `scale`, `opacity`, `emission` | Multiply the layer's scale (a burst's spread and size with it), opacity (a flash's amount) and emission. |
| `count`, `size`, `stretch` | Bursts: multiply count and rate, particle size, and stretch (0 removes motion blur). |
| `shape` | Bursts: the particle shape. |
| `texture` | A kit name. Bursts draw their particles with it; a material layer's kit textures are all replaced by it. |
| `blend` | The role's blend, over the style's and the layer's. |
| `frame_step`, `exaggeration`, `edge_hardness` | The role's own, in place of the style's: smoke on threes under sparks on twos. |
| `passes` | false leaves the role out of the passes. |
| `own_passes` | The role's own pass list in place of the style's: glows as halftone while cores get an ink line. |

## 5. Passes and kit textures

Passes are drawn over every material and burst, in list order; screen flashes and distortion are left alone.
Each is one function in the node library (`nodes.gdshaderinc`). Screen-space passes use the screen position, so
every layer shares one grid. Their sizes are in game pixels: in a 3D effect, pixels of a frame as tall as the
project's window (`display/window/size/viewport_height`), so a render at half that height draws the grid at
half the size and a preview shows the blocks the game will; in a 2D effect, canvas units, so the grid follows
the camera's zoom. A size may be fractional (one art pixel measured from a screenshot).

| Pass | Does | Needs |
|---|---|---|
| `outline` | With `pixels` 0: alpha at or above `threshold` becomes a hard fill; the band of `width` below it becomes `color` (an ink line); fading opacity moves the line inward, and a shape thinner than twice its softness turns into a dark ring. With `pixels` above 0: a line that many game pixels wide outside every shape, found by reading the shape at eight points round each pixel; it shows on hard edges, fades with the shape and keeps a thin shape whole. | blend mix for a dark line. Band: shapes with a falloff (softness 0.15-0.3); the validator says when hard edges leave no band. Pixels: eight more reads of the material per pixel, and a margin of the line's width inside a particle's quad; with `pixelate`, a multiple of its size |
| `halftone` | Alpha as printed dots on a screen grid of `cell` pixels at `angle`. | soft alpha to make big and small dots |
| `dither` | Ordered (Bayer 4x4) dithering: color (in gamma space) and alpha snap to `levels`; `strength` 0 snaps to flat bands; `alpha` and `color` switch each part; `size` is the cell in pixels. | |
| `pixelate` | Every material sampled once per block of `size` game pixels. | shapes and particles bigger than a few blocks, or they vanish between blocks |
| `chroma_split` | Red and blue shifted `offset` pixels apart along `angle`. | it evaluates a material three times: keep it to styles that need it |
| `glitch` | Horizontal bands of `band` pixels shift sideways, re-picked `rate` times a second. | |
| `edge_darken` | Darkens color where alpha is between none and full (watercolor pooling); a negative `amount` brightens instead (a rim). | soft edges |
| `grain` | Screen-space paper grain eats into alpha; `boil` re-rolls it that many times a second. | |
| `scanlines` | Dims alternate rows (`spacing` pixels per pair), traveling at `speed` pixels a second. | |
| `alpha_steps` | Opacity snaps to `steps` flat steps. | |
| `vertex_snap` | Every vertex snaps to a grid of `size` game pixels: shapes wobble as they move. | few segments on meshes; particles smaller than the grid collapse |

Kit textures are images a style picks. An effect names one as an asset that needs no entry in `assets`:
`"texture": "kit:smoke"` in a `texture` or `scroll` node, or a burst with `"shape": "texture", "texture":
"kit:star"`. The names: `streak`, `noise`, `stroke` (masks, the value in every channel), `smoke`, `spark`,
`puff`, `star` (white shapes in a square image, the shape in alpha: read them with channel `a`), `ramp` (a
color ramp). The built-in default kit is `addons/maneki_vfx/styles/kit/` and a style's own is found
through its `kit` field: `{"folder": "kit/pixel_art", "filter": "nearest"}` takes every `<name>.png` in that
folder (relative to the style file); a name can also be given its own path. The style's image wins; names it
lacks keep the default. `nearest` keeps hard pixels (and such a sprite is never turned to a random angle).
Every kit image is made by `addons/maneki_vfx/tools/make_kit.gd` from formulas (no downloads): change the
script and run it, never edit a kit PNG by hand.

## 6. Rules

The validator checks a style's rules when the spec names the style or you pass `--style`. They read the
effect as the style draws it: a dropped role is not checked, and softness, blend, stretch, count and emission
are taken after the role's changes. Each broken rule is a warning (the effect still plays).

| Rule | Checks |
|---|---|
| `max_softness` | Every softness and feather, after the role's edge hardness, at most this. Distortion layers are not checked: their alpha is the strength of a bend, and the passes leave them alone too. |
| `hit_stop_flash` | Every hit_stop has a screen_flash (impact, invert or flash) within 0.1 s. |
| `min_hit_stop` | Every hit_stop holds at least this long. |
| `max_stretch` | No burst's stretch above this. |
| `max_colors` | At most this many palette names and hex colors in the effect. A screen_flash counts only the colors its mode draws (`color` for flash, both for impact, `color_dark` for dim, none for invert and chroma). |
| `max_gradient_stops` | No gradient with more values than this. Neighboring stops of one color count once, so a hard step of two values (`[[0, a], [0.5, a], [0.5, b], [1, b]]`) is two. |
| `max_emission` | No emission, as the style draws it (after its `emission_scale` and the role's `emission`), above this: nothing glows. The warning gives the spec's number, what the style draws it at, the limit, and the spec value that meets it. |
| `spark_gravity` | Every `sparks` burst has gravity. |
| `no_hold_ease` | No curve uses the hold ease. The warning names every field that does. |
| `no_add` | Nothing draws with the add blend. |
| `max_layers`, `max_particles` | At most this many kept layers; one-shot bursts launch at most this many particles together. |
| `forbid_roles`, `require_roles` | Roles the style has no place for (unless it drops them); roles a one-shot effect needs. |
| `forbid_shapes` | Burst shapes the style does not draw. |

One check runs for every stepped style, rule or not: a layer (not a burst or a screen_flash) that lives less
than one drawing of its frame_step is reported (`Style: ... under one drawing`). It still shows for its whole
life, but its curves are read at one or two drawings: it shows their first values, at most jumping to their
last, and nothing between. Give it a life of at least one drawing; a sprite, mesh_shell or screen layer that is
a one-frame flare can become a screen_flash instead, since flashes keep the smooth clock.

## 7. Restyling

- **Try a style without editing the spec:** `scripts/render.sh vfx/<name>.vfx.json --style toon`, and
  `scripts/validate.sh vfx/<name>.vfx.json --style toon` to see its rules' warnings. Render with two or three
  styles and compare the sheets.
- **Keep it:** set `"style": "toon"` in the spec, or a path to a style file. A name without `.json` is a
  built-in; in a spec, a path ending in `.json` is relative to the spec's folder (or `res://...`). On the
  scripts' command line a relative path is relative to the folder you run them from.
- **In the game:** `Vfx.spawn(path, parent, at, {"style": "toon"})` replaces the spec's own style for that
  play.
- **Look after every restyle.** Under alpha steps and dithering faint parts vanish (and a faint fill above
  about a sixth of full opacity becomes a hard plate at a third), under frame_step a short layer can be skipped, under pixelate and vertex_snap small particles vanish, and a style that drops a role
  can drop the layer that carried the hit ([artifacts.md](artifacts.md), "Styles").

What a style never changes: curve keys and their times, event times, node graphs, meshes, launch directions
and speeds, the `preview` block, and every hex or array color written in a layer. So write palette names
(`$core`, `$primary`, ...) for every color that should follow a style, give each phase of a hit its own layer
(exaggeration warps each layer's life on its own), and leave some `bloom` in the effect's glow (a style
multiplies it; 0.02 is enough).

## 8. Writing a house style

Put it at `vfx/styles/<name>.json` and start from the built-in closest to the game. A house style with its
own look per role, a pass, rules and a direction:

```json style
{
  "name": "house",
  "summary": "Our game's look: gold on teal, crisp edges, a fast attack, an ink line on the main shapes.",
  "direction": {
    "shapes": "Bold crescents and round bursts; no thin noise.",
    "timing": "On twos; 2-3 frames of wind-up, a 4-frame hold on the hit.",
    "wrong": "Soft glows; gray smoke; more than one accent color."
  },
  "rules": { "max_softness": 0.05, "hit_stop_flash": true, "max_gradient_stops": 4 },
  "palette": { "core": "#fffbe8", "primary": "#ffd166", "secondary": "#06d6a0", "accent": "#e8fff7", "dark": "#073b4c" },
  "edge_hardness": 0.5,
  "frame_step": 12,
  "exaggeration": 1.5,
  "glow": { "intensity": 1.1, "bloom": 1.2 },
  "roles": {
    "core": { "blend": "mix" },
    "smoke": { "edge_hardness": 1, "frame_step": 8 },
    "sparks": { "size": 1.3, "count": 0.7 },
    "distortion": { "enabled": false }
  },
  "passes": [ { "pass": "outline", "threshold": 0.5, "width": 0.15, "color": "$dark" } ]
}
```

To keep each effect's own hues and only shift the mood, leave `palette` out and grade instead:

```json style
{ "name": "dusk", "grade": { "saturation": 0.8, "value": 0.85, "hue_shift": -12, "tint": "#ffe2c8" } }
```

Two places can hold the game's colors. A style's `palette` replaces those names in every effect played with
the style, outright and ungraded. The project palette in `vfx/assets.json` (`"palette": {...}`,
[user-assets.md](user-assets.md)) is the default for every effect in the project: an effect's own `palette`
overrides it, and a style grades it. Use the project palette when effects should share colors but may still
set their own; use a style's palette to force a look.

Validate it like a spec: `scripts/validate.sh vfx/styles/house.json` (a JSON file with no `layers`, `space` or
`duration` and at least one style field is checked as a style), print its brief with `scripts/validate.sh
--style vfx/styles/house.json`, then render two or three of the game's effects with it before you set it in
their specs.

From a screenshot of the game, `scripts/read-picture.sh <picture> --style vfx/styles/house.json` writes a first
draft (headless, about a second): the palette mapped to roles from the picture's accents (never its ground),
`pixelate` sized to the game's art pixel, an `outline` with the measured color and width, `edge_hardness`,
glow on or off, a color-count rule and a direction, with a note beside every field saying measured or guessed
([reference-matching.md](reference-matching.md), section 2). `extract_style.gd --image <png> --out
<style.json>` writes the same draft, and `--clip <report>` adds `frame_step` from a clip's holds. Check the
palette against the picture by eye (swap `primary` and `secondary` when the effect belongs to the second), then
set `exaggeration`, the roles and the shapes yourself: no tool reads shapes.

## 9. Seeing many styles at once

`addons/maneki_vfx/tools/style_matrix.tscn` renders several effects under several styles in one sheet, rows
by style and a column group per effect, the same moments under every style (before the hit, just after, in
the decay), plus one sheet per effect:

```sh
"$(scripts/godot.sh)" --path . res://addons/maneki_vfx/tools/style_matrix.tscn -- --specs vfx/a.vfx.json,vfx/b.vfx.json --styles none,anime,ink,pixel_art --out .maneki-vfx/sheets/styles.png
```

It draws in a window, like the render command.

## 10. The house-style folder (a convention)

A project can keep its look in `vfx/`: one style in `vfx/styles/`, its asset library in `vfx/assets.json`, and
the effects the user has approved as `vfx/<name>.vfx.json`. This is a convention you follow by reading the
folder; no tool enforces it or retrieves from it. Before writing a new effect:

1. Read `vfx/styles/`. If there is a house style, read its brief and set it in the new spec
   (`"style": "styles/house.json"`).
2. Read `vfx/assets.json`: use the game's own textures before procedural ones, and if it has a `palette`, use
   those names instead of writing a new palette into the spec.
3. Start from the closest approved effect in `vfx/`, not a built-in example, so new effects match old ones.

Keep the folder clean so it stays trustworthy: delete variant files once the user has picked, and keep only
effects the user accepted.
