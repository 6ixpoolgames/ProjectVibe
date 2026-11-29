# Written by Claude (claude-opus-5-5), 2026-11-15. History: abilities/CHANGELOG.md.
## Parry and guard on one button: a perfect parry, then a parry, then a guard while the button is held.
##
## Pressed, it starts its start effects, both timed: a perfect parry for 4 ticks (status.parrying, a [ParryModifier] that deflects any
## attack from the front but an unparryable one) and a parry for the window (duration, 21 ticks; one that deflects pushes up to 60,
## everything today). Its running effect is the guard (status.guarding, a [GuardModifier]), held while it runs: its Parry step for
## the window, then its Guard step while the button is held, up to guard_max_ticks. A deflected hit does nothing and the attacker is
## pushed back; a guarded one loses 70% of its damage and doesn't push unless its push breaks the guard (50). It turns the pawn toward
## where it looks and holds it still; a knockback that gets through or a dash ends it, then a 90-tick cooldown. A client sees its own
## parry and guard at once; a hit's result arrives in snapshots.
## Design: pawn spec 8.15, 16.7.
class_name ParryAbility
extends AbilityBase

# Its settings with their own type: the same object as settings.
var _parry: ParryDefinition = null
# The default running effect, made once and shared: an effect made in code is recognised by its name, so there's one.
static var _default_effects: Array[Effect] = []

# Its settings, read from its definition (ability spec 3). Writing one is for a script's _init(); see AbilityBase._set.


## Its kind's defaults: a new [ParryDefinition].
func make_default_definition() -> AbilityDefinition:
	return ParryDefinition.new()


func _settings_changed() -> void:
	super()
	_parry = settings as ParryDefinition


# Its default steps: the parry window, then the guard while held. Named the same everywhere, so a definition's timeline can name them.
func _make_default_steps() -> void:
	var window := WaitStep.new()
	window.name = "Parry"
	add_child(window)
	var guarding := WaitStep.new()
	guarding.name = "Guard"
	guarding.ends_when_released = true # its action, parry
	add_child(guarding)


## The timeline for the steps it made: the parry window, then the guard.
func default_timeline() -> Array[TimelineEntry]:
	if not _made_default_steps:
		return []
	return [TimelineEntry.at(&"Parry"), TimelineEntry.after_end_of(&"Guard", &"Parry")]


# Copies its settings onto the steps it made.
func _sync_default_steps() -> void:
	(get_node(^"Parry") as WaitStep).length_ticks = _parry.duration_ticks
	(get_node(^"Guard") as WaitStep).length_ticks = maxi(_parry.guard_max_ticks, 1)


func tick(dt: float) -> void:
	# yaw rolls back and look_yaw is input, so a replay turns the same way.
	if _parry.turn_degrees_per_second > 0.0:
		pawn.yaw = rotate_toward(pawn.yaw, look_yaw(), deg_to_rad(_parry.turn_degrees_per_second) * dt)


## Its parry's front: the first [ParryModifier] (a guard is one) in its start or running effects, or null. The debug drawing reads the
## front's width from it.
func guard() -> ParryModifier:
	for effect in settings.start_effects + running_effects_now():
		for modifier in effect.modifiers if effect else []:
			if modifier is ParryModifier:
				return modifier
	return null


## With no running effects of its own, a Parry guards 120 degrees wide, from a push of 50.
func default_running_effects_now() -> Array[Effect]:
	if _default_effects.is_empty():
		_default_effects.append(Effect.make_guarding())
	return _default_effects
