<!-- Written by Claude (claude-opus-5-5), 2026-12-02: how the effects runtime works. History: docs/vfx/CHANGELOG.md and addons/maneki_vfx/FORK.md. -->

# The effects runtime

How an effect is built and drawn, frame by frame. What runs on the GPU and what still runs on the CPU, how to keep an effect cheap, and how to check that the two paths agree.

**Where the details are:**
- The authoring rules: [VFX_STANDARDS.md](VFX_STANDARDS.md).
- The game's side (cues, budgets, sockets, pooling): `assets/scripts/vfx/` (its README and REFERENCE).
- Every change made to the forked runtime: `addons/maneki_vfx/FORK.md`.
- The planned graphics settings: [VFX_QUALITY_PROPOSAL.md](VFX_QUALITY_PROPOSAL.md).

## The pieces

The runtime is our fork of maneki-vfx (`addons/maneki_vfx/`, MIT). An effect is a JSON file (`*.vfx.json`): layers on a shared clock, each layer a node with a material whose look is a small graph of shader nodes.

| Part | File | Does |
|---|---|---|
| Loader and cache | `maneki_vfx.gd`, `runtime/effect_cache.gd` | Reads and checks a file once, keeps it (its files' dates are looked at once a second, so edits reload), and makes players from it |
| Player | `runtime/player_3d.gd` | The node that is one playing effect; `core` does the work |
| Core | `runtime/core.gd` | The effect's clock, events, culling, frame steps, and the loop that brings each layer up to date |
| Update pass | `runtime/runner.gd` | Updates every live effect once a frame (gameplay-net's; the seam for the C++ port) |
| Layers | `runtime/layers.gd`, `burst.gd`, `beam.gd`, `light.gd`, … | One class per layer type: sprites, mesh shells, particle bursts, beams, lights, decals, trails |
| Shader compiler | `runtime/shader_compiler.gd`, `runtime/material_binding.gd` | Turns a layer's node graph into a Godot shader, and keeps its material |
| GPU clock | `runtime/clock.gd` | The global shader value `mvfx_clock`, advanced once a frame |
| Beam strips | `native/src/vfx/VfxStrips` (C++), `beam.gd` (its GDScript twin) | Builds jagged and 2D beams as strips; straight and sagging 3D beams are drawn in their shaders |

## A frame

1. **The update pass** (`Runner`) calls each live effect's `core.process(delta)`, skipping effects that can't process (paused).
2. **The clock:**
   - The first effect to process in a frame advances `mvfx_clock` by the frame's delta. The clock stops while the game is paused and follows the time scale, unlike the shader's built-in `TIME`.
   - Each effect advances its own time by `delta × speed` and fires the events it passed.
3. **Frame steps:**
   - With a frame rate (`VfxManager.frame_rate`, 12 by default), an effect is drawn only on each step and held between: the hand-drawn "on twos" look, and a redraw a fifth as often at 60 fps.
   - Each effect's steps are offset by its seed, so effects don't all redraw on one frame.
   - Points that moved, or that follow a node (a hand, a projectile), still redraw every frame, at the held time.
4. **The apply loop:**
   - Each CPU layer works out its values for this moment and pushes them to its node and material.
   - GPU-driven layers are skipped: they were placed once, and their shaders do the rest.

## Two paths for a layer

**Driven on the GPU** (route B; vfx owns it). The layer is placed once when it starts. After that, its shader works out from the clock:
- its time and life (0..1);
- whether it's alive;
- its opacity, size, scale and rotation curves;
- its material's curves.

The CPU does nothing for it per frame. Its clock values are set only at play, seek, stop, release or a frame rate change:
- the clock reading it starts from;
- the effect's time then;
- its speed;
- its frame steps;
- for a held effect, its passes.

These are `instance uniform`s on the layer's node, so every copy of a layer shares one material.

**On the CPU** (route A, in C++ where it pays: `native/src/vfx/`). Each redraw, the core evaluates the layer's curves and sets its node and material. A layer's position, rotation, scale, opacity and size, and a light's energy, range and colour, are read once at setup into a `VfxCurves`. Placing a 3D layer or lighting a light is then one C++ call (`Base.curves`, slots `Base.SLOT_*`; the GDScript is the twin).

**Which path a layer takes.** A layer is driven on the GPU when all of these hold:
- It's 3D.
- It's a sprite, a mesh shell, a particle burst, or a straight or sagging beam (see the beam note below).
- It doesn't follow a point (`follow`), span two points (`span`) or have a parent burst.
- It has no position curve. Rotation curves are fine: the shader turns it.
- Every value is a plain number, or a curve of plain numbers. A colour curve keeps it on the CPU.
- The effect has no hit stop or style time warp. Held effects (`sustain`) are fine: their intro, looped window and outro are worked out in the shader.
- For bursts: no anchor emitter, no wake (`leave_behind`), no children, and no sustain mode.

**Beams** are a fixed strip that the vertex shader places from the beam's two ends, its sag and its width, facing the camera. The ends still come from the CPU, because they follow points, but only as four values when they change; the strip is never rebuilt. Jagged beams are built as strips by `VfxStrips`.

**Lights** stay on the CPU. Godot sets a light's energy on the CPU.

**`MVFX_GPU=0`** (the environment variable, or `Core.gpu_enabled = false`) draws everything on the CPU, as before route B. Use it to compare the two paths.

## The GPU clock in a shader

```glsl
global uniform float mvfx_clock;                 // seconds, advanced once a frame
instance uniform float u_clock_origin;           // the clock reading when the effect's time was u_time_base
instance uniform float u_time_base;
instance uniform float u_clock_rate;             // the effect's speed; 0 when stopped
instance uniform float u_clock_fps, u_clock_phase;   // frame steps
float mvfx_t() { float t = u_time_base + (mvfx_clock - u_clock_origin) * u_clock_rate; /* stepped */ return t; }
```

From `mvfx_t()`, the generated code applies the effect's loop or held clock, the layer's start, life and tail, and its curves, the same way `core.apply` does on the CPU (`ShaderCompiler.gpu_time_code`, `_gpu_block`, `_gpu_vertex`).

Curves are compiled as piecewise functions with the same eases as `Values.ease_fn`. If the effect's time and the clock part (the speed changed, the clock wrapped, a frame was missed), the core notices on its next update and sets the values again.

## Making and reusing effects

- **Building** a copy takes 0.35–2 ms once its effect has been loaded.
- **The first copy** of an effect in a session compiles its shaders: 100–400 ms. `VfxManager` warms up its cue set's effects when it starts, so players don't pay that.
- **Pooling:** an effect that ends goes back to a pool, up to `VfxManager.pool_per_effect` (16) per file. The next cue of that file reuses it, with its seed, frame steps, size, held state and GPU placement reset.
- **Shared materials:** copies of a GPU-driven sprite or shell share one material, since their clocks are per node. Bursts keep a material per copy for their motion values.

## What it costs

`tools/vfx/measure_cpu.gd` measures 50 copies alive, per copy per frame. The figures below are from 2026-12-02, on the owner's PC.

| Effect | Before the work | Now | Now, on twos |
|---|---|---|---|
| Eldritch bolt (projectile) | 1,650 µs | 160 µs | 71 µs |
| Missile dart (projectile) | 800 µs | 98 µs | 43 µs |
| Eldritch cast | 149 µs | 90 µs | 31 µs |
| Eldritch impact | 140 µs | 46 µs | 17 µs |
| Shield (held) | 200 µs | 53 µs | 22 µs |
| Guard (held) | 54 µs | 19 µs | 9 µs |
| Dash | 65 µs | 14 µs | 8 µs |

**What's left on the CPU:**
- Projectiles' jagged beams (built as strips by `VfxStrips`) and their beams' glue. Each beam passes its ends to the shader only when they change.
- The core's own per-frame bookkeeping: events, frame steps and culling. Each point is worked out once per redraw.
- Bursts' own values, and 2D layers, still read in GDScript.

Route A ported the layer values and lights; the rest can move the same way when a game needs it.

GPU cost is a few hundredths of a millisecond per effect (`tools/vfx/measure.sh`). The graphics settings proposal deals with it on weaker machines.

## Keeping an effect cheap

- **Prefer layers that only depend on time.** Place a sprite with a constant position and animate its size, opacity and rotation with curves. Every one of those runs on the GPU.
- **Use `follow` only where a layer must ride something that moves** (a hand, a projectile's head). Each following layer costs the CPU every frame.
- **Use number curves, not colour curves, in materials.** Mix two palette colours by a number curve instead (`"op": "mix"` with a curve as `t`).
- **Keep beams straight or sagging where you can.** A jagged beam is rebuilt on the CPU on each strike.
- **Use lights sparingly.** Each costs the CPU every frame and the GPU on everything it lights.

## Checking

| Tool | What it checks |
|---|---|
| `bash tools/vfx/compare_gpu.sh <effects>` | Renders each effect on both paths and compares the frames pixel by pixel. They must match within 24 levels in all but 0.1% of pixels; today every house effect matches within 4. Run it after any change to the shader compiler or the GPU path. |
| `tools/vfx/measure_cpu.gd` | CPU cost per effect: the first spawn, warm spawns, and the update every frame or on twos (`PROBE_RATE=12`) |
| `bash tools/vfx/measure.sh <effects>` | Frame and GPU time with many copies on screen |
| `vfx_selftest` | Keying, rollback, budgets, frame steps, GPU-driven layers, shared materials, pooling |
| `vfx_native_selftest` | `VfxStrips` against its GDScript twin |
