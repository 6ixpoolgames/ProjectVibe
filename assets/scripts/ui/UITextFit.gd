# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## Auto-size text for buttons (TextMeshPro's "auto size", with its shared size groups): a button whose text doesn't fit the room
## it's given gets smaller text, and the buttons of its group all get the same size, the one the tightest needs, so buttons of a
## kind read alike. Buttons with room keep their size (they grow to their text as usual). Below [member min_share] of the size
## the text is cut short instead. It also aligns button text ([member alignment]).
## [br][br]
## [UIManagerSingleton] runs one, [member UIManagerSingleton.text_fit], on every button in its screens; nothing else needs doing.
## A group is a button's siblings (a row of tabs, a column of menu buttons) unless it's named with [method set_group], which joins
## buttons anywhere in the UI. Check boxes and toggles are left alone.
## [br][br]
## A button can have a fixed size ([method set_fixed_size]): it keeps its size whatever its text, and the text fits inside it. Text
## never gets smaller than [member min_share] of its size or [member min_size] pixels: text that still doesn't fit is cut short and
## a warning names it, as the fix is shorter wording (or a bigger button), not unreadable text.
## [codeblock]
## UITextFit.set_group(button, &"quest_choices")   # every button in this group shares one text size
## UITextFit.set_fixed_size(button, Vector2(140, 0))   # 140 pixels wide whatever its text; its height as usual
## [/codeblock]
class_name UITextFit
extends RefCounted

## The meta naming a button's group; [method set_group] sets it.
const GROUP_META := &"ui_text_group"
# Godot groups explicit groups live in, so their members can be found wherever they are.
const _GROUP_PREFIX := "ui_text_group_"
const _WATCHED_META := &"_ui_text_fit"
const _BASE_META := &"_ui_text_base"

## How small text may get, as a share of its usual size, before it's cut short instead.
var min_share := 0.7
## The smallest text may get, in pixels, whatever the share.
var min_size := 12
## The skin's fixed button width ([member UISkin.fixed_size_buttons]): plain buttons (no role of their own, no icon) get it.
## 0: off.
var fixed_width := 0
## Where button text sits: Godot's [enum HorizontalAlignment]. Dropdowns too.
var alignment := HORIZONTAL_ALIGNMENT_CENTER

var _pending := {} # group key -> a button of it, fitted at the end of the frame
var _flush_queued := false
var _applying := false


## Puts [param button] in the group named [param group]: all its buttons share one text size. Empty: back to its siblings.
static func set_group(button: Button, group: StringName) -> void:
	if button.has_meta(GROUP_META):
		button.remove_from_group(_GROUP_PREFIX + String(button.get_meta(GROUP_META)))
	if group == &"":
		button.remove_meta(GROUP_META)
	else:
		button.set_meta(GROUP_META, group)
		button.add_to_group(_GROUP_PREFIX + String(group))


## Gives [param button] a fixed size: [param fixed] (a 0 keeps that side as it is: its minimum, or what its container gives), its
## text fitting inside it rather than widening it. [code]Vector2.ZERO[/code]: back to growing with its text.
static func set_fixed_size(button: Button, fixed: Vector2) -> void:
	var on := fixed != Vector2.ZERO
	button.clip_text = on
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if on else TextServer.OVERRUN_NO_TRIMMING
	button.custom_minimum_size = fixed
	if on:
		button.set_meta(&"ui_fixed_size", fixed)
	else:
		button.remove_meta(&"ui_fixed_size")


## Leaves [param button]'s text as it is: no fitting, no warning. For text that's data rather than a label (a file name, a
## player's name), which is better cut short than shrunk. Call it before the button joins the UI.
static func leave_alone(button: Button) -> void:
	button.set_meta(&"ui_text_fit_off", true)


# The skin's fixed width on a plain button (one with no role of its own: no type variation, no icon, not a dropdown), or off
# again when the skin turns it off. A button given its own fixed size keeps that.
func _apply_skin_fixed(button: Button) -> void:
	var plain := button.get_class() == "Button" and button.theme_type_variation == &"" and button.icon == null and button.text != ""
	if not plain or (is_fixed_size(button) and not button.has_meta(&"_ui_fixed_by_skin")):
		return
	if fixed_width > 0:
		set_fixed_size(button, Vector2(fixed_width, 0))
		button.set_meta(&"_ui_fixed_by_skin", true)
	elif button.has_meta(&"_ui_fixed_by_skin"):
		set_fixed_size(button, Vector2.ZERO)
		button.remove_meta(&"_ui_fixed_by_skin")


## True if [param button] has a fixed size ([method set_fixed_size]).
static func is_fixed_size(button: Button) -> bool:
	return button.has_meta(&"ui_fixed_size")


## Starts looking after [param button]: aligns its text, and fits it (with its group) now and whenever it's resized or restyled.
func watch(button: Button) -> void:
	if button is CheckBox or button is CheckButton or button is ColorPickerButton or button.has_meta(_WATCHED_META) 			or button.has_meta(&"ui_text_fit_off"):
		return
	button.set_meta(_WATCHED_META, true)
	button.alignment = alignment
	_apply_skin_fixed(button)
	button.resized.connect(_queue.bind(button))
	# A bound method, not a lambda: Godot drops the connection with the button, where a lambda holding the button outlived it as
	# the tree was taken apart (an error at quit).
	button.theme_changed.connect(_on_theme_changed.bind(button))
	_queue(button)


