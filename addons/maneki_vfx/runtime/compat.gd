extends RefCounted

const ADDON_SCRIPT := "res://addons/maneki_vfx/maneki_vfx.gd"
const FORMAT_PREFIX := "maneki-vfx/"
const FIX := "run the skill's scripts/migrate.sh --write on the file"
const UPDATED_FROM := "res://addons/maneki_vfx.updated-from"
const KINDS := {"layers": "type", "nodes": "op", "events": "type", "meshes": "shape", "paths": "type", "passes": "pass"}
const LIST_TYPES := {"layers": "layers", "nodes": "nodes", "events": "events", "passes": "passes"}
const SKIPPED := ["comment", "$schema"]
const SHOWN := 3

static var _version := ""
static var updated_from_path := UPDATED_FROM


static func addon_version() -> String:
	if _version == "":
		var script = load(ADDON_SCRIPT)
		if script is Script:
			_version = str(script.get_script_constant_map().get("VERSION", ""))
	return _version


static func updated_from() -> String:
	if not FileAccess.file_exists(updated_from_path):
		return ""
	var v := FileAccess.get_file_as_string(updated_from_path).strip_edges().trim_prefix("v")
	return v if parse_version(v) != [0, 0, 0] else ""


static func fix_advice(cat: Dictionary) -> String:
	if defaults_changed(cat).is_empty():
		return FIX
	var from := updated_from()
	if from != "":
		return "run the skill's scripts/migrate.sh --write on the file (it takes --from %s, the release this project was updated from, from addons/maneki_vfx.updated-from)" % from
	return "run the skill's scripts/migrate.sh --write --from <the release the file was written for> on the file"


static func parse_version(v: String) -> Array:
	var parts := v.strip_edges().trim_prefix("v").split(".")
	var out := []
	for i in 3:
		out.append(int(parts[i]) if i < parts.size() and parts[i].is_valid_int() else 0)
	return out


static func compare(a: String, b: String) -> int:
	var x := parse_version(a)
	var y := parse_version(b)
	for i in 3:
		if x[i] != y[i]:
			return -1 if x[i] < y[i] else 1
	return 0


static func error_from(rename: Dictionary) -> String:
	if rename.get("error_from") is String:
		return rename["error_from"]
	var v := parse_version(str(rename.get("since", "0.0.0")))
	if v[0] == 0:
		return "0.%d.0" % (v[1] + 1)
	return "%d.0.0" % (v[0] + 1)


static func level(rename: Dictionary, version: String) -> String:
	return "warning" if compare(version, error_from(rename)) < 0 else "error"


static func section(cat: Dictionary) -> Dictionary:
	var c = cat.get("compat", {})
	return c if c is Dictionary else {}


static func formats(cat: Dictionary) -> Array:
	var out := []
	for f in section(cat).get("formats", []):
		if f is Dictionary and f.get("format") is String:
			out.append(f)
	if out.is_empty():
		out.append({"format": str(cat.get("format", FORMAT_PREFIX + "0"))})
	return out


static func current_format(cat: Dictionary) -> String:
	return formats(cat)[-1]["format"]


static func format_number(tag: String) -> int:
	if not tag.begins_with(FORMAT_PREFIX) or not tag.substr(FORMAT_PREFIX.length()).is_valid_int():
		return -1
	return int(tag.substr(FORMAT_PREFIX.length()))


static func renames(cat: Dictionary) -> Array:
	var out := []
	for r in section(cat).get("renames", []):
		if r is Dictionary and r.get("in") is String and r.get("old") is String:
			out.append(r)
	return out


static func upgrade(raw: Dictionary, kind: String, ctx: Dictionary, where: String = ""):
	var p := plan(raw, kind, ctx.cat, "", where)
	ctx.errors.append_array(p.errors)
	ctx.warnings.append_array(p.warnings)
	if p.stop:
		return null
	var data: Dictionary = raw if p.changes.is_empty() else p.data
	if kind != "effect" and data.has("format"):
		data = data.duplicate()
		data.erase("format")
	return data


