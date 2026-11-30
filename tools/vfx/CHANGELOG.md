# VFX tools: changelog

Newest first.

## 2026-12-01: validate and preview

- `validate.sh` and `vfx_validate.gd` run the addon's check, then the house rules:
  - **Errors:** an effect that isn't 3D, a name that doesn't match its file, no comment or preview block, screen flashes, hit stop or shake.
  - **Warnings:** full-screen layers, and anything over the provisional budgets (12 layers, 3 s one-shots).
- `preview.sh`, `vfx_preview.gd` and `make_previews.py` render a batch of effects in one Godot launch, as GIFs and contact sheets.
  - They replace upstream's loop, which opened a window for each render.
  - Each render uses a fixed seed and a fixed frame rate, and frames the effect from its `preview` block.
  - Godot doesn't pass `--fixed-fps` on to scripts, so the frame rate is also given as `--fps`.
  - A player can outlast what it draws, so the first frame stored is the empty stage, and trailing frames that match it are cut.
