# Written by Claude (claude-opus-5-5), 2026-11-21. History: abilities/CHANGELOG.md.
@tool
## The settings one variant of an ability has, shared by every pawn that uses it, such as "Goblin Swing": a Resource an ability node
## points at (ability spec 3).
##
## Each kind of ability has its own class with its settings added ([MeleeAttackDefinition]); a new one starts with the kind's defaults.
## Variants ([member Definition.based_on]) come from [Definition]. Read-only while playing: every pawn using it shares it. A pawn that
## needs other numbers uses another definition ([method AbilityBase.use_definition]), or gets them from stats and effects.
class_name AbilityDefinition
extends Definition

## The named action that starts it, such as &"jump". Empty: only the manager starts it, as the default locomotion.
@export var trigger_action: StringName = &"":
	set(value):
		trigger_action = value
		_changed(&"trigger_action", value)
## The gameplay event that starts it ([code]Tags.EVENT[/code]), by the same rules as a press: event.health.depleted for Death,
## event.hit.taken for the hit ability. The event's data is the ability's [member AbilityBase.trigger_data] as it starts (the hit, a
## push). Empty: no event starts it.
@export var trigger_event: StringName = &"":
	set(value):
		trigger_event = value
		_changed(&"trigger_event", value)
## What it is, as a tag such as &"ability.movement.jump". Used for lockouts. Empty: nothing can lock it out.
@export var category: StringName = &"":
	set(value):
		category = value
		_changed(&"category", value)
## More groups it belongs to besides category, such as &"ability.movement.advanced" for a dash. Lockouts, cancels and
## [method AbilityManager.action_for_tag] answer to all of them. They share one 64-bit mask with every other ability tag.
@export var extra_categories: Array[StringName] = []:
	set(value):
		extra_categories = value
		_changed(&"extra_categories", value)
## Which ability a press picks among those on one action: the highest that can start wins, then the first in the tree. Locomotion
## with a held action works the same. Effects can add to it (AbilityModifier, pawn spec 8.11).
@export var priority: int = 0:
	set(value):
		priority = value
		_changed(&"priority", value)
## Statuses it uses up when it starts: every effect on its own pawn that grants one of these tags, or a tag inside one, is removed
## (status.combo: any combo window). A combo follow-up needs a window in its [member start_requirements] and uses it up here; the
## window it opens next is an effect it applies after its hit. Removed on every machine that runs it, so it's predicted. Pawn spec 8.20.
@export var consumes: Array[StringName] = []:
	set(value):
		consumes = value
		_changed(&"consumes", value)
## A random offset, up to plus or minus this, added to priority when a press picks between abilities. 0: none. It comes from the tick's
## own random numbers ([DeterministicRandom]), so a replay picks the same ability. Locomotion ignores it.
@export var priority_jitter: float = 0.0:
	set(value):
		priority_jitter = value
		_changed(&"priority_jitter", value)
## How long it runs, in ticks at 60 a second. For an action, 0 means it happens at once. For locomotion, 0 means it runs as long as
## it's wanted.
@export_range(0, 3600, 1, "or_greater") var duration_ticks: int = 0:
	set(value):
		duration_ticks = value
		_changed(&"duration_ticks", value)
## Ticks at 60 a second after it stops before it can start again.
@export_range(0, 3600, 1, "or_greater") var cooldown_ticks: int = 0:
	set(value):
		cooldown_ticks = value
		_changed(&"cooldown_ticks", value)
## Categories that can't start, or steer, while this runs, such as &"ability.movement" for an attack that roots the pawn.
@export var locks_out: Array[StringName] = []:
	set(value):
		locks_out = value
		_changed(&"locks_out", value)
## Ticks at 60 a second a press waits if the ability can't start yet, such as jump pressed just before landing. 0: a press is tried
## once.
@export_range(0, 120, 1, "or_greater") var buffer_window_ticks: int = 0:
	set(value):
		buffer_window_ticks = value
		_changed(&"buffer_window_ticks", value)
## How hard it cancels a running ability it conflicts with (pawn spec 8.6): Walk 0, Jump 5, Sprint 10, Parry 10, MeleeAttack 15,
## Knockback 30, Dash 40, Death 1000.
@export var interrupt_priority: int = 0:
	set(value):
		interrupt_priority = value
		_changed(&"interrupt_priority", value)
## While it runs, a conflicting ability with at least this interrupt_priority cancels it; a weaker one is locked out. 100: only Death
## cancels it. MeleeAttack uses 15, so Dash cancels a swing and Sprint doesn't.
@export var interrupt_threshold: int = 100:
	set(value):
		interrupt_threshold = value
		_changed(&"interrupt_threshold", value)
## Categories that can always cancel it while it runs, whatever the interrupt numbers say, such as &"ability.movement.jump". A category covers
## its children, as in locks_out.
@export var cancelled_by: Array[StringName] = []:
	set(value):
		cancelled_by = value
		_changed(&"cancelled_by", value)
## On: locomotion (Walk, Sprint) doesn't run at all while this does, so it neither steers nor slows the pawn (Dash). Off: a locked-out
## locomotion still slows the pawn to a stop, as an attack that roots the pawn wants.
@export var pauses_locomotion: bool = false:
	set(value):
		pauses_locomotion = value
		_changed(&"pauses_locomotion", value)
