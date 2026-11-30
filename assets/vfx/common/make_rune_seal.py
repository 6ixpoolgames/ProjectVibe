# Written by Claude (claude-opus-5-5), 2026-12-01. History: docs/vfx/CHANGELOG.md.
# Writes rune_seal_ground.vfx.json and its seal texture: a magic seal on the ground that writes itself, holds while the
# game wants it (a telegraph, a summoning, a ward), then flares and fades.  python make_rune_seal.py
# The seal comes from tools/vfx/make_runes.py's seal mode; change its look by changing SEAL below.
import json, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
SEAL = ["--style", "carved", "--size", "1024", "--points", "7", "--glyphs", "28", "--ticks", "84", "--line", "1.6", "--seed", "4"]
subprocess.run([sys.executable, os.path.join(ROOT, "tools", "vfx", "make_runes.py"), "seal",
                os.path.join(ROOT, "assets", "vfx", "textures", "runes", "seal_ground.png")] + SEAL, check=True)
DURATION, HOLD_START, HOLD_END = 2.6, 1.1, 2.1
A, B = HOLD_START / DURATION, HOLD_END / DURATION     # the loop, as parts of a layer that lasts the whole effect
def hold(v0, v1, v2):
    return {"curve": [[0, v0], [A, v1], [B, v1], [1, v2]]}
