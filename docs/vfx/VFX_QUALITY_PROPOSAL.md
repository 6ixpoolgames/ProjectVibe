<!-- Written by Claude (claude-opus-5-5), 2026-12-02: VFX quality settings, proposed and approved. History: docs/vfx/CHANGELOG.md. -->

# VFX quality settings

**Status:** proposed by the vfx instance and approved by the owner on 2026-12-02, after the effects performance work (route B on the GPU, route A in C++; [VFX_RUNTIME.md](VFX_RUNTIME.md)). Step 1 (measuring) and step 2 (the presets and the build-time dials) are done: `VfxQuality` in `assets/scripts/vfx/`. Next: hooking the presets into the settings menu with ui-dialogue.

**The goal:** effects scale down on weaker GPUs through a few dials, grouped into presets for the graphics settings menu. Gameplay information is never lost: a telegraph, a guard and an impact still read on the lowest preset.

## What costs the GPU

The CPU side is handled separately: route B moved time curves onto the GPU and route A ports the rest to C++. Effect frame steps (12 fps, "on twos") save CPU, not GPU, since the GPU still draws every frame, so they aren't a graphics setting.

On the GPU, from most to least expensive:

1. **Overdraw.** Almost every layer is a see-through quad, and each pixel it covers is shaded again for every layer stacked on it. A large soft glow near the camera can cost more than every particle in the scene. This is the main lever.
2. **Lights.** A few effects carry a small point light (the casts, the bolt, the impacts, the shield). On Godot's mobile renderer each light also adds work to every lit object it reaches.
3. **Particle counts.** Bursts move entirely on the GPU, so the cost is the number of quads, plus each one's overdraw.
4. **Shader complexity.** Noise octaves (each one another noise lookup), texture lookups, and per-pixel maths such as the rune ring's per-glyph reveal.
5. **Screen distortion.** A layer that reads the screen back. It's costly, though the house effects barely use it yet.
6. **Post-process bloom.** A scene setting, not an effect's, but effects lean on it; it belongs in the same menu.

## The dials

Every layer already has a role: core, glow, sparks, smoke, debris, flash, distortion, ground, ambient, trail or light. The runtime's style system can drop layers by role. So quality is one resource, `VfxQuality`, with presets made of these dials:

| Dial | What it does | Applied |
|---|---|---|
| **Particle density** | Scales each burst's `count` and `rate` | When the effect is built |
| **Effect lights** | All, hero effects only, or none | When built |
| **Dropped roles** | Layers of these roles aren't built | When built |
| **Glow size** | Scales the size of glow and halo layers | When built (folded into size) |
| **Noise detail** | Caps noise octaves in the generated shaders | When compiled |
| **Distance falloff** | Scales the budget classes' `max_distance` | When a cue plays |
| **Max live effects** | `VfxManager.max_live_total` | When a cue plays |
| **Screen distortion** | Distortion layers on or off | When built |

Every dial applies when an effect is built, compiled or played, never per frame. Changing quality rebuilds the cached effects and empties the pool.

## Measured (step 1, 2026-12-02)

Each dial was emulated on copies of the 13 house effects (`tools/vfx/quality_variants.py`) and measured with `tools/vfx/measure.sh` on the owner's PC, in three set-ups:
- a spread grid of 30 at 1280×720;
- 12 stacked close to the camera (`VFX_MEASURE_CLOSE=1`), where overdraw shows;
- the close set-up at 3840×2160 (`VFX_MEASURE_SIZE`): nine times the pixels to fill, as a stand-in for a weaker GPU.

| Dial | What it saved | Verdict |
|---|---|---|
| **Effect lights off** | 12–58% of a lit effect's frame cost: missile hit 58%, ground seal 44%, shield 34%, casts 12–32%. That's CPU and driver time, which every machine pays | **The dial that matters most** |
| **Ambient and smoke dropped** | 38–50% on effects that have such layers (shield, ground seal); nothing on the rest | **Worth having** |
| **Glow size 0.6** | GPU only, on large effects at high resolution: the shield 16% at 4K; too small to measure elsewhere | **Worth having on Low** |
| **Particle density 0.35** | Nothing measurable, even at 4K close up: our bursts are small | **Not in the presets for now.** Build it if an effect with heavy particles arrives |
| **Noise octaves ≤ 1** | Nothing measurable | **Not in the presets for now** |

