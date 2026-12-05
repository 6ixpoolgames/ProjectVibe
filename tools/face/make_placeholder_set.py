# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Draws a placeholder layered face set (face set v2) with code, so the shader face can be built and tested before an
artist's set exists. It follows docs/art/FACE_SET_V2_GUIDE.md exactly (canvas, boxes, names), so it also exercises the
build tool's checks. The drawing is plain on purpose: it is a stand-in, not a style reference.

    python tools/face/make_placeholder_set.py <out folder>
"""
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
LAYOUT = json.load(open(os.path.join(HERE, "..", "..", "docs", "art", "FACE_SET_V2_LAYOUT.json"), encoding="utf-8"))
CANVAS = LAYOUT["canvas_px"][0]
SS = 3  # drawn this many times larger, then averaged down: smooth edges

LINE = (42, 20, 20)
WHITE = (251, 247, 244)
WHITE_SHADE = (214, 208, 222)
IRIS = (217, 154, 43)
IRIS_DARK = (128, 72, 20)
IRIS_LIGHT = (246, 205, 110)
PUPIL = (40, 22, 14)
BROW = (74, 42, 34)
LIP = (201, 115, 107)
INSIDE = (112, 38, 44)
TEETH = (250, 246, 240)
TONGUE = (226, 120, 122)


class Layer:
    """One box-sized picture, built from filled shapes in order (later shapes cover earlier ones), with clean edges."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.rgb = np.zeros((h * SS, w * SS, 3), np.float64)  # premultiplied
        self.a = np.zeros((h * SS, w * SS), np.float64)

    def mask(self, pts=None, ellipse=None):
        im = Image.new("L", (self.w * SS, self.h * SS), 0)
        d = ImageDraw.Draw(im)
        if pts is not None:
            d.polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        if ellipse is not None:
            cx, cy, rx, ry = ellipse
            d.ellipse([(cx - rx) * SS, (cy - ry) * SS, (cx + rx) * SS, (cy + ry) * SS], fill=255)
        return np.asarray(im, np.float64) / 255.0

    def fill(self, m, colour, alpha=1.0, clip=None):
        m = m * alpha
        if clip is not None:
            m = m * clip
        c = np.array(colour, np.float64) / 255.0
        self.rgb = self.rgb * (1 - m[..., None]) + c * m[..., None]
        self.a = self.a * (1 - m) + m

    def image(self):
        """Averaged down, alpha unpremultiplied, so the fringe keeps its edge's hue."""
        h, w = self.h, self.w
        rgb = self.rgb.reshape(h, SS, w, SS, 3).mean((1, 3))
        a = self.a.reshape(h, SS, w, SS).mean((1, 3))
        out = np.zeros((h, w, 4), np.float64)
        nz = a > 1e-6
        out[nz, :3] = rgb[nz] / a[nz, None]
        out[..., 3] = a
        return Image.fromarray(np.clip(out * 255 + 0.5, 0, 255).astype(np.uint8), "RGBA")


def stroke(curve, widths):
    """A polygon round a curve (a list of points) with a width at each point: a tapered line."""
    left, right = [], []
    n = len(curve)
    for i, (x, y) in enumerate(curve):
        x0, y0 = curve[max(i - 1, 0)]
        x1, y1 = curve[min(i + 1, n - 1)]
        dx, dy = x1 - x0, y1 - y0
        ln = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / ln, dx / ln
        w = widths[i] / 2.0
        left.append((x + nx * w, y + ny * w))
        right.append((x - nx * w, y - ny * w))
    return left + right[::-1]


def on_canvas(img, box):
    c = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    c.paste(img, (box[0], box[1]))
    return c


# ---------------------------------------------------------------- eyes
EYE = {  # shape: (upper lid height, lower lid height) of the opening, or None for a shut eye
    "open": (112, 72), "half": (38, 70), "narrow": (62, 44), "wide": (140, 82),
    "closed": None, "happy_closed": None, "squeeze": None,
}
EYE_A = 186  # half the eye's width


