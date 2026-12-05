# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Reads a line's text: takes out the dialogue tags and gives back the BBCode for the label, the text as the label shows it, and what
## the tags say about each visible character.
##
## The dialogue tags, in BBCode's style:[br]
## [code][pause=0.5][/code] waits that many seconds there ([code][pause][/code]: [constant DEFAULT_PAUSE]).[br]
## [code][speed=0.5]…[/speed][/code] reveals the text inside at that speed (2 is double). Nested speeds multiply.[br]
## [code][mood=angry]…[/mood][/code] a mood change partway through the line, for the voice.[br]
## [code][voice=off]…[/voice][/code] text the voice skips, such as a written-out sound ([code]*crash*[/code]).[br]
## [code][event=name][/code] reached when the text gets there, for the game to hook.[br]
## [code][face=smirk][/code] the speaker's face takes that expression from there on; [code][face=smirk,1.5][/code] shows it for 1.5
## seconds as a reaction. The face's own system reads it ([signal DialogueTextRevealer.face_cue_reached]).[br]
## Godot's own BBCode ([code][b][/code], [code][color][/code], [code][wave][/code]...) is kept for the label. A tag neither knows is
## left in, and the label shows it as written, so a typo is seen, not lost. Positions are counted in visible characters, as a
## [RichTextLabel]'s [member RichTextLabel.visible_characters] counts them.
class_name DialogueMarkup
extends RefCounted

## Seconds a [code][pause][/code] with no value waits.
const DEFAULT_PAUSE := 0.5

# The dialogue's own tags, taken out of the BBCode.
const DIALOGUE_TAGS := [&"pause", &"speed", &"mood", &"voice", &"event", &"face"]
# Godot's BBCode tags that only style or lay out text: kept, and they add no visible characters.
const STYLE_TAGS := [&"b", &"i", &"u", &"s", &"code", &"p", &"center", &"left", &"right", &"fill", &"indent", &"url", &"hint",
	&"font", &"font_size", &"opentype_features", &"otf", &"lang", &"table", &"cell", &"ul", &"ol", &"color", &"bgcolor", &"fgcolor",
	&"outline_size", &"outline_color", &"wave", &"tornado", &"shake", &"fade", &"rainbow", &"pulse", &"dropcap"]
# What the label counts an image as: the object replacement character.
const OBJECT_CHARACTER := 0xfffc
# Godot's tags that stand for one character, as code points, since several are invisible.
const CHARACTER_TAGS := {&"lb": 0x5b, &"rb": 0x5d, &"br": 0x0a, &"lrm": 0x200e, &"rlm": 0x200f, &"zwj": 0x200d,
	&"zwnj": 0x200c, &"wj": 0x2060, &"shy": 0x00ad}


## What [method parse] gives back.
class ParsedLine:
	extends RefCounted
	## The line for a [RichTextLabel]: the text with Godot's BBCode, the dialogue tags taken out.
	var bbcode := ""
	## The visible characters, in order: what the label shows, without any tags.
	var text := ""
	## Each visible character's speed, from the [code][speed][/code] tags around it (1: as set).
	var speed_scales := PackedFloat32Array()
	## Each visible character's voice: 1 voiced, 0 inside [code][voice=off][/code].
	var voiced := PackedByteArray()
	## Each visible character's mood: the line's, or the innermost [code][mood][/code] tag's.
	var moods: Array[StringName] = []
	## Seconds of [code][pause][/code] before each visible character. One longer than [member text]: the last is at the line's end.
	var pauses := PackedFloat32Array()
	## The [code][event][/code] tags in order, each [code]{"index": int, "name": StringName}[/code]: reached when [code]index[/code]
	## characters are showing.
	var events: Array[Dictionary] = []
	## The [code][face][/code] tags in order, each [code]{"index": int, "expression": StringName, "seconds": float}[/code], reached as
	## events are; seconds 0 holds the expression for the rest of the line.
	var face_cues: Array[Dictionary] = []
	## What was wrong with the tags (an unclosed one, a bad value), in words for the designer. The line still shows.
	var warnings := PackedStringArray()

	## How many visible characters it has.
	func length() -> int:
		return text.length()


