# Written by Claude (claude-opus-5-5), 2026-12-01. History: docs/vfx/CHANGELOG.md.
# Writes the effects for the base abilities every pawn has (dash, parry, guard, the heavy attack's telegraph) and the guard's rune
# texture:  python make_ability_fx.py
# They're for a pawn with no rig or animation: everything sits at the pawn's feet and works from its front (-z), no sockets.
# The ability timings below are read from the abilities' definitions; change them here when those change.
import json, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
TICK = 1.0 / 60.0
DASH_SECONDS = 18 * TICK          # DashDefinition defaults: speed_up_ticks 6 + slow_down_ticks 12
PARRY_SECONDS = 21 * TICK         # ParryDefinition: the parry window (a 4-tick perfect parry opens it)
# Each heavy attack's telegraph, from its definition (assets/scripts/resources/abilities/): windup_ticks, attack_range, sweep_degrees.
TELEGRAPHS = {
    "ability_heavy_attack_telegraph": {"windup_ticks": 22, "reach": 2.7, "arc": 160.0, "impact": False, "from": "heavy_attack.tres"},
    "ability_heavy_smash_telegraph": {"windup_ticks": 20, "reach": 3.0, "arc": 34.0, "impact": True, "from": "heavy_smash.tres (an overhead smash: no sweep, so a lane with an impact circle at its end)"},
}

subprocess.run([sys.executable, os.path.join(ROOT, "tools", "vfx", "make_runes.py"), "seal",
                os.path.join(ROOT, "assets", "vfx", "textures", "runes", "seal_guard.png"),
                "--style", "carved", "--size", "512", "--points", "6", "--glyphs", "18", "--ticks", "36", "--line", "2", "--seed", "31"],
               check=True)


# A tiling texture of horizontal wind streaks for the dash's sheath (256x128, white on black).
from PIL import Image, ImageDraw
import random as _random
_rng = _random.Random(7)
_wind = Image.new("L", (1024, 512))
_draw = ImageDraw.Draw(_wind)
for _ in range(70):
    y = _rng.uniform(0, 512)
    x = _rng.uniform(0, 1024)
    length = _rng.uniform(150, 600)
    width = _rng.uniform(3, 10)
    level = _rng.randint(120, 255)
    for dx in (-1024, 0, 1024):  # drawn three times across, so it tiles left to right
        _draw.line([(x + dx, y), (x + dx + length, y)], fill=level, width=round(width))
_wind = _wind.resize((256, 128), Image.Resampling.LANCZOS)
_wind.save(os.path.join(ROOT, "assets", "vfx", "textures", "wind_streaks.png"))


def write(name, fx):
    out = os.path.join(HERE, name + ".vfx.json")
    json.dump(fx, open(out, "w", encoding="utf-8"), indent=1)
    print("wrote", out)


def effect(name, duration, comment, palette, layers, **extra):
    fx = {"format": "maneki-vfx/0", "name": name, "space": "3d", "duration": duration, "comment": comment,
          "palette": palette, "glow": {"intensity": 0.9, "bloom": 0.03, "threshold": 1.0}}
    fx.update(extra)
    fx["layers"] = layers
    return fx


WIND = {"core": "#ffffff", "primary": "#c8f0ff", "secondary": "#5aa8e0", "accent": "#ffffff", "dark": "#0a1a2a"}
STEEL = {"core": "#ffffff", "primary": "#b8d8ff", "secondary": "#4870c8", "accent": "#ffe6a0", "dark": "#08122a"}
WARN = {"core": "#fff4e0", "primary": "#ff8a3c", "secondary": "#c8281e", "accent": "#ffd060", "dark": "#2a0806"}