def lid_curves(up, lo, out):
    """The opening's upper and lower edges, local to the iris centre. out = -1: the outer corner is on the left."""
    xs = np.linspace(-EYE_A, EYE_A, 61)
    upper, lower = [], []
    for x in xs:
        t = x / EYE_A
        peak = 1 - (t - 0.12 * -out) ** 2 * 0.9          # the lid's top sits a little toward the nose
        upper.append((x, -up * max(0.0, 1 - t * t) ** 0.55 * max(0.2, peak) + 18 * (t * out > 0) * (t * out) ** 2 * -1))
        lower.append((x, lo * max(0.0, 1 - t * t) ** 0.8))
    return upper, lower


def draw_eye(shape, side):
    box = LAYOUT["boxes_px"]["eye_" + side]
    ix, iy = LAYOUT["anchors_px"]["iris_" + side]
    ox, oy = ix - box[0], iy - box[1]                    # the iris centre inside the box
    out = -1 if side == "l" else 1
    white = None
    line = Layer(box[2], box[3])
    T = lambda pts: [(ox + x, oy + y) for x, y in pts]
    spec = EYE[shape]
    if spec:
        up, lo = spec
        upper, lower = lid_curves(up, lo, out)
        white = Layer(box[2], box[3])
        opening = white.mask(T(upper + lower[::-1]))
        white.fill(opening, WHITE)
        shade = white.mask(T(upper + [(x, y + 26) for x, y in upper][::-1]))
        white.fill(shade, WHITE_SHADE, 0.85, clip=opening)
        # the upper eyeline: thick, thickest toward the outer corner, with a flick past it
        n = len(upper)
        wing = [(out * (EYE_A + 14), upper[-1 if out > 0 else 0][1] - 16), (out * (EYE_A + 40), upper[-1 if out > 0 else 0][1] - 46)]
        curve = (upper + wing) if out > 0 else (wing[::-1] + upper)
        ws = []
        for x, _ in curve:
            t = (x * out / EYE_A + 1) / 2                # 0 at the inner corner, 1 at the outer
            ws.append(10 + 20 * max(0.0, min(t, 1.0)) ** 1.5 if abs(x) <= EYE_A else 10 * max(0.0, 1.6 - abs(x) / EYE_A * 1.1))
        ws[0 if out > 0 else -1] = 5
        line.fill(line.mask(T([(x, y - 5) for x, y in stroke(curve, ws)])), LINE)
        # the lower eyeline: thin, the outer half only
        lo_part = [p for p in lower if p[0] * out > -EYE_A * 0.1]
        line.fill(line.mask(T(stroke(lo_part, [3 + 4 * (abs(p[0]) / EYE_A) for p in lo_part]))), LINE, 0.9)
        # the lid crease
        crease = [(x, y - 34) for x, y in upper if abs(x) < EYE_A * 0.72]
        line.fill(line.mask(T(stroke(crease, [3.5] * len(crease)))), LINE, 0.45)
    else:
        xs = np.linspace(-EYE_A, EYE_A, 61)
        if shape == "closed":
            curve = [(x, 34 * (1 - (x / EYE_A) ** 2) + 6) for x in xs]
        elif shape == "happy_closed":
            curve = [(x, -58 * (1 - (x / EYE_A) ** 2) + 30) for x in xs]
        else:  # squeeze
            curve = [(x, 10 * math.sin(x / EYE_A * 2.2) * out + 14) for x in xs]
        ws = [8 + 16 * math.sin(math.pi * (i / 60)) ** 0.7 for i in range(61)]
        line.fill(line.mask(T(stroke(curve, ws))), LINE)
        if shape == "squeeze":
            for dy in (-34, 30):                         # pinch marks at the outer corner
                mark = [(out * (EYE_A - 30), 14 + dy * 0.2), (out * (EYE_A + 44), 14 + dy)]
                line.fill(line.mask(T(stroke(mark, [8, 3]))), LINE)
        else:
            lash = [(out * (EYE_A - 6), curve[-1 if out > 0 else 0][1]), (out * (EYE_A + 36), curve[-1 if out > 0 else 0][1] + (26 if shape == "closed" else -22))]
            line.fill(line.mask(T(stroke(lash, [10, 3]))), LINE)
    return white, line, box


