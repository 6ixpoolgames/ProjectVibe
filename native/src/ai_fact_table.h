// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// AIFactTable: facts about entities, a row per entity and a column per fact, in C++: the table behind an AI's memory, its blackboard
// and any shared table (docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "The fact table"; pawn spec 16.6).
//
// GDScript: AIFactTables.make() makes one when the library is loaded, else an AIFactTableGD (assets/scripts/ai/AIFactTableGD.gd), its
// twin, with the same functions and the same rules; ai_fact_table_selftest runs both and expects the same answers. Columns are
// AIFactColumn resources, read when added (and again by refresh_columns() or set_tick_rate()), so designers tune the same inspector
// values whichever version runs.
//
// Rows are keyed by entity number, the same on every machine, and keep the entity's node (as an instance id) while it lives. Columns
// are plain arrays grouped by type. A write applies the column's write rule; a fading number column is worked out when read, from the
// tick it was last written, held while its held_by deadline lasts, with the fade its alternative_when column picked at the write. Rows
// stay in the order they were made; readers break ties by entity number. Row indexes stay valid until a row is removed.
//
// Two kinds of number column are worked out when read: a computed one (a Callable, for a game's own; it calls into GDScript, so it's
// slow in loops), and a floored one: a source column raised to a floor column once a gate column reaches a threshold, within a cap
// column (memory's hostility). Both twins have both.
// REFACTOR: kept twice, here and in AIFactTableGD.gd (reusable, extensible); see the row in native/CHANGELOG.md.
#pragma once

#include "column_types.h"
#include "fade_math.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class AIFactTable : public RefCounted {
	GDCLASS(AIFactTable, RefCounted)

