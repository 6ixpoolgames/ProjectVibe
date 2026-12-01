# Written by Claude (claude-opus-5-5), 2026-12-02. History: docs/vfx/CHANGELOG.md.
# Writes the eldritch blast, a primary ranged attack in three parts, plus its seal texture and preview sidecars:
#   eldritch_blast_cast  an infernal seal writes itself in the air where the bolt leaves; tendrils flow into it from the palm
#   eldritch_blast_bolt  the projectile: an elongated teardrop of void energy, a purple trail, slick viscous lightning snaking round it
#   eldritch_blast_hit   where it lands: a flare, a shock ring, the seal burning out, shards, tendrils lashing out, smoke
#   python assets/vfx/eldritch/make_eldritch_blast.py
# The eldritch family's look (VFX_STANDARDS: families differ by tint, runes and shapes): void purple with a hot magenta accent,
# infernal runes (tools/vfx/make_runes.py --style infernal: barbs, tridents, horns, slit eyes) and a five-point star.
import json, math, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
SEAL = os.path.join(ROOT, "assets", "vfx", "textures", "runes", "seal_infernal.png")
subprocess.run([sys.executable, os.path.join(ROOT, "tools", "vfx", "make_runes.py"), "seal", SEAL, "--style", "infernal",
                "--points", "5", "--size", "512", "--line", "2.2", "--seed", "13"], check=True)

STRIP = os.path.join(ROOT, "assets", "vfx", "textures", "runes", "strip_infernal.png")
STRIP_GLYPHS = 24
subprocess.run([sys.executable, os.path.join(ROOT, "tools", "vfx", "make_runes.py"), "strip", STRIP, "--style", "infernal",
                "--glyphs", str(STRIP_GLYPHS), "--rails", "--seed", "21"], check=True)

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


MUZZLE = [0, 1.3, -0.55]  # where the shot leaves, in the caster's facing frame: RangedAttackDefinition's muzzle (eyes 1.6 m - 0.3, 0.5 ahead)


def viscous_material(seed, amp=0.32, thick=(0.05, 0.13), flow=-2.6, writhe=0.9, emission=3.0, grow=None):
    """Slick, viscous lightning drawn inside a wide ribbon: one smooth filament that snakes across the ribbon (its centre line
    from a noise along u, the noise sampled further on in time so the shape writhes), swelling and thinning along its length
    like a drip of something thick, with a bright core and a soft sheen. u runs from the beam's start (0) to its end (1).
    grow: a curve (0..1 over the layer's life) for how far along the beam the filament has reached, for tendrils that lash out."""
    nodes = [
        # where the filament crosses the ribbon (0..1 across), and how thick it is there
        {"id": "path", "op": "noise", "scale": [2.2, 0.001], "speed": [flow, writhe], "octaves": 1, "seed": seed},
        # the noise rarely nears 0 or 1, so the path stays smooth; the clamp keeps the filament off the ribbon's edges, where it
        # would otherwise run flat along them
        {"id": "centre", "op": "remap", "in": "path", "from": [0.05, 0.95], "to": [max(0.1, 0.5 - 1.4 * amp), min(0.9, 0.5 + 1.4 * amp)]},
        {"id": "swell", "op": "noise", "scale": [3.5, 0.001], "speed": [flow * 1.3, writhe * 0.7], "octaves": 1, "seed": seed + 50},
        {"id": "inv", "op": "remap", "in": "swell", "from": [0.2, 0.8], "to": [1 / thick[0], 1 / thick[1]]},
        # distance across from the centre line, in filament half-widths
        {"id": "above", "op": "math", "fn": "subtract", "a": "uv.y", "b": "centre"},
        {"id": "below", "op": "math", "fn": "subtract", "a": "centre", "b": "uv.y"},
        {"id": "off", "op": "math", "fn": "max", "a": "above", "b": "below"},
        {"id": "dist", "op": "math", "fn": "multiply", "a": "off", "b": "inv"},
        {"id": "core", "op": "remap", "in": "dist", "from": [1, 0], "to": [0, 1], "power": 0.6},
        {"id": "sheen", "op": "remap", "in": "dist", "from": [3.5, 0], "to": [0, 0.45], "power": 2.5},
        {"id": "body", "op": "math", "fn": "max", "a": "core", "b": "sheen"},
        # thin out at both ends
        {"id": "ends", "op": "mask", "axis": "u", "start": 0, "end": 1, "feather_start": 0.35, "feather_end": 0.12},
    ]
    shown = "ends"
    if grow is not None:
        nodes += [
            {"id": "reach", "op": "math", "fn": "subtract", "a": grow, "b": "uv.x"},
            {"id": "grown", "op": "remap", "in": "reach", "from": [0, 0.08], "to": [0, 1]},
            {"id": "grown_ends", "op": "math", "fn": "multiply", "a": "ends", "b": "grown"},
        ]
        shown = "grown_ends"
    nodes += [
        {"id": "a", "op": "math", "fn": "multiply", "a": "body", "b": shown},
        {"id": "ramp", "op": "gradient_map", "in": "body",
         "gradient": [[0, "$secondary"], [0.4, "$primary"], [0.75, "$accent"], [1, "$core"]]},
    ]
    return {"nodes": nodes, "color": "ramp", "alpha": "a", "emission": emission}


