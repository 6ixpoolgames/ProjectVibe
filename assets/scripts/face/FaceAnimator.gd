# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## Shows a [FaceSet] on a head and animates it: mood, reactions, blinking, talking and gaze.
##
## Put it beside a head's mesh. It gives the mesh the face shader, and each frame works out one shape per part from, in rising
## priority: the [member mood], a reaction ([method play_expression], for a time), a blink (eyes only), and talking (mouth only).
## The irises follow [member gaze]. Cosmetic only: nothing here is sent or rolled back. Everything is worked out from the tick, so
## every client and a replay show the same face at the same tick.
## [br]It needs no pawn: a bare head for a portrait or a cutscene works the same way.
## [br]Design: docs/art/SHADER_FACE_V2_PROPOSAL.md.
class_name FaceAnimator
extends Node

const FACE_SHADER := preload("res://assets/shaders/face/face.gdshader")
const OUTLINE_SHADER := preload("res://assets/shaders/face/face_outline.gdshader")

## The head's mesh. Its second UV map follows the face layout; its vertex colours hold the face data (the base head's export).
@export var mesh: MeshInstance3D
## Which of the mesh's surfaces is the face.
@export var surface := 0
## The drawn face.
@export var face_set: FaceSet
@export_group("Head")
## The head's own face shadow map (red: light from her left, green: from her right).
@export var shadow_map: Texture2D
## The nose tip's place in the face layout on this head: where the drawn nose shadow sits.
@export var nose_tip := Vector2(0.5, 0.491)
## How strong the shader's drawn nose shadow is (a wedge beside the nose, away from the light). 0 for a head or set that has its own.
@export_range(0.0, 1.0) var nose_shadow := 1.0
## On for a head with a sculpted nose: nothing of the nose is drawn (no line, no drawn shadow, no mark under the tip), and
## the nose takes the real light instead. The head's export marks the nose in the vertex colours' green, as it does ears.
@export var nose_from_mesh := false
## On: a small shadow mark under the nose tip as well. Off for a set that draws the nostrils.
@export var nose_under_mark := true
## The head's normal map for its ears.
@export var ear_normal_map: Texture2D
## The skeleton and bone the head follows, for which way the face points. With none, the mesh's own facing is used.
@export var skeleton: Skeleton3D
@export var head_bone: StringName
## On: the head gets its outline.
@export var outline := true
## How the drawn parts are placed as the head turns away from the camera. Hybrid and billboard are prototypes being compared:
## hybrid turns each part's projection part of the way toward the camera and brings in side shapes in profile; billboard faces
## every part to the camera and changes drawn view by bands of angle.
@export_enum("On the surface", "Hybrid (prototype)", "Billboard (prototype)") var view_mode := 0
@export_group("Face")
## The expression shown when nothing else is.
@export var mood: StringName = &"neutral"
## Where the eyes look: x from -1 (the viewer's left) to 1, y from -1 (up) to 1.
@export var gaze := Vector2.ZERO
## How far the irises move at full gaze, in iris radii: sideways, up and down.
@export var gaze_reach := Vector2(0.55, 0.3)
## Pupil and iris size, 1 as drawn.
@export_range(0.5, 1.5, 0.01) var iris_scale := 1.0
## On: the mouth cycles through the set's talking shapes.
@export var talking := false
## How long each talking shape shows, in ticks at 60 a second.
@export_range(1, 60) var talk_step_ticks := 5
@export_group("Squash and stretch")
## How strongly the head's jaw and brows follow the drawn face: 0 off, 1 as the set says. The head needs the blend shapes
## [code]jaw_open, jaw_squash, brow_up_l, brow_up_r, brow_down_l, brow_down_r[/code] (l is the viewer's left); one it hasn't got is skipped.
@export_range(0.0, 2.0, 0.01) var stretch := 1.0
## How far a change overshoots before it settles, as a part of the change.
@export_range(0.0, 1.0, 0.01) var stretch_overshoot := 0.25
## How long a change takes to settle, in ticks at 60 a second.
@export_range(1, 30) var stretch_settle_ticks := 8
@export_group("Blink")
@export var blinks := true
## One blink falls somewhere in every stretch of this many ticks (at 60 a second): 240 is a blink every 4 seconds on average.
@export_range(30, 1200) var blink_every_ticks := 240
## How long each of the blink's shapes shows, in ticks at 60 a second.
@export_range(1, 30) var blink_step_ticks := 3
## Tells this face's blinks apart from other faces'. A pawn's entity id is a good value.
@export var blink_seed := 0

var _reaction: StringName = &""
var _reaction_ends_at := 0 # the tick the reaction stops showing
# Mouth shapes a voice asked for: [first tick, the tick it ends, shape], oldest first.
var _syllables: Array[Array] = []
var _material: ShaderMaterial
var _built_for: FaceSet