# --- Dash: speed streaks pouring off behind the pawn, a kick ring and dust where it pushed off -----------------------------------
dash_life = DASH_SECONDS + 0.2
write("ability_dash", effect(
    "ability_dash", dash_life,
    "The dash: spawned on the pawn as it starts (it follows the pawn). Speed streaks pour off behind it (+z, the pawn's back) for "
    "the dash's %.2f s, a ring kicks out at its feet and dust lifts where it pushed off. No points, no cues." % DASH_SECONDS,
    WIND, [
        {"id": "streaks", "type": "burst", "role": "core", "start": 0.0, "rate": 420, "life": DASH_SECONDS,
         "position": [0, 0.95, 0.15], "emit_shape": "box", "emit_size": [0.7, 1.6, 0.25], "direction": [0, 0, 1], "spread": 0.03,
         "speed": [8, 13], "lifetime": [0.12, 0.24], "shape": "spark", "stretch": 0.09, "size": [0.018, 0.032],
         "alpha_over_life": [[0, 0], [0.1, 1], [1, 0]], "emission": 4, "color": [[0, "$core"], [0.5, "$primary"], [1, "$secondary"]],
         "seed": 3},
        {"id": "sheath", "type": "sprite", "role": "glow", "billboard": False, "plane": "xy", "rotation": [0, 90, 0], "position": [0, 0.95, 0.75], "life": DASH_SECONDS + 0.08,
         "comment": "A soft rush of wind streaming off the pawn's back, seen from the side.",
         "size": {"curve": [[0, 0.6], [0.3, 1.8], [1, 2.2]], "ease": "out"}, "opacity": {"curve": [[0, 0], [0.15, 0.55], [1, 0]]},
         "material": {"nodes": [{"id": "uvs", "op": "uv_transform", "scale": [1, 2.2]},
                                {"id": "streak", "op": "scroll", "uv": "uvs", "texture": "wind", "speed": [3.0, 0], "scale": [1, 1]},
                                {"id": "band", "op": "mask", "axis": "v", "start": 0.3, "end": 0.7, "feather_start": 0.18, "feather_end": 0.18},
                                {"id": "fade", "op": "mask", "axis": "u", "start": 0.0, "end": 1.0, "feather_start": 0.1, "feather_end": 0.6},
                                {"id": "a", "op": "math", "fn": "multiply", "a": "streak", "b": "band"},
                                {"id": "alpha", "op": "math", "fn": "multiply", "a": "a", "b": "fade"},
                                {"id": "ramp", "op": "gradient_map", "in": "alpha", "gradient": [[0, "$secondary"], [1, "$core"]]}],
                      "color": "ramp", "alpha": "alpha", "emission": 2.0}},
        {"id": "kick", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.04, 0], "life": 0.28,
         "size": {"curve": [[0, 0.5], [1, 1.9]], "ease": "out"}, "opacity": {"curve": [[0, 0.9], [1, 0]]},
         "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "radius": 0.85, "thickness": 0.08, "softness": 0.08},
                                {"id": "ramp", "op": "gradient_map", "in": "r", "gradient": [[0, "$secondary"], [1, "$core"]]}],
                      "color": "ramp", "alpha": "r", "emission": 2.0}},
        {"id": "dust", "type": "burst", "role": "ambient", "start": 0.0, "count": 14, "position": [0, 0.05, 0.15],
         "emit_shape": "sphere", "emit_size": [0.25, 0, 0], "direction": [0, 0.35, 1], "spread": 0.5, "speed": [0.8, 2.2],
         "drag": 3.0, "lifetime": [0.3, 0.55], "shape": "smoke", "size": [0.12, 0.26], "size_over_life": [[0, 0.5], [1, 1.4]],
         "alpha_over_life": [[0, 0], [0.2, 0.45], [1, 0]], "blend": "mix", "emission": 1, "color": [[0, "#c9c2b6"], [1, "#8a847a"]],
         "seed": 5},
    ],
    assets={"wind": "../textures/wind_streaks.png"},
    preview={"extent": 1.6, "ground": 0, "center": [0, 0.8, 0.4]}))


