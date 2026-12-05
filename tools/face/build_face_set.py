# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Checks a layered face set (face set v2) and builds it for the game.

    python tools/face/build_face_set.py check <set folder>
    python tools/face/build_face_set.py build <set folder> <folder under the project, e.g. assets/face/sets/inez>

The set's format is docs/art/FACE_SET_V2_GUIDE.md; the numbers come from docs/art/FACE_SET_V2_LAYOUT.json.
build runs the check first, then writes, into the game folder:
  - one image per layer stack (eye_white, eye_line, brow, mouth, iris, catchlight): every shape cropped to its part's
    box and stacked top to bottom, left side's shapes first, then the right's; imported as a texture array;
  - their .import files (lossless, mipmaps: line art must not go through block compression);
  - face_set.tres, the FaceSet resource the game loads.
Transparent pixels take the colour of the nearest painted ones, so filtering and mipmaps never pull in a dark fringe.
"""
import json, os, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
LAYOUT = json.load(open(os.path.join(ROOT, "docs", "art", "FACE_SET_V2_LAYOUT.json"), encoding="utf-8"))
CANVAS = LAYOUT["canvas_px"][0]
NO_WHITE = ("closed", "happy_closed", "squeeze")  # shut eyes: a white file is optional
EDGE = 8


def load(folder, name, size):
    path = os.path.join(folder, name + ".png")
    if not os.path.exists(path):
        return None, None
    im = Image.open(path)
    err = None
    if im.size != (size, size):
        err = "%s.png is %dx%d, expected %dx%d" % (name, im.size[0], im.size[1], size, size)
    if im.mode != "RGBA":
        err = "%s.png is %s, expected RGBA" % (name, im.mode)
    return (np.asarray(im.convert("RGBA")) if not err else None), err


def painted_bounds(px, threshold=8):
    ys, xs = np.nonzero(px[..., 3] > threshold)
    if len(xs) == 0:
        return None
    return xs.min(), ys.min(), xs.max(), ys.max()


def required_files():
    """(file name, part whose box it must stay in, layer kind) for every file a set needs."""
    out = []
    for side in ("l", "r"):
        for s in LAYOUT["eye_shapes"]:
            if s not in NO_WHITE:
                out.append(("eye_%s_white_%s" % (side, s), "eye_" + side, "white"))
            out.append(("eye_%s_line_%s" % (side, s), "eye_" + side, "line"))
        for s in LAYOUT["brow_shapes"]:
            out.append(("brow_%s_%s" % (side, s), "brow_" + side, "brow"))
    for s in LAYOUT["mouth_shapes"]:
        out.append(("mouth_%s" % s, "mouth", "mouth"))
    return out


def check(folder):
    errors, warnings, images = [], [], {}
    mpath = os.path.join(folder, "face_set.json")
    manifest = json.load(open(mpath, encoding="utf-8")) if os.path.exists(mpath) else None
    if manifest is None:
        errors.append("face_set.json is missing")
        manifest = {}
    elif manifest.get("version") != 2:
        errors.append("face_set.json: version must be 2")
    allowed_missing = set(manifest.get("missing", []))
    for name, part, kind in required_files():
        px, err = load(folder, name, CANVAS)
        if err:
            errors.append(err); continue
        if px is None:
            if name not in allowed_missing:
                errors.append("%s.png is missing" % name)
            continue
        images[name] = px
        b = painted_bounds(px)
        if b is None:
            errors.append("%s.png is empty" % name); continue
        x, y, w, h = LAYOUT["boxes_px"][part]
        if b[0] < x + EDGE or b[1] < y + EDGE or b[2] >= x + w - EDGE or b[3] >= y + h - EDGE:
            errors.append("%s.png: painted pixels at (%d..%d, %d..%d) leave the %s box (%d..%d, %d..%d) or come within %d px of its edge"
                          % (name, b[0], b[2], b[1], b[3], part, x, x + w - 1, y, y + h - 1, EDGE))
        faint = (px[..., 3] > 0) & (px[..., 3] <= 8)
        solid = px[..., 3] > 8
        if faint.sum() > 0 and solid.sum() > 0:
            # faint pixels are fine beside the drawing (its soft edge); far from it they are strays
            ys, xs = np.nonzero(faint)
            far = (xs < b[0] - 6) | (xs > b[2] + 6) | (ys < b[1] - 6) | (ys > b[3] + 6)
            if far.sum() > 20:
                errors.append("%s.png: %d faint stray pixels away from the drawing" % (name, int(far.sum())))
        lum = px[..., :3].astype(np.float64).mean(-1)
        if kind == "white" and ((lum < 90) & solid).sum() > 0.02 * solid.sum():
            errors.append("%s.png: the eye white contains dark line pixels (lines go in the line file)" % name)
        if kind == "line" and ((lum > 200) & solid).sum() > 0.25 * solid.sum():
            errors.append("%s.png: the line file contains a filled light area (the opening goes in the white file)" % name)
    # registration: the neutral eyes' openings sit on the iris anchors; the closed mouth on its seam anchor
    for side in ("l", "r"):
        px = images.get("eye_%s_white_open" % side)
        if px is not None:
            ys, xs = np.nonzero(px[..., 3] > 127)
            ax, ay = LAYOUT["anchors_px"]["iris_" + side]
            cx = (xs.min() + xs.max()) / 2.0
            if abs(cx - ax) > 14:
                errors.append("eye_%s_white_open.png: the opening's middle is at x %.0f, its iris anchor at %d" % (side, cx, ax))
            if not (ys.min() < ay < ys.max()):
                errors.append("eye_%s_white_open.png: the iris anchor's row (y %d) is outside the opening" % (side, ay))
    px = images.get("mouth_closed")
    if px is not None:
        b = painted_bounds(px, 127)
        ax, ay = LAYOUT["anchors_px"]["closed_mouth_seam"]
        if abs((b[0] + b[2]) / 2.0 - ax) > 8:
            errors.append("mouth_closed.png: its middle is at x %.0f, the seam anchor at %d" % ((b[0] + b[2]) / 2.0, ax))
        if not (b[1] - 8 <= ay <= b[3] + 8):
            errors.append("mouth_closed.png: the seam anchor's row (y %d) is not on the mouth (%d..%d)" % (ay, b[1], b[3]))
    iris = LAYOUT["iris_px"][0]
    for side in ("l", "r"):
        px, err = load(folder, "iris_" + side, iris)
        if err:
            errors.append(err)
        elif px is None:
            errors.append("iris_%s.png is missing" % side)
        else:
            images["iris_" + side] = px
            b = painted_bounds(px, 127)
            if b is None:
                errors.append("iris_%s.png is empty" % side); continue
            if b[0] < 4 or b[1] < 4 or b[2] > iris - 5 or b[3] > iris - 5:
                errors.append("iris_%s.png: the iris is cut off by the image's edge" % side)
            cx, cy, r = (b[0] + b[2]) / 2.0, (b[1] + b[3]) / 2.0, (b[2] - b[0] + 1) / 2.0
            if abs(cx - iris / 2) > 4 or abs(cy - iris / 2) > 4:
                errors.append("iris_%s.png: the iris is centred at (%.0f, %.0f), not the image's middle" % (side, cx, cy))
            want = manifest.get("iris_radius_px")
            if want and abs(r - want) > 0.05 * want:
                errors.append("iris_%s.png: radius %.0f px, the manifest says %s" % (side, r, want))
    px, err = load(folder, "catchlight", CANVAS)
    if err:
        errors.append(err)
    elif px is None:
        warnings.append("catchlight.png is missing: the eyes get no highlight")
    else:
        images["catchlight"] = px
    return errors, warnings, images, manifest


def bleed(px, rounds=12):
    """Gives transparent pixels the colour of the nearest painted ones (alpha untouched)."""
    rgb = px[..., :3].astype(np.float64)
    known = px[..., 3] > 0
    for _ in range(rounds):
        if known.all():
            break
        acc = np.zeros_like(rgb); cnt = np.zeros(known.shape)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            k = np.roll(known, (dy, dx), (0, 1)); c = np.roll(rgb, (dy, dx), (0, 1))
            acc += c * k[..., None]; cnt += k
        new = ~known & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        known |= new
    out = px.copy()
    out[..., :3] = np.clip(rgb + 0.5, 0, 255).astype(np.uint8)
    if not known.all():  # far from any paint: the mean colour, so mipmaps stay clean
        mean = rgb[known].mean(0) if known.any() else np.zeros(3)
        out[~known, :3] = mean.astype(np.uint8)
    return out


def crop(px, part):
    x, y, w, h = LAYOUT["boxes_px"][part]
    return px[y:y + h, x:x + w]


def write_import(path, layers):
    """A new image's import settings. An image Godot has already imported keeps its file unless its slice count changed."""
    if os.path.exists(path + ".import"):
        have = open(path + ".import", encoding="utf-8").read()
        if not layers or ("slices/vertical=%d\n" % layers) in have:
            return
    if layers:
        text = ('[remap]\n\nimporter="2d_array_texture"\ntype="CompressedTexture2DArray"\n\n[params]\n\ncompress/mode=0\n'
                'compress/high_quality=false\ncompress/lossy_quality=0.7\ncompress/hdr_compression=1\ncompress/channel_pack=0\n'
                'mipmaps/generate=true\nmipmaps/limit=-1\nslices/horizontal=1\nslices/vertical=%d\n' % layers)
    else:
        text = ('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=0\nmipmaps/generate=true\n'
                'process/fix_alpha_border=true\ndetect_3d/compress_to=0\n')
    open(path + ".import", "w", encoding="utf-8", newline="\n").write(text)


