# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## The damage sense: a hit tells the AI someone attacked it, and roughly from where, even if it never saw them.
##
## A child of the pawn's [AISensingManager], listening to the AbilityManager's [signal AbilityManager.hit_arrived] (every hit that
## counts, blocked ones too). Each hit from a pawn it isn't friendly with (a neutral too) is a stimulus for the attacker:
## [member awareness_gain] and [member certainty_gain] (it knows something hit it, not exactly what), [member hostility_gain] (so a
## neutral that hits it turns hostile, to this pawn only), the attacker's position blurred more the further away it was, and the label
## [code]attacked_me[/code], so [code]target/attacked_me_at[/code] reads as ticks since it last hit. An unseen
## attacker becomes a memory entry the AI is fully aware of but unsure about: Alert, then Look Toward and Investigate toward roughly
## where it was, and Combat once it's seen. Threat from the damage is added as before ([member AIMemory.threat_per_damage]). The hit
## already wakes a decision. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "The damage sense".
class_name DamageSense
extends AISenseBase

## Hostility a hit adds to the attacker, 0 to 1: 1 makes a neutral that hits it hostile, to this pawn only.
@export_range(0.0, 1.0, 0.01) var hostility_gain := 1.0
## Awareness a hit gives, 0 to 1.
@export_range(0.0, 1.0, 0.01) var awareness_gain := 1.0
## Certainty a hit gives, 0 to 1: it knows something hit it, not exactly where the attacker is.
@export_range(0.0, 1.0, 0.01) var certainty_gain := 0.3
## Within this distance, in metres, the attacker's position is known exactly (a sword's reach).
@export_range(0.0, 100.0, 0.5, "or_greater") var exact_within := 3.0
## At this distance and beyond, in metres, the position's precision is [member far_precision].
@export_range(0.5, 500.0, 0.5, "or_greater") var far_distance := 25.0
## How exact the position is from [member far_distance] away: 1 exact, 0 anywhere within half the distance.
@export_range(0.0, 1.0, 0.01) var far_precision := 0.3

var _batch := AIStimulusBatch.new()
var _salt := 0


func _init() -> void:
	super()
	notices = Notices.NOT_FRIENDLY # a neutral that hits it is noticed: the hit is the act that brings it in


func attached() -> void:
	_salt = hash(String(name))
	var abilities := pawn.ability_manager if pawn else null
	if abilities and not abilities.hit_arrived.is_connected(_on_hit_arrived):
		abilities.hit_arrived.connect(_on_hit_arrived)


## Nothing to do on passes, so the AI batcher's call can take its pawn's ([AISenseBatch]); a subclass that does something there is
## left out of it.
func batch_kind() -> AISenseBase.BatchKind:
	return AISenseBase.BatchKind.NOTHING_ON_PASSES if get_script() == DamageSense else AISenseBase.BatchKind.NONE


## It senses hits as they arrive, not on full passes, so it needs no candidates from the job.
func full_pass_prepared(_job: Object, _tick: int) -> void:
	pass


func _on_hit_arrived(hit: HitInfo) -> void:
	if pawn == null or pawn.ai == null or pawn.ai.memory == null or not pawn.runs_ai_here():
		return
	var attacker := hit.attacker
	if not is_instance_valid(attacker) or not is_foe(attacker):
		return
	var at := attacker.global_position
	var distance := pawn.global_position.distance_to(at)
	var t := clampf((distance - exact_within) / maxf(far_distance - exact_within, 0.001), 0.0, 1.0)
	var precision := lerpf(1.0, far_precision, t)
	_batch.clear()
	_batch.add(attacker, awareness_gain, certainty_gain, blurred(at, precision, distance, hit.tick, _salt ^ EntityNumber.of(attacker)),
			precision, false, AIMemory.ATTACKED_ME, hostility_gain)
	pawn.ai.memory.apply(_batch, hit.tick)
