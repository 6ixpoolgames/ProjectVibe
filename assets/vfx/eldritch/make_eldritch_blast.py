# Written by Claude (claude-opus-5-5), 2026-12-02. History: docs/vfx/CHANGELOG.md.
# Writes the eldritch blast, a primary ranged attack in three parts, plus its seal texture and preview sidecars:
#   eldritch_blast_cast  on the caster's palm: an infernal seal writes itself, void-purple motes gather, a flare at the release
#   eldritch_blast_bolt  the projectile: a void orb with a magenta rim, a purple trail, and lightning arcing off it as it flies
#   eldritch_blast_hit   where it lands: a flare, a shock ring, the seal burning out, shards, arcs lashing out, a wisp of smoke
#   python assets/vfx/eldritch/make_eldritch_blast.py
# The eldritch family's look (VFX_STANDARDS: families differ by tint, runes and shapes): void purple with a hot magenta accent,
# infernal runes (tools/vfx/make_runes.py --style infernal: barbs, tridents, horns, slit eyes) and a five-point star.
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
SEAL = os.path.join(ROOT, "assets", "vfx", "textures", "runes", "seal_infernal.png")
subprocess.run([sys.executable, os.path.join(ROOT, "tools", "vfx", "make_runes.py"), "seal", SEAL, "--style", "infernal",
                "--points", "5", "--size", "512", "--line", "2.2", "--seed", "13"], check=True)

PALETTE = {"core": "#f1e4ff", "primary": "#9d4dff", "secondary": "#4b1488", "accent": "#d63cff", "dark": "#12001f"}
GLOW = {"intensity": 0.9, "bloom": 0.05, "threshold": 1.0}
RELEASE = 0.37  # the cast clip's release marker (CastMissile, 0.367 s): the bolt leaves here