func _ready() -> void:
	_build()


func _process(_delta: float) -> void:
	if mesh == null or face_set == null:
		return
	if _built_for != face_set or _material == null:
		_build()
	_show(shapes_at(TickDriver.tick))
	_show_stretch(stretch_at(TickDriver.tick))
	var facing := _head_basis()
	mesh.set_instance_shader_parameter(&"head_forward", facing.z.normalized())
	mesh.set_instance_shader_parameter(&"head_left", facing.x.normalized())
	_material.set_shader_parameter(&"view_mode", view_mode)


## Shows an expression over the mood for a number of ticks (at 60 a second): a wince when hit, a shout with an attack.
func play_expression(expression: StringName, ticks: int) -> void:
	_reaction = expression
	_reaction_ends_at = TickDriver.tick + TickDriver.ticks_at_rate(ticks)


## Ends a reaction early.
func clear_expression() -> void:
	_reaction = &""
	_reaction_ends_at = 0


## Opens the mouth to [param shape] for one syllable of a voice: from [param in_ticks] ticks from now, for [param for_ticks]
## (match ticks; [method TickDriver.seconds_to_ticks]). Shows over the mood, a reaction and the talking flap. A dialogue voice calls
## this through [FaceDialogueLink].
func open_mouth(shape: StringName, in_ticks: int, for_ticks: int) -> void:
	var from := TickDriver.tick + maxi(in_ticks, 0)
	while not _syllables.is_empty() and int(_syllables[0][1]) <= TickDriver.tick:
		_syllables.pop_front()
	_syllables.append([from, from + maxi(for_ticks, 1), shape])


## Drops every mouth shape [method open_mouth] has queued: the voice stopped.
func close_mouth() -> void:
	_syllables.clear()


## The face at a tick: [code]eye_l, eye_r, brow_l, brow_r, mouth[/code] (shape names) and [code]brow_l_move, brow_r_move[/code].
func shapes_at(tick: int) -> Dictionary:
	var expression := _reaction if _reaction != &"" and tick < _reaction_ends_at else mood
	var shown := face_set.get_expression(expression).duplicate()
	for key: StringName in [&"eye_l", &"eye_r"]:
		if not shown.has(key):
			shown[key] = StringName(face_set.eye_shapes[0]) if not face_set.eye_shapes.is_empty() else &""
	for key: StringName in [&"brow_l", &"brow_r"]:
		if not shown.has(key):
			shown[key] = StringName(face_set.brow_shapes[0]) if not face_set.brow_shapes.is_empty() else &""
	if not shown.has(&"mouth"):
		shown[&"mouth"] = StringName(face_set.mouth_shapes[0]) if not face_set.mouth_shapes.is_empty() else &""
	var blink := blink_shape_at(tick)
	if blink != &"":
		for key: StringName in [&"eye_l", &"eye_r"]:
			if not face_set.is_shut(shown[key]):
				shown[key] = blink
	if talking and not face_set.talk_shapes.is_empty():
		var step := maxi(1, TickDriver.ticks_at_rate(talk_step_ticks))
		@warning_ignore("integer_division")
		shown[&"mouth"] = StringName(face_set.talk_shapes[posmod(tick / step, face_set.talk_shapes.size())])
	for syllable in _syllables:
		if tick >= int(syllable[0]) and tick < int(syllable[1]):
			shown[&"mouth"] = syllable[2]
	return shown


## The eye shape a blink shows at a tick, or empty when no blink is on. Each stretch of [member blink_every_ticks] holds one blink,
## placed by the stretch's number and [member blink_seed], so the answer depends on the tick alone.
func blink_shape_at(tick: int) -> StringName:
	if not blinks or face_set == null or face_set.blink_shapes.is_empty() or tick < 0:
		return &""
	var stretch := maxi(2, TickDriver.ticks_at_rate(blink_every_ticks))
	var step := maxi(1, TickDriver.ticks_at_rate(blink_step_ticks))
	var length := step * face_set.blink_shapes.size()
	if length >= stretch:
		return &""
	@warning_ignore("integer_division")
	var number := tick / stretch
	var start := number * stretch + posmod(hash(Vector2i(blink_seed, number)), stretch - length)
	if tick < start or tick >= start + length:
		return &""
	@warning_ignore("integer_division")
	return StringName(face_set.blink_shapes[(tick - start) / step])


