# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## One filter of an [AIQuery]: a row is considered only if this column is at least a value.
##
## A designer resource. The column is read the way selectors read it (faded numbers, ticks since at 60 a second, flags as 1 or 0,
## worked-out columns such as hostility). A filter on a column the table hasn't got never passes. Each setting sends
## [signal Resource.changed] when set, so a query using it reads it again. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Queries".
class_name AIQueryFilter
extends Resource

## The column it reads.
@export var column: StringName = &"awareness":
	set(value):
		column = value
		emit_changed()
## The lowest value a row can have and pass.
@export var at_least := 0.3:
	set(value):
		at_least = value
		emit_changed()
## Another column that passes the row too, at the same value: either is enough (the target query: hostility or disposition). Empty:
## only [member column].
@export var or_column: StringName = &"":
	set(value):
		or_column = value
		emit_changed()


## A filter for code.
static func make(column_name: StringName, value: float, or_column_name: StringName = &"") -> AIQueryFilter:
	var filter := AIQueryFilter.new()
	filter.column = column_name
	filter.at_least = value
	filter.or_column = or_column_name
	return filter
