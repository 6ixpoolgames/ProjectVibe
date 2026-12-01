# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
"""Draws invented runes for magic circles, seals and UI: strips that tile, atlases of single glyphs, or whole seals
(needs Pillow). The same seed always draws the same thing.

    python tools/vfx/make_runes.py strip out.png --style carved --glyphs 24 --seed 3
    python tools/vfx/make_runes.py strip out.png --style mixed --styles carved,eldritch --glyphs 24 --seed 5 --rails
    python tools/vfx/make_runes.py atlas out.png --style sigil --grid 8x8 --cell 128 --seed 9
    python tools/vfx/make_runes.py seal out.png --style carved --size 1024 --points 7 --seed 4
    python tools/vfx/make_runes.py seal out.png --size 128 --canvas 512x128 --line 2.5 --seed 2   # a small bold seal in a wide cell

Modes:
  strip   glyphs in a row that tiles left to right, with separator marks; wrap it round a ring through polar UVs
  atlas   one glyph per cell of a grid, read left to right, top to bottom; for particles, sprites and UI
  seal    a whole magic circle: rings, a dial of ticks, a ring of runes, a star polygon, a centre glyph

Styles (--style; "mixed" picks among --styles for each glyph, carved and sigil by default):
  carved    angular runes: a stem with branches, crossbars and pockets, like letters cut in stone
  sigil     alchemical marks: circles, arcs, crosses and triangles with dotted ends
  celestial constellations: stars (dots) joined by fine lines, one star brighter
  eldritch  hooks, curls and spirals, drawn in sweeping curves
  infernal  demonic marks: barbed stems, tridents, horned crescents, slit eyes, jagged spines and thorns

Channels (an RGB PNG; an effect reads one with the texture node's "channel"):
  r  the ink, white on black: what to draw
  g  the order each stroke is drawn in, 0..1 within its glyph (in a seal, across the whole seal): reveal ink where
     g <= progress and a rune writes itself stroke by stroke
  b  each glyph's place along a strip or atlas, 0..1 (in a seal, the rune ring's order round the circle; 0 on a seal's
     rings, dial and star, so b > 0 marks its runes): offset the reveal by it and the runes write one after another
"""
import argparse
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw

SUPERSAMPLE = 4
# Pixels of edge padding round every stroke in the order and glyph channels (see Canvas.image).
PADDING = 6
COLUMNS = (0.0, 0.5, 1.0)
ROWS = (0.0, 0.25, 0.5, 0.75, 1.0)


# --- Strokes ---------------------------------------------------------------------------------------------------------
# A glyph is a list of strokes, drawn in order. A stroke is a polyline in the glyph's box (0..1 each way, y down):
# {"pts": [(x, y), ...]}, or a dot: {"pts": [(x, y)], "dot": radius}. "w" scales its line width.

def line(a, b, w=1.0):
    return {"pts": [a, b], "w": w}


def polyline(points, closed=False, w=1.0):
    pts = list(points) + ([points[0]] if closed else [])
    return {"pts": pts, "w": w}


def dot(p, radius):
    return {"pts": [p], "dot": radius}


def arc(center, radius, start_deg, end_deg, w=1.0, steps=24):
    pts = []
    for i in range(steps + 1):
        a = math.radians(start_deg + (end_deg - start_deg) * i / steps)
        pts.append((center[0] + math.cos(a) * radius, center[1] + math.sin(a) * radius))
    return {"pts": pts, "w": w}


