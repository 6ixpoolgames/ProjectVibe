// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// EntityTable: the shared table of plain entity data (pawn spec 16.9, step 9b of docs/pawn/ENTITIES_PROPOSAL.md; it was PawnTable,
// scaling spec section 3). One array per field, one slot per entity, so slot 7 in every array is the same entity.
//
// GDScript: SharedEntityTable makes the one table (this, or its twin EntityTableGD where the library isn't there or a test asks).
// Entities join and leave through EntityRegistry, which tells SharedEntityTable first. AISensingManager requires the columns sensing
// reads; Stat.gd pushes a stat's value into its column (set_value). Rows are read from the nodes once a tick, at the first refresh(tick)
// of that tick, so everything that reads the table during a tick sees the same frozen copy. Worker jobs (AISensingJob) and AIPawnGrid
// read it instead of nodes.
//
// Fixed slots: a slot never moves. An entity that leaves frees its slot, which waits reuse_delay ticks (the rollback history's depth,
// 64 by default) before another entity takes it, and each reuse raises the slot's generation, so a (slot, generation) pair held
// somewhere knows when its entity is gone. A new entity takes the lowest slot ready for reuse, else a new one at the end. Readers skip
// empty slots (is_live) and break ties by key (the entity number), never by slot, so answers don't depend on the order things joined.
//
// Core columns, always there: key (the entity number), kind (pawn, projectile, other), node, position, team and dead; team and dead are
// read at each refresh. Every other field is a column that's off, holding nothing and costing nothing, until it's switched on:
//   - automatically, by a system that reads it: require_column("detectability") from the sensing job, say;
//   - or by hand: enable_column(), from a GameMode module or a game's own code. disable_column() undoes enable_column(), but a column a
//     system requires stays on, with a warning, so a game can't switch off what a system needs by mistake.
// The built-in optional columns are velocity, yaw, grounded and detectability. A game adds its own with add_column(name, type,
// property, default): a number, a whole number, a flag or a Vector3, read from a property of the entity (column types: AIFactColumn's
// set, column_types.h). Columns can be switched on at any time; the next refresh fills them.
//
// The table never changes under a job. Before anything changes it (an entity joining or leaving, a refresh that reads, a column
// switched), it calls its change guard (change_guard.h), which finishes every job still reading it.
//
// Plain data only: nothing here changes an entity.
// REFACTOR: kept twice, here and in EntityTableGD.gd (reusable, extensible); see the row in native/CHANGELOG.md.
#pragma once

#include "change_guard.h"
#include "column_types.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class EntityTable : public RefCounted {
	GDCLASS(EntityTable, RefCounted)

