# Written by Claude (claude-opus-5-5), 2026-12-01. History: ui/CHANGELOG.md.
## Floating combat text: damage and heal numbers (or any short text) that pop out of a point in the world, rise, drift apart and
## fade. Drawn on the HUD, so it's sharp at any distance and takes the skin's font and colours.
## [br][br]
## Numbers landing on the same target within [member merge_seconds] add up into one that grows, rather than stacking a column of
## small ones. Labels are pooled. Put one in the HUD ([method UIManagerSingleton.hud]) or let [PawnWorldHUD] do it.
## [codeblock]
## combat_text.show_number(pawn.global_position + Vector3.UP * 2.0, 23, FloatingCombatText.Kind.DAMAGE, pawn)
## combat_text.show_text(point, "Blocked", FloatingCombatText.Kind.INFO)
## [/codeblock]
class_name FloatingCombatText
extends Control

## What a number is, which sets its colour and size: [member UISkin.damage_color] and the rest.
enum Kind { DAMAGE, CRITICAL, HEAL, INFO }

## How long a number shows, in seconds.
@export_range(0.2, 5.0, 0.05, "suffix:s") var lifetime := 1.0
## How far it rises over its life, in pixels.
@export_range(0.0, 300.0, 1.0, "suffix:px") var rise := 60.0
## How far numbers drift sideways, at random, in pixels: so several don't sit on each other.
@export_range(0.0, 200.0, 1.0, "suffix:px") var drift := 28.0
## Numbers of the same kind on the same target within this many seconds add up into one. 0: every number shows on its own.
@export_range(0.0, 2.0, 0.05, "suffix:s") var merge_seconds := 0.35
## How much bigger a number is at the moment it appears, then shrinking to its size: the "pop".
@export_range(1.0, 3.0, 0.05) var pop := 1.5
## The most numbers on screen at once; past it the oldest goes.
@export_range(4, 200, 1) var max_shown := 40

var _random := RandomNumberGenerator.new()
var _shown: Array[Dictionary] = [] # {label, world, born, drift, kind, target (instance id), amount}
var _spare: Array[Label] = []


func _init() -> void:
	name = "FloatingCombatText"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_random.randomize()


## Shows [param amount] at [param world_point], as [param kind]. A number on the same [param target] (any object; null: none) of the
## same kind within [member merge_seconds] adds to that one instead. Returns its label.
func show_number(world_point: Vector3, amount: float, kind := Kind.DAMAGE, target: Object = null) -> Label:
	var now := _now()
	if target and merge_seconds > 0.0:
		for entry in _shown:
			if entry["target"] == target.get_instance_id() and entry["kind"] == kind and now - float(entry["born"]) < merge_seconds:
				entry["amount"] = float(entry["amount"]) + amount
				entry["born"] = now # a merged number starts its life again, popping as it grows
				entry["world"] = world_point
				(entry["label"] as Label).text = _number_text(entry["amount"], kind)
				return entry["label"]
	var label := _add(world_point, _number_text(amount, kind), kind, target)
	_shown.back()["amount"] = amount
	return label


## Shows [param text] at [param world_point]: "Blocked", "Immune", "+3 XP".
func show_text(world_point: Vector3, text: String, kind := Kind.INFO) -> Label:
	return _add(world_point, text, kind, null)


## How many numbers are on screen.
func shown_count() -> int:
	return _shown.size()


## The numbers on screen, newest last: their text.
func shown_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in _shown:
		out.append((entry["label"] as Label).text)
	return out


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var now := _now()
	for i in range(_shown.size() - 1, -1, -1):
		var entry := _shown[i]
		var age := (now - float(entry["born"])) / lifetime
		var label: Label = entry["label"]
		if age >= 1.0 or camera == null or camera.is_position_behind(entry["world"]):
			if age >= 1.0:
				_retire(i)
			else:
				label.visible = false
			continue
		label.visible = true
		var at := camera.unproject_position(entry["world"])
		# Up fast then slowing (ease out), sideways by its drift, popping big then settling, fading in its last third.
		var eased := 1.0 - pow(1.0 - age, 2.0)
		var size_now := lerpf(pop, 1.0, minf(age * 6.0, 1.0))
		label.scale = Vector2.ONE * size_now
		label.pivot_offset = label.size / 2.0
		label.position = at - label.size / 2.0 + Vector2(float(entry["drift"]) * eased, -rise * eased)
		label.modulate.a = clampf((1.0 - age) * 3.0, 0.0, 1.0)


func _add(world_point: Vector3, text: String, kind: Kind, target: Object) -> Label:
	if _shown.size() >= max_shown:
		_retire(0)
	var label: Label = _spare.pop_back() if not _spare.is_empty() else _new_label()
	label.text = text
	label.theme_type_variation = _variation(kind)
	label.visible = true
	label.reset_size()
	_shown.append({"label": label, "world": world_point, "born": _now(), "drift": _random.randf_range(-drift, drift), "kind": kind,
		"target": target.get_instance_id() if target else 0, "amount": 0.0})
	return label


func _new_label() -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(label)
	return label


func _retire(index: int) -> void:
	var label: Label = _shown[index]["label"]
	_shown.remove_at(index)
	label.visible = false
	_spare.append(label)


static func _variation(kind: Kind) -> StringName:
	return [UISkin.COMBAT_DAMAGE, UISkin.COMBAT_CRITICAL, UISkin.COMBAT_HEAL, UISkin.COMBAT_INFO][kind]


static func _number_text(amount: float, kind: Kind) -> String:
	var whole := roundi(absf(amount))
	match kind:
		Kind.HEAL:
			return "+%d" % whole
		Kind.CRITICAL:
			return "%d!" % whole
		_:
			return str(whole)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