def bezier(p0, p1, p2, w=1.0, steps=20):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        pts.append(((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
                    (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]))
    return {"pts": pts, "w": w}


def anchor(c, r):
    return COLUMNS[c], ROWS[r]


# --- Scripts ---------------------------------------------------------------------------------------------------------

def carved(rng):
    strokes = []
    stems = [1] if rng.random() < 0.7 else [0, 2]
    for c in stems:
        strokes.append(line(anchor(c, 0 if rng.random() < 0.85 else 1), anchor(c, 4)))
    stem = stems[0]
    for _ in range(rng.choice((1, 2, 2, 3))):
        kind = rng.random()
        r = rng.randrange(0, 4)
        side = rng.choice((0, 2)) if len(stems) == 1 else 1
        if kind < 0.45:
            strokes.append(line(anchor(stem, r), anchor(side, min(4, max(0, r + rng.choice((-1, 1)))))))
        elif kind < 0.7:
            strokes.append(line(anchor(0, r), anchor(2, r)))
        elif kind < 0.88:
            strokes.append(polyline([anchor(stem, r), (COLUMNS[side], (ROWS[r] + ROWS[min(4, r + 1)]) / 2), anchor(stem, min(4, r + 1))]))
        else:
            strokes.append(polyline([anchor(0, r), anchor(1, min(4, r + 1)), anchor(2, r)]))
    if rng.random() < 0.25:
        strokes.append(dot(anchor(rng.choice((0, 2)), rng.choice((0, 4))), 0.09))
    return strokes


def sigil(rng):
    strokes = []
    main = rng.random()
    if main < 0.3:
        strokes.append(arc((0.5, 0.55), 0.32, -90, 270))
        if rng.random() < 0.6:
            strokes.append(dot((0.5, 0.55), 0.08))
    elif main < 0.55:
        start = rng.choice((200, 20, 110, 290))
        strokes.append(arc((0.5, 0.5), 0.42, start, start + rng.choice((180, 220, 260))))
    elif main < 0.8:
        strokes.append(line((0.5, 0.05), (0.5, 0.95)))
        y = rng.choice((0.3, 0.45, 0.6))
        strokes.append(line((0.1, y), (0.9, y)))
    else:
        tip, base = (0.08, 0.92) if rng.random() < 0.5 else (0.92, 0.08)
        strokes.append(polyline([(0.5, tip), (0.05, base), (0.95, base)], closed=True))
        if rng.random() < 0.5:
            strokes.append(line((0.2, 0.5), (0.8, 0.5)))
    for _ in range(rng.choice((0, 1, 1, 2))):
        add = rng.random()
        if add < 0.35:
            c = (rng.choice((0.2, 0.8)), rng.choice((0.12, 0.88)))
            strokes.append(arc(c, 0.12, -90, 270))
        elif add < 0.7:
            x = rng.choice((0.15, 0.5, 0.85))
            strokes.append(line((x, 0.0), (x, 0.22)))
            strokes.append(dot((x, 0.0), 0.07))
        else:
            strokes.append(arc((0.5, 0.95), 0.25, 180, 360))
    return strokes


def celestial(rng):
    """A constellation: three to six stars on a loose grid, joined in a chain (sometimes closing a loop), one brighter."""
    count = rng.randint(3, 6)
    cells = rng.sample([(c, r) for c in range(3) for r in range(5)], count)
    stars = [(COLUMNS[c] * 0.8 + 0.1 + rng.uniform(-0.08, 0.08), ROWS[r] * 0.85 + 0.075 + rng.uniform(-0.05, 0.05)) for c, r in cells]
    stars.sort(key=lambda p: (p[1], p[0]))
    strokes = []
    for a, b in zip(stars, stars[1:]):
        strokes.append(line(a, b, w=0.45))
    if count > 3 and rng.random() < 0.35:
        strokes.append(line(stars[-1], stars[0], w=0.45))
    bright = rng.randrange(count)
    for i, s in enumerate(stars):
        strokes.append(dot(s, 0.12 if i == bright else 0.065))
    return strokes


def eldritch(rng):
    """Sweeping hooks, curls and spirals."""
    strokes = []
    kind = rng.random()
    if kind < 0.4:      # a hook: a stem that curls over at the top or bottom
        top = rng.random() < 0.5
        y0, y1 = (0.95, 0.15) if top else (0.05, 0.85)
        bend = rng.choice((-1, 1))
        strokes.append(bezier((0.5, y0), (0.5, (y0 + y1) / 2), (0.5, y1)))
        strokes.append(bezier((0.5, y1), (0.5 + 0.5 * bend, y1 - (0.2 if top else -0.2)), (0.5 + 0.35 * bend, y1 + (0.3 if top else -0.3))))
    elif kind < 0.7:    # a spiral
        cx, cy = 0.5, 0.5
        pts = []
        turns = rng.uniform(1.3, 2.0)
        for i in range(48):
            t = i / 47
            a = t * turns * 2 * math.pi
            r = 0.05 + 0.4 * t
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r * 1.1))
        strokes.append({"pts": pts, "w": 1.0})
    else:               # an S-curve with a crossing stroke
        strokes.append(bezier((0.2, 0.05), (1.1, 0.35), (0.5, 0.5)))
        strokes.append(bezier((0.5, 0.5), (-0.1, 0.65), (0.8, 0.95)))
        if rng.random() < 0.6:
            strokes.append(line((0.15, 0.5), (0.85, 0.5)))
    if rng.random() < 0.5:
        strokes.append(dot((rng.choice((0.2, 0.8)), rng.choice((0.1, 0.9))), 0.08))
    return strokes


