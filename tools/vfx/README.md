<!-- Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md. -->

# VFX tools

Tools for making visual effects. The rules they check are in [docs/vfx/VFX_STANDARDS.md](../../docs/vfx/VFX_STANDARDS.md). Both take the run lock through `tools/godot_run.sh` in shared mode, so they run beside tests. Set `TEST_LOCK_WHO` first. Effect paths may be inside the project or anywhere else (drafts in `art/wip/vfx/`).

| Command | What it does |
|---|---|
| `bash tools/vfx/validate.sh <effects...>` | The addon's own check plus the house rules (`vfx_validate.gd`). Headless, a few seconds; exits 1 on any error. |
| `bash tools/vfx/preview.sh [--compare] <effects...>` | Renders every effect given in one Godot window (`vfx_preview.tscn`), then `make_previews.py` turns the frames into `<name>.gif` and `<name>_sheet.png`. Seed 1, a fixed 25 fps and the effect's `preview` block, so a preview is the same every run. `--compare` also writes `<name>_compare.gif`: the last preview beside this one. |
| `bash tools/vfx/compare_gpu.sh <effects...>` | Renders each effect with its layers driven on the GPU and all on the CPU (`MVFX_GPU=0`), and compares the stills pixel by pixel. Fails when they part by more than 24 levels in more than 0.1% of the pixels. Run it after any change to the shader compiler or the GPU path ([docs/vfx/VFX_RUNTIME.md](../../docs/vfx/VFX_RUNTIME.md)). |
| `bash tools/godot_run.sh --path . --resolution 1280x720 -s res://tools/vfx/measure_cpu.gd` | What each effect costs the CPU: the first spawn (it compiles the shaders), warm spawns, and the update per copy per frame with 50 alive. `PROBE_RATE=12` measures on twos. Runs alone, like every measure. |
| `python tools/vfx/dashboard_card.py` | Writes VFX's card for the studio dashboard (`tools/dashboard/README.md`): `../dashboard/vfx/card.json` and its GIFs, from the latest renders and measures in `build/` (previews, Ultra beside Low, GPU beside CPU, the game sample, `measure_cpu` costs with the last measure beside them), plus the status, backlog and decisions kept by hand in `../dashboard/vfx/notes.json`. GIFs over about 2 MB are shrunk for phones. |
| `bash tools/godot_run.sh --shared --headless --path . -s res://tools/vfx/inspect_effects.gd` | The effect inspector's data (`build/vfx_inspect.json`): every house effect built at Ultra, Medium and Low through the runtime. It lists each layer's type and role, whether it runs on the GPU or the CPU (and why it's on the CPU), and which presets build it. |
| `bash tools/vfx/dashboard_run.sh <what> [effect]` | The dashboard's VFX buttons (`tools/dashboard/actions.json`): `preview`, `compare`, `quality`, `measure` or `ingame`, for one effect or `all`, through the project's run tools, then the card is rewritten. |
| `bash tools/vfx/measure.sh <effects...>` | What effects cost (`vfx_measure.tscn`): the first spawn (loading and compiling shaders), then frame time and GPU time per effect with 20 copies on screen (`VFX_MEASURE_COPIES`, `VFX_MEASURE_SECONDS`). Takes the run lock alone, like every measure; writes `build/vfx_measure.json`. |

**Preview settings,** as environment variables:
- `VFX_PREVIEW_OUT`: the folder, default `build/vfx_previews`.
- `VFX_PREVIEW_SIZE`: the frame size, default `480x360`.
- `VFX_PREVIEW_FPS`: the frame rate, default `25`.
- `VFX_PREVIEW_FRAME_RATE`: the effects' own animation rate, default `12` as in the game (0 for smooth).
- `VFX_PREVIEW_QUALITY`: a graphics preset to build effects at (`low`, `medium`, `high`, `ultra`; unset builds everything). Render `ultra`, then `low` with `--compare`, to see them side by side.

**How it frames an effect:** the camera looks from the front of a character facing −Z, a little to its right and above, at the effect's `preview.center`, and fits `preview.extent`. A dark floor with a metre grid sits at `preview.ground`. Held effects play `preview.loops` passes; looping ones play for that many durations. Trailing frames where nothing is drawn are cut.

**The reference figure:** the courier, from `reference_figure.json`. It's shown by default when an effect stands on the ground (`preview.ground` 0).
- Her model is art's file, outside the repository, so it's loaded at run time (`GLTFDocument`) and never committed. On a machine without it, a faint 1.60 m mannequin stands in, facing −Z with an orange visor on its front.
- The preview fits her to the config's `height` whatever the export's scale, and turns her by its `front` to face −Z.
- She plays the config's `clip`, or what the sidecar asks for.
- **Socket points bind to her bones** each frame, as the game binds them: an effect's `palm_r` follows her right hand, and so on. The config's `sockets` maps socket names to bones; the palms use the middle-finger bones as stand-ins.

**The preview sidecar,** `<name>.preview.json` beside the effect, is read only by the preview tool, never by a game. It sets:
- `"figure"`: true or false.
- `"clip"` and `"clip_at"`: the figure's animation, and how far into it the effect starts. `"clips"` schedules several: `[[0, "ShieldRaise"], [0.4, "ShieldHold"], [2.35, "ShieldLower"]]`.
- `"points"`: points moved over time, in world metres. A path is a list of `[seconds, [x, y, z]]` keys on a smooth curve; a trailing point is `{"of": "head", "lag": 0.06}`, which sits where another point was that long ago.
- `"seconds"`: how long to record, for a looping effect.
- `"preview"`: `extent`, `center` and `ground` in world metres, replacing the effect's own framing (for a flight that goes further than the effect).
- `"view"`: the camera's direction from what it looks at, `[x, y, z]`. `[0.25, 1, -0.75]` looks down on a ground effect.

**Stills:** `VFX_PREVIEW_STILLS="0.1,0.2,0.5"` also writes `<name>_stills.png`, full-size frames at exactly those seconds. Use it for moments too quick to judge in the GIF, such as a write-on during a 0.35 s intro.

See `assets/vfx/courier/courier_missile_dart.preview.json`.

## Runes

`make_runes.py` draws invented runes from stroke rules, seeded: the same seed always draws the same thing. It's useful wherever a game wants writing that isn't a real language: magic circles, seals, wards, UI flourishes, signage.

```bash
python tools/vfx/make_runes.py strip out.png --style carved --glyphs 24 --seed 3        # a row that tiles left to right
python tools/vfx/make_runes.py atlas out.png --style sigil --grid 8x8 --cell 128 --seed 9 # one glyph per cell
python tools/vfx/make_runes.py seal out.png --style carved --points 7 --size 1024 --seed 4 # a whole magic circle
```

- **Scripts** (`--style`):
  - `carved`: stems with branches, like runes cut in stone.
  - `sigil`: alchemical marks.
  - `celestial`: constellations.
  - `eldritch`: hooks and spirals.
  - `infernal`: demonic marks (barbs, tridents, horns, slit eyes, jagged spines).
  - `mixed`: picks among `--styles` for each glyph.

  A new script is one Python function in `SCRIPTS`, returning strokes.
- **Options:**
  - `--rails`: lines above and below a strip, with ticks.
  - `--every N`: a separator mark every N glyphs.
  - `--line`: line weight. Small or far-off seals need 2–3.
  - `--canvas WxH`: centres a seal in a wider cell, for a ring of small seals.
  - `--points`, `--glyphs`, `--ticks`: a seal's star polygon, rune ring and dial.
- **Channels** (an RGB PNG):
  - **r** is the ink.
  - **g** is the order strokes are drawn in: 0..1 within each glyph, or across the whole seal.
  - **b** is each glyph's place along the strip, atlas or rune ring. It's 0 on a seal's rings and star, so `b > 0` marks the runes.

  The order values are un-premultiplied and padded out past each stroke, so filtering never reveals a stroke early.
- **Writing itself:** to make runes write themselves, sample with `"channel": "rgba"`, then show `tex.r` where `tex.g` (plus a share of `tex.b`, for glyph after glyph) is below a progress curve. `write_on()` in `assets/vfx/courier/make_shield.py` and the seal in `assets/vfx/common/make_rune_seal.py` both do it.
- **Wrapping round a ring:** `rune_band()` (strips) and `seal_ring()` (a seal repeated round a ring) in `make_shield.py`.

**Rendering can't be headless:** Godot needs a GPU and a window to draw shaders.

**MP4s:** with `imageio-ffmpeg` installed (`python -m pip install --user imageio-ffmpeg`), `make_previews.py` also writes `<name>.mp4`: full colour, about half the GIF's size, and a video player can step it frame by frame or slow it down.

**`make_previews.py` needs Pillow and numpy:** `python -m pip install --user pillow numpy`.
