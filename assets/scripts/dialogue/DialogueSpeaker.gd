# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Who is talking: the name shown over their lines, and how their name is drawn. Shared by all of a character's lines.
##
## Usually saved as a [code].tres[/code] per character, so every line by them points at the same file.
class_name DialogueSpeaker
extends Resource

## The name shown over their lines. Empty: no name is shown (a narrator, a sign).
@export var display_name := ""
## The colour their name is drawn in.
@export var name_color := Color(1.0, 0.85, 0.45)
## How fast their lines reveal, on top of the box's letters a second (2 is a fast talker, 0.5 a slow one).
@export_range(0.1, 4.0, 0.05, "or_greater") var reveal_speed_scale := 1.0
## Their picture beside their lines in a box that shows portraits. Empty: none. A live portrait ([LivePortrait]) is given to the
## box at run time instead ([method DialogueBox.set_portrait]).
@export var portrait: Texture2D
## Their voice. Empty: the default voice, so every speaker talks with nothing set.
@export var voice: VoiceProfile
## Off for a speaker who makes no sound (a narrator, a sign).
@export var has_voice := true

static var _default_voice: VoiceProfile = null


## The profile their lines are voiced with: [member voice], or a shared default. Null if [member has_voice] is off.
func voice_profile() -> VoiceProfile:
	if not has_voice:
		return null
	if voice:
		return voice
	if _default_voice == null:
		_default_voice = VoiceProfile.new()
	return _default_voice


## A speaker made in code.
static func make(speaker_name: String, color := Color(1.0, 0.85, 0.45)) -> DialogueSpeaker:
	var speaker := DialogueSpeaker.new()
	speaker.display_name = speaker_name
	speaker.name_color = color
	return speaker