def infernal(rng):
    """Demonic marks: barbed stems, tridents, horned crescents, slit eyes and jagged spines, all sharp angles and thorns."""
    strokes = []
    kind = rng.random()
    if kind < 0.3:      # a stem with a barbed or forked head, and a crossbar low (an inverted cross)
        strokes.append(line((0.5, 0.05), (0.5, 0.95)))
        if rng.random() < 0.5:   # a trident
            strokes.append(polyline([(0.2, 0.05), (0.2, 0.22), (0.5, 0.32), (0.8, 0.22), (0.8, 0.05)]))
        else:                    # an arrowhead barb
            strokes.append(polyline([(0.28, 0.24), (0.5, 0.05), (0.72, 0.24)]))
        if rng.random() < 0.7:
            y = rng.uniform(0.62, 0.74)
            strokes.append(line((0.28, y), (0.72, y)))
    elif kind < 0.5:    # a horned crescent over a stake
        strokes.append(arc((0.5, 0.3), 0.3, 20, 160))
        strokes.append(polyline([(0.22, 0.4), (0.1, 0.06)]))
        strokes.append(polyline([(0.78, 0.4), (0.9, 0.06)]))
        strokes.append(polyline([(0.5, 0.62), (0.5, 0.95)]))
        strokes.append(polyline([(0.36, 0.8), (0.5, 0.95), (0.64, 0.8)]))
    elif kind < 0.7:    # a slit eye in a diamond, spikes off its corners
        strokes.append(polyline([(0.5, 0.12), (0.88, 0.5), (0.5, 0.88), (0.12, 0.5)], closed=True))
        strokes.append(line((0.5, 0.3), (0.5, 0.7)))
        for a, b in (((0.5, 0.12), (0.5, 0.0)), ((0.5, 0.88), (0.5, 1.0))):
            if rng.random() < 0.7:
                strokes.append(line(a, b))
        if rng.random() < 0.5:
            strokes.append(line((0.88, 0.5), (1.0, 0.38)))
            strokes.append(line((0.12, 0.5), (0.0, 0.38)))
    else:               # a jagged spine: a zigzag down the glyph, barbed at the bottom
        n = rng.choice((3, 4, 5))
        pts = [(0.5 + (0.26 if i % 2 else -0.26) * (1 if i else 0), 0.05 + 0.9 * i / n) for i in range(n + 1)]
        strokes.append(polyline(pts))
        last = pts[-1]
        strokes.append(polyline([(last[0] - 0.16, last[1] - 0.14), last, (last[0] + 0.16, last[1] - 0.14)]))
    for _ in range(rng.choice((0, 1, 2))):   # thorns off the side
        y = rng.uniform(0.3, 0.75)
        side = rng.choice((-1, 1))
        x0 = 0.5 + side * rng.uniform(0.0, 0.12)
        strokes.append(line((x0, y), (x0 + side * 0.28, y - 0.16)))
    if rng.random() < 0.3:
        strokes.append(dot((rng.choice((0.15, 0.85)), rng.choice((0.12, 0.88))), 0.06))
    return strokes


SCRIPTS = {"carved": carved, "sigil": sigil, "celestial": celestial, "eldritch": eldritch, "infernal": infernal}


def separator(rng):
    kind = rng.random()
    if kind < 0.4:
        return [polyline([(0.5, 0.3), (0.75, 0.5), (0.5, 0.7), (0.25, 0.5)], closed=True)]
    if kind < 0.75:
        return [dot((0.5, 0.35), 0.08), dot((0.5, 0.65), 0.08)]
    return [arc((0.5, 0.5), 0.18, -90, 270), dot((0.5, 0.5), 0.06)]


