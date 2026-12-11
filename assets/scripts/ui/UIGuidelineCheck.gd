# Written by Claude (claude-sonnet-5-5), 2026-12-08. History: ui/CHANGELOG.md.
## Checks a skin and a laid-out screen against the UI design guidelines (docs/ui/UI_DESIGN_GUIDELINES.md).
##
## Each guideline has an ID: core ones (F1 and so on) most often decide whether a screen can be read and used; defaults (R1 and so
## on) are house habits. They're guidelines, so these are notes to look at, not failures. Each check returns the notes, as
## dictionaries with the keys [code]rule[/code], [code]tier[/code] ("core" or "default"), [code]what[/code] (the thing, in plain words), [code]value[/code],
## [code]limit[/code] and [code]message[/code]. Sizes are in pixels at 1280x720.
class_name UIGuidelineCheck
extends RefCounted

## Text against the background it sits on (panels, buttons): the least WCAG 2 contrast ratio. Rule F1.
const MIN_TEXT_CONTRAST := 4.5
## The focused button's highlight against the button at rest: the least contrast ratio. Rule F2. The house line, softer than
## WCAG's 3:1, so a skin's focus can be a soft glow in its own colours and still be plainly seen.
const MIN_FOCUS_CONTRAST := 1.5
## The smallest font size any text may have, in pixels. Rule F3.
const MIN_FONT_SIZE := 12
## Muted (secondary) text against the panel: the least contrast ratio. Rule F9.
const MIN_MUTED_CONTRAST_CORE := 3.0
## The smallest body text size the house default accepts, in pixels. Rule R1.
const MIN_BODY_SIZE := 18
## Muted text against the panel: the contrast ratio the house default asks for. Rule R2.
const MIN_MUTED_CONTRAST := 4.5
## The least height of a focusable button, in pixels. Rule R3.
const MIN_BUTTON_HEIGHT := 32.0
## The most primary buttons visible on one screen. Rule R4.
const MAX_PRIMARY_BUTTONS := 1

# How many pixels across at most are sampled when averaging a painted frame's centre.
const _SAMPLES_ACROSS := 48
# A focus ring pixel counts as drawn when its alpha (times the modulate alpha) is above this.
const _RING_ALPHA_CUT := 0.25
# The fewest sampled pixels a focus ring needs to be measured as a ring; fewer and the frame's centre is measured instead.
const _MIN_RING_SAMPLES := 10


## Checks a skin's fonts and colours (rules F1, F2, F3, F9, R1, R2). The backgrounds are the ones its built theme really uses:
## the PanelContainer panel and the Button normal and focus styles, so a painted frame or a theme override counts.
static func check_skin(skin: UISkin) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var theme := skin.build_theme()
	var panel := _background(theme.get_stylebox(&"panel", &"PanelContainer"))
	var button_box := theme.get_stylebox(&"normal", &"Button")
	var button := _background(button_box)

	if panel.a > 0.0 or theme.get_stylebox(&"panel", &"PanelContainer") is StyleBoxFlat:
		var on_panel := _worst_contrast(skin.text_color, panel)
		if on_panel < MIN_TEXT_CONTRAST:
			found.append(_finding("F1", "core", "body text on panels", on_panel, MIN_TEXT_CONTRAST,
				"Body text is hard to read on panels (contrast %.2f:1, wants %.1f:1)." % [on_panel, MIN_TEXT_CONTRAST]))
		var muted := _worst_contrast(skin.muted_text_color, panel)
		if muted < MIN_MUTED_CONTRAST_CORE:
			found.append(_finding("F9", "core", "muted text on panels", muted, MIN_MUTED_CONTRAST_CORE,
				"Muted text almost vanishes on panels (contrast %.2f:1, wants %.1f:1)." % [muted, MIN_MUTED_CONTRAST_CORE]))
		if muted < MIN_MUTED_CONTRAST:
			found.append(_finding("R2", "default", "muted text on panels", muted, MIN_MUTED_CONTRAST,
				"Muted text is dimmer than the house default on panels (contrast %.2f:1, wants %.1f:1)." % [muted, MIN_MUTED_CONTRAST]))
	if button_box != null and not button_box is StyleBoxEmpty:
		var on_button := _worst_contrast(skin.text_on_buttons(), button)
		if on_button < MIN_TEXT_CONTRAST:
			found.append(_finding("F1", "core", "body text on buttons", on_button, MIN_TEXT_CONTRAST,
				"Button text is hard to read (contrast %.2f:1, wants %.1f:1)." % [on_button, MIN_TEXT_CONTRAST]))
		var coverage := -1.0
		var focus_box := theme.get_stylebox(&"focus", &"Button")
		if focus_box is StyleBoxTexture:
			coverage = _ring_coverage(focus_box, button_box, _backdrops(panel))
		if coverage >= 0.0:
			if coverage < 1.0:
				found.append(_finding("F2", "core", "focus highlight on buttons", coverage, 1.0,
					"The focus outline covers %d%% of the area a 2 px outline would (wants 100%%)." % roundi(coverage * 100.0)))
		else:
			var focus := _focus_contrast(theme, button)
			if focus < MIN_FOCUS_CONTRAST:
				found.append(_finding("F2", "core", "focus highlight on buttons", focus, MIN_FOCUS_CONTRAST,
					"A focused button barely differs from one at rest (contrast %.2f:1, wants %.1f:1)." % [focus, MIN_FOCUS_CONTRAST]))

	var sizes := {
		"body text size": skin.body_size, "small text size": skin.small_size, "heading size": skin.heading_size,
		"mono text size": skin.mono_size, "title size": skin.title_size, "menu item size": skin.menu_item_size,
	}
	for what in sizes:
		if sizes[what] < MIN_FONT_SIZE:
			found.append(_finding("F3", "core", what, sizes[what], MIN_FONT_SIZE,
				"The %s is %d px, under %d px." % [what, sizes[what], MIN_FONT_SIZE]))
	if skin.body_size < MIN_BODY_SIZE:
		found.append(_finding("R1", "default", "body text size", skin.body_size, MIN_BODY_SIZE,
			"Body text is %d px; the house default is at least %d px." % [skin.body_size, MIN_BODY_SIZE]))
	return found


