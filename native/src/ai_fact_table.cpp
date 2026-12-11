// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// AIFactTable: described in ai_fact_table.h. Every rule here mirrors assets/scripts/ai/AIFactTableGD.gd; a change to one goes in the
// other, and ai_fact_table_selftest runs both.
#include "ai_fact_table.h"

#include <godot_cpp/classes/resource_loader.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cmath>

#include <algorithm>

using namespace godot;

namespace {

// Godot's clampf, which (unlike std::clamp) is defined when the top is below the bottom: the bottom wins.
inline double clamp_like_godot(double value, double low, double high) {
	return value < low ? low : (value > high ? high : value);
}

// A FadeProfile whose script isn't FadeProfile's own (a designer's subclass, which may override value_at) is called instead of
// worked out here, so a designer's own fade still works.
bool is_custom_profile(const Ref<Resource> &profile) {
	if (profile.is_null()) {
		return false;
	}
	Ref<Script> script = profile->get_script();
	return script.is_valid() && script->get_global_name() != StringName("FadeProfile");
}

const char *TYPE_NAMES[] = { "NUMBER", "TICKS", "POSITION", "FLAG", "TAGS", "ENTITY" };
const char *RULE_NAMES[] = { "ADD", "KEEP_LARGER", "OVERWRITE", "ADD_TAGS", "MARK_TICK" };

// AIFactColumn.rule_suits_type().
bool rule_suits_type(int rule, int type) {
	switch (rule) {
		case AIFactTable::ADD:
			return type == AIFactTable::NUMBER;
		case AIFactTable::KEEP_LARGER:
			return type == AIFactTable::NUMBER || type == AIFactTable::TICKS;
		case AIFactTable::ADD_TAGS:
			return type == AIFactTable::TAGS;
		case AIFactTable::MARK_TICK:
			return type == AIFactTable::TICKS;
	}
	return true;
}

} // namespace

// --- Settings ---

void AIFactTable::set_forget_when_faded(const StringName &column_name) {
	_forget_when_faded = column_name;
	_forget_column = column_name != StringName() ? int(column_index(column_name)) : -1;
}

void AIFactTable::set_tick_rate(int64_t rate) {
	_rate = std::max<int64_t>(1, rate);
	refresh_columns();
}

void AIFactTable::set_tag_words(int64_t words) {
	if (_tag_words < 0) {
		_tag_words = std::max<int64_t>(1, words);
	}
}

// --- Columns ---

void AIFactTable::read_settings(Column &column) const {
	const Ref<Resource> &resource = column.resource;
	column.name = resource->get("name");
	column.type = int(resource->get("type"));
	const int rule = int(resource->get("write_rule"));
	column.rule = rule_suits_type(rule, column.type) ? rule : OVERWRITE;
	column.default_number = double(resource->get("default_number"));
	column.min_value = double(resource->get("min_value"));
	column.max_value = double(resource->get("max_value"));
	const Ref<Resource> fade = resource->get("fade");
	const int64_t delay = fade_math::at_rate(int64_t(resource->get("fade_delay_ticks")), _rate);
	fade_math::read(column.fade, fade, delay, is_custom_profile(fade), _rate);
	column.fades = column.type == NUMBER && fade.is_valid();
	const Ref<Resource> alternative = resource->get("alternative_fade");
	column.has_alternative_fade = alternative.is_valid();
	const int64_t alternative_delay = fade_math::at_rate(int64_t(resource->get("alternative_fade_delay_ticks")), _rate);
	fade_math::read(column.alternative_fade, alternative, alternative_delay, is_custom_profile(alternative), _rate);
	column.held_by = resource->get("held_by");
	column.alternative_when = resource->get("alternative_when");
	column.recorded = bool(resource->get("recorded"));
}

