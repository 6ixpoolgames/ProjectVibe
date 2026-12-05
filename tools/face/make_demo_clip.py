# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Joins the face sample's demonstration frames into an MP4.

    bash tools/godot_run.sh --path . --fixed-fps 60 --resolution 1280x720 res://assets/scenes/samples/face_sample.tscn -- --demo=<frames folder>
    python tools/face/make_demo_clip.py <frames folder> [<more folders, shown side by side>] <out.mp4> [fps, default 30]

Needs imageio-ffmpeg (pip install imageio-ffmpeg).
"""
import sys
from pathlib import Path

import imageio_ffmpeg
import numpy as np
from PIL import Image


def main() -> int:
    args = sys.argv[1:]
    fps = 30
    if args and args[-1].isdigit():
        fps = int(args.pop())
    if len(args) < 2:
        print(__doc__)
        return 1
    out = args.pop()
    runs = [sorted(Path(folder).glob("frame_*.jpg")) for folder in args]
    count = min(len(run) for run in runs)
    if count == 0:
        print("no frames in one of: " + ", ".join(args))
        return 1
    writer = None
    for i in range(count):
        tiles = [Image.open(run[i]).convert("RGB") for run in runs]
        frame = Image.new("RGB", (sum(tile.width for tile in tiles), tiles[0].height))
        x = 0
        for tile in tiles:
            frame.paste(tile, (x, 0))
            x += tile.width
        even = (frame.width - frame.width % 2, frame.height - frame.height % 2)  # H.264 wants even sizes
        if writer is None:
            writer = imageio_ffmpeg.write_frames(out, even, fps=fps, codec="libx264", pix_fmt_out="yuv420p", quality=8,
                                                 macro_block_size=1, ffmpeg_log_level="error")
            writer.send(None)
        writer.send(np.ascontiguousarray(np.asarray(frame.crop((0, 0) + even))))
    writer.close()
    print("%s: %d frames at %d a second, %.1f MB" % (out, count, fps, Path(out).stat().st_size / 1e6))
    return 0


if __name__ == "__main__":
    sys.exit(main())