func _on_theme_changed(button: Button) -> void:
	if _applying or not is_instance_valid(button):
		return
	button.remove_meta(_BASE_META) # a new theme: its usual size may have changed
	_queue(button)


## Fits every watched button under [param root] again, and aligns them: after a restyle.
func refresh(root: Node) -> void:
	for node in root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.has_meta(_WATCHED_META):
			button.alignment = alignment
			_apply_skin_fixed(button)
			button.remove_meta(_BASE_META)
			_queue(button)


## The text size [param button] has now.
static func size_of(button: Button) -> int:
	return button.get_theme_font_size(&"font_size")


## The members of [param button]'s group: its named group, or its watched siblings that aren't in a named one.
static func group_of(button: Button) -> Array[Button]:
	var out: Array[Button] = []
	if button.has_meta(GROUP_META):
		for node in button.get_tree().get_nodes_in_group(_GROUP_PREFIX + String(button.get_meta(GROUP_META))):
			if node is Button and node.has_meta(_WATCHED_META):
				out.append(node)
		return out
	var parent := button.get_parent()
	for node in (parent.get_children() if parent else [button]):
		if node is Button and node.has_meta(_WATCHED_META) and not node.has_meta(GROUP_META):
			out.append(node)
	return out


func _queue(button: Button) -> void:
	if not is_instance_valid(button) or not button.is_inside_tree():
		return
	var key: Variant = button.get_meta(GROUP_META) if button.has_meta(GROUP_META) else button.get_parent().get_instance_id()
	_pending[key] = button
	if not _flush_queued:
		_flush_queued = true
		# Next frame, not deferred: a fit resizes buttons, which queues fits; deferred calls queued while deferred calls run, run
		# in the same frame, so a layout that kept changing would never let the frame end.
		button.get_tree().process_frame.connect(_flush, CONNECT_ONE_SHOT)


func _flush() -> void:
	_flush_queued = false
	var pending := _pending
	_pending = {}
	for key in pending:
		var held: Variant = pending[key] # untyped: a button freed since it was queued can't be assigned to a Button
		if not is_instance_valid(held):
			continue
		var button := held as Button
		if button.is_inside_tree():
			fit(group_of(button))


## Gives [param buttons] one text size: their usual size if all fit, else the largest that fits them all, down to
## [member min_share] of it. Returns the size.
func fit(buttons: Array[Button]) -> int:
	if buttons.is_empty():
		return 0
	var usual := 0
	for button in buttons:
		var own := _usual_size(button)
		usual = own if usual == 0 else mini(usual, own)
	var smallest := mini(usual, maxi(roundi(usual * min_share), min_size))
	var chosen := usual
	while chosen > smallest and not _all_fit(buttons, chosen):
		chosen -= 1
	if not _all_fit(buttons, chosen):
		_warn_too_long(buttons, chosen)
	_applying = true
	for button in buttons:
		if chosen == _usual_size(button):
			button.remove_theme_font_size_override(&"font_size")
		else:
			button.add_theme_font_size_override(&"font_size", chosen)
	_applying = false
	return chosen


# Says once per button and text which ones don't fit even at the smallest size: they need shorter wording or more room.
func _warn_too_long(buttons: Array[Button], font_size: int) -> void:
	for button in buttons:
		if room_for_text(button) + 0.5 >= text_width(button, font_size) or button.get_meta(&"_ui_text_warned", "") == button.text:
			continue
		button.set_meta(&"_ui_text_warned", button.text)
		push_warning("UITextFit: \"%s\" doesn't fit its button even at %d px (%s); reword it or give the button more room." %
			[button.text, font_size, button.get_path()])


# A button's text size from its theme, before any size this set (kept, so shrinking doesn't become its new usual).
func _usual_size(button: Button) -> int:
	if not button.has_meta(_BASE_META):
		_applying = true
		button.remove_theme_font_size_override(&"font_size")
		_applying = false
		button.set_meta(_BASE_META, button.get_theme_font_size(&"font_size"))
	return button.get_meta(_BASE_META)


func _all_fit(buttons: Array[Button], font_size: int) -> bool:
	for button in buttons:
		if room_for_text(button) + 0.5 < text_width(button, font_size):
			return false
	return true


## How wide [param button]'s text is at [param font_size].
static func text_width(button: Button, font_size: int) -> float:
	var font := button.get_theme_font(&"font")
	return font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x if font else 0.0


## How much width [param button] has for its text: its width less its style's content margins, its icon and a dropdown's arrow.
## Before it's laid out (no width yet), endless.
static func room_for_text(button: Button) -> float:
	if button.size.x <= 0.0:
		return INF
	var style := button.get_theme_stylebox(&"normal")
	var room := button.size.x - (style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT) if style else 0.0)
	if button.icon and not button.expand_icon:
		room -= button.icon.get_width() + button.get_theme_constant(&"h_separation")
	if button is OptionButton:
		var arrow := button.get_theme_icon(&"arrow")
		room -= (arrow.get_width() if arrow else 0) + button.get_theme_constant(&"arrow_margin")
	return room