int64_t AIFactTable::add_column(const Ref<Resource> &resource) {
	if (resource.is_null() || StringName(resource->get("name")) == StringName()) {
		UtilityFunctions::push_warning("AIFactTable: a column needs a name; ignored.");
		return -1;
	}
	const StringName name = resource->get("name");
	const int type = int(resource->get("type"));
	if (_column_index.has(name)) {
		const int existing = _column_index[name];
		if (_columns[size_t(existing)].type != type) {
			UtilityFunctions::push_warning(vformat("AIFactTable: a column %s is already there with another type; the first one is kept.", name));
		}
		return existing;
	}
	const int rule = int(resource->get("write_rule"));
	if (!rule_suits_type(rule, type)) {
		UtilityFunctions::push_warning(vformat("AIFactTable: column %s's write rule %s doesn't suit its type %s, so writes overwrite.", name,
				RULE_NAMES[std::clamp(rule, 0, 4)], TYPE_NAMES[std::clamp(type, 0, 5)]));
	}
	if (Ref<Resource>(resource->get("fade")).is_valid() && type != NUMBER) {
		UtilityFunctions::push_warning(vformat("AIFactTable: column %s has a fade, but only number columns fade.", name));
	}
	Column column;
	column.resource = resource;
	read_settings(column);
	const size_t index = _columns.size();
	const size_t rows = _entities.size();
	switch (column.type) {
		case NUMBER:
			column.slot = int(_numbers.size());
			_numbers.emplace_back(rows, column.default_number);
			break;
		case TICKS:
		case ENTITY:
			column.slot = int(_ints.size());
			_ints.emplace_back(rows, -1);
			break;
		case POSITION:
			column.slot = int(_positions.size());
			_positions.emplace_back(rows, Vector3());
			break;
		case FLAG:
			column.slot = int(_flags.size());
			_flags.emplace_back(rows, 0);
			break;
		case TAGS:
			if (_tag_words < 0) {
				_tag_words = 1; // AIFactTables.make() sets the real count first
			}
			column.slot = int(_tags.size());
			_tags.emplace_back(rows * size_t(_tag_words), 0);
			break;
	}
	if (column.fades) {
		column.written_slot = int(_written.size());
		_written.emplace_back(rows, -1);
		_picked_alternative.emplace_back(rows, 0);
	}
	const bool recorded = column.recorded;
	_columns.push_back(column);
	_column_index[column.name] = int(index);
	link_columns();
	_version += 1;
	if (recorded) {
		emit_signal("recorded_changed");
	}
	return int64_t(index);
}

// A new AIFactColumn, from its script's own of_type(), so a column made here is the same resource GDScript makes. The script is a
// GDScript class, which ClassDB can't make, so it's loaded by path, once per table: a static reference would outlive the engine at exit
// and show as a leaked resource.
Ref<Resource> AIFactTable::make_column(const StringName &column_name, int64_t column_type, int64_t rule) {
	if (_column_script.is_null()) {
		_column_script = ResourceLoader::get_singleton()->load(COLUMN_SCRIPT);
		ERR_FAIL_COND_V_MSG(_column_script.is_null(), Ref<Resource>(), "AIFactTable: AIFactColumn's script isn't at its path.");
	}
	return _column_script->call("of_type", column_name, column_type, rule);
}

int64_t AIFactTable::add_computed_column(const StringName &column_name, const Callable &getter) {
	if (taken_for_computed(column_name)) {
		return -1;
	}
	const int64_t index = add_column(make_column(column_name, NUMBER));
	if (index >= 0) {
		_columns[size_t(index)].computed = BY_CALLABLE;
		_columns[size_t(index)].getter = getter;
	}
	return index;
}

int64_t AIFactTable::add_floored_column(const StringName &column_name, const StringName &source, const StringName &gate,
		double gate_at_least, const StringName &floor_column, const StringName &cap_column) {
	const int64_t parts[4] = { source != StringName() ? column_index(source) : -2, column_index(gate), column_index(floor_column),
		column_index(cap_column) };
	for (int64_t part : parts) {
		if (part == -2) {
			continue; // no source: it counts as 0
		}
		if (part < 0 || _columns[size_t(part)].type != NUMBER) {
			UtilityFunctions::push_warning(vformat("AIFactTable: floored column %s needs number columns %s, %s, %s and %s; it isn't added.",
					column_name, source, gate, floor_column, cap_column));
			return -1;
		}
	}
	if (taken_for_computed(column_name)) {
		return -1;
	}
	const int64_t index = add_column(make_column(column_name, NUMBER));
	if (index >= 0) {
		Column &column = _columns[size_t(index)];
		column.computed = FLOORED;
		column.source = int(parts[0]);
		column.gate = int(parts[1]);
		column.floor_column = int(parts[2]);
		column.cap_column = int(parts[3]);
		column.gate_at_least = gate_at_least;
	}
	return index;
}

int64_t AIFactTable::ensure_column(const StringName &column_name, int64_t column_type) {
	const int64_t index = column_index(column_name);
	return index >= 0 ? index : add_column(make_column(column_name, column_type));
}

void AIFactTable::set_floored_threshold(int64_t column, double gate_at_least) {
	ERR_FAIL_INDEX(column, int64_t(_columns.size()));
	if (_columns[size_t(column)].computed == FLOORED && _columns[size_t(column)].gate_at_least != gate_at_least) {
		_columns[size_t(column)].gate_at_least = gate_at_least;
		_version += 1; // what the column reads changed
	}
}

bool AIFactTable::taken_for_computed(const StringName &column_name) const {
	if (column_index(column_name) < 0) {
		return false;
	}
	UtilityFunctions::push_warning(vformat("AIFactTable: a column %s is already there, so the computed one isn't added.", column_name));
	return true;
}

bool AIFactTable::is_computed(int64_t column) const {
	ERR_FAIL_INDEX_V(column, int64_t(_columns.size()), false);
	return _columns[size_t(column)].computed != NOT_COMPUTED;
}

int64_t AIFactTable::column_index(const StringName &column_name) const {
	const int *found = _column_index.getptr(column_name);
	return found ? *found : -1;
}