public:
	// What an entity is, for readers that want some kinds only (the grid: pawns). A game's own kinds start at OTHER + 1.
	enum Kind { PAWN = 0, PROJECTILE = 1, OTHER = 2 };

	EntityTable();

	// Adds an entity with its key (its entity number, EntityNumber.of) and kind, in the lowest slot ready for reuse or a new one.
	// False if it's already here or null.
	bool add(Object *entity, int64_t key, int64_t kind);
	// Removes an entity, freeing its slot for reuse after reuse_delay ticks. Nothing happens if it isn't here.
	void remove(Object *entity);
	int64_t get_count() const; // live entities
	// A joined entity's new key (its entity number changed: a pawn renamed offline). Nothing happens if it isn't here.
	void set_key(Object *entity, int64_t key);

	// Ticks a freed slot waits before it's reused (the rollback history's depth by default), so references to it can see it's gone.
	void set_reuse_delay(int64_t ticks);
	int64_t get_reuse_delay() const { return _reuse_delay; }

	// Reads every live entity's row from its node, once per tick: a second call with the same tick does nothing. Entities freed without
	// leaving are dropped. Returns true if it read.
	bool refresh(int64_t tick);
	int64_t get_refreshed_tick() const;
	// Makes the next refresh read again, whatever the tick (entities added or moved by code between ticks are seen anyway).
	void mark_stale();
	// Columns, see the top of this file. Names are the built-ins (velocity, yaw, grounded, detectability)
	// or ones added with add_column. Each returns false, with an error, for a name it doesn't know.
	bool require_column(const StringName &name); // automatic: a system that reads the column
	bool enable_column(const StringName &name); // by hand
	bool disable_column(const StringName &name); // undoes enable_column; a required column stays on, with a warning
	// A game's own column: type is TYPE_FLOAT, TYPE_INT, TYPE_BOOL (kept as 0 or 1) or TYPE_VECTOR3, read from property on each entity,
	// or default_value where an entity doesn't have it. Switched on by hand. False if the name is taken or the type isn't one of those.
	bool add_column(const StringName &name, int64_t type, const StringName &property, const Variant &default_value);
	// A pushed column isn't read from every entity at every refresh: its property is read once, when an entity joins or the column is
	// switched on, and after that only set_value() changes it. That's for values that rarely change and cost a GDScript call to read,
	// such as a Stat (Stat.table_column mirrors one here whenever it changes). The built-in detectability column is one.
	bool add_pushed_column(const StringName &name, int64_t type, const StringName &property, const Variant &default_value);
	// A column by the shared column types (column_types.h, AIFactColumn.Type) instead of a Variant type: NUMBER, TICKS, POSITION,
	// FLAG, ENTITY, or TAGS (a PackedInt64Array of words per entity, one per tag category; set_tag_words first). pushed: changed only
	// by set_value, as add_pushed_column. Switched on, like add_column.
	bool add_typed_column(const StringName &name, int64_t column_type, const StringName &property, const Variant &default_value, bool pushed);
	// Words per entity in a tags column, one per tag category. SharedEntityTable sets it from TagRegistry before any tags column.
	void set_tag_words(int64_t words);
	// An entity's new value for a pushed column. It's applied at the next refresh, so a tick's reads all see the same table and a
	// worker job never sees it change. False, with an error, for a column that isn't pushed; an entity that isn't here is ignored.
	bool set_value(Object *entity, const StringName &column, const Variant &value);
	bool is_column_on(const StringName &name) const;
	bool has_column(const StringName &name) const;
	PackedStringArray get_column_names() const; // every column there is, on or off, core ones first
	// One column's values in slot order (empty slots hold the column's default): a PackedFloat64Array, PackedInt64Array or
	// PackedVector3Array. Empty if it's off.
	Variant get_column(const StringName &name) const;
	// For GDScript: tests and readouts.
	PackedInt64Array get_keys() const; // per slot; -1 for an empty slot
	int64_t get_slot(Object *entity) const; // -1 if it isn't here
	int64_t get_generation(int64_t slot) const; // goes up each time the slot is reused; -1 out of range
	bool is_slot_live(int64_t slot) const;
	Dictionary get_row(int64_t slot) const; // key, kind, position, team, dead, generation and every column that's on; empty if empty
	int64_t get_slot_count() const { return slot_count(); }

	// For C++ readers (AIPawnGrid, the worker jobs). Valid until the next add, remove or refresh.
	int64_t slot_count() const { return int64_t(_keys.size()); } // every slot, empty ones too
	bool is_live(int64_t slot) const { return _ids[size_t(slot)] != 0; }
	// Goes up whenever slots or rows change (an add, a remove, a refresh that read), so a reader knows to rebuild what it made.
	int64_t version() const { return _version; }
	// Found by its instance id each time (thread-safe, null once freed), not the pointer the last refresh saw: an entity freed
	// mid-tick without leaving the table would leave that pointer dangling.
	Object *node_at(int64_t slot) const { return _ids[size_t(slot)] != 0 ? ObjectDB::get_instance(_ids[size_t(slot)]) : nullptr; }
	uint64_t id_at(int64_t slot) const { return _ids[size_t(slot)]; } // the entity's instance id, 0 for an empty slot
	int64_t key_at(int64_t slot) const { return _keys[size_t(slot)]; }
	int64_t kind_at(int64_t slot) const { return _kinds[size_t(slot)]; }
	const Vector3 &position_at(int64_t slot) const { return _positions[size_t(slot)]; }
	int64_t team_at(int64_t slot) const { return _teams[size_t(slot)]; }
	bool dead_at(int64_t slot) const { return _dead[size_t(slot)] != 0; }
	// A column's index, for the accessors below, or -1. Indexes don't change once a column exists.
	int column_index(const StringName &name) const;
	// A number column's values (TYPE_FLOAT), in slot order; empty while it's off.
	const std::vector<double> &numbers(int column) const { return _columns[size_t(column)].numbers; }
	const std::vector<int64_t> &whole_numbers(int column) const { return _columns[size_t(column)].whole_numbers; }
	const std::vector<Vector3> &vectors(int column) const { return _columns[size_t(column)].vectors; }
	// Each entity's body, for swing hit checks (AIPawnGrid.find_touching), read once when it joins from its first enabled
	// CollisionShape3D child: a capsule standing along the shape's own Y, as in physics. radius is the capsule's; half_segment half the
	// length of its straight middle; local where the shape sits on the entity. A sphere is a capsule with no middle; a box or cylinder
	// is stood in for by the capsule around it, and any other shape by a 0.5 m capsule, each with a warning as it joins. radius < 0: no
	// shape, never touched (physics wouldn't find it either).
	struct Body {
		float radius = -1.0f;
		float half_segment = 0.0f;
		Transform3D local;
	};
	const Body &body_at(int64_t slot) const { return _bodies[size_t(slot)]; }
	// The farthest any entity's body reaches from its origin, so a search knows how far around a point to look.
	float max_body_reach() const { return _max_body_reach; }
	// Called before anything changes the table, to wait for the jobs reading it. Every job reading it adds itself here
	// (change_guard.h).
	navcore::ChangeGuard &change_guard() { return _change_guard; }

