<!-- Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md. -->

# VFX tools

Tools for making visual effects. The rules they check are in [docs/vfx/VFX_STANDARDS.md](../../docs/vfx/VFX_STANDARDS.md). Both take the run lock through `tools/godot_run.sh` in shared mode, so they run beside tests. Set `TEST_LOCK_WHO` first. Effect paths may be inside the project or anywhere else (drafts in `art/wip/vfx/`).

| Command | What it does |
|---|---|
| `bash tools/vfx/validate.sh <effects...>` | The addon's own check plus the house rules (`vfx_validate.gd`). Headless, a few seconds; exits 1 on any error. |
| `bash tools/vfx/preview.sh <effects...>` | Renders every effect given in one Godot window (`vfx_preview.tscn`), then `make_previews.py` turns the frames into `<name>.gif` and `<name>_sheet.png`. Seed 1, a fixed 25 fps and the effect's `preview` block, so a preview is the same every run. |

**Preview settings,** as environment variables:
- `VFX_PREVIEW_OUT`: the folder, default `build/vfx_previews`.
- `VFX_PREVIEW_SIZE`: the frame size, default `480x360`.
- `VFX_PREVIEW_FPS`: the frame rate, default `25`.

**How it frames an effect:** the camera looks from the front of a character facing −Z, a little to its right and above, at the effect's `preview.center`, and fits `preview.extent`. A dark floor with a metre grid sits at `preview.ground`. Held effects play `preview.loops` passes; looping ones play for that many durations. Trailing frames where nothing is drawn are cut.

**Rendering can't be headless:** Godot needs a GPU and a window to draw shaders.

**`make_previews.py` needs Pillow and numpy:** `python -m pip install --user pillow numpy`.