Ref<Resource> AIFactTable::get_column(int64_t index) const {
	ERR_FAIL_INDEX_V(index, int64_t(_columns.size()), Ref<Resource>());
	return _columns[size_t(index)].resource;
}

void AIFactTable::refresh_columns() {
	for (Column &column : _columns) {
		const int type = column.type; // the type and storage stay as they were made
		read_settings(column);
		column.type = type;
		column.fades = column.fades && column.written_slot >= 0;
	}
	link_columns();
}

// --- Rows ---

int64_t AIFactTable::row_of(int64_t entity_number) const {
	auto found = _row_of.find(entity_number);
	return found != _row_of.end() ? found->second : -1;
}

int64_t AIFactTable::add_row(int64_t entity_number, Object *node) {
	int64_t row = row_of(entity_number);
	if (row >= 0) {
		if (node != nullptr && _instance_ids[size_t(row)] == 0) {
			_instance_ids[size_t(row)] = int64_t(node->get_instance_id());
		}
		return row;
	}
	row = int64_t(_entities.size());
	_entities.push_back(entity_number);
	_instance_ids.push_back(node != nullptr ? int64_t(node->get_instance_id()) : 0);
	_row_of[entity_number] = row;
	for (const Column &column : _columns) {
		switch (column.type) {
			case NUMBER:
				_numbers[size_t(column.slot)].push_back(column.default_number);
				break;
			case TICKS:
			case ENTITY:
				_ints[size_t(column.slot)].push_back(-1);
				break;
			case POSITION:
				_positions[size_t(column.slot)].push_back(Vector3());
				break;
			case FLAG:
				_flags[size_t(column.slot)].push_back(0);
				break;
			case TAGS:
				_tags[size_t(column.slot)].resize(_tags[size_t(column.slot)].size() + size_t(_tag_words), 0);
				break;
		}
		if (column.written_slot >= 0) {
			_written[size_t(column.written_slot)].push_back(-1);
			_picked_alternative[size_t(column.written_slot)].push_back(0);
		}
	}
	_version += 1;
	return row;
}

int64_t AIFactTable::entity_at(int64_t row) const {
	ERR_FAIL_INDEX_V(row, int64_t(_entities.size()), -1);
	return _entities[size_t(row)];
}

Object *AIFactTable::node_at(int64_t row) const {
	ERR_FAIL_INDEX_V(row, int64_t(_entities.size()), nullptr);
	const int64_t id = _instance_ids[size_t(row)];
	return id != 0 ? ObjectDB::get_instance(uint64_t(id)) : nullptr;
}

void AIFactTable::remove_row(int64_t row) {
	ERR_FAIL_INDEX(row, int64_t(_entities.size()));
	const size_t at = size_t(row);
	_row_of.erase(_entities[at]);
	for (size_t later = at + 1; later < _entities.size(); ++later) {
		_row_of[_entities[later]] = int64_t(later - 1);
	}
	_entities.erase(_entities.begin() + at);
	_instance_ids.erase(_instance_ids.begin() + at);
	for (auto &values : _numbers) {
		values.erase(values.begin() + at);
	}
	for (auto &values : _ints) {
		values.erase(values.begin() + at);
	}
	for (auto &values : _positions) {
		values.erase(values.begin() + at);
	}
	for (auto &values : _flags) {
		values.erase(values.begin() + at);
	}
	for (auto &values : _tags) {
		values.erase(values.begin() + at * size_t(_tag_words), values.begin() + (at + 1) * size_t(_tag_words));
	}
	for (auto &values : _written) {
		values.erase(values.begin() + at);
	}
	for (auto &values : _picked_alternative) {
		values.erase(values.begin() + at);
	}
	_version += 1;
}

void AIFactTable::clear() {
	for (int64_t row = int64_t(_entities.size()) - 1; row >= 0; --row) {
		remove_row(row);
	}
}

PackedInt64Array AIFactTable::forget(int64_t tick) {
	const StringName &is_dead_name = _is_dead_name;
	PackedInt64Array removed;
	for (int64_t row = int64_t(_entities.size()) - 1; row >= 0; --row) { // backwards, so removing one doesn't move the ones still to check
		const int64_t id = _instance_ids[size_t(row)];
		Object *node = id != 0 ? ObjectDB::get_instance(uint64_t(id)) : nullptr;
		bool gone = id != 0 && node == nullptr;
		if (!gone && _forget_dead && node != nullptr) {
			gone = node->has_method(is_dead_name) && bool(node->call(is_dead_name));
		}
		if (!gone && _forget_column >= 0) {
			gone = number_at(row, _forget_column, tick) <= 0.0;
		}
		if (gone) {
			removed.append(_entities[size_t(row)]);
			remove_row(row);
		}
	}
	removed.reverse();
	return removed;
}

// --- Writing ---

bool AIFactTable::valid_cell(int64_t row, int64_t column) const {
	return row >= 0 && row < int64_t(_entities.size()) && column >= 0 && column < int64_t(_columns.size());
}

