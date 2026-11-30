# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A bar for health, mana, stamina or progress: a fill, a trail that shows what was just lost and then catches up, a colour change when
## low, and an optional readout ("96 / 120"). Set [member value] and [member max_value]; the drawing follows. Its frame and readout
## are the skin's; its colours are its own settings, as a game picks them per bar.
class_name StatBar
extends Control

## The bar's value now.
@export var value := 100.0:
	set(new_value):
		var clamped := clampf(new_value, 0.0, max_value)
		# A loss leaves a trail to show it; a gain moves the trail with the fill.
		if clamped >= _trail:
			_trail = clamped
		value = clamped
		_trail_hold_until = _clock + trail_hold
		_update_readout()
		queue_redraw()
## Its most.
@export var max_value := 100.0:
	set(new_max):
		max_value = maxf(new_max, 0.001)
		value = value
## The fill's colour.
@export var fill_color := Color(0.82, 0.25, 0.25)
## The fill's colour at or below [member low_share] of the most.
@export var low_color := Color(1.0, 0.55, 0.15)
## Below this share of the most, the fill turns [member low_color]. 0: never.
@export_range(0.0, 1.0, 0.01) var low_share := 0.25
## The trail's colour: what was just lost.
@export var trail_color := Color(1.0, 0.92, 0.75, 0.7)
## How long the trail waits before catching up, in seconds.
@export var trail_hold := 0.35
## How fast it catches up, in shares of the bar a second.
@export var trail_speed := 1.5
## Shows "value / max" over the bar.
@export var show_readout := true:
	set(on):
		show_readout = on
		if _readout:
			_readout.visible = on

var _trail := 100.0
var _trail_hold_until := 0.0
var _clock := 0.0
var _readout: Label


func _init() -> void:
	custom_minimum_size = Vector2(200, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout = Label.new()
	_readout.theme_type_variation = UISkin.SMALL
	_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_readout.set_anchors_preset(Control.PRESET_FULL_RECT)
	_readout.add_theme_constant_override(&"outline_size", 4)
	_readout.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	_readout.add_theme_color_override(&"font_color", Color.WHITE)
	add_child(_readout)
	_update_readout()


func _ready() -> void:
	snap()


## Moves the trail to the value at once: no loss shown. Done as it enters the screen, so values set before then show no trail; call it
## after a jump that isn't a loss (a respawn, a new target).
func snap() -> void:
	_trail = value
	queue_redraw()


## The trail's value: where the bar was before the latest loss, catching up.
func trail() -> float:
	return _trail


## The colour the fill is drawn in now.
func current_fill_color() -> Color:
	return low_color if low_share > 0.0 and value <= max_value * low_share else fill_color


## Moves time on by [param seconds]: what each frame does. The trail catches up once its wait is over.
func advance(seconds: float) -> void:
	_clock += seconds
	if _trail > value and _clock >= _trail_hold_until:
		_trail = maxf(value, _trail - trail_speed * max_value * seconds)
		queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func _draw() -> void:
	var skin := UIManager.preset.skin_in_use()
	var area := Rect2(Vector2.ZERO, size)
	draw_rect(area, skin.slot_color)
	var inner := area.grow(-1.0)
	var share := value / max_value
	var trail_share := _trail / max_value
	if trail_share > share:
		draw_rect(Rect2(inner.position + Vector2(inner.size.x * share, 0), Vector2(inner.size.x * (trail_share - share), inner.size.y)), trail_color)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * share, inner.size.y)), current_fill_color())
	draw_rect(area, skin.border_color, false, 1.0)


func _update_readout() -> void:
	if _readout:
		_readout.text = "%d / %d" % [roundi(value), roundi(max_value)]