def tendril(id_, from_point, to_point, width, seed, comment=None, **opts):
    """A beam drawing one viscous filament (see viscous_material); width is how far it may snake from side to side."""
    layer_keys = ("life", "start", "opacity")
    # A straight ribbon: the filament's snaking is all in the material, so one segment does (a beam's mesh is rebuilt on the CPU
    # whenever its ends or the camera move, which for a projectile is every frame).
    layer = {"id": id_, "type": "beam", "role": "core", "from": from_point, "to": to_point, "width": width, "segments": 1,
             "material": viscous_material(seed, **{k: v for k, v in opts.items() if k not in layer_keys})}
    for k in layer_keys:
        if k in opts:
            layer[k] = opts[k]
    if comment:
        layer["comment"] = comment
    return layer


# --- Part 1: the cast -------------------------------------------------------------------------------------------------------------

seal_cast = [{"id": "tex", "op": "texture", "texture": "seal", "channel": "rgba"}] + write_on("w", "tex", 0.0, 0.62)
effect("eldritch_blast_cast", 0.6,
       "Eldritch blast, part 1 of 3: the cast, on the point 'palm_r' (the game binds the caster's right palm). Spawned as the cast "
       "clip starts. An infernal seal writes itself in the air in front of the caster, where the bolt will leave, while void-purple motes are pulled into the palm and slick tendrils of energy flow from the palm into the seal; then at 0.37 s (cue "
       "'launch', the cast clip's release marker, when the game fires eldritch_blast_bolt) the seal flares and the palm bursts "
       "magenta. Written by make_eldritch_blast.py.",
       [
           {"id": "light", "type": "light", "role": "light", "follow": "palm_r", "life": 0.58, "color": "$primary", "range": 2.4,
            "attenuation": 1.4, "energy": {"curve": [[0, 0], [0.55, 1.1], [0.64, 2.8], [1, 0]]}, "flicker": 0.3, "flicker_rate": 20},
           {"id": "seal", "type": "sprite", "role": "core", "billboard": False, "plane": "xy", "position": MUZZLE, "life": 0.56,
            "comment": "The seal floating upright in front of the caster, where the bolt will leave (like the shield's ward): it writes "
                       "itself through the windup, then flares as the bolt bursts through it, swells and fades.",
            "size": {"curve": [[0, 0.42], [0.6, 0.5], [0.7, 0.62], [1, 0.72]], "ease": "out"},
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
           tendril("feed_a", "palm_r", MUZZLE, 0.22, 31, start=0.06, life=0.33, opacity={"curve": [[0, 0], [0.25, 1], [0.85, 1], [1, 0]]},
                   flow=-3.5, amp=0.3, thick=(0.05, 0.12), emission=2.6,
                   comment="Slick tendrils of energy flowing from the palm into the seal through the windup."),
           tendril("feed_b", "palm_r", MUZZLE, 0.18, 32, start=0.12, life=0.27, opacity={"curve": [[0, 0], [0.3, 1], [0.85, 1], [1, 0]]},
                   flow=-4.2, amp=0.34, thick=(0.04, 0.1), emission=2.4),
           {"id": "crackle", "type": "burst", "role": "sparks", "follow": "palm_r", "start": 0.12, "life": 0.25, "rate": 40, "seed": 11,
            "comment": "Tiny arcs snapping off the palm as the charge builds.", "emit_shape": "sphere", "emit_size": [0.05, 0, 0],
            "radial": 1, "speed": [2.5, 4.5], "drag": 8, "lifetime": [0.05, 0.09], "size": [0.008, 0.016], "stretch": 0.05,
            "shape": "spark", "color": [[0, "$core"], [1, "$accent"]], "emission": 4},
           {"id": "flare", "type": "sprite", "role": "flash", "position": MUZZLE, "start": RELEASE, "life": 0.15,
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
       "there). An elongated teardrop of void energy (its head round and hot, tapering back along the flight), a purple trail, and slick, viscous lightning snaking round the trail. "
       "Written by make_eldritch_blast.py.",
       [
           {"id": "light", "type": "light", "role": "light", "follow": "head", "color": "$primary", "range": 2.0, "attenuation": 1.5,
            "energy": 0.9, "flicker": 0.35, "flicker_rate": 22},
           {"id": "trail", "type": "beam", "role": "trail", "from": "tail_far", "to": "head", "width": 0.3, "segments": 4,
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
           tendril("arc_a", "tail_far", "head", 0.5, 1, amp=0.36, thick=(0.025, 0.07), flow=-3.0, writhe=1.2, emission=1.9,
                   comment="Slick, viscous lightning: smooth filaments snaking round the wake, swelling and thinning as they flow back."),
           tendril("arc_b", "tail_far", "head", 0.42, 2, amp=0.38, thick=(0.02, 0.06), flow=-3.8, writhe=1.6, emission=1.7),
           tendril("arc_c", "tail_far", "tail", 0.32, 3, amp=0.34, thick=(0.02, 0.05), flow=-4.5, writhe=2.0, emission=1.6),
           dict({"id": "halo", "type": "sprite", "role": "glow", "follow": "head", "material": {"nodes": [
               {"id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 0.4}], "color": "$primary", "alpha": "g",
               "emission": 1.3}}, size=0.5),
           {"id": "drop", "type": "beam", "role": "core", "from": "tail", "to": "head", "width": 0.3, "segments": 1,
            "comment": "The bolt itself: an elongated teardrop along the flight, a round hot head tapering back to a point.",
            "material": {"nodes": [
                {"id": "above", "op": "math", "fn": "subtract", "a": "uv.y", "b": 0.5},
                {"id": "below", "op": "math", "fn": "subtract", "a": 0.5, "b": "uv.y"},
                {"id": "half", "op": "math", "fn": "max", "a": "above", "b": "below"},
                {"id": "off", "op": "math", "fn": "multiply", "a": "half", "b": 2},
                {"id": "taper", "op": "remap", "in": "uv.x", "from": [0, 0.78], "to": [0, 1], "power": 0.55},
                {"id": "cap", "op": "remap", "in": "uv.x", "from": [1, 0.78], "to": [0, 1], "power": 0.4},
                {"id": "profile", "op": "math", "fn": "min", "a": "taper", "b": "cap"},
                {"id": "inside", "op": "math", "fn": "subtract", "a": "profile", "b": "off"},
                {"id": "body", "op": "remap", "in": "inside", "from": [0, 0.3], "to": [0, 1], "power": 0.8},
                {"id": "swirl", "op": "noise", "scale": [6, 2], "speed": [-9, 0], "octaves": 2, "seed": 8},
                {"id": "grain", "op": "remap", "in": "swirl", "from": [0, 1], "to": [0.7, 1]},
                {"id": "a", "op": "math", "fn": "multiply", "a": "body", "b": "grain"},
                {"id": "ramp", "op": "gradient_map", "in": "inside",
                 "gradient": [[0, "$secondary"], [0.25, "$primary"], [0.5, "$accent"], [0.85, "$core"]]},
            ], "color": "ramp", "alpha": "a", "emission": 5.5}},
           {"id": "nose", "type": "sprite", "role": "core", "follow": "head", "size": 0.16, "comment": "A hot point at its head.",
            "material": {"nodes": [{"id": "g", "op": "shape", "shape": "glow", "radius": 1, "thickness": 1.4}],
                         "color": "$core", "alpha": "g", "emission": 4.5}},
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

def growing_rune_ring(id_, life, size_from, size_to, ring=0.8, band=0.16, glyph_aspect=1024 / STRIP_GLYPHS / 64, keys=40,
                      grow=0.3, delay=0.18, done=0.72, linger=0.16, hot=2.5):
    """A ring of runes that grows from size_from to size_to (the sprite's width, metres) over the first grow of its life, then
    holds, while runes are typed round it, typewriter fashion, from the first moment. The runes keep their size in the world (the
    band is band metres tall), so the count round the ring follows its circumference. It starts empty; after delay (a part of the life)
    runes are stamped in one at a time round the ring, never ahead of the open space, at whatever pace finishes the ring at
    done. Each snaps on white-hot and cools over the next hot runes. When the inscription completes, every rune flares to a
    white glow at once and lingers for linger before the ring fades. A rune is told apart by its strip repeat
    (floor of its strip u, through posterize) and its place in the strip (the texture's blue channel). Curves are sampled at
    keys points so the size, the band and the counts stay exactly in step."""
    def size(t):
        g = min(t / grow, 1.0)
        return size_from + (size_to - size_from) * (1 - (1 - g) ** 2)
    ts = [i / keys for i in range(keys + 1)]
    size_curve = {"curve": [[t, round(size(t), 4)] for t in ts]}
    radius = lambda t: size(t) / 2 * ring
    per_strip = {"curve": [[t, round(2 * math.pi * radius(t) / (band * glyph_aspect) / STRIP_GLYPHS, 4)] for t in ts]}
    across = {"curve": [[t, round(size(t) / 2 / band, 4)] for t in ts]}   # band heights per unit of polar radius
    ring_width = {"curve": [[t, round(band * 0.9 / (size(t) / 2), 4)] for t in ts]}
    count = lambda t: 2 * math.pi * radius(max(t, 0.0)) / (band * glyph_aspect)
    typed = lambda t: min(count(t), max(0.0, t - delay) / (done - delay) * (count(1.0) + 0.6))
    typed_curve = {"curve": [[t, round(typed(t), 3)] for t in ts]}
    return {"id": id_, "type": "sprite", "role": "core", "life": life, "size": size_curve,
            "comment": "The shock ring, written in runes: from the start, runes are typed round it one at a time, each stamped white-hot.",
            "rotation": {"curve": [[0, [0, 0, 0]], [1, [0, 0, -25]]]},
            "opacity": {"curve": [[0, 1], [min(done + linger, 0.97), 1], [1, 0]]},
            "material": {"nodes": [
                {"id": "pol", "op": "polar"},
                {"id": "ru", "op": "math", "fn": "multiply", "a": "pol.x", "b": per_strip},
                {"id": "off", "op": "math", "fn": "subtract", "a": "pol.y", "b": ring},
                {"id": "offk", "op": "math", "fn": "multiply", "a": "off", "b": across},
                {"id": "rv", "op": "math", "fn": "subtract", "a": 0.5, "b": "offk"},
                {"id": "ruv", "op": "combine", "x": "ru", "y": "rv"},
                {"id": "tex", "op": "texture", "uv": "ruv", "texture": "strip", "channel": "rgba"},
                {"id": "inband", "op": "mask", "uv": "ruv", "axis": "v", "start": 0, "end": 1, "feather_start": 0.02, "feather_end": 0.02},
                {"id": "seam", "op": "mask", "uv": "pol", "axis": "u", "start": 0, "end": 1, "feather_start": 0.02, "feather_end": 0.08},
                # which rune this is round the ring, and whether the typing has reached it yet
                {"id": "ru3", "op": "math", "fn": "multiply", "a": "ru", "b": 1 / 3},
                {"id": "rep", "op": "posterize", "in": "ru3", "steps": 3},
                {"id": "repk", "op": "math", "fn": "multiply", "a": "rep", "b": 2 * STRIP_GLYPHS},
                {"id": "place", "op": "remap", "in": "tex.b", "from": [0, 1], "to": [-0.5, STRIP_GLYPHS - 0.5]},
                {"id": "k", "op": "math", "fn": "add", "a": "repk", "b": "place"},
                {"id": "ahead", "op": "math", "fn": "subtract", "a": typed_curve, "b": "k"},
                {"id": "appear", "op": "remap", "in": "ahead", "from": [0.5, 0.7], "to": [0, 1]},
                {"id": "fresh", "op": "remap", "in": "ahead", "from": [0.7, 0.7 + hot], "to": [1, 0], "power": 1.5},
                {"id": "rails", "op": "remap", "in": "tex.b", "from": [0.0, 0.012], "to": [1, 0]},
                {"id": "shown", "op": "math", "fn": "max", "a": "appear", "b": "rails"},
                {"id": "ink_all", "op": "math", "fn": "multiply", "a": "tex.r", "b": "inband"},
                {"id": "ink0", "op": "math", "fn": "multiply", "a": "ink_all", "b": "shown"},
                {"id": "ink", "op": "math", "fn": "multiply", "a": "ink0", "b": "seam"},
                {"id": "glow", "op": "shape", "shape": "ring", "radius": ring, "thickness": ring_width, "softness": 0.08},
                {"id": "halo", "op": "math", "fn": "multiply", "a": "glow", "b": 0.18},
                {"id": "body", "op": "math", "fn": "max", "a": "ink", "b": "halo"},
                {"id": "ramp", "op": "gradient_map", "in": "body", "gradient": [[0, "$secondary"], [0.35, "$primary"], [1, "$accent"]]},
                # a rune just stamped is white-hot, cooling to purple over the next few
                # and when the inscription completes, every rune flares white at once and holds it
                {"id": "hot_now", "op": "math", "fn": "max", "a": "fresh",
                 "b": {"curve": [[0, 0], [done, 0], [done + 0.015, 1], [1, 1]]}},
                {"id": "stamp", "op": "math", "fn": "multiply", "a": "hot_now", "b": "ink"},
                {"id": "lit", "op": "mix", "a": "ramp", "b": "$core", "t": "stamp"},
            ], "color": "lit", "alpha": "body",
            "emission": {"curve": [[0, 4.0], [done, 4.0], [done + 0.015, 7.5], [min(done + linger, 0.97), 6.0], [1, 3.0]]}}}


# --- Part 3: the impact -------------------------------------------------------------------------------------------------------------

arc_ends = [[0.7, 0.35, 0.2], [-0.6, 0.5, -0.3], [0.2, -0.4, 0.65], [-0.3, -0.2, -0.75], [0.1, 0.8, 0.1]]
effect("eldritch_blast_hit", 1.5,
       "Eldritch blast, part 3 of 3: the impact, at the effect's origin (spawn it where the bolt ended). A magenta flare and a "
       "shock ring that, once open, has runes typed into it one at a time, the infernal seal burning out where it struck, shards flung out, viscous tendrils lashing out for a moment and a wisp "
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
           growing_rune_ring("ring", 1.45, 0.5, 1.9),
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
           {"id": "shards", "type": "burst", "role": "sparks", "count": 60, "seed": 3, "comment": "Shards flung out.",
            "emit_shape": "sphere", "emit_size": [0.05, 0, 0], "radial": 1, "speed": [3.0, 8.0], "drag": 4.5, "gravity": -3,
            "lifetime": [0.3, 0.6], "size": [0.022, 0.05], "stretch": 0.05, "shape": "spark",
            "color": [[0, "$core"], [0.4, "$accent"], [1, "$secondary"]], "emission": 3.5},
           {"id": "embers", "type": "burst", "role": "sparks", "start": 0.03, "count": 56, "seed": 12,
            "comment": "Embers that drift up and flicker out after the burst.", "emit_shape": "sphere", "emit_size": [0.25, 0, 0],
            "radial": 1, "speed": [0.8, 2.4], "drag": 2.5, "gravity": 0.7, "lifetime": [0.6, 1.1], "size": [0.035, 0.065],
            "flicker": 0.6, "shape": "dot", "alpha_over_life": [[0, 0], [0.1, 1], [0.7, 0.8], [1, 0]],
            "color": [[0, "$accent"], [1, "$primary"]], "emission": 3.2},
           {"id": "smoke", "type": "burst", "role": "smoke", "start": 0.04, "count": 7, "seed": 5, "comment": "Void smoke curling up.",
            "emit_shape": "sphere", "emit_size": [0.12, 0, 0], "radial": 1, "speed": [0.3, 0.7], "drag": 2, "gravity": 0.6,
            "lifetime": [0.45, 0.65], "size": [0.18, 0.32], "size_over_life": [[0, 0.6], [1, 1.3]],
            "alpha_over_life": [[0, 0], [0.2, 0.8], [1, 0]], "shape": "smoke", "blend": "mix",
            "color": [[0, "$secondary"], [1, "$dark"]], "emission": 0.6},
       ] + [tendril("lash_%d" % i, [0, 0, 0], end, 0.2, 20 + i, life=0.3, amp=0.3, thick=(0.04, 0.1), flow=-5.0, writhe=1.5,
                    grow={"curve": [[0, 0], [0.35, 1.1], [1, 1.1]], "ease": "out"},
                    opacity={"curve": [[0, 1], [0.55, 1], [1, 0]]}, comment="Viscous tendrils lashing out." if i == 0 else None)
            for i, end in enumerate(arc_ends)],
       preview={"extent": 1.4, "ground": -1.2, "center": [0, 0, 0]},
       assets={"seal": "../textures/runes/seal_infernal.png", "strip": "../textures/runes/strip_infernal.png"})