void AIFactTable::write_number(int64_t row, int64_t column, double value, int64_t tick) {
	ERR_FAIL_COND(!valid_cell(row, column));
	const Column &settings = _columns[size_t(column)];
	ERR_FAIL_COND(settings.type != NUMBER);
	if (settings.computed != NOT_COMPUTED) {
		return; // worked out when read: a write would land in a store nothing reads
	}
	if (settings.rule == ADD) {
		value = number_at(row, column, tick) + value;
	} else if (settings.rule == KEEP_LARGER) {
		value = std::max(number_at(row, column, tick), value);
	}
	_numbers[size_t(settings.slot)][size_t(row)] = clamp_like_godot(value, settings.min_value, settings.max_value);
	if (settings.written_slot >= 0) {
		_written[size_t(settings.written_slot)][size_t(row)] = tick;
		// The fade is picked now, by the alternative column's value now, and kept until the next write: a column that picks by a
		// fading one (awareness by certainty) would otherwise jump when that one crosses 1.
		_picked_alternative[size_t(settings.written_slot)][size_t(row)] =
				settings.alternative >= 0 && settings.has_alternative_fade && at_least_one(row, settings.alternative, tick) ? 1 : 0;
	}
	changed(column);
}

void AIFactTable::write_ticks(int64_t row, int64_t column, int64_t value, int64_t tick) {
	ERR_FAIL_COND(!valid_cell(row, column));
	const Column &settings = _columns[size_t(column)];
	ERR_FAIL_COND(settings.type != TICKS);
	int64_t &cell = _ints[size_t(settings.slot)][size_t(row)];
	if (settings.rule == MARK_TICK) {
		value = tick;
	} else if (settings.rule == KEEP_LARGER) {
		value = std::max(cell, value);
	}
	cell = value;
	changed(column);
}

void AIFactTable::write_entity(int64_t row, int64_t column, int64_t entity_number) {
	ERR_FAIL_COND(!valid_cell(row, column));
	ERR_FAIL_COND(_columns[size_t(column)].type != ENTITY);
	_ints[size_t(_columns[size_t(column)].slot)][size_t(row)] = entity_number;
	changed(column);
}

void AIFactTable::write_position(int64_t row, int64_t column, const Vector3 &value) {
	ERR_FAIL_COND(!valid_cell(row, column));
	ERR_FAIL_COND(_columns[size_t(column)].type != POSITION);
	_positions[size_t(_columns[size_t(column)].slot)][size_t(row)] = value;
	changed(column);
}

void AIFactTable::write_flag(int64_t row, int64_t column, bool value) {
	ERR_FAIL_COND(!valid_cell(row, column));
	ERR_FAIL_COND(_columns[size_t(column)].type != FLAG);
	_flags[size_t(_columns[size_t(column)].slot)][size_t(row)] = value ? 1 : 0;
	changed(column);
}

void AIFactTable::write_tags(int64_t row, int64_t column, const PackedInt64Array &words) {
	ERR_FAIL_COND(!valid_cell(row, column));
	const Column &settings = _columns[size_t(column)];
	ERR_FAIL_COND(settings.type != TAGS);
	if (words.size() > _tag_words) {
		warn_once("tag_words", "AIFactTable: more tag categories than when the table was made; the new ones aren't kept.");
	}
	std::vector<int64_t> &values = _tags[size_t(settings.slot)];
	const bool adding = settings.rule == ADD_TAGS;
	const size_t start = size_t(row) * size_t(_tag_words);
	for (int64_t i = 0; i < _tag_words; ++i) {
		const int64_t word = i < words.size() ? words[i] : 0;
		values[start + size_t(i)] = adding ? (values[start + size_t(i)] | word) : word;
	}
	changed(column);
}

void AIFactTable::write(int64_t row, int64_t column, const Variant &value, int64_t tick) {
	ERR_FAIL_COND(!valid_cell(row, column));
	switch (_columns[size_t(column)].type) {
		case NUMBER:
			write_number(row, column, double(value), tick);
			break;
		case TICKS:
			write_ticks(row, column, int64_t(value), tick);
			break;
		case ENTITY:
			write_entity(row, column, int64_t(value));
			break;
		case POSITION:
			write_position(row, column, value);
			break;
		case FLAG:
			write_flag(row, column, bool(value));
			break;
		case TAGS:
			write_tags(row, column, value);
			break;
	}
}

// --- Reading ---

