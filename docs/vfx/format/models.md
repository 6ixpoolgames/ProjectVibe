# Effects that follow a model

Read this when the user wants an effect on a character's animation: a sword or knife trail on an attack clip, an
aura on a hand, a glint on a blade. [format.md](format.md) is the guided tour of the format and
[catalog.md](catalog.md) lists every field. Every JSON fragment here passes the validator when placed in a 3D spec
whose motion file has the tracks `hand`, `blade_base` and `blade_tip` (the one baked in section 2).

## 1. What it is

A motion file is a set of named points, called tracks, sampled at a fixed rate through one clip of a rigged model;
each track is a bone plus an offset in that bone's frame. Layers ask where an anchor (one track, or two for a blade)
is at effect time: a trail draws the anchor's path, and `follow` puts a layer's origin on it. The points are baked
ahead of time from the model, or recorded live from the game's skeleton while the effect plays.

## 2. The workflow

Run these from the Godot project's folder. The two tools run headless with `--path .`; the model can be imported
(`res://...`) or a `.glb` or `.gltf` anywhere on disk.

1. **Read the rig.**

   ```sh
   "$(scripts/godot.sh)" --headless --path . --script res://addons/maneki_vfx/tools/rig.gd -- res://characters/hero.glb
   ```

   It prints the bones as a tree, one line per clip (length, `once` or `loops`, and `in place` or
   `root moves 0.6 m (hips)`: section 8), and each mesh that moves with one bone (under a `BoneAttachment3D`, or
   skinned to one bone) with the ends of its longest axis in the bone's frame and a line to paste into the bake:

   ```
   Sword on hand_r: 0.99 m long, hand end 0,-0.002,-0.014, far end 0,-0.933,0.325
     bake: --point blade_base=hand_r+0,-0.282,0.088 --point blade_tip=hand_r+0,-0.933,0.325
   ```

   The base is 30% of the way out from the hand end, past a typical grip. A pack's character often carries every
   weapon: pick the one the clip uses. With no mesh listed, use the hand bone and find the offset by drawing the
   tracks (step 4). Then add `--clip slash --bone hand_r --offset 0,-0.933,0.325` to measure the tip through the
   clip (`--json` prints everything as one JSON object):

   ```
   hand_r+0,-0.933,0.325 through slash (0.8 s): peak 32.132 m/s at 0.408 s, travels 6.309 m
     fast 0.333 to 0.483 s (half the peak or more), fastest at 0.408 s (32.132 m/s), slows under a quarter of the peak at 0.508 s
     suggested: "motion": {"offset": 0.283}, and a trail that starts at 0 with a life of about 0.225 s
   ```