# --- Parry: a crisp flash ring and a glint in front, over the parry window --------------------------------------------------------
write("ability_parry", effect(
    "ability_parry", 0.42,
    "The parry: spawned on the pawn as it presses parry (it follows the pawn). A bright ring snaps out in front of its chest and a "
    "glint flares, over the first moments of the %.2f s parry window (the perfect parry is its first 4 ticks), so a well-timed "
    "press reads. The guard (ability_guard) plays with it while the button is held. No points, no cues." % PARRY_SECONDS,
    STEEL, [
        {"id": "ring", "type": "sprite", "role": "core", "billboard": False, "plane": "xy", "position": [0, 1.05, -0.6], "life": 0.3,
         "size": {"curve": [[0, 0.5], [1, 1.5]], "ease": "out"}, "opacity": {"curve": [[0, 1], [0.5, 0.7], [1, 0]]},
         "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "radius": 0.8, "thickness": 0.05, "softness": 0.04},
                                {"id": "ramp", "op": "gradient_map", "in": "r", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$core"]]}],
                      "color": "ramp", "alpha": "r", "emission": {"curve": [[0, 4.0], [1, 1.5]]}}},
        {"id": "glint", "type": "sprite", "role": "glow", "position": [0.12, 1.2, -0.62], "life": 0.22,
         "size": {"curve": [[0, 0.2], [0.25, 0.75], [1, 0.1]], "ease": "out"}, "opacity": {"curve": [[0, 1], [1, 0]]},
         "material": {"nodes": [{"id": "s", "op": "shape", "shape": "star", "points": 4, "radius": 1.0, "thickness": 0.05, "softness": 0.05},
                                {"id": "g", "op": "shape", "shape": "glow", "radius": 0.35, "thickness": 0.6},
                                {"id": "b", "op": "math", "fn": "max", "a": "s", "b": "g"},
                                {"id": "ramp", "op": "gradient_map", "in": "b", "gradient": [[0, "$primary"], [1, "$core"]]}],
                      "color": "ramp", "alpha": "b", "emission": 4.0}},
        {"id": "sparks", "type": "burst", "role": "core", "start": 0.0, "count": 12, "position": [0, 1.05, -0.62],
         "emit_shape": "point", "direction": [0, 0, -1], "spread": 0.9, "speed": [2.5, 4.5], "drag": 4.0, "lifetime": [0.15, 0.3],
         "shape": "spark", "stretch": 0.04, "size": [0.01, 0.02], "alpha_over_life": [[0, 1], [1, 0]], "emission": 4,
         "color": [[0, "$core"], [1, "$accent"]], "seed": 11},
    ],
    preview={"extent": 1.4, "ground": 0, "center": [0, 1.0, -0.3]}))


# --- Guard: a barrier of runes standing in front, written in as it rises, held while the button is ------------------------------
GUARD_IN, GUARD_LOOP = 0.14, 0.5
guard_life = GUARD_IN + GUARD_LOOP + 0.18
A, B = GUARD_IN / guard_life, (GUARD_IN + GUARD_LOOP) / guard_life
def hold(v0, v1, v2):
    return {"curve": [[0, v0], [A, v1], [B, v1], [1, v2]]}