public:
	// The shared column types (column_types.h, AIFactColumn.Type) and AIFactColumn.WriteRule, in their order.
	enum Type {
		NUMBER = column_types::NUMBER,
		TICKS = column_types::TICKS,
		POSITION = column_types::POSITION,
		FLAG = column_types::FLAG,
		TAGS = column_types::TAGS,
		ENTITY = column_types::ENTITY,
	};
	enum WriteRule { ADD = 0, KEEP_LARGER = 1, OVERWRITE = 2, ADD_TAGS = 3, MARK_TICK = 4 };
	// AIInputs.FAR: what a ticks column never written reads as.
	static constexpr double FAR = 1.0e12;
	// Where AIFactColumn.gd is, for the columns made here (computed, floored, ensure_column).
	static constexpr const char *COLUMN_SCRIPT = "res://assets/scripts/ai/AIFactColumn.gd";

	// --- Settings ---
	void set_forget_when_faded(const StringName &column_name);
	StringName get_forget_when_faded() const { return _forget_when_faded; }
	void set_forget_dead(bool on) { _forget_dead = on; }
	bool get_forget_dead() const { return _forget_dead; }
	int64_t get_version() const { return _version; }
	// The match's tick rate: fades' and delays' ticks are written for 60 a second and used at this rate, as TickDriver.ticks_at_rate
	// does. Re-reads every column. AIFactTables.make() sets it.
	void set_tick_rate(int64_t rate);
	int64_t get_tick_rate() const { return _rate; }
	// Words per row in a tags column (one per tag category). AIFactTables.make() sets it before any tags column.
	void set_tag_words(int64_t words);

	// --- Columns ---
	int64_t add_column(const Ref<Resource> &column);
	int64_t add_computed_column(const StringName &column_name, const Callable &getter);
	// A number column read as clamp(max(source, floor if gate >= gate_at_least else 0), 0, cap), all four other number columns of this
	// table (an empty source counts as 0), worked out when read. Returns its index, or -1 if a column is missing or isn't a number column.
	int64_t add_floored_column(const StringName &column_name, const StringName &source, const StringName &gate, double gate_at_least,
			const StringName &floor_column, const StringName &cap_column);
	// Changes a floored column's gate_at_least (a designer setting that can change while the game runs).
	void set_floored_threshold(int64_t column, double gate_at_least);
	bool is_computed(int64_t column) const;
	int64_t ensure_column(const StringName &column_name, int64_t column_type);
	int64_t column_index(const StringName &column_name) const;
	Ref<Resource> get_column(int64_t index) const;
	int64_t column_count() const { return int64_t(_columns.size()); }
	// Reads every column's settings from its resource again: after changing a column's fade, delay, rule or limits while it's used.
	void refresh_columns();

	// --- Rows ---
	int64_t row_count() const { return int64_t(_entities.size()); }
	int64_t row_of(int64_t entity_number) const;
	int64_t add_row(int64_t entity_number, Object *node);
	int64_t entity_at(int64_t row) const;
	Object *node_at(int64_t row) const;
	void remove_row(int64_t row);
	void clear();
	PackedInt64Array forget(int64_t tick);

	// --- Writing ---
	void write_number(int64_t row, int64_t column, double value, int64_t tick);
	void write_ticks(int64_t row, int64_t column, int64_t value, int64_t tick);
	void write_entity(int64_t row, int64_t column, int64_t entity_number);
	void write_position(int64_t row, int64_t column, const Vector3 &value);
	void write_flag(int64_t row, int64_t column, bool value);
	void write_tags(int64_t row, int64_t column, const PackedInt64Array &words);
	void write(int64_t row, int64_t column, const Variant &value, int64_t tick);

	// --- Reading ---
	double number_at(int64_t row, int64_t column, int64_t tick) const;
	double written_number_at(int64_t row, int64_t column) const;
	int64_t written_tick_at(int64_t row, int64_t column) const;
	int64_t ticks_at(int64_t row, int64_t column) const;
	int64_t entity_value_at(int64_t row, int64_t column) const;
	Vector3 position_at(int64_t row, int64_t column) const;
	bool flag_at(int64_t row, int64_t column) const;
	PackedInt64Array tags_at(int64_t row, int64_t column) const;
	double read_as_number(int64_t row, int64_t column, int64_t tick) const;
	Variant value_at(int64_t row, int64_t column, int64_t tick) const;

	// --- Queries ---
	// AIQuery.run's loop, here: the row that passes every filter and scores best, or -1. Rows whose node is gone are skipped. Filters:
	// a column each (-1: the table hasn't got it, so nothing passes; -2: an empty filter, skipped) read as a number at least that much,
	// or its or-column (-1: none) at least that much.
	// Terms: a column each (-1 skipped), a kind (TERM_COLUMN read as a number, TERM_DISTANCE flat metres to position_column's point,
	// TERM_NEARNESS 1 near to 0 at its range), a weight and a range. Ties go to the nearer, then the lower entity number; the row of
	// entity `current` keeps winning unless beaten by more than switch_margin.
	enum TermKind { TERM_COLUMN = 0, TERM_DISTANCE = 1, TERM_NEARNESS = 2 };
	int64_t run_query(const PackedInt32Array &filter_columns, const PackedFloat64Array &filter_at_least, const PackedInt32Array &filter_or_columns,
			const PackedInt32Array &term_columns,
			const PackedInt32Array &term_kinds, const PackedFloat64Array &term_weights, const PackedFloat64Array &term_ranges,
			int64_t position_column, const Vector3 &from, int64_t current, double switch_margin, int64_t tick) const;
	// run_query with the columns named (resolved here; a distance or nearness term reads position_name, a filter's empty or-name is
	// none; at most 16 filters and 16 terms), then AIQuery.write_result's writes on `blackboard` (an AIFactTable) at blackboard_row:
	// the winner's entity number (-1 for none) to `writes`, and with a winner its position_name position to `writes_position`. No
	// blackboard or an empty `writes`: nothing written. Returns the row. The target selector's whole query in one call; AIQuery's
	// GDScript run() and write_result() are its twin.
	int64_t run_query_and_write(const Array &filter_names, const PackedFloat64Array &filter_at_least, const Array &filter_or_names,
			const Array &term_names, const PackedInt32Array &term_kinds, const PackedFloat64Array &term_weights, const PackedFloat64Array &term_ranges,
			const StringName &position_name, const Vector3 &from, int64_t current, double switch_margin, int64_t tick, Object *blackboard,
			int64_t blackboard_row, const StringName &writes, const StringName &writes_position);

	// For C++ readers (memory's store, the query): checked once by the caller, so no bounds checks. Not bound.
	int64_t instance_id_at(size_t row) const { return _instance_ids[row]; }
	int column_type(int64_t column) const { return _columns[size_t(column)].type; }
	// A new AIFactColumn resource, made by its GDScript class (computed and floored columns, ensure_column, memory's label columns).
	Ref<Resource> make_column(const StringName &column_name, int64_t column_type, int64_t rule = OVERWRITE);

