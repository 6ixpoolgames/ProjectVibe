# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## Reads values from a player's settings file ([ConfigFile]) without trusting it: a value of the wrong type, or a number that isn't
## finite (NaN, infinity), gives the default, and numbers are kept to their range. A hand-edited or damaged file can't break the UI
## or be saved back broken. The UI's, dialogue's and audio's player settings read through it.
class_name SettingsFileReader
extends RefCounted


## A number from [param file], from [param low] to [param high]; [param default] if it's missing, not a number or not finite.
static func number(file: ConfigFile, section: String, key: String, default: float, low: float, high: float) -> float:
	var value: Variant = file.get_value(section, key, default)
	if not (value is float or value is int) or not is_finite(float(value)):
		return default
	return clampf(float(value), low, high)


## A true or false from [param file]; [param default] if it's missing or not one.
static func flag(file: ConfigFile, section: String, key: String, default: bool) -> bool:
	var value: Variant = file.get_value(section, key, default)
	return value if value is bool else default


## Text from [param file]; [param default] if it's missing or not text.
static func text(file: ConfigFile, section: String, key: String, default: String) -> String:
	var value: Variant = file.get_value(section, key, default)
	return String(value) if value is String or value is StringName else default


## A rectangle from [param file]; [param default] if it's missing, not one, or not finite.
static func rect(file: ConfigFile, section: String, key: String, default: Rect2) -> Rect2:
	var value: Variant = file.get_value(section, key, default)
	if not value is Rect2 or not (value as Rect2).position.is_finite() or not (value as Rect2).size.is_finite():
		return default
	return value
