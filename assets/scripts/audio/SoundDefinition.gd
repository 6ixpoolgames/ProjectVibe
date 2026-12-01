# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## One sound as a game uses it (Unreal's Sound Cue, kept simple): its recordings, how each play varies, which bus it's on, how it
## fades with distance, and how many may play at once. Gameplay names a definition; [SoundManager] plays it.
## [codeblock]
## var swing: SoundDefinition = load("res://assets/audio/placeholder/swing.tres")
## SoundManager.of(get_tree()).play_at(swing, pawn.global_position)
## [/codeblock]
class_name SoundDefinition
extends Resource

## What to do when a play would go over the group's limit.
enum Steal {
	OLDEST,   ## stop the one that's played longest
	FARTHEST, ## stop the one farthest from the listener (or the oldest, for sounds not in the world)
	NONE,     ## don't play the new one
}

## Its recordings: one is picked at random each time it plays, never the same one twice running when there are several.
@export var streams: Array[AudioStream] = []
## Its volume.
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var volume_db := 0.0
## Each play is up to this much quieter or louder, at random.
@export_range(0.0, 12.0, 0.5, "suffix:dB") var volume_jitter_db := 1.0
## Each play is up to this much lower or higher in pitch, at random, in semitones (12 is an octave).
@export_range(0.0, 12.0, 0.1) var pitch_jitter := 1.0
## The audio bus it plays on ([AudioBuses]): SFX, Voice, Music, UI.
@export var bus: StringName = &"SFX"
## How it fades with distance when it plays in the world. Empty: it plays flat (not placed), whatever the call.
@export var attenuation: SoundAttenuation
## Its concurrency group (Unreal's Sound Concurrency): sounds of a group share [member max_voices]. Empty: the definition is its
## own group.
@export var group: StringName = &""
## At most this many of its group play at once.
@export_range(1, 64, 1) var max_voices := 6
## What happens to a play past the limit.
@export var steal := Steal.FARTHEST
## The least time between two plays of it, in seconds: plays closer together are dropped, so a burst doesn't stack. 0: none.
@export_range(0.0, 2.0, 0.01, "suffix:s") var min_interval := 0.0

var _last_pick := -1


## The group it counts against.
func group_name() -> StringName:
	return group if group != &"" else StringName("def_%d" % get_instance_id())


## A recording for the next play, at random, not the last one picked when there's a choice. Null with none.
func pick(random: RandomNumberGenerator) -> AudioStream:
	if streams.is_empty():
		return null
	var index := random.randi_range(0, streams.size() - 1)
	if streams.size() > 1 and index == _last_pick:
		index = (index + 1 + random.randi_range(0, streams.size() - 2)) % streams.size()
	_last_pick = index
	return streams[index]