write("ability_guard", effect(
    "ability_guard", guard_life,
    "The guard: held by the game while the pawn guards (it follows the pawn). A disc of runes stands in front of its chest, written "
    "in during the %.2f s intro, glowing while held (a chant sweeps round it), and breaking outward on release()." % GUARD_IN,
    STEEL, [
        {"id": "barrier", "type": "sprite", "role": "core", "billboard": False, "plane": "xy", "position": [0, 1.0, -0.55], "size": 1.25,
         "scale": {"curve": [[0, 0.7], [A, 1.0], [B, 1.0], [1, 1.25]], "ease": "out"}, "opacity": hold(1, 1, 0),
         "material": {"nodes": [
             {"id": "tex", "op": "texture", "texture": "seal", "channel": "rgba"},
             {"id": "ahead", "op": "math", "fn": "subtract", "a": {"curve": [[0, 0], [A * 0.95, 1.04], [1, 1.04]]}, "b": "tex.g"},
             {"id": "reveal", "op": "remap", "in": "ahead", "from": [0, 0.04], "to": [0, 1]},
             {"id": "ink", "op": "math", "fn": "multiply", "a": "tex.r", "b": "reveal"},
             {"id": "pol", "op": "polar"},
             {"id": "chant", "op": "scroll", "uv": "pol", "texture": "sweep", "speed": [0.9, 0], "scale": [2, 1]},
             {"id": "gain", "op": "remap", "in": "chant", "from": [0, 1], "to": [0.7, 1.5]},
             {"id": "lit", "op": "math", "fn": "multiply", "a": "ink", "b": "gain"},
             {"id": "fill", "op": "shape", "shape": "glow", "radius": 0.9, "thickness": 0.9},
             {"id": "fill_dim", "op": "math", "fn": "multiply", "a": "fill", "b": 0.12},
             {"id": "all", "op": "math", "fn": "add", "a": "lit", "b": "fill_dim"},
             {"id": "rune_where", "op": "remap", "in": "tex.b", "from": [0.0, 0.004], "to": [0, 1]},
             {"id": "base", "op": "gradient_map", "in": "all", "gradient": [[0, "$secondary"], [0.6, "$primary"], [1, "$core"]]},
             {"id": "tint", "op": "mix", "a": "base", "b": "$accent", "t": "rune_where"}],
             "color": "tint", "alpha": "all", "emission": {"curve": [[0, 2.6], [B, 2.0], [1, 3.5]]}}},
        {"id": "base_ring", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.03, 0], "size": 1.3,
         "opacity": hold(0, 0.55, 0),
         "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "radius": 0.8, "thickness": 0.03, "softness": 0.04},
                                {"id": "ramp", "op": "gradient_map", "in": "r", "gradient": [[0, "$secondary"], [1, "$primary"]]}],
                      "color": "ramp", "alpha": "r", "emission": 1.5}},
        {"id": "shards", "type": "burst", "role": "core", "start": GUARD_IN + GUARD_LOOP, "count": 16, "position": [0, 1.0, -0.55],
         "emit_shape": "ring", "emit_size": [0.5, 0, 0], "direction": [0, 0, -1], "spread": 0.7, "speed": [1.5, 3.0], "drag": 3.0,
         "lifetime": [0.15, 0.25], "shape": "diamond", "size": [0.02, 0.04], "alpha_over_life": [[0, 1], [1, 0]], "emission": 3,
         "color": [[0, "$core"], [1, "$primary"]], "seed": 13},
    ],
    sustain={"start": GUARD_IN, "end": GUARD_IN + GUARD_LOOP},
    assets={"seal": "../textures/runes/seal_guard.png", "sweep": "../textures/runes/chant_sweep.png"},
    preview={"extent": 1.3, "ground": 0, "center": [0, 0.95, -0.3], "loops": 2}))


