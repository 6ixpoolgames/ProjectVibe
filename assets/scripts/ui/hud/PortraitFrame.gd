# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## A character's portrait in a frame: the portrait clipped to a mask (the frame's opening), the frame drawn over it. The frame and mask
## are the skin's ([member UISkin.portrait_frame], [member UISkin.portrait_mask]) unless set here; without a mask the portrait is
## clipped to the whole square. Keeps its square shape at any size. [member round] clips it to a circle instead, ringed in the skin's
## accent unless a frame is set.
## [codeblock]
## var portrait := PortraitFrame.new()
## portrait.portrait = load("res://.../briar.png")
## portrait.custom_minimum_size = Vector2(96, 96)
## [/codeblock]
class_name PortraitFrame
extends Control

## The character's picture.
@export var portrait: Texture2D:
	set(value):
		portrait = value
		_refresh()
## The frame drawn over it. Empty: the skin's.
@export var frame: Texture2D:
	set(value):
		frame = value
		_refresh()
## Where the portrait shows (its alpha). Empty: the skin's.
@export var mask: Texture2D:
	set(value):
		mask = value
		_refresh()
## Clips the portrait to a circle, and rings it in the skin's accent when no [member frame] is set (the skin's square frame isn't
## used).
@export var round := false:
	set(value):
		round = value
		_refresh()
## The ring's width, in pixels ([member round]).
@export_range(0.0, 12.0, 0.5) var ring_width := 3.0:
	set(value):
		ring_width = value
		_refresh()

const _MASK_SHADER := """
shader_type canvas_item;
uniform sampler2D mask_texture : filter_linear;
uniform bool use_mask = false;
uniform bool round = false;
void fragment() {
	vec4 picture = texture(TEXTURE, UV);
	float shown = use_mask ? texture(mask_texture, UV).a : 1.0;
	if (round) {
		float edge = fwidth(UV.x) * 1.5;
		shown *= 1.0 - smoothstep(0.5 - edge, 0.5, distance(UV, vec2(0.5)));
	}
	COLOR = vec4(picture.rgb, picture.a * shown) * COLOR;
}
"""

static var _shader: Shader = null

var _picture: TextureRect
var _frame_rect: TextureRect
var _ring: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(96, 96)
	_picture = _layer()
	if _shader == null:
		_shader = Shader.new()
		_shader.code = _MASK_SHADER
	var material := ShaderMaterial.new()
	material.shader = _shader
	_picture.material = material
	_frame_rect = _layer()
	_ring = Control.new()
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring.draw.connect(_draw_ring)
	add_child(_ring)


func _ready() -> void:
	_refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_refresh()


func _layer() -> TextureRect:
	var layer := TextureRect.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(layer)
	return layer


func _refresh() -> void:
	if _picture == null:
		return
	var skin: UISkin = UIManager.preset.skin_in_use() if is_inside_tree() else null
	var shown_mask: Texture2D = mask if mask else (skin.portrait_mask if skin and not round else null)
	_picture.texture = portrait
	(_picture.material as ShaderMaterial).set_shader_parameter(&"mask_texture", shown_mask)
	(_picture.material as ShaderMaterial).set_shader_parameter(&"use_mask", shown_mask != null)
	(_picture.material as ShaderMaterial).set_shader_parameter(&"round", round)
	_frame_rect.texture = frame if frame else (skin.portrait_frame if skin and not round else null)
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if round else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ring.queue_redraw()


# The ring round a round portrait with no frame of its own: a dark line under the accent, so it reads on any picture.
func _draw_ring() -> void:
	if not round or frame or ring_width <= 0.0:
		return
	var skin: UISkin = UIManager.preset.skin_in_use() if is_inside_tree() else null
	var accent := skin.accent_color if skin else Color(0.86, 0.68, 0.36)
	var side := minf(size.x, size.y)
	var centre := size / 2.0
	_ring.draw_arc(centre, side / 2.0 - ring_width / 2.0, 0.0, TAU, 64, Color(0, 0, 0, 0.6), ring_width + 2.0, true)
	_ring.draw_arc(centre, side / 2.0 - ring_width / 2.0, 0.0, TAU, 64, accent, ring_width, true)