double AIFactTable::number_at(int64_t row, int64_t column, int64_t tick) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), 0.0);
	const Column &settings = _columns[size_t(column)];
	if (settings.computed == BY_CALLABLE) {
		return double(settings.getter.call(row, tick));
	}
	if (settings.computed == FLOORED) {
		const double gained = settings.source >= 0 ? number_at(row, settings.source, tick) : 0.0;
		const double floor_value = number_at(row, settings.gate, tick) >= settings.gate_at_least ? number_at(row, settings.floor_column, tick) : 0.0;
		return clamp_like_godot(std::max(gained, floor_value), 0.0, number_at(row, settings.cap_column, tick));
	}
	ERR_FAIL_COND_V(settings.type != NUMBER || settings.slot < 0, 0.0); // a number column's own store only
	const double value = _numbers[size_t(settings.slot)][size_t(row)];
	if (settings.written_slot < 0) {
		return value;
	}
	const int64_t written = _written[size_t(settings.written_slot)][size_t(row)];
	if (written < 0) {
		return value; // never written: the default, unfaded
	}
	if (settings.held >= 0 && tick <= _ints[size_t(_columns[size_t(settings.held)].slot)][size_t(row)]) {
		return value;
	}
	if (!settings.fades) {
		return value; // its fade was taken off while the game ran
	}
	const bool alternative = _picked_alternative[size_t(settings.written_slot)][size_t(row)] != 0 && settings.has_alternative_fade;
	const fade_math::Fade &fade = alternative ? settings.alternative_fade : settings.fade;
	// value_at of a negative tick count is full, so the delay needs no special case.
	return value * fade_math::value_at(fade, double(tick - written - fade.delay));
}

double AIFactTable::written_number_at(int64_t row, int64_t column) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), 0.0);
	ERR_FAIL_COND_V(_columns[size_t(column)].type != NUMBER || _columns[size_t(column)].slot < 0, 0.0); // a computed one has no store
	return _numbers[size_t(_columns[size_t(column)].slot)][size_t(row)];
}

int64_t AIFactTable::written_tick_at(int64_t row, int64_t column) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), -1);
	const int written_slot = _columns[size_t(column)].written_slot;
	return written_slot >= 0 ? _written[size_t(written_slot)][size_t(row)] : -1;
}

int64_t AIFactTable::ticks_at(int64_t row, int64_t column) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), -1);
	ERR_FAIL_COND_V(_columns[size_t(column)].type != TICKS && _columns[size_t(column)].type != ENTITY, -1);
	return _ints[size_t(_columns[size_t(column)].slot)][size_t(row)];
}

int64_t AIFactTable::entity_value_at(int64_t row, int64_t column) const {
	return ticks_at(row, column);
}

Vector3 AIFactTable::position_at(int64_t row, int64_t column) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), Vector3());
	ERR_FAIL_COND_V(_columns[size_t(column)].type != POSITION, Vector3());
	return _positions[size_t(_columns[size_t(column)].slot)][size_t(row)];
}

bool AIFactTable::flag_at(int64_t row, int64_t column) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), false);
	ERR_FAIL_COND_V(_columns[size_t(column)].type != FLAG, false);
	return _flags[size_t(_columns[size_t(column)].slot)][size_t(row)] != 0;
}

PackedInt64Array AIFactTable::tags_at(int64_t row, int64_t column) const {
	PackedInt64Array words;
	ERR_FAIL_COND_V(!valid_cell(row, column), words);
	ERR_FAIL_COND_V(_columns[size_t(column)].type != TAGS, words);
	const std::vector<int64_t> &values = _tags[size_t(_columns[size_t(column)].slot)];
	const size_t start = size_t(row) * size_t(_tag_words);
	words.resize(_tag_words);
	for (int64_t i = 0; i < _tag_words; ++i) {
		words.set(i, values[start + size_t(i)]);
	}
	return words;
}

double AIFactTable::read_as_number(int64_t row, int64_t column, int64_t tick) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), 0.0);
	switch (_columns[size_t(column)].type) {
		case NUMBER:
			return number_at(row, column, tick);
		case TICKS: {
			const int64_t written = ticks_at(row, column);
			if (written < 0) {
				return FAR;
			}
			return double(tick - written) * 60.0 / double(_rate);
		}
		case FLAG:
			return flag_at(row, column) ? 1.0 : 0.0;
		case ENTITY:
			return double(entity_value_at(row, column));
	}
	return 0.0;
}

Variant AIFactTable::value_at(int64_t row, int64_t column, int64_t tick) const {
	ERR_FAIL_COND_V(!valid_cell(row, column), Variant());
	switch (_columns[size_t(column)].type) {
		case NUMBER:
			return number_at(row, column, tick);
		case TICKS:
		case ENTITY:
			return ticks_at(row, column);
		case POSITION:
			return position_at(row, column);
		case FLAG:
			return flag_at(row, column);
		case TAGS:
			return tags_at(row, column);
	}
	return Variant();
}

// --- Queries ---