def glyph_for(style, styles, rng):
    pick = style if style != "mixed" else rng.choice(styles)
    return SCRIPTS[pick](rng)


# --- Drawing ---------------------------------------------------------------------------------------------------------

class Canvas:
    """Three greyscale layers drawn together at SUPERSAMPLE times the final size: ink, stroke order, glyph order."""

    def __init__(self, width, height):
        self.size = (width, height)
        self.layers = [Image.new("L", self.size, 0) for _ in range(3)]
        self.draws = [ImageDraw.Draw(layer) for layer in self.layers]

    def segment(self, a, b, width, order, glyph, value=255):
        for draw, fill in zip(self.draws, (value, order, glyph)):
            draw.line([a, b], fill=fill, width=width)
            r = width / 2
            for p in (a, b):   # round joints and ends
                draw.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=fill)

    def disc(self, c, radius, order, glyph):
        for draw, fill in zip(self.draws, (255, order, glyph)):
            draw.ellipse([c[0] - radius, c[1] - radius, c[0] + radius, c[1] + radius], fill=fill)

    def image(self, out_size):
        merged = Image.merge("RGB", self.layers).resize(out_size, Image.Resampling.LANCZOS)
        # Shrinking blends each stroke's order and glyph values with the black around it, so a stroke's soft edge would
        # read as an earlier order and appear before the stroke. Dividing by the ink's coverage restores the stroke's own
        # values right to its edge.
        import numpy as np
        rgb = np.asarray(merged).astype(np.float32)
        ink = np.maximum(rgb[..., 0:1], 1.0) / 255.0
        rgb[..., 1:3] = np.where(rgb[..., 0:1] > 8, np.minimum(rgb[..., 1:3] / ink, 255.0), 0.0)
        # Edge padding: the order and glyph values spread outward into the empty background, so texture filtering and
        # mipmaps blend a stroke only with its own values, never with the zeros around it (which would reveal it early).
        empty = rgb[..., 0] <= 8
        for _ in range(PADDING):
            for c in (1, 2):
                layer = rgb[..., c]
                grown = layer.copy()
                for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                    grown = np.maximum(grown, np.roll(np.roll(layer, dy, 0), dx, 1))
                rgb[..., c] = np.where(empty, grown, layer)
        return Image.fromarray(rgb.round().astype(np.uint8), "RGB")


def stroke_length(stroke):
    pts = stroke["pts"]
    return sum(math.dist(a, b) for a, b in zip(pts, pts[1:])) if len(pts) > 1 else 0.0


def draw_strokes(canvas, strokes, place, width, size, glyph_value, order_range=(0.0, 1.0)):
    """Draws strokes through place (box coordinates -> canvas pixels). Every point's stroke-order value climbs from
    order_range[0] to order_range[1] across the glyph in drawing order, by length along the strokes (a dot counts as
    a short stroke)."""
    lengths = [stroke_length(s) if "dot" not in s else 0.08 for s in strokes]
    total = sum(lengths) or 1.0
    lo, hi = order_range
    done = 0.0
    for stroke, length in zip(strokes, lengths):
        if "dot" in stroke:
            done += length
            order = lo + (hi - lo) * done / total
            canvas.disc(place(stroke["pts"][0]), stroke["dot"] * size, max(1, round(255 * order)), glyph_value)
            continue
        w = max(2, round(width * stroke.get("w", 1.0)))
        pts = stroke["pts"]
        for a, b in zip(pts, pts[1:]):
            # Long segments are split so the order value climbs along them, not in steps.
            pieces = max(1, int(math.dist(a, b) / 0.04))
            for i in range(pieces):
                p0 = (a[0] + (b[0] - a[0]) * i / pieces, a[1] + (b[1] - a[1]) * i / pieces)
                p1 = (a[0] + (b[0] - a[0]) * (i + 1) / pieces, a[1] + (b[1] - a[1]) * (i + 1) / pieces)
                done += math.dist(p0, p1)
                order = lo + (hi - lo) * done / total
                canvas.segment(place(p0), place(p1), w, max(1, round(255 * order)), glyph_value)


