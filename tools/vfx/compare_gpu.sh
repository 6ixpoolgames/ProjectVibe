#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-12-02. History: tools/vfx/CHANGELOG.md.
# Renders effects twice, with layers driven on the GPU and all on the CPU (MVFX_GPU=0), and compares the stills pixel by
# pixel: the two paths are twins (CLAUDE.md rule 8), so they should match within a few levels of rounding.
#   bash tools/vfx/compare_gpu.sh <effects...>          # stills at VFX_PREVIEW_STILLS (default 0.1,0.3,0.6)
# Exits 1 if any still differs by more than 24 levels in more than 0.1% of its pixels. Needs a window (rendering).
set -u
cd "$(dirname "$0")/../.."
out="${VFX_COMPARE_OUT:-build/vfx_compare}"
stills="${VFX_PREVIEW_STILLS:-0.1,0.3,0.6}"
for mode in gpu cpu; do
  flag=$([ "$mode" = cpu ] && echo 0 || echo 1)
  MVFX_GPU=$flag VFX_PREVIEW_OUT="$out/$mode" VFX_PREVIEW_FRAME_RATE=0 VFX_PREVIEW_STILLS="$stills" bash tools/vfx/preview.sh "$@" >/dev/null || exit 1
done
python - "$out" "$@" <<'PY'
import sys, os
import numpy as np
from PIL import Image
out, effects = sys.argv[1], sys.argv[2:]
bad = 0
for e in effects:
    name = os.path.basename(e).replace(".vfx.json", "")
    a = np.asarray(Image.open(f"{out}/gpu/{name}_stills.png").convert("RGB")).astype(int)
    b = np.asarray(Image.open(f"{out}/cpu/{name}_stills.png").convert("RGB")).astype(int)
    d = np.abs(a - b)
    off = (d.max(axis=2) > 24).mean() * 100
    ok = off <= 0.1
    bad += 0 if ok else 1
    print(f"{'ok  ' if ok else 'DIFF'} {name}: mean {d.mean():.3f}, max {d.max()}, pixels off by >24: {off:.3f}%")
sys.exit(1 if bad else 0)
PY
