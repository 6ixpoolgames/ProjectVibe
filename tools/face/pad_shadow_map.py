# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Spreads a face shadow map's values out past the edges of its UV islands.

The map's blue channel marks the pixels a UV island covers; the rest is black. Texture filtering mixes that black in
along every island edge, which shows as dark blotches on the head (round the nose, behind the ears, down the neck).
This fills the empty pixels from the nearest covered ones, a ring at a time.

    python tools/face/pad_shadow_map.py <map.png> [<out.png>] [--rings 24]
"""
import sys

import numpy as np
from PIL import Image


def pad(pixels: np.ndarray, rings: int) -> np.ndarray:
    out = pixels.copy()
    covered = out[..., 2] > 0
    for _ in range(rings):
        if covered.all():
            break
        total = np.zeros(out.shape, np.float32)
        count = np.zeros(covered.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            near = np.roll(covered, (dy, dx), (0, 1))
            total += np.roll(out, (dy, dx), (0, 1)) * near[..., None]
            count += near
        grow = ~covered & (count > 0)
        out[grow] = np.round(total[grow] / count[grow][:, None]).astype(out.dtype)
        covered = covered | grow
    return out


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        print(__doc__)
        return 1
    rings = 24
    if "--rings" in sys.argv:
        rings = int(sys.argv[sys.argv.index("--rings") + 1])
        args = [a for a in args if a != str(rings)]
    source = args[0]
    target = args[1] if len(args) > 1 else source
    pixels = np.array(Image.open(source).convert("RGB"))
    before = float((pixels[..., 2] > 0).mean())
    padded = pad(pixels, rings)
    Image.fromarray(padded).save(target)
    print("padded %s: covered %.0f%% -> %.0f%%" % (target, before * 100, float((padded[..., 2] > 0).mean()) * 100))
    return 0


if __name__ == "__main__":
    sys.exit(main())