def boxed(box):
    x0, y0, x1, y1 = box
    return lambda p: (x0 + p[0] * (x1 - x0), y0 + p[1] * (y1 - y0))


# --- Modes -----------------------------------------------------------------------------------------------------------

def make_strip(args, rng):
    h = args.height * SUPERSAMPLE
    cell = round(h * 0.62)
    sep = round(cell * 0.55)
    slots = []
    for i in range(args.glyphs):
        slots.append(("glyph", glyph_for(args.style, args.styles, rng)))
        if args.every > 0 and (i + 1) % args.every == 0 and i + 1 < args.glyphs:
            slots.append(("sep", separator(rng)))
    total = sum(sep if kind == "sep" else cell for kind, _ in slots)
    canvas = Canvas(total, h)
    stroke = max(2, round(h * 0.055 * args.line))
    margin = h * (0.22 if args.rails else 0.12)
    x = 0
    glyph_count = sum(1 for kind, _ in slots if kind == "glyph")
    index = 0
    for kind, strokes in slots:
        width = sep if kind == "sep" else cell
        pad = width * (0.1 if kind == "sep" else 0.16)
        value = max(1, round(255 * (index + 0.5) / glyph_count))
        draw_strokes(canvas, strokes, boxed((x + pad, margin, x + width - pad, h - margin)), stroke, h - 2 * margin, value)
        if kind == "glyph":
            index += 1
        x += width
    if args.rails:
        rail = max(1, round(stroke * 0.5))
        for y in (h * 0.06, h * 0.94):
            canvas.segment((0, y), (total, y), rail, 1, 1, value=200)
        gap = cell / 3
        for i in range(int(total / gap)):
            tx = i * gap
            canvas.segment((tx, h * 0.06), (tx, h * 0.12), rail, 1, 1, value=160)
            canvas.segment((tx, h * 0.88), (tx, h * 0.94), rail, 1, 1, value=160)
    out_width = 1 << max(6, round(math.log2(total / SUPERSAMPLE)))
    return canvas.image((out_width, args.height))