static func plan(raw: Dictionary, kind: String, cat: Dictionary, version: String = "", where: String = "", pin_from: String = "") -> Dictionary:
	if version == "":
		version = addon_version()
	var out := {"data": raw, "changes": [], "errors": [], "warnings": [], "stop": false, "format": "", "current": current_format(cat)}
	var steps := passes(raw, kind, cat, version, where, pin_from)
	if steps.has("error"):
		out.errors.append(steps.error)
		out.stop = true
		return out
	out.format = steps.format
	var data := raw
	for step in steps.list:
		var w := walk(data, kind, step, cat, where)
		data = w.data
		out.changes.append_array(w.changes)
		out.errors.append_array(w.errors)
		out.warnings.append_array(w.warnings)
	out.data = data
	return out


static func passes(raw: Dictionary, kind: String, cat: Dictionary, version: String, where: String = "", pin_from: String = "") -> Dictionary:
	var list := formats(cat)
	var known := {}
	for i in list.size():
		known[list[i]["format"]] = i
	var current: String = list[-1]["format"]
	var tag = raw.get("format", FORMAT_PREFIX + "0")
	var at := _join(where, "format")
	if not (tag is String):
		return {"error": "%s: expected text such as \"%s\", got %s" % [at, current, JSON.stringify(tag)]}
	if not known.has(tag):
		var n := format_number(tag)
		var reads: String = list[0]["format"] if list.size() == 1 else "%s to %s" % [list[0]["format"], current]
		if n > format_number(current):
			return {"error": "%s: the file is \"%s\", a newer format than this addon reads (%s; this is maneki-vfx %s). Format %d needs maneki-vfx %d.0 or later: update the skill, then run its scripts/install-addon.sh --update in this project." % [at, tag, reads, version, n, n]}
		if n >= 0:
			return {"error": "%s: the file is \"%s\", which this addon no longer reads (it reads %s). Convert it with the scripts/migrate.sh of an earlier maneki-vfx release that reads both." % [at, tag, reads]}
		return {"error": "%s: \"%s\" is not a maneki-vfx format; this addon reads %s" % [at, tag, reads]}
	var steps := []
	var from: int = known[tag]
	for i in range(from + 1, list.size()):
		steps.append({"renames": list[i].get("renames", []), "format": list[i]["format"], "from": list[i - 1]["format"], "version": version, "implicit": not raw.has("format") and i == from + 1})
	steps.append({"renames": renames(cat), "format": "", "version": version, "defaults": pinned_defaults(cat, pin_from)})
	return {"list": steps, "format": tag}


static func defaults_changed(cat: Dictionary) -> Array:
	var out := []
	for d in section(cat).get("defaults", []):
		if d is Dictionary and d.get("in") is String and d.get("field") is String and d.has("was") and d.get("since") is String:
			out.append(d)
	return out


static func pinned_defaults(cat: Dictionary, pin_from: String) -> Dictionary:
	var out := {}
	if pin_from == "":
		return out
	for d in defaults_changed(cat):
		if compare(d["since"], pin_from) <= 0:
			continue
		var id := "%s|%s" % [d["in"], d["field"]]
		if not out.has(id) or compare(d["since"], out[id]["since"]) < 0:
			out[id] = d
	return out


static func walk(data: Dictionary, kind: String, step: Dictionary, cat: Dictionary, where: String = "") -> Dictionary:
	var w := {
		"cat": cat, "step": step, "changes": [], "keys": {}, "values": {}, "kinds": {}, "covers": {}, "hosts": {}, "seen": {},
		"where": where, "pins": step.get("defaults", {}), "space": str(data.get("space", "3d")),
	}
	var list: Array = step.get("renames", [])
	for r in list:
		if not (r is Dictionary) or not (r.get("in") is String) or not (r.get("old") is String):
			continue
		var resolved := follow(list, r)
		if resolved.is_empty():
			continue
		if r.has("field"):
			w.values["%s|%s|%s" % [r["in"], r["field"], r["old"]]] = resolved
		elif KINDS.has(r["in"]):
			w.kinds["%s|%s" % [r["in"], r["old"]]] = resolved
		else:
			w.keys["%s|%s" % [r["in"], r["old"]]] = resolved
	var out := _root(data, kind, w)
	if step.get("format", "") != "":
		var old = data.get("format")
		out["format"] = step["format"]
		w.changes.append({"path": ["format"], "op": "format", "old": old, "new": step["format"], "level": "format", "rename": {}})
	var messages := _messages(w)
	return {"data": out, "changes": w.changes, "errors": messages.errors, "warnings": messages.warnings, "covers": w.covers, "hosts": w.hosts, "seen": w.seen}


