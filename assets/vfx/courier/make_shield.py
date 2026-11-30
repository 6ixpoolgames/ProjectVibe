# Written by Claude (the art and animation session), 2026-11-30; moved into the framework by the VFX lead, 2026-12-01. History: docs/vfx/CHANGELOG.md.
# Writes courier_shield.vfx.json. The shield is built from one "magic circle" recipe used three times, so the
# recipe lives here once instead of being copied by hand into three layers:  python make_shield.py
import json, os
A, B = 0.206, 0.794          # where the loop starts and ends, as a part of a layer that lasts the whole effect
def hold(v0, v1, v2):        # a value through intro, loop, outro
    return {"curve": [[0, v0], [A, v1], [B, v1], [1, v2]]}
def circle(seed, glyph_speed, spin, emission, wipe=True):
    """A flat arcane circle: rings, a dial of ticks, a band of glyphs that crawls round, a hexagram that turns
    60 degrees a loop (it looks the same every 60, so the loop has no seam), an inner ring and a core star."""
    n = [
        {"id": "pol", "op": "polar"},
        {"id": "ring_a", "op": "shape", "shape": "ring", "radius": 0.96, "thickness": 0.022, "softness": 0.01},
        {"id": "ring_b", "op": "shape", "shape": "ring", "radius": 0.845, "thickness": 0.012, "softness": 0.008},
        {"id": "ring_c", "op": "shape", "shape": "ring", "radius": 0.66, "thickness": 0.014, "softness": 0.008},
        {"id": "ring_d", "op": "shape", "shape": "ring", "radius": 0.30, "thickness": 0.012, "softness": 0.008},
        {"id": "r1", "op": "math", "fn": "max", "a": "ring_a", "b": "ring_b"},
        {"id": "r2", "op": "math", "fn": "max", "a": "ring_c", "b": "ring_d"},
        {"id": "rings", "op": "math", "fn": "max", "a": "r1", "b": "r2"},
        # the dial: 48 ticks between the two outer rings
        {"id": "rays", "op": "shape", "shape": "rays", "points": 48, "radius": 1.0, "thickness": 0.28, "softness": 0.02},
        {"id": "tick_band", "op": "mask", "uv": "pol", "axis": "v", "start": 0.865, "end": 0.94, "feather_start": 0.006, "feather_end": 0.006},
        {"id": "ticks", "op": "math", "fn": "multiply", "a": "rays", "b": "tick_band"},
        # the glyphs: thin arcs around scattered points, cut to a band, crawling round the circle
        {"id": "crawl", "op": "scroll", "uv": "pol", "speed": [glyph_speed, 0]},
        {"id": "cells", "op": "voronoi", "uv": "crawl", "scale": [30, 9], "jitter": 1, "seed": seed},
        {"id": "g_up", "op": "remap", "in": "cells", "from": [0.26, 0.31], "to": [0, 1]},
        {"id": "g_down", "op": "remap", "in": "cells", "from": [0.33, 0.38], "to": [1, 0]},
        {"id": "g_arcs", "op": "math", "fn": "min", "a": "g_up", "b": "g_down"},
        {"id": "g_band", "op": "mask", "uv": "pol", "axis": "v", "start": 0.69, "end": 0.825, "feather_start": 0.01, "feather_end": 0.01},
        {"id": "glyphs", "op": "math", "fn": "multiply", "a": "g_arcs", "b": "g_band"},
        # the hexagram: two triangle outlines, turning
        {"id": "turn", "op": "uv_transform", "rotate": {"curve": [[0, 0], [A, 0], [B, 60 * spin], [1, 60 * spin]]}},
        {"id": "turn2", "op": "uv_transform", "uv": "turn", "rotate": 180},
        {"id": "t1o", "op": "shape", "uv": "turn", "shape": "star", "points": 3, "radius": 0.64, "thickness": 0.5, "softness": 0.006},
        {"id": "t1i", "op": "shape", "uv": "turn", "shape": "star", "points": 3, "radius": 0.585, "thickness": 0.5, "softness": 0.006},
        {"id": "t2o", "op": "shape", "uv": "turn2", "shape": "star", "points": 3, "radius": 0.64, "thickness": 0.5, "softness": 0.006},
        {"id": "t2i", "op": "shape", "uv": "turn2", "shape": "star", "points": 3, "radius": 0.585, "thickness": 0.5, "softness": 0.006},
        {"id": "tri1", "op": "math", "fn": "subtract", "a": "t1o", "b": "t1i"},
        {"id": "tri2", "op": "math", "fn": "subtract", "a": "t2o", "b": "t2i"},
        {"id": "hexagram", "op": "math", "fn": "max", "a": "tri1", "b": "tri2"},
        # the core: a small six-point star and a faint fill
        {"id": "core_star", "op": "shape", "uv": "turn2", "shape": "star", "points": 6, "radius": 0.2, "thickness": 0.45, "softness": 0.01},
        {"id": "core_dim", "op": "math", "fn": "multiply", "a": "core_star", "b": 0.7},
        {"id": "fill", "op": "shape", "shape": "glow", "radius": 0.95, "thickness": 0.5},
        {"id": "fill_dim", "op": "math", "fn": "multiply", "a": "fill", "b": 0.04},
        {"id": "l1", "op": "math", "fn": "max", "a": "rings", "b": "ticks"},
        {"id": "l2", "op": "math", "fn": "max", "a": "glyphs", "b": "hexagram"},
        {"id": "l3", "op": "math", "fn": "max", "a": "l1", "b": "l2"},
        {"id": "lines", "op": "math", "fn": "max", "a": "l3", "b": "core_dim"},
        {"id": "all", "op": "math", "fn": "add", "a": "lines", "b": "fill_dim"},
    ]
    alpha = "all"
    if wipe:                 # drawn on round the circle during the intro, wiped off during the outro
        n += [{"id": "wipe", "op": "mask", "uv": "pol", "axis": "u", "start": {"curve": [[0, 0], [B, 0], [1, 1.0]]},
               "end": {"curve": [[0, 0.0], [A * 0.8, 1.0], [1, 1.0]]}, "feather_start": 0.0, "feather_end": 0.0},
              {"id": "drawn", "op": "math", "fn": "multiply", "a": "all", "b": "wipe"}]
        alpha = "drawn"
    # lines in pale blue, the glyphs and the core star picked out in gold
    n.append({"id": "ramp", "op": "gradient_map", "in": "all", "gradient": [[0, "$secondary"], [0.5, "$primary"], [1, "#d8ecff"]]})
    n.append({"id": "gold_where", "op": "math", "fn": "max", "a": "glyphs", "b": "core_star"})
    n.append({"id": "tint", "op": "mix", "a": "ramp", "b": "$accent", "t": "gold_where"})
    return {"nodes": n, "color": "tint", "alpha": alpha, "emission": emission, "depth_test": True}
