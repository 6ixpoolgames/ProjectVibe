# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The dialogue voice: speaks the line a [DialogueTextRevealer] is revealing, in the speaker's [VoiceProfile], on the Voice bus.
##
## When a line starts it splits it into syllables ([SyllableSplitter]) and works out their events ([VoiceScheduler]); each frame it
## hands the [VoiceSynth] the events the line's clock is about to reach, and keeps the audio a little ahead ([member lead_seconds]).
## It follows the clock, not the reveal signals, so the voice never piles up:[br]
## - a skip fades the voice out and drops the rest of the line;[br]
## - of several syllables passed in one frame (fast-forward, a slow frame), only the latest sounds, and the rate cap holds in real
## seconds, so fast-forwarding never crams;[br]
## - one syllable sounds at a time, and a new line fades the last one's tail out first.[br]
## A line with no speaker, a speaker with [member DialogueSpeaker.has_voice] off, or the player's voice off, is silent.
## [br][br]
## In the world: with [member speaker_node] set (the character talking), the voice comes from it, fading with distance
## ([member attenuation]) and quieter and duller from behind ([member facing_cone]); a game sets it as a conversation starts. Empty,
## it plays flat, as narration does. Which of the two is decided as each line starts.
class_name DialogueVoice
extends Node

## A syllable was queued to sound, from [param start_frame] to [param end_frame] of the synthesizer's frames: for mouth movement.
signal syllable_started(event: VoiceEvent, start_frame: int, end_frame: int)

## The revealer whose lines it speaks.
@export var revealer: DialogueTextRevealer
## How far ahead the audio is rendered, in seconds: the voice's delay behind the text. Lower is tighter, but too low can stutter
## on a slow frame.
@export_range(0.02, 0.25, 0.005, "suffix:s") var lead_seconds := 0.06
## The frames a second it renders at.
@export_range(8000.0, 48000.0, 1.0, "suffix:Hz") var mix_rate := 22050.0
## The character speaking, whose position and facing the voice comes from. Empty: the voice plays flat (narration, a radio).
@export var speaker_node: Node3D
## How the voice fades with distance from its speaker. Empty: the base's voice preset ([constant VOICE_ATTENUATION]).
@export var attenuation: SoundAttenuation
## Where on the speaker the voice comes from (its mouth), from its origin, in its own space.
@export var mouth_offset := Vector3(0.0, 1.6, 0.0)
## How wide a cone in front of the speaker hears the voice in full, in degrees; outside it, it's quieter and duller. 180 or more:
## the same all round.
@export_range(1.0, 360.0, 1.0, "suffix:°") var facing_cone := 120.0
## How much quieter (dB, as a low-pass) the voice is outside the facing cone.
@export_range(-40.0, 0.0, 0.5, "suffix:dB") var behind_db := -10.0

## The voice preset used when [member attenuation] is empty.
const VOICE_ATTENUATION := "res://assets/audio/attenuation/voice.tres"

## The synthesizer making its sound.
var synth: VoiceSynth
## The line's voice events, in order.
var events: Array[VoiceEvent] = []
## The voice the line is spoken in, or null when silent.
var profile: VoiceProfile = null
## The player its sound comes out of: an [AudioStreamPlayer] (flat) or an [AudioStreamPlayer3D] (from its speaker).
var player: Node

var _next := 0
var _last_note_frame := -1000000000
var _playback: AudioStreamGeneratorPlayback = null
var _capacity := 0


func _ready() -> void:
	# After the box has moved its revealer's clock on this frame.
	process_priority = 10
	synth = VoiceSynth.new(null, mix_rate)
	_use_player(false)
	if revealer:
		revealer.line_started.connect(_on_line_started)
		revealer.reveal_skipped.connect(stop_voice)


# The audio server holds a playing stream's playback; stopping lets it go, or it outlives the voice.
func _exit_tree() -> void:
	_playback = null
	if player:
		player.call(&"stop")


## True while the voice comes from a speaker in the world.
func is_placed() -> bool:
	return player is AudioStreamPlayer3D