protected:
	static void _bind_methods();

private:
	// Built with the table, not a function-local static (destroyed after Godot's StringName pool at unload).
	StringName _is_dead_name{"is_dead"};
	bool taken_for_computed(const StringName &column_name) const; // a column of this name is there already (with a warning)

	enum Computed { NOT_COMPUTED = 0, BY_CALLABLE = 1, FLOORED = 2 };

	struct Column {
		Ref<Resource> resource;
		StringName name;
		int type = NUMBER;
		int rule = OVERWRITE; // OVERWRITE where the resource's rule doesn't suit the type
		double default_number = 0.0;
		double min_value = 0.0;
		double max_value = 0.0;
		bool fades = false;
		fade_math::Fade fade; // its delay at the match's rate
		bool has_alternative_fade = false;
		fade_math::Fade alternative_fade;
		StringName held_by;
		StringName alternative_when;
		bool recorded = false;
		int slot = -1; // its place in its type's storage
		int written_slot = -1; // its place in _written if it fades
		int held = -1; // its held_by column, or -1
		int alternative = -1; // its alternative_when column, or -1
		int computed = NOT_COMPUTED;
		Callable getter;
		int source = -1, gate = -1, floor_column = -1, cap_column = -1; // a floored column's
		double gate_at_least = 0.0;
	};

	void read_settings(Column &column) const; // from its resource, at _rate
	void link_columns();
	void changed(int64_t column);
	bool at_least_one(int64_t row, int64_t column, int64_t tick) const;
	void warn_once(const String &key, const String &message);
	bool valid_cell(int64_t row, int64_t column) const;

	// A query's settings as plain arrays, for best_row: run_query's from its packed arrays, run_query_and_write's from the stack.
	struct QuerySettings {
		int filters = 0;
		const int32_t *filter_columns = nullptr;
		const double *filter_at_least = nullptr;
		const int32_t *filter_or_columns = nullptr;
		int filter_or_count = 0;
		int terms = 0;
		const int32_t *term_columns = nullptr;
		const int32_t *term_kinds = nullptr;
		const double *term_weights = nullptr;
		const double *term_ranges = nullptr;
		int64_t position_column = -1;
	};
	int64_t best_row(const QuerySettings &settings, const Vector3 &from, int64_t current, double switch_margin, int64_t tick) const;

	std::vector<Column> _columns;
	HashMap<StringName, int> _column_index;
	std::vector<std::vector<double>> _numbers;
	std::vector<std::vector<int64_t>> _ints; // ticks and entity columns
	std::vector<std::vector<Vector3>> _positions;
	std::vector<std::vector<uint8_t>> _flags;
	std::vector<std::vector<int64_t>> _tags; // rows × _tag_words each
	std::vector<std::vector<int64_t>> _written; // per fading column: the tick each row was last written, -1 never
	std::vector<std::vector<uint8_t>> _picked_alternative; // beside _written: 1 where the alternative fade was picked
	std::vector<int64_t> _entities;
	std::vector<int64_t> _instance_ids;
	std::unordered_map<int64_t, int64_t> _row_of;
	int64_t _tag_words = -1;
	StringName _forget_when_faded;
	int _forget_column = -1;
	bool _forget_dead = true;
	int64_t _version = 0;
	int64_t _rate = 60;
	Ref<Resource> _column_script; // AIFactColumn.gd, loaded for the columns made here
	HashMap<String, bool> _warned;
};

} // namespace godot