protected:
	static void _bind_methods();

private:
	struct Column {
		StringName name;
		StringName property;
		Variant::Type type = Variant::FLOAT;
		Variant default_value;
		bool required = false; // switched on by a system that reads it
		bool enabled = false; // switched on by hand
		bool pushed = false; // read once per entity, then changed by set_value (see add_pushed_column)
		std::vector<uint8_t> unread; // pushed columns: 1 for a slot whose property hasn't been read yet
		std::vector<double> numbers; // TYPE_FLOAT
		std::vector<int64_t> whole_numbers; // TYPE_INT and TYPE_BOOL
		std::vector<Vector3> vectors; // TYPE_VECTOR3
		std::vector<int64_t> words; // TYPE_PACKED_INT64_ARRAY (tags): _tag_words per slot
		bool on() const { return required || enabled; }
	};

	size_t take_slot(); // the lowest slot ready for reuse, or a new one
	void free_slot(size_t slot); // empties it and starts its reuse wait
	void reset_slot_columns(size_t slot); // every column's default, and pushed columns unread
	void before_change();
	void resize_column(Column &column);
	void read_column(Column &column, size_t slot, Object *node);
	void write_column(Column &column, size_t slot, const Variant &value); // what read_column does with a value
	// Pushes waiting for the next refresh.
	struct Push {
		uint64_t id = 0;
		int column = 0;
		Variant value;
	};
	std::vector<Push> _pushes;
	// Pushes that couldn't land yet (the column was off, or the entity hadn't joined), newest only, applied once they can: a stat set
	// before a job switches its column on still reaches the table.
	std::vector<Push> _waiting;
	void switched(Column &column, bool was_on);
	Column *find_column(const StringName &name, const char *asked_by);
	bool is_core(const StringName &name) const;

	// One entry per slot: the core columns, always there.
	std::vector<int64_t> _keys; // -1 for an empty slot
	std::vector<uint64_t> _ids; // instance ids, to find the node safely each refresh; 0 for an empty slot
	std::vector<Object *> _nodes; // set by refresh; null until then and for an empty slot
	std::vector<Vector3> _positions; // global position
	std::vector<int64_t> _teams;
	std::vector<uint8_t> _dead;
	std::vector<int64_t> _kinds;
	std::vector<int64_t> _generations;
	std::vector<int64_t> _freed_at; // the refreshed tick when a slot was freed; -1 while it's live or never used
	std::vector<Body> _bodies; // read on add, see Body
	std::vector<size_t> _free; // freed slots, lowest first
	float _max_body_reach = 0.0f; // only grows
	Body read_body(Object *entity);
	// Every other column, built-in or added, on or off. Found by name with a short search: there are only a handful.
	std::vector<Column> _columns;

	std::unordered_map<uint64_t, uint32_t> _slot_of; // instance id -> slot
	int64_t _live = 0;
	int64_t _tag_words = 1;
	int64_t _reuse_delay = 64;
	int64_t _refreshed_tick = -1;
	bool _stale = true;
	int64_t _version = 0;
	navcore::ChangeGuard _change_guard;

	// Godot's interned names, made once here because they can't exist before the engine has started.
	StringName _team_name;
	StringName _dead_name;
};

} // namespace godot

VARIANT_ENUM_CAST(EntityTable::Kind);