int64_t AIFactTable::run_query(const PackedInt32Array &filter_columns, const PackedFloat64Array &filter_at_least,
		const PackedInt32Array &filter_or_columns, const PackedInt32Array &term_columns, const PackedInt32Array &term_kinds, const PackedFloat64Array &term_weights,
		const PackedFloat64Array &term_ranges, int64_t position_column, const Vector3 &from, int64_t current, double switch_margin,
		int64_t tick) const {
	QuerySettings settings;
	settings.filters = int(std::min(filter_columns.size(), filter_at_least.size()));
	settings.filter_columns = filter_columns.ptr();
	settings.filter_at_least = filter_at_least.ptr();
	settings.filter_or_columns = filter_or_columns.ptr();
	settings.filter_or_count = int(filter_or_columns.size());
	settings.terms = int(std::min({ term_columns.size(), term_kinds.size(), term_weights.size(), term_ranges.size() }));
	settings.term_columns = term_columns.ptr();
	settings.term_kinds = term_kinds.ptr();
	settings.term_weights = term_weights.ptr();
	settings.term_ranges = term_ranges.ptr();
	settings.position_column = position_column;
	return best_row(settings, from, current, switch_margin, tick);
}

int64_t AIFactTable::run_query_and_write(const Array &filter_names, const PackedFloat64Array &filter_at_least, const Array &filter_or_names,
		const Array &term_names, const PackedInt32Array &term_kinds, const PackedFloat64Array &term_weights, const PackedFloat64Array &term_ranges,
		const StringName &position_name, const Vector3 &from, int64_t current, double switch_margin, int64_t tick, Object *blackboard,
		int64_t blackboard_row, const StringName &writes, const StringName &writes_position) {
	// A query has a handful of filters and terms: their column numbers on the stack, looked up by name here (a hash lookup each)
	// rather than by GDScript calling column_index once per name, which was a third of the target selector's time.
	constexpr int MOST = 16;
	const int filters = int(std::min({ filter_names.size(), filter_at_least.size(), filter_or_names.size() }));
	const int terms = int(std::min({ term_names.size(), term_kinds.size(), term_weights.size(), term_ranges.size() }));
	ERR_FAIL_COND_V_MSG(filters > MOST || terms > MOST, -1, "AIFactTable.run_query_and_write: more than 16 filters or terms; use run_query.");
	const int64_t where = column_index(position_name);
	int32_t filter_columns[MOST];
	int32_t or_columns[MOST];
	int32_t term_columns[MOST];
	for (int i = 0; i < filters; ++i) {
		filter_columns[i] = int32_t(column_index(filter_names[i]));
		const StringName or_name = filter_or_names[i];
		or_columns[i] = or_name == StringName() ? -1 : int32_t(column_index(or_name));
	}
	for (int i = 0; i < terms; ++i) {
		// A distance or nearness term reads the position column (AIQuery.run does the same).
		term_columns[i] = term_kinds[i] == TERM_COLUMN ? int32_t(column_index(term_names[i])) : int32_t(where);
	}
	QuerySettings settings;
	settings.filters = filters;
	settings.filter_columns = filter_columns;
	settings.filter_at_least = filter_at_least.ptr();
	settings.filter_or_columns = or_columns;
	settings.filter_or_count = filters;
	settings.terms = terms;
	settings.term_columns = term_columns;
	settings.term_kinds = term_kinds.ptr();
	settings.term_weights = term_weights.ptr();
	settings.term_ranges = term_ranges.ptr();
	settings.position_column = where;
	const int64_t row = best_row(settings, from, current, switch_margin, tick);
	// AIQuery.write_result's writes, in its order (the columns are made in the same order on both twins).
	if (blackboard == nullptr || writes == StringName()) {
		return row;
	}
	AIFactTable *board = Object::cast_to<AIFactTable>(blackboard);
	ERR_FAIL_NULL_V_MSG(board, row, "AIFactTable.run_query_and_write: the blackboard isn't an AIFactTable; nothing written.");
	board->write_entity(blackboard_row, board->ensure_column(writes, ENTITY), row >= 0 ? _entities[size_t(row)] : -1);
	if (row >= 0 && where >= 0) {
		board->write_position(blackboard_row, board->ensure_column(writes_position, POSITION), position_at(row, where));
	}
	return row;
}

