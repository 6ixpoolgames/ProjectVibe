# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## The project's audio buses by name, and the few things code does with them: find one, and set its volume.
##
## The buses themselves are in [code]res://default_bus_layout.tres[/code] (made by [code]tools/audio/make_bus_layout.gd[/code], then
## edited in the editor's Audio panel). Godot plays a sound whose bus doesn't exist on Master without a word, so
## [method index_or_master] warns once per missing name, and a typo shows up.
class_name AudioBuses
extends RefCounted

## Everything ends here. Has a limiter, so nothing clips however much plays at once.
const MASTER := &"Master"
## Music. Has a ducking compressor keyed from [constant VOICE], off by default.
const MUSIC := &"Music"
## Sound effects.
const SFX := &"SFX"
## Spoken dialogue, the mumble voice included. Has a compressor and a gentle high-pass.
const VOICE := &"Voice"
## The interface's own sounds: hovers, clicks, menus opening.
const UI := &"UI"
## Reverb for small rooms, big halls and caves: an [AudioVolume] sends a share of the sounds inside it to one. Wet only.
const ROOM := &"Room"
const HALL := &"Hall"
const CAVE := &"Cave"

# Bus names already warned about, so each is said once.
static var _warned := {}


## The bus's index, or Master's (0) with a warning, once per name, if there's no bus by that name.
static func index_or_master(bus: StringName) -> int:
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		return index
	if not _warned.has(bus):
		_warned[bus] = true
		push_warning("AudioBuses: no audio bus named '%s', so it plays on Master. Check the name, or add the bus in the Audio panel." % bus)
	return 0


## The bus's name if it exists, or Master's (warning once): what to give a player's [code]bus[/code].
static func name_or_master(bus: StringName) -> StringName:
	return AudioServer.get_bus_name(index_or_master(bus))


## Sets a bus's volume from 0 (silent) to 1 (as mixed), the scale volume sliders use.
static func set_volume_linear(bus: StringName, volume: float) -> void:
	AudioServer.set_bus_volume_db(index_or_master(bus), linear_to_db(maxf(volume, 0.0)))


## A bus's volume from 0 (silent) to 1 (as mixed).
static func volume_linear(bus: StringName) -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(index_or_master(bus)))


## Mutes or unmutes a bus.
static func set_muted(bus: StringName, muted: bool) -> void:
	AudioServer.set_bus_mute(index_or_master(bus), muted)
