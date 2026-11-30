extends RefCounted

const MAX_CHILD_INSTANCES := 16000
const Motion := preload("motion.gd")


static func check(raw_layers: Array, layers: Array, path: String, ctx: Dictionary) -> void:
	var by_id := {}
	for n in layers:
		by_id[n["id"]] = n
	for n in layers:
		if n["type"] != "burst":
			continue
		var i: int = n.get("_index", 0)
		var raw: Dictionary = raw_layers[i] if i < raw_layers.size() and raw_layers[i] is Dictionary else {}
		var lp := "%s[%d]" % [path, i]
		_look(n, raw, lp, ctx)
		_ground(n, raw, lp, ctx)
		_volume(n, raw, lp, ctx)
		_motion(n, raw, lp, ctx)
		_anchor(n, raw, lp, ctx)
		_child(n, raw, lp, ctx, by_id)
		_behind(n, raw, lp, ctx, layers)


static func _behind(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary, layers: Array) -> void:
	if not n.get("leave_behind", false):
		return
	var why := ""
	if not (raw.get("position") is Dictionary):
		why = "the layer's position is not a curve, so the emitter never moves"
	elif n.get("parent", "") != "" or layers.any(func(o): return o.get("parent", "") == n["id"]):
		why = "a burst with a parent or with children takes its places from the parent's particles"
	elif n.get("emit_shape") == "anchor":
		why = "a burst born on an anchor already leaves its particles where they were born"
	elif raw.has("follow") or raw.has("span"):
		why = "follow and span move the layer outside its position curve"
	if why != "":
		ctx.warnings.append("%s.leave_behind: does nothing here: %s" % [lp, why])


static func instances(n: Dictionary) -> int:
	var rate := float(n.get("rate", 0.0))
	if rate > 0.0:
		return clampi(int(ceil(rate * float(n.get("lifetime", [0.3, 0.6])[1]))), 1, 4000)
	return int(n.get("count", 24))


static func _look(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary) -> void:
	if ctx.space == "2d" and n.get("orient") == "flat":
		ctx.errors.append("%s.orient: \"flat\" lays a particle on the ground in 3D; a 2D effect has no ground plane to lay it on. Use camera, velocity or tumble." % lp)
	var tiles: Array = n.get("tiles", [1, 1])
	for k in tiles.size():
		var v := float(tiles[k])
		if v < 1.0 or v != floorf(v) or v > 64.0:
			ctx.errors.append("%s.tiles: expected whole numbers from 1 to 64 (columns, rows), got %s" % [lp, JSON.stringify(tiles)])
			break
	var flip_fields := ["tiles", "frames", "fps", "random_frame"].filter(func(k): return raw.has(k))
	if not flip_fields.is_empty() and n.get("shape") != "texture":
		ctx.errors.append("%s.%s: a flipbook plays a texture: set \"shape\": \"texture\" and a texture asset, or remove %s" % [lp, flip_fields[0], ", ".join(flip_fields)])
	if raw.has("mesh") and float(n.get("ribbon", 0.0)) > 0.0:
		ctx.errors.append("%s.ribbon: a ribbon is a strip drawn along the particle's path, not a mesh: remove mesh or ribbon" % lp)
	if float(n.get("ribbon", 0.0)) > 0.0 and float(n.get("stretch", 0.0)) > 0.0:
		ctx.warnings.append("%s.stretch: a ribbon already draws the particle's path; stretch is ignored" % lp)
	if raw.has("shade") and not raw.has("mesh") and not (n.get("orient") in ["tumble", "flat"]):
		ctx.warnings.append("%s.shade: shade darkens a mesh or a turned card (orient tumble or flat); a camera-facing quad always faces you, so it does nothing here" % lp)


static func _ground(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary) -> void:
	if not n.has("ground"):
		for k in ["on_ground", "bounce", "friction"]:
			if raw.has(k):
				ctx.warnings.append("%s.%s: does nothing without a ground: add \"ground\" (a height in the effect's space)" % [lp, k])
		return
	if n.get("on_ground") == "bounce" and float(n.get("drag", 0.0)) > 0.0:
		ctx.errors.append("%s.on_ground: bounce is a closed formula only without drag, and this burst has drag %s. Set drag 0, or use on_ground die or stick, which work with drag." % [lp, str(n["drag"])])
	if n.get("on_ground") != "bounce":
		for k in ["bounce", "friction"]:
			if raw.has(k):
				ctx.warnings.append("%s.%s: only used with \"on_ground\": \"bounce\"" % [lp, k])
	if float(n.get("attract", 0.0)) > 0.0:
		ctx.warnings.append("%s.attract: where a particle lands is worked out from its flight alone, so a pull can carry it through the ground (it is held at the ground's height). Remove ground or attract." % lp)


