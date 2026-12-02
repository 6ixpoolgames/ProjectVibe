# VFX tools: changelog

Newest first.




## 2026-12-02: MP4 previews, the effect inspector, cost history

- **MP4s:** `make_previews.py` writes an MP4 beside each preview GIF when `imageio-ffmpeg` is installed: full colour, about half the GIF's size, and steppable or slowed in a video player. The dashboard card shows the MP4 when there is one.
- **The effect inspector:** `inspect_effects.gd` builds every house effect at Ultra, Medium and Low and records, per layer, where it runs (GPU or CPU, and why) and what each preset builds. The card shows it as a table, with CPU layers and dropped layers marked. The dashboard buttons refresh it.
- **Cost history:** each new `measure_cpu` run is kept, with the commit it ran on, in `measure_history.json` beside the card (the last 30). The card shows the last six side by side and marks an effect that grew by more than 10%. It's drawn as charts (the dashboard's chart section), grouped by size: projectiles and casts, impacts and shields, and abilities. Video items carry their frame rate, so the player's frame step is one frame.
## 2026-12-02: the dashboard card

- **`dashboard_card.py`** writes VFX's card for the studio dashboard:
  - galleries of every effect's latest preview, Ultra beside Low, the GPU path beside the CPU path, and the game sample;
  - a CPU cost table, with the last measure beside it and regressions in red;
  - the backlog and the owner's open decisions, kept in `notes.json` beside the card.
- **`dashboard_run.sh`** runs the dashboard's VFX buttons (re-render, compare, quality, measure, record the sample) and rewrites the card. They're listed in `tools/dashboard/actions.json`.
## 2026-12-02: quality variants; close-up and high-resolution measures

- `quality_variants.py` writes copies of effects with the planned quality dials applied (lights off, roles dropped, glow size, particle density, noise octaves, and the Medium and Low presets), so their cost can be measured before the dials exist.
- `measure.sh`:
  - `VFX_MEASURE_CLOSE=1` stacks the copies close to the camera, the fill-rate case;
  - `VFX_MEASURE_SIZE` sets the resolution (3840x2160 stands in for a weaker GPU).
## 2026-12-02: measure_cpu reports the first spawn apart

- `measure_cpu.gd` spawns one copy first (it compiles the shaders), then measures warm spawns and updates. It had averaged the cold spawn into every copy.

## 2026-12-02: compare_gpu

- `compare_gpu.sh` renders effects with GPU-driven layers and all on the CPU (`MVFX_GPU=0`), and compares the stills pixel by pixel. It fails if a still is off by more than 24 levels in more than 0.1% of its pixels.

## 2026-12-02: measure_cpu

- `measure_cpu.gd`: what each effect costs the CPU per frame (spawn, and update per copy per frame with 50 alive), every frame or on twos (`PROBE_RATE=12`). It's how the C++ port and the GPU curves are compared.

## 2026-12-02: previews on twos

- `preview.sh` renders effects at the game's effect frame rate, 12 by default (`VFX_PREVIEW_FRAME_RATE`; 0 is smooth). `vfx_preview.gd` takes `--frame-rate`.

## 2026-12-02: infernal runes

- `make_runes.py` gains the `infernal` script: demonic marks, all sharp angles. Barbed stems and tridents (a low crossbar makes an inverted cross), horned crescents over a stake, slit eyes in spiked diamonds, jagged spines, and thorns. The eldritch blast's seal uses it.

## 2026-12-02: code review fixes

- `preview.sh` removes only the raw frames of the effects it renders, not every `*.rgb` where `VFX_PREVIEW_OUT` points.
- `make_previews.py` skips JSON that isn't a recording's description, and names a recording after its file when the JSON has no `name`.

## 2026-12-01: a sidecar's length is recorded in full

- **A sidecar's `"seconds"` is now recorded in full,** even after the effect ends, so a figure's clip that outlasts its effect is seen to the end. The dash's sidecar plays the courier's hand-keyed `Dash` clip under the effect.

