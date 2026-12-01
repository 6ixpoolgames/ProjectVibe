# Written by Claude (claude-opus-5-5), 2026-12-01. History: audio/CHANGELOG.md.
## A space that sounds different (Unreal's Audio Volume): a house, a hall, a cave. Give it a collision shape covering the space.
## [br][br]
## [b]Reverb:[/b] sounds inside it send a share to a shared reverb bus (Room, Hall or Cave), through Godot's area reverb, keeping
## their own bus and volume setting.[br]
## [b]Interior settings:[/b] when the listener and a sound are on different sides of its boundary, the sound is quieter and muffled:
## the street from inside a house, the house from the street. [AudioVolumeManager] applies them.[br]
## [b]Ambience:[/b] an optional loop (room tone, wind) that fades in while the listener is inside.[br]
## Where volumes overlap, the one with the highest [member Area3D.priority] counts, as in Unreal. It sits on its own physics layer
## ([constant LAYER]), so nothing else's queries meet it.
class_name AudioVolume
extends Area3D

## The physics layer (1 to 32) audio volumes are on; sounds in the world look for them there.
const LAYER := 20
## The group the sounds that heed audio volumes are in: [SoundManager]'s placed sounds and a placed dialogue voice.
const SOUNDS_GROUP := &"sounds_in_world"
## The group of volumes with an ambience, which [AudioVolumeManager] fades.
const AMBIENCE_GROUP := &"audio_volumes_with_ambience"

## Which reverb it adds.
enum Reverb { NONE, ROOM, HALL, CAVE }

## Its reverb: the shared bus sounds inside it send to.
@export var reverb := Reverb.ROOM
## How much of a sound inside it goes to the reverb, 0 to 1.
@export_range(0.0, 1.0, 0.05) var reverb_amount := 0.4
## Muffle sounds across its boundary (the interior settings below). Off: an open space, such as a field with only an ambience.
@export var interior := true
## A sound outside it, heard from inside: this much quieter, and muffled above this frequency.
@export_range(-40.0, 0.0, 0.5, "suffix:dB") var outside_heard_inside_db := -8.0
@export_range(200.0, 20000.0, 10.0, "suffix:Hz") var outside_heard_inside_cutoff_hz := 1500.0
## A sound inside it, heard from outside: this much quieter, and muffled above this frequency.
@export_range(-40.0, 0.0, 0.5, "suffix:dB") var inside_heard_outside_db := -10.0
@export_range(200.0, 20000.0, 10.0, "suffix:Hz") var inside_heard_outside_cutoff_hz := 1000.0
## How long the muffling takes to come and go as the listener or a sound crosses the boundary, in seconds.
@export_range(0.0, 2.0, 0.05, "suffix:s") var crossfade_seconds := 0.3
## A loop that plays while the listener is inside. Empty: none.
@export var ambience: AudioStream
## Its volume.
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var ambience_volume_db := -12.0
## How long it takes to fade in and out, in seconds.
@export_range(0.0, 5.0, 0.1, "suffix:s") var ambience_fade_seconds := 1.0

## The ambience's player, or null with no ambience.
var ambience_player: AudioStreamPlayer


func _ready() -> void:
	collision_layer = 1 << (LAYER - 1)
	collision_mask = 0
	monitoring = false
	monitorable = true
	reverb_bus_enabled = reverb != Reverb.NONE
	reverb_bus_name = [&"Master", AudioBuses.ROOM, AudioBuses.HALL, AudioBuses.CAVE][reverb]
	reverb_bus_amount = reverb_amount
	if ambience:
		ambience_player = AudioStreamPlayer.new()
		ambience_player.name = "Ambience"
		ambience_player.stream = ambience
		ambience_player.bus = AudioBuses.name_or_master(AudioBuses.SFX)
		ambience_player.volume_db = -80.0
		# Loops by starting again: a loop needs no import setting this way.
		ambience_player.finished.connect(ambience_player.play)
		add_child(ambience_player)
		add_to_group(AMBIENCE_GROUP)


## Makes [param player] heed audio volumes: their reverb and interior settings. [SoundManager] and a placed dialogue voice call it
## for their players.
static func heed(player: AudioStreamPlayer3D) -> void:
	player.area_mask |= 1 << (LAYER - 1)
	if not player.is_in_group(SOUNDS_GROUP):
		player.add_to_group(SOUNDS_GROUP)
