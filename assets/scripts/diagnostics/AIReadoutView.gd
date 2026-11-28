# Written by Claude (claude-opus-5-5), 2026-11-28. History: diagnostics/CHANGELOG.md.
## A debug view on F11: a readout above each AI pawn near the camera, for tuning the AI.
##
## F11 shows and hides it in any level, through [DiagnosticsPanels], which makes it the first time. Debug builds only: in a release build
## it does nothing. For the [member max_readouts] AI pawns nearest the camera, within [member radius], whose AI runs on this machine (the
## server or offline), a label over each one reads ([method describe]): its state and running behaviour; its target, how far and how
## aware of it; the other pawns it's most aware of; and the behaviours that score highest now. The text is refreshed every
## [member refresh_seconds]; the labels follow their pawns every frame. Hidden, it costs nothing. Pawn spec 13 #10; step 8a of the
## memory and senses proposal (docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md).
## [br]
## The scores are what a decision sorts by before it asks availability: each candidate's score with modifiers, without jitter. A
## behaviour with a score() of its own shows [code]script[/code], since asking it here would run game code.
class_name AIReadoutView
extends Node3D

## Shown or not; [method set_shown] changes it.
@export var shown := false
## How far from the camera, in metres, a pawn gets a readout.
@export_range(1.0, 500.0, 1.0, "or_greater") var radius := 40.0
## The most readouts at once, nearest the camera first.
@export_range(1, 256, 1) var max_readouts := 24
## Seconds between text refreshes.
@export_range(0.0, 2.0, 0.05) var refresh_seconds := 0.1
## How many memory rows a readout lists, the target first.
@export_range(0, 8, 1) var memory_rows := 3
## How many behaviour scores a readout lists.
@export_range(0, 8, 1) var scores_listed := 3
## How far above the pawn's eyes the readout sits, in metres.
@export var height_above_eyes := 0.7

const IDLE_COLOR := Color(0.95, 0.95, 0.9)
const ALERT_COLOR := Color(1.0, 0.85, 0.35)
const COMBAT_COLOR := Color(1.0, 0.45, 0.4)

var _labels: Array[Label3D] = [] # the pool; the first _used are showing
# The pawn each showing label follows. Untyped: a pawn freed between frames would make a typed read a script error.
var _pawns: Array = []
var _refresh_left := 0.0


func _ready() -> void:
	top_level = true # world positions, wherever it's added
	set_shown(shown)


## Shows or hides it. Debug builds only.
func set_shown(value: bool) -> void:
	shown = value and OS.is_debug_build()
	visible = shown
	set_process(shown)
	_refresh_left = 0.0
	if not shown:
		for label in _labels:
			label.queue_free()
		_labels.clear()
		_pawns.clear()


## The pawns with a readout now, nearest the camera first.
func get_pawns() -> Array[Pawn]:
	var pawns: Array[Pawn] = []
	for pawn: Variant in _pawns:
		if is_instance_valid(pawn):
			pawns.append(pawn)
	return pawns


## The text a pawn's readout shows now. Empty for a pawn whose AI doesn't run here.
func describe(pawn: Pawn) -> String:
	if not is_instance_valid(pawn) or pawn.ai == null or not pawn.runs_ai_here():
		return ""
	var ai := pawn.ai
	if pawn.is_dead():
		return "dead"
	var lines := PackedStringArray()
	var running := ai.behaviour_manager.get_running_behaviour() if ai.behaviour_manager else null
	lines.append("%s · %s" % [ai.current_state_name(), String(running.name) if running else "-"])
	lines.append_array(_memory_lines(pawn))
	var scores := _score_line(pawn)
	if scores != "":
		lines.append(scores)
	return "\n".join(lines)


func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = refresh_seconds
		_choose_pawns()
		for i in _pawns.size():
			var pawn: Pawn = _pawns[i] # all alive: just chosen
			_labels[i].text = describe(pawn)
			var state := pawn.ai.current_state_name()
			_labels[i].modulate = COMBAT_COLOR if state == &"Combat" else (ALERT_COLOR if state == &"Alert" else IDLE_COLOR)
	for i in _pawns.size():
		if is_instance_valid(_pawns[i]):
			var pawn: Pawn = _pawns[i]
			_labels[i].global_position = pawn.global_position + Vector3.UP * (pawn.eye_height + height_above_eyes)
		else:
			_labels[i].visible = false # freed since the last refresh; the next one drops it


