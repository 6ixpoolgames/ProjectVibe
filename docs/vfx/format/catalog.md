Generated from addons/maneki_vfx/catalog/catalog.json (format maneki-vfx/0) by addons/maneki_vfx/tools/gen_reference.gd. Do not edit by hand: change the catalog and run the tool.

# maneki-vfx format reference

The fixed vocabulary of an effect spec. The validator, the Godot runtime and the skill's reference all read this file; nothing outside it is valid in a spec.

- A key named "comment", or one starting with "_", is ignored in the effect, a layer, a material, a node, a mesh, a path, an event, a style and a manifest entry. It is not allowed inside a curve, a palette, the assets map or a glow.
- A field with "default_2d" uses that default in a 2D effect (pixels) and "default" in a 3D one (meters).

Sections: [Value types](#value-types) · [Eases](#eases) · [Built-in palette](#built-in-palette) · [Effect](#effect) · [Preview](#preview) · [Glow](#glow) · [Events](#events) · [Layer common fields](#layer-common-fields) · [Layer types](#layer-types) · [Material](#material) · [Meshes](#meshes) · [Paths](#paths) · [Motion](#motion) · [Sustain](#sustain) · [Span](#span) · [Shader nodes](#shader-nodes) · [Style profile](#style-profile) · [Grade](#grade) · [Direction](#direction) · [Style Rules](#style-rules) · [Roles](#roles) · [Role Rule](#role-rule) · [Passes](#passes) · [Kit](#kit) · [Asset manifest](#asset-manifest) · [Compatibility](#compatibility)

## Value types

| type | what to write |
|---|---|
| `number` | A constant number. |
| `int` | A constant whole number. |
| `bool` | true or false. |
| `string` | Text. |
| `enum` | One of the listed options. |
| `value` | A number, or a curve over the layer's life: {"curve": [[t, v], ...], "ease": "linear"}. t runs 0..1 across the layer's life. A key may carry its own ease as a third item: [t, v, "out"]. |
| `value2` | Like value, with [x, y] in place of each number. A single number or number curve means the same on both axes. |
| `value3` | Like value, with [x, y, z] in place of each number. |
| `vec2` | A constant [x, y]. |
| `vec3` | A constant [x, y, z]. |
| `range` | [min, max]: each particle picks a number between them. A single number means no spread. |
| `color` | "#rrggbb", "#rrggbbaa", [r, g, b] or [r, g, b, a] (linear, may exceed 1 for HDR: it blooms, but on screen each channel stops at 1 on its own, so keep_hue keeps a hot color's hue), or a palette name such as "$core". Palette names follow the style; hex and arrays never change. |
| `color_value` | A color, or a curve whose values are colors. |
| `gradient` | A ramp: [[position, color], ...] with positions 0..1. |
| `curve01` | Points over a particle's life: [[t, v], ...], t 0..1. |
| `input` | A node id from earlier in the same material, one part of one ("uv.x", "uv.y", "<id>.x", "<id>.r" ...), a built-in, or a value. The built-ins: "uv" (the mesh's own UVs; as a number, u), "life" (0..1 across the layer's life) and "time" (seconds since the layer began). |
| `uv` | A node id that produces UVs, or "uv" for the mesh's own. |
| `asset` | A name from the spec's assets map or the project's asset manifest. |
| `position` | value2 in a 2D effect (pixels), value3 in a 3D effect (meters). |
| `rotation` | Degrees. A value in 2D; a value3 of XYZ euler angles in 3D. |
| `scale` | A value, or a value2 (2D) / value3 (3D). |
| `color_input` | A color_value, or a node id (a node that outputs color, or a number read as gray). |
| `gradient_or_color` | A color, or a gradient. |
| `gravity` | A number (a pull along the vertical axis) or a vector. Always in world space: a rotated effect still falls down. |
| `palette` | {name: color literal}. Names are used as "$name". |
| `assets` | {name: file path}, or {name: {path, kind, tiles, srgb, filter}}. |
| `glow_scale` | {intensity, strength, bloom, threshold}: multipliers on the effect's glow. |
| `path_points` | [[t, position], ...], t 0..1 over the layer's life. |
| `ease` | One of the eases. |
| `any` | Any JSON value. |
| `motion` | {asset, offset}: the motion file the effect follows (see Motion). |
| `anchors` | {name: track} or {name: [first track, second track]}: names for points of the motion file. A two-point anchor is a blade: a trail on it is a ribbon from the first point to the second. {name: group} names a group of the motion file. |
| `anchor` | An anchor name from the effect's anchors, or a track name of its motion file (a one-point anchor). A burst's emit_anchor also takes a group of the motion file (many points). |
| `position_or_anchor` | A position, or a name: a point of the effect's points (see point), or an anchor (see anchor), whose first point it rides on. |
| `point` | The name of one of the effect's points, or an anchor name (see anchor). A point sits where the spec's points put it until the game moves it with set_point or bind_point. |
| `points` | {name: position}: named places the effect's layers share, in the effect's space ([x, y] pixels in 2D, [x, y, z] meters in 3D). Constants: a game moves them. |
| `span` | An object with the fields of the Span section: the segment between two points a layer is placed on. |
| `sustain` | An object with the fields of the Sustain section: the loop between an effect's intro and its outro. |
| `enum_list` | A list of options, each one of those listed. |
| `direction` | An object with the fields of the Direction section: what an agent builds for the style, in words. |
| `style_rules` | An object with the fields of the Style Rules section: what the validator checks in an effect played with the style. |
| `roles` | {role: rule}: each key a role from the Roles section, each value an object with the fields of the Role Rule section. |
| `role_rule` | An object with the fields of the Role Rule section. |
| `passes` | A list of shader passes, each {"pass": "<name>", ...its fields} from the Passes section, applied in order to every material. |
| `kit` | An object with the fields of the Kit section: the style's own kit textures. |
| `kit_texture` | A path to an image (relative to the style file), or {path, tiles, srgb, filter} like an asset entry. |

## Eases

Used by: `paths.arc.ease`, `paths.points.ease`.

`linear`, `in`, `out`, `in_out`, `hold`, `expo_in`, `expo_out`, `back_out`

## Built-in palette

| name | color |
|---|---|
| `$core` | `#ffffff` |
| `$primary` | `#ffb347` |
| `$secondary` | `#ff5a1f` |
| `$accent` | `#fff1a8` |
| `$dark` | `#2a0d05` |

## Effect

| field | type | default | range | notes |
|---|---|---|---|---|
| `format` | string |  |  | "maneki-vfx/0". |
| `name` | string |  |  | A short name for the effect. |
| `space` | enum: `2d`, `3d` | **required** |  | 2D effects use pixels and canvas shaders; 3D effects use meters and spatial shaders. |
| `duration` | number | **required** | 0.01..60 | Seconds on the effect's clock, not counting hit-stop holds. Particles born before the end live out their lifetime: a one-shot effect plays until the last one is gone. |
| `loop` | bool | `false` |  | Ambient effects loop. Curves wrap; scrolling and continuous particles keep running. For a loop that fades in and out (a campfire that is lit and put out), use sustain instead. |
| `sustain` | sustain (see [Sustain](#sustain)) |  |  | A loop inside a one-shot effect: {"start": 1.2, "end": 2.4} on the effect's clock. The effect plays its intro from 0, and on reaching end goes back to start for as long as the game holds it; player.release() lets it play on from end through the outro, and it frees itself as a one-shot does. A held beam, a crater that burns until released, a fire that is lit and put out. Not with loop. |
| `style` | string |  |  | Path to a style profile, relative to the spec, or a built-in name (anime, toon, realistic, dark_fantasy, cyberpunk, pixel_art, ink, painterly, flipbook_drawn, hologram, retro_3d, storybook). |
| `palette` | palette |  |  | The effect's own colors by name: core, primary, secondary, accent, dark, plus any others. A style grades them or replaces them. |
| `assets` | assets |  |  | name -> file path relative to the spec (or res://). Textures, meshes. |
| `glow` | glow (see [Glow](#glow)) |  |  | The HDR glow the effect expects: intensity, strength, bloom, threshold. |
| `events` | events (see [Events](#events)) |  |  | Timed gameplay beats: hit_stop, shake, cue. |
| `preview` | preview (see [Preview](#preview)) |  |  | How the previewer and the render command frame the effect. It changes nothing in a game. |
| `layers` | layers (see [Layer types](#layer-types)) | **required** |  | Drawn in order. |
| `motion` | motion (see [Motion](#motion)) |  |  | The motion file the effect follows: named points baked through one clip of a rigged model (tools/bake_motion.gd). In a game, place the effect at the model's root as it stands when the clip starts, and start it when the clip reaches motion.offset. bind_skeleton switches it to the live skeleton. |
| `anchors` | anchors |  |  | Names for the motion's points that layers use: a trail's path {"type": "anchor"} and a layer's follow. Without a motion or a live binding an anchor sits at the effect's origin. |
| `points` | points |  |  | Named places the layers share: {"from": [0, 1, 0], "to": [6, 1, 0]}. A beam's from and to, a layer's follow, and a layer's span name them, so a game aims or shortens the whole effect by moving one point: player.set_point("to", world position) or player.bind_point("to", node). Declare every place two or more layers share here, not as the same numbers in each layer. |

## Preview

Used by: `effect.preview`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `extent` | number |  | >= 0.01 | How far the effect reaches from its origin: meters in 3D (default 2), pixels in 2D (default 300). The camera frames this. |
| `ground` | number | `-1` |  | 3D: the ground's height relative to the effect's origin. -1 puts the origin at chest height. |
| `center` | position | `0` |  | The point the camera looks at, relative to the effect's origin. |
| `background` | color | `"#0d0e13"` |  |  |
| `model` | asset |  |  | 3D only. A rigged model (.glb, .gltf or an imported scene) drawn at the effect's origin, its clip (the motion's) posed at the motion's offset plus effect time on every frame. Set ground to 0 for a model standing on its origin. |
| `model_hide` | any |  |  | 3D only. Names of the model's nodes to hide in the preview: props it holds in other clips (a pack's character often carries every weapon). |
| `live` | bool | `false` |  | Preview the effect the way a game plays it bound to a skeleton: the motion file is recorded frame by frame at 60 fps through the live path instead of read baked. |
| `loops` | int | `2` | 1..8 | An effect with sustain: how many times the sheet and the previewer play the loop between the intro and the outro, as a game holding it that long would. 1 plays the effect straight through. |

## Glow

Used by: `effect.glow`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `intensity` | number | `0.9` | 0..8 |  |
| `strength` | number | `1` | 0..2 |  |
| `bloom` | number | `0.08` | 0..1 |  |
| `threshold` | number | `1` | 0..8 | Brightness above which a pixel glows. Colors times emission above this value bloom. |

## Events

Every event has a "type" naming its kind and an "at" time on the effect's clock. Used by: `effect.events`.

### hit_stop

Holds the whole effect on one frame. The game hears the hit_stop signal and can freeze gameplay for the same time.

| field | type | default | range | notes |
|---|---|---|---|---|
| `at` | number | **required** | >= 0 |  |
| `duration` | number | `0.06` | 0..1 |  |

### shake

Camera shake that decays. The preview and the render move their own camera; a game hears the shake signal.

| field | type | default | range | notes |
|---|---|---|---|---|
| `at` | number | **required** | >= 0 |  |
| `duration` | number | `0.25` | 0..5 |  |
| `amplitude` | number | `0.3` (2D: `12`) | >= 0 | Meters in 3D, pixels in 2D. |
| `frequency` | number | `28` | 1..120 |  |

### cue

A named moment for gameplay code or sound. Emitted as the cue signal.

| field | type | default | range | notes |
|---|---|---|---|---|
| `at` | number | **required** | >= 0 |  |
| `name` | string | **required** |  |  |

## Layer common fields

| field | type | default | range | notes |
|---|---|---|---|---|
| `type` | string | **required** |  |  |
| `id` | string |  |  | A name for error messages and for a game to find the layer. |
| `start` | number | `0` | >= 0 | Seconds on the effect's clock. |
| `life` | number |  | >= 0 | Seconds. Default: until the effect ends. For a burst it is the emission window (0 = all at once). |
| `position` | position | `0` |  |  |
| `rotation` | rotation | `0` |  |  |
| `scale` | scale | `1` |  |  |
| `opacity` | value | `1` | >= 0 |  |
| `enabled` | bool | `true` |  |  |
| `follow` | point |  |  | The layer's origin rides on this point of the effect's points, or on this anchor (its first point); position offsets it from there. An impact on a beam's far end ("to"), an aura on a hand, a glow on a blade. A burst's particles ride along too. |
| `span` | span (see [Span](#span)) |  |  | Places the layer on the segment between two points (see the Span section): at a part of the way along, turned along it, and stretched to its length if asked. A sheath or a coil along a beam, dust laid along it, a head that travels from one end to the other. Not with follow. |
| `role` | enum: `core`, `glow`, `smoke`, `sparks`, `debris`, `flash`, `distortion`, `ground`, `ambient`, `trail`, `light` |  |  | What the layer is in the effect, so a style can treat it (see the Roles section). Left out, it is inferred from the type and blend, and the validator says which. |

## Layer types

Every layer has a "type" naming its kind. Layers draw in list order. Every layer also takes the [layer common fields](#layer-common-fields). Used by: `effect.layers`.

### mesh_shell

A simple mesh (arc, ring, disc, cylinder, cone, sphere) whose material carries the look. The main body of slashes, shockwaves, shields and pillars.

| field | type | default | range | notes |
|---|---|---|---|---|
| `mesh` | mesh (see [Meshes](#meshes)) | **required** |  |  |
| `material` | material (see [Material](#material)) | **required** |  |  |

### sprite

A flat quad with a material. It faces the camera in 3D unless billboard is false. Glows, flares, smears, procedural shapes.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | value2 | `1` (2D: `120`) |  | Meters in 3D, pixels in 2D. |
| `billboard` | bool | `true` |  | 3D only. |
| `material` | material (see [Material](#material)) | **required** |  |  |
| `plane` | enum: `xy`, `xz` | `"xy"` |  | 3D only. With billboard false: xy stands the quad up facing +Z; xz lays it flat like the arc, ring and disc meshes. |

### burst

Particles. Their motion is a closed formula of time (launch speed, drag, gravity), so any frame can be shown directly and every engine plays them the same.

| field | type | default | range | notes |
|---|---|---|---|---|
| `count` | int | `24` | 1..4000 | Particles in a one-shot burst. Ignored when rate is set. |
| `rate` | number | `0` | 0..2000 | Particles per second, emitted through the layer's life (in a looping effect: all the time). 0 = a one-shot burst. |
| `prewarm` | bool | `false` |  | With rate: start as if it had been running. For ambient loops. |
| `lifetime` | range | `[0.3, 0.6]` | 0.01..60 | How long each particle lives, in seconds: each picks a value between the two. |
| `speed` | range | `[2, 5]` (2D: `[120, 320]`) |  | Launch speed. Meters per second in 3D, pixels per second in 2D. |
| `direction` | vec3 | `[0, 1, 0]` |  | The cone's axis. In 2D only x and y count and +y is down the screen. |
| `spread` | number | `1` | 0..1 | 0 = a line along direction, 0.5 = a half sphere, 1 = every direction. |
| `gravity` | gravity | `0` |  | A number pulls along the vertical axis (negative = falls in 3D; positive = falls in 2D), or a vector. World space: turning the layer or the effect does not turn gravity. |
| `drag` | number | `0` | 0..40 | How fast launch speed dies. 3-8 gives the fast-then-hang motion of sparks. |
| `emit_shape` | enum: `point`, `sphere`, `ring`, `box`, `volume`, `anchor` | `"point"` |  | volume fills a box (3D) or the viewport (2D) around the camera: see follow_camera. anchor: each particle is born where emit_anchor is at its birth and stays in the effect (or, live, in the world) while the anchor moves on: sparks left behind a blade, an aura off a body. |
| `emit_size` | vec3 | `[0, 0, 0]` |  | Radius for sphere and ring (x), half extents for box and volume. A 2D volume axis left at 0 takes the viewport's half size. anchor: x scatters each birth within that radius of the anchor's point. |
| `emit_angle` | number | `360` | 1..360 | ring: the part of the circle that emits, in degrees, centered like an arc mesh (on -Z in 3D, on +X in 2D). |
| `emit_sweep` | bool | `false` |  | ring: births travel along the ring through the layer's life instead of landing at random, so sparks leave a blade as it passes. |
| `size` | range | `[0.05, 0.12]` (2D: `[5, 12]`) | >= 0 | Meters in 3D, pixels in 2D. |
| `size_over_life` | curve01 | `[[0, 1], [1, 0]]` |  |  |
| `color` | gradient_or_color | `[[0, "$core"], [0.3, "$primary"], [1, "$secondary"]]` |  | A color, or a gradient across the particle's life. |
| `alpha_over_life` | curve01 | `[[0, 1], [0.7, 1], [1, 0]]` |  |  |
| `emission` | value | `2` | >= 0 | Multiplies the color. A curve runs over the emission window, or over the longest lifetime in a one-shot burst. |
| `shape` | enum: `dot`, `spark`, `diamond`, `ring`, `smoke`, `texture` | `"dot"` |  |  |
| `texture` | asset |  |  | For shape texture. |
| `radial` | number | `0` | 0..1 | With an emit_shape: 1 launches each particle straight out from the emitter's center, 0 keeps the cone. |
| `stretch` | number | `0` | 0..4 | Motion blur: each particle is drawn as long as the distance it covers in this many seconds. Sparks use 0.02-0.06. |
| `spin` | range | `[0, 0]` |  | Degrees per second. |
| `turbulence` | number | `0` | >= 0 | Sideways wander, in the layer's distance unit. |
| `flicker` | number | `0` | 0..1 |  |
| `blend` | enum: `add`, `mix` | `"add"` |  |  |
| `backing` | number | `0` | 0..1 | With blend add: how much each particle darkens what is behind it, by its own alpha, before adding its light, so colored sparks stay colored over a bright sky (see the material's backing). 0 is pure add. |
| `keep_hue` | bool | `false` |  | Keeps a particle color brighter than white on its own hue instead of clipping toward white (see the material's keep_hue). |
| `seed` | int | `1` |  |  |
| `orient` | enum: `camera`, `velocity`, `flat`, `tumble` | `"camera"` |  | How each particle is turned. camera: faces the camera, spin rolls it. velocity: its length (x) lies along its motion. flat (3D): lies on the ground, or the layer's XZ plane without one, spin turning it there. tumble: turns in 3D around its own random axis at spin degrees a second (in 2D a card flipping over). stretch works with camera and velocity only. A mesh with camera keeps its own axes. |
| `aspect` | range | `[1, 1]` | 0.01..100 | Each particle's length over its width: its quad is size across and size x aspect along x (along its motion with orient velocity). 4 is a streak, 0.5 a wide sliver. |
| `color_random` | gradient_or_color |  |  | Each particle picks one color from this ramp at random, keeps it all its life, and multiplies color by it. Set color to "#ffffff" to show the pick alone: autumn leaves, mixed coins. |
| `mesh` | mesh (see [Meshes](#meshes)) |  |  | Draws each particle as this mesh (a built-in shape or a mesh asset), scaled by size, instead of a quad. shape is ignored then, except texture, which is sampled at the mesh's UVs. |
| `shade` | number | `0` | 0..1 | Darkens a mesh or a turned card (orient tumble or flat) where it faces away from the camera, so it reads as solid and glints as it turns. 0.5 is a good start. |
| `tiles` | vec2 | `[1, 1]` | 1..64 | shape texture as a flipbook: columns and rows of frames in the texture, read left to right, top to bottom. |
| `frames` | int | `0` | 0..4096 | Flipbook: how many frames are used, from the first tile. 0 = every tile. |
| `fps` | number | `0` | 0..120 | Flipbook: frames a second, looping. 0 plays the frames once across the particle's life. |
| `random_frame` | bool | `false` |  | Flipbook: each particle starts on a random frame. |
| `orbit` | range | `[0, 0]` |  | Degrees a second each particle circles the emitter's center, around orbit_axis (in 2D around the screen's normal, positive clockwise on screen). Vortices, auras, charge-ups. |
| `orbit_axis` | vec3 | `[0, 1, 0]` |  | 3D only. The axis orbit turns around, through the emitter's center. |
| `attract` | number | `0` | 0..1 | Pulls each particle to attract_to over its life: 1 arrives exactly at the end of its life, 0.5 gets halfway. Charge-ups, absorbs, heals that gather. |
| `attract_to` | vec3 | `[0, 0, 0]` |  | Where attract pulls to, relative to the emitter's center, in the layer's units. |
| `attract_power` | number | `2` | 0.1..8 | How the pull grows over the particle's life: 1 steady, 2 slow then fast (sucked in), 0.5 fast then slow. |
| `sway` | number | `0` | >= 0 | Side-to-side drift, in the layer's distance unit: leaves, petals, snow. In 3D each particle sways along its own horizontal direction, in 2D along x. With orient tumble the particle also rocks, tilting the way it swings. |
| `sway_rate` | range | `[0.5, 1.2]` | 0..20 | Swings a second. |
| `follow_camera` | bool | `true` |  | emit_shape volume: the box moves with the camera, and a particle that leaves it comes back on the far side (fading near the faces), so rain and snow fill the view wherever the camera is. With a ground the box follows only sideways. false keeps the box around the emitter, still wrapping. |
| `volume_ahead` | number | `0` | >= 0 | 3D only. emit_shape volume with follow_camera: moves the box this far ahead of the camera, along where it looks, so fewer particles are spent behind it. |
| `volume_fade` | number | `0.15` | 0..0.5 | emit_shape volume: the part of the box, inward from each face particles wrap across, over which they fade, so wrapping never pops. |
| `ground` | number |  |  | A ground at this height in the effect's space (3D: meters, up is +y; 2D: pixels down the screen, the ground below the effect). A particle that reaches it does what on_ground says; nothing sinks through it. Left out: no ground. |
| `on_ground` | enum: `die`, `stick`, `bounce` | `"die"` |  | die: gone where it lands. stick: stays where it landed until its lifetime ends. bounce: bounces (bounce, friction) until it rests, which needs drag 0. |
| `bounce` | number | `0.4` | 0..0.95 | on_ground bounce: the share of its speed into the ground a particle keeps at each bounce. |
| `friction` | number | `0.3` | 0..1 | on_ground bounce: the share of its speed along the ground a particle loses at each bounce. |
| `parent` | string |  |  | Makes this burst a child: the id of an earlier burst in the effect. count is then particles per parent particle, born where and when it lands (spawn_on land) or dies (death). A child takes its parent's start, life and place; its own position offsets it. Splashes, ripples, fireworks. |
| `spawn_on` | enum: `land`, `death` | `"land"` |  | With parent: land is the parent particle's first touch of its ground; death the end of its life, or where it lands with on_ground die. |
| `inherit_velocity` | number | `0` | 0..1 | With parent: the share of the parent particle's velocity at that moment the children add to their own launch. With emit_shape anchor: the share of the anchor's velocity at each particle's birth added to its launch, so sparks fly on along a swing. |
| `leave_behind` | bool | `false` |  | With a position curve: each particle stays where the emitter was when it was born instead of moving with the layer, so an emitter that travels leaves a wake (sparks behind a missile, dust behind a dash). Each particle's birth place is read from the position curve at its birth, so any frame is still exact. In a one-shot effect only; not with follow, span, parent or an anchor emitter, and a rotation or scale curve on the layer still turns the whole wake. |
| `ribbon` | number | `0` | 0..4 | Draws each particle as a ribbon along the last this-many seconds of its own path, as wide as the particle, fading to its tail. 0 = no ribbon. Not with mesh. |
| `ribbon_segments` | int | `8` | 2..32 | Joints along each ribbon. |
| `emit_anchor` | anchor |  |  | emit_shape anchor: the anchor, track or group particles are born on. A two-point anchor puts each between its points (emit_along); a group (tools/bake_motion.gd --surface) on one of its points at random. |
| `emit_along` | range | `[0, 1]` | 0..1 | emit_shape anchor on a two-point anchor: where between its first point (0) and its second (1) each particle is born. [0.6, 1] keeps to a blade's outer part. |

### trail

A ribbon that follows a moving point: a weapon tip, a projectile, a spiral. The point's path is part of the spec.

| field | type | default | range | notes |
|---|---|---|---|---|
| `path` | path (see [Paths](#paths)) | **required** |  |  |
| `length` | number | `0.12` | 0.005..10 | Seconds of path the ribbon covers behind the head. |
| `width` | value | `0.2` (2D: `18`) | >= 0 | Meters in 3D, pixels in 2D. |
| `width_along` | curve01 | `[[0, 1], [1, 0]]` |  | Width from the head (0) to the tail (1). |
| `segments` | int | `24` | 2..128 |  |
| `facing` | enum: `camera`, `plane` | `"camera"` |  | 3D only. plane lays the ribbon flat in an arc path's plane. |
| `material` | material (see [Material](#material)) | **required** |  |  |

### screen_flash

A full-screen beat of one to a few frames: a flash, an invert, a two-tone impact frame or a chromatic split, drawn over everything; or a dim, drawn behind the effect so the effect stands out. Pair it with a hit_stop and a shake event.

| field | type | default | range | notes |
|---|---|---|---|---|
| `mode` | enum: `flash`, `invert`, `impact`, `chroma`, `dim` | `"flash"` |  |  |
| `amount` | value | `1` | 0..1 |  |
| `color` | color | `"$core"` |  | flash: the color added. impact: the light tone. |
| `color_dark` | color | `"#000000"` |  | impact: the dark tone. dim: the color the scene behind the effect darkens toward. |
| `threshold` | number | `0.35` | 0..1 | impact: the brightness that splits light from dark. |
| `lines` | number | `0` | 0..1 | impact: strength of radial speed lines around the effect. |
| `offset` | number | `0.012` | 0..0.2 | chroma: the split, as a fraction of the screen. |

### distortion

Bends what is behind it: shockwave rings, heat haze. The material's alpha is the strength of the bend at each point.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | value2 | `2` (2D: `240`) |  | Meters in 3D, pixels in 2D. |
| `amount` | value | `0.03` | 0..0.5 | The bend, as a fraction of the screen. |
| `mode` | enum: `radial`, `wobble` | `"radial"` |  | radial pushes away from the center; wobble pushes by the strength's own slope (haze). |
| `billboard` | bool | `true` |  | 3D only. |
| `material` | material (see [Material](#material)) | **required** |  |  |
| `plane` | enum: `xy`, `xz` | `"xy"` |  | 3D only. With billboard false: xy stands the quad up facing +Z; xz lays it flat like the arc, ring and disc meshes. |

### beam

A ribbon from one point to another: lightning, lasers, tethers, chain lightning. u runs along it from from (0) to to (1), v across. It faces the camera in 3D. Several beams stacked on the same ends name the effect's points, so a game moves them all at once with player.set_point("to", world position).

| field | type | default | range | notes |
|---|---|---|---|---|
| `from` | position_or_anchor | `0` |  | Where the beam starts: a point of the effect's points ("from"), which every layer on it shares and the game moves; an anchor name, and the end rides on that anchor's first point, baked or live; or a position in the layer's space. player.set_point(layer id, "from", world position) moves this one beam's end alone. |
| `to` | position_or_anchor | `[0, 2, 0]` (2D: `[200, 0]`) |  | Where the beam ends: a point name, an anchor name, or a position (meters in 3D, pixels in 2D), like from. |
| `shape` | enum: `straight`, `sag`, `jagged` | `"straight"` |  | straight; sag droops in the middle like a rope or a tether; jagged is lightning (midpoint displacement), with a new shape strike_rate times a second. |
| `width` | value | `0.15` (2D: `14`) | >= 0 | Meters in 3D, pixels in 2D. |
| `width_along` | curve01 | `[[0, 1], [1, 1]]` |  | Width from from (0) to to (1). |
| `segments` | int | `32` | 1..256 | straight and sag: segments along the beam. A jagged beam has 2^detail. |
| `sag` | value | `0.5` (2D: `40`) |  | sag: how far the middle droops, downward in world space. Meters in 3D, pixels in 2D. |
| `jitter` | value | `0.15` | >= 0 | jagged: the largest sideways step, as a part of the beam's length. |
| `detail` | int | `5` | 1..8 | jagged: levels of midpoint displacement; the beam has 2^detail segments. |
| `roughness` | number | `0.55` | 0..1 | jagged: each level's step as a part of the level before. Low is smooth, high is crackly. |
| `strike_rate` | number | `12` | 0..120 | jagged: new shapes per second (it re-seeds on floor(time x strike_rate)). 0 keeps one shape. |
| `branches` | int | `0` | 0..16 | jagged: forks off the beam. Each starts at a point of the beam, takes its u from there and thins toward its tip. |
| `branch_length` | number | `0.35` | 0.01..1 | jagged: a fork's length as a part of the beam's. |
| `branch_angle` | number | `35` | 0..90 | jagged: the most a fork turns away from the beam, in degrees. |
| `branch_width` | number | `0.5` | 0..1 | jagged: a fork's width as a part of the beam's. |
| `seed` | int | `1` |  |  |
| `material` | material (see [Material](#material)) | **required** |  |  |

### light

A point light that lights the scene around the effect: a torch's pool of light, a muzzle flash on the walls. An OmniLight3D in 3D, a PointLight2D in 2D. It lights the game's own lit surfaces (the render shows it on the ground), not the effect's other layers, which glow by emission.

| field | type | default | range | notes |
|---|---|---|---|---|
| `color` | color_value | `"$primary"` |  | A color, or a color curve over the layer's life. |
| `energy` | value | `2` | >= 0 | Brightness. Multiplied by opacity and the style's emission_scale. |
| `range` | value | `4` (2D: `300`) | >= 0.01 | How far it reaches. Meters in 3D, pixels in 2D. |
| `flicker` | number | `0` | 0..1 | How far energy dips at random: 0 steady, 0.3 a torch, 0.7 a guttering flame. A function of time, so it scrubs. |
| `flicker_rate` | number | `10` | 0.1..60 | Flicker changes per second. |
| `attenuation` | number | `1` | 0.01..8 | 3D only. How fast it falls off toward its range: 1 is natural, 2 and up hug the source. |
| `shadows` | bool | `false` |  | Casts shadows. Costly; off is the usual choice for an effect. |
| `seed` | int | `1` |  | Lights with different seeds flicker out of step. |

### screen

A material drawn over the whole screen in screen UVs: rain sheets, speed lines, a pulse at the screen's edges, a tint. u runs left to right, v top to bottom. Drawn over the scene and the effect, under screen flashes. Its material is a 2D one in either space (no depth_fade).

| field | type | default | range | notes |
|---|---|---|---|---|
| `material` | material (see [Material](#material)) | **required** |  |  |
| `origin` | enum: `screen`, `effect` | `"screen"` |  | effect moves the UVs so (0.5, 0.5) sits on the effect's origin on screen: speed lines and pulses centered on a hit. |
| `square` | bool | `false` |  | Stretches u by the screen's aspect around the origin, so a circle stays round and a line keeps its angle; u then runs past 0..1 at the sides of a wide screen. |

### decal

3D only. A material projected down onto whatever is under it: the ground, a slope, a character. Scorch marks, glowing runes, a magic circle, the glow of a crater. It reads this frame's depth, so it lands on the game's opaque surfaces, not on the effect's other layers. u runs along x and v along z, as on a sprite laid flat.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | value3 | `[2, 1, 2]` | >= 0 | The box it projects in, meters: x and z are the footprint, y how far it reaches above and below its origin, all told. |
| `fade` | number | `0.3` | 0..1 | How softly it fades toward the box's top and bottom, as a part of its height. |
| `normal_fade` | number | `0.5` | 0..1 | Fades it on surfaces turned away from the box's y axis: 0 paints walls as much as floors, 1 only flat floors. |
| `material` | material (see [Material](#material)) | **required** |  |  |

## Material

Used by: `layers.mesh_shell.material`, `layers.sprite.material`, `layers.trail.material`, `layers.distortion.material`, `layers.beam.material`, `layers.screen.material`, `layers.decal.material`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `nodes` | nodes (see [Shader nodes](#shader-nodes)) | `[]` |  | Shader nodes, in order. A node may read only nodes above it. |
| `color` | color_input | `"$primary"` |  | A color (or a curve of colors), or the id of a node that outputs color. |
| `alpha` | input |  |  | A node id or a value. Default: the last node that outputs a number, or 1 when no node does. |
| `emission` | value | `1` | >= 0 | Multiplies the color. Above the glow threshold it blooms. |
| `blend` | enum: `add`, `mix` | `"add"` |  |  |
| `backing` | number | `0` | 0..1 | With blend add: how much the layer darkens what is behind it, by its own alpha, before it adds its light (1 replaces the background under its solid parts, 0.5 halves it). Over a dark background it changes nothing; over a bright sky or snow it keeps a glowing colored shape from washing out to white, where pure add can only brighten and every channel clips. Use 0.6 to 1 on the colored layers of a glow and leave the white core at 0. |
| `keep_hue` | bool | `false` |  | Keeps a color brighter than white on its own hue: the color times emission is scaled down until its brightest channel is 1, so [3, 1.2, 0.3] draws as the orange [1, 0.4, 0.1] instead of clipping to yellow-white. The layer then adds no bloom of its own; let a white core carry the glow. |
| `depth_test` | bool | `true` |  | 3D only. |

## Meshes

A mesh is a name ("arc_140", "ring", "cone", an asset name) or an object with a "shape". Used by: `layers.mesh_shell.mesh`, `layers.burst.mesh`.

### arc

A flat band along part of a circle. It lies in the XZ plane in 3D. u runs along the arc, v from the inner edge (0) to the outer (1). "arc_180" is short for an arc of 180 degrees.

| field | type | default | range | notes |
|---|---|---|---|---|
| `angle` | number | `180` | 1..360 |  |
| `inner` | number | `0.6` (2D: `60`) | >= 0 |  |
| `outer` | number | `1` (2D: `100`) | >= 0.001 |  |
| `bow` | number | `0` |  | 3D only. Lifts the outer edge, making a shallow cone. |
| `taper` | number | `0` | 0..1 | Narrows the band toward both ends. |
| `segments` | int | `48` | 3..256 |  |

### ring

A full arc.

| field | type | default | range | notes |
|---|---|---|---|---|
| `inner` | number | `0.6` (2D: `60`) | >= 0 |  |
| `outer` | number | `1` (2D: `100`) | >= 0.001 |  |
| `bow` | number | `0` |  | 3D only. |
| `segments` | int | `64` | 3..256 |  |

### disc

A filled circle. u runs around it, v from the center (0) to the rim (1).

| field | type | default | range | notes |
|---|---|---|---|---|
| `radius` | number | `1` (2D: `100`) | >= 0.001 |  |
| `segments` | int | `48` | 3..256 |  |

### quad

A flat rectangle with plain UVs. It lies in the XZ plane in 3D.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | vec2 | `[1, 1]` (2D: `[100, 100]`) |  |  |

### cylinder

3D only. An open tube around the Y axis. u runs around it, v from the bottom (0) to the top (1). "cone" is short for a cylinder with radius_top 0.

| field | type | default | range | notes |
|---|---|---|---|---|
| `radius_bottom` | number | `1` | >= 0 |  |
| `radius_top` | number | `1` | >= 0 |  |
| `height` | number | `2` | >= 0.001 |  |
| `segments` | int | `48` | 3..256 |  |

### sphere

3D only. A sphere. u runs around the Y axis, v from the bottom (0) to the top (1).

| field | type | default | range | notes |
|---|---|---|---|---|
| `radius` | number | `1` | >= 0.001 |  |
| `segments` | int | `32` | 4..128 |  |

### strip

A ribbon laid along a path: a waterfall, a river, a road of light. u runs along the path, v across it from one edge (0) to the other (1).

| field | type | default | range | notes |
|---|---|---|---|---|
| `path` | path (see [Paths](#paths)) | **required** |  | The center line: an arc, or points whose t (0..1) is the u of that point. The path's ease is not used. |
| `width` | number | `1` (2D: `100`) | >= 0 | Meters in 3D, pixels in 2D. |
| `width_along` | curve01 | `[[0, 1], [1, 1]]` |  | Width from the strip's start (0) to its end (1). |
| `normal` | vec3 | `[0, 1, 0]` |  | 3D only. The width lies across the path and square to this direction: [0, 1, 0] keeps it level, so a river lies flat and a waterfall's width stays horizontal as it falls. |
| `tile` | number | `0` | >= 0 | Meters (pixels in 2D) of strip per unit of u, so a long strip repeats its noise or texture at one scale; 0 runs u 0..1 over the whole strip. |
| `segments` | int | `48` | 2..512 |  |

### asset

The user's own mesh, from the assets.

| field | type | default | range | notes |
|---|---|---|---|---|
| `asset` | asset | **required** |  |  |

## Paths

A trail's path is an object with a "type" naming its kind. Used by: `layers.trail.path`, `meshes.strip.path`.

### arc

The point swings around a center.

| field | type | default | range | notes |
|---|---|---|---|---|
| `center` | position | `0` |  |  |
| `radius` | value | `1` (2D: `100`) |  |  |
| `from` | number | `-90` |  | Degrees. |
| `to` | number | `90` |  | Degrees. |
| `axis` | enum: `x`, `y`, `z` | `"y"` |  | 3D only. The axis the point swings around. |
| `rise` | value | `0` |  | Offset along the axis as the point travels (3D). |
| `ease` | ease (see [Eases](#eases)) | `"out"` |  |  |

### points

The point passes through keyed positions on a smooth curve.

| field | type | default | range | notes |
|---|---|---|---|---|
| `points` | path_points | **required** |  | [[t, position], ...], t 0..1 over the layer's life. |
| `ease` | ease (see [Eases](#eases)) | `"linear"` |  |  |

### anchor

The point is an anchor of the effect's motion: a weapon on a swinging arm. On a two-point anchor the trail is a ribbon from the first point (v = 0) to the second (v = 1), and width, width_along and facing do not apply; on a one-point anchor it keeps them. The ribbon starts at the layer's start.

| field | type | default | range | notes |
|---|---|---|---|---|
| `anchor` | anchor | **required** |  | An anchor name, or a track of the motion file. |

## Motion

Used by: `effect.motion`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `asset` | asset | **required** |  | A motion file (.motion.json) from the spec's assets or the project's assets.json. |
| `offset` | number | `0` | >= 0 | The clip time, in seconds, at effect time 0. Anchors read the clip at offset plus effect time; a hit-stop holds them with the effect. |

## Sustain

Used by: `effect.sustain`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `start` | number | **required** | >= 0 | Where the loop starts, in seconds on the effect's clock. Before it is the intro. |
| `end` | number | **required** | >= 0 | Where the loop ends: on reaching it a held effect goes back to start. After it is the outro, up to duration. Make what is on screen at end match what is on screen at start: curves keyed on a layer's life wrap here, while scrolling, flicker, strikes and particle streams keep counting, so only curves need care (the Loops lint names any that jump). release() takes effect at the next end, so a short loop answers a release sooner. |

## Span

Used by: `layer_common.span`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `from` | point | **required** |  | The segment's first end: a point name (or an anchor name). |
| `to` | point | **required** |  | The segment's other end. |
| `at` | value | `0` |  | Where along the segment the layer's origin sits: 0 at from, 1 at to, 0.5 halfway. A curve over the layer's life moves it along: a head that travels out to the target. |
| `align` | bool | `true` |  | Turns the layer so its +x runs from from to to (in 3D its +y stays as close to up as it can). The layer's own position and rotation then apply in that frame: position [0, 0.2, 0] lifts it off the line. false keeps the layer's own axes. |
| `stretch` | bool | `false` |  | Scales the layer's x by the segment's length, so a layer built one unit long along +x (from x 0 to 1) runs the whole segment and follows it when the game moves a point. On a burst it stretches the emitter instead (emit_size x times the length) and leaves the particles' size, speed and gravity alone. |

## Shader nodes

Every node has an "op" naming its kind and an optional "id": lowercase letters, digits and _, starting with a letter, up to 32 characters, not uv, life or time. A node without an id is named n<index>. Used by: `material.nodes`.

### noise

Soft cloudy noise, 0..1. Tiles when scale is whole numbers. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `scale` | value2 | `[4, 4]` |  |  |
| `speed` | vec2 | `[0, 0]` |  | Scroll, in cells per second: speed x time is added after scale, so at scale 4 a speed of 1 moves the noise a quarter of the UVs each second. |
| `octaves` | int | `3` | 1..5 |  |
| `seed` | number | `0` |  |  |

### voronoi

Cell noise: 0 at each cell's point, rising toward the cell walls. Cracks, energy, caustics. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `scale` | value2 | `[5, 5]` |  |  |
| `speed` | vec2 | `[0, 0]` |  | Scroll, in cells per second: speed x time is added after scale, so at scale 5 a speed of 1 moves the cells a fifth of the UVs each second. |
| `jitter` | number | `1` | 0..1 |  |
| `seed` | number | `0` |  |  |

### texture

Samples one of the assets. Output: color when channel is rgba, otherwise a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `texture` | asset | **required** |  |  |
| `channel` | enum: `r`, `g`, `b`, `a`, `luma`, `rgba` | `"r"` |  | rgba outputs color; the others output one number. |

### scroll

Moves UVs over time. With a texture it samples the texture at the moving UVs; without one it outputs the UVs for another node. Output: with a texture: as by_channel; without: UVs.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `texture` | asset |  |  |  |
| `speed` | vec2 | `[1, 0]` |  | UVs per second. |
| `scale` | vec2 | `[1, 1]` |  |  |
| `channel` | enum: `r`, `g`, `b`, `a`, `luma`, `rgba` | `"r"` |  |  |

### uv_transform

Scales, offsets and rotates UVs around a pivot. Output: UVs.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `scale` | value2 | `[1, 1]` |  |  |
| `offset` | value2 | `[0, 0]` |  |  |
| `rotate` | value | `0` |  | Degrees. |
| `pivot` | vec2 | `[0.5, 0.5]` |  |  |

### polar

Turns UVs into (angle, radius): x runs 0..1 around the center, y is 0 at the center and 1 at the quad's edge. Feed it to noise for radial streaks. Output: UVs.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `center` | vec2 | `[0.5, 0.5]` |  |  |
| `radial_scale` | number | `1` |  |  |
| `angular_scale` | number | `1` |  |  |

### distort

Pushes UVs by another node's output, to warp what is sampled next. Output: UVs.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `by` | input | **required** |  |  |
| `amount` | value | `0.1` |  |  |

### combine

Builds UVs from two numbers: x and y. Use it to feed any two inputs to a node that wants UVs. Output: UVs.

| param | type | default | range | notes |
|---|---|---|---|---|
| `x` | input | **required** |  |  |
| `y` | input | **required** |  |  |

### erode

Dissolves: a 0..1 mask of where the input is above a rising threshold, smoothstep(amount, amount + softness, in): 0 at or under amount, 1 from amount + softness up. It does not pass the input through; multiply by the input to keep its shading. At amount 0 everything above 0 shows (fading in over softness); at 1 nothing does. The style's edge hardness sharpens softness. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `in` | input | **required** |  |  |
| `amount` | value | `0.5` | 0..1 |  |
| `softness` | value | `0.1` | 0..1 |  |

### mask

A band along one axis with feathered ends, all inside start..end: 0 at start, rising to 1 at start + feather_start, 1 until end - feather_end, back to 0 at end, and 0 outside. Animate start and end to sweep a slash along its arc. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `axis` | enum: `u`, `v`, `radial` | `"u"` |  |  |
| `start` | value | `0` |  |  |
| `end` | value | `1` |  |  |
| `feather_start` | value | `0.1` | >= 0 |  |
| `feather_end` | value | `0.1` | >= 0 |  |

### shape

A procedural shape centered in the UVs, 1 inside and 0 outside. radius 1 touches the quad's edge. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `shape` | enum: `circle`, `ring`, `crescent`, `star`, `diamond`, `box`, `streak`, `rays`, `glow` | `"circle"` |  |  |
| `radius` | value | `0.8` | >= 0 |  |
| `thickness` | value | `0.2` | >= 0 | ring: band width. star: inner radius as a part of the outer (0.4 is a classic star, 0.1 a thin spiked one). diamond, box, streak: height ratio. rays: ray width 0..1. glow: falloff sharpness. |
| `softness` | value | `0.05` | >= 0 |  |
| `points` | int | `5` | 2..64 | star and rays. |
| `offset` | value2 | `[0.35, 0]` |  | crescent: where the cut-out circle sits. |
| `seed` | number | `0` |  | rays: varies each ray's length. |

### flipbook

Plays a flipbook: a texture holding frames in a grid, read left to right, then top to bottom. By frames per second, or spread over the layer's life, cross-fading between frames so a slow flipbook stays smooth. Output: color when channel is rgba, otherwise a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `uv` | uv | `"uv"` |  |  |
| `texture` | asset | **required** |  | The atlas. Give its asset "tiles": "none" so frames do not bleed into each other at the quad's edge. |
| `tiles` | vec2 | `[8, 8]` |  | Columns and rows in the atlas. |
| `frames` | int | `0` | 0..4096 | Frames in use, from the first; 0 means columns x rows. |
| `fps` | number | `0` | 0..240 | Frames per second, looping. 0 spreads the frames over the layer's life instead. |
| `loops` | number | `1` | 0.01..100 | With fps 0: how many times it plays through over the layer's life. 1 plays once and holds the last frame. |
| `start` | value | `0` |  | The frame to begin on (in frames, not seconds). Copies with different starts do not play in step. |
| `blend` | bool | `true` |  | Cross-fades each frame into the next; false steps from frame to frame. |
| `channel` | enum: `r`, `g`, `b`, `a`, `luma`, `rgba` | `"r"` |  | rgba outputs color; the others output one number. |

### depth_fade

3D only. 1 in the open, falling to 0 where the surface comes close to the scene behind it (soft particles: no hard line where smoke, fog or a beam meets the ground) and, with near, close to the camera. It reads this frame's depth and keeps nothing. Multiply it into alpha. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `distance` | value | `0.5` | >= 0 | Meters in front of the scene's surfaces over which it fades in. |
| `near` | value | `0` | >= 0 | Meters from the camera inside which it fades out; 0 is off. |

### fresnel

Bright where a 3D surface turns away from the camera. In 2D: bright toward the quad's edge. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `power` | value | `2` | >= 0.1 |  |

### gradient_map

Colors a number through a ramp: 0 picks the ramp's start, 1 its end. A hot core to a cooler edge is the usual ramp. Output: color.

| param | type | default | range | notes |
|---|---|---|---|---|
| `in` | input | **required** |  |  |
| `gradient` | gradient | **required** |  |  |

### remap

Moves a number from one range to another, with an optional power curve. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `in` | input | **required** |  |  |
| `from` | vec2 | `[0, 1]` |  |  |
| `to` | vec2 | `[0, 1]` |  |  |
| `power` | value | `1` | >= 0.01 |  |
| `clamp` | bool | `true` |  |  |

### posterize

Snaps a number to a few flat steps. Toon bands. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `in` | input | **required** |  |  |
| `steps` | int | `3` | 2..16 |  |

### math

Combines two inputs. Output: a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `fn` | enum: `multiply`, `add`, `subtract`, `min`, `max`, `pow`, `screen` | `"multiply"` |  |  |
| `a` | input | **required** |  |  |
| `b` | input | **required** |  |  |

### mix

Blends from a to b by t. With colors it outputs color. Output: color when a or b is color, otherwise a number.

| param | type | default | range | notes |
|---|---|---|---|---|
| `a` | color_input | **required** |  |  |
| `b` | color_input | **required** |  |  |
| `t` | input | **required** |  |  |

## Style profile

| field | type | default | range | notes |
|---|---|---|---|---|
| `name` | string |  |  |  |
| `summary` | string |  |  |  |
| `palette` | palette |  |  | Names set here replace the effect's own colors. Leave it out to keep the effect's hues. |
| `grade` | grade (see [Grade](#grade)) |  |  | Applied to the effect's palette colors the style does not replace. |
| `edge_hardness` | number | `0` | 0..1 | 0 keeps every softness as written; 1 makes erode, mask and shape edges hard. |
| `frame_step` | number | `0` | 0..60 | Frames per second the effect's clock snaps to. 12 is animating on twos at 24. 0 is smooth. Screen flashes and events keep the smooth clock. |
| `exaggeration` | number | `1` | 0.25..4 | Above 1, curves race through their start and linger on their end: a faster attack, a longer settle. |
| `alpha_steps` | int | `0` | 0..16 | Snaps opacity to this many flat steps, to the nearest: opacity under half a step disappears. 0 is smooth. |
| `emission_scale` | number | `1` | 0..4 |  |
| `flash_scale` | number | `1` | 0..2 | Scales every screen_flash amount. |
| `shake_scale` | number | `1` | 0..2 |  |
| `scanlines` | number | `0` | 0..1 |  |
| `glow` | glow_scale |  |  | Multipliers on the effect's glow: intensity, bloom, threshold. |
| `direction` | direction (see [Direction](#direction)) |  |  | What to build for this style, in words an agent follows: shapes, values and edges, timing in frames, palette, layers, what looks wrong, and the style's own example effects. validate.gd --style <name> with no file prints it. |
| `rules` | style_rules (see [Style Rules](#style-rules)) |  |  | Checks the validator runs on an effect played with this style. A broken rule is a warning that names the field and the fix. |
| `roles` | roles (see [Roles](#roles)) |  |  | How the style treats each role of layer: drop it, scale it, retime it, swap its particles or textures. Roles it does not name are drawn as the effect says. |
| `blend` | enum: `add`, `mix` |  |  | Replaces every material's and burst's blend. Left out, each keeps its own. mix lets dark colors and outlines show; add only brightens. |
| `passes` | passes (see [Passes](#passes)) |  |  | Shader passes drawn over every material and burst, in order: outline, halftone, dither, pixelate, chroma_split, glitch, edge_darken, grain, scanlines, alpha_steps, vertex_snap. Screen flashes and distortion are left alone. Sizes are in game pixels: in a 3D effect, pixels of the frame at the project's window height (display/window/size/viewport_height), so a smaller render draws a smaller grid; in a 2D effect, canvas units, so the grid follows the camera's zoom. |
| `kit` | kit (see [Kit](#kit)) |  |  | The style's own kit textures. An effect that names a kit texture ("kit:smoke") gets the style's when it has one, else the built-in default kit's. |

## Grade

Used by: `style.grade`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `saturation` | number | `1` | 0..3 |  |
| `value` | number | `1` | 0..3 |  |
| `hue_shift` | number | `0` | -180..180 | Degrees. |
| `tint` | color | `"#ffffff"` |  | Multiplied in. |

## Direction

Used by: `style.direction`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `shapes` | string |  |  | The shape vocabulary: which shapes, how many, how big. |
| `values` | string |  |  | How many values (light to dark steps) a shape has, and where the brightest sits. |
| `edges` | string |  |  | Edge softness as numbers (softness, feather) and what makes an edge. |
| `timing` | string |  |  | A timing template in frames at 60 fps: anticipation, hit, hold, decay, and the drawing rate. |
| `palette` | string |  |  | The palette rule: how many colors, which hues, what is forbidden. |
| `layers` | string |  |  | Layers and roles the style needs, and those it forbids. |
| `wrong` | string |  |  | What looks wrong in this style, so the critique can name it. |
| `examples` | string |  |  | The style's own example effects to start from, relative to the addon folder. |

## Style Rules

Used by: `style.rules`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `max_softness` | number |  | >= 0 | Every softness and feather in a material, after the style's edge hardness for that layer's role, at most this. Hard-edged styles. |
| `hit_stop_flash` | bool |  |  | Every hit_stop has a screen_flash of mode impact, invert or flash within 0.1 s of it. |
| `min_hit_stop` | number |  | >= 0 | Every hit_stop holds at least this many seconds. |
| `max_stretch` | number |  | >= 0 | No burst's stretch (motion blur), after the role's stretch, above this. |
| `max_colors` | int |  | >= 1 | At most this many different colors in the effect's palette names, gradients and colors. |
| `max_gradient_stops` | int |  | >= 2 | No gradient (a gradient_map's or a burst's color) with more values than this: a few flat values. Neighboring stops of one color count once, so a hard step of two values, [[0, a], [0.5, a], [0.5, b], [1, b]], is two. |
| `max_emission` | number |  | >= 0 | No material or burst emission (after the style's emission_scale and the role's emission) above this: nothing glows. |
| `spark_gravity` | bool |  |  | Every burst with the role sparks has gravity. |
| `no_hold_ease` | bool |  |  | No curve uses the hold ease: motion stays smooth. |
| `no_add` | bool |  |  | No material or burst draws with the add blend (after the style's blend): colors sit on the scene instead of lighting it. |
| `max_layers` | int |  | >= 1 | At most this many layers that the style keeps. |
| `max_particles` | int |  | >= 1 | All one-shot bursts together launch at most this many particles (after the roles' count). |
| `forbid_roles` | enum_list |  |  | Roles the style has no place for. A layer with one of them is reported unless the style drops that role. |
| `require_roles` | enum_list |  |  | Roles a one-shot effect in this style should have. |
| `forbid_shapes` | enum_list |  |  | Burst shapes the style does not draw (after the role's shape). |

## Roles

Used by: `style.roles`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `core` | role_rule (see [Role Rule](#role-rule)) |  |  | The main shape: a slash body, an impact's hot center, a ring, a bolt. Inferred for a mesh_shell with blend add, and for a beam (the bolt, laser or tether is the effect's main line). |
| `glow` | role_rule (see [Role Rule](#role-rule)) |  |  | Soft light around the core: halos, flares, gleams. Inferred for any other sprite. |
| `smoke` | role_rule (see [Role Rule](#role-rule)) |  |  | Smoke, dust and mist that darken or veil. Inferred for a burst with shape smoke or blend mix, and a sprite or mesh_shell with blend mix. |
| `sparks` | role_rule (see [Role Rule](#role-rule)) |  |  | Small fast particles that light up. Inferred for any other burst: a one-shot burst, or one with a rate in an effect that does not loop. |
| `debris` | role_rule (see [Role Rule](#role-rule)) |  |  | Solid chunks, chips and rocks that fall. Never inferred: set it. |
| `flash` | role_rule (see [Role Rule](#role-rule)) |  |  | Full-screen beats and one- or two-frame flares. Inferred for screen_flash, and for a screen layer in an effect that does not loop (speed lines, a pulse at the hit). |
| `distortion` | role_rule (see [Role Rule](#role-rule)) |  |  | Bends of the scene: shockwave bends, heat haze. Inferred for distortion. |
| `ground` | role_rule (see [Role Rule](#role-rule)) |  |  | Marks on the ground: scorch, cracks, a flat ring. Inferred for decal, and for a sprite laid flat (billboard false, plane xz). |
| `ambient` | role_rule (see [Role Rule](#role-rule)) |  |  | Things that hang in the air for a long time: embers, motes, a looping bed. Inferred for a burst with a rate and for a screen layer, in a looping effect. |
| `trail` | role_rule (see [Role Rule](#role-rule)) |  |  | Ribbons behind a moving point. Inferred for trail. |
| `light` | role_rule (see [Role Rule](#role-rule)) |  |  | Light cast on the scene. Inferred for light. |

## Role Rule

Used by: `roles.core`, `roles.glow`, `roles.smoke`, `roles.sparks`, `roles.debris`, `roles.flash`, `roles.distortion`, `roles.ground`, `roles.ambient`, `roles.trail`, `roles.light`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `enabled` | bool | `true` |  | false drops every layer of this role. |
| `scale` | number | `1` | >= 0 | Multiplies the layer's scale (a burst's spread and particle size with it). |
| `opacity` | number | `1` | >= 0 | Multiplies the layer's opacity (a screen_flash's amount). |
| `emission` | number | `1` | >= 0 | Multiplies emission, after the style's emission_scale. |
| `count` | number | `1` | >= 0 | Bursts: multiplies count and rate (at least one particle is kept). |
| `stretch` | number | `1` | >= 0 | Bursts: multiplies stretch. 0 removes motion blur. |
| `size` | number | `1` | >= 0 | Bursts: multiplies particle size (scale moves them too; this does not). |
| `frame_step` | number |  | 0..60 | This role's own drawing rate, in place of the style's: smoke on threes under sparks on ones. |
| `exaggeration` | number |  | 0.25..4 | This role's own exaggeration, in place of the style's. |
| `edge_hardness` | number |  | 0..1 | This role's own edge hardness, in place of the style's. |
| `shape` | enum: `dot`, `spark`, `diamond`, `ring`, `smoke`, `texture` |  |  | Bursts: the particle shape. |
| `texture` | enum: `streak`, `noise`, `smoke`, `spark`, `puff`, `ramp`, `stroke`, `star` |  |  | A kit texture. Bursts draw their particles with it (shape texture); a material layer's kit textures are all replaced by it. |
| `blend` | enum: `add`, `mix` |  |  | This role's blend, in place of the style's and the layer's. |
| `passes` | bool | `true` |  | false leaves this role out of the style's passes. |
| `own_passes` | passes (see [Passes](#passes)) |  |  | This role's own pass list, drawn in place of the style's: halftone on glows while cores get an ink line. |

## Passes

Used by: `style.passes`, `role_rule.own_passes`.

### outline

An ink line round every shape. With pixels 0, alpha at or above threshold is a hard fill and the band just under it the ink color: it needs a soft edge, and fading opacity moves the line inward like an erode. With pixels above 0, a line that many game pixels wide is drawn outside the shape: it works on hard edges and fades with the shape. Needs blend mix to show a dark ink.

| field | type | default | range | notes |
|---|---|---|---|---|
| `threshold` | number | `0.5` | 0.01..1 | The alpha where the fill starts (with pixels: where the shape's edge is). |
| `width` | number | `0.15` | 0..1 | The ink band, in alpha below the threshold: wider on soft shapes. Ignored when pixels is above 0. |
| `pixels` | number | `0` | 0..16 | A line this many game pixels wide outside every shape, found by reading the shape around each pixel: it shows on hard edges, keeps its width as the shape fades, and costs eight more reads of the material. With pixelate, use a multiple of its size. 0 draws the line in the alpha band (threshold and width). |
| `color` | color | `"$dark"` |  | The ink. |

### halftone

Alpha drawn as printed dots on a screen-space grid: big dots where alpha is high, none where it is low.

| field | type | default | range | notes |
|---|---|---|---|---|
| `cell` | number | `6` | 1..64 | Dot spacing in game pixels. |
| `angle` | number | `45` |  | Grid angle, degrees. |
| `amount` | number | `1` | 0..1 | 1 is all dots; less mixes the smooth alpha back in. |

### dither

Ordered (Bayer 4x4) dithering: color and alpha snap to a few levels, with a fixed screen pattern in between.

| field | type | default | range | notes |
|---|---|---|---|---|
| `levels` | int | `4` | 2..256 | Levels per channel: 32 is 5-bit color, 2 is on or off. |
| `size` | number | `1` | 1..16 | Game pixels per pattern cell; match a pixelate size. |
| `strength` | number | `1` | 0..1 | 0 snaps with no pattern (flat bands), 1 is full dithering. |
| `alpha` | bool | `true` |  | Dither alpha too. |
| `color` | bool | `true` |  | Dither color. |

### pixelate

Every material is sampled once per block of game pixels, on one grid shared by every layer. The grid scales with the render, so a preview at half size shows the blocks the game will.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | number | `4` | 1..64 | Block size in game pixels (it may be fractional: one art pixel measured from a screenshot). |

### chroma_split

Red and blue drawn shifted apart along a screen direction: a color fringe on every shape.

| field | type | default | range | notes |
|---|---|---|---|---|
| `offset` | number | `2` | 0..32 | Game pixels each way. |
| `angle` | number | `0` |  | Direction of the split, degrees (0 is horizontal). |

### glitch

Horizontal slices of every shape jump sideways, re-picked a few times a second.

| field | type | default | range | notes |
|---|---|---|---|---|
| `rate` | number | `12` | 0.1..60 | New slices per second. |
| `band` | number | `6` | 1..128 | Slice height in game pixels. |
| `amount` | number | `0.15` | 0..1 | The part of the slices that move. |
| `strength` | number | `12` | 0..256 | How far a slice moves, game pixels. |

### edge_darken

Darkens color where alpha is between full and none, the way watercolor pools at a wash's edge. A negative amount brightens instead: a rim.

| field | type | default | range | notes |
|---|---|---|---|---|
| `amount` | number | `0.5` | -2..1 |  |

### grain

Paper grain in screen space eats into alpha.

| field | type | default | range | notes |
|---|---|---|---|---|
| `amount` | number | `0.35` | 0..1 |  |
| `scale` | number | `3` | 0.5..64 | Grain size in game pixels. |
| `boil` | number | `0` | 0..30 | New grain this many times a second (0 holds it still): a drawn line's boil. |

### scanlines

Dims alternate rows of game pixels. The style field scanlines is this pass at spacing 4.

| field | type | default | range | notes |
|---|---|---|---|---|
| `amount` | number | `0.85` | 0..1 |  |
| `spacing` | number | `4` | 2..64 | Game pixels per dark and light pair. |
| `speed` | number | `0` |  | Game pixels per second the lines travel. |

### alpha_steps

Opacity snaps to the nearest of a few flat steps. The style field alpha_steps is this pass.

| field | type | default | range | notes |
|---|---|---|---|---|
| `steps` | int | `3` | 2..16 |  |

### vertex_snap

Every vertex snaps to a grid of game pixels, so shapes wobble and jitter as they move.

| field | type | default | range | notes |
|---|---|---|---|---|
| `size` | number | `4` | 1..64 | Grid size in game pixels. |

## Kit

Used by: `style.kit`.

| field | type | default | range | notes |
|---|---|---|---|---|
| `folder` | string |  |  | A folder (relative to the style file) holding <name>.png for any of the names below. flipbook_drawn's shapes are painted gray times the shape, read with channel r. |
| `filter` | enum: `linear`, `nearest` | `"linear"` |  | How the style's kit textures are sampled. nearest keeps hard pixels. |
| `streak` | kit_texture |  |  | Soft horizontal streaks with a bright head toward +u. Scroll along u for slashes and trails. |
| `noise` | kit_texture |  |  | Cloudy noise using the whole 0..1 range, for erode thresholds and distortion. |
| `smoke` | kit_texture |  |  | One puff of smoke, centered: white, its shape in alpha (read it with channel a). |
| `spark` | kit_texture |  |  | One spark or glint, centered, long along x in a square image: white, its shape in alpha. |
| `puff` | kit_texture |  |  | A round cartoon puff with a hard edge, centered: white, its shape in alpha. |
| `ramp` | kit_texture |  |  | A color ramp along u, for gradient looks sampled from a texture. |
| `stroke` | kit_texture |  |  | A dry-brush stroke along u, ragged at both ends. |
| `star` | kit_texture |  |  | A five-point star, centered: white, its shape in alpha. |

## Asset manifest

vfx/assets.json in the user's project. Every spec in the project can use these names. It has three parts: assets (name -> asset), nodes (name -> the project's own shader node) and palette (name -> color, the project's colors, which an effect's own palette overrides).

### asset

| field | type | default | range | notes |
|---|---|---|---|---|
| `path` | string | **required** |  | Relative to the manifest, or res://. |
| `kind` | enum: `texture`, `mesh`, `motion` | `"texture"` |  |  |
| `description` | string |  |  | What it shows and how to use it: tiling, flow direction, which channel holds what. |
| `tiles` | enum: `none`, `u`, `v`, `both` | `"both"` |  |  |
| `srgb` | bool | `false` |  | true for color art, false for masks and noise. |
| `filter` | enum: `linear`, `nearest` | `"linear"` |  | nearest keeps hard pixels (pixel art); linear blends between them. |

### node

| field | type | default | range | notes |
|---|---|---|---|---|
| `include` | string | **required** |  | A .gdshaderinc file with the function. |
| `fn` | string | **required** |  |  |
| `out` | enum: `float`, `vec2`, `vec4` | `"float"` |  |  |
| `args` | any | **required** |  | [{"name": ..., "type": "uv" \| "input" \| "value" \| "value2" \| "color_value" \| "texture", "default": ...}] in the function's own order. A texture arg takes an asset name and reaches the function as a sampler2D. |
| `summary` | string |  |  |  |

## Compatibility

How files written for an earlier release keep loading. Effects, style files and assets.json take an optional "format" tag; a file without one is maneki-vfx/0. formats lists every format this addon reads, oldest first: the last is the one it writes, and each later format's renames turn a file of the format before it into one of this format. renames lists names changed inside the current format. in is where the name lives: a group of fields such as style_rules, layer_common or layers.burst, or a list of kinds (layers, nodes, events, meshes, paths, passes) for a kind's own name. field is set when an option of that enum field was renamed. new is left out when the name was removed, and note then says what to do instead. A file that uses an old name loads with a warning that names the new one until error_from (by default the next minor release after since), and from then on fails with an error that still names it. A removed layer type, node, event or pass is left out of the file meanwhile; a removed mesh shape or path type is an error from the start. A name renamed again gets a second record from its middle name, and a file with either old name goes straight to the newest. The skill's scripts/migrate.sh rewrites a file to the current names and format.

Formats this addon reads, oldest first: `maneki-vfx/0` (since 0.2.0).

Renamed or removed: none.
