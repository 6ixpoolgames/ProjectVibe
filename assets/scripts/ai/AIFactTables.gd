# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## Makes fact tables and keeps the shared ones by name: the C++ [code]AIFactTable[/code] when the library is loaded, else its
## GDScript twin [AIFactTableGD], with the same functions and rules.
##
## Code that holds a table types it as [Object], since the C++ class exists only with the library (as [code]TickDriver.store[/code]
## does for the state store). Shared tables (a squad's, the world's) are registered by name, with no autoload; selectors read them as
## [code]<name>:<what>/<column>[/code] and queries by [member AIQuery.source]. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md,
## "The fact table".
## [codeblock]
## var table := AIFactTables.make()
## AIFactTables.register_shared(&"squad", table)
## AIFactTables.shared(&"squad")      # the table, or null
## [/codeblock]
class_name AIFactTables
extends RefCounted

## On, [method make] makes the C++ table when the library has it. Off, always the GDScript twin: for comparison tests
## ([code]-- --gdscript-tables[/code] in the AI tests).
static var use_native := true

static var _shared := {} # name -> table


## A new, empty table: C++ when the library has it and [member use_native] is on, else [AIFactTableGD]. Set up for this match's tick
## rate and tag categories.
static func make() -> Object:
	if use_native and ClassDB.class_exists(&"AIFactTable"):
		var table: Object = ClassDB.instantiate(&"AIFactTable")
		table.set_tick_rate(TickDriver.get_tick_rate())
		table.set_tag_words(maxi(1, TagRegistry.get_categories().size()))
		return table
	return AIFactTableGD.new()


## True if a table is the C++ one.
static func is_native(table: Object) -> bool:
	return table != null and not (table is AIFactTableGD)


## Registers a table under a name, so any AI can read it. Replaces one of the same name.
static func register_shared(table_name: StringName, table: Object) -> void:
	_shared[table_name] = table


## The shared table of this name, or null.
static func shared(table_name: StringName) -> Object:
	return _shared.get(table_name)


## Removes a shared table's name. The table itself lives on while anything holds it.
static func unregister_shared(table_name: StringName) -> void:
	_shared.erase(table_name)