## Checks a screen's controls (rules F4, F5, R3, R4). [param root] must be in the tree and laid out. F5 only means something once
## the screen has opened and given its first control focus, so check after that, not while building it.
static func check_screen(root: Control) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var primary := 0
	for control in _visible_controls(root):
		var path := str(root.get_path_to(control))
		if _wants_focus(control) and control.focus_mode != Control.FOCUS_ALL:
			found.append(_finding("F4", "core", "%s %s" % [control.get_class(), path], control.focus_mode, Control.FOCUS_ALL,
				"%s can't be reached with the keyboard or a controller (focus mode is not 'All')." % path))
		if control is BaseButton and control.focus_mode != Control.FOCUS_NONE and control.size.y < MIN_BUTTON_HEIGHT:
			found.append(_finding("R3", "default", "button %s" % path, control.size.y, MIN_BUTTON_HEIGHT,
				"Button %s is %.0f px tall; the house default is at least %.0f px." % [path, control.size.y, MIN_BUTTON_HEIGHT]))
		if control is BaseButton and control.theme_type_variation == UISkin.PRIMARY_BUTTON:
			primary += 1
	if primary > MAX_PRIMARY_BUTTONS:
		found.append(_finding("R4", "default", "primary buttons", primary, MAX_PRIMARY_BUTTONS,
			"%d primary buttons are showing; one main action per screen." % primary))
	var viewport := root.get_viewport()
	var owner_control := viewport.gui_get_focus_owner() if viewport else null
	if owner_control == null or not (owner_control == root or root.is_ancestor_of(owner_control)):
		found.append(_finding("F5", "core", "keyboard focus", 0, 1, "Nothing on the screen has focus, so the keyboard and a controller do nothing."))
	return found


## One line per finding: rule, tier, what, the value against its limit, then the message. Empty when there are none.
static func report(findings: Array) -> String:
	var lines := PackedStringArray()
	for finding: Dictionary in findings:
		lines.append("%s (%s) %s: %s of %s. %s" % [finding.rule, finding.tier, finding.what, _number(finding.value),
			_number(finding.limit), finding.message])
	return "\n".join(lines)


# A finding dictionary.
static func _finding(rule: String, tier: String, what: String, value: float, limit: float, message: String) -> Dictionary:
	return {rule = rule, tier = tier, what = what, value = value, limit = limit, message = message}


# A number without trailing zeros.
static func _number(value: float) -> String:
	return str(snappedf(value, 0.01))


# The visible controls under [param root], itself included. Hidden controls hide their children too.
static func _visible_controls(root: Node) -> Array[Control]:
	var list: Array[Control] = []
	if root is Control:
		if not root.visible:
			return list
		list.append(root)
	for child in root.get_children():
		list.append_array(_visible_controls(child))
	return list