# --- Heavy attack telegraphs: a shape on the ground in front, filling outward over the windup, flashing as the hit lands ------------
FRONT = 0.25   # the polar angle (0..1 round) that points to the pawn's front, -z, on an xz sprite (checked in the preview)
def telegraph(name, windup_ticks, reach, arc, impact, source):
    windup = windup_ticks * TICK
    life = windup + 0.3
    hit = windup / life
    half = arc / 360.0 / 2.0
    nodes = [
        {"id": "pol", "op": "polar"},
        {"id": "arc", "op": "mask", "uv": "pol", "axis": "u", "start": FRONT - half, "end": FRONT + half, "feather_start": 0.006, "feather_end": 0.006},
        {"id": "reach", "op": "mask", "uv": "pol", "axis": "v", "start": 0.06, "end": 1.0, "feather_start": 0.02, "feather_end": 0.01},
        {"id": "zone", "op": "math", "fn": "multiply", "a": "arc", "b": "reach"},
        # the fill climbs outward from the pawn to the edge of the reach as the windup runs
        {"id": "behind", "op": "math", "fn": "subtract", "a": {"curve": [[0, 0.08], [hit, 1.02], [1, 1.02]], "ease": "in"}, "b": "pol.y"},
        {"id": "filled", "op": "remap", "in": "behind", "from": [0.0, 0.03], "to": [0, 1]},
        {"id": "edge_near", "op": "remap", "in": "behind", "from": [0.0, 0.06], "to": [1, 0]},
        {"id": "edge", "op": "math", "fn": "multiply", "a": "filled", "b": "edge_near"},
        {"id": "fill_dim", "op": "math", "fn": "multiply", "a": "filled", "b": 0.3},
        {"id": "body", "op": "math", "fn": "max", "a": "fill_dim", "b": "edge"},
        {"id": "rim", "op": "shape", "shape": "ring", "radius": 0.985, "thickness": 0.02, "softness": 0.01},
        {"id": "rim_dim", "op": "math", "fn": "multiply", "a": "rim", "b": 0.6},
        {"id": "ghost", "op": "math", "fn": "multiply", "a": "zone", "b": 0.08},
        {"id": "inside", "op": "math", "fn": "max", "a": "body", "b": "rim_dim"},
        {"id": "lit", "op": "math", "fn": "multiply", "a": "inside", "b": "zone"},
        {"id": "shape", "op": "math", "fn": "max", "a": "lit", "b": "ghost"},
        {"id": "ramp", "op": "gradient_map", "in": "shape", "gradient": [[0, "$dark"], [0.3, "$secondary"], [0.8, "$primary"], [1, "$core"]]}]
    layers = [
        {"id": "zone", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.03, 0], "size": reach * 2,
         "comment": "Where the hit will land, filling outward as the windup runs.",
         "opacity": {"curve": [[0, 0], [0.05, 1], [hit, 1], [1, 0]]},
         "material": {"nodes": nodes, "color": "ramp", "alpha": "shape",
                      "emission": {"curve": [[0, 1.6], [hit * 0.98, 2.2], [hit, 5.0], [1, 1.0]]}}},
        {"id": "strike", "type": "burst", "role": "core", "start": windup, "count": 18, "position": [0, 0.08, -reach * 0.6],
         "emit_shape": "box", "emit_size": [max(0.4, reach * 0.9 * (arc / 160.0)), 0, reach * 0.3], "direction": [0, 1, 0], "spread": 0.4,
         "speed": [1.0, 2.5], "gravity": 4.0, "lifetime": [0.2, 0.35], "shape": "spark", "stretch": 0.03, "size": [0.015, 0.03],
         "alpha_over_life": [[0, 1], [1, 0]], "emission": 3, "color": [[0, "$core"], [1, "$primary"]], "seed": 17},
    ]
    if impact:
        layers.append({"id": "target", "type": "sprite", "role": "ground", "billboard": False, "plane": "xz", "position": [0, 0.035, -reach * 0.82],
                       "size": {"curve": [[0, 1.3], [hit, 0.9], [1, 1.6]], "ease": "in"}, "comment": "Where the smash comes down.",
                       "opacity": {"curve": [[0, 0], [0.08, 0.9], [hit, 1], [1, 0]]},
                       "material": {"nodes": [{"id": "r", "op": "shape", "shape": "ring", "radius": 0.8, "thickness": 0.06, "softness": 0.04},
                                              {"id": "x", "op": "shape", "shape": "star", "points": 4, "radius": 0.5, "thickness": 0.06, "softness": 0.03},
                                              {"id": "m", "op": "math", "fn": "max", "a": "r", "b": "x"},
                                              {"id": "ramp", "op": "gradient_map", "in": "m", "gradient": [[0, "$secondary"], [1, "$primary"]]}],
                                    "color": "ramp", "alpha": "m", "emission": {"curve": [[0, 1.5], [hit * 0.98, 2.5], [hit, 5.0], [1, 1.0]]}}})
    write(name, effect(
        name, life,
        "A heavy attack's telegraph (%s): spawned at the pawn as the attack starts and left on the ground facing where it faced (it "
        "doesn't follow). A %d-degree shape in front (-z), %.1f m deep, fills outward from the pawn over the %.2f s windup, so "
        "whoever stands in it sees how long they have; it flashes as the hit lands, then fades. Cue: hit (at %.2f s). No points."
        % (source, arc, reach, windup, windup),
        WARN, layers, events=[{"type": "cue", "at": windup, "name": "hit"}],
        preview={"extent": reach * 1.05, "ground": 0, "center": [0, 0.3, -reach * 0.45]}))