## Where the face's shapes put the jaw and the brows at a tick, before any easing: x the jaw (1 open, -1 squashed), y and z the
## left and right brows (1 raised, -1 lowered).
func stretch_targets_at(tick: int) -> Vector3:
	var shown := shapes_at(tick)
	return Vector3(
		face_set.jaw_by_mouth.get(shown[&"mouth"], 0.0),
		face_set.brow_by_shape.get(shown[&"brow_l"], face_set.brow_by_shape.get(shown[&"eye_l"], 0.0)),
		face_set.brow_by_shape.get(shown[&"brow_r"], face_set.brow_by_shape.get(shown[&"eye_r"], 0.0)))


## The jaw and brows at a tick (as [method stretch_targets_at]), eased: each change of shape in the last
## [member stretch_settle_ticks] is on its way to its new place, overshooting it by [member stretch_overshoot] before settling.
## Worked out from the tick alone, like the rest of the face.
func stretch_at(tick: int) -> Vector3:
	var settle := maxi(1, TickDriver.ticks_at_rate(stretch_settle_ticks))
	var newer := stretch_targets_at(tick)
	var eased := Vector3.ZERO
	for ago in settle:
		var older := stretch_targets_at(tick - ago - 1)
		if newer != older:
			var along := float(ago + 1) / settle
			eased += (newer - older) * (1.0 - pow(1.0 - along, 3.0) + stretch_overshoot * sin(PI * along))
		newer = older
	return newer + eased


func _show_stretch(amounts: Vector3) -> void:
	amounts *= stretch
	for shape: Array in [[&"jaw_open", amounts.x], [&"jaw_squash", -amounts.x], [&"brow_up_l", amounts.y], [&"brow_down_l", -amounts.y],
			[&"brow_up_r", amounts.z], [&"brow_down_r", -amounts.z]]:
		var index := mesh.find_blend_shape_by_name(shape[0])
		if index >= 0:
			mesh.set_blend_shape_value(index, maxf(shape[1], 0.0))


func _show(shown: Dictionary) -> void:
	mesh.set_instance_shader_parameter(&"shape_indices", Vector4(
		face_set.eye_index(shown[&"eye_l"]), face_set.eye_index(shown[&"eye_r"]),
		face_set.brow_index(shown[&"brow_l"]), face_set.brow_index(shown[&"brow_r"])))
	mesh.set_instance_shader_parameter(&"mouth_index", float(face_set.mouth_index(shown[&"mouth"])))
	mesh.set_instance_shader_parameter(&"brow_l_move", shown.get(&"brow_l_move", Vector3.ZERO))
	mesh.set_instance_shader_parameter(&"brow_r_move", shown.get(&"brow_r_move", Vector3.ZERO))
	var look := gaze.limit_length(1.0) * gaze_reach * face_set.iris_radius
	mesh.set_instance_shader_parameter(&"gaze", Vector4(look.x, look.y, look.x, look.y))
	mesh.set_instance_shader_parameter(&"iris_scale", iris_scale)
	mesh.set_instance_shader_parameter(&"side_layers", Vector3(
		1.0 if face_set.is_shut(shown[&"eye_l"]) else 0.0, 1.0 if face_set.is_shut(shown[&"eye_r"]) else 0.0,
		3.0 if face_set.open_mouth_shapes.has(shown[&"mouth"]) else 2.0))


## The head's facing in the world: z is forward (the model faces +Z, glTF's convention), x is her left.
func _head_basis() -> Basis:
	if skeleton != null and head_bone != &"":
		var bone := skeleton.find_bone(head_bone)
		if bone >= 0:
			# A bone's own axes point along the bone, not along the face: its turn since the rest pose is what moves the face.
			return skeleton.global_basis * skeleton.get_bone_global_pose(bone).basis * skeleton.get_bone_global_rest(bone).basis.inverse()
	return mesh.global_basis


