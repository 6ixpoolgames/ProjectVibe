# Written by Claude (claude-opus-5-5), 2026-11-21. History: abilities/CHANGELOG.md.
@tool
## A parry's settings.
##
## A new one starts with the kind's defaults; see [AbilityDefinition] for variants. The Parry node reads it.
class_name ParryDefinition
extends AbilityDefinition

## How long the button may be held as a guard after the parry, in ticks at 60 a second (its Guard step). Let go, and the guard ends.
@export_range(0, 6000, 1, "or_greater") var guard_max_ticks: int = 300:
	set(value):
		guard_max_ticks = value
		_changed(&"guard_max_ticks", value)
## How fast it turns toward where the pawn looks while it runs, in degrees per second. 0: it doesn't turn.
@export_range(0.0, 3600.0, 10.0, "or_greater") var turn_degrees_per_second: float = 900.0:
	set(value):
		turn_degrees_per_second = value
		_changed(&"turn_degrees_per_second", value)


func _init() -> void:
	super()
	trigger_action = &"parry"
	category = Tags.ABILITY.COMBAT_PARRY
	duration_ticks = 21 # the parry window (its Parry step), then the guard while held
	# One button, three phases (pawn spec 8.20): a perfect parry (4 ticks, deflects any attack but an unparryable one), a parry for
	# the rest of the window (deflects pushes up to 60: everything today), and a guard while the button is held.
	start_effects = [load(PERFECT_PARRY), load(PARRY_WINDOW)]
	running_effects = [load(GUARD)]
	cancelled_by = [Tags.ABILITY.MOVEMENT_DASH] # a dash gets out of a guard, whatever the numbers
	start_cue = &"cue.ability.parry" # VFX's parry flash; the guard's held effect is its stance's cue.status.guard
	cooldown_ticks = 90
	locks_out = [Tags.ABILITY.MOVEMENT, Tags.ABILITY.COMBAT]
	interrupt_priority = 10
	interrupt_threshold = 20


func ability_script() -> Script:
	return ParryAbility


const PERFECT_PARRY := "res://assets/scripts/resources/effects/parry_perfect.tres"
const PARRY_WINDOW := "res://assets/scripts/resources/effects/parry_stance.tres"
const GUARD := "res://assets/scripts/resources/effects/guard_stance.tres"
