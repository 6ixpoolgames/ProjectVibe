# Written by Claude (claude-opus-5-5), 2026-11-29. History: steps/CHANGELOG.md.
## Runs an AI query and writes the winner to the blackboard, for the steps after it: pick cover, then walk there.
##
## Runs [member query] ([AIQuery]) once as it starts and is done on its first tick; [method AIQuery.write_result] puts the winner's
## entity number in the blackboard's [member AIQuery.writes] column and its last known position in [code]<writes>_position[/code], so a
## following step takes either through a selector ([member Step.selected_values]: a MoveTo's [code]{"goal": "self/cover_position"}[/code],
## a Follow's [code]{"target": "self/cover"}[/code]) or code reads them. The
## blackboard's last answer counts as the current choice, so the query's switch margin keeps the AI from flicking between two near-equal
## rows across runs. With [member fails_when_none] it fails when nothing wins, ending the run. AI behaviours only (the pawn's AI is
## asked). Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Steps that use memory".
class_name RunQueryStep
extends Step

## The query it runs.
@export var query: AIQuery
## On: it fails (ending the whole run) when no row wins.
@export var fails_when_none := false

## The row that won this run's query, in its table; -1 for none. For code after it.
var result_row := -1


func enter() -> void:
	result_row = -1
	var context := pawn.ai if pawn else null
	if context == null or query == null:
		return
	var current := -1
	if context.blackboard and query.writes != &"":
		var column: int = context.blackboard.column_index(query.writes)
		if column >= 0:
			current = context.blackboard.entity_value_at(AIManager.BLACKBOARD_ROW, column)
	result_row = query.run(context, context.current_tick, current)
	query.write_result(context, result_row, context.current_tick)


func tick(_dt: float) -> Status:
	return Status.FAILED if fails_when_none and result_row < 0 else Status.DONE
