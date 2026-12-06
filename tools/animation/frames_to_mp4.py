# Written by Claude (claude-opus-5-5), 2026-12-05. History: assets/scripts/animation/CHANGELOG.md.
"""Turns the animation check tools' recordings (<name>.rgb and <name>.json, from blend_check.gd and clip_check.gd --record) into
MP4s, and nothing else: previews are MP4 only (tools/vfx/make_previews.py also writes a GIF and a sheet, for effects).

    python tools/animation/frames_to_mp4.py <folder> [--skip 0.85] [--out <folder>] [--prefix inez_bounce_]

Each <name>.rgb becomes <prefix><name>.mp4 (H.264, yuv420p, the recording's frame rate, 720 high at most) in --out, or beside it. --skip drops that
many seconds from the start. Needs imageio-ffmpeg (python -m pip install --user imageio-ffmpeg).
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Recordings (.rgb + .json) to MP4.")
    parser.add_argument("folder")
    parser.add_argument("--skip", type=float, default=0.0, help="seconds dropped from the start")
    parser.add_argument("--out", help="where the MP4s go (default: beside the recordings)")
    parser.add_argument("--prefix", default="", help="put before each MP4's name")
    args = parser.parse_args()
    try:
        import imageio_ffmpeg
    except ImportError:
        print("frames_to_mp4: needs imageio-ffmpeg (python -m pip install --user imageio-ffmpeg)")
        return 1
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
    folder = Path(args.folder)
    out = Path(args.out) if args.out else folder
    out.mkdir(parents=True, exist_ok=True)
    made = 0
    for meta_path in sorted(folder.glob("*.json")):
        meta = json.loads(meta_path.read_text())
        frames = folder / (meta["name"] + ".rgb")
        if not frames.exists():
            continue
        target = out / (args.prefix + meta["name"] + ".mp4")
        command = [ffmpeg, "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                   "-s", "%dx%d" % (meta["width"], meta["height"]), "-r", str(meta["fps"]), "-i", str(frames)]
        if args.skip > 0.0:
            command += ["-ss", "%.3f" % args.skip]
        # The art hub's preview settings: 720p at most, CRF 26, about 0.5 MB a second. yuv420p so every player opens it; it needs
        # an even width and height.
        command += ["-vf", "crop=trunc(iw/2)*2:trunc(ih/2)*2,scale=-2:'min(720,ih)'", "-c:v", "libx264", "-preset", "slow",
                    "-pix_fmt", "yuv420p", "-crf", "26", str(target)]
        subprocess.run(command, check=True)
        print("frames_to_mp4: %s -> %s" % (frames.name, target))
        made += 1
    if made == 0:
        print("frames_to_mp4: no recordings (<name>.rgb with <name>.json) in %s" % folder)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
