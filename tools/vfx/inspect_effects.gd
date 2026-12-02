# Written by Claude (claude-opus-5-5), 2026-12-02. History: tools/vfx/CHANGELOG.md.
## What each house effect is made of, for the dashboard's effect inspector: per layer, its type and role, whether it runs on the GPU
## or the CPU (docs/vfx/VFX_RUNTIME.md, "Which path a layer takes"), and whether each graphics preset builds it. Builds every
## effect at Ultra, Medium and Low through the real runtime, so the answers are the runtime's, not a copy of its rules.
## [codeblock]
## bash tools/godot_run.sh --shared --headless --path . -s res://tools/vfx/inspect_effects.gd    # writes build/vfx_inspect.json
## [/codeblock]
extends SceneTree

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
const GROUPS := ["abilities", "courier", "eldritch", "common"]
const PRESETS := [&"ultra", &"medium", &"low"]


func _initialize() -> void:
	await process_frame
	var out := {"effects": []}
	for group in GROUPS:
		for file in DirAccess.get_files_at("res://assets/vfx/%s" % group):
			if not file.ends_with(".vfx.json"):
				continue
			out.effects.append(_inspect("res://assets/vfx/%s/%s" % [group, file], group))
	var f := FileAccess.open("res://build/vfx_inspect.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("inspect_effects: %d effects -> build/vfx_inspect.json" % out.effects.size())
	quit()


func _inspect(path: String, group: String) -> Dictionary:
	var built := {}
	var layers := []
	for preset in PRESETS:
		var quality := VfxQuality.preset(preset)
		var player: Node3D = Vfx.create(path, {"seed": 1, "quality": quality.runtime_options(quality.lights == VfxQuality.Lights.ALL)})
		if player == null:
			continue
		root.add_child(player)
		var ids := {}
		for layer in player.core.layers:
			ids[layer.def["id"]] = true
			if preset == &"ultra":
				var on_gpu: bool = layer.gpu or layer.get("in_shader") == true
				layers.append({"id": layer.def["id"], "type": layer.def.get("type", ""), "role": layer.def.get("role", ""),
					"runs_on": "GPU" if on_gpu else "CPU", "why": _why_cpu(layer) if not on_gpu else ""})
		built[preset] = ids
		player.free()
	for layer in layers:
		for preset in PRESETS:
			layer[String(preset)] = built.get(preset, {}).has(layer.id)
	return {"name": path.get_file().trim_suffix(".vfx.json"), "group": group, "layers": layers}


# The first reason a layer stays on the CPU, in plain words.
func _why_cpu(layer) -> String:
	var def: Dictionary = layer.def
	match str(def.get("type", "")):
		"light":
			return "a light"
		"beam":
			return "a jagged beam" if def.get("shape", "") == "jagged" else "a beam"
	if def.has("follow"):
		return "follows " + str(def["follow"])
	if def.has("span"):
		return "spans two points"
	if def.has("parent"):
		return "a child burst"
	if Values.is_curve(def.get("position")):
		return "a position curve"
	return "a colour curve or other CPU value"


const Values = preload("res://addons/maneki_vfx/runtime/values.gd")
