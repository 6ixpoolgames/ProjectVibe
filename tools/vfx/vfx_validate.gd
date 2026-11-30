# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
## Checks visual effect files without drawing anything: the addon's own check (every field against the catalog), then the
## framework's house rules (docs/vfx/VFX_STANDARDS.md). Run it through tools/vfx/validate.sh. Exits 1 if any file has an
## error. Warnings don't fail a file, but each one needs a reason in the effect's comment or a word with the VFX lead.
extends SceneTree

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
## Layer types an effect may not use: a full-screen flash is a gameplay setting, capped for photosensitivity.
const FORBIDDEN_LAYERS := ["screen_flash"]
## Event types an effect may not send: hit stop and camera shake are gameplay settings; the effect's comment asks for them.
const FORBIDDEN_EVENTS := ["hit_stop", "shake"]
## Layer types that need the VFX lead's sign-off: they cover the whole screen.
const REVIEW_LAYERS := ["screen"]
## Provisional budgets, until vfx_measure gives real numbers.
const MAX_LAYERS := 12
const MAX_ONE_SHOT_SECONDS := 3.0


func _init() -> void:
	var files: PackedStringArray = []
	for given in OS.get_cmdline_user_args():
		files.append(given if given.begins_with("res://") or given.is_absolute_path() else "res://" + given.trim_prefix("./"))
	if files.is_empty():
		printerr("vfx_validate: name at least one effect file after --")
		quit(2)
		return
	var failed := 0
	for path in files:
		var errors: PackedStringArray = []
		var warnings: PackedStringArray = []
		_check(path, errors, warnings)
		for w in warnings:
			print("WARN  %s: %s" % [path.get_file(), w])
		for e in errors:
			print("ERROR %s: %s" % [path.get_file(), e])
		if errors.is_empty():
			print("ok    %s%s" % [path.get_file(), "" if warnings.is_empty() else " (%d warnings)" % warnings.size()])
		else:
			failed += 1
	print("vfx_validate: %d of %d passed" % [files.size() - failed, files.size()])
	quit(1 if failed > 0 else 0)


func _check(path: String, errors: PackedStringArray, warnings: PackedStringArray) -> void:
	var file_name := path.get_file()
	if not file_name.ends_with(".vfx.json"):
		errors.append("an effect file's name ends in .vfx.json")
		return
	var stem := file_name.trim_suffix(".vfx.json")
	if stem != stem.to_snake_case() or stem.contains(" "):
		errors.append("the file name is snake_case (got \"%s\")" % stem)
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		errors.append("can't read the file")
		return
	var raw = JSON.parse_string(text)
	if not raw is Dictionary:
		errors.append("the file isn't a JSON object")
		return
	var checked: Dictionary = Vfx.check(path)
	for e in checked.get("errors", []):
		errors.append(str(e).trim_prefix(path + ": "))
	for w in checked.get("warnings", []):
		warnings.append("addon: " + str(w).trim_prefix(path + ": "))
	# House rules, read from the file as written (the addon fills in defaults).
	if str(raw.get("space", "3d")) != "3d":
		errors.append("\"space\" is \"3d\": the framework is 3D only")
	if str(raw.get("name", "")) != stem:
		errors.append("\"name\" matches the file name (\"%s\")" % stem)
	if str(raw.get("comment", "")).strip_edges().length() < 40:
		errors.append("\"comment\" says what the effect is, where the game spawns it, its points, cues and sustain (a sentence or more)")
	if not raw.has("preview"):
		errors.append("a \"preview\" block (extent, center, ground) frames the effect for the preview GIFs")
	var layers: Array = raw.get("layers", [])
	if layers.size() > MAX_LAYERS:
		warnings.append("%d layers; the provisional budget is %d" % [layers.size(), MAX_LAYERS])
	for i in layers.size():
		var kind := str(layers[i].get("type", "")) if layers[i] is Dictionary else ""
		if kind in FORBIDDEN_LAYERS:
			errors.append("layer %d is a %s: screen flashes are a gameplay setting; ask for one in the comment" % [i, kind])
		elif kind in REVIEW_LAYERS:
			warnings.append("layer %d covers the whole screen (%s): needs the VFX lead's sign-off" % [i, kind])
	for event in raw.get("events", []):
		var kind := str(event.get("type", "")) if event is Dictionary else ""
		if kind in FORBIDDEN_EVENTS:
			errors.append("a %s event: hit stop and shake are gameplay settings; ask for them in the comment" % kind)
	var held: bool = raw.has("sustain") or bool(raw.get("loop", false))
	if not held and float(raw.get("duration", 0.0)) > MAX_ONE_SHOT_SECONDS:
		warnings.append("a one-shot of %.1f s; the provisional budget is %.1f s" % [float(raw.get("duration", 0.0)), MAX_ONE_SHOT_SECONDS])