def make_atlas(args, rng):
    columns, rows = (int(v) for v in args.grid.lower().split("x"))
    c = args.cell * SUPERSAMPLE
    canvas = Canvas(columns * c, rows * c)
    count = columns * rows
    for i in range(count):
        x, y = (i % columns) * c, (i // columns) * c
        value = max(1, round(255 * (i + 0.5) / count))
        pad = c * 0.18
        draw_strokes(canvas, glyph_for(args.style, args.styles, rng), boxed((x + pad * 1.4, y + pad, x + c - pad * 1.4, y + c - pad)),
                     max(2, round(c * 0.05 * args.line)), c - 2 * pad, value)
    return canvas.image((columns * args.cell, rows * args.cell))


def make_seal(args, rng):
    s = args.size * SUPERSAMPLE
    canvas = Canvas(s, s)
    cx = cy = s / 2
    R = s * 0.48
    width = max(2, round(s * 0.008 * args.line))
    def at(angle, radius):
        return cx + math.cos(angle) * radius, cy + math.sin(angle) * radius
    def ring(radius, w, order):
        pts = [((math.cos(a) * radius + cx) / s, (math.sin(a) * radius + cy) / s)
               for a in [i / 96 * 2 * math.pi for i in range(97)]]
        draw_strokes(canvas, [{"pts": pts, "w": w}], lambda p: (p[0] * s, p[1] * s), width, s, 0, order)
    # Outer rings and a dial of ticks: drawn first.
    ring(R, 1.4, (0.0, 0.06))
    ring(R * 0.93, 0.7, (0.06, 0.1))
    ticks = args.ticks
    for i in range(ticks):
        a = i / ticks * 2 * math.pi - math.pi / 2
        long = i % 4 == 0
        p0, p1 = at(a, R * 0.93), at(a, R * (0.86 if long else 0.895))
        canvas.segment(p0, p1, max(1, round(width * 0.6)), max(1, round(255 * (0.1 + 0.04 * i / ticks))), 0)
    # The rune ring: glyphs bent round the circle, written one after another.
    outer, inner = R * 0.84, R * 0.66
    count = args.glyphs
    for i in range(count):
        strokes = glyph_for(args.style, args.styles, rng)
        a0 = (i / count) * 2 * math.pi - math.pi / 2
        span = 2 * math.pi / count * 0.72
        def bend(p, a0=a0, span=span):
            ang = a0 + (p[0] - 0.5) * span + math.pi / count
            return at(ang, outer - p[1] * (outer - inner))
        lo = 0.14 + 0.56 * i / count
        draw_strokes(canvas, strokes, bend, width, outer - inner, max(1, round(255 * (i + 0.5) / count)), (lo, lo + 0.56 / count))
    ring(R * 0.62, 0.8, (0.7, 0.74))
    # A star polygon {n/k}, its points on the inner ring.
    n = args.points
    k = max(2, (n - 1) // 2) if n >= 5 else 1
    # A star {n/k} whose n and k share a factor (6 and 2: a hexagram) is that many polygons, each turned a step: trace them all.
    parts = math.gcd(n, k)
    loops = []
    for start in range(parts):
        star = []
        j = start
        for _ in range(n // parts + 1):
            a = j / n * 2 * math.pi - math.pi / 2
            star.append(((cx + math.cos(a) * R * 0.6) / s, (cy + math.sin(a) * R * 0.6) / s))
            j = (j + k) % n
        loops.append({"pts": star, "w": 0.9})
    draw_strokes(canvas, loops, lambda p: (p[0] * s, p[1] * s), width, s, 0, (0.74, 0.9))
    ring(R * 0.22, 0.8, (0.9, 0.93))
    # The centre glyph, large.
    g = R * 0.15
    draw_strokes(canvas, glyph_for(args.style, args.styles, rng), boxed((cx - g * 0.8, cy - g, cx + g * 0.8, cy + g)), width * 1.4, 2 * g, 255, (0.93, 1.0))
    image = canvas.image((args.size, args.size))
    if args.canvas:
        w, h = (int(v) for v in args.canvas.lower().split("x"))
        framed = Image.new("RGB", (w, h), (0, 0, 0))
        framed.paste(image, ((w - args.size) // 2, (h - args.size) // 2))
        return framed
    return image


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", choices=("strip", "atlas", "seal"))
    parser.add_argument("out")
    parser.add_argument("--style", choices=tuple(SCRIPTS) + ("mixed",), default="carved")
    parser.add_argument("--styles", default="carved,sigil", help="for --style mixed: the scripts to pick among, comma-separated")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--glyphs", type=int, default=24, help="strip: glyphs in the row; seal: runes round the ring")
    parser.add_argument("--height", type=int, default=64, help="strip: pixels tall")
    parser.add_argument("--every", type=int, default=6, help="strip: a separator after every N glyphs (0: none)")
    parser.add_argument("--rails", action="store_true", help="strip: a line above and below, with ticks")
    parser.add_argument("--grid", default="8x8", help="atlas: columns x rows")
    parser.add_argument("--cell", type=int, default=128, help="atlas: pixels per cell")
    parser.add_argument("--size", type=int, default=1024, help="seal: pixels across")
    parser.add_argument("--points", type=int, default=7, help="seal: the star polygon's points")
    parser.add_argument("--ticks", type=int, default=72, help="seal: ticks in the dial")
    parser.add_argument("--line", type=float, default=1.0, help="line weight: 2 doubles it (small seals and far-off rings need bolder lines)")
    parser.add_argument("--canvas", default="", help="seal: a WxH canvas to centre it in (for a seal repeated round a ring)")
    args = parser.parse_args()
    args.styles = [s for s in args.styles.split(",") if s in SCRIPTS] or ["carved", "sigil"]
    rng = random.Random(args.seed)
    image = {"strip": make_strip, "atlas": make_atlas, "seal": make_seal}[args.mode](args, rng)
    if max(image.size) > 1024:
        print("make_runes: warning: %dx%d is over the standards' 1024 px limit" % image.size)
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    image.save(args.out)
    print("make_runes: %s %s %dx%d (%s, seed %d)" % (args.mode, args.out, image.width, image.height, args.style, args.seed))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
