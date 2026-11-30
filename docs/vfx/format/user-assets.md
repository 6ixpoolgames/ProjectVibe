# The user's textures, shaders and references

A user's own material comes in by three routes, from easiest to hardest:

| Route | The user gives | You do |
|---|---|---|
| Use | Textures, flipbook atlases, meshes, palettes | Register them in `vfx/assets.json` (with a description, or as the project palette), then plug them into nodes and layers. |
| Extend | Their own shader | Wrap its function as a project node in `vfx/assets.json`, then place it and animate its inputs like any node. |
| Match | Reference clips, pictures, or an existing effect | Read a clip's timing with `scripts/read-clip.sh`, turn the reference into a style (palette, edges, timing), and judge every render beside it with `scripts/render.sh --reference` ([reference-matching.md](reference-matching.md)). |

A rigged character model and its animations are a fourth kind of material: [models.md](models.md) bakes them
into motion files that effects follow.

## Use: textures and meshes

### The asset manifest

`vfx/assets.json` holds the project's assets, its own shader nodes and its palette, in three parts: `assets`,
`nodes` and `palette` (any other top-level key is an error). Every spec at or below `vfx/` finds it (the
validator and runtime look for the nearest `assets.json` in the spec's folder and up to five folders above), so
every spec can use the names. `--manifest <file>` on the scripts points at another one.

```json manifest
{
  "palette": { "core": "#fffbe8", "primary": "#ffd166", "secondary": "#06d6a0", "dark": "#073b4c" },
  "assets": {
    "streak": {
      "path": "textures/streak.png",
      "description": "White streaks running along u on black. Tiles along u only. The mask is in the red channel.",
      "tiles": "u"
    },
    "smoke_puff": {
      "path": "textures/smoke_puff.png",
      "description": "One soft smoke puff, color art with alpha, centered. Does not tile.",
      "tiles": "none",
      "srgb": true
    },
    "blade_arc": {
      "path": "meshes/blade_arc.glb",
      "kind": "mesh",
      "description": "A curved blade-trail mesh, 1 m radius, u along the curve, v across it."
    }
  }
}
```

Each entry:

- `path`: relative to the manifest, or `res://...`. Required. A bare string is short for `{"path": ...}`.
- `kind`: `texture` (the default), `mesh` or `motion` (a `.motion.json` baked by `tools/bake_motion.gd`). In the
  manifest, set `"kind": "mesh"` for meshes; it is not guessed.
- `description`: what it shows and how to use it: tiling, flow direction, which channel holds what. Write it for
  the next agent, who will choose assets by reading it.
- `tiles`: `none`, `u`, `v` or `both` (the default). `none` clamps at the edges; anything else repeats. A
  flipbook atlas takes `none`, so frames do not bleed into each other.
- `srgb`: `true` for color art, `false` (the default) for masks and noise.
- `filter`: `linear` (the default) or `nearest`, which keeps hard pixels (pixel art).

A missing file is an error only for a spec that uses that asset, so one stale entry does not fail every effect.

A spec can also carry its own `assets` map (`"assets": {"crack": "textures/crack.png"}`, paths relative to the
spec). There the kind is guessed from the extension: `obj`, `glb`, `gltf`, `mesh`, `res` and `tres` are meshes,
and a path ending in `.motion.json` is a motion file. A `.glb` or `.gltf` named by `preview.model` is drawn as a
rigged model ([models.md](models.md)). A spec asset with the same name as a manifest entry replaces it, with a
warning.

Names that start with `kit:` are reserved for a style's kit textures (`"kit:smoke"`, `"kit:spark"`...), which
need no entry: the style in use picks the image ([styles.md](styles.md), "Passes and kit textures"). Prefer
the user's own textures where they fit; use kit names where the look should follow the style.

The `palette` holds the game's colors as literals. Every spec in the project can use them as `$name`; a spec's
own `palette` overrides a name, and a style grades them or replaces them ([styles.md](styles.md)).

### Registering a folder of assets

The asset tool scans a folder, adds every texture and mesh the manifest lacks (with an empty description), and
draws a sheet of the textures, each tiled 2x2 so a seam shows as a line through the middle:

```sh
"$(scripts/godot.sh)" --path . res://addons/maneki_vfx/tools/assets.tscn -- --dir res://vfx
```

It writes `vfx/assets.json` (or `--manifest <file>`) and the sheet beside it as `assets.sheet.png` (or `--sheet
<file>`), and never changes an entry already in the manifest. It measures `tiles` and `srgb` for new entries;
the sheet shows what the manifest says next to what was measured. Open the sheet, look at each texture, and fill
in every `description`.

### Plugging them in

- `texture` node: samples an asset at `uv` (or UVs from a `uv` node). `channel` `r`, `g`, `b`, `a` or `luma`
  outputs a number; `rgba` outputs color, and then `"<id>.a"` is its alpha as a number (color art with alpha:
  `"color": "puff"`, `"alpha": "puff.a"`).
- `scroll` node with a `texture`: samples it at moving UVs. The usual way to make a streak flow along a slash.
- `flipbook` node with a `texture`: plays an atlas of frames (`tiles` columns and rows) by `fps` or over the
  layer's life ([beams-lights-screens-decals.md](beams-lights-screens-decals.md), "flipbook").
- `burst` with `"shape": "texture"` and `"texture": "<name>"`: each particle draws the texture (its color is
  multiplied by the burst's color, its alpha by the particle's). With `tiles` it is a flipbook per particle
  ([particles.md](particles.md)).
- `burst` with `"mesh": "<name>"`: each particle is the user's mesh, scaled by `size` (coins, leaves, rocks).
- `mesh_shell` with `"mesh": "<name>"` (or `{"shape": "asset", "asset": "<name>"}`): the user's mesh carries the
  material, with the mesh's own UVs.

```json withmanifest
{
  "space": "3d",
  "duration": 0.5,
  "name": "streak_slash",
  "layers": [
    { "id": "blade", "type": "mesh_shell", "role": "core", "mesh": "blade_arc", "life": 0.3,
      "material": {
        "nodes": [
          { "id": "flow", "op": "scroll", "texture": "streak", "speed": [-2, 0], "channel": "r" },
          { "id": "edge", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.5, "feather_end": 0.1 },
          { "id": "body", "op": "math", "fn": "multiply", "a": "flow", "b": "edge" },
          { "id": "cut", "op": "erode", "in": "body", "amount": { "curve": [[0, 0], [1, 1]] }, "softness": 0.2 }
        ],
        "color": "$primary", "alpha": "cut", "emission": 3
      } },
    { "id": "puffs", "type": "burst", "role": "smoke", "start": 0.1, "count": 6, "seed": 5,
      "shape": "texture", "texture": "smoke_puff", "blend": "mix",
      "speed": [0.3, 0.8], "lifetime": [0.4, 0.7], "size": [0.3, 0.6], "emission": 1 },
    { "id": "big_puff", "type": "sprite", "role": "smoke", "start": 0.15, "life": 0.3, "size": 1.2,
      "opacity": { "curve": [[0, 1], [1, 0]] },
      "material": {
        "nodes": [ { "id": "puff", "op": "texture", "texture": "smoke_puff", "channel": "rgba" } ],
        "color": "puff", "alpha": "puff.a", "blend": "mix"
      } }
  ]
}
```

Loading:

- Textures are read straight from the file, so they work in a project the editor has never opened.
- `.glb` and `.gltf` meshes are read straight from the file too, as are Godot's own `.tres` and `.res`. Any other
  mesh file (such as `.obj`) must have been imported by the Godot editor first; the validator says so. If a mesh
  still fails to load, the layer draws a plain 1 x 1 quad and Godot's log says why: check the sheet.

A palette from the user goes in the manifest's `palette` (the whole project), the spec's `palette` (one effect),
or a house style ([styles.md](styles.md)).

## Extend: the user's shader as a node

Put the shader's function in a `.gdshaderinc` file and declare it in the manifest's `nodes`. This one,
`vfx/shaders/glitch.gdshaderinc`, draws horizontal glitch bars: 1 on a bar, 0 elsewhere, the rows re-rolled 12
times a second:

```glsl
float glitch_bars(vec2 uv, float time, float amount) {
	float row = floor(uv.y * 24.0);
	float roll = fract(sin(row * 91.7 + floor(time * 12.0) * 13.1) * 43758.5);
	return step(1.0 - amount, roll);
}
```

```json manifest
{
  "nodes": {
    "glitch_bars": {
      "include": "shaders/glitch.gdshaderinc",
      "fn": "glitch_bars",
      "out": "float",
      "args": [
        { "name": "uv", "type": "uv" },
        { "name": "time", "type": "input", "default": "time" },
        { "name": "amount", "type": "value", "default": 0.3 }
      ],
      "summary": "Horizontal bars that re-roll 12 times a second."
    }
  }
}
```

Rules:

- `args` list the function's parameters in its own order. Their types map to the function's: `uv` and `value2`
  are `vec2`, `color_value` is `vec4`, `input` and `value` are `float`, and `texture` takes an asset name and
  reaches the function as a `sampler2D`. An arg with no `default` is required in the spec (a `uv` arg defaults to
  `"uv"`). Defaults are checked against the arg's type.
- `out` is `float`, `vec2` or `vec4` and decides where the node can be used (a `vec2` node can feed `uv`).
- The file is pasted into both the 2D and the 3D shader, so the function must be plain math: no `UV`, `TIME`,
  `SCREEN_TEXTURE` or other built-ins inside it. Pass them in: a `uv` arg, and an `input` arg given `"time"` or
  `"life"`.
- The name must not be a catalog node's name.

In a spec it is a node like any other, and its args take curves:

```json withmanifest
{
  "space": "2d",
  "duration": 0.4,
  "name": "glitch_hit",
  "layers": [
    { "id": "bars", "type": "sprite", "role": "core", "size": [300, 120], "life": 0.3,
      "material": {
        "nodes": [ { "id": "g", "op": "glitch_bars", "amount": { "curve": [[0, 0.6], [1, 0.05]] } } ],
        "color": "$accent", "alpha": "g", "emission": 2
      } }
  ]
}
```

The validator then prints a line such as:

```text
vfx/glitch_hit.vfx.json: godot-only: layers[0].material.nodes[0] uses the project's own shader node "glitch_bars"
```

A node can take one of the project's textures. This one, `vfx/shaders/heat.gdshaderinc`, samples it through a
sideways heat shimmer:

```glsl
float heat_sample(sampler2D tex, vec2 uv, float time, float amount) {
	vec2 wobble = vec2(sin(uv.y * 40.0 + time * 9.0), 0.0) * amount;
	return texture(tex, uv + wobble).r;
}
```

```json manifest
{
  "assets": { "streak": { "path": "textures/streak.png", "tiles": "u" } },
  "nodes": {
    "heat_sample": {
      "include": "shaders/heat.gdshaderinc",
      "fn": "heat_sample",
      "args": [
        { "name": "tex", "type": "texture" },
        { "name": "uv", "type": "uv" },
        { "name": "time", "type": "input", "default": "time" },
        { "name": "amount", "type": "value", "default": 0.02 }
      ]
    }
  }
}
```

In the spec, `"tex": "streak"` names the asset:

```json withmanifest
{
  "space": "2d",
  "duration": 0.5,
  "name": "heat_wave",
  "layers": [
    { "id": "shimmer", "type": "sprite", "role": "core", "size": [300, 120], "life": 0.4,
      "material": {
        "nodes": [ { "id": "h", "op": "heat_sample", "tex": "streak", "amount": { "curve": [[0, 0.06], [1, 0]] } } ],
        "color": "$primary", "alpha": "h", "emission": 2
      } }
  ]
}
```

Before wrapping a user's shader, check whether the catalog's nodes can rebuild it: an effect built from them
needs no shader code of the project's.

## Match: references

When the user gives reference clips or pictures, or points at an effect they like
([reference-matching.md](reference-matching.md) has every option):

1. **A clip: read it first.** `scripts/read-clip.sh <clip>` (it needs ffmpeg and ffprobe) prints the clip's
   timing as numbers (the effect's window, the holds and `frame_step`, flash frames, the hit, when it peaks)
   and writes a strip of its frames, each marked. Use its numbers for timing: you count frames badly from
   pictures. Read every warning (an unsolved hit, a camera pan, a busy background) and act on it as the page
   says.
   **A still of the game: read it.** `scripts/read-picture.sh <picture>` prints its background and its accents
   (what effects are drawn over, and what they should match), a color per role, the pixel grid, outlines,
   edges and glow; `--crop x,y,w,h` reads one region, such as the character the effect plays on.
2. **Describe what the numbers cannot:** open the strip, the zoomed region or the pictures and write a few
   words on shape language (round puffs, five-petal flowers, crescents, shards, rings) and anything the
   reading missed.
3. **Write that into a style** ([styles.md](styles.md)): `scripts/read-picture.sh <picture> --style
   vfx/styles/house.json` drafts it from a still, every field marked measured or guessed;
   `addons/maneki_vfx/tools/extract_style.gd --clip <report>` drafts it from a clip, with `frame_step` from
   its holds. Check its palette by eye and set the rest yourself.
4. **Build the effect with that style and render it beside the reference:** `scripts/render.sh <spec>
   --reference <clip, picture or clip report>`. In every critique look at the silhouettes first, then compare
   the timing reports and the measured numbers under the tiles: timing, size against the frame, palette, edges.
5. If the reference is an existing maneki-vfx spec, start from a copy of it.

Measure a reference; never cut it into a texture for your effect. A crop bakes in that game's background and
copies its art. No tool turns a reference into a tiling texture, on purpose.

## Portability

A custom shader written for Godot only runs in Godot. A spec that uses a project node is marked Godot-only (the
validator's `godot-only` line, and `godot_only` in the render's report) until the node is rewritten from the
catalog's nodes. Only the Godot runtime exists, so the effect plays. The format has no field for supplying a port
to another engine.