static func follow(list: Array, r: Dictionary) -> Dictionary:
	var cur := r
	var chain := []
	var seen := {str(r["old"]): true}
	while true:
		if not (cur.get("new") is String):
			if cur != r:
				chain.append({"removed": true, "since": str(cur.get("since", "?")), "note": cur.get("note")})
			break
		chain.append({"new": cur["new"], "since": str(cur.get("since", "?"))})
		if seen.has(cur["new"]):
			break
		seen[cur["new"]] = true
		var next := {}
		for o in list:
			if o is Dictionary and o.get("in") == r["in"] and o.get("field") == r.get("field") and o.get("old") == cur["new"]:
				next = o
		if next.is_empty():
			break
		cur = next
	if chain.size() <= 1:
		return r
	var out := r.duplicate()
	out["chain"] = chain
	var last: Dictionary = chain[-1]
	if last.get("removed", false):
		out.erase("new")
		if last.get("note") is String:
			out["note"] = last["note"]
	else:
		out["new"] = last["new"]
		if out["new"] == r["old"]:
			return {}
	return out


static func history(c: Dictionary) -> String:
	var r: Dictionary = c.rename
	var chain: Array = r.get("chain", [])
	if chain.is_empty():
		if c.op == "remove" or c.op == "gone":
			return "\"%s\" was removed in maneki-vfx %s%s" % [c.old, str(r.get("since", "?")), (" (" + str(r["note"]) + ")") if r.get("note") is String else ""]
		return "\"%s\" was renamed \"%s\" in maneki-vfx %s" % [c.old, c.new, str(r.get("since", "?"))]
	var text := ""
	for i in chain.size():
		var step: Dictionary = chain[i]
		var said := ("removed in %s%s" % [step["since"], (" (" + str(step["note"]) + ")") if step.get("note") is String else ""]) if step.get("removed", false) else "\"%s\" in %s" % [step["new"], step["since"]]
		if i == 0:
			text = "\"%s\" was %s in maneki-vfx %s" % [c.old, "removed" if step.get("removed", false) else "renamed \"%s\"" % step["new"], step["since"]]
			if step.get("removed", false) and step.get("note") is String:
				text += " (%s)" % step["note"]
		else:
			text += ", then %s" % said
	return text


static func coverage(data: Dictionary, kind: String, cat: Dictionary) -> Dictionary:
	var w := walk(data, kind, {"renames": []}, cat)
	return {"covers": w.covers, "hosts": w.hosts, "seen": w.seen}


static func _root(data: Dictionary, kind: String, w: Dictionary) -> Dictionary:
	match kind:
		"effect":
			return _obj(data, ["effect"], [], w)
		"style":
			return _obj(data, ["style"], [], w)
		"manifest":
			return _manifest(data, w)
	return data


static func _manifest(data: Dictionary, w: Dictionary) -> Dictionary:
	var out := {}
	for k in data:
		var v = data[k]
		var part := {"assets": "asset_manifest.asset", "nodes": "asset_manifest.node"}.get(str(k), "")
		if part != "" and v is Dictionary:
			var entries := {}
			for name in v:
				var e = v[name]
				if e is Dictionary:
					e = _obj(e, [part], [k, name], w)
				elif e is String and part == "asset_manifest.asset":
					w.covers["asset_manifest.asset.path"] = true
				entries[name] = e
			v = entries
		out[k] = v
	return out