def colour(hex_):
    h = hex_.lstrip("#")
    return "Color(%.4f, %.4f, %.4f, 1)" % tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def build(folder, dest_rel):
    errors, warnings, images, manifest = check(folder)
    for w in warnings:
        print("warning:", w)
    if errors:
        for e in errors:
            print("ERROR:", e)
        return 1
    dest = os.path.join(ROOT, dest_rel)
    os.makedirs(dest, exist_ok=True)
    empty = {p: np.zeros((b[3], b[2], 4), np.uint8) for p, b in LAYOUT["boxes_px"].items()}
    stacks = {"eye_white": [], "eye_line": [], "brow": [], "mouth": [], "iris": [], "catchlight": []}
    for side in ("l", "r"):
        for s in LAYOUT["eye_shapes"]:
            w = images.get("eye_%s_white_%s" % (side, s))
            stacks["eye_white"].append(bleed(crop(w, "eye_" + side)) if w is not None else empty["eye_" + side])
            stacks["eye_line"].append(bleed(crop(images["eye_%s_line_%s" % (side, s)], "eye_" + side)))
        for s in LAYOUT["brow_shapes"]:
            stacks["brow"].append(bleed(crop(images["brow_%s_%s" % (side, s)], "brow_" + side)))
        stacks["iris"].append(bleed(images["iris_" + side]))
        c = images.get("catchlight")
        stacks["catchlight"].append(bleed(crop(c, "eye_" + side)) if c is not None else empty["eye_" + side])
    for s in LAYOUT["mouth_shapes"]:
        stacks["mouth"].append(bleed(crop(images["mouth_" + s], "mouth")))
    for name, layers in stacks.items():
        path = os.path.join(dest, name + ".png")
        Image.fromarray(np.concatenate(layers, 0), "RGBA").save(path)
        write_import(path, len(layers))
    res = "res://" + dest_rel.replace("\\", "/").strip("/")
    N = float(CANVAS)
    def rect(part):
        x, y, w, h = LAYOUT["boxes_px"][part]
        return "Rect2(%.6f, %.6f, %.6f, %.6f)" % (x / N, y / N, w / N, h / N)
    def vec(p):
        return "Vector2(%.6f, %.6f)" % (p[0] / N, p[1] / N)
    def names(key):
        return "PackedStringArray(%s)" % ", ".join('"%s"' % s for s in LAYOUT[key])
    expressions = dict(LAYOUT["expressions"]); expressions.update(manifest.get("extra_expressions", {}))
    ex = ",\n".join('&"%s": {%s}' % (k, ", ".join('&"%s": &"%s"' % kv for kv in v.items())) for k, v in expressions.items())
    col = manifest.get("colours", {})
    order = ["eye_white", "eye_line", "brow", "mouth", "iris", "catchlight"]
    lines = ['[gd_resource type="Resource" script_class="FaceSet" load_steps=%d format=3]' % (len(order) + 2), "",
             '[ext_resource type="Script" path="res://assets/scripts/face/FaceSet.gd" id="1"]']
    for i, n in enumerate(order):
        lines.append('[ext_resource type="CompressedTexture2DArray" path="%s/%s.png" id="%d"]' % (res, n, i + 2))
    lines += ["", "[resource]", 'script = ExtResource("1")', 'set_name = &"%s"' % manifest.get("name", "")]
    for i, n in enumerate(order):
        lines.append('%s = ExtResource("%d")' % (n, i + 2))
    lines += ["eye_shapes = " + names("eye_shapes"), "brow_shapes = " + names("brow_shapes"), "mouth_shapes = " + names("mouth_shapes"),
              "shut_eye_shapes = " + names("shut_eyes"), "blink_shapes = " + names("blink"), "talk_shapes = " + names("talk"),
              "eye_l_box = " + rect("eye_l"), "eye_r_box = " + rect("eye_r"), "brow_l_box = " + rect("brow_l"),
              "brow_r_box = " + rect("brow_r"), "mouth_box = " + rect("mouth"),
              "iris_l_centre = " + vec(LAYOUT["anchors_px"]["iris_l"]), "iris_r_centre = " + vec(LAYOUT["anchors_px"]["iris_r"]),
              "iris_size = %.6f" % (LAYOUT["iris_px"][0] / N), "iris_radius = %.6f" % (manifest.get("iris_radius_px", 118) / N),
              "skin_colour = " + colour(col.get("skin", "#F7E1D8")), "skin_shadow_colour = " + colour(col.get("skin_shadow", "#D9B0A8")),
              "line_colour = " + colour(col.get("line", "#2A1414")), "expressions = {\n%s\n}" % ex, ""]
    open(os.path.join(dest, "face_set.tres"), "w", encoding="utf-8", newline="\n").write("\n".join(lines))
    print("OK: built %s (%s)" % (dest_rel, ", ".join("%s x%d" % (n, len(stacks[n])) for n in order)))
    return 0


def main(argv):
    if len(argv) >= 2 and argv[0] == "check":
        errors, warnings, _, _ = check(argv[1])
        for w in warnings:
            print("warning:", w)
        for e in errors:
            print("ERROR:", e)
        print("OK" if not errors else "%d errors" % len(errors))
        return 1 if errors else 0
    if len(argv) >= 3 and argv[0] == "build":
        return build(argv[1], argv[2])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