static func _volume(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary) -> void:
	if n.get("emit_shape") != "volume":
		for k in ["follow_camera", "volume_ahead", "volume_fade"]:
			if raw.has(k):
				ctx.warnings.append("%s.%s: only used with \"emit_shape\": \"volume\"" % [lp, k])
		return
	var size: Array = n.get("emit_size", [0, 0, 0])
	if ctx.space == "3d":
		var need := ["x", "z"] if n.has("ground") else ["x", "y", "z"]
		var missing := []
		for k in need:
			if float(size["xyz".find(k)]) <= 0.0:
				missing.append(k)
		if not missing.is_empty():
			ctx.errors.append("%s.emit_size: a 3D volume needs half extents above 0 on %s (it wraps particles across them%s), got %s" % [
				lp, " and ".join(missing),
				"; y may be 0 with a ground: particles start at the layer's height and fall" if n.has("ground") else "",
				JSON.stringify(size),
			])
	if raw.has("rotation"):
		ctx.warnings.append("%s.rotation: a volume's box lies along the layer's axes, so turning the layer tilts the box the camera moves through" % lp)


static func _motion(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary) -> void:
	if n.has("orbit_axis"):
		var a: Array = n["orbit_axis"]
		if Vector3(float(a[0]), float(a[1]), float(a[2])).length() < 0.000001:
			ctx.errors.append("%s.orbit_axis: [0, 0, 0] is no axis: write the direction to turn around, such as [0, 1, 0]" % lp)
	for k in ["attract_to", "attract_power"]:
		if raw.has(k) and float(n.get("attract", 0.0)) <= 0.0:
			ctx.warnings.append("%s.%s: does nothing while attract is 0" % [lp, k])
	if raw.has("sway_rate") and float(n.get("sway", 0.0)) <= 0.0:
		ctx.warnings.append("%s.sway_rate: does nothing while sway is 0" % lp)


static func _anchor(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary) -> void:
	if n.get("emit_shape") != "anchor":
		for k in ["emit_anchor", "emit_along"]:
			if raw.has(k):
				ctx.warnings.append("%s.%s: only used with \"emit_shape\": \"anchor\"" % [lp, k])
		return
	if not raw.has("emit_anchor"):
		ctx.errors.append("%s.emit_anchor: required with \"emit_shape\": \"anchor\": the anchor, track or group (a surface's points) the particles are born on" % lp)
	elif n.get("emit_anchor") is String:
		var tracks := Motion.resolve(n["emit_anchor"], ctx)
		if raw.has("emit_along") and tracks.size() != 2:
			ctx.warnings.append("%s.emit_along: places a particle between the two points of a two-point anchor; \"%s\" has %s, so emit_along does nothing" % [
				lp, n["emit_anchor"],
				"one point" if tracks.size() == 1 else "%d points (a group: each particle takes one of them)" % tracks.size(),
			])
	if raw.has("follow"):
		ctx.errors.append("%s.follow: a burst on an anchor already puts each particle where its anchor was at its birth; follow would carry every particle along with the anchor it follows. Remove follow (position still offsets the emitter from the anchor)" % lp)
	if n.has("parent"):
		ctx.errors.append("%s.emit_shape: a child burst starts where its parent particle lands or dies; it cannot also be born on an anchor. Give the parent the anchor instead" % lp)
	var need := float(n.get("lifetime", [0.3, 0.6])[1]) + 0.15
	if need > Motion.MAX_KEEP:
		ctx.warnings.append("%s.lifetime: particles born on a live anchor read %.2f s of its history, and a live binding keeps %.0f s: bound to a skeleton (bind_skeleton, bind_anchor), particles born earlier than that lose their place after a seek or a late binding. Keep the longest lifetime under %.1f s" % [lp, need, Motion.MAX_KEEP, Motion.MAX_KEEP - 0.15])


