<!-- Written by Claude (claude-opus-5-5), 2026-12-01: what this fork of maneki-vfx keeps and changes. History: docs/vfx/CHANGELOG.md. -->

# maneki-vfx: this project's fork

How the runtime works now, after this fork's performance changes (which layers run on the GPU, the clock, pooling, beams in shaders): [docs/vfx/VFX_RUNTIME.md](../../docs/vfx/VFX_RUNTIME.md).

Forked from **maneki-vfx 0.2.0** (https://github.com/francosae/maneki-vfx, MIT; its licence is [LICENSE](LICENSE)), as agreed in [docs/vfx/VFX_PROPOSAL.md](../../docs/vfx/VFX_PROPOSAL.md). Fixes from upstream are picked over by hand; note each one in `docs/vfx/CHANGELOG.md` with the upstream version it came from.

**Kept unchanged:** the runtime (`maneki_vfx.gd`, `runtime/`), the catalog, the built-in styles, the textures and the examples.

**Left out:**
- the editor plugin (`plugin.gd`, `plugin.cfg`),
- the installer and its `ManekiVfx` autoload. The project keeps autoloads to a minimum, so code preloads `maneki_vfx.gd` and calls its static API.
- the authoring tools (`tools/`), replaced by the project's own `tools/vfx/` (validate, preview),
- the agent skill, replaced by `docs/vfx/VFX_STANDARDS.md` and the `vfx-authoring` skill.

**Changes to the runtime:**
- **`"scale"`,** a top-level effect field (3D, default 1). It sizes the whole effect through the root node, so an effect made at another size fits without rewriting its lengths. A game's spawn scale multiplies it. Lights scale their range by their node's scale, since Godot doesn't (`runtime/light.gd`). Changed: `catalog/catalog.json`, `runtime/player_3d.gd`, `runtime/light.gd`.

- **Warm-up draws before it frees:** `warm_up()` frees its viewport after a frame has drawn (`RenderingServer.frame_post_draw`), not on the next `process_frame`, which comes before drawing, so nothing was compiled. Changed: `maneki_vfx.gd`.

- **Frame rate (animating on twos):** `frame_rate` is a top-level effect field (0 by default), and `options.frame_rate` / `frame_phase` in `create()`. A stepped effect's clock runs on, but it's drawn only on each step and held between, so it costs a redraw per step, not per frame. An effect's own rate above 0 wins over the game's. Points that follow a node (a socket) or were moved still redraw every frame, at the held time, so the effect keeps up with what it's on. Changed: `runtime/core.gd` (`set_frame_rate`, `_stepped`, `process`), `runtime/player_3d.gd`, `maneki_vfx.gd`, `catalog/catalog.json`.
- **One redraw per frame for moved points:** `set_point` and `bind_point` on a playing, processing effect no longer redraw at once; the next process draws once. A projectile moves three points a frame, which had cost four full redraws. Changed: `runtime/core.gd` (`_redraw`).

- **Life curves compiled into shaders (route B, step 1):** a material value that is a curve of plain numbers (float or vec2) over the layer's life is compiled into the generated shader as a function of `u_life` (`shader_compiler.gd`: `_curve_function`, `CURVE_EASE` matching `Values.ease_fn`), under a macro with the uniform's old name, so node code is unchanged. The CPU no longer evaluates and uploads it each redraw. An emission curve keeps the style's scale as `u_emission_k`, set once. Colour curves stay uniforms (the palette is applied later). Changed: `runtime/shader_compiler.gd`, `runtime/material_binding.gd`.

- **Beams in C++** (gameplay-net, the VFX split's part A: the CPU work the shader move leaves): `beam.gd` builds its strip and its jagged lines with `VfxStrips` (native/src/vfx/) when the library is there, and keeps its GDScript as the twin (`_displace_gd`, `_build_gd`; `Beam.use_native` off compares). The same numbers; a forked jagged beam's per-frame rebuild went from 670 to 28 us. Test: `assets/scripts/vfx/tests/vfx_native_selftest`. Changed: `runtime/beam.gd`.

- **GPU-driven layers (route B, step 2):** a 3D sprite or mesh shell that only depends on time is driven by its shader. That means no following or spanning points, no position curve, and no rotation curve unless it's a billboard. Every value must be plain numbers or curves of them, in an effect with no sustain, hit stop or style time warp. The shader reads a global effects clock (`runtime/clock.gd`: the `mvfx_clock` global shader value, advanced once a frame by the processing delta, so it pauses and follows the time scale). The rest is set at play, seek, stop or a frame rate change: the clock reading, the effect's time then, its speed, and its frame steps. From those the shader works out the layer's time, life, alive window, opacity, and size, scale and roll curves, as `core.apply` would. The core places such a layer once, then skips it each frame. If the two clocks part, it re-syncs. Changed: `runtime/clock.gd` (new), `runtime/shader_compiler.gd` (`_gpu_block`, `_gpu_vertex`, `GPU_COMMON`), `runtime/layers.gd` (`_gpu_options`, `_gpu_place`, `gpu_sync`), `runtime/core.gd` (`_gpu_sync`, the apply loop, `process`), `runtime/material_binding.gd` (`has_cpu_curves`).

- **GPU-driven bursts (route B, step 3):** a particle burst that only depends on time runs on the same clock. That means no parent or children, anchor emitter, wake, sustain mode, following or spanning, and no position, rotation or scale curve. Its shader is the burst shader with its clock, emission and opacity curves compiled in (`Burst._gpu_shader_code`, sharing `ShaderCompiler.gpu_time_code`). It's placed once; on each draw only gravity is turned into its space if the effect has turned (`gpu_refresh`). The clock's step values are `u_clock_fps` and `u_clock_phase`, so they don't collide with a burst's flipbook `u_fps`. Changed: `runtime/burst.gd`, `runtime/shader_compiler.gd`, `runtime/core.gd`.

- **File dates read once a second:** the effect cache and the texture cache look at their files' modified dates at most once a second per entry or path, not on every spawn. Reading them cost about 0.45 ms per spawn in debug builds; an effect edited while the game runs still reloads. Changed: `runtime/effect_cache.gd` (`_current`, `RECHECK_MSEC`), `runtime/material_binding.gd` (`load_texture`).

- **Held effects and turning layers on the GPU (route B, step 4):**
  - A held effect's clock is in the shader (`Sustain.clocks` without hit stops): the intro, the window looping until `u_sustain_passes` (-1 while held) is set on release, then the outro.
  - Layers with rotation curves turn in the vertex shader (Godot's YXZ order).
  - `Core.gpu_enabled` (environment `MVFX_GPU=0`) draws everything on the CPU, for comparing the two paths (`tools/vfx/compare_gpu.sh`).
  - Changed: `runtime/shader_compiler.gd` (`gpu_clock_expr`, the sustain clock, the rotation step), `runtime/layers.gd`, `runtime/burst.gd`, `runtime/core.gd` (`gpu_sustain`, `gpu_enabled`, release and loops sync, the sustained loop's GPU branch).
- **One update pass for every effect** (gameplay-net): players no longer update in their own `_process`. Each joins a single pass when it enters the tree (`runtime/runner.gd`), and that pass runs on the tree's `process_frame`. The camera's frustum is worked out once a frame for every effect's off-screen check. A player the game pauses or disables is skipped. A test or measure that drives a player by hand sets it disabled and calls its `_process`. A moved point waits for the next update when the pass will draw the effect this frame, and redraws at once otherwise. Each layer's start, life and own style are read from its definition once, at setup, rather than every frame (`Base.start`, `life`, `own_style`, `kind`, `tail_once`). The loop costs about 5% less (dash 12.8 to 12.3 µs per copy per frame, impact 46.6 to 43.1). This is where a C++ update would take over. Changed: `runtime/runner.gd` (new), `runtime/player_3d.gd`, `runtime/player_2d.gd`, `runtime/core.gd` (the apply loop, `off_screen`, `_redraw`), `runtime/layers.gd`.

- **Shared materials:** the GPU clock values are `instance uniform`s set on each copy's node (`set_instance_shader_parameter`), so all copies of a GPU-driven sprite or shell share one material (`_made("binding_gpu")`), with its constants set once. Bursts keep a material per copy for their motion block, but their clock is per node too. Changed: `runtime/shader_compiler.gd` (`GPU_CLOCK`), `runtime/layers.gd` (`_bind`, `gpu_sync`, `_gpu_place`), `runtime/burst.gd` (`gpu_sync`).

- **Beams in the vertex shader:** 3D straight and sagging beams are a fixed strip (`Beam.strip_mesh`, shared per effect file and layer), placed by the vertex shader each frame from instance uniforms: their ends, sag and width, in the node's space. The width-along curve and the camera-facing side are also worked out in the shader (`ShaderCompiler._beam_block`, `BEAM_VERTEX`). The CPU sets those four values only when they change; no strip is rebuilt. Jagged beams are still built as strips (VfxStrips, gameplay-net's C++), as is everything with `MVFX_GPU=0`. Renders match the strips pixel for pixel. Changed: `runtime/beam.gd` (`in_shader`, `strip_mesh`, `_shader_ends`), `runtime/shader_compiler.gd`.

The rest of the fork work list is in the proposal, §8.

The examples include screen flashes, hit stop and shake, which the house rules forbid. They're starting points, not house effects.
