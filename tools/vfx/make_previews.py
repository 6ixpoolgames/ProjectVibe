# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
"""Turns the raw frames vfx_preview.gd writes into a GIF and a contact sheet per effect (needs Pillow).

    python tools/vfx/make_previews.py build/vfx_previews            # every effect rendered there
    python tools/vfx/make_previews.py build/vfx_previews --keep-raw  # keep the .rgb frames

Writes <name>.gif (loops, at the render's frame rate) and <name>_sheet.png (eight frames spread over the effect, each
labelled with its time). The .rgb files are deleted afterwards unless --keep-raw is given: they're large.
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SHEET_FRAMES = 8
# Frames kept after the effect stops drawing anything: a player can outlast what it draws (late particles that have faded).
STILL_TAIL = 4
SHEET_COLUMNS = 4


def frames_of(meta: dict, raw: Path) -> list:
    width, height = meta["width"], meta["height"]
    size = width * height * 3
    data = raw.read_bytes()
    count = min(meta["frames"] + (1 if meta.get("empty_first") else 0), len(data) // size)
    return [Image.frombytes("RGB", (width, height), data[i * size:(i + 1) * size]) for i in range(count)]


def trim_empty_tail(frames: list, empty: Image.Image) -> list:
    """Cuts trailing frames that look like the empty stage, keeping STILL_TAIL of them."""
    blank = np.asarray(empty, dtype=np.int16)
    end = len(frames)
    while end > 0 and np.abs(np.asarray(frames[end - 1], dtype=np.int16) - blank).max() < 24:
        end -= 1
    return frames[:min(len(frames), end + STILL_TAIL)]


def write_gif(frames: list, fps: int, path: Path) -> None:
    # One palette for the whole clip, so colours don't flicker between frames. Glows need many shades of one hue,
    # so the palette is built from frames across the whole effect, not just the first.
    sample_step = max(1, len(frames) // 12)
    samples = frames[::sample_step]
    width, height = frames[0].size
    strip = Image.new("RGB", (width, height * len(samples)))
    for i, frame in enumerate(samples):
        strip.paste(frame, (0, i * height))
    palette = strip.quantize(colors=255, method=Image.Quantize.MEDIANCUT)
    indexed = [frame.quantize(palette=palette, dither=Image.Dither.NONE) for frame in frames]
    indexed[0].save(path, save_all=True, append_images=indexed[1:], duration=round(1000 / fps), loop=0,
                    optimize=False, disposal=1)


def write_sheet(frames: list, fps: int, path: Path) -> None:
    count = min(SHEET_FRAMES, len(frames))
    picks = [round(i * (len(frames) - 1) / max(count - 1, 1)) for i in range(count)]
    width, height = frames[0].size
    rows = (count + SHEET_COLUMNS - 1) // SHEET_COLUMNS
    sheet = Image.new("RGB", (width * min(count, SHEET_COLUMNS), height * rows), (0, 0, 0))
    draw = ImageDraw.Draw(sheet)
    for slot, index in enumerate(picks):
        x, y = (slot % SHEET_COLUMNS) * width, (slot // SHEET_COLUMNS) * height
        sheet.paste(frames[index], (x, y))
        draw.text((x + 6, y + 4), "%.2f s" % (index / fps), fill=(230, 230, 230))
    sheet.save(path)


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    folder = Path(sys.argv[1])
    keep_raw = "--keep-raw" in sys.argv
    made = 0
    for meta_path in sorted(folder.glob("*.json")):
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        raw = folder / (meta["name"] + ".rgb")
        if not raw.exists():
            continue
        frames = frames_of(meta, raw)
        if meta.get("empty_first") and len(frames) > 1:
            frames = trim_empty_tail(frames[1:], frames[0])
        if not frames:
            print("make_previews: %s has no frames" % meta["name"])
            continue
        write_gif(frames, meta["fps"], folder / (meta["name"] + ".gif"))
        write_sheet(frames, meta["fps"], folder / (meta["name"] + "_sheet.png"))
        if not keep_raw:
            raw.unlink()
        print("make_previews: %s: %d frames -> %s.gif, %s_sheet.png" % (meta["name"], len(frames), meta["name"], meta["name"]))
        made += 1
    return 0 if made else 1


if __name__ == "__main__":
    sys.exit(main())
