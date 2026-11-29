# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## Walks over to see what something half-noticed was.
##
## Allowed in Alert. Available while something is in memory and nothing is certain (Search handles certain ones): a glimpse, a sound,
## or an unseen attacker (the damage sense), when it walks to roughly where the hit came from. It walks
## (a MoveTo step, without sprinting) to the entry's last known position and heads for a new one if that moves more than
## [member AIInvestigateDefinition.repath_distance]. It succeeds on arriving and fails if there's no way there; its cooldown stops it
## walking to the same spot over and over.
## Design: pawn spec 10.7.
class_name AIInvestigateBehaviour
extends AIBehaviourBase

# Its settings, typed: [member AIBehaviourBase.settings] as its kind's definition.
var _kind_settings: AIInvestigateDefinition = null
var _goal := Vector3.ZERO


func make_default_definition() -> AIBehaviourDefinition:
	return AIInvestigateDefinition.new()


func _settings_changed() -> void:
	_kind_settings = settings as AIInvestigateDefinition


## Only for something half-noticed: something in memory, nothing certain.
func own_conditions() -> Array[AICondition]:
	return AIInputs.half_noticed_conditions()


func make_steps() -> Array[Step]:
	return [made_step(MoveToStep, &"MoveTo")]


func enter(context: AIManager) -> void:
	var point: Variant = context.point_of_interest()
	if point != null:
		_go(point)


func tick(context: AIManager) -> Status:
	var point: Variant = context.point_of_interest()
	if point == null:
		return Status.FAILED # forgotten
	if point.distance_to(_goal) > _kind_settings.repath_distance:
		_go(point)
	if is_step_running(&"MoveTo"):
		return Status.RUNNING
	var offset := _goal - pawn.global_position
	offset.y = 0.0
	return Status.SUCCEEDED if offset.length() <= _kind_settings.arrive_distance else Status.FAILED


func _go(point: Vector3) -> void:
	_goal = point
	start_step(&"MoveTo", {"goal": point})
