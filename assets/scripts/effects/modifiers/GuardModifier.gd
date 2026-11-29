# Written by Claude (claude-opus-5-5), 2026-11-30. History: effects/CHANGELOG.md.
## Guarding: while its effect lasts, hits from the front take less damage, and a push under the threshold doesn't push. An
## [EffectModifier].
##
## A parry's front ([ParryModifier]) with a guard's numbers instead of a deflect: put it in an effect that grants status.guarding, such
## as a parry's running effect, which lasts as long as the button is held. The hit ability ([ReceiveHitAbility]) asks it about a hit
## from within [member ParryModifier.front_degrees] that no parry deflected: the hit's damage effects lose [member damage_reduction],
## and its knockback is held if its strength ([method HitInfo.knockback_priority]) is under [member threshold]. A stronger push breaks
## the guard: it lands, and its Knockback interrupts the guard. Hits from the sides and back land in full. Pawn spec 8.20.
class_name GuardModifier
extends ParryModifier

## The strongest push it holds is one under this; at or past it the push lands, interrupting the guard (HeavySmash, 55, breaks a guard).
@export_range(0, 1000, 1, "or_greater") var threshold := 50
## What it takes off a hit's damage effects (0.7: 70%), on top of the pawn's resistances; a guard that breaks still takes it off.
@export_range(0.0, 1.0, 0.01) var damage_reduction := 0.7


func add_held(totals: ModifierTotals, _stacks: int) -> void:
	totals.guards.append(self)