def draw_iris():
    lay = Layer(512, 512)
    c, r = 256, 118
    lay.fill(lay.mask(ellipse=(c, c, r, r)), IRIS_DARK)
    lay.fill(lay.mask(ellipse=(c, c + 4, r - 10, r - 12)), IRIS)
    lay.fill(lay.mask(ellipse=(c, c + 44, r - 34, r - 62)), IRIS_LIGHT, 0.8)
    lay.fill(lay.mask(ellipse=(c, c - 4, 50, 56)), PUPIL)
    top = lay.mask(ellipse=(c, c - 120, r + 30, 96))     # the lid's shade on the iris's top
    lay.fill(top, IRIS_DARK, 0.55, clip=lay.mask(ellipse=(c, c, r, r)) * (1 - lay.mask(ellipse=(c, c - 4, 50, 56))))
    return lay.image()


def draw_catchlight():
    c = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    for side in ("l", "r"):
        box = LAYOUT["boxes_px"]["eye_" + side]
        ix, iy = LAYOUT["anchors_px"]["iris_" + side]
        ox, oy = ix - box[0], iy - box[1]
        lay = Layer(box[2], box[3])
        lay.fill(lay.mask(ellipse=(ox - 46, oy - 48, 30, 21)), (255, 255, 255))
        lay.fill(lay.mask(ellipse=(ox + 44, oy + 50, 11, 11)), (255, 255, 255), 0.9)
        c.alpha_composite(on_canvas(lay.image(), box))
    return c


# ---------------------------------------------------------------- brows
BROW_SHAPES = {  # inner end (dx toward the nose, dy), middle dy, outer end dy, lift of the whole brow
    "neutral": (0, 12, -20, 10, 0), "raised": (0, 6, -40, 4, -44),
    "lowered": (10, 60, -4, -6, 22), "pinched_up": (-6, -44, -18, 34, -6),
}


def draw_brow(shape, side):
    box = LAYOUT["boxes_px"]["brow_" + side]
    ix, iy = LAYOUT["anchors_px"]["iris_" + side]
    ox, oy = ix - box[0], (iy - 205) - box[1]
    inn = 1 if side == "l" else -1                       # the nose's direction
    idx, idy, mdy, ody, lift = BROW_SHAPES[shape]
    p0 = (inn * (160 + idx), idy + lift); p1 = (0, mdy + lift - 14); p2 = (-inn * 178, ody + lift)
    curve, ws = [], []
    for i in range(41):
        t = i / 40
        x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
        y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
        curve.append((ox + x, oy + y)); ws.append(8 + 22 * math.sin(math.pi * min(1.0, t * 1.9 + 0.12)) ** 0.8 * (1 - t) ** 0.55 + 2)
    lay = Layer(box[2], box[3])
    lay.fill(lay.mask(stroke(curve, ws)), BROW)
    return lay.image(), box


