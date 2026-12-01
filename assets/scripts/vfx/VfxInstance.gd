# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## One cue playing: which cue, for whom, from which tick, and the effect drawing it. [VfxManager] makes them; a game keeps one to
## release a held cue or to read whether it's still playing.
class_name VfxInstance
extends RefCounted

## What identifies it on every machine: the source, the cue and the start tick. A second play with the same key is the same cue.
var key := ""
var cue: VfxCueDefinition = null
## The pawn (or other node) it plays for. May be freed while it plays.
var source: Node3D = null
## The tick the cue started on: the effect's time is measured from it, so a late arrival or a replay seek draws the right frame.
var start_tick := 0
## The seed its particles use, the same on every machine for the same key.
var seed := 0
## The effect's player node, or null where nothing draws (a dedicated server, a headless test) or once it's gone.
var player: Node3D = null
## The budget class it counts against.
var budget: VfxBudget = null
## Off from a rollback that went back past its start until the re-run plays it again, or the watcher finds its ability's start
## again: one still off afterwards was predicted wrongly and fades out.
var confirmed := true
## Played again while a rollback re-ran ticks, so the re-run confirms it.
var replayed := false
## Whether a rollback past its start re-checks it. Off for tag cues, which can't be sent again.
var rechecked := true
## Nodes made to carry its socket (bone attachments), freed with it.
var attachments: Array[Node] = []
## The tick a one-shot ends on, worked out from its effect's duration, so it ends on time where nothing draws it. -1: held or looping.
var ends_at := -1
## Released (a held cue told to let go) or ended (faded or cut).
var released := false
var ended := false


func is_playing() -> bool:
	return not ended and (player == null or is_instance_valid(player))
