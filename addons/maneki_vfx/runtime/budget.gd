extends RefCounted

const MAX_LAYERS := 128
const MAX_PLAY := 120.0
const STREAM_CAP := 4000
const PARTICLE_BUDGET := 20000


static func too_many(layers: Array, p: String, ctx: Dictionary) -> bool:
	if layers.size() <= MAX_LAYERS:
		return false
	ctx.errors.append("%s: %d layers; an effect has at most %d. Each layer is a node the game updates every frame, so split it into several effects or merge layers that do the same job" % [p, layers.size(), MAX_LAYERS])
	return true


static func check(spec: Dictionary, ctx: Dictionary, play_length: float) -> void:
	var layers = spec.get("layers")
	if not (layers is Array):
		return
	if play_length > MAX_PLAY:
		ctx.errors.append("the effect plays for %s s (its duration, its particles' lifetimes and its hit-stops); an effect plays for at most %s s, so a game's spawn frees it in time. Shorten duration, the bursts' lifetime or the holds" % [_n(play_length), _n(MAX_PLAY)])
	if spec.get("loop", false) or spec.has("sustain"):
		for l in layers:
			if l.get("type") == "burst" and l.get("leave_behind", false):
				ctx.warnings.append("layers[%d].leave_behind: does nothing in a looping or held effect, whose position curves wrap: the particles move with the layer" % l.get("_index", 0))
	var total := 0
	for l in layers:
		if l.get("type") != "burst" or not l.get("enabled", true):
			continue
		var i: int = l.get("_index", 0)
		var rate := float(l.get("rate", 0.0))
		var longest := float(l.get("lifetime", [0.3, 0.6])[1])
		var drawn := 0
		if rate > 0.0:
			var wanted := int(ceil(rate * longest))
			drawn = mini(wanted, STREAM_CAP)
			if wanted > STREAM_CAP:
				ctx.warnings.append("layers[%d]: rate %s x its longest lifetime %s s wants %d particles alive at once; a stream draws at most %d, so it emits more thinly than written. Lower rate or lifetime, or split it into two bursts" % [i, _n(rate), _n(longest), wanted, STREAM_CAP])
		elif l.get("parent", "") == "":
			drawn = int(l.get("count", 24))
		var segments := int(l.get("ribbon_segments", 8)) + 1 if float(l.get("ribbon", 0.0)) > 0.0 else 1
		total += drawn * segments
	if total > PARTICLE_BUDGET:
		ctx.warnings.append("Budget: the bursts draw up to %d particle quads at once (ribbons count each joint); past about %d one copy of the effect can cost a frame on its own. Lower counts and rates, shorten lifetimes, or use fewer ribbon_segments" % [total, PARTICLE_BUDGET])


static func _n(x) -> String:
	var f := float(x)
	return str(int(f)) if f == floorf(f) else String.num(f, 2)
