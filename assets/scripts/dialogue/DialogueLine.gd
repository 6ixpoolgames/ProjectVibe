# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## One line of dialogue: who says it, what they say (BBCode plus the dialogue tags, see [DialogueMarkup]), and their mood.
##
## Lines are usually made in code ([method make]) or by a conversation system, so a saved file per line is optional.
class_name DialogueLine
extends Resource

## Who says it. Null: no name is shown.
@export var speaker: DialogueSpeaker
## What they say: BBCode for styling, plus the dialogue tags ([code][pause=0.5][/code], [code][speed=0.5]…[/speed][/code],
## [code][mood=angry]…[/mood][/code], [code][voice=off]…[/voice][/code], [code][event=name][/code]).
@export_multiline var text := ""
## The mood the line starts in, which the voice reads. Empty: the speaker's usual voice.
@export var mood := &""


## A line made in code.
static func make(line_text: String, line_speaker: DialogueSpeaker = null, line_mood := &"") -> DialogueLine:
	var line := DialogueLine.new()
	line.text = line_text
	line.speaker = line_speaker
	line.mood = line_mood
	return line