static func _child(n: Dictionary, raw: Dictionary, lp: String, ctx: Dictionary, by_id: Dictionary) -> void:
	if not n.has("parent"):
		if raw.has("spawn_on"):
			ctx.warnings.append("%s.spawn_on: only used with \"parent\" (a child burst)" % lp)
		if raw.has("inherit_velocity") and n.get("emit_shape") != "anchor":
			ctx.warnings.append("%s.inherit_velocity: only used with \"parent\" (a child burst) or \"emit_shape\": \"anchor\"" % lp)
		return
	var pid: String = n["parent"]
	var bursts := []
	for id in by_id:
		if by_id[id]["type"] == "burst" and by_id[id].get("_index", 0) < n.get("_index", 0):
			bursts.append(id)
	var parent = by_id.get(pid)
	if parent == null or parent["type"] != "burst" or parent.get("_index", 0) >= n.get("_index", 0):
		var where := "is not a burst" if parent != null and parent["type"] != "burst" else ("comes after this layer: list the parent first" if parent != null else "is no layer's id")
		ctx.errors.append("%s.parent: \"%s\" %s%s. Bursts above this one: %s" % [lp, pid, where, _suggest(pid, bursts), ", ".join(bursts) if not bursts.is_empty() else "(none)"])
		return
	if parent.has("parent"):
		ctx.errors.append("%s.parent: \"%s\" is a child burst itself; a child's parent must be a plain burst" % [lp, pid])
		return
	if parent.get("emit_shape") == "anchor":
		ctx.errors.append("%s.parent: \"%s\" is born on an anchor, and a child of such a burst is not supported: its children cannot find where their parents were born. Use a plain burst as the parent" % [
			lp, pid,
		])
		return
	if not parent.get("enabled", true) and n.get("enabled", true):
		ctx.warnings.append("%s.parent: \"%s\" is disabled, so this child never spawns: it is treated as disabled too" % [lp, pid])
		n["enabled"] = false
	for k in ["rate", "prewarm"]:
		if raw.has(k):
			ctx.errors.append("%s.%s: a child burst is born from its parent's particles, so it has no %s of its own: remove it (count is particles per parent particle)" % [lp, k, k])
	for k in ["start", "life"]:
		if raw.has(k):
			ctx.errors.append("%s.%s: a child burst starts and emits with its parent \"%s\": remove %s" % [lp, k, pid, k])
	if n.get("emit_shape") == "volume":
		ctx.errors.append("%s.emit_shape: a child starts where its parent particle lands or dies; a camera volume cannot be its emitter" % lp)
	if n.get("spawn_on", "land") == "land" and not parent.has("ground"):
		ctx.errors.append("%s.spawn_on: \"land\" needs the parent \"%s\" to have a ground, or its particles never land: give it \"ground\", or use \"spawn_on\": \"death\"" % [lp, pid])
	var parent_continuous := float(parent.get("rate", 0.0)) > 0.0
	var parent_life := float(parent.get("lifetime", [0.3, 0.6])[1])
	var gens := int(ceil(float(n.get("lifetime", [0.3, 0.6])[1]) / maxf(parent_life, 0.0001))) + 1 if parent_continuous else 1
	var total := instances(parent) * int(n.get("count", 24)) * gens
	if total > MAX_CHILD_INSTANCES:
		ctx.errors.append("%s.count: %d per parent particle makes %d particles (%d parent particles x %d%s), above the limit of %d. Lower count, the parent's count or rate, or the lifetimes." % [
			lp, int(n.get("count", 24)), total, instances(parent), int(n.get("count", 24)),
			(" x %d cycles a child outlives" % gens) if gens > 1 else "", MAX_CHILD_INSTANCES,
		])
	n["start"] = float(parent.get("start", 0.0))
	n["life"] = float(parent.get("life", 0.0))
	n["_parent_life"] = parent_life


static func _suggest(word: String, options: Array) -> String:
	var best := ""
	var best_score := 0.0
	for o in options:
		var s := word.similarity(str(o))
		if s > best_score:
			best_score = s
			best = str(o)
	return " (did you mean \"%s\"?)" % best if best_score >= 0.5 else ""