# The nearest AI pawns that run here, within the radius of the camera, and a label for each.
func _choose_pawns() -> void:
	_pawns.clear()
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	if camera:
		var from := camera.global_position
		var limit := radius * radius
		var found: Array = [] # [distance squared, entity number, pawn]
		for node in get_tree().get_nodes_in_group(Pawn.GROUP):
			var pawn := node as Pawn
			if pawn == null or pawn.ai == null or not pawn.runs_ai_here():
				continue
			var distance := from.distance_squared_to(pawn.global_position)
			if distance <= limit:
				found.append([distance, pawn.entity_number(), pawn])
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		for i in mini(found.size(), max_readouts):
			_pawns.append(found[i][2])
	while _labels.size() < _pawns.size():
		_labels.append(_make_label())
	for i in _labels.size():
		_labels[i].visible = i < _pawns.size()


func _make_label() -> Label3D:
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true # seen through walls, as a debug view should be
	label.fixed_size = true # readable at any distance
	label.pixel_size = 0.0008
	label.font_size = 18
	label.outline_size = 6
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM # grows upwards from above the head
	label.render_priority = 10
	label.outline_render_priority = 9
	add_child(label)
	return label


# The target's row first, then the rows it's most aware of: name, distance, awareness, C when certain, threat when any.
func _memory_lines(pawn: Pawn) -> PackedStringArray:
	var lines := PackedStringArray()
	var memory := pawn.ai.memory
	if memory == null or memory_rows <= 0:
		return lines
	var tick := pawn.ai.current_tick
	var target_index := memory.find(pawn.ai.current_target) if pawn.ai.has_target() else -1
	var rows: Array = [] # [awareness, entity number, index]
	for index in memory.entry_count():
		if index == target_index:
			continue
		var entity := memory.entity_at(index)
		rows.append([memory.awareness_at(index, tick), EntityNumber.of(entity) if is_instance_valid(entity) else 0, index])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	if target_index >= 0:
		lines.append("> " + _row_text(pawn, target_index, tick))
	for i in mini(rows.size(), memory_rows - lines.size()):
		lines.append("  " + _row_text(pawn, rows[i][2], tick))
	return lines


func _row_text(pawn: Pawn, index: int, tick: int) -> String:
	var memory := pawn.ai.memory
	var entity := memory.entity_at(index)
	var name_text := String(entity.name) if is_instance_valid(entity) else "gone"
	var distance := pawn.global_position.distance_to(memory.last_known_position_at(index))
	var threat := memory.threat_at(index)
	return "%s %.1f m %d%%%s%s" % [name_text, distance, int(memory.awareness_at(index, tick) * 100.0),
		" C" if memory.is_certain_at(index) else "", " t%.1f" % threat if threat > 0.0 else ""]


# The candidates' scores now, highest first, the running one marked with *: the hard rules a decision checks first (tags, blocked,
# cooling down, needs a target), then each one's score with modifiers.
func _score_line(pawn: Pawn) -> String:
	var manager := pawn.ai.behaviour_manager
	if manager == null or scores_listed <= 0:
		return ""
	var tick := pawn.ai.current_tick
	var owned := pawn.owned_tags.get_words() if pawn.owned_tags else PackedInt64Array()
	var running := manager.get_running_behaviour()
	var scored: Array = [] # [score, name, text]
	for behaviour in manager.get_behaviours():
		if not behaviour.passes_requirements(owned) or behaviour.decision_blocked:
			continue
		if behaviour != running and behaviour.is_cooling_down(tick):
			continue
		if behaviour.settings.needs_target and not pawn.ai.has_target():
			continue
		var mark := "*" if behaviour == running else ""
		if behaviour.scripted_score:
			scored.append([INF, String(behaviour.name), "%s%s script" % [behaviour.name, mark]])
		else:
			var score := behaviour.current_score(behaviour.settings.base_score)
			scored.append([score, String(behaviour.name), "%s%s %.2f" % [behaviour.name, mark, score]])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var parts := PackedStringArray()
	for i in mini(scored.size(), scores_listed):
		parts.append(scored[i][2])
	return " · ".join(parts)