seal_nodes = [
    {"id": "tex", "op": "texture", "texture": "seal", "channel": "rgba"},
    # writing: each part of the seal appears in the order the generator drew it (green), over the intro
    {"id": "ahead", "op": "math", "fn": "subtract", "a": {"curve": [[0, 0], [0.03, 0], [A * 0.92, 1.04], [1, 1.04]]}, "b": "tex.g"},
    {"id": "reveal", "op": "remap", "in": "ahead", "from": [0, 0.03], "to": [0, 1]},
    {"id": "ink", "op": "math", "fn": "multiply", "a": "tex.r", "b": "reveal"},
    # the pen: a hot edge right where the seal is being written
    {"id": "pen_far", "op": "remap", "in": "ahead", "from": [0.0, 0.06], "to": [1, 0]},
    {"id": "pen", "op": "math", "fn": "multiply", "a": "ink", "b": "pen_far"},
    # the chant: a highlight travelling round once a second and a half, once writing is done
    {"id": "pol", "op": "polar"},
    {"id": "chant", "op": "scroll", "uv": "pol", "texture": "sweep", "speed": [0.66, 0], "scale": [1, 1]},
    {"id": "chant_on", "op": "math", "fn": "multiply", "a": "chant", "b": hold(0, 0.9, 0)},
    {"id": "gain", "op": "math", "fn": "add", "a": 0.75, "b": "chant_on"},
    {"id": "lit", "op": "math", "fn": "multiply", "a": "ink", "b": "gain"},
    {"id": "glow_pen", "op": "math", "fn": "add", "a": "lit", "b": "pen"},
    # the runes (blue channel set) in gold, the rest of the seal in pale blue, the pen white-hot
    {"id": "rune_where", "op": "remap", "in": "tex.b", "from": [0.0, 0.004], "to": [0, 1]},
    {"id": "base", "op": "gradient_map", "in": "glow_pen", "gradient": [[0, "$secondary"], [0.5, "$primary"], [1, "#d8ecff"]]},
    {"id": "gold", "op": "mix", "a": "base", "b": "$accent", "t": "rune_where"},
    {"id": "tint", "op": "mix", "a": "gold", "b": "$core", "t": "pen"},
]
fx = {
    "format": "maneki-vfx/0", "name": "rune_seal_ground", "space": "3d", "duration": DURATION,
    "sustain": {"start": HOLD_START, "end": HOLD_END},
    "comment": "A magic seal on the ground that writes itself, written by make_rune_seal.py (change it there). Spawn it at the "
               "spot on the ground, any size: it is 2.4 m across at scale 1 (the game scales it to the area it marks). Intro "
               "0 to 1.1 s: the seal is written in the order its generator drew it (rings, dial, runes round the circle one "
               "after another, the star, the centre glyph), a white-hot pen at the writing edge. Held from 1.1 s while the "
               "game wants it (a telegraph, a summoning, a ward), the runes gold with a chant sweeping round; release() "
               "flares it and it fades by 2.6 s. Cues: written (1.1 s), released (2.1 s). No points.",
    "palette": {"core": "#ffffff", "primary": "#8fc8ff", "secondary": "#4a4cff", "accent": "#ffae3c", "dark": "#080a30"},
    "glow": {"intensity": 0.9, "bloom": 0.03, "threshold": 1.0},
    "assets": {"seal": "../textures/runes/seal_ground.png", "sweep": "../textures/runes/chant_sweep.png"},
    "preview": {"extent": 1.5, "ground": 0, "center": [0, 0.2, 0], "loops": 1},
    "events": [{"type": "cue", "at": HOLD_START, "name": "written"}, {"type": "cue", "at": HOLD_END, "name": "released"}],
    "layers": [
        {"id": "light", "type": "light", "role": "light", "position": [0, 0.4, 0], "color": "$primary", "range": 3.0,
         "attenuation": 1.5, "energy": {"curve": [[0, 0], [A, 1.2], [B, 1.2], [B + 0.04, 2.5], [1, 0]]}},
        {"id": "underglow", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.015, 0],
         "size": 2.5, "comment": "A faint pool of light under the seal.", "opacity": {"curve": [[0, 0], [A, 0.5], [B, 0.5], [B + 0.04, 0.9], [1, 0]]},
         "material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow", "radius": 0.95, "thickness": 0.9},
                                {"id": "dim", "op": "math", "fn": "multiply", "a": "g", "b": 0.18},
                                {"id": "ramp", "op": "gradient_map", "in": "dim", "gradient": [[0, "$dark"], [1, "$secondary"]]}],
                      "color": "ramp", "alpha": "dim", "emission": 1.0}},
        {"id": "seal", "type": "sprite", "role": "core", "billboard": False, "plane": "xz", "position": [0, 0.025, 0], "size": 2.4,
         "comment": "The seal itself.", "scale": {"curve": [[0, 1], [B, 1], [1, 1.12]], "ease": "out"},
         "opacity": {"curve": [[0, 1], [B, 1], [B + 0.05, 1], [1, 0]]},
         "material": {"nodes": seal_nodes, "color": "tint", "alpha": "glow_pen",
                      "emission": {"curve": [[0, 2.2], [B, 2.2], [B + 0.04, 4.0], [1, 1.5]]}}},
        {"id": "flare", "type": "sprite", "role": "glow", "billboard": False, "plane": "xz", "position": [0, 0.03, 0], "start": HOLD_END,
         "life": 0.45, "comment": "A ring that races outward when it's released.",
         "size": {"curve": [[0, 2.2], [1, 3.4]], "ease": "out"}, "opacity": {"curve": [[0, 1], [1, 0]]},
         "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "radius": 0.9, "thickness": 0.04, "softness": 0.03},
                                {"id": "ramp", "op": "gradient_map", "in": "r", "gradient": [[0, "$secondary"], [1, "$core"]]}],
                      "color": "ramp", "alpha": "r", "emission": 3.0}},
        {"id": "motes", "type": "burst", "role": "ambient", "start": 0.3, "rate": 14, "position": [0, 0.05, 0],
         "emit_shape": "ring", "emit_size": [1.05, 0, 0], "direction": [0, 1, 0], "spread": 0.2, "speed": [0.15, 0.35],
         "gravity": 0.05, "lifetime": [0.8, 1.3], "turbulence": 0.15, "flicker": 0.4, "size": [0.015, 0.03],
         "size_over_life": [[0, 0.5], [0.3, 1], [1, 0]], "alpha_over_life": [[0, 0], [0.3, 1], [1, 0]],
         "shape": "dot", "emission": 4, "color": [[0, "$accent"], [0.6, "$primary"], [1, "$secondary"]], "seed": 17},
    ],
}
out = os.path.join(HERE, "rune_seal_ground.vfx.json")
json.dump(fx, open(out, "w", encoding="utf-8"), indent=1)
print("wrote", out)