# True for a control the player operates: it should be reachable by keyboard and controller.
static func _wants_focus(control: Control) -> bool:
	var operable := control is BaseButton or control is LineEdit or control is TextEdit or control is OptionButton \
		or control is ItemList or control is Tree or (control is Range and not control is ScrollBar and not control is ProgressBar)
	if not operable:
		return false
	if control is BaseButton and control.disabled:
		return false
	if "editable" in control and not control.editable:
		return false
	return true


# The lowest contrast of [param text] over [param background] laid over black and over white (a see-through background could
# end up on either).
static func _worst_contrast(text: Color, background: Color) -> float:
	var worst := INF
	for backdrop in [Color.BLACK, Color.WHITE]:
		var behind := _over(background, backdrop)
		worst = minf(worst, _contrast(_over(text, behind), behind))
	return worst


# How much the focus style shows against the button at rest, the lowest over black and white backdrops. A flat focus box that draws
# no centre shows as its border; a painted one is the frame's centre tinted, laid over the button. (A painted focus ring is
# measured by _ring_coverage instead; this is its fallback when the ring draws almost nothing.)
static func _focus_contrast(theme: Theme, rest: Color) -> float:
	var box := theme.get_stylebox(&"focus", &"Button")
	var mark := Color(0, 0, 0, 0)
	if box is StyleBoxFlat:
		var border_width := maxi(maxi(box.border_width_left, box.border_width_right), maxi(box.border_width_top, box.border_width_bottom))
		if box.draw_center:
			mark = box.bg_color
		elif border_width > 0:
			mark = box.border_color
	elif box is StyleBoxTexture:
		mark = _background(box)
	var worst := INF
	for backdrop in [Color.BLACK, Color.WHITE]:
		var behind := _over(rest, backdrop)
		worst = minf(worst, _contrast(_over(mark, behind), behind))
	return worst


# The opaque backdrops a button on [param panel] may sit on: the panel itself when opaque, else it over black and over white
# (also when there is no panel).
static func _backdrops(panel: Color) -> Array[Color]:
	if panel.a >= 1.0:
		return [panel]
	return [_over(panel, Color.BLACK), _over(panel, Color.WHITE)]


# How much of the focus ring shows, as the area of pixels that stand out divided by the area of a 2 px outline around the button's
# frame art (the area test from WCAG 2.2's "focus appearance", at the house contrast): 1.0 is the line, more is a bolder ring. A pixel stands out when the ring laid
# over the normal frame (laid over a backdrop) has a contrast ratio of at least MIN_FOCUS_CONTRAST against the normal frame alone.
# The ring colour is the picture times modulate_color, clamped to 1, with the picture's alpha times modulate alpha. The worst
# backdrop in [param backdrops] counts. The frame art is the normal picture less its expand margins (the glow padding); the ring
# picture is resized to the normal's size when they differ. Pixels are sampled at full size, every second one for big pictures.
# Returns -1 when there is no ring to measure: the focus box has no picture, or fewer than _MIN_RING_SAMPLES sampled pixels are
# more than a quarter opaque.
static func _ring_coverage(ring_box: StyleBoxTexture, normal_box: StyleBox, backdrops: Array) -> float:
	if ring_box.texture == null:
		return -1.0
	var ring := _box_image(ring_box)
	if ring == null:
		return -1.0
	var normal_image: Image = null
	var normal_tint := Color(1, 1, 1, 1)
	var flat := Color(0, 0, 0, 0)
	var art_box := ring_box
	if normal_box is StyleBoxTexture and normal_box.texture != null:
		normal_image = _box_image(normal_box)
		normal_tint = normal_box.modulate_color
		art_box = normal_box
	if normal_image == null:
		flat = _background(normal_box) if normal_box != null else Color(0, 0, 0, 0)
		art_box = ring_box
	elif ring.get_size() != normal_image.get_size():
		ring.resize(normal_image.get_width(), normal_image.get_height())
	var art_w := maxf(ring.get_width() - art_box.expand_margin_left - art_box.expand_margin_right, 1.0)
	var art_h := maxf(ring.get_height() - art_box.expand_margin_top - art_box.expand_margin_bottom, 1.0)
	var required := 4.0 * (art_w + art_h)
	var step := 1 if maxi(ring.get_width(), ring.get_height()) <= 512 else 2
	var tint := ring_box.modulate_color
	var drawn := 0
	var worst := INF
	for backdrop: Color in backdrops:
		var counted := 0
		for y in range(0, ring.get_height(), step):
			for x in range(0, ring.get_width(), step):
				var pixel := ring.get_pixel(x, y)
				var alpha := pixel.a * tint.a
				if alpha <= 0.0:
					continue
				if alpha > _RING_ALPHA_CUT:
					drawn += 1
				var at_rest := flat
				if normal_image != null:
					var rest_pixel := normal_image.get_pixel(x, y)
					at_rest = Color(rest_pixel.r * normal_tint.r, rest_pixel.g * normal_tint.g, rest_pixel.b * normal_tint.b,
						rest_pixel.a * normal_tint.a)
				var behind := _over(at_rest, backdrop)
				var lit := Color(minf(pixel.r * tint.r, 1.0), minf(pixel.g * tint.g, 1.0), minf(pixel.b * tint.b, 1.0), minf(alpha, 1.0))
				if _contrast(_over(lit, behind), behind) >= MIN_FOCUS_CONTRAST:
					counted += 1
		worst = minf(worst, float(counted * step * step) / required)
	if drawn < _MIN_RING_SAMPLES * backdrops.size():
		return -1.0
	return worst


