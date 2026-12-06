<!-- Written by Claude (claude-opus-5-5), 2026-12-06. History: CHANGELOG.md beside this file. -->

# Rendering

How the game is lit and drawn: the house rendering setup, and later the cel lighting model, outlines and graphics presets.
The design is `docs/rendering/RENDERING_PROPOSAL.md`, agreed by the owner on 2026-12-06. Owner: vfx.

## The rendering rig

`assets/scenes/rendering/rendering_rig.tscn` (`RenderingRig`) is the sun and environment every scene starts from. Instance it
in a level or sample instead of adding a `DirectionalLight3D` and `WorldEnvironment` of your own. Every sample does.

| Part | What it is |
|---|---|
| `Sun` | A directional light with shadows, 4 cascades. `shadow_distance` on the rig sets how far its shadows reach (120 m by default; the terrain and streaming samples use 2000) |
| `WorldEnvironment` | `assets/scripts/resources/rendering/house_environment.tres`, which is also the project's default environment, so a scene with no environment of its own still gets it |

The house environment:
- **Tonemapping:** Linear, so painted colours stay as picked, with glow on.
- **Ambient light:** a low, flat colour. Cel shadows will take their colour from the shadow tint, not from sky light.
- **Fog:** depth fog toward the horizon colour, from 150 m.
- **Off:** global illumination, ambient occlusion and screen-space reflections.

**Project settings** (`project.godot`, rendering):
- Forward+.
- Soft shadow filter very low on both sun and lamps (crisp edges; the ramp will set softness).
- MSAA 4x and FXAA, no TAA.
- The house environment as the default.

These are the High/Ultra baseline. The graphics presets will change them at run time.

Scenes that light themselves on purpose keep their own setup: the face reel and face sample (close-up studio lighting), and
samples that build a stage in script (character physics, retargeting, audio rooms, VFX abilities, the replay viewer).
