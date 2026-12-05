# Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
"""Draws the placeholder side-view shapes for the face's view prototypes: one image of four layers, top to bottom
(eye open, eye shut, mouth closed, mouth open), each 512 x 512, drawn as seen from the character's left (the face points
to the image's left) with the part's place on the head at the image's middle.

    python tools/face/make_placeholder_side.py <out.png>
"""
import sys

from PIL import Image, ImageDraw

SIZE = 512
S = 4  # drawn at four times the size, then shrunk, for smooth edges
LINE = (42, 20, 20, 255)
BROW = (74, 44, 36, 255)
WHITE = (250, 246, 242, 255)
IRIS = (214, 150, 40, 255)
IRIS_DARK = (150, 92, 24, 255)
PUPIL = (40, 22, 16, 255)
INSIDE = (112, 38, 44, 255)


def scaled(points):
    return [(x * S, y * S) for x, y in points]


def curve(draw, points, width, fill):
    draw.line(scaled(points), fill=fill, width=width * S, joint="curve")
    for x, y in (points[0], points[-1]):
        r = width / 2
        draw.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=fill)


def arc(a, b, c, steps=16):
    """Points along the curve from a to c that bends toward b."""
    out = []
    for i in range(steps + 1):
        t = i / steps
        out.append(((1 - t) ** 2 * a[0] + 2 * t * (1 - t) * b[0] + t * t * c[0], (1 - t) ** 2 * a[1] + 2 * t * (1 - t) * b[1] + t * t * c[1]))
    return out


def layer():
    image = Image.new("RGBA", (SIZE * S, SIZE * S), (0, 0, 0, 0))
    return image, ImageDraw.Draw(image)


def brow(draw):
    curve(draw, arc((176, 150), (250, 112), (350, 140)), 9, BROW)


def eye_open():
    image, draw = layer()
    lid = arc((206, 232), (262, 150), (372, 262))
    under = arc((372, 262), (300, 322), (222, 318))
    front = arc((222, 318), (204, 280), (206, 232))
    opening = scaled(lid + under + front)
    draw.polygon(opening, fill=WHITE)
    # the iris is a narrow oval from the side, cut off by the lids
    iris, iris_draw = layer()
    iris_draw.ellipse([212 * S, 176 * S, 296 * S, 336 * S], fill=IRIS_DARK)
    iris_draw.ellipse([220 * S, 196 * S, 290 * S, 330 * S], fill=IRIS)
    iris_draw.ellipse([228 * S, 222 * S, 268 * S, 300 * S], fill=PUPIL)
    iris_draw.ellipse([244 * S, 204 * S, 272 * S, 232 * S], fill=(255, 255, 255, 255))
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).polygon(opening, fill=255)
    image.paste(iris, (0, 0), Image.composite(iris.getchannel("A"), Image.new("L", image.size, 0), mask))
    curve(draw, lid, 13, LINE)
    curve(draw, [(372, 262), (392, 250)], 9, LINE)
    curve(draw, arc((340, 296), (290, 322), (236, 320)), 4, LINE)
    brow(draw)
    return image


def eye_shut():
    image, draw = layer()
    curve(draw, arc((208, 262), (280, 312), (376, 262)), 12, LINE)
    curve(draw, [(376, 262), (394, 250)], 8, LINE)
    brow(draw)
    return image


def mouth_closed():
    image, draw = layer()
    curve(draw, arc((256, 256), (282, 262), (306, 252)), 6, LINE)
    return image


def mouth_open():
    image, draw = layer()
    draw.polygon(scaled([(254, 232), (312, 250), (300, 268), (256, 288)]), fill=INSIDE)
    curve(draw, [(254, 232), (312, 250), (300, 268), (256, 288)], 5, LINE)
    return image


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    strip = Image.new("RGBA", (SIZE, SIZE * 4), (0, 0, 0, 0))
    for i, make in enumerate((eye_open, eye_shut, mouth_closed, mouth_open)):
        strip.paste(make().resize((SIZE, SIZE), Image.LANCZOS), (0, SIZE * i))
    strip.save(sys.argv[1])
    print("side shapes saved: " + sys.argv[1])
    return 0


if __name__ == "__main__":
    sys.exit(main())
