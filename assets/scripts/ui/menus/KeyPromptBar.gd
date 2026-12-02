# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## A row of key prompts: a key in a key cap ([constant UISkin.KEY_CAP]) and what it does ("[Esc] Back   [Enter] Select"), read from the
## input map so they follow the player's bindings. Unreal's CommonUI calls this the bound action bar. Under menus, and anywhere a
## screen wants to say what its keys do.
## [codeblock]
## var prompts := KeyPromptBar.new()
## prompts.add_prompt(&"ui_cancel", "Back")
## prompts.add_prompt(&"ui_accept", "Select")
## [/codeblock]
class_name KeyPromptBar
extends HBoxContainer


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 22)


## Adds a prompt: [param action]'s key, then [param text]. Returns the prompt's row.
func add_prompt(action: StringName, text: String) -> HBoxContainer:
	return add_prompt_for_key(key_text(action), text)


## Adds a prompt with a key named outright ("Shift", "LMB"), for keys that aren't input map actions.
func add_prompt_for_key(key: String, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(key_cap(key))
	var label := Label.new()
	label.text = text
	label.theme_type_variation = UISkin.HUD_TEXT
	row.add_child(label)
	add_child(row)
	return row


## Takes every prompt away.
func clear() -> void:
	for child in get_children():
		child.queue_free()


## A key cap reading [param key]: a label in the skin's [constant UISkin.KEY_CAP] style. The HUD's ability keys use them too.
static func key_cap(key: String) -> Label:
	var cap := Label.new()
	cap.text = key
	cap.theme_type_variation = UISkin.KEY_CAP
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return cap


## The first key (or mouse button) bound to [param action] in the input map, as short text: "Esc", "Enter", "Shift", "LMB". Empty
## if nothing is bound.
static func key_text(action: StringName) -> String:
	if not InputMap.has_action(action):
		return ""
	for event in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key:
			var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
			return SHORT_NAMES.get(OS.get_keycode_string(code), OS.get_keycode_string(code))
		var mouse := event as InputEventMouseButton
		if mouse:
			return {MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB"}.get(mouse.button_index, "Mouse")
	return ""


## Short names for keys whose own names are long.
const SHORT_NAMES := {"Escape": "Esc", "Kp Enter": "Enter", "Backspace": "Bksp", "PageUp": "PgUp", "PageDown": "PgDn"}
