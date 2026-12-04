# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## Makes faces act out dialogue: the speaker's face takes the line's moods and its [code][face][/code] cues, and its mouth
## moves with the voice.
##
## Put one beside a [DialogueBox] (or a game's own box built on a [DialogueTextRevealer]) and tell it whose face is whose
## with [method add_face]. From then on, for the speaker of each line:[br]
## - the line's mood, and each [code][mood][/code] edge the text crosses, sets the face's mood ([method expression_for]);[br]
## - [code][face=smirk][/code] holds that expression until the next mood or cue; [code][face=wink,1.5][/code] plays it
##   over the mood for that many seconds;[br]
## - each syllable the voice sounds opens the mouth for as long as it is heard, timed on the voice's own audio clock. A
##   line with no voice (the speaker has none, or the player turned voices off) flaps the mouth while its text reveals.[br]
## The face goes back to how it was when the player moves past the line. A speaker with no face here is left alone.
## [br]It only listens: the dialogue system knows nothing of faces. Cosmetic, like the face itself.
## [br]The mouth has an open and a wide-open shape only; shapes per sound wait for the voice to say which sound it makes.
class_name FaceDialogueLink
extends Node

## The dialogue box to follow. Its revealer and voice are used unless those are set here.
@export var box: DialogueBox
## For a game with its own box: the revealer to follow.
@export var revealer: DialogueTextRevealer
## For a game with its own box: the voice the mouth keeps time with. None: mouths flap while text reveals.
@export var voice: DialogueVoice
## Which expression each dialogue mood shows, for every face: [code]{&"angry": &"callout"}[/code]. A face's own table
## ([method add_face]) comes first. A mood in neither that the face's set has an expression named for shows that one.
@export var mood_expressions: Dictionary[StringName, StringName] = {}
@export_group("Mouth")
## The mouth shape a syllable shows.
@export var syllable_shape: StringName = &"small_o"
## The mouth shape a loud syllable shows.
@export var loud_shape: StringName = &"shout"
## How loud a syllable is before it counts as loud ([member VoiceEvent.loudness]; 1 is the voice's usual).
@export_range(1.0, 3.0, 0.01) var loud_from := 1.2
## How much of a syllable's length the mouth stays open, so it shuts between syllables. One that runs into the next
## ([member VoiceEvent.joins_next]) stays open throughout.
@export_range(0.2, 1.0, 0.01) var open_share := 0.7

# Who has a face: the speaker -> [the FaceAnimator, its own mood table].
var _faces: Dictionary[DialogueSpeaker, Array] = {}
var _speaker: DialogueSpeaker
# The mood the speaking face had before its line, to give back after.
var _mood_before: StringName = &""


func _ready() -> void:
	if box:
		if revealer == null:
			revealer = box.revealer
		if voice == null:
			voice = box.voice
		box.line_finished.connect(func(_line: DialogueLine) -> void: _rest())
	if revealer == null:
		push_warning("FaceDialogueLink has no box or revealer to follow.")
		return
	revealer.line_started.connect(_on_line_started)
	revealer.mood_changed.connect(_on_mood_changed)
	revealer.face_cue_reached.connect(_on_face_cue_reached)
	revealer.reveal_skipped.connect(_on_reveal_skipped)
	revealer.reveal_finished.connect(_on_reveal_finished)
	if voice:
		voice.syllable_started.connect(_on_syllable_started)


## [param speaker]'s lines are acted by [param face] from now on. [param own_mood_expressions]: this character's own
## mood-to-expression table, which comes before [member mood_expressions].
func add_face(speaker: DialogueSpeaker, face: FaceAnimator, own_mood_expressions: Dictionary[StringName, StringName] = {}) -> void:
	if speaker == _speaker:
		_rest()
	_faces[speaker] = [face, own_mood_expressions]


## [param speaker]'s lines move no face any more.
func remove_face(speaker: DialogueSpeaker) -> void:
	if speaker == _speaker:
		_rest()
	_faces.erase(speaker)


## The face that acts [param speaker]'s lines, or null.
func face_of(speaker: DialogueSpeaker) -> FaceAnimator:
	if speaker == null or not _faces.has(speaker):
		return null
	var face: FaceAnimator = _faces[speaker][0] if is_instance_valid(_faces[speaker][0]) else null
	return face


## The expression [param speaker]'s face shows for a dialogue [param mood]: from their own table, else
## [member mood_expressions], else the expression of that name in their face set, else empty (their face as it was).
func expression_for(speaker: DialogueSpeaker, mood: StringName) -> StringName:
	var face := face_of(speaker)
	if face == null or mood == &"":
		return &""
	var own: Dictionary = _faces[speaker][1]
	if own.has(mood):
		return own[mood]
	if mood_expressions.has(mood):
		return mood_expressions[mood]
	if face.face_set and face.face_set.expressions.has(mood):
		return mood
	return &""


func _on_line_started(line: DialogueLine) -> void:
	_rest()
	var face := face_of(line.speaker)
	if face == null:
		return
	_speaker = line.speaker
	_mood_before = face.mood
	# With no voice to keep time with, the mouth flaps for as long as the text reveals.
	face.talking = not _is_voiced(line)


func _on_mood_changed(mood: StringName) -> void:
	var face := face_of(_speaker)
	if face:
		var expression := expression_for(_speaker, mood)
		face.mood = expression if expression != &"" else _mood_before


func _on_face_cue_reached(expression: StringName, seconds: float) -> void:
	var face := face_of(_speaker)
	if face == null:
		return
	if seconds > 0.0:
		face.play_expression(expression, TickDriver.reference_ticks(seconds))
	else:
		face.mood = expression


func _on_syllable_started(event: VoiceEvent, start_frame: int, end_frame: int) -> void:
	var face := face_of(_speaker)
	if face == null:
		return
	# The voice queues a syllable a little before it is heard; the mouth waits the same time.
	var starts_in := voice.seconds_until(start_frame)
	var lasts := voice.seconds_until(end_frame) - starts_in
	if not event.joins_next:
		lasts *= open_share
	face.open_mouth(loud_shape if event.loudness >= loud_from else syllable_shape,
		TickDriver.seconds_to_ticks(starts_in), maxi(2, TickDriver.seconds_to_ticks(lasts)))


func _on_reveal_skipped() -> void:
	var face := face_of(_speaker)
	if face:
		face.close_mouth() # the voice is cut off with the skip


func _on_reveal_finished() -> void:
	var face := face_of(_speaker)
	if face:
		face.talking = false


# The speaking face goes back to how it was before its line.
func _rest() -> void:
	var face := face_of(_speaker)
	if face:
		face.talking = false
		face.close_mouth()
		face.clear_expression()
		face.mood = _mood_before
	_speaker = null


func _is_voiced(line: DialogueLine) -> bool:
	return voice != null and line.speaker != null and line.speaker.voice_profile() != null \
		and revealer.player_settings_in_use().voice_on