# ---------------------------------------------------------------- mouths
def draw_mouth(shape):
    box = LAYOUT["boxes_px"]["mouth"]
    mx, my = LAYOUT["anchors_px"]["closed_mouth_seam"]
    ox, oy = mx - box[0], my - box[1]
    lay = Layer(box[2], box[3])
    T = lambda pts: [(ox + x, oy + y) for x, y in pts]
    def seam(half, corner_l, corner_r, mid, width=8):
        xs = np.linspace(-half, half, 41)
        pts = [(x, mid * (1 - (x / half) ** 2) + (corner_l if x < 0 else corner_r) * (x / half) ** 2) for x in xs]
        lay.fill(lay.mask(T(stroke(pts, [3 + (width - 3) * (1 - (x / half) ** 2) ** 0.5 for x in xs]))), LINE)
        return pts
    def opening(half, top, bottom, corner_dy=0.0, teeth=0.0, tongue=0.0, lower_teeth=0.0):
        xs = np.linspace(-half, half, 49)
        up = [(x, -top * (1 - (x / half) ** 2) ** 0.6 + corner_dy * (x / half) ** 2) for x in xs]
        lo = [(x, bottom * (1 - (x / half) ** 2) ** 0.7 + corner_dy * (x / half) ** 2) for x in xs]
        hole = lay.mask(T(up + lo[::-1]))
        lay.fill(hole, INSIDE)
        if tongue:
            lay.fill(lay.mask(ellipse=(ox, oy + bottom * 0.95, half * 0.6, bottom * tongue)), TONGUE, clip=hole)
        if teeth:
            lay.fill(lay.mask(T(up + [(x, y + teeth) for x, y in up][::-1])), TEETH, clip=hole)
        if lower_teeth:
            lay.fill(lay.mask(T(lo + [(x, y - lower_teeth) for x, y in lo][::-1])), TEETH, clip=hole)
        ring = up + lo[::-1] + [up[0]]
        lay.fill(lay.mask(T(stroke(ring, [7] * len(ring)))), LINE)
        return up, lo
    def lower_lip(y, half=46):
        pts = [(x, y + 5 * (1 - (x / half) ** 2)) for x in np.linspace(-half, half, 21)]
        lay.fill(lay.mask(T(stroke(pts, [5] * 21))), LIP, 0.75)
    if shape == "closed":
        seam(78, -4, -4, 5); lower_lip(26)
    elif shape == "smirk":
        seam(86, 2, -30, 6); lower_lip(24)
    elif shape == "smile":
        seam(104, -26, -26, 12); lower_lip(34)
    elif shape == "laugh":
        opening(118, 6, 120, corner_dy=-26, teeth=34, tongue=0.45)
    elif shape == "small_o":
        opening(38, 30, 36); lower_lip(52, 30)
    elif shape == "clench":
        up, lo = opening(104, 30, 40, teeth=30, lower_teeth=40)
        lay.fill(lay.mask(T(stroke([(-96, 3), (96, 3)], [4, 4]))), LINE, 0.7)
    elif shape == "shout":
        opening(88, 66, 110, teeth=30, tongue=0.4)
    elif shape == "hurt":
        opening(96, 14, 34, corner_dy=26, teeth=22)
    return lay.image(), box


def main(out):
    os.makedirs(out, exist_ok=True)
    for side in ("l", "r"):
        for shape in LAYOUT["eye_shapes"]:
            white, line, box = draw_eye(shape, side)
            if white:
                on_canvas(white.image(), box).save(os.path.join(out, "eye_%s_white_%s.png" % (side, shape)))
            on_canvas(line.image(), box).save(os.path.join(out, "eye_%s_line_%s.png" % (side, shape)))
        for shape in LAYOUT["brow_shapes"]:
            img, box = draw_brow(shape, side)
            on_canvas(img, box).save(os.path.join(out, "brow_%s_%s.png" % (side, shape)))
        draw_iris().save(os.path.join(out, "iris_%s.png" % side))
    for shape in LAYOUT["mouth_shapes"]:
        img, box = draw_mouth(shape)
        on_canvas(img, box).save(os.path.join(out, "mouth_%s.png" % shape))
    draw_catchlight().save(os.path.join(out, "catchlight.png"))
    manifest = {
        "version": 2, "name": "placeholder", "author": "claude (drawn by code)", "layout": "FACE_SET_V2_LAYOUT.json",
        "colours": {"skin": "#F7E1D8", "skin_shadow": "#D9B0A8", "line": "#2A1414", "eye_white": "#FBF7F4",
                    "iris": "#D99A2B", "brow": "#4A2A22", "lip": "#C9736B"},
        "iris_radius_px": 118, "missing": [], "extra_expressions": {},
    }
    json.dump(manifest, open(os.path.join(out, "face_set.json"), "w", encoding="utf-8"), indent=2)
    print("placeholder face set written:", len(os.listdir(out)), "files")


if __name__ == "__main__":
    main(sys.argv[1])
