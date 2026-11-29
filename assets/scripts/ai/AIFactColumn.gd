# Written by Claude (claude-opus-5-5), 2026-11-28. History: ai/CHANGELOG.md.
## One column of a fact table ([AIFactTables]): what it holds, how a write changes it, and how it fades.
##
## A designer resource. A fact table has a row per known entity and a column per fact about it: [code]awareness[/code],
## [code]last_known[/code], [code]threat[/code], or a game's own ([code]weak_to_fire[/code]). Columns are data, so a game's own column
## needs no code. The write rule says what a write does with the value already there; a number column can fade, worked out when read
## from the tick it was last written. Design: pawn spec 16.6; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "The fact table".
## [codeblock]
## var awareness := AIFactColumn.number(&"awareness", AIFactColumn.WriteRule.ADD, 0.0, 1.0)
## awareness.fade = my_fade_profile
## awareness.fade_delay_ticks = 300
## [/codeblock]
class_name AIFactColumn
extends Resource

## What a column holds.
enum Type {
	NUMBER, ## a float
	TICKS, ## a tick, -1 for never; selectors read it as ticks since
	POSITION, ## a point in the world
	FLAG, ## true or false
	TAGS, ## owned tags as bits, one word per tag category
	ENTITY, ## an entity number, -1 for none
}

## What a write does with the value already there.
enum WriteRule {
	ADD, ## adds to the value now (faded), kept within min_value and max_value. Numbers only
	KEEP_LARGER, ## keeps the larger of the value now (faded) and the one written. Numbers and ticks
	OVERWRITE, ## replaces it. Any type
	ADD_TAGS, ## adds the written tags to those already there. Tags only
	MARK_TICK, ## writes the current tick, whatever value is given: "when did this last happen". Ticks only
}

## The column's name, which selectors and code use: [code]awareness[/code], [code]last_known[/code].
@export var name: StringName = &""
## What it holds.
@export var type := Type.NUMBER
## What a write does with the value already there. A rule that doesn't suit the type is a mistake: the table warns and overwrites.
@export var write_rule := WriteRule.OVERWRITE
## What a new row gets, for a number column.
@export var default_number := 0.0
## The lowest a number column goes, after any write.
@export var min_value := 0.0
## The highest a number column goes, after any write. INF for no cap.
@export var max_value := INF
## A number column fades after its last write: its written value times this profile's value. Empty: no fade.
@export var fade: FadeProfile
## Ticks (at 60 a second) the value holds after its last write before the fade starts.
@export_range(0, 36000, 1, "or_greater") var fade_delay_ticks := 0
## A ticks column holding a deadline: while the current tick is at or before it, this column doesn't fade (memory's "still in view").
## Empty: never held.
@export var held_by: StringName = &""
## Another column that picks a second fade: if its value is 1 or more (a flag: true) when this column is written,
## [member alternative_fade] and [member alternative_fade_delay_ticks] are used until the next write (a fade for rows seen while
## certain, another for the rest). Picked at the write, so a fade never jumps when the other column changes later. Empty: one fade.
@export var alternative_when: StringName = &""
## The fade used while [member alternative_when] is 1 or more.
@export var alternative_fade: FadeProfile
## The delay used while [member alternative_when] is 1 or more, in ticks at 60 a second.
@export_range(0, 36000, 1, "or_greater") var alternative_fade_delay_ticks := 0
## Written to replays (step 8c), on disk only. Never sent to clients: memory stays on the server.
@export var recorded := false


## A number column, for code.
static func number(column_name: StringName, rule := WriteRule.OVERWRITE, default_value := 0.0, cap := INF) -> AIFactColumn:
	var column := AIFactColumn.new()
	column.name = column_name
	column.type = Type.NUMBER
	column.write_rule = rule
	column.default_number = default_value
	column.max_value = cap
	return column


## A column of any type, for code.
static func of_type(column_name: StringName, column_type: Type, rule := WriteRule.OVERWRITE) -> AIFactColumn:
	var column := AIFactColumn.new()
	column.name = column_name
	column.type = column_type
	column.write_rule = rule
	return column


## True if the write rule suits the type.
func rule_suits_type() -> bool:
	match write_rule:
		WriteRule.ADD:
			return type == Type.NUMBER
		WriteRule.KEEP_LARGER:
			return type == Type.NUMBER or type == Type.TICKS
		WriteRule.ADD_TAGS:
			return type == Type.TAGS
		WriteRule.MARK_TICK:
			return type == Type.TICKS
	return true


## True if it fades: a number column with a fade.
func fades() -> bool:
	return type == Type.NUMBER and fade != null
