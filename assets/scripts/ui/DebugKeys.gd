# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## Debug keys as input actions, registered in one place: each system names its debug action and default key here instead of checking a
## [code]KEY_F*[/code] constant in code. The action lands in the InputMap (so it can be rebound, and Shift+F1 lists it), and two
## actions on the same key warn at once instead of fighting silently.
## One registry lives on the UI manager ([member UIManagerSingleton.debug_keys]).
## [codeblock]
## UIManager.debug_keys.register(&"debug_nav_view", KEY_F9, "Show the navigation mesh")
## if event.is_action_pressed(&"debug_nav_view"): ...
## [/codeblock]
class_name DebugKeys
extends RefCounted

# Registered actions: action -> [key, modifiers, description]. An instance's, not static: a static variable on a class that tests
# name by type kept many scripts alive at exit (see SkinEditor.folder_override).
var _registered := {}


## Registers [param action] on [param key] (with Shift, Ctrl or Alt as [param modifiers], a [enum KeyModifierMask]) and adds it to the
## InputMap if it isn't there. Warns if another registered action has the same key. Registering the same action again changes nothing.
func register(action: StringName, key: Key, description := "", modifiers := 0) -> void:
	if _registered.has(action):
		return
	for other in _registered:
		var taken: Array = _registered[other]
		if taken[0] == key and taken[1] == modifiers:
			push_warning("DebugKeys: %s and %s are both on %s" % [other, action, _key_name(key, modifiers)])
	_registered[action] = [key, modifiers, description]
	if not InputMap.has_action(action):
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.keycode = key
		event.shift_pressed = modifiers & KEY_MASK_SHIFT != 0
		event.ctrl_pressed = modifiers & KEY_MASK_CTRL != 0
		event.alt_pressed = modifiers & KEY_MASK_ALT != 0
		InputMap.action_add_event(action, event)


## Every pair of registered actions that share a key, as [code][first, second, key name][/code].
func clashes() -> Array:
	var found: Array = []
	var actions := _registered.keys()
	for i in actions.size():
		for j in range(i + 1, actions.size()):
			var a: Array = _registered[actions[i]]
			var b: Array = _registered[actions[j]]
			if a[0] == b[0] and a[1] == b[1]:
				found.append([actions[i], actions[j], _key_name(a[0], a[1])])
	return found


## The registered actions with their keys and descriptions, as lines for a help panel.
func describe() -> PackedStringArray:
	var lines := PackedStringArray()
	for action in _registered:
		var entry: Array = _registered[action]
		lines.append("%s  %s  %s" % [_key_name(entry[0], entry[1]), action, entry[2]])
	return lines


## Whether [param action] is registered.
func is_registered(action: StringName) -> bool:
	return _registered.has(action)


## Forgets [param action] (its InputMap entry stays). For tests and hot reloading.
func unregister(action: StringName) -> void:
	_registered.erase(action)


static func _key_name(key: Key, modifiers: int) -> String:
	return OS.get_keycode_string(key | modifiers)
