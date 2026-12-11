# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## One weighted term of an [AIQuery]'s score: a column's value, or how near the row's entity is, times a weight.
##
## A designer resource. The term reads [member column] of each row the way selectors do (faded numbers, ticks since at 60 a second,
## flags as 1 or 0); two names are worked out instead: [code]distance[/code] (flat metres to the row's last known position) and
## [code]nearness[/code] (1 at the pawn, falling to 0 at [member nearness_range] metres). Each setting sends [signal Resource.changed]
## when set, so a query using it reads it again. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Queries".
## [codeblock]
## AIQueryTerm.make(&"awareness", 1.0)
## AIQueryTerm.make(&"nearness", 0.5, 25.0)
## [/codeblock]
class_name AIQueryTerm
extends Resource

## The column it reads, or [code]distance[/code] or [code]nearness[/code].
@export var column: StringName = &"awareness":
	set(value):
		column = value
		emit_changed()
## What the value is multiplied by.
@export var weight := 1.0:
	set(value):
		weight = value
		emit_changed()
## For [code]nearness[/code]: the distance, in metres, at which nearness is 0. Usually the sight range.
@export_range(0.5, 500.0, 0.5, "or_greater") var nearness_range := 25.0:
	set(value):
		nearness_range = value
		emit_changed()

## The worked-out column: flat metres to the row's last known position.
const DISTANCE := &"distance"
## The worked-out column: 1 at the pawn, 0 at nearness_range.
const NEARNESS := &"nearness"


## A term for code.
static func make(column_name: StringName, term_weight := 1.0, range_metres := 25.0) -> AIQueryTerm:
	var term := AIQueryTerm.new()
	term.column = column_name
	term.weight = term_weight
	term.nearness_range = range_metres
	return term
