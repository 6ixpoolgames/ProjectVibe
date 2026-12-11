# Rendering: changelog

Newest first. Design: `docs/rendering/RENDERING_PROPOSAL.md`.

## 2026-12-06: step 1, the rendering rig

- New `RenderingRig` and `assets/scenes/rendering/rendering_rig.tscn`: the house sun and environment.
- New `assets/scripts/resources/rendering/house_environment.tres`: Linear tonemapping, glow, low flat ambient, depth fog.
- The samples that had the old boilerplate sun and environment now instance the rig, keeping their shadow distances:
  arena, faction arena, HUD test, nav marker, nav test, net, pawn, streaming, terrain marker, terrain and tick pawn.
- `project.godot`:
  - The Mobile-only shadow setting is gone, and the soft shadow filter is very low.
  - MSAA 4x and FXAA are on.
  - The default environment is the house one.

## Refactor table

| Tag | Where | What and why |
|---|---|---|