# A painted box's picture (its region only, when it has one) as an uncompressed copy, or null.
static func _box_image(box: StyleBoxTexture) -> Image:
	var source := box.texture.get_image()
	if source == null:
		return null
	var image := source.duplicate() as Image
	if image.is_compressed():
		image.decompress()
	var area := Rect2i(0, 0, image.get_width(), image.get_height())
	if box.region_rect.has_area():
		area = Rect2i(box.region_rect).intersection(area)
	if not area.has_area():
		return null
	return image.get_region(area)


# The colour a style box draws as a background, with its alpha: a flat box's fill, or a painted frame's centre (inside its
# nine-slice margins) averaged and tinted. Transparent where it draws no fill.
static func _background(box: StyleBox) -> Color:
	if box is StyleBoxFlat:
		return box.bg_color if box.draw_center else Color(0, 0, 0, 0)
	if box is StyleBoxTexture and box.texture != null and box.draw_center:
		var mean := _centre_mean(box)
		return Color(mean.r * box.modulate_color.r, mean.g * box.modulate_color.g, mean.b * box.modulate_color.b,
			mean.a * box.modulate_color.a)
	return Color(0, 0, 0, 0)


# The mean colour of a painted frame's centre region, weighted by alpha, with the mean alpha. Samples a grid of at most
# _SAMPLES_ACROSS pixels each way.
static func _centre_mean(box: StyleBoxTexture) -> Color:
	var image := box.texture.get_image()
	if image == null:
		return Color(0, 0, 0, 0)
	if image.is_compressed():
		image = image.duplicate() as Image
		image.decompress()
	var area := Rect2i(0, 0, image.get_width(), image.get_height())
	if box.region_rect.has_area():
		area = Rect2i(box.region_rect).intersection(area)
	var inner := Rect2i(area.position.x + roundi(box.texture_margin_left), area.position.y + roundi(box.texture_margin_top),
		area.size.x - roundi(box.texture_margin_left + box.texture_margin_right),
		area.size.y - roundi(box.texture_margin_top + box.texture_margin_bottom))
	if not inner.has_area():
		inner = area
	var step := maxi(maxi(inner.size.x, inner.size.y) / _SAMPLES_ACROSS, 1)
	var sum := Vector3.ZERO
	var alpha_sum := 0.0
	var count := 0
	for y in range(inner.position.y, inner.end.y, step):
		for x in range(inner.position.x, inner.end.x, step):
			var pixel := image.get_pixel(x, y)
			sum += Vector3(pixel.r, pixel.g, pixel.b) * pixel.a
			alpha_sum += pixel.a
			count += 1
	if count == 0 or alpha_sum <= 0.0:
		return Color(0, 0, 0, 0)
	sum /= alpha_sum
	return Color(sum.x, sum.y, sum.z, alpha_sum / count)


# [param color] laid over an opaque [param backdrop].
static func _over(color: Color, backdrop: Color) -> Color:
	return Color(lerpf(backdrop.r, color.r, color.a), lerpf(backdrop.g, color.g, color.a), lerpf(backdrop.b, color.b, color.a), 1.0)


# The WCAG 2 contrast ratio of two opaque colours, 1 to 21.
static func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


# The WCAG 2 relative luminance of an opaque colour.
static func _luminance(color: Color) -> float:
	return 0.2126 * _linear(color.r) + 0.7152 * _linear(color.g) + 0.0722 * _linear(color.b)


# One sRGB channel as linear light.
static func _linear(channel: float) -> float:
	return channel / 12.92 if channel <= 0.04045 else pow((channel + 0.055) / 1.055, 2.4)