static func _group_defs(group: String, cat: Dictionary) -> Dictionary:
	if cat.get(group) is Dictionary and not KINDS.has(group):
		return cat[group]
	var dot := group.find(".")
	if dot < 0:
		return {}
	var holder = cat.get(group.substr(0, dot))
	if not (holder is Dictionary):
		return {}
	var node = holder.get(group.substr(dot + 1))
	if not (node is Dictionary):
		return {}
	if node.get("fields") is Dictionary:
		return node["fields"]
	if node.get("params") is Dictionary:
		return node["params"]
	return node


static func _obj(obj: Dictionary, groups: Array, path: Array, w: Dictionary, skip: String = "") -> Dictionary:
	for g in groups:
		if not w.hosts.has(g):
			w.hosts[g] = []
		w.hosts[g].append(path.duplicate())
	var out := {}
	for k in obj:
		var key := str(k)
		var v = obj[k]
		if key == skip or key in SKIPPED or key.begins_with("_"):
			out[k] = v
			for g in groups:
				if key == skip and _group_defs(g, w.cat).has(key):
					w.covers["%s.%s" % [g, key]] = true
			continue
		var name := key
		var r = null
		for g in groups:
			r = w.keys.get("%s|%s" % [g, key])
			if r != null:
				break
		if r != null:
			var renamed_to = r.get("new")
			if not (renamed_to is String):
				_change(w, path + [key], "remove", key, null, r)
				continue
			if obj.has(renamed_to):
				_change(w, path + [key], "conflict", key, renamed_to, r)
				continue
			_change(w, path + [key], "key", key, renamed_to, r)
			name = renamed_to
		var found := false
		for g in groups:
			var defs := _group_defs(g, w.cat)
			if defs.get(name) is Dictionary:
				w.covers["%s.%s" % [g, name]] = true
				var t := str(defs[name].get("type", ""))
				if not w.seen.has(t):
					w.seen[t] = []
				if w.seen[t].size() < 8:
					w.seen[t].append(v)
				out[name] = _val(v, defs[name], g, name, path + [key], w)
				found = true
				break
		if not found:
			out[name] = v
	if not w.pins.is_empty():
		for g in groups:
			var defs := _group_defs(g, w.cat)
			for field in defs:
				var d = w.pins.get("%s|%s" % [g, field])
				if d == null or out.has(field) or (defs[field].has("space") and defs[field]["space"] != w.space):
					continue
				var was = d["was_2d"] if w.space == "2d" and d.has("was_2d") else d["was"]
				out[field] = was
				var now = defs[field].get("default_2d", defs[field].get("default")) if w.space == "2d" else defs[field].get("default")
				w.changes.append({"path": path + [field], "op": "insert", "old": null, "new": was, "now": now, "level": "default", "rename": d})
	return out


static func _val(v, def: Dictionary, group: String, field: String, path: Array, w: Dictionary):
	var t: String = str(def.get("type", ""))
	if t == "enum":
		if v is String:
			v = _option(v, group, field, path, w)
		return v
	if t == "enum_list":
		if not (v is Array):
			return v
		var list := []
		for i in v.size():
			list.append(_option(v[i], group, field, path + [i], w) if v[i] is String else v[i])
		return list
	if t == "ease":
		if v is String:
			w.covers["ease=%s" % v] = true
		return v
	if v is Dictionary and v.has("curve"):
		_curve_eases(v, w)
		return v
	if LIST_TYPES.has(t):
		return _kinds(v, LIST_TYPES[t], path, w, "layer_common" if t == "layers" else "")
	match t:
		"mesh":
			if v is String:
				return _kind_name(v, "meshes", path, w)
			if v is Dictionary and v.get("shape") is String:
				return _kind(v, "meshes", path, w)
			return v
		"path":
			if v is Dictionary and v.get("type") is String:
				return _kind(v, "paths", path, w)
			return v
		"assets":
			if not (v is Dictionary):
				return v
			var entries := {}
			for name in v:
				var e = v[name]
				if e is Dictionary:
					e = _obj(e, ["asset_manifest.asset"], path + [name], w)
				entries[name] = e
			return entries
		"kit_texture":
			if v is Dictionary:
				return _obj(v, ["asset_manifest.asset"], path, w)
			return v
	if v is Dictionary and _is_fields(w.cat.get(t)):
		return _obj(v, [t], path, w)
	return v