# Plays through a flat or a placed player, making a new one when that changes (at a line's start: the generator's queued audio
# goes with the old one). Its stream renders live, so the player keeps playing between lines.
func _use_player(placed: bool) -> void:
	if player and is_placed() == placed:
		return
	if player:
		player.call(&"stop")
		player.queue_free()
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = mix_rate
	generator.buffer_length = maxf(0.25, lead_seconds * 3.0)
	player = AudioStreamPlayer3D.new() if placed else AudioStreamPlayer.new()
	player.name = "Player"
	player.set(&"stream", generator)
	player.set(&"bus", AudioBuses.name_or_master(AudioBuses.VOICE))
	add_child(player)
	if placed:
		var spatial := player as AudioStreamPlayer3D
		var fade: SoundAttenuation = attenuation if attenuation else load(VOICE_ATTENUATION) as SoundAttenuation
		if fade:
			fade.apply(spatial)
		spatial.emission_angle_enabled = facing_cone < 180.0
		spatial.emission_angle_degrees = clampf(facing_cone / 2.0, 0.1, 90.0)
		spatial.emission_angle_filter_attenuation_db = behind_db
		AudioVolume.heed(spatial) # a voice in a room echoes, and is muffled through its walls
		_follow_speaker()
	player.call(&"play")
	_playback = player.call(&"get_stream_playback") as AudioStreamGeneratorPlayback
	_capacity = _playback.get_frames_available() if _playback else 0


# A placed voice sits at its speaker's mouth, facing the way it faces (a node's front is -Z, as the player's cone is).
func _follow_speaker() -> void:
	var spatial := player as AudioStreamPlayer3D
	if spatial and is_instance_valid(speaker_node) and speaker_node.is_inside_tree():
		spatial.global_transform = Transform3D(speaker_node.global_basis.orthonormalized(), speaker_node.global_transform * mouth_offset)


func _process(delta: float) -> void:
	_follow_speaker()
	var filled := _capacity - _playback.get_frames_available() if _playback else 0
	schedule_notes(delta, synth.frame - filled)
	if _playback:
		var wanted := roundi(lead_seconds * mix_rate) - filled
		if wanted > 0:
			_playback.push_buffer(synth.render(wanted))


## Fades the voice out and drops the rest of the line. A skip, a stopped box, or a new line does this.
## How long until [param audio_frame] (a frame of [member synth], as [signal syllable_started] gives) is heard, in seconds: the frames
## still to render plus those already waiting in the audio buffer. 0 if it's already playing. For keeping something in step with
## the voice, such as a face's mouth.
func seconds_until(audio_frame: int) -> float:
	var buffered := _capacity - _playback.get_frames_available() if _playback else 0
	return maxf(0.0, float(audio_frame - synth.frame + buffered) / mix_rate)


func stop_voice() -> void:
	synth.fade_out()
	_next = events.size()


## Works out the rest of the line's voice again from the profile as it is now, so a change to it is heard mid-line (a voice
## tuner calls this as its sliders move). The tone's own settings (waveform, vowels, consonants, vibrato, volume) are read as each
## sound is made and need no call; pitch and the speech melody are planned when the line starts, so they need this.
func reschedule() -> void:
	if profile == null or revealer == null or revealer.parsed == null:
		return
	synth.set_profile(profile)
	events = VoiceScheduler.schedule_events(SyllableSplitter.split(revealer.parsed), revealer.schedule, profile)
	_next = 0
	while _next < events.size() and events[_next].start <= revealer.clock:
		_next += 1


## Queues the syllables the line's clock is about to reach. [param play_frame] is the synthesizer frame being heard now;
## [param delta] the frame's length, which sets how late a syllable may be and still sound. What [method _process] does each frame.
func schedule_notes(delta: float, play_frame: int) -> void:
	if revealer == null or profile == null or revealer.schedule == null:
		return
	var speed := maxf(revealer.clock_speed, 0.001)
	var clock := revealer.clock
	var late_allowed := maxf(0.02, delta * 1.5)
	var min_gap := roundi(mix_rate / profile.max_syllables_per_second)
	while _next < events.size():
		var event := events[_next]
		if event.start > clock + lead_seconds * speed:
			break
		_next += 1
		# Of several the clock has already passed, only the latest may sound.
		if _next < events.size() and events[_next].start <= clock:
			continue
		var ahead := (event.start - clock) / speed
		if ahead < -late_allowed:
			continue
		var start_frame := play_frame + roundi(maxf(ahead, 0.0) * mix_rate)
		if start_frame - _last_note_frame < min_gap:
			continue
		var seconds := event.duration / speed
		if _next < events.size():
			seconds = minf(seconds, (events[_next].start - event.start) / speed)
		if seconds < profile.syllable_length_min:
			continue
		var span := synth.add_note(event, start_frame, seconds)
		_last_note_frame = span.x
		syllable_started.emit(event, span.x, span.y)


func _on_line_started(line: DialogueLine) -> void:
	synth.fade_out()
	events.clear()
	_next = 0
	profile = line.speaker.voice_profile() if line.speaker else null
	if profile == null or not revealer.player_settings_in_use().voice_on:
		profile = null
		return
	_use_player(is_instance_valid(speaker_node))
	synth.set_profile(profile)
	player.set(&"bus", AudioBuses.name_or_master(profile.bus))
	events = VoiceScheduler.schedule_events(SyllableSplitter.split(revealer.parsed), revealer.schedule, profile)
