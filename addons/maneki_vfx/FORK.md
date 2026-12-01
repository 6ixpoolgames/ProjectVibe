<!-- Written by Claude (claude-opus-5-5), 2026-12-01: what this fork of maneki-vfx keeps and changes. History: docs/vfx/CHANGELOG.md. -->

# maneki-vfx: this project's fork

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

The rest of the fork work list is in the proposal, §8.

The examples include screen flashes, hit stop and shake, which the house rules forbid. They're starting points, not house effects.
