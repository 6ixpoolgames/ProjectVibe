# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A rich tooltip's content: a title, a body, a list of stats, an icon and a footer, for items, skills and anything plain text can't
## say. Set on any control with [method set_for]; [UIManagerSingleton] shows it after the usual delay, kept on screen.
##
## A control with only [member Control.tooltip_text] keeps Godot's own plain tooltip.
class_name UITooltipData
extends Resource

## The meta key a control's rich tooltip is kept under.
const META := &"ui_tooltip"

## The heading, in [member accent].
@export var title := ""
## The body: BBCode, as a [RichTextLabel] reads it.
@export_multiline var body := ""
## Stats as rows, name to value, in order ("Damage": "12-18").
@export var stats: Dictionary[String, String] = {}
## An icon beside the title. Empty: none.
@export var icon: Texture2D
## A note at the bottom in small, muted text: a hint ("Right-click to use") or flavour.
@export var footer := ""
## The title's colour: a rarity, a school of magic. Transparent: the skin's text colour.
@export var accent := Color.TRANSPARENT


## Gives [param control] this rich tooltip (null removes it). The control needs to take the mouse ([member Control.mouse_filter]
## stop or pass) to be hovered.
static func set_for(control: Control, data: UITooltipData) -> void:
	if data:
		control.set_meta(META, data)
	elif control.has_meta(META):
		control.remove_meta(META)


## The rich tooltip on [param control], or null.
static func of(control: Control) -> UITooltipData:
	return control.get_meta(META) if control and control.has_meta(META) else null


## A tooltip made in code.
static func make(tooltip_title: String, tooltip_body := "", tooltip_stats: Dictionary[String, String] = {}, tooltip_footer := "") -> UITooltipData:
	var data := UITooltipData.new()
	data.title = tooltip_title
	data.body = tooltip_body
	data.stats = tooltip_stats
	data.footer = tooltip_footer
	return data
