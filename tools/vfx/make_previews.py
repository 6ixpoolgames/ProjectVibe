# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
"""Turns the raw frames vfx_preview.gd writes into a GIF and a contact sheet per effect (needs Pillow).

    python tools/vfx/make_previews.py build/vfx_previews            # every effect rendered there
    python tools/vfx/make_previews.py build/vfx_previews --keep-raw  # keep the .rgb frames
    python tools/vfx/make_previews.py build/vfx_previews --compare   # also <name>_compare.gif: the last GIF beside this one
    python tools/vfx/make_previews.py build/vfx_previews --stills 0.1,0.2,0.5   # also <name>_stills.png at those seconds

Writes <name>.gif (loops, at the render's frame rate) and <name>_sheet.png (eight frames spread over the effect, each
labelled with its time). The .rgb files are deleted afterwards unless --keep-raw is given: they're large.
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageSequence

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


def write_mp4(frames: list, fps: int, path: Path) -> bool:
    """The clip as an H.264 MP4 too, when imageio-ffmpeg is installed: full colour, far smaller than the GIF, and a video player can
    step it frame by frame or slow it down. Returns False (and writes nothing) without it."""
    try:
        import imageio_ffmpeg
        import numpy as np
    except ImportError:
        return False
    width, height = frames[0].size
    even = (width - width % 2, height - height % 2) # H.264 wants even sizes
    writer = imageio_ffmpeg.write_frames(str(path), even, fps=fps, codec="libx264", pix_fmt_out="yuv420p", quality=8,
                                         macro_block_size=1, ffmpeg_log_level="error")
    writer.send(None)
    for frame in frames:
        writer.send(np.ascontiguousarray(np.asarray(frame.convert("RGB").crop((0, 0) + even))))
    writer.close()
    return True


def read_gif(path: Path, fps: int) -> list:
    """A GIF's frames, one per frame period: Pillow merges identical frames into one longer one when it saves."""
    frames = []
    with Image.open(path) as gif:
        for frame in ImageSequence.Iterator(gif):
            repeat = max(1, round(frame.info.get("duration", 1000 / fps) * fps / 1000))
            frames.extend([frame.convert("RGB")] * repeat)
    return frames


def write_compare(before: list, after: list, fps: int, path: Path) -> None:
    """The previous preview and this one side by side, labelled, played in step; the shorter one holds its last frame."""
    # Each side at three quarters, so the pair stays light enough to open on a phone.
    width, height = after[0].size[0] * 3 // 4, after[0].size[1] * 3 // 4
    count = max(len(before), len(after))
    frames = []
    for i in range(count):
        pair = Image.new("RGB", (width * 2 + 4, height), (60, 60, 60))
        pair.paste(before[min(i, len(before) - 1)].resize((width, height), Image.Resampling.LANCZOS), (0, 0))
        pair.paste(after[min(i, len(after) - 1)].resize((width, height), Image.Resampling.LANCZOS), (width + 4, 0))
        draw = ImageDraw.Draw(pair)
        draw.text((8, height - 16), "before", fill=(230, 230, 230))
        draw.text((width + 12, height - 16), "after", fill=(230, 230, 230))
        frames.append(pair)
    write_gif(frames, fps, path)


def write_stills(frames: list, fps: int, times: list, path: Path) -> None:
    """Frames at exact times, full size, side by side and labelled: for judging a moment the GIF passes too fast."""
    width, height = frames[0].size
    picks = [min(len(frames) - 1, max(0, round(t * fps) - 1)) for t in times]
    columns = min(len(picks), 3)
    rows = (len(picks) + columns - 1) // columns
    sheet = Image.new("RGB", (width * columns, height * rows))
    draw = ImageDraw.Draw(sheet)
    for slot, (t, index) in enumerate(zip(times, picks)):
        x, y = (slot % columns) * width, (slot // columns) * height
        sheet.paste(frames[index], (x, y))
        draw.text((x + 6, y + 4), "%.2f s" % t, fill=(230, 230, 230))
    sheet.save(path)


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
    compare = "--compare" in sys.argv
    stills = []
    if "--stills" in sys.argv and sys.argv.index("--stills") + 1 < len(sys.argv):
        stills = [float(t) for t in sys.argv[sys.argv.index("--stills") + 1].split(",") if t.strip()]
    made = 0
    for meta_path in sorted(folder.glob("*.json")):
        try:
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
        except ValueError:
            continue
        if not isinstance(meta, dict) or not {"width", "height", "fps"} <= meta.keys():
            continue  # not a recording's description
        meta.setdefault("name", meta_path.stem)
        raw = folder / (meta["name"] + ".rgb")
        if not raw.exists():
            continue
        frames = frames_of(meta, raw)
        if meta.get("empty_first") and len(frames) > 1:
            frames = trim_empty_tail(frames[1:], frames[0])
        if not frames:
            print("make_previews: %s has no frames" % meta["name"])
            continue
        gif_path = folder / (meta["name"] + ".gif")
        before = read_gif(gif_path, meta["fps"]) if compare and gif_path.exists() else None
        write_gif(frames, meta["fps"], gif_path)
        write_mp4(frames, meta["fps"], folder / (meta["name"] + ".mp4"))
        if before:
            write_compare(before, frames, meta["fps"], folder / (meta["name"] + "_compare.gif"))
            print("make_previews: %s: compared with the last preview -> %s_compare.gif" % (meta["name"], meta["name"]))
        write_sheet(frames, meta["fps"], folder / (meta["name"] + "_sheet.png"))
        if stills:
            write_stills(frames, meta["fps"], stills, folder / (meta["name"] + "_stills.png"))
        if not keep_raw:
            raw.unlink()
        print("make_previews: %s: %d frames -> %s.gif, %s_sheet.png" % (meta["name"], len(frames), meta["name"], meta["name"]))
        made += 1
    return 0 if made else 1


if __name__ == "__main__":
    sys.exit(main())