## 2026-12-01: figure height by art's measure

- `reference_figure.json` gains `model_height`, the model's skull-top height in its own units. The figure scales by `height / model_height` and prints its height to the top of the hair. Fitting the whole bounds (hair and shoes included) is now only the fallback.

## 2026-12-01: the rune generator grows up

- **`make_rune_strip.py` is now `make_runes.py`,** with three modes: `strip` (as before), `atlas` (a grid of single glyphs) and `seal` (a whole magic circle). All glyphs are built from one stroke model, ordered polylines.
- **New scripts:** `celestial` (constellations) and `eldritch` (hooks and spirals), beside `carved` and `sigil`. `mixed` picks among `--styles`.
- **Write-on channels:** g holds the stroke order and b the glyph order. After shrinking, both are un-premultiplied by the ink's coverage and padded 6 px past each stroke. Without that, texture filtering and mipmaps blended the order with the black background, and every stroke's outline appeared before the stroke itself.
- **`--line`** for line weight, and **`--canvas`** to centre a seal in a wider cell.
- **The preview:**
  - `VFX_PREVIEW_STILLS` writes exact-time stills.
  - The sidecar's `"view"` sets the camera direction.

## 2026-12-01: the courier as the figure; rune strips

- **The figure is the courier:**
  - Her model is loaded at run time from outside the repository, per `reference_figure.json`: fitted to 1.60 m, turned by its `front`, and playing a clip.
  - Socket points bind to her bones each frame, so a palm effect follows her hand as in the game.
  - The sidecar's `"clips"` schedules clips over time (raise, hold, lower).
  - The mannequin remains as the fallback.
  - Known limit: with an animated figure the empty-stage trim can't find the end, so held effects' GIFs keep about a second of tail.
- **`make_runes.py`:** seeded strips of invented runes (carved, sigil or mixed, with optional rails), 1024×64 to keep within the texture limit.

## 2026-12-01: reference figure, moving points, comparisons, measure

- **The preview:**
  - A 1.60 m reference mannequin, facing −Z with a visor on its front, appears when an effect stands on the ground.
  - A sidecar (`<name>.preview.json`) moves points along paths, makes points trail others, and sets the length and framing. The dart now flies in its preview.
- **`preview.sh --compare`** writes the last preview beside the new one as `<name>_compare.gif`. Each side is at three quarters, to stay light on a phone. Pillow merges identical frames when it saves a GIF, so the old GIF's frames are expanded by their durations to stay in step.
- **`measure.sh` and `vfx_measure`** report the first-spawn cost, plus frame and GPU time per effect with many copies on screen. Frame time is wall-clock, from the frame count: Godot's `TIME_PROCESS` monitor doesn't follow single frames when the frame rate is uncapped (it read 2.6 ms on an empty stage at 2,700 fps).

## 2026-12-01: scaled effects

- `vfx_preview.gd` frames an effect by its `preview` block times its `scale`, since the block is written in the effect's own units.

## 2026-12-01: validate and preview

- `validate.sh` and `vfx_validate.gd` run the addon's check, then the house rules:
  - **Errors:** an effect that isn't 3D, a name that doesn't match its file, no comment or preview block, screen flashes, hit stop or shake.
  - **Warnings:** full-screen layers, and anything over the provisional budgets (12 layers, 3 s one-shots).
- `preview.sh`, `vfx_preview.gd` and `make_previews.py` render a batch of effects in one Godot launch, as GIFs and contact sheets.
  - They replace upstream's loop, which opened a window for each render.
  - Each render uses a fixed seed and a fixed frame rate, and frames the effect from its `preview` block.
  - Godot doesn't pass `--fixed-fps` on to scripts, so the frame rate is also given as `--fps`.
  - A player can outlast what it draws, so the first frame stored is the empty stage, and trailing frames that match it are cut.
