# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Draws the face set v2 registration template: the canvas with every part's box and anchor marked.

An artist (or an image tool) draws over it so the parts land in place. Read from docs/art/FACE_SET_V2_LAYOUT.json.

    python tools/face/make_template.py <out.png>
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

LAYOUT = json.load(open(os.path.join(os.path.dirname(__file__), "..", "..", "docs", "art", "FACE_SET_V2_LAYOUT.json"), encoding="utf-8"))
COLOURS = {"eye_l": (40, 110, 220), "eye_r": (40, 110, 220), "brow_l": (200, 120, 20), "brow_r": (200, 120, 20), "mouth": (200, 40, 70)}


def font(size: int):
    try:
        return ImageFont.truetype("arial.ttf", size)
    except OSError:
        return ImageFont.load_default()


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    width, height = LAYOUT["canvas_px"]
    image = Image.new("RGBA", (width, height), (247, 225, 216, 255))
    draw = ImageDraw.Draw(image)
    draw.line([(width // 2, 0), (width // 2, height)], fill=(150, 150, 150, 255), width=2)
    for part, (x, y, w, h) in LAYOUT["boxes_px"].items():
        draw.rectangle([x, y, x + w - 1, y + h - 1], outline=COLOURS[part] + (255,), width=4)
        label = "%s  (%d, %d)  %d x %d" % (part, x, y, w, h)
        # the eye and brow boxes overlap: brow labels go at the top, eye labels at the bottom
        draw.text((x + 12, y + h - 44 if part.startswith("eye") else y + 10), label, fill=COLOURS[part] + (255,), font=font(30))
    names = {"iris_l": "iris l", "iris_r": "iris r", "nose_tip_guide": "nose tip (guide, not drawn)", "closed_mouth_seam": "closed mouth seam"}
    for anchor, (x, y) in LAYOUT["anchors_px"].items():
        draw.line([(x - 40, y), (x + 40, y)], fill=(0, 0, 0, 255), width=3)
        draw.line([(x, y - 40), (x, y + 40)], fill=(0, 0, 0, 255), width=3)
        draw.text((x + 48, y + 8), "%s (%d, %d)" % (names.get(anchor, anchor), x, y), fill=(0, 0, 0, 255), font=font(28))
    draw.text((24, height - 110), "Face set v2 template   %d x %d   l = the viewer's left (the character's right)" % (width, height),
              fill=(60, 60, 60, 255), font=font(34))
    draw.text((24, height - 62), "Draw every layer in place on this canvas. Deliver the layers without this template under them.",
              fill=(60, 60, 60, 255), font=font(30))
    image.save(sys.argv[1])
    print("template saved: " + sys.argv[1])
    return 0


if __name__ == "__main__":
    sys.exit(main())