int64_t AIFactTable::best_row(const QuerySettings &settings, const Vector3 &from, int64_t current, double switch_margin, int64_t tick) const {
	constexpr double EPSILON = 0.000001;
	const int64_t position_column = settings.position_column;
	const bool has_position = position_column >= 0 && position_column < int64_t(_columns.size()) && _columns[size_t(position_column)].type == POSITION;
	const int filters = settings.filters;
	const int terms = settings.terms;
	int64_t best = -1;
	double best_score = -INFINITY;
	double best_distance = INFINITY;
	int64_t current_row = -1;
	double current_score = -INFINITY;
	for (int64_t row = 0; row < int64_t(_entities.size()); ++row) {
		const int64_t id = _instance_ids[size_t(row)];
		if (id == 0 || ObjectDB::get_instance(uint64_t(id)) == nullptr) {
			continue; // its entity is gone
		}
		bool passes = true;
		for (int i = 0; i < filters && passes; ++i) {
			const int32_t column = settings.filter_columns[i];
			if (column == -2) {
				continue; // an empty filter
			}
			passes = column >= 0 && column < int32_t(_columns.size()) && read_as_number(row, column, tick) >= settings.filter_at_least[i];
			const int32_t or_column = i < settings.filter_or_count ? settings.filter_or_columns[i] : -1;
			if (!passes && or_column >= 0 && or_column < int32_t(_columns.size())) {
				passes = read_as_number(row, or_column, tick) >= settings.filter_at_least[i];
			}
		}
		if (!passes) {
			continue;
		}
		double distance = 0.0;
		if (has_position) {
			// AIQuery._flat: a Vector2, whose 32-bit floats round the same way GDScript's do.
			const Vector3 &at = _positions[size_t(_columns[size_t(position_column)].slot)][size_t(row)];
			distance = double(Vector2(real_t(double(at.x) - double(from.x)), real_t(double(at.z) - double(from.z))).length());
		}
		double score = 0.0;
		for (int i = 0; i < terms; ++i) {
			const int32_t column = settings.term_columns[i];
			if (column < 0 || column >= int32_t(_columns.size())) {
				continue;
			}
			double value = 0.0;
			const double range = settings.term_ranges[i];
			switch (settings.term_kinds[i]) {
				case TERM_DISTANCE:
					value = distance;
					break;
				case TERM_NEARNESS:
					value = range > 0.0 ? 1.0 - clamp_like_godot(distance / range, 0.0, 1.0) : (distance <= 0.0 ? 1.0 : 0.0);
					break;
				default:
					value = read_as_number(row, column, tick);
					break;
			}
			score += settings.term_weights[i] * value;
		}
		const int64_t entity = _entities[size_t(row)];
		if (entity == current) {
			current_row = row;
			current_score = score;
		}
		if (score > best_score + EPSILON || (std::abs(score - best_score) <= EPSILON && (distance < best_distance
				|| (distance == best_distance && best >= 0 && entity < _entities[size_t(best)])))) {
			best = row;
			best_score = score;
			best_distance = distance;
		}
	}
	if (current_row >= 0 && best != current_row && best_score <= current_score + switch_margin) {
		return current_row; // not beaten by the margin
	}
	return best;
}

// --- Internals ---

bool AIFactTable::at_least_one(int64_t row, int64_t column, int64_t tick) const {
	switch (_columns[size_t(column)].type) {
		case FLAG:
			return flag_at(row, column);
		case NUMBER:
			return number_at(row, column, tick) >= 1.0;
	}
	return false;
}

void AIFactTable::link_columns() {
	for (size_t index = 0; index < _columns.size(); ++index) {
		Column &column = _columns[index];
		int held = column.held_by != StringName() ? int(column_index(column.held_by)) : -1;
		if (held >= 0 && _columns[size_t(held)].type != TICKS) {
			warn_once(vformat("held_%s", column.name), vformat("AIFactTable: column %s is held by %s, which isn't a ticks column; it isn't held.", column.name, column.held_by));
			held = -1;
		}
		column.held = held;
		int alternative = column.alternative_when != StringName() ? int(column_index(column.alternative_when)) : -1;
		if (alternative >= 0 && (alternative == int(index) || _columns[size_t(alternative)].alternative_when != StringName())) {
			warn_once(vformat("alternative_%s", column.name), vformat("AIFactTable: column %s picks its fade by %s, which picks its own by another column; it isn't used.", column.name, column.alternative_when));
			alternative = -1;
		}
		column.alternative = alternative;
	}
	_forget_column = _forget_when_faded != StringName() ? int(column_index(_forget_when_faded)) : -1;
}

void AIFactTable::changed(int64_t column) {
	_version += 1;
	if (_columns[size_t(column)].recorded) {
		emit_signal("recorded_changed");
	}
}

void AIFactTable::warn_once(const String &key, const String &message) {
	if (!_warned.has(key)) {
		_warned[key] = true;
		UtilityFunctions::push_warning(message);
	}
}

