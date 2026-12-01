# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## Which clip an action plays on a character, and how: named by an ability, one of its steps, or a status effect (a held pose).
##
## Data only, like Unreal's montage choice: the clip by name in the character's library ([CharacterLook]), the body part it plays on
## ([member slot]), how its length fits the action ([member fit]), its blend times, and the VFX cues its markers fire. The clip's time
## comes from the action's ticks, so a rollback, a late snapshot, joining mid-swing and replay seeking all land on the right frame.
## Design: docs/animation/ANIMATION_PROPOSAL.md, sections 3 and 4.
class_name ActionClip
extends Resource

## Where the clip plays: the whole body, or the spine and arms over the legs' walking (casting on the move).
enum Slot { FULL_BODY, UPPER_BODY }
## How the clip's length fits the action: stretched to the action's own length (a swing's windup to recovery), played at its own
## speed and held on its last frame, or looped while the action runs (a held shield).
enum Fit { STRETCH, NATURAL, LOOP }

## The clip's name in the character's animation library, such as &"CastMissile". Empty: nothing plays.
@export var clip: StringName = &""
## Where it plays. See [enum Slot].
@export var slot := Slot.FULL_BODY
## How its length fits the action. See [enum Fit]. A STRETCH clip on an action with no end of its own plays as NATURAL.
@export var fit := Fit.STRETCH
## How fast a NATURAL or LOOP clip plays: 1 is as authored.
@export_range(0.05, 10.0, 0.05, "or_greater") var speed := 1.0
## Seconds it takes to blend in as the action starts, and out as it ends.
@export_range(0.0, 2.0, 0.01, "or_greater") var blend_in_seconds := 0.1
@export_range(0.0, 2.0, 0.01, "or_greater") var blend_out_seconds := 0.15
## The VFX cues its markers fire: marker name -> cue tag, such as {&"release": &"cue.ability.magic_missile.release"}. Each fires once
## per run of the action, where there's a display ([GameplayCues]).
@export var marker_cues: Dictionary[StringName, StringName] = {}


## True if this names a clip to play.
func plays() -> bool:
	return clip != &""
