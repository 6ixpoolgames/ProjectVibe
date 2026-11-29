# Written by Claude (claude-opus-5-5), 2026-11-29 (was SharedPawnTable, 2026-11-19). History: entities/CHANGELOG.md.
## The one shared table of plain entity data and the grid of pawns built on it, for AI sensing and swing hits.
##
## Every joined entity ([EntityRegistry]) has a row, keyed by its entity number ([EntityNumber]), with its kind (pawn, projectile,
## other). The table is the C++ [code]EntityTable[/code] when the library has it and [member use_native] is on, else its twin
## [EntityTableGD]; the grid ([code]AIPawnGrid[/code]) needs the C++ table, so without it sensing and hits use physics queries. Only the
## registry joins and leaves entities here; everyone else reads. Design: docs/pawn/ENTITIES_PROPOSAL.md, "The entity table".
class_name SharedEntityTable
extends RefCounted

## On, the C++ table when the library has it. Off, the GDScript twin: for comparison tests. Set before the first entity joins.
static var use_native := true

## The tags column every entity's [OwnedTags] pushes its words into, so C++ can read what an entity owns.
const OWNED_TAGS := &"owned_tags"

static var _table: Object = null
static var _grid: Object = null


## The shared table, made on first use. Its rows are read from the entities once a tick, at the first refresh(tick).
static func get_table() -> Object:
	if _table == null:
		_table = ClassDB.instantiate(&"EntityTable") if use_native and ClassDB.class_exists(&"EntityTable") else EntityTableGD.new()
		_table.set_tag_words(maxi(1, TagRegistry.get_categories().size()))
		_table.add_typed_column(OWNED_TAGS, AIFactColumn.Type.TAGS, &"", PackedInt64Array(), true)
	return _table


## An entity's owned tags, as words, into the table: [OwnedTags] calls it when a tag starts or stops being owned. Taken at the next
## refresh, as every pushed value is.
static func push_tags(entity: Node, words: PackedInt64Array) -> void:
	get_table().set_value(entity, OWNED_TAGS, words)


## The shared grid of pawns, built from the table on first use, or null without the C++ table. AI sensing and the swing hit checks
## (MeleeSweepStep) both use it.
static func get_grid() -> Object:
	if _grid == null and ClassDB.class_exists(&"AIPawnGrid") and not (get_table() is EntityTableGD):
		_grid = ClassDB.instantiate(&"AIPawnGrid")
		_grid.set_table(_table)
	return _grid


## True if the table is the C++ one.
static func is_native() -> bool:
	return not (get_table() is EntityTableGD)


## What kind of entity this is, for the table: a pawn, a projectile, or anything else.
static func kind_of(entity: Node) -> int:
	if entity is Pawn:
		return EntityTableGD.Kind.PAWN
	if entity is Projectile:
		return EntityTableGD.Kind.PROJECTILE
	return EntityTableGD.Kind.OTHER


## Adds an entity, keyed by its entity number. [EntityRegistry] calls it.
static func join(entity: Node) -> void:
	get_table().add(entity, EntityNumber.of(entity), kind_of(entity))


## Works out an entity's key again, after its entity number changed (a pawn renamed offline, whose number is its path's hash).
static func rekey(entity: Node) -> void:
	if _table and EntityRegistry.is_joined(entity):
		_table.set_key(entity, EntityNumber.of(entity))


## Takes an entity out. [EntityRegistry] calls it.
static func leave(entity: Node) -> void:
	if _table:
		_table.remove(entity)


## Starts again with a new, empty table of the kind [member use_native] picks: for tests comparing the twins. Entities already joined
## aren't in it.
static func reset() -> void:
	_table = null
	_grid = null
