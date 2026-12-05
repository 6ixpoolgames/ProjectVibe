# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## A character's drawn face as layers: every shape of the eyes, brows and mouth, the irises, and the expressions built from them.
##
## Made by tools/face/build_face_set.py from an artist's layered set (docs/art/FACE_SET_V2_GUIDE.md); a [FaceAnimator] shows it on a
## head through the face shader. Each layer is a texture array (an imported image, cut into slices) holding one shape per layer; for the parts that have two sides, the
## left side's shapes come first, then the right's. Sides are as drawn: left is the viewer's left, the character's right.
## [br]An expression is a row naming one shape per part, so parts change apart from each other: a blink swaps the eyes only.
class_name FaceSet
extends Resource

## The set's name (the character it was drawn for).
@export var set_name: StringName
@export_group("Layers")
## The eye openings filled in: the whites. An opening's outline is where the iris shows.
@export var eye_white: TextureLayered
## Lashes, lid lines and creases.
@export var eye_line: TextureLayered
@export var brow: TextureLayered
@export var mouth: TextureLayered
## The whole iris and pupil: layer 0 the left eye's, layer 1 the right's.
@export var iris: TextureLayered
## The eyes' highlights, in place for a forward gaze: layer 0 the left eye's, layer 1 the right's.
@export var catchlight: TextureLayered
## Prototype: the face from the side, for the views where the front shapes no longer read. Layers: eye open, eye shut, mouth closed,
## mouth open, each drawn as seen from the character's left with its part's place at the image's middle.
@export var side_parts: TextureLayered
@export_group("Shapes")
## The eye shapes, in the arrays' order.
@export var eye_shapes: PackedStringArray
@export var brow_shapes: PackedStringArray
@export var mouth_shapes: PackedStringArray
## Eye shapes with no opening (shut eyes): a blink leaves them alone.
@export var shut_eye_shapes: PackedStringArray = ["closed", "happy_closed", "squeeze"]
## The eye shapes a blink steps through, after and before the shape that was showing.
@export var blink_shapes: PackedStringArray = ["half", "closed", "half"]
## The mouth shapes talking cycles through (the prototype's flap).
@export var talk_shapes: PackedStringArray = ["closed", "small_o", "shout", "small_o"]
## Mouth shapes that count as open when only an open and a closed mouth are drawn (the side view).
@export var open_mouth_shapes: PackedStringArray = ["laugh", "small_o", "shout", "hurt"]
@export_group("Placement")
## The eyes' (and brows') size on this head, 1 as drawn, each about its own iris.
@export var eye_scale := 1.0
## The eyes moved from the layout's places, in layout units: x apart, y down.
@export var eye_offset := Vector2.ZERO
## The mouth's size, 1 as drawn, about its box's middle.
@export var mouth_scale := 1.0
## The mouth moved, in layout units: x to the viewer's right, y down.
@export var mouth_offset := Vector2.ZERO
@export_group("Squash and stretch")
## How far each mouth shape opens the head's jaw (up to 1) or squashes it (down to -1). Shapes not listed leave the jaw at rest.
@export var jaw_by_mouth: Dictionary[StringName, float] = {}
## How far a shape raises (up to 1) or lowers (down to -1) the skin under its brow. Looked up by the brow's shape, then by the
## eye's (for a set whose eyes are drawn with their brows).
@export var brow_by_shape: Dictionary[StringName, float] = {}
@export_group("Layout")
## Where each part sits in the face layout (0 to 1, origin top left), which the head's second UV map follows.
@export var eye_l_box: Rect2
@export var eye_r_box: Rect2
@export var brow_l_box: Rect2
@export var brow_r_box: Rect2
@export var mouth_box: Rect2
## The irises' places for a forward gaze, in the layout.
@export var iris_l_centre: Vector2
@export var iris_r_centre: Vector2
## The iris image's width in the layout.
@export var iris_size := 0.25
## The drawn iris's radius in the layout.
@export var iris_radius := 0.0576
@export_group("Colours")
@export var skin_colour := Color(0.969, 0.882, 0.847)
@export var skin_shadow_colour := Color(0.851, 0.69, 0.659)
@export var line_colour := Color(0.165, 0.078, 0.078)
@export_group("Expressions")
## Expression name -> its parts: [code]eye_l, eye_r, brow_l, brow_r, mouth[/code] (shape names), and optionally
## [code]brow_l_move, brow_r_move[/code] (Vector3: slide x, slide y in layout units, tilt in radians).
@export var expressions: Dictionary[StringName, Dictionary] = {}


## An expression's parts, or the neutral face's if the set hasn't got it. A set with no expressions gives each part's first shape.
func get_expression(expression: StringName) -> Dictionary:
	if expressions.has(expression):
		return expressions[expression]
	if expressions.has(&"neutral"):
		return expressions[&"neutral"]
	return {}


## Where a shape is in its list, or 0 (the first shape) if the set hasn't got it.
func eye_index(shape: StringName) -> int:
	return maxi(0, eye_shapes.find(shape))


func brow_index(shape: StringName) -> int:
	return maxi(0, brow_shapes.find(shape))


func mouth_index(shape: StringName) -> int:
	return maxi(0, mouth_shapes.find(shape))


## True if an eye shape is shut (no opening to blink).
func is_shut(eye_shape: StringName) -> bool:
	return shut_eye_shapes.has(eye_shape)