for telegraph_name, t in TELEGRAPHS.items():
    telegraph(telegraph_name, t["windup_ticks"], t["reach"], t["arc"], t["impact"], t["from"])


# --- The base cue set: which ability or cue tag plays which effect (VfxManager loads it by default) -----------------------------
# Ability name -> cues, each (effect, held, follows the pawn, socket). Ability names are the ability nodes' names (AbilityManager.tscn
# and the sample ability sets). The parry plays two: its flash, and the guard held for as long as its run lasts. Effects are paths
# under assets/vfx/; a bare name is one of this folder's.
CUES = {
    "Dash": [("ability_dash", False, True, "")],
    "Parry": [("ability_parry", False, True, ""), ("ability_guard", True, True, "")],
    "HeavyAttack": [("ability_heavy_attack_telegraph", False, False, "")],
    "HeavySmash": [("ability_heavy_smash_telegraph", False, False, "")],
}
# Cue tag (GameplayCues.fired: an ability's start_cue, a clip marker's cue, a status effect's) -> cues, as above. The bolt (the ranged
# attack) casts the magic missile from the right palm; the eldritch blast (the primary ranged attack) its infernal seal. Their
# darts, bolts and impacts are the projectiles' own scenes (assets/vfx/courier/, assets/vfx/eldritch/).
TAG_CUES = {
    "cue.ability.bolt.cast": [("courier/courier_missile_cast", False, False, "palm_r")],
    # follows the caster: its seal floats at the muzzle in her facing frame, so it moves and turns with her
    "cue.ability.eldritch_blast.cast": [("eldritch/eldritch_blast_cast", False, True, "palm_r")],
}
subs, seen, n = [], set(), 0



NL = chr(10)


def refs_for(cues):
    global n
    refs = []
    for effect_name, held, follows, socket in cues:
        sub_id = "cue_%s" % effect_name.split("/")[-1]
        if sub_id not in seen:
            seen.add(sub_id)
            n += 1
            path = effect_name if "/" in effect_name else "abilities/" + effect_name
            lines = ['[sub_resource type="Resource" id="%s"]' % sub_id, 'script = ExtResource("2_cue")',
                     'effect = "res://assets/vfx/%s.vfx.json"' % path]
            if socket:
                lines.append('socket = &"%s"' % socket)
            lines += ['budget = &"combat"', "held = %s" % str(held).lower(), "follows_source = %s" % str(follows).lower()]
            subs.append(NL.join(lines) + NL)
        refs.append('SubResource("%s")' % sub_id)
    return refs[0] if len(refs) == 1 else "[%s]" % ", ".join(refs)


entries = ['&"%s": %s' % (name, refs_for(cues)) for name, cues in CUES.items()]
tag_entries = ['&"%s": %s' % (tag, refs_for(cues)) for tag, cues in TAG_CUES.items()]
head = ['[gd_resource type="Resource" script_class="VfxCueSet" load_steps=%d format=3]' % (n + 3), "",
        '[ext_resource type="Script" path="res://assets/scripts/vfx/VfxCueSet.gd" id="1_set"]',
        '[ext_resource type="Script" path="res://assets/scripts/vfx/VfxCueDefinition.gd" id="2_cue"]', "", ""]
tail = ["", "[resource]", 'script = ExtResource("1_set")', "cues = {", ("," + NL).join(entries), "}",
        "tags = {", ("," + NL).join(tag_entries), "}", ""]
tres = NL.join(head) + NL.join(subs) + NL.join(tail)
open(os.path.join(HERE, "base_ability_cues.tres"), "w", encoding="utf-8").write(tres)
print("wrote base_ability_cues.tres")