## On: while it runs the pawn moves by physics ([code]move_and_slide[/code]), not the CrowdMover, so fast or forced moves such as Dash
## and Knockback collide properly. Pawn spec 8.22.
@export var needs_full_movement: bool = false:
	set(value):
		needs_full_movement = value
		_changed(&"needs_full_movement", value)
## Tags the pawn must own (all of, any of) and must not own (none of) for it to start, such as none of status.stunned. Only tags
## clients own too (ability, effect, status): the AI's own tags (ai.*) are owned only on the server, so a client would predict a
## start that doesn't happen. Empty: no tag rule.
@export var start_requirements: TagQuery:
	set(value):
		start_requirements = value
		_changed(&"start_requirements", value)
## Limited uses: how many times it can start before it has to wait for charges to come back. 0: no limit. The ability's own value
## can be changed while playing, for good or for a while ([method AbilityBase.set_max_charges], [method AbilityBase.add_max_charges_change]).
@export_range(0, 1000, 1, "or_greater") var max_charges: int = 0:
	set(value):
		max_charges = value
		_changed(&"max_charges", value)
## On: spent charges come back on their own, every charge_restore_ticks. Off: only a refill gives them back (revive, a reload).
@export var recharges: bool = false:
	set(value):
		recharges = value
		_changed(&"recharges", value)
## With recharges on: while any charges are spent, some come back every this many ticks (at 60 a second), counted from the first one
## spent.
@export_range(1, 36000, 1, "or_greater") var charge_restore_ticks: int = 600:
	set(value):
		charge_restore_ticks = value
		_changed(&"charge_restore_ticks", value)
## How many charges come back each time. Ignored when restore_all_charges is on.
@export_range(1, 1000, 1, "or_greater") var charges_restored: int = 1:
	set(value):
		charges_restored = value
		_changed(&"charges_restored", value)
## On: each restore gives back every spent charge, a full magazine.
@export var restore_all_charges: bool = false:
	set(value):
		restore_all_charges = value
		_changed(&"restore_all_charges", value)
## A tag the pawn owns while this ability has charges left (always, with no limit), such as status.has_ammo.ranged: what the AI's
## Keep Distance asks for. Empty: none.
@export var has_charges_tag: StringName = &"":
	set(value):
		has_charges_tag = value
		_changed(&"has_charges_tag", value)
## Effects on its own pawn when it starts (a combo boost), on every machine that runs it, rollback replays included, so an over-time
## one is predicted; their effectors fire on the authority only (pawn spec 16.7).
@export var start_effects: Array[Effect] = []:
	set(value):
		start_effects = value
		_changed(&"start_effects", value)
## Effects on its own pawn while it runs: applied as it starts (after start_effects) and removed as it ends, whatever their duration
## (a parry's stance, a dash's invulnerability). One meant to last the whole run has lasts_until_removed on. Empty: its kind's default
## (Dash: invulnerable for its first 11 ticks; Parry: parrying, 120 degrees wide). Only for an ability that runs for a while.
@export var running_effects: Array[Effect] = []:
	set(value):
		running_effects = value
		_changed(&"running_effects", value)
## Who its hits may hit and what they do (ability spec 13.2), for its swings and its projectiles: its target_effects and
## attacker_effects are what a hit does. Empty: its kind's default (a swing hits enemies, doing nothing; a ranged attack's projectile
## stops at the first). A sweep step or a timeline entry can name another.
@export var hit: HitDefinition:
	set(value):
		hit = value
		_changed(&"hit", value)
## For a stepped ability: when each step runs (ability spec 6.2), as entries in ticks from its start. Empty: its kind's default (a
## swing's windup, sweep and recovery), or its steps one after another.
@export var step_timeline: Array[TimelineEntry] = []:
	set(value):
		step_timeline = value
		_changed(&"step_timeline", value)
## For a stepped ability, the longest it can run, in ticks at 60 a second. It ends when no step runs, or at this. Ignored without steps.
@export_range(1, 6000, 1, "or_greater") var max_steps_ticks: int = 600:
	set(value):
		max_steps_ticks = value
		_changed(&"max_steps_ticks", value)
@export_group("Presentation")
## The clip its whole run plays on a character ([PawnAnimator]), unless a running step names its own. Empty: none. Presentation only:
## nothing simulated reads it.
@export var animation: ActionClip:
	set(value):
		animation = value
		_changed(&"animation", value)
## The cue fired as a run starts, and as it ends ([GameplayCues]), on every machine with a display. Empty: none.
@export var start_cue: StringName = &"":
	set(value):
		start_cue = value
		_changed(&"start_cue", value)
@export var end_cue: StringName = &"":
	set(value):
		end_cue = value
		_changed(&"end_cue", value)
@export_group("")


## The ability script a granted ability of this definition is made from ([method AbilityManager.grant_ability]): each kind's
## definition names its own; the base definition makes a plain [AbilityBase], a stepped ability its steps describe.
func ability_script() -> Script:
	return AbilityBase


## The name a granted ability of this definition takes: the definition file's name, in PascalCase ("fire_bolt.tres": FireBolt).
## Names set the decider's order, random numbers and rollback paths, so they never come from build order.
func ability_name() -> StringName:
	if resource_path != "":
		return StringName(resource_path.get_file().get_basename().to_pascal_case())
	return StringName(resource_name if resource_name != "" else "GrantedAbility")