static func _is_fields(x) -> bool:
	if not (x is Dictionary) or x.is_empty():
		return false
	for k in x:
		if not (x[k] is Dictionary) or not x[k].has("type"):
			return false
	return true


static func _curve_eases(v: Dictionary, w: Dictionary) -> void:
	if v.get("ease") is String:
		w.covers["ease=%s" % v["ease"]] = true
	if v.get("curve") is Array:
		for k in v["curve"]:
			if k is Array and k.size() == 3 and k[2] is String:
				w.covers["ease=%s" % k[2]] = true


static func _option(v: String, group: String, field: String, path: Array, w: Dictionary) -> String:
	var r = w.values.get("%s|%s|%s" % [group, field, v])
	if r != null and r.get("new") is String:
		_change(w, path, "value", v, r["new"], r)
		v = r["new"]
	w.covers["%s.%s=%s" % [group, field, v]] = true
	return v


static func _kinds(v, sect: String, path: Array, w: Dictionary, common: String = ""):
	if not (v is Array):
		return v
	var out := []
	for i in v.size():
		var e = v[i]
		if e is Dictionary and e.get(KINDS[sect]) is String:
			var r = w.kinds.get("%s|%s" % [sect, e[KINDS[sect]]])
			if r != null and not (r.get("new") is String):
				_change(w, path + [i], "remove", e[KINDS[sect]], null, r)
				continue
			e = _kind(e, sect, path + [i], w, common)
		out.append(e)
	return out


static func _kind_name(name: String, sect: String, path: Array, w: Dictionary) -> String:
	var r = w.kinds.get("%s|%s" % [sect, name])
	if r != null and r.get("new") is String:
		_change(w, path, "value", name, r["new"], r)
		name = r["new"]
	elif r != null and not LIST_TYPES.has(sect):
		w.changes.append({"path": path, "op": "gone", "old": name, "new": null, "level": "error", "rename": r})
	if w.cat.get(sect, {}).has(name):
		w.covers["%s.%s" % [sect, name]] = true
	return name


static func _kind(e: Dictionary, sect: String, path: Array, w: Dictionary, common: String = "") -> Dictionary:
	var key: String = KINDS[sect]
	var name := _kind_name(e[key], sect, path + [key], w)
	var groups := []
	if common != "":
		groups.append(common)
	if w.cat.get(sect, {}).has(name):
		groups.append("%s.%s" % [sect, name])
	var out := _obj(e, groups, path, w, key)
	out[key] = name
	return out


static func _change(w: Dictionary, path: Array, op: String, old, new, rename: Dictionary) -> void:
	var lvl := "format" if w.step.get("format", "") != "" else level(rename, w.step.get("version", addon_version()))
	w.changes.append({"path": path, "op": op, "old": old, "new": new, "level": lvl, "rename": rename})


static func show_path(path: Array, where: String = "") -> String:
	var s := ""
	for p in path:
		if p is int:
			s += "[%d]" % p
		else:
			s = str(p) if s == "" else s + "." + str(p)
	return _join(where, s)


static func _join(where: String, s: String) -> String:
	if where == "":
		return s
	if where.ends_with(":"):
		return "%s %s" % [where, s]
	return "%s.%s" % [where, s] if s != "" else where


