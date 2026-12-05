# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Turns a version 1 face set (whole-face frames, 1024 x 1024, one PNG per expression) into a FaceSet the layered face
can show, for trying existing art on the new system.

    python tools/face/convert_v1_set.py <folder of expression PNGs> <folder under the project> --neutral poised
        [--blink blink] [--talk poised,laugh,battle_cry,laugh] [--skin #C98A63] [--shadow #A8684E] [--line #33140F] [--no-nose]

A version 1 frame has the irises and whites painted into the eyes, so each expression becomes one "shape" of each eye
(with its brow) and of the mouth (with the nostril marks): expressions switch, blinks and the talking flap work, and the
two eyes can differ, but the gaze cannot move and the brows cannot slide. A set drawn to docs/art/FACE_SET_V2_GUIDE.md
has none of these limits.
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_face_set import ROOT, bleed, colour, write_import  # noqa: E402

CANVAS = 2048.0
EYE_L = (234, 150, 640, 670)   # the layout's eye and brow boxes joined
EYE_R = (1174, 150, 640, 670)
MOUTH = (640, 960, 768, 604)   # the mouth's box, taller, to take in the nostril marks
NOSE_UNTIL = 1100              # --no-nose clears the mouth frames above this layout row (the nostril marks)


def cut(px, box):
    x, y, w, h = box
    return px[y:y + h, x:x + w]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("source"); parser.add_argument("dest")
    parser.add_argument("--neutral", required=True); parser.add_argument("--blink", default="")
    parser.add_argument("--talk", default=""); parser.add_argument("--skin", default="#F7E1D8")
    parser.add_argument("--shadow", default="#D9B0A8"); parser.add_argument("--line", default="#2A1414")
    parser.add_argument("--no-nose", action="store_true", help="leave the drawn nostrils out: for a head with a sculpted nose")
    args = parser.parse_args()
    names = sorted(f[:-4] for f in os.listdir(args.source) if f.endswith(".png"))
    names.remove(args.neutral); names.insert(0, args.neutral)
    frames = {}
    for name in names:
        image = Image.open(os.path.join(args.source, name + ".png")).convert("RGBA")
        frames[name] = np.asarray(Image.fromarray(bleed(np.asarray(image))).resize((2048, 2048), Image.LANCZOS))
    dest = os.path.join(ROOT, args.dest)
    os.makedirs(dest, exist_ok=True)
    blank = np.zeros((8, 4, 4), np.uint8)  # two empty 4 x 4 layers

    def mouth_of(frame):
        pixels = cut(frame, MOUTH).copy()
        if args.no_nose:
            pixels[:NOSE_UNTIL - MOUTH[1], :, 3] = 0
        return pixels

    stacks = {
        "eye_line": np.concatenate([cut(frames[n], EYE_L) for n in names] + [cut(frames[n], EYE_R) for n in names], 0),
        "mouth": np.concatenate([mouth_of(frames[n]) for n in names], 0),
        "eye_white": blank, "brow": blank, "iris": blank, "catchlight": blank,
    }
    counts = {"eye_line": 2 * len(names), "mouth": len(names), "eye_white": 2, "brow": 2, "iris": 2, "catchlight": 2}
    for name, pixels in stacks.items():
        path = os.path.join(dest, name + ".png")
        Image.fromarray(pixels, "RGBA").save(path)
        write_import(path, counts[name])
    res = "res://" + args.dest.replace("\\", "/").strip("/")
    rect = lambda b: "Rect2(%.6f, %.6f, %.6f, %.6f)" % tuple(v / CANVAS for v in b)
    listed = lambda items: "PackedStringArray(%s)" % ", ".join('"%s"' % s for s in items)
    rows = {name: name for name in names}
    rows["neutral"] = args.neutral
    expressions = ",\n".join('&"%s": {&"eye_l": &"%s", &"eye_r": &"%s", &"brow_l": &"none", &"brow_r": &"none", &"mouth": &"%s"}'
                             % (k, v, v, v) for k, v in rows.items())
    order = ["eye_white", "eye_line", "brow", "mouth", "iris", "catchlight"]
    lines = ['[gd_resource type="Resource" script_class="FaceSet" load_steps=%d format=3]' % (len(order) + 2), "",
             '[ext_resource type="Script" path="res://assets/scripts/face/FaceSet.gd" id="1"]']
    for i, n in enumerate(order):
        lines.append('[ext_resource type="CompressedTexture2DArray" path="%s/%s.png" id="%d"]' % (res, n, i + 2))
    lines += ["", "[resource]", 'script = ExtResource("1")', 'set_name = &"%s"' % os.path.basename(dest)]
    for i, n in enumerate(order):
        lines.append('%s = ExtResource("%d")' % (n, i + 2))
    lines += ["eye_shapes = " + listed(names), 'brow_shapes = PackedStringArray("none")', "mouth_shapes = " + listed(names),
              "shut_eye_shapes = " + listed([args.blink] if args.blink else []),
              "blink_shapes = " + listed([args.blink] if args.blink else []),
              "talk_shapes = " + listed(args.talk.split(",") if args.talk else []),
              "eye_l_box = " + rect(EYE_L), "eye_r_box = " + rect(EYE_R), "brow_l_box = " + rect(EYE_L), "brow_r_box = " + rect(EYE_R),
              "mouth_box = " + rect(MOUTH), "iris_l_centre = Vector2(%.6f, %.6f)" % (554 / CANVAS, 564 / CANVAS),
              "iris_r_centre = Vector2(%.6f, %.6f)" % (1494 / CANVAS, 564 / CANVAS),
              "skin_colour = " + colour(args.skin), "skin_shadow_colour = " + colour(args.shadow), "line_colour = " + colour(args.line),
              "expressions = {\n%s\n}" % expressions, ""]
    open(os.path.join(dest, "face_set.tres"), "w", encoding="utf-8", newline="\n").write("\n".join(lines))
    print("OK: converted %d expressions into %s (%s)" % (len(names), args.dest, ", ".join(names)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
