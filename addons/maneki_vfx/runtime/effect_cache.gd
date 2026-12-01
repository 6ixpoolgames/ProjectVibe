extends RefCounted

const Spec := preload("spec.gd")

static var _entries: Dictionary = {}


static func lookup(path: String, options: Dictionary):
	var key := _key(path, options)
	var entry = _entries.get(key)
	if entry == null:
		return null
	if not _current(entry):
		_entries.erase(key)
		return null
	return entry


static func store(path: String, options: Dictionary, loaded: Dictionary, style: Dictionary) -> Dictionary:
	var spec: Dictionary = loaded.spec
	var entry := {
		"spec": spec, "style": style, "warnings": loaded.warnings, "godot_only": loaded.godot_only, "made": {},
		"files": {}, "dir": spec.get("_dir", ""), "found": null,
	}
	var manifest: String = options.get("manifest", "")
	if manifest == "":
		manifest = Spec.find_manifest(entry.dir)
		entry.found = manifest
	for p in _files(path, manifest, spec, style):
		entry.files[p] = FileAccess.get_modified_time(p)
	var now := int(Time.get_unix_time_from_system())
	for p in entry.files:
		if entry.files[p] >= now:
			return entry
	_entries[_key(path, options)] = entry
	return entry


static func clear() -> void:
	_entries.clear()


static func forget(path: String) -> void:
	for key in _entries.keys():
		if str(key).begins_with(path + "|"):
			_entries.erase(key)


static func size() -> int:
	return _entries.size()


static func _key(path: String, options: Dictionary) -> String:
	return "%s|%s|%s" % [path, str(options.get("style", "")), str(options.get("manifest", ""))]


static func _files(path: String, manifest: String, spec: Dictionary, style: Dictionary) -> PackedStringArray:
	var out := PackedStringArray([path, manifest, str(style.get("_path", ""))])
	for name in spec.get("_assets", {}):
		out.append(str(spec["_assets"][name].get("path", "")))
	for name in style.get("kit", {}):
		if style["kit"][name] is Dictionary:
			out.append(str(style["kit"][name].get("path", "")))
	for name in spec.get("_custom_nodes", {}):
		out.append(str(spec["_custom_nodes"][name].get("include", "")))
	return PackedStringArray(Array(out).filter(func(p: String) -> bool: return p != ""))


# How often an entry's files are looked at again, in milliseconds (a ProjectBase fork change). Reading their dates on every
# spawn cost about half a millisecond; once a second still reloads an effect edited while the game runs.
const RECHECK_MSEC := 1000


static func _current(entry: Dictionary) -> bool:
	var now := Time.get_ticks_msec()
	if now - int(entry.get("checked_msec", -RECHECK_MSEC)) < RECHECK_MSEC:
		return true
	if not _files_current(entry):
		return false
	entry["checked_msec"] = now
	return true


static func _files_current(entry: Dictionary) -> bool:
	var packed := not OS.is_debug_build()
	for p in entry.files:
		if packed and p.begins_with("res://"):
			continue
		if FileAccess.get_modified_time(p) != entry.files[p]:
			return false
	if entry.found != null and not (packed and str(entry.dir).begins_with("res://")):
		if Spec.find_manifest(entry.dir) != entry.found:
			return false
	return true