def effect(name, duration, comment, layers, **extra):
    fx = {"format": "maneki-vfx/0", "space": "3d", "palette": PALETTE, "glow": GLOW, "name": name, "duration": duration,
          "comment": comment}
    fx.update(extra)
    fx["layers"] = layers
    with open(os.path.join(HERE, name + ".vfx.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(fx, f, indent=1)
    print("wrote", name)


def sidecar(name, data):
    with open(os.path.join(HERE, name + ".preview.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=1)


def write_on(prefix, tex, start, end, by_glyph=0.6):
    """Reveals a rune texture stroke by stroke (green) and glyph by glyph (blue) from start to end of the layer's life."""
    progress = {"curve": [[0, 0], [start, 0], [end, 1.06], [1, 1.06]]}
    return [
        {"id": prefix + "_og", "op": "math", "fn": "multiply", "a": tex + ".g", "b": 1 - by_glyph},
        {"id": prefix + "_ob", "op": "math", "fn": "multiply", "a": tex + ".b", "b": by_glyph},
        {"id": prefix + "_order", "op": "math", "fn": "add", "a": prefix + "_og", "b": prefix + "_ob"},
        {"id": prefix + "_ahead", "op": "math", "fn": "subtract", "a": progress, "b": prefix + "_order"},
        {"id": prefix + "_reveal", "op": "remap", "in": prefix + "_ahead", "from": [0, 0.04], "to": [0, 1]},
        {"id": prefix + "_shown", "op": "math", "fn": "multiply", "a": tex + ".r", "b": prefix + "_reveal"},
    ]


def orb(size, emission, spin=360):
    """A void orb: a dark heart inside a hot magenta rim, with a faint five-point star turning in it."""
    return {"size": size, "rotation": {"curve": [[0, [0, 0, 0]], [1, [0, 0, spin]]]}, "material": {"nodes": [
        {"id": "g", "op": "shape", "shape": "glow", "radius": 0.75, "thickness": 0.9},
        {"id": "rim", "op": "shape", "shape": "ring", "radius": 0.5, "thickness": 0.2, "softness": 0.12},
        {"id": "star", "op": "shape", "shape": "star", "points": 5, "radius": 0.95, "thickness": 0.12, "softness": 0.04},
        {"id": "halo", "op": "math", "fn": "multiply", "a": "g", "b": 0.55},
        {"id": "lit", "op": "math", "fn": "max", "a": "halo", "b": "rim"},
        {"id": "body", "op": "math", "fn": "max", "a": "lit", "b": "star"},
        {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.55, "$accent"], [1, "$core"]]},
    ], "color": "ramp", "alpha": "body", "emission": emission}}


def arc_material(emission, color="$primary"):
    return {"nodes": [
        {"id": "edge", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.5, "feather_end": 0.5},
        {"id": "soft", "op": "remap", "in": "edge", "power": 1.5},
        {"id": "ramp", "op": "gradient_map", "in": "soft", "gradient": [[0, "$secondary"], [0.5, color], [0.85, "$accent"], [1, "$core"]]},
    ], "color": "ramp", "alpha": "soft", "emission": emission}


def arc(id_, start, end, width, seed, branches=2, jitter=0.3, strike=24, life=None, opacity=None, comment=None):
    layer = {"id": id_, "type": "beam", "role": "core", "from": start, "to": end, "shape": "jagged", "width": width,
             "jitter": jitter, "detail": 5, "roughness": 0.62, "strike_rate": strike, "branches": branches,
             "branch_length": 0.4, "branch_angle": 70, "branch_width": 0.6, "seed": seed, "material": arc_material(2.6)}
    if life is not None:
        layer["life"] = life
    if opacity is not None:
        layer["opacity"] = opacity
    if comment:
        layer["comment"] = comment
    return layer


# --- Part 1: the cast -------------------------------------------------------------------------------------------------------------

seal_cast = [{"id": "tex", "op": "texture", "texture": "seal", "channel": "rgba"}] + write_on("w", "tex", 0.0, 0.62)
effect("eldritch_blast_cast", 0.6,
       "Eldritch blast, part 1 of 3: the cast, on the point 'palm_r' (the game binds the caster's right palm). Spawned as the cast "
       "clip starts. An infernal seal writes itself before the palm while void-purple motes are pulled in, then at 0.37 s (cue "
       "'launch', the cast clip's release marker, when the game fires eldritch_blast_bolt) the seal flares and the palm bursts "
       "magenta. Written by make_eldritch_blast.py.",
       [
           {"id": "light", "type": "light", "role": "light", "follow": "palm_r", "life": 0.58, "color": "$primary", "range": 2.4,
            "attenuation": 1.4, "energy": {"curve": [[0, 0], [0.55, 1.1], [0.64, 2.8], [1, 0]]}, "flicker": 0.3, "flicker_rate": 20},
           {"id": "seal", "type": "sprite", "role": "core", "follow": "palm_r", "position": [0, 0, 0], "life": 0.56,
            "comment": "The seal before the palm, facing the camera: it writes itself up to the release, then flares, swells and fades.",
            "size": {"curve": [[0, 0.3], [0.6, 0.42], [0.7, 0.52], [1, 0.58]], "ease": "out"},
            "opacity": {"curve": [[0, 1], [0.66, 1], [0.85, 0.35], [1, 0]]},
            "rotation": {"curve": [[0, [0, 0, 0]], [1, [0, 0, -70]]]},
            "material": {"nodes": seal_cast + [
                {"id": "runes", "op": "remap", "in": "tex.b", "from": [0.0, 0.05], "to": [0, 1]},
                {"id": "tint", "op": "mix", "a": "$primary", "b": "$accent", "t": "runes"},
            ], "color": "tint", "alpha": "w_shown", "emission": {"curve": [[0, 2.2], [0.6, 2.6], [0.68, 6.0], [1, 2.0]]}}},
           dict({"id": "charge", "type": "sprite", "role": "glow", "follow": "palm_r", "life": RELEASE,
                 "comment": "The void gathering in the palm, swelling up to the release.",
                 "opacity": {"curve": [[0, 0], [0.25, 1], [1, 1]]}}, **orb({"curve": [[0, 0.06], [0.8, 0.26], [1, 0.36]], "ease": "in"},
                                                                             {"curve": [[0, 1.6], [1, 4.2]], "ease": "in"}, spin=240)),
           {"id": "gather", "type": "burst", "role": "sparks", "follow": "palm_r", "start": 0.02, "life": 0.32, "rate": 80, "seed": 7,
            "comment": "Motes and wisps drawn in to the palm.", "emit_shape": "sphere", "emit_size": [0.6, 0, 0], "radial": 1,
            "speed": [-5.0, -3.6], "lifetime": [0.11, 0.16], "size": [0.014, 0.03], "stretch": 0.035, "shape": "spark",
            "size_over_life": [[0, 1], [1, 1]], "alpha_over_life": [[0, 0], [0.3, 1], [1, 1]],
            "color": [[0, "$secondary"], [0.6, "$primary"], [1, "$accent"]], "emission": 3},
           {"id": "crackle", "type": "burst", "role": "sparks", "follow": "palm_r", "start": 0.12, "life": 0.25, "rate": 40, "seed": 11,
            "comment": "Tiny arcs snapping off the palm as the charge builds.", "emit_shape": "sphere", "emit_size": [0.05, 0, 0],
            "radial": 1, "speed": [2.5, 4.5], "drag": 8, "lifetime": [0.05, 0.09], "size": [0.008, 0.016], "stretch": 0.05,
            "shape": "spark", "color": [[0, "$core"], [1, "$accent"]], "emission": 4},
           {"id": "flare", "type": "sprite", "role": "flash", "follow": "palm_r", "start": RELEASE, "life": 0.15,
            "comment": "The release: a hot five-point flare.",
            "size": {"curve": [[0, 0.5], [0.3, 1.0], [1, 0.4]], "ease": "out"}, "opacity": {"curve": [[0, 1], [0.5, 0.8], [1, 0]]},
            "material": {"nodes": [
                {"id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.7},
                {"id": "star", "op": "shape", "shape": "star", "points": 5, "radius": 0.95, "thickness": 0.08, "softness": 0.03},
                {"id": "body", "op": "math", "fn": "max", "a": "g", "b": "star"},
                {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.5, "$accent"], [1, "$core"]]},
            ], "color": "ramp", "alpha": "body", "emission": {"curve": [[0, 5], [1, 1.5]]}}},
       ],
       preview={"extent": 1.2, "ground": 0, "center": [0, 1.3, 0]}, points={"palm_r": [0, 1.35, 0]},
       assets={"seal": "../textures/runes/seal_infernal.png"},
       events=[{"type": "cue", "at": 0.0, "name": "charge"}, {"type": "cue", "at": RELEASE, "name": "launch"}])
sidecar("eldritch_blast_cast", {"comment": "Preview only (tools/vfx/preview.sh): the courier's cast clip, starting with the effect.",
                                "clips": [[0.0, "CastMissile"]]})

# --- Part 2: the bolt --------------------------------------------------------------------------------------------------------------

effect("eldritch_blast_bolt", 0.4,
       "Eldritch blast, part 2 of 3: the bolt. It loops until the game frees it, and the game steers it by three points every "
       "frame: 'head' (where it is), 'tail' and 'tail_far' (fixed distances back along its path; VfxEffectComponent keeps them "
       "there). A void orb with a magenta rim, a purple trail, and lightning arcing along the trail and forking off it. "
       "Written by make_eldritch_blast.py.",
       [
           {"id": "light", "type": "light", "role": "light", "follow": "head", "color": "$primary", "range": 2.0, "attenuation": 1.5,
            "energy": 0.9, "flicker": 0.35, "flicker_rate": 22},
           {"id": "trail", "type": "beam", "role": "trail", "from": "tail_far", "to": "head", "width": 0.3,
            "comment": "The wake: void purple, thin at the tail.", "width_along": [[0, 0.2], [1, 1]],
            "material": {"nodes": [
                {"id": "edge", "op": "mask", "axis": "v", "start": 0, "end": 1, "feather_start": 0.5, "feather_end": 0.5},
                {"id": "soft", "op": "remap", "in": "edge", "power": 2},
                {"id": "swirl", "op": "noise", "scale": [10, 2], "speed": [-8, 0], "octaves": 2, "seed": 4},
                {"id": "grain", "op": "remap", "in": "swirl", "from": [0, 1], "to": [0.35, 1]},
                {"id": "win", "op": "mask", "axis": "u", "start": 0, "end": 1, "feather_start": 0.9, "feather_end": 0.02},
                {"id": "body", "op": "math", "fn": "multiply", "a": "soft", "b": "win"},
                {"id": "a", "op": "math", "fn": "multiply", "a": "body", "b": "grain"},
                {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.7, "$primary"], [1, "$accent"]]},
            ], "color": "ramp", "alpha": "a", "emission": 2.0}},
           arc("arc_a", "tail_far", "head", 0.045, 1, branches=3, comment="Lightning crawling along the trail, forking out."),
           arc("arc_b", "tail_far", "head", 0.035, 2, branches=2, jitter=0.4, strike=30),
           arc("arc_c", "tail", "head", 0.03, 3, branches=2, jitter=0.5, strike=36),
           dict({"id": "halo", "type": "sprite", "role": "glow", "follow": "head", "material": {"nodes": [
               {"id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.4}], "color": "$primary", "alpha": "g",
               "emission": 1.3}}, size=0.7),
           dict({"id": "orb", "type": "sprite", "role": "core", "follow": "head", "comment": "The bolt itself."},
                **orb(0.36, 4.0, spin=-540)),
           {"id": "sparks", "type": "burst", "role": "sparks", "follow": "head", "rate": 70, "seed": 9,
            "comment": "Sparks snapping off the orb.", "emit_shape": "sphere", "emit_size": [0.08, 0, 0], "radial": 1,
            "speed": [1.5, 3.5], "drag": 6, "lifetime": [0.08, 0.16], "size": [0.01, 0.022], "stretch": 0.04, "shape": "spark",
            "color": [[0, "$core"], [0.5, "$accent"], [1, "$primary"]], "emission": 3.5},
       ],
       loop=True, preview={"extent": 1.6, "ground": 0, "center": [0, 1.2, 0]},
       points={"head": [0.6, 1.2, 0], "tail": [0.15, 1.22, 0], "tail_far": [-0.6, 1.18, 0]})
sidecar("eldritch_blast_bolt", {
    "comment": "Preview only (tools/vfx/preview.sh): one bolt from the courier's raised right palm, straight at a target 4 m ahead "
               "(a primary attack flies straight). The tails trail the head as VfxEffectComponent sets them.",
    "seconds": 0.8, "preview": {"extent": 2.2, "center": [0, 1.3, -2.0], "ground": 0},
    "points": {"head": [[0.0, [0.25, 1.3, -0.4]], [0.25, [0.1, 1.3, -2.2]], [0.5, [0.0, 1.25, -4.0]]],
               "tail": {"of": "head", "lag": 0.04}, "tail_far": {"of": "head", "lag": 0.12}},
    "clips": [[0.0, "CastMissile"]], "clip_at": RELEASE})

# --- Part 3: the impact -------------------------------------------------------------------------------------------------------------

arc_ends = [[0.7, 0.35, 0.2], [-0.6, 0.5, -0.3], [0.2, -0.4, 0.65], [-0.3, -0.2, -0.75], [0.1, 0.8, 0.1]]
effect("eldritch_blast_hit", 0.7,
       "Eldritch blast, part 3 of 3: the impact, at the effect's origin (spawn it where the bolt ended). A magenta flare and a "
       "shock ring, the infernal seal burning out where it struck, shards flung out, lightning lashing out for a moment and a wisp "
       "of void smoke. Written by make_eldritch_blast.py.",
       [
           {"id": "light", "type": "light", "role": "light", "life": 0.4, "color": "$primary", "range": 3.0, "attenuation": 1.5,
            "energy": {"curve": [[0, 3.0], [0.25, 1.4], [1, 0]]}, "flicker": 0.3, "flicker_rate": 24},
           {"id": "flare", "type": "sprite", "role": "flash", "life": 0.16,
            "size": {"curve": [[0, 0.6], [0.3, 1.2], [1, 0.5]], "ease": "out"}, "opacity": {"curve": [[0, 1], [1, 0]]},
            "material": {"nodes": [
                {"id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.6},
                {"id": "star", "op": "shape", "shape": "star", "points": 5, "radius": 0.95, "thickness": 0.1, "softness": 0.03},
                {"id": "body", "op": "math", "fn": "max", "a": "g", "b": "star"},
                {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.5, "$accent"], [1, "$core"]]},
            ], "color": "ramp", "alpha": "body", "emission": {"curve": [[0, 6], [1, 2]]}}},
           {"id": "ring", "type": "sprite", "role": "glow", "life": 0.3, "comment": "The shock ring.",
            "size": {"curve": [[0, 0.3], [1, 1.6]], "ease": "out"}, "opacity": {"curve": [[0, 1], [1, 0]]},
            "material": {"nodes": [
                {"id": "r", "op": "shape", "shape": "ring", "radius": 0.85, "thickness": 0.12, "softness": 0.1},
                {"id": "ramp", "op": "gradient_map", "in": "r", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$accent"]]},
            ], "color": "ramp", "alpha": "r", "emission": 3}},
           {"id": "seal", "type": "sprite", "role": "core", "start": 0.02, "life": 0.34,
            "opacity": {"curve": [[0, 1], [0.5, 0.8], [1, 0]]},
            "comment": "The seal stamped where it struck, burning away from the edge in.",
            "size": {"curve": [[0, 0.6], [1, 0.95]], "ease": "out"}, "rotation": {"curve": [[0, [0, 0, 0]], [1, [0, 0, 50]]]},
            "material": {"nodes": [
                {"id": "tex", "op": "texture", "texture": "seal", "channel": "rgba"},
                {"id": "left", "op": "remap", "in": {"curve": [[0, 1.1], [1, -0.05]]}, "from": [0, 1], "to": [0, 1]},
                {"id": "burn", "op": "math", "fn": "subtract", "a": "left", "b": "tex.g"},
                {"id": "keep", "op": "remap", "in": "burn", "from": [0, 0.08], "to": [0, 1]},
                {"id": "ink", "op": "math", "fn": "multiply", "a": "tex.r", "b": "keep"},
                {"id": "runes", "op": "remap", "in": "tex.b", "from": [0.0, 0.05], "to": [0, 1]},
                {"id": "tint", "op": "mix", "a": "$primary", "b": "$accent", "t": "runes"},
            ], "color": "tint", "alpha": "ink", "emission": {"curve": [[0, 5], [1, 1.5]]}}},
           {"id": "shards", "type": "burst", "role": "sparks", "count": 28, "seed": 3, "comment": "Shards flung out.",
            "emit_shape": "sphere", "emit_size": [0.05, 0, 0], "radial": 1, "speed": [3.0, 6.5], "drag": 5, "gravity": -3,
            "lifetime": [0.25, 0.45], "size": [0.016, 0.034], "stretch": 0.04, "shape": "spark",
            "color": [[0, "$core"], [0.4, "$accent"], [1, "$secondary"]], "emission": 3.5},
           {"id": "smoke", "type": "burst", "role": "smoke", "start": 0.04, "count": 7, "seed": 5, "comment": "Void smoke curling up.",
            "emit_shape": "sphere", "emit_size": [0.12, 0, 0], "radial": 1, "speed": [0.3, 0.7], "drag": 2, "gravity": 0.6,
            "lifetime": [0.45, 0.65], "size": [0.18, 0.32], "size_over_life": [[0, 0.6], [1, 1.3]],
            "alpha_over_life": [[0, 0], [0.2, 0.8], [1, 0]], "shape": "smoke", "blend": "mix",
            "color": [[0, "$secondary"], [1, "$dark"]], "emission": 0.6},
       ] + [arc("lash_%d" % i, [0, 0, 0], end, 0.035, 20 + i, branches=1, jitter=0.35, strike=30, life=0.2,
                opacity={"curve": [[0, 1], [0.6, 1], [1, 0]]}, comment="Lightning lashing out." if i == 0 else None)
            for i, end in enumerate(arc_ends)],
       preview={"extent": 1.4, "ground": -1.2, "center": [0, 0, 0]},
       assets={"seal": "../textures/runes/seal_infernal.png"})