static func describe(change: Dictionary) -> String:
	var r: Dictionary = change.rename
	match change.op:
		"format":
			return "format: set to \"%s\"%s" % [change.new, "" if change.old != null else " (the file had no tag, so it was maneki-vfx/0)"]
		"key":
			return "renamed \"%s\" to \"%s\"" % [change.old, change.new]
		"value":
			return "changed \"%s\" to \"%s\"" % [change.old, change.new]
		"remove":
			if change.path[-1] is int:
				var what: String = {"layers": "layer", "nodes": "node", "events": "event", "passes": "pass"}.get(str(change.path[-2]) if change.path.size() > 1 else "", "entry")
				return "removed the %s \"%s\"%s" % [what, change.old, (": " + str(r["note"])) if r.get("note") is String else ""]
			return "removed \"%s\"%s" % [change.old, (": " + str(r["note"])) if r.get("note") is String else ""]
		"gone":
			return "\"%s\" no longer exists%s; write another by hand" % [change.old, (": " + str(r["note"])) if r.get("note") is String else ""]
		"insert":
			return "set \"%s\" to %s, its default before maneki-vfx %s (it is %s now), so the file builds as it did" % [change.path[-1], JSON.stringify(change.new), r.get("since", "?"), JSON.stringify(change.get("now"))]
		"conflict":
			return "both \"%s\" and \"%s\" are set; \"%s\" is the old name of \"%s\". Delete one by hand" % [change.old, change.new, change.old, change.new]
	return str(change)


static func _messages(w: Dictionary) -> Dictionary:
	var errors := []
	var warnings := []
	var step: Dictionary = w.step
	if step.get("format", "") != "":
		var applied := []
		for c in w.changes:
			if c.op == "conflict":
				errors.append("%s: %s" % [show_path(c.path, w.where), describe(c)])
			elif c.op != "format":
				applied.append("%s %s" % [show_path(c.path, w.where), describe(c)])
		var tag := "has no format tag, so it is \"%s\"" % step.from if step.get("implicit", false) else "is \"%s\"" % step.from
		var shown := "" if applied.is_empty() else " (%s)" % _some(applied)
		warnings.append("%s: the file %s; this addon reads it by upgrading it in memory to \"%s\"%s. To update the file, %s." % [_join(w.where, "format"), tag, step.format, shown, fix_advice(w.cat)])
		return {"errors": errors, "warnings": warnings}
	var groups := {}
	var order := []
	for c in w.changes:
		if c.op == "insert":
			continue
		var id := "%s|%s" % [JSON.stringify(c.rename), c.op]
		if not groups.has(id):
			groups[id] = []
			order.append(id)
		groups[id].append(c)
	var fix := fix_advice(w.cat)
	for id in order:
		var list: Array = groups[id]
		var c: Dictionary = list[0]
		var r: Dictionary = c.rename
		var at := _some(list.map(func(x): return show_path(x.path, w.where)))
		var since := str(r.get("since", "?"))
		var until := error_from(r)
		if c.op == "conflict":
			var both := "\"%s\" and \"%s\" are both set, and \"%s\" is the old name (renamed in maneki-vfx %s)" % [c.old, c.new, c.old, since]
			if c.level == "warning":
				warnings.append("%s: %s, so it is ignored. Delete \"%s\" by hand." % [at, both, c.old])
			else:
				errors.append("%s: %s. Delete \"%s\" by hand." % [at, both, c.old])
			continue
		var what := history(c)
		if c.op == "gone":
			errors.append("%s: %s. Write another" % [at, what])
			continue
		if c.level == "warning":
			var keeps := ("it is left out" if c.path[-1] is int else "it is ignored") if c.op == "remove" else "the old name works"
			warnings.append("%s: %s; %s until %s. To fix the file, %s." % [at, what, keeps, until, fix])
		elif c.op == "remove":
			errors.append("%s: %s. Delete it, or %s." % [at, what, fix])
		else:
			errors.append("%s: %s. Write \"%s\", or %s." % [at, what, c.new, fix])
	return {"errors": errors, "warnings": warnings}


static func _some(items: Array) -> String:
	if items.size() <= SHOWN:
		return ", ".join(items)
	return "%s and %d more" % [", ".join(items.slice(0, SHOWN)), items.size() - SHOWN]