fx = {
    "format": "maneki-vfx/0", "name": "courier_shield", "space": "3d", "duration": 1.7,
    "sustain": {"start": 0.35, "end": 1.35},
    "comment": "The courier's shield, held by the game; written by make_shield.py (change it there). Place it at her feet, facing as she faces (her front is -z). Arcane circles: a ward standing in front of her raised palm with a smaller one ahead of it, a circle on the ground under her, a band of glyphs circling her at chest height, a faint bubble that shows what is protected. Each circle has rings, a dial of ticks, a crawling band of glyphs and a hexagram that turns 60 degrees a loop. Intro 0 to 0.35 s: a flash on the point 'palm_l' (the game binds her left palm) and the circles are drawn on round their rim. Loop 0.35 to 1.35 s while held. Outro to 1.7 s after release(): wiped off the other way. Cues: up, down.",
    "palette": {"core": "#ffffff", "primary": "#8fc8ff", "secondary": "#4a4cff", "accent": "#ffd98a", "dark": "#080a30"},
    "glow": {"intensity": 0.9, "bloom": 0.03, "threshold": 1.0},
    "preview": {"extent": 1.8, "ground": 0, "center": [0, 0.95, 0], "loops": 2},
    "points": {"palm_l": [-0.25, 1.4, -0.45]},
    "events": [{"type": "cue", "at": 0.35, "name": "up"}, {"type": "cue", "at": 1.35, "name": "down"}],
    "layers": [
        {"id": "light", "type": "light", "role": "light", "position": [0, 1.1, -0.5], "color": "$primary", "range": 3.0, "attenuation": 1.5,
         "energy": {"curve": [[0, 0], [0.1, 2.0], [A, 0.9], [0.5, 1.2], [B, 0.9], [1, 0]]}},
        {"id": "palm_flash", "type": "sprite", "role": "glow", "follow": "palm_l", "start": 0.0, "life": 0.3,
         "size": {"curve": [[0, 0.2], [0.3, 0.8], [1, 0.3]], "ease": "out"}, "opacity": {"curve": [[0, 1], [0.6, 0.8], [1, 0]]},
         "material": {"nodes": [
             {"id": "g", "op": "shape", "shape": "glow", "radius": 0.9, "thickness": 0.7},
             {"id": "star", "op": "shape", "shape": "star", "points": 6, "radius": 1.0, "thickness": 0.06, "softness": 0.03},
             {"id": "body", "op": "math", "fn": "max", "a": "g", "b": "star"},
             {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.5, "$primary"], [0.9, "$core"]]}],
             "color": "ramp", "alpha": "body", "emission": {"curve": [[0, 4], [1, 1.5]]}}},
        {"id": "ground_circle", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.03, 0], "size": 2.7,
         "comment": "The circle she stands in.", "scale": hold(0.6, 1.0, 1.05), "opacity": hold(1, 1, 0.6),
         "material": circle(3, 0.03, 1, 1.7)},
        {"id": "ward", "type": "sprite", "role": "core", "billboard": False, "plane": "xy", "position": [0, 1.12, -0.85], "size": 2.0,
         "comment": "The shield itself: a circle standing between her palm and whatever comes.",
         "scale": {"curve": [[0, 0.3], [0.12, 1.06], [A, 1.0], [B, 1.0], [1, 1.08]]}, "material": circle(11, -0.04, -1, 1.9)},
        {"id": "ward_front", "type": "sprite", "role": "core", "billboard": False, "plane": "xy", "position": [0, 1.12, -1.05], "size": 1.05,
         "comment": "A smaller circle ahead of the ward, turning the other way: depth when seen from the side.",
         "scale": {"curve": [[0, 0.2], [0.16, 1.1], [A, 1.0], [B, 1.0], [1, 1.1]]}, "material": circle(23, 0.08, 1, 1.5)},
        {"id": "glyph_band", "type": "mesh_shell", "role": "glow", "position": [0, 1.05, 0],
         "comment": "A band of glyphs circling her at chest height, between two thin lines.",
         "mesh": {"shape": "cylinder", "radius_bottom": 1.0, "radius_top": 1.0, "height": 0.2, "segments": 64},
         "scale": {"curve": [[0, 0.4], [0.14, 1.04], [A, 1.0], [B, 1.0], [1, 1.1]]},
         "opacity": hold(0, 1, 0),
         "material": {"nodes": [
             {"id": "crawl", "op": "scroll", "speed": [0.06, 0]},
             {"id": "cells", "op": "voronoi", "uv": "crawl", "scale": [44, 2], "jitter": 1, "seed": 7},
             {"id": "g_up", "op": "remap", "in": "cells", "from": [0.26, 0.31], "to": [0, 1]},
             {"id": "g_down", "op": "remap", "in": "cells", "from": [0.33, 0.38], "to": [1, 0]},
             {"id": "arcs", "op": "math", "fn": "min", "a": "g_up", "b": "g_down"},
             {"id": "inside", "op": "mask", "axis": "v", "start": 0.14, "end": 0.86, "feather_start": 0.04, "feather_end": 0.04},
             {"id": "glyphs", "op": "math", "fn": "multiply", "a": "arcs", "b": "inside"},
             {"id": "lo", "op": "mask", "axis": "v", "start": 0.0, "end": 0.1, "feather_start": 0.03, "feather_end": 0.03},
             {"id": "hi", "op": "mask", "axis": "v", "start": 0.9, "end": 1.0, "feather_start": 0.03, "feather_end": 0.03},
             {"id": "rails", "op": "math", "fn": "max", "a": "lo", "b": "hi"},
             {"id": "all", "op": "math", "fn": "max", "a": "glyphs", "b": "rails"},
             {"id": "ramp", "op": "gradient_map", "in": "all", "gradient": [[0, "$secondary"], [0.5, "$primary"], [1, "#d8ecff"]]},
             {"id": "tint", "op": "mix", "a": "ramp", "b": "$accent", "t": "glyphs"}],
             "color": "tint", "alpha": "all", "emission": 1.7}},
        {"id": "bubble", "type": "mesh_shell", "role": "glow", "position": [0, 0.95, 0],
         "comment": "What is protected: only the rim of a sphere and the seam where it meets the ground, kept faint.",
         "mesh": {"shape": "sphere", "radius": 1.25, "segments": 48},
         "scale": {"curve": [[0, 0.2], [0.12, 1.05], [A, 1.0], [B, 1.0], [1, 1.04]]},
         "opacity": {"curve": [[0, 0], [0.08, 0.6], [A, 0.4], [0.5, 0.5], [B, 0.4], [1, 0]]},
         "material": {"nodes": [
             {"id": "rim", "op": "fresnel", "power": 3.0},
             {"id": "soft", "op": "depth_fade", "distance": 0.15},
             {"id": "contact", "op": "math", "fn": "subtract", "a": 1, "b": "soft"},
             {"id": "heat", "op": "math", "fn": "add", "a": "rim", "b": "contact"},
             {"id": "ramp", "op": "gradient_map", "in": "heat", "gradient": [[0, "$dark"], [0.4, "$secondary"], [0.8, "$primary"], [1, "$core"]]}],
             "color": "ramp", "alpha": "heat", "emission": 1.2}},
        {"id": "motes", "type": "burst", "role": "ambient", "start": 0.2, "rate": 10,
         "position": [0, 0.5, 0], "emit_shape": "sphere", "emit_size": [0.8, 0, 0], "direction": [0, 1, 0], "spread": 1,
         "speed": [0.05, 0.15], "gravity": 0.12, "lifetime": [0.8, 1.3], "turbulence": 0.2, "flicker": 0.4,
         "size": [0.02, 0.04], "size_over_life": [[0, 0.5], [0.3, 1], [1, 0]], "alpha_over_life": [[0, 0], [0.3, 1], [1, 0]],
         "shape": "dot", "emission": 4, "color": [[0, "$accent"], [0.5, "$primary"], [1, "$secondary"]], "seed": 61},
    ],
}
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "courier_shield.vfx.json")
json.dump(fx, open(out, "w", encoding="utf-8"), indent=1)
print("wrote", out)