## Reads [param line_text]. [param base_mood] is the line's own mood, for characters outside any [code][mood][/code] tag.
static func parse(line_text: String, base_mood := &"") -> ParsedLine:
	var parsed := ParsedLine.new()
	var bbcode := PackedStringArray()
	var text := PackedStringArray()
	var speed_stack: Array[float] = []
	var speed := 1.0
	var mood_stack: Array[StringName] = [base_mood]
	var voice_stack: Array[bool] = [true]
	var pending_pause := 0.0
	var count := 0
	var at := 0
	var size := line_text.length()
	while at < size:
		var open := line_text.find("[", at)
		var plain := line_text.substr(at, (open if open >= 0 else size) - at)
		if not plain.is_empty():
			bbcode.append(plain)
			text.append(plain)
			for i in plain.length():
				_add_character(parsed, speed, mood_stack.back(), voice_stack.back(), pending_pause)
				pending_pause = 0.0
			count += plain.length()
		if open < 0:
			break
		var close := line_text.find("]", open + 1)
		if close < 0:
			# No closing bracket: the label shows the rest as written.
			var rest := line_text.substr(open)
			bbcode.append(rest)
			text.append(rest)
			for i in rest.length():
				_add_character(parsed, speed, mood_stack.back(), voice_stack.back(), pending_pause)
				pending_pause = 0.0
			count += rest.length()
			break
		var tag := line_text.substr(open, close - open + 1)
		var inside := tag.substr(1, tag.length() - 2)
		var closing := inside.begins_with("/")
		if closing:
			inside = inside.substr(1)
		var name_end := inside.length()
		for separator in ["=", " "]:
			var found := inside.find(separator)
			if found >= 0 and found < name_end:
				name_end = found
		var tag_name := StringName(inside.substr(0, name_end))
		var value := inside.substr(name_end + 1).strip_edges() if name_end < inside.length() else ""
		at = close + 1
		if tag_name in DIALOGUE_TAGS:
			match tag_name:
				&"pause":
					if closing:
						parsed.warnings.append("[/pause] has nothing to close: [pause] is a single tag")
					elif value.is_empty():
						pending_pause += DEFAULT_PAUSE
					elif value.is_valid_float() and value.to_float() >= 0.0:
						pending_pause += value.to_float()
					else:
						parsed.warnings.append("[pause=%s] needs a number of seconds, 0 or more" % value)
				&"speed":
					if closing:
						if speed_stack.is_empty():
							parsed.warnings.append("[/speed] with no [speed] open")
						else:
							speed = speed_stack.pop_back()
					elif value.is_valid_float() and value.to_float() > 0.0:
						speed_stack.append(speed)
						speed *= value.to_float()
					else:
						parsed.warnings.append("[speed=%s] needs a number above 0 (2 is double speed)" % value)
				&"mood":
					if closing:
						if mood_stack.size() <= 1:
							parsed.warnings.append("[/mood] with no [mood] open")
						else:
							mood_stack.pop_back()
					elif value.is_empty():
						parsed.warnings.append("[mood] needs a mood, as in [mood=angry]")
					else:
						mood_stack.append(StringName(value))
				&"voice":
					if closing:
						if voice_stack.size() <= 1:
							parsed.warnings.append("[/voice] with no [voice] open")
						else:
							voice_stack.pop_back()
					elif value == "off" or value == "on":
						voice_stack.append(value == "on")
					else:
						parsed.warnings.append("[voice=%s] needs on or off" % value)
				&"event":
					if closing or value.is_empty():
						parsed.warnings.append("[event] needs a name, as in [event=shake], and has no closing tag")
					else:
						parsed.events.append({"index": count, "name": StringName(value)})
				&"face":
					var parts := value.split(",")
					var seconds := parts[1].strip_edges() if parts.size() > 1 else "0"
					if closing or parts[0].strip_edges().is_empty():
						parsed.warnings.append("[face] needs an expression, as in [face=smirk] or [face=smirk,1.5], and has no closing tag")
					elif parts.size() > 2 or not seconds.is_valid_float() or float(seconds) < 0.0:
						parsed.warnings.append("[face=%s] takes an expression and seconds, as in [face=smirk,1.5]" % value)
					else:
						parsed.face_cues.append({"index": count, "expression": StringName(parts[0].strip_edges()), "seconds": float(seconds)})
			continue
		bbcode.append(tag)
		if tag_name in STYLE_TAGS or (closing and tag_name == &"img"):
			continue
		if not closing and CHARACTER_TAGS.has(tag_name) and value.is_empty():
			text.append(String.chr(CHARACTER_TAGS[tag_name]))
		elif not closing and tag_name == &"char" and value.is_valid_hex_number():
			text.append(String.chr(value.hex_to_int()))
		elif not closing and tag_name == &"img":
			# An image is one character to the label; what's inside the tag is its path, which isn't shown.
			var image_end := line_text.find("[/img]", at)
			var path_end := image_end if image_end >= 0 else size
			bbcode.append(line_text.substr(at, path_end - at))
			at = path_end
			text.append(String.chr(OBJECT_CHARACTER))
		else:
			# A tag neither knows: the label shows it as written.
			text.append(tag)
			for i in tag.length() - 1:
				_add_character(parsed, speed, mood_stack.back(), voice_stack.back(), pending_pause)
				pending_pause = 0.0
			count += tag.length() - 1
		_add_character(parsed, speed, mood_stack.back(), voice_stack.back(), pending_pause)
		pending_pause = 0.0
		count += 1
	if not speed_stack.is_empty():
		parsed.warnings.append("[speed] left open at the end of the line")
	if mood_stack.size() > 1:
		parsed.warnings.append("[mood] left open at the end of the line")
	if voice_stack.size() > 1:
		parsed.warnings.append("[voice] left open at the end of the line")
	parsed.pauses.append(pending_pause)
	parsed.bbcode = "".join(bbcode)
	parsed.text = "".join(text)
	return parsed


static func _add_character(parsed: ParsedLine, speed: float, mood: StringName, voiced: bool, pause: float) -> void:
	parsed.speed_scales.append(speed)
	parsed.moods.append(mood)
	parsed.voiced.append(1 if voiced else 0)
	parsed.pauses.append(pause)