2. **Bake the motion.**

   ```sh
   "$(scripts/godot.sh)" --headless --path . --script res://addons/maneki_vfx/tools/bake_motion.gd -- \
     --model res://characters/hero.glb --clip slash --point hand=hand_r \
     --point blade_base=hand_r+0,-0.282,0.088 --point blade_tip=hand_r+0,-0.933,0.325 \
     --out vfx/motions/hero_slash.motion.json
   ```

   Each `--point name=bone` or `name=bone+x,y,z` is a track (meters, in the bone's frame); keep the files in
   `vfx/motions/<name>.motion.json`. Put the tip last: the file's `marks` hold the last point's fast window, which
   the tool prints (`fast window of "blade_tip": 0.333 to 0.483 s, ... stops at 0.508 s (clip time)`). `--rate`
   sets samples per second (default 60); `--from` and `--to` bake part of the clip (the file's `start` is then
   `--from`); `--rot` also writes rotations. The file loops when the clip does, but a `.glb` may not say (rig.gd
   then shows a looping clip as `once`): pass `--loop` for an idle or a run (a `--from`/`--to` bake loops only with
   it). The file (`maneki-motion/0`: `clip`, `start`, `length`, `rate`, `loop`, `marks`, and `tracks` of bone,
   offset and positions in the model root's space at the clip's start) is the tool's: to change it, bake again.

3. **Write the spec** (section 3).

4. **Validate and render, with the tracks drawn** (the spec before the options):

   ```sh
   scripts/validate.sh vfx/blade_trail.vfx.json
   scripts/render.sh vfx/blade_trail.vfx.json --anchors
   ```

   `--live` renders through the live path instead (section 9).

   Open the sheet and look: the model swings in every frame, and the base and tip tracks must run along the blade
   (section 9). Wrong offsets: bake again.

5. **Preview it** for the user:

   ```sh
   "$(scripts/godot.sh)" --path . res://addons/maneki_vfx/tools/preview.tscn -- --spec res://vfx/blade_trail.vfx.json
   ```

   Scrubbing poses the model with the effect. An effect with a motion gets two more buttons: Anchors (key A) draws
   the tracks, Live (key V) replays the motion the way a game bound to the skeleton records it; `--anchors` and
   `--live` start with them on. Hot reload follows the motion file and the model too.

## 3. The spec

A sword trail on the slash, with a glint on the tip (the addon's own test effect, with this project's paths):

```json
{
  "format": "maneki-vfx/0",
  "name": "blade_trail",
  "space": "3d",
  "duration": 0.42,
  "palette": { "core": "#ffffff", "primary": "#8fd8ff", "secondary": "#2f6bff", "accent": "#e8f8ff", "dark": "#061433" },
  "assets": { "slash": "motions/hero_slash.motion.json", "hero": "res://characters/hero.glb" },
  "motion": { "asset": "slash", "offset": 0.28 },
  "anchors": { "blade": ["blade_base", "blade_tip"] },
  "preview": { "model": "hero", "extent": 1.5, "center": [0, 1.25, 0], "ground": 0 },
  "layers": [
    { "id": "trail", "type": "trail", "role": "trail", "life": 0.34, "length": 0.09, "segments": 32,
      "path": { "type": "anchor", "anchor": "blade" }, "opacity": { "curve": [[0, 1], [0.55, 1], [1, 0]] },
      "material": {
        "nodes": [
          { "id": "fade", "op": "mask", "axis": "u", "start": 0, "end": 1, "feather_start": 0.02, "feather_end": 0.9 },
          { "id": "edge", "op": "remap", "in": "uv.y", "from": [0, 1], "to": [0.15, 1], "power": 2.2 },
          { "id": "streaks", "op": "noise", "scale": [2, 9], "speed": [-4, 0], "octaves": 2 },
          { "id": "grain", "op": "remap", "in": "streaks", "from": [0, 1], "to": [0.55, 1] },
          { "id": "shape", "op": "math", "fn": "multiply", "a": "fade", "b": "edge" },
          { "id": "body", "op": "math", "fn": "multiply", "a": "shape", "b": "grain" },
          { "id": "cut", "op": "erode", "in": "body", "amount": { "curve": [[0, 0], [0.5, 0.05], [1, 0.7]], "ease": "in" }, "softness": 0.25 },
          { "id": "ramp", "op": "gradient_map", "in": "cut", "gradient": [[0, "$secondary"], [0.55, "$primary"], [1, "$core"]] }
        ],
        "color": "ramp", "alpha": "cut", "emission": { "curve": [[0, 3.5], [1, 1.4]] }
      } },
    { "id": "glint", "type": "sprite", "role": "flash", "start": 0.1, "life": 0.12, "follow": "blade_tip",
      "size": { "curve": [[0, 0.15], [0.3, 0.55], [1, 0.2]], "ease": "out" }, "opacity": { "curve": [[0, 1], [0.5, 1], [1, 0]] },
      "material": { "nodes": [ { "id": "star", "op": "shape", "shape": "star", "points": 4, "radius": 0.9, "thickness": 0.1 } ],
        "color": "$accent", "alpha": "star", "emission": { "curve": [[0, 4], [1, 1.5]] } } }
  ]
}
```

| Field | What it is |
|---|---|
| `assets` | Names for files, relative to the spec or `res://`. A path ending in `.motion.json` is a motion asset by its name; a `.glb`, `.gltf`, `.tscn` or `.scn` is a model. |
| `motion` | `asset` (required): the motion asset's name. `offset` (default 0, at least 0): the clip time in seconds at effect time 0 (section 4). |
| `anchors` | `{name: track}`, or `{name: [first track, second track]}` for a blade, base first. A layer can also name a track directly (`"follow": "blade_tip"` above). |
| `preview.model` | 3D only. The rigged model the render and the previewer draw at the effect's origin, posed at the motion's clip. Nothing in a game. |
| `preview.model_hide` | Node names to hide in the preview, such as `["Shield", "Crossbow"]`: props the model holds in other clips. |
| `preview.ground` | `0` for a model standing on its origin. The default, -1, puts the origin at chest height. |
| `preview.live` | `true` previews through the live path by default (render and previewer). Set it when the game will bind the skeleton. |

A misspelled track is an error that lists the real ones: `anchors.blade: no track "blade_tp" in the motion file (did
you mean "blade_tip"?). Tracks: hand, blade_base, blade_tip`.

## 4. Timing

- `offset` is the clip time at effect time 0. Anchors read the clip at `offset` + effect time, and the stage poses
  the model there too. `start`, `life` and event `at` stay on effect time: a hit at clip time 0.42 with offset 0.28
  is `"at": 0.14`.
- A hit-stop holds effect time, so it holds the anchors and the preview model with the effect. In the game, pause
  the character's animation for the hold in your `hit_stop` handler, or the model runs ahead of baked anchors.
- Past the end of a clip that does not loop, the anchors hold its last pose, and the validator warns: `motion: the
  effect reads the clip up to 1.020 s, past its end (0.800 s): anchors hold the clip's last pose from there`. A
  looping motion wraps. Before a `--from` bake's `start` they hold its first sample (the validator warns too).
- **The offset:** start the effect a few frames before the swing is fast, so the trail is born with it. rig.gd
  suggests the fast window's start minus 3 frames at 60 fps (0.333 - 0.05 = 0.283) and a trail life up to where the
  tip slows (0.508 - 0.283 = 0.225 s). The example uses 0.28 and a life of 0.34 that fades from 0.55.
- **The trail's `length`** is seconds of path behind the head, so the ribbon is the tip's speed times `length`
  long: at a 30 m/s tip, 0.08 s is a 2.4 m arc.

## 5. Trails on anchors

A trail with `"path": {"type": "anchor", "anchor": "blade"}` draws where the anchor has been over the last `length`
seconds. On a two-point anchor it is a two-rail ribbon from the first point to the second at every moment: u runs
along time (head 0, tail 1), v from the first point (0) to the second (1). With the base first, `"uv.y"` is
"toward the tip".

- On a two-point anchor, `width`, `width_along` and `facing` do nothing: the blade sets the width. On any anchor
  trail, `position`, `rotation`, `scale` and `follow` do nothing: the ribbon lies on the anchor. The validator warns
  for each (`layers[0].width: does nothing on a two-point anchor ("blade"): ...`). `segments`, `opacity` and the
  material work; use 32 or more segments on a fast swing.
- A one-point anchor (`"anchor": "blade_tip"`) makes a ribbon of `width` around the point's path, and keeps
  `width`, `width_along` and `facing`.
- The ribbon starts at the layer's start: its tail never reaches back before it, so it grows over its first
  `length` seconds. Start the trail before the swing is fast.
- Like every trail it disappears in one frame when its life ends: fade `opacity` over the last part.

The trail's material in section 3 looks good on a blade. `fade` is bright at the head and gone at the tail; `edge`
keeps a little of the base (0.15) and peaks at the tip, so the cutting edge is the hottest part; `streaks` scroll
along the swing, and `grain` keeps them from cutting holes (0.55 to 1); the erode stays near 0 for half the life,
then eats the ribbon.

## 6. `follow`

Any layer can take `follow`: its origin is the anchor's first point at that moment, and `position` offsets it from
there (in the effect's axes: it moves with the point, it does not turn with the bone). An aura on the hand:

```json 3d
{ "id": "aura", "type": "sprite", "role": "glow", "follow": "hand", "position": [0, -0.05, 0], "size": 0.35,
  "opacity": { "curve": [[0, 0], [0.2, 1], [1, 0]] },
  "material": { "nodes": [ { "id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.6 } ], "color": "$primary", "alpha": "g", "emission": 2.5 } }
```

Name a track directly as a one-point anchor (`"follow": "blade_tip"`), or an anchor from `anchors` (a two-point one
gives its first point). A burst that follows carries its particles along: they live in the layer's space, so sparks
on a hand move with the hand. A trail on an `arc` or `points` path that follows moves its whole path with the
anchor. On a `screen_flash`, `follow` does nothing (the validator warns).

## 7. Anchors without a motion

In a spec with no `motion`, an anchor sits at the effect's origin until the game binds it (section 8). A name that is
in neither `anchors` nor a motion gets this warning, and the spec still plays:

```
layers[0].follow: "staff_tip" is not in anchors and the effect has no motion file: it stays at the effect's origin in the render, and in a game until the game binds it with bind_anchor("staff_tip", node)
```

A name listed in `anchors` passes quietly. Either way the render shows the anchor standing still at the origin, and
a trail on it draws nothing there: bake a motion whenever there is a clip to bake.

## 8. In the game

The effect's origin is the model's root: the node the `.glb` is instanced as, not a body above it that moves or
turns it. Its time 0 is clip time `offset`: start it when the clip reaches `offset` (with 0, in the frame you start
the clip). A Call Method track in the clip at `offset` is the steadiest trigger; the timer below is the short way. As a child of the model (`Vfx.spawn(path, model)`) the effect moves with the character. Under the world,
at the model's global transform from the clip's start (`Vfx.spawn(path, get_tree().current_scene, at)`, a parent at
the world's origin), the trail stays in the world when the character walks on.

```gdscript
const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
const OFFSET := 0.28

@onready var model: Node3D = $Hero
@onready var anim: AnimationPlayer = $Hero/AnimationPlayer

func slash() -> void:
	anim.play("slash")
	var at := model.global_transform
	await get_tree().create_timer(OFFSET, false).timeout
	var fx := Vfx.spawn("res://vfx/blade_trail.vfx.json", get_tree().current_scene, at)
	if fx:
		fx.play(anim.current_animation_position - OFFSET)
		fx.bind_skeleton($Hero/Armature/Skeleton3D)
```

`OFFSET` is the spec's `motion.offset`, and `$Hero` is the instanced `.glb`. `at` is the root where the clip
starts, the motion's space. `play` starts the effect at the clip's overshoot past the offset, and
`bind_skeleton` (optional) reads the live bones instead of the baked file.

- **Baked** (no bind): the file drives the anchors. It assumes the clip plays at speed 1; for an AnimationPlayer at
  `speed_scale` 1.5, set `fx.speed = 1.5` and wait `OFFSET / 1.5`.
- **`fx.bind_skeleton(skeleton)`** (a Skeleton3D): each track reads the bone its motion file names, every time the
  skeleton updates (in Godot 4.7, once a frame after every `_process`), and the effect redraws. Bones are matched by
  name, so bake from the model the game uses; a missing bone prints a warning and its track stays baked. The
  history is kept in world space: a live trail stays where the blade was, even as a walking character's child.
  A binding has no history before it: where the motion file has the track, the history before the binding is
  the baked motion, so a trail bound a frame late is still born as long as the baked one. A live trail is only
  as smooth as the game's frames: at a steady 60 fps it lies within about 2 cm of the baked one on a 30 m/s
  swing (5 to 6 cm at 30 fps); where the game hitches (a 60 ms frame), it cuts straight across the arc.
- **`fx.bind_anchor(name, node, offset)`** follows any node: each track of the anchor reads
  `node.global_transform * offset` every frame, before the effect draws. `offset` defaults to the track's offset in
  the motion file (in its bone's frame). A passed offset, or a spec with no motion, puts both tracks of a two-point
  anchor on one point: bind each track by its own name then (`fx.bind_anchor("blade_tip", tip_node)`). Give the
  effect a higher `process_priority` than the code that moves the node, so it records after the move. For a bone
  use `bind_skeleton`: a `BoneAttachment3D` moves when the skeleton updates, so `bind_anchor` reads it a frame late.
- **`fx.unbind()`** goes back to the baked motion (or the origin).

**Root motion.** The baker leaves the AnimationPlayer's `root_motion_track` empty, so a clip whose root travels
(rig.gd: `root moves 0.6 m (hips)`) keeps that travel in its samples, from where the root is when the clip starts.
If your game lets the bones carry the body, the node stays put and either placement works. If it extracts root
motion (a `root_motion_track` set, the node moved by it), the node travels and the bones do not: place the effect
under the world at the transform from the clip's start, as above, and the samples' travel matches the node's; as a
child of the moving node it would travel twice. A live binding records world positions: right either way.

## 9. Checking your work

- **The sheet with the model.** The model is drawn in every frame, posed at the clip, with a light of its own.
  Check that the ribbon rides the blade, the glint sits on the tip and the fast frames carry the trail. The render's
  `WARNING` lines (and the previewer's panel) say when the model did not load, has no clip with the motion's name
  (it then stands in its rest pose), or has no node of a `model_hide` name.
- **`--anchors`** draws every track of the motion as a line in its own color over the effect's time, a small cross
  every 1/30 s (two frames at 60 fps), a bigger one every 0.1 s, and a large light cross where the track is at that
  frame, all through the model. Tight crosses are slow, far-apart ones fast: the fast window is where they spread.
  The base and tip lines must run along the blade.
- **`--live`** replays the motion through the live path, as a game bound to the skeleton records it at 60 fps. The
  sheet should look the same as without it: both are read with the same centripetal Catmull-Rom curve.

## 10. What is not there yet

- A 2D baker: the format reads 2D positions with `"dims": 2`, but no tool writes them yet, and the 2D stage shows
  no model and no tracks.
- Rotation: `--rot` writes it; nothing reads it yet.
- Particles born on an anchor (section 11) cannot have child bursts nor be one, and a surface's points carry no
  normal, so they cannot launch straight off the skin.
- In 2D, anchor bursts and beams between anchors validate and pass the headless tests, but no 2D effect has
  been rendered with them (and there is no 2D bake tool to make the motion).

## 11. Particles and beams on anchors

A burst with `"emit_shape": "anchor"` gives every particle its own birth place: where `emit_anchor` was at that
particle's birth. The particle stays there while the anchor moves on (sparks left behind along a blade's arc), and
`inherit_velocity` adds that share of the anchor's own velocity at its birth to its launch (they fly on along the
swing). Drag, gravity, the ground and every other motion term then apply as on any burst. On the spec of section 3
(anchors `blade`), sparks off the outer half of the blade through the fast window:

```json 3d
{ "id": "sparks", "type": "burst", "role": "sparks", "start": 0.04, "life": 0.17, "rate": 520, "seed": 7,
  "emit_shape": "anchor", "emit_anchor": "blade", "emit_along": [0.55, 1], "emit_size": [0.02, 0, 0],
  "inherit_velocity": 0.3, "speed": [0.4, 1.6], "drag": 5, "gravity": -7, "lifetime": [0.22, 0.5],
  "ground": 0, "on_ground": "die", "shape": "spark", "orient": "velocity", "stretch": 0.035,
  "size": [0.014, 0.026], "color": [[0, "$core"], [0.25, "$accent"], [0.6, "$primary"], [1, "$secondary"]], "emission": 4 }
```

| Field | On an anchor emitter |
|---|---|
| `emit_anchor` | Required. An anchor, a track, or a group of the motion file (a surface's points, below). |
| `emit_along` | On a two-point anchor: where between its first point (0) and its second (1) each particle is born, picked per particle in that range. Default `[0, 1]`, the whole blade; `[0.6, 1]` keeps to the outer part, where it is fastest. |
| `inherit_velocity` | 0..1: the share of the anchor's velocity at the birth added to the launch. 0.2 to 0.4 on a 30 m/s blade; 0 for dust that only hangs where the blade passed. |
| `emit_size` | x scatters each birth within that radius of the anchor's point (0: on it). With `radial`, launches outward from it. |
| `position` | Offsets the births from the anchor, in the effect's axes. Rotation and scale turn and scale the launch, not the anchor's path. |
| `orbit`, `attract` | Turn around and pull toward the layer's origin (its `position`), not each birth. |
| `follow` | An error: the births already lie on the anchor. |

- **Timing.** Births follow `start`, `life` and `rate` like any burst, so put the window over the fast part of the
  clip (rig.gd's fast window, section 4). A one-shot burst (`count`, no `life`) is born all at once where the anchor
  is at `start`: a burst off the hand at the moment of a cast.
- **What it costs.** The CPU writes the anchor's path over the births of every particle alive now (from now minus the
  longest lifetime) into a small float texture, 240 samples a second; the shader reads it at each particle's birth
  time. Between two samples the point is a straight line and the velocity their difference, so the launch turns a
  few degrees from the curve's own velocity at the fastest part of a 30 m/s swing. Seeking to any time draws what
  playing to it draws.
- **Spaces.** Baked births lie in the effect's space, so they move with the effect's node (as a child of a walking
  character they walk too; spawn under the world to leave them behind). Live births (section 8) lie in the world
  where the bone was, whatever the effect does afterward. A live ring keeps the longest lifetime of the effect's
  anchor bursts as history (at most 8 s; the validator warns past it).
- **Not with** `parent`: a child burst cannot be born on an anchor, and a burst born on one cannot be a parent (the
  validator says so).

### Emission from a model's surface

Bake a surface into the motion file, then emit from it:

```sh
"$(scripts/godot.sh)" --headless --path . --script res://addons/maneki_vfx/tools/bake_motion.gd -- \
  --model res://characters/hero.glb --clip idle --surface Body --count 96 --name body --loop \
  --out vfx/motions/hero_idle_body.motion.json
```

`--surface` names a skinned MeshInstance3D (a wrong name lists the skinned ones). `--count` points (at most 1024)
are scattered over it, area weighted, from `--seed` (default 1), and followed through the clip as the mesh is skinned.
They become tracks `body.0` .. `body.95` and a group `body` in the file's `groups`; `--point` tracks may go in the
same bake. A burst with `"emit_anchor": "body"` is born on a random one of the group's points at each birth (an
`anchors` entry may also name the group: `{"skin": "body"}`). A follow, a trail's anchor or a beam's end cannot use a
group (the validator says so). The aura in `tests/fixtures/follow/body_aura_3d.vfx.json`:

```json
{ "id": "wisps", "type": "burst", "role": "glow", "rate": 260, "prewarm": true, "seed": 21,
  "emit_shape": "anchor", "emit_anchor": "body", "emit_size": [0.03, 0, 0], "radial": 0.5,
  "speed": [0.1, 0.3], "direction": [0, 1, 0], "spread": 0.5, "drag": 1.4, "gravity": 2.4,
  "sway": 0.05, "lifetime": [0.55, 0.9], "ribbon": 0.22, "ribbon_segments": 10, "size": [0.03, 0.055],
  "alpha_over_life": [[0, 0], [0.15, 0.9], [0.7, 0.6], [1, 0]], "color": [[0, "$accent"], [0.4, "$primary"], [1, "$secondary"]] }
```

(That fragment needs the group: a motion baked with `--surface ... --name body`.) Points on the far side of the body
are hidden by it, so give an aura more particles than it seems to need, and size them for the frame: at a 1.4 m
extent a 2 cm particle is a pixel or two. A surface point names the bone that moves it most and its place in that
bone's frame, so `bind_skeleton` follows it live, rigidly on that one bone: exact on a mesh skinned bone by bone,
close on a smooth skin.

### Beams between anchors

A beam's `from` and `to` take an anchor name as well as a position: that end sits on the anchor's first point at
every moment, baked or live, wherever the layer is placed. A beam from the blade's tip to a point ahead of the
character, whose far end the game can move with `player.set_point(layer, "to", position)`:

```json 3d
{ "id": "bolt", "type": "beam", "role": "core", "from": "blade_tip", "to": [0, 1, 3], "shape": "jagged",
  "jitter": 0.06, "detail": 6, "strike_rate": 24, "width": 0.04, "material": { "color": "$core", "emission": 4 } }
```

With both ends anchors it is a tether that stretches and swings with the body:
`tests/fixtures/follow/tether_beam_3d.vfx.json` runs a sagging glow and a jagged core from the left hand to the blade
tip through the slash (a motion baked with `--point hand_l=hand_l+0,-0.05,0`). `set_point` still replaces either end;
`null` hands it back to the anchor.

### Checking them

Render with `--anchors` to see the tracks the births come from, and `--live` to render through the live path. The
fixtures `blade_sparks_3d`, `body_aura_3d` and `tether_beam_3d` in `tests/fixtures/follow/` are worked examples on the
test rig.
