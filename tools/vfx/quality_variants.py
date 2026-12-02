# Written by Claude (claude-opus-5-5), 2026-12-02. History: tools/vfx/CHANGELOG.md.
# Writes variants of effect files with the planned quality dials applied (docs/vfx/VFX_QUALITY_PROPOSAL.md), so their GPU cost
# can be measured before the dials are built: measure.sh on the variants, against the originals.
#   python tools/vfx/quality_variants.py <out folder> <effects...>
# Each effect gets <name>__<variant>.vfx.json in the out folder. Asset paths are made absolute (res://), so the copies load
# from anywhere. Dials emulated:
#   density   bursts' count and rate scaled
#   lights    light layers dropped
#   roles     layers of the given roles dropped (only layers that state their role)
#   glow      glow layers' scale multiplied
#   noise     noise nodes' octaves capped
#   distort   distortion layers dropped
import copy, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))

VARIANTS = {
    "density35": {"density": 0.35},
    "nolights": {"lights": False},
    "noambientsmoke": {"roles": ["ambient", "smoke"]},
    "glow60": {"glow": 0.6},
    "noise1": {"noise": 1},
    "medium": {"density": 0.6, "lights": False, "roles": ["ambient", "smoke"], "glow": 0.8, "noise": 2, "distort": False},
    "low": {"density": 0.35, "lights": False, "roles": ["ambient", "smoke"], "glow": 0.6, "noise": 1, "distort": False},
}


def res_path(effect_path, rel):
    if rel.startswith("res://"):
        return rel
    full = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(effect_path)), rel))
    return "res://" + os.path.relpath(full, ROOT).replace(os.sep, "/")


def scaled(v, f):
    if isinstance(v, dict) and "curve" in v:
        out = copy.deepcopy(v)
        out["curve"] = [[k[0], scaled(k[1], f)] + k[2:] for k in v["curve"]]
        return out
    if isinstance(v, list):
        return [x * f for x in v]
    return v * f


def apply(fx, dials):
    layers = []
    for layer in fx["layers"]:
        kind, role = layer.get("type"), layer.get("role")
        if kind == "light" and dials.get("lights", True) is False:
            continue
        if kind == "distortion" and dials.get("distort", True) is False:
            continue
        if role in dials.get("roles", []):
            continue
        layer = copy.deepcopy(layer)
        if kind == "burst" and "density" in dials:
            if "count" in layer:
                layer["count"] = max(1, round(layer["count"] * dials["density"]))
            if layer.get("rate", 0):
                layer["rate"] = max(1.0, layer["rate"] * dials["density"])
        if role == "glow" and "glow" in dials:
            layer["scale"] = scaled(layer.get("scale", 1), dials["glow"])
        if "noise" in dials:
            for node in layer.get("material", {}).get("nodes", []) if isinstance(layer.get("material"), dict) else []:
                if node.get("op") == "noise":
                    node["octaves"] = min(int(node.get("octaves", 3)), dials["noise"])
        layers.append(layer)
    fx["layers"] = layers
    return fx


def main():
    out, effects = sys.argv[1], sys.argv[2:]
    os.makedirs(out, exist_ok=True)
    for path in effects:
        base = json.load(open(path, encoding="utf-8"))
        for name, rel in list(base.get("assets", {}).items()):
            if isinstance(rel, str):
                base["assets"][name] = res_path(path, rel)
            elif isinstance(rel, dict) and "path" in rel:
                rel["path"] = res_path(path, rel["path"])
        stem = os.path.basename(path).replace(".vfx.json", "")
        for variant, dials in [("base", {})] + list(VARIANTS.items()):
            fx = apply(copy.deepcopy(base), dials)
            fx["name"] = "%s__%s" % (stem, variant)
            with open(os.path.join(out, fx["name"] + ".vfx.json"), "w", encoding="utf-8", newline="\n") as f:
                json.dump(fx, f, indent=1)
    print("quality_variants: %d effects x %d variants -> %s" % (len(effects), len(VARIANTS) + 1, out))


if __name__ == "__main__":
    main()