**What costs the GPU at all:** large screen coverage. At 4K close up, the shield (its bubble and wards) costs 0.10 ms per copy and the smash telegraph (a large ground shape) 0.04 ms; everything else costs under 0.02 ms. Coverage, not particles or shader detail, is what a weak GPU will feel. Authors should keep big layers few and soft.

## Presets (from the measurements)

| Dial | Ultra | High | Medium | Low |
|---|---|---|---|---|
| Effect lights | all | hero only | none | none |
| Dropped roles | none | none | ambient, smoke | ambient, smoke, distortion |
| Glow size | 1.0 | 1.0 | 1.0 | 0.7 |
| Distance falloff | 1.0 | 1.0 | 0.7 | 0.5 |
| Max live effects | 96 | 96 | 64 | 40 |
| Screen distortion | on | on | off | off |

Particle density and noise detail are left out until an effect needs them (see the measurements above). The first proposal's table follows for the record.

## Built (step 2)

- **`VfxQuality`** (`assets/scripts/vfx/VfxQuality.gd`): a resource with `VfxQuality.preset(&"low")` and the rest, holding the dials above. `VfxManager.quality` holds the current one; `VfxManager.set_quality()` changes it. New effects use it, and the runtime's cache and the pool are emptied.
- **When an effect is built,** the runtime leaves out lights, distortion and the dropped roles. `core` and layers marked `"keep": "always"` stay, and a layer's own `"drop_below": "<preset>"` is honoured.
- **Glow sprites** (halos, flares) shrink by `glow_scale`. Glow shells and decals keep their size, since they can show what an effect covers (the shield's bubble).
- **Lights at High** are kept for the hero's cues only. The pool keeps effects with and without lights apart.
- **Distance falloff and max live** apply when a cue plays.
- **Checking:** `VFX_PREVIEW_QUALITY=low bash tools/vfx/preview.sh <effects>` renders a preset; `--compare` shows it beside the last render.

## Presets as first proposed

| Dial | Ultra | High | Medium | Low |
|---|---|---|---|---|
| Particle density | 1.0 | 1.0 | 0.6 | 0.35 |
| Effect lights | all | hero only | none | none |
| Dropped roles | none | none | ambient, smoke | ambient, smoke, distortion, secondary glows |
| Glow size | 1.0 | 1.0 | 0.8 | 0.6 |
| Noise detail (octaves at most) | as authored | as authored | 2 | 1 |
| Distance falloff | 1.0 | 1.0 | 0.7 | 0.5 |
| Max live effects | 96 | 96 | 64 | 40 |
| Screen distortion | on | on | off | off |

## Rules

- **Hero effects stay whole at every preset:** the local player's own cues, in the `hero` budget class.
- **Gameplay layers stay at every preset:** a telegraph's shape and timing, a guard's barrier, an impact's core. They're authored with role `core`, which is never dropped.
- **Authors can override one layer:**
  - `"keep": "always"` builds it at every preset;
  - `"drop_below": "medium"` drops it under that preset.

  This is for when a role-based rule gets one effect wrong. Both fields are to be added to the fork's catalog.
- **Previews show presets side by side.** `preview.sh` gains a quality option, so every effect can be checked at Ultra and Low together, like `compare_gpu.sh` does for the two paths.

## Steps

1. **Measure.** Extend `tools/vfx/measure.sh` (GPU time with many copies) to toggle each dial and report what it saves, for every house effect. Bring the owner a ranked table and proposed presets.
2. **Build.** Add `VfxQuality` and the build-time dials (density, roles, lights, noise detail, distortion) with the per-layer overrides. Send Ultra-against-Low comparison GIFs of every effect.
3. **Scale.** Add glow size and distance falloff.
4. **Settings menu.** Hook the presets into the settings menu with ui-dialogue, beside bloom. Optionally add an "auto" preset that steps down when frame time stays over budget.