func _build() -> void:
	if mesh == null or face_set == null:
		return
	_material = ShaderMaterial.new()
	# REFACTOR: the face shader smooths the nose's computed shadows away (nose_calm); a painted shadow mask replaces that.
	_material.shader = FACE_SHADER
	for layer: StringName in [&"eye_white", &"eye_line", &"brow", &"mouth", &"iris", &"catchlight"]:
		_material.set_shader_parameter(layer, face_set.get(layer))
	for box: StringName in [&"eye_l_box", &"eye_r_box", &"brow_l_box", &"brow_r_box", &"mouth_box"]:
		var rect: Rect2 = face_set.get(box)
		_material.set_shader_parameter(box, Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	_material.set_shader_parameter(&"iris_l_centre", face_set.iris_l_centre)
	_material.set_shader_parameter(&"iris_r_centre", face_set.iris_r_centre)
	_material.set_shader_parameter(&"iris_size", face_set.iris_size)
	_material.set_shader_parameter(&"eye_shape_count", float(face_set.eye_shapes.size()))
	_material.set_shader_parameter(&"brow_shape_count", float(face_set.brow_shapes.size()))
	_material.set_shader_parameter(&"skin_colour", face_set.skin_colour)
	_material.set_shader_parameter(&"skin_shadow_colour", face_set.skin_shadow_colour)
	_material.set_shader_parameter(&"line_colour", face_set.line_colour)
	_material.set_shader_parameter(&"shadow_map", shadow_map)
	_material.set_shader_parameter(&"use_shadow_map", 1.0 if shadow_map != null else 0.0)
	_material.set_shader_parameter(&"nose_tip", nose_tip)
	_material.set_shader_parameter(&"nose_shadow", nose_shadow)
	if not nose_under_mark or nose_from_mesh:
		_material.set_shader_parameter(&"nose_under", Vector3(0.0001, 0.0001, 0.0))
	if nose_from_mesh:
		_material.set_shader_parameter(&"nose_shadow", 0.0)
		_material.set_shader_parameter(&"nose_line_at", 2.0)
		_material.set_shader_parameter(&"nose_calm_reach", 0.0001) # nothing round the nose is kept from the real light
	_material.set_shader_parameter(&"nose_zone", Vector4(nose_tip.x, nose_tip.y - 0.032, 0.078, 0.073))
	_material.set_shader_parameter(&"ear_normal_map", ear_normal_map)
	var eyes := Vector4(face_set.eye_scale, face_set.eye_scale, face_set.eye_offset.x, face_set.eye_offset.y)
	mesh.set_instance_shader_parameter(&"eye_l_place", Vector4(eyes.x, eyes.y, -eyes.z, eyes.w))
	mesh.set_instance_shader_parameter(&"eye_r_place", eyes)
	mesh.set_instance_shader_parameter(&"mouth_place", Vector4(face_set.mouth_scale, face_set.mouth_scale, face_set.mouth_offset.x, face_set.mouth_offset.y))
	_material.set_shader_parameter(&"side_parts", face_set.side_parts)
	_material.set_shader_parameter(&"has_side", 1.0 if face_set.side_parts != null else 0.0)
	_place_anchors()
	if outline:
		var hull := ShaderMaterial.new()
		hull.shader = OUTLINE_SHADER
		hull.set_shader_parameter(&"colour", face_set.line_colour)
		_material.next_pass = hull
	mesh.set_surface_override_material(surface, _material)
	_built_for = face_set


# Finds where the eyes and the mouth sit on the head, from the mesh's face layout (its second UV map), for the views that
# place parts by their spot on the head. The layout is a front projection, so the back of the head has the same layout
# places: of the triangles that cover a place, the one furthest forward is taken (the model faces +Z).
# REFACTOR: these anchors are in the mesh's rest space, so on a skinned head they don't follow the head bone yet.
func _place_anchors() -> void:
	var arrays := mesh.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var layout = arrays[Mesh.ARRAY_TEX_UV2]
	if layout == null or (layout as PackedVector2Array).size() != points.size():
		return
	var places: PackedVector2Array = layout
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(points.size()))
	var wanted: Array[Vector2] = [
		face_set.iris_l_centre + Vector2(-face_set.eye_offset.x, face_set.eye_offset.y),
		face_set.iris_r_centre + face_set.eye_offset,
		face_set.mouth_box.get_center() + face_set.mouth_offset]
	var found: Array[Vector3] = []
	for place in wanted:
		var best := Vector3(0.0, 0.0, -INF)
		for i in range(0, corners.size() - 2, 3):
			var a := places[corners[i]]
			var b := places[corners[i + 1]]
			var c := places[corners[i + 2]]
			var area := (b - a).cross(c - a)
			if is_zero_approx(area):
				continue
			# Where the place is in the triangle, as a share of each corner: all three from 0 to 1 means inside.
			var share_b := (place - a).cross(c - a) / area
			var share_c := (b - a).cross(place - a) / area
			if share_b < 0.0 or share_c < 0.0 or share_b + share_c > 1.0:
				continue
			var at := points[corners[i]] * (1.0 - share_b - share_c) + points[corners[i + 1]] * share_b + points[corners[i + 2]] * share_c
			if at.z > best.z:
				best = at
		if best.z == -INF:
			return # the layout doesn't cover the place: the head isn't set up for a face
		found.append(best)
	_material.set_shader_parameter(&"layout_per_metre", (wanted[1].x - wanted[0].x) / (found[1].x - found[0].x))
	# The head's middle, for a head lit without a shadow map: behind the eyes.
	_material.set_shader_parameter(&"head_centre", (found[0] + found[1]) * 0.5 - Vector3(0.0, 0.0, 0.085))
	_material.set_shader_parameter(&"eye_l_anchor", found[0])
	_material.set_shader_parameter(&"eye_r_anchor", found[1])
	_material.set_shader_parameter(&"mouth_anchor", found[2])