void AIFactTable::_bind_methods() {
	ADD_SIGNAL(MethodInfo("recorded_changed"));
	ClassDB::bind_method(D_METHOD("set_forget_when_faded", "column_name"), &AIFactTable::set_forget_when_faded);
	ClassDB::bind_method(D_METHOD("get_forget_when_faded"), &AIFactTable::get_forget_when_faded);
	ClassDB::bind_method(D_METHOD("set_forget_dead", "on"), &AIFactTable::set_forget_dead);
	ClassDB::bind_method(D_METHOD("get_forget_dead"), &AIFactTable::get_forget_dead);
	ClassDB::bind_method(D_METHOD("get_version"), &AIFactTable::get_version);
	ClassDB::bind_method(D_METHOD("set_tick_rate", "rate"), &AIFactTable::set_tick_rate);
	ClassDB::bind_method(D_METHOD("get_tick_rate"), &AIFactTable::get_tick_rate);
	ClassDB::bind_method(D_METHOD("set_tag_words", "words"), &AIFactTable::set_tag_words);
	ADD_PROPERTY(PropertyInfo(Variant::STRING_NAME, "forget_when_faded"), "set_forget_when_faded", "get_forget_when_faded");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "forget_dead"), "set_forget_dead", "get_forget_dead");
	ADD_PROPERTY(PropertyInfo(Variant::INT, "version"), "", "get_version");

	ClassDB::bind_method(D_METHOD("add_column", "column"), &AIFactTable::add_column);
	ClassDB::bind_method(D_METHOD("add_computed_column", "column_name", "getter"), &AIFactTable::add_computed_column);
	ClassDB::bind_method(D_METHOD("add_floored_column", "column_name", "source", "gate", "gate_at_least", "floor_column", "cap_column"), &AIFactTable::add_floored_column);
	ClassDB::bind_method(D_METHOD("set_floored_threshold", "column", "gate_at_least"), &AIFactTable::set_floored_threshold);
	ClassDB::bind_method(D_METHOD("is_computed", "column"), &AIFactTable::is_computed);
	ClassDB::bind_method(D_METHOD("ensure_column", "column_name", "column_type"), &AIFactTable::ensure_column);
	ClassDB::bind_method(D_METHOD("column_index", "column_name"), &AIFactTable::column_index);
	ClassDB::bind_method(D_METHOD("get_column", "index"), &AIFactTable::get_column);
	ClassDB::bind_method(D_METHOD("column_count"), &AIFactTable::column_count);
	ClassDB::bind_method(D_METHOD("refresh_columns"), &AIFactTable::refresh_columns);

	ClassDB::bind_method(D_METHOD("row_count"), &AIFactTable::row_count);
	ClassDB::bind_method(D_METHOD("row_of", "entity_number"), &AIFactTable::row_of);
	ClassDB::bind_method(D_METHOD("add_row", "entity_number", "node"), &AIFactTable::add_row, DEFVAL(Variant()));
	ClassDB::bind_method(D_METHOD("entity_at", "row"), &AIFactTable::entity_at);
	ClassDB::bind_method(D_METHOD("node_at", "row"), &AIFactTable::node_at);
	ClassDB::bind_method(D_METHOD("remove_row", "row"), &AIFactTable::remove_row);
	ClassDB::bind_method(D_METHOD("clear"), &AIFactTable::clear);
	ClassDB::bind_method(D_METHOD("forget", "tick"), &AIFactTable::forget);

	ClassDB::bind_method(D_METHOD("write_number", "row", "column", "value", "tick"), &AIFactTable::write_number);
	ClassDB::bind_method(D_METHOD("write_ticks", "row", "column", "value", "tick"), &AIFactTable::write_ticks);
	ClassDB::bind_method(D_METHOD("write_entity", "row", "column", "entity_number"), &AIFactTable::write_entity);
	ClassDB::bind_method(D_METHOD("write_position", "row", "column", "value"), &AIFactTable::write_position);
	ClassDB::bind_method(D_METHOD("write_flag", "row", "column", "value"), &AIFactTable::write_flag);
	ClassDB::bind_method(D_METHOD("write_tags", "row", "column", "words"), &AIFactTable::write_tags);
	ClassDB::bind_method(D_METHOD("write", "row", "column", "value", "tick"), &AIFactTable::write);

	ClassDB::bind_method(D_METHOD("number_at", "row", "column", "tick"), &AIFactTable::number_at);
	ClassDB::bind_method(D_METHOD("written_number_at", "row", "column"), &AIFactTable::written_number_at);
	ClassDB::bind_method(D_METHOD("written_tick_at", "row", "column"), &AIFactTable::written_tick_at);
	ClassDB::bind_method(D_METHOD("ticks_at", "row", "column"), &AIFactTable::ticks_at);
	ClassDB::bind_method(D_METHOD("entity_value_at", "row", "column"), &AIFactTable::entity_value_at);
	ClassDB::bind_method(D_METHOD("position_at", "row", "column"), &AIFactTable::position_at);
	ClassDB::bind_method(D_METHOD("flag_at", "row", "column"), &AIFactTable::flag_at);
	ClassDB::bind_method(D_METHOD("tags_at", "row", "column"), &AIFactTable::tags_at);
	ClassDB::bind_method(D_METHOD("read_as_number", "row", "column", "tick"), &AIFactTable::read_as_number);
	ClassDB::bind_method(D_METHOD("value_at", "row", "column", "tick"), &AIFactTable::value_at);
	ClassDB::bind_method(D_METHOD("run_query", "filter_columns", "filter_at_least", "filter_or_columns", "term_columns", "term_kinds", "term_weights", "term_ranges",
			"position_column", "from", "current", "switch_margin", "tick"), &AIFactTable::run_query);
	ClassDB::bind_method(D_METHOD("run_query_and_write", "filter_names", "filter_at_least", "filter_or_names", "term_names", "term_kinds", "term_weights",
			"term_ranges", "position_name", "from", "current", "switch_margin", "tick", "blackboard", "blackboard_row", "writes", "writes_position"),
			&AIFactTable::run_query_and_write);
}
