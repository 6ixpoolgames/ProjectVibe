// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// EntityTable: the shared table of plain entity data. Described in entity_table.h. Every rule here mirrors
// assets/scripts/pawn/EntityTableGD.gd; a change to one goes in the other, and entity_table_selftest runs both.
#include "entity_table.h"

#include <godot_cpp/classes/box_shape3d.hpp> // these five for read_body
#include <godot_cpp/classes/capsule_shape3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/cylinder_shape3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/sphere_shape3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>

using namespace godot;

EntityTable::EntityTable() :
		_team_name("team"), _dead_name("dead") {
	// The built-in optional columns, off until something switches them on. Their defaults are what an entity without the property
	// would mean: standing still, facing -Z, in the air, fully visible.
	auto built_in = [this](const char *name, Variant::Type type, const Variant &default_value) {
		Column column;
		column.name = StringName(name);
		column.property = column.name;
		column.type = type;
		column.default_value = default_value;
		_columns.push_back(column);
	};
	built_in("velocity", Variant::VECTOR3, Vector3());
	built_in("yaw", Variant::FLOAT, 0.0);
	built_in("grounded", Variant::BOOL, false);
	built_in("detectability", Variant::FLOAT, 1.0);
	// Detectability is a stat (StatusManager.DETECTABILITY), pushed here when it changes instead of read from every entity at every
	// refresh.
	_columns.back().pushed = true;
}

bool EntityTable::is_core(const StringName &name) const {
	return name == StringName("key") || name == StringName("kind") || name == StringName("position") || name == StringName("team")
			|| name == StringName("dead");
}

// --- Slots ---

size_t EntityTable::take_slot() {
	for (size_t i = 0; i < _free.size(); ++i) {
		const size_t slot = _free[i];
		if (_refreshed_tick - _freed_at[slot] >= _reuse_delay) {
			_free.erase(_free.begin() + int64_t(i));
			_generations[slot] += 1;
			return slot;
		}
	}
	const size_t slot = _keys.size();
	_keys.push_back(-1);
	_ids.push_back(0);
	_nodes.push_back(nullptr);
	_positions.push_back(Vector3());
	_teams.push_back(0);
	_dead.push_back(0);
	_kinds.push_back(OTHER);
	_generations.push_back(0);
	_freed_at.push_back(-1);
	_bodies.push_back(Body());
	for (Column &column : _columns) {
		if (!column.on()) {
			continue;
		}
		if (column.pushed) {
			column.unread.push_back(1);
		}
		if (column.type == Variant::FLOAT) {
			column.numbers.push_back(double(column.default_value));
		} else if (column.type == Variant::VECTOR3) {
			column.vectors.push_back(Vector3(column.default_value));
		} else if (column.type == Variant::PACKED_INT64_ARRAY) {
			column.words.resize(column.words.size() + size_t(_tag_words), 0);
		} else {
			column.whole_numbers.push_back(column.type == Variant::BOOL ? (bool(column.default_value) ? 1 : 0) : int64_t(column.default_value));
		}
	}
	return slot;
}

void EntityTable::free_slot(size_t slot) {
	_slot_of.erase(_ids[slot]);
	_keys[slot] = -1;
	_ids[slot] = 0;
	_nodes[slot] = nullptr;
	_dead[slot] = 0;
	_freed_at[slot] = _refreshed_tick;
	_bodies[slot] = Body();
	_free.insert(std::upper_bound(_free.begin(), _free.end(), slot), slot); // lowest first
	_live -= 1;
	// Nothing waits for an entity that left.
	++_version;
}

void EntityTable::reset_slot_columns(size_t slot) {
	for (Column &column : _columns) {
		if (!column.on()) {
			continue;
		}
		if (column.pushed) {
			column.unread[slot] = 1;
		}
		write_column(column, slot, column.default_value);
	}
}

bool EntityTable::add(Object *entity, int64_t key, int64_t kind) {
	if (entity == nullptr || _slot_of.count(entity->get_instance_id()) > 0) {
		return false;
	}
	before_change(); // no job may be reading while the arrays change
	const size_t slot = take_slot();
	_keys[slot] = key;
	_ids[slot] = entity->get_instance_id();
	_nodes[slot] = nullptr;
	_positions[slot] = Vector3();
	_teams[slot] = 0;
	_dead[slot] = 0;
	_kinds[slot] = kind;
	_freed_at[slot] = -1;
	_bodies[slot] = read_body(entity);
	reset_slot_columns(slot);
	_slot_of[_ids[slot]] = uint32_t(slot);
	_live += 1;
	++_version;
	_stale = true;
	return true;
}

void EntityTable::remove(Object *entity) {
	if (entity == nullptr) {
		return;
	}
	auto found = _slot_of.find(entity->get_instance_id());
	if (found == _slot_of.end()) {
		return;
	}
	before_change();
	const uint64_t id = entity->get_instance_id();
	free_slot(found->second);
	for (size_t i = _waiting.size(); i-- > 0;) {
		if (_waiting[i].id == id) {
			_waiting.erase(_waiting.begin() + int64_t(i));
		}
	}
}

void EntityTable::set_key(Object *entity, int64_t key) {
	if (entity == nullptr) {
		return;
	}
	auto found = _slot_of.find(entity->get_instance_id());
	if (found == _slot_of.end()) {
		return;
	}
	before_change();
	_keys[found->second] = key;
	++_version;
}

int64_t EntityTable::get_count() const {
	return _live;
}

void EntityTable::set_reuse_delay(int64_t ticks) {
	_reuse_delay = std::max<int64_t>(0, ticks);
}

bool EntityTable::refresh(int64_t tick) {
	if (!_stale && tick == _refreshed_tick) {
		return false;
	}
	before_change();
	_refreshed_tick = tick; // first, so a slot freed during the read counts from this tick
	for (size_t slot = 0; slot < _ids.size(); ++slot) {
		if (_ids[slot] == 0) {
			continue;
		}
		Node3D *node = Object::cast_to<Node3D>(ObjectDB::get_instance(_ids[slot]));
		if (node == nullptr) {
			free_slot(slot); // freed without leaving the tree first
			continue;
		}
		_nodes[slot] = node;
		_positions[slot] = node->get_global_position();
		_teams[slot] = int64_t(node->get(_team_name));
		_dead[slot] = bool(node->get(_dead_name)) ? 1 : 0;
		for (Column &column : _columns) {
			if (!column.on()) {
				continue;
			}
			// A pushed column reads its property only the first time.
			if (column.pushed) {
				if (!column.unread[slot]) {
					continue;
				}
				column.unread[slot] = 0;
			}
			read_column(column, slot, node);
		}
	}
	++_version;
	// Pushes still waiting from earlier refreshes first, then the ones since the last refresh, oldest first, so the newest wins. One
	// that can't land yet (its column off, or its entity not joined) waits, replacing an older wait for the same entity and column.
	std::vector<Push> pending;
	pending.swap(_waiting);
	pending.insert(pending.end(), _pushes.begin(), _pushes.end());
	_pushes.clear();
	for (const Push &push : pending) {
		auto found = _slot_of.find(push.id);
		Column &column = _columns[size_t(push.column)];
		if (found != _slot_of.end() && column.on()) {
			write_column(column, found->second, push.value);
			column.unread[found->second] = 0; // pushed: newer than its property's first read
			continue;
		}
		bool replaced = false;
		for (Push &waiting : _waiting) {
			if (waiting.id == push.id && waiting.column == push.column) {
				waiting.value = push.value;
				replaced = true;
				break;
			}
		}
		if (!replaced) {
			_waiting.push_back(push);
		}
	}
	_stale = false;
	return true;
}

int64_t EntityTable::get_refreshed_tick() const {
	return _refreshed_tick;
}

void EntityTable::mark_stale() {
	_stale = true;
}

// --- Columns ---

bool EntityTable::require_column(const StringName &name) {
	Column *column = find_column(name, "require_column");
	if (column == nullptr) {
		return false;
	}
	const bool was_on = column->on();
	column->required = true;
	switched(*column, was_on);
	return true;
}

bool EntityTable::enable_column(const StringName &name) {
	Column *column = find_column(name, "enable_column");
	if (column == nullptr) {
		return false;
	}
	const bool was_on = column->on();
	column->enabled = true;
	switched(*column, was_on);
	return true;
}

bool EntityTable::disable_column(const StringName &name) {
	Column *column = find_column(name, "disable_column");
	if (column == nullptr) {
		return false;
	}
	const bool was_on = column->on();
	column->enabled = false;
	if (column->required) {
		UtilityFunctions::push_warning("EntityTable: the column \"", name, "\" stays on, because a system that reads it requires it.");
	}
	switched(*column, was_on);
	return true;
}

bool EntityTable::add_column(const StringName &name, int64_t type, const StringName &property, const Variant &default_value) {
	if (is_core(name) || column_index(name) >= 0) {
		UtilityFunctions::push_error("EntityTable.add_column: there's already a column called \"", name, "\".");
		return false;
	}
	const Variant::Type kind = Variant::Type(type);
	if (kind != Variant::FLOAT && kind != Variant::INT && kind != Variant::BOOL && kind != Variant::VECTOR3) {
		UtilityFunctions::push_error("EntityTable.add_column: \"", name, "\" must be TYPE_FLOAT, TYPE_INT, TYPE_BOOL or TYPE_VECTOR3.");
		return false;
	}
	Column column;
	column.name = name;
	column.property = property;
	column.type = kind;
	column.default_value = default_value;
	before_change(); // sensing workers read _columns: wait for them before the vector may move
	_columns.push_back(column);
	return enable_column(name); // a game adds a column to use it
}

bool EntityTable::is_column_on(const StringName &name) const {
	if (is_core(name)) {
		return true;
	}
	const int i = column_index(name);
	return i >= 0 && _columns[size_t(i)].on();
}

bool EntityTable::has_column(const StringName &name) const {
	return is_core(name) || column_index(name) >= 0;
}

PackedStringArray EntityTable::get_column_names() const {
	PackedStringArray names;
	for (const char *core : { "key", "kind", "position", "team", "dead" }) {
		names.push_back(core);
	}
	for (const Column &column : _columns) {
		names.push_back(String(column.name));
	}
	return names;
}

Variant EntityTable::get_column(const StringName &name) const {
	if (name == StringName("key")) {
		return get_keys();
	}
	if (name == StringName("kind") || name == StringName("team") || name == StringName("dead")) {
		PackedInt64Array out;
		const size_t count = _keys.size();
		for (size_t i = 0; i < count; ++i) {
			out.push_back(name == StringName("kind") ? _kinds[i] : (name == StringName("team") ? _teams[i] : int64_t(_dead[i])));
		}
		return out;
	}
	if (name == StringName("position")) {
		PackedVector3Array out;
		for (const Vector3 &v : _positions) {
			out.push_back(v);
		}
		return out;
	}
	const int i = column_index(name);
	if (i < 0) {
		return Variant();
	}
	const Column &column = _columns[size_t(i)];
	if (column.type == Variant::FLOAT) {
		PackedFloat64Array out;
		for (double v : column.numbers) {
			out.push_back(v);
		}
		return out;
	}
	if (column.type == Variant::VECTOR3) {
		PackedVector3Array out;
		for (const Vector3 &v : column.vectors) {
			out.push_back(v);
		}
		return out;
	}
	if (column.type == Variant::PACKED_INT64_ARRAY) {
		PackedInt64Array out; // every slot's words, one after another
		for (int64_t v : column.words) {
			out.push_back(v);
		}
		return out;
	}
	PackedInt64Array out;
	for (int64_t v : column.whole_numbers) {
		out.push_back(v);
	}
	return out;
}

int EntityTable::column_index(const StringName &name) const {
	for (size_t i = 0; i < _columns.size(); ++i) {
		if (_columns[i].name == name) {
			return int(i);
		}
	}
	return -1;
}

EntityTable::Column *EntityTable::find_column(const StringName &name, const char *asked_by) {
	const int i = column_index(name);
	if (i < 0) {
		UtilityFunctions::push_error("EntityTable.", asked_by, ": no column called \"", name, "\". Built-in ones: velocity, yaw, grounded, detectability; add others with add_column.");
		return nullptr;
	}
	return &_columns[size_t(i)];
}

// A column switched on gets a value for every slot (its default until the next refresh reads them); one switched off lets its memory go.
void EntityTable::switched(Column &column, bool was_on) {
	if (column.on() == was_on) {
		return;
	}
	before_change();
	if (column.on()) {
		resize_column(column);
		if (column.pushed) {
			column.unread.assign(_keys.size(), 1); // each entity's property is read once, at the next refresh
		}
		_stale = true; // the next refresh reads its real values
	} else {
		column.numbers = std::vector<double>();
		column.whole_numbers = std::vector<int64_t>();
		column.vectors = std::vector<Vector3>();
		column.words = std::vector<int64_t>();
		column.unread = std::vector<uint8_t>();
	}
	++_version;
}

void EntityTable::resize_column(Column &column) {
	const size_t count = _keys.size();
	if (column.type == Variant::FLOAT) {
		column.numbers.assign(count, double(column.default_value));
	} else if (column.type == Variant::VECTOR3) {
		column.vectors.assign(count, Vector3(column.default_value));
	} else if (column.type == Variant::PACKED_INT64_ARRAY) {
		column.words.assign(count * size_t(_tag_words), 0);
	} else {
		column.whole_numbers.assign(count, column.type == Variant::BOOL ? (bool(column.default_value) ? 1 : 0) : int64_t(column.default_value));
	}
}

void EntityTable::read_column(Column &column, size_t slot, Object *node) {
	Variant value = node->get(column.property);
	if (value.get_type() == Variant::NIL) {
		value = column.default_value; // the entity doesn't have this property
	}
	write_column(column, slot, value); // shared with set_value's pushes
}

void EntityTable::write_column(Column &column, size_t slot, const Variant &value) {
	if (column.type == Variant::FLOAT) {
		column.numbers[slot] = double(value);
	} else if (column.type == Variant::VECTOR3) {
		column.vectors[slot] = Vector3(value);
	} else if (column.type == Variant::PACKED_INT64_ARRAY) {
		const PackedInt64Array given = value.get_type() == Variant::PACKED_INT64_ARRAY ? PackedInt64Array(value) : PackedInt64Array();
		for (int64_t i = 0; i < _tag_words; ++i) {
			column.words[slot * size_t(_tag_words) + size_t(i)] = i < given.size() ? given[i] : 0;
		}
	} else if (column.type == Variant::BOOL) {
		column.whole_numbers[slot] = bool(value) ? 1 : 0;
	} else {
		column.whole_numbers[slot] = int64_t(value);
	}
}

bool EntityTable::add_pushed_column(const StringName &name, int64_t type, const StringName &property, const Variant &default_value) {
	if (!add_column(name, type, property, default_value)) {
		return false;
	}
	// add_column switched it on already, before it was a pushed one: every entity's property is still to be read once.
	Column &column = _columns.back();
	column.pushed = true;
	if (column.on()) {
		column.unread.assign(_keys.size(), 1);
	}
	return true;
}

bool EntityTable::add_typed_column(const StringName &name, int64_t column_type, const StringName &property, const Variant &default_value,
		bool pushed) {
	const Variant::Type kind = column_types::variant_type_of(int(column_type));
	if (kind == Variant::NIL) {
		UtilityFunctions::push_error("EntityTable.add_typed_column: \"", name, "\" needs one of AIFactColumn.Type's types.");
		return false;
	}
	if (kind == Variant::PACKED_INT64_ARRAY) {
		if (is_core(name) || column_index(name) >= 0) {
			UtilityFunctions::push_error("EntityTable.add_typed_column: there's already a column called \"", name, "\".");
			return false;
		}
		Column column;
		column.name = name;
		column.property = property;
		column.type = kind;
		column.default_value = PackedInt64Array();
		before_change(); // as in add_column: no reader while the vector may move
		_columns.push_back(column);
		if (!enable_column(name)) {
			return false;
		}
	} else if (!add_column(name, int64_t(kind), property, column_type == column_types::TICKS || column_type == column_types::ENTITY
					? Variant(int64_t(default_value.get_type() == Variant::NIL ? -1 : int64_t(default_value)))
					: default_value)) {
		return false;
	}
	if (pushed) {
		Column &column = _columns.back();
		column.pushed = true;
		if (column.on()) {
			column.unread.assign(_keys.size(), 1);
		}
	}
	return true;
}

void EntityTable::set_tag_words(int64_t words) {
	for (const Column &column : _columns) {
		if (column.type == Variant::PACKED_INT64_ARRAY) {
			return; // settled by the first tags column
		}
	}
	_tag_words = std::max<int64_t>(1, words);
}

bool EntityTable::set_value(Object *entity, const StringName &column_name, const Variant &value) {
	const int column = column_index(column_name);
	if (column < 0 || !_columns[size_t(column)].pushed) {
		UtilityFunctions::push_error("EntityTable.set_value: \"", column_name, "\" isn't a pushed column (add_pushed_column).");
		return false;
	}
	if (entity == nullptr) {
		return false;
	}
	// Kept until the next refresh, whether or not the entity or the column is there now: a stat can push before its entity joins.
	// Not marked stale: the push waits for the next tick's refresh, so the rest of this tick reads the table as it was.
	_pushes.push_back(Push{ entity->get_instance_id(), column, value });
	return true;
}

void EntityTable::before_change() {
	_change_guard.before_change(); // waits for every reader (change_guard.h)
}

// --- For GDScript ---

PackedInt64Array EntityTable::get_keys() const {
	PackedInt64Array out;
	out.resize(int64_t(_keys.size()));
	for (size_t i = 0; i < _keys.size(); ++i) {
		out[int64_t(i)] = _keys[i];
	}
	return out;
}

int64_t EntityTable::get_slot(Object *entity) const {
	if (entity == nullptr) {
		return -1;
	}
	auto found = _slot_of.find(entity->get_instance_id());
	return found == _slot_of.end() ? -1 : int64_t(found->second);
}

int64_t EntityTable::get_generation(int64_t slot) const {
	return slot >= 0 && slot < int64_t(_generations.size()) ? _generations[size_t(slot)] : -1;
}

bool EntityTable::is_slot_live(int64_t slot) const {
	return slot >= 0 && slot < int64_t(_ids.size()) && _ids[size_t(slot)] != 0;
}

Dictionary EntityTable::get_row(int64_t slot) const {
	Dictionary row;
	if (!is_slot_live(slot)) {
		return row;
	}
	const size_t i = size_t(slot);
	row["key"] = _keys[i];
	row["kind"] = _kinds[i];
	row["team"] = _teams[i];
	row["dead"] = _dead[i] != 0;
	row["position"] = _positions[i];
	row["generation"] = _generations[i];
	// And every column that's on.
	for (const Column &column : _columns) {
		if (!column.on()) {
			continue;
		}
		if (column.type == Variant::FLOAT) {
			row[String(column.name)] = column.numbers[i];
		} else if (column.type == Variant::VECTOR3) {
			row[String(column.name)] = column.vectors[i];
		} else if (column.type == Variant::PACKED_INT64_ARRAY) {
			PackedInt64Array words;
			for (int64_t w = 0; w < _tag_words; ++w) {
				words.push_back(column.words[i * size_t(_tag_words) + size_t(w)]);
			}
			row[String(column.name)] = words;
		} else if (column.type == Variant::BOOL) {
			row[String(column.name)] = column.whole_numbers[i] != 0;
		} else {
			row[String(column.name)] = column.whole_numbers[i];
		}
	}
	return row;
}

// See Body in the header. Read once, on joining: an entity's collision shape is part of its scene and doesn't change in play.
EntityTable::Body EntityTable::read_body(Object *entity) {
	Body body;
	Node *node = Object::cast_to<Node>(entity);
	if (node == nullptr) {
		return body;
	}
	for (int64_t i = 0; i < node->get_child_count(); ++i) {
		CollisionShape3D *holder = Object::cast_to<CollisionShape3D>(node->get_child(i));
		if (holder == nullptr || holder->is_disabled() || holder->get_shape().is_null()) {
			continue;
		}
		Ref<Shape3D> shape = holder->get_shape();
		body.local = holder->get_transform();
		bool stood_in = false;
		if (CapsuleShape3D *capsule = Object::cast_to<CapsuleShape3D>(shape.ptr())) {
			body.radius = float(capsule->get_radius());
			body.half_segment = std::max(float(capsule->get_height()) * 0.5f - body.radius, 0.0f); // the height counts the round ends
		} else if (SphereShape3D *sphere = Object::cast_to<SphereShape3D>(shape.ptr())) {
			body.radius = float(sphere->get_radius());
		} else if (CylinderShape3D *cylinder = Object::cast_to<CylinderShape3D>(shape.ptr())) {
			body.radius = float(cylinder->get_radius());
			body.half_segment = std::max(float(cylinder->get_height()) * 0.5f - body.radius, 0.0f);
			stood_in = true;
		} else if (BoxShape3D *box = Object::cast_to<BoxShape3D>(shape.ptr())) {
			const Vector3 size = box->get_size();
			body.radius = float(Vector2(size.x, size.z).length() * 0.5);
			body.half_segment = std::max(float(size.y) * 0.5f - body.radius, 0.0f);
			stood_in = true;
		} else {
			body.radius = 0.5f;
			body.half_segment = 0.5f;
			stood_in = true;
		}
		if (stood_in) {
			UtilityFunctions::push_warning("EntityTable: ", node->get_name(), "'s collision shape isn't a capsule or a sphere, so swing hits treat it as the capsule around it.");
		}
		const float reach = body.local.origin.length() + body.radius + body.half_segment;
		_max_body_reach = std::max(_max_body_reach, reach);
		return body;
	}
	return body;
}

void EntityTable::_bind_methods() {
	BIND_ENUM_CONSTANT(PAWN);
	BIND_ENUM_CONSTANT(PROJECTILE);
	BIND_ENUM_CONSTANT(OTHER);
	ClassDB::bind_method(D_METHOD("add_pushed_column", "name", "type", "property", "default_value"), &EntityTable::add_pushed_column);
	ClassDB::bind_method(D_METHOD("set_value", "entity", "column", "value"), &EntityTable::set_value);
	ClassDB::bind_method(D_METHOD("add_typed_column", "name", "column_type", "property", "default_value", "pushed"), &EntityTable::add_typed_column);
	ClassDB::bind_method(D_METHOD("set_tag_words", "words"), &EntityTable::set_tag_words);
	ClassDB::bind_method(D_METHOD("add", "entity", "key", "kind"), &EntityTable::add);
	ClassDB::bind_method(D_METHOD("remove", "entity"), &EntityTable::remove);
	ClassDB::bind_method(D_METHOD("get_count"), &EntityTable::get_count);
	ClassDB::bind_method(D_METHOD("set_key", "entity", "key"), &EntityTable::set_key);
	ClassDB::bind_method(D_METHOD("set_reuse_delay", "ticks"), &EntityTable::set_reuse_delay);
	ClassDB::bind_method(D_METHOD("get_reuse_delay"), &EntityTable::get_reuse_delay);
	ClassDB::bind_method(D_METHOD("refresh", "tick"), &EntityTable::refresh);
	ClassDB::bind_method(D_METHOD("get_refreshed_tick"), &EntityTable::get_refreshed_tick);
	ClassDB::bind_method(D_METHOD("mark_stale"), &EntityTable::mark_stale);
	ClassDB::bind_method(D_METHOD("require_column", "name"), &EntityTable::require_column);
	ClassDB::bind_method(D_METHOD("enable_column", "name"), &EntityTable::enable_column);
	ClassDB::bind_method(D_METHOD("disable_column", "name"), &EntityTable::disable_column);
	ClassDB::bind_method(D_METHOD("add_column", "name", "type", "property", "default_value"), &EntityTable::add_column);
	ClassDB::bind_method(D_METHOD("is_column_on", "name"), &EntityTable::is_column_on);
	ClassDB::bind_method(D_METHOD("has_column", "name"), &EntityTable::has_column);
	ClassDB::bind_method(D_METHOD("get_column_names"), &EntityTable::get_column_names);
	ClassDB::bind_method(D_METHOD("get_column", "name"), &EntityTable::get_column);
	ClassDB::bind_method(D_METHOD("get_keys"), &EntityTable::get_keys);
	ClassDB::bind_method(D_METHOD("get_slot", "entity"), &EntityTable::get_slot);
	ClassDB::bind_method(D_METHOD("get_generation", "slot"), &EntityTable::get_generation);
	ClassDB::bind_method(D_METHOD("is_slot_live", "slot"), &EntityTable::is_slot_live);
	ClassDB::bind_method(D_METHOD("get_slot_count"), &EntityTable::get_slot_count);
	ClassDB::bind_method(D_METHOD("get_row", "slot"), &EntityTable::get_row);
}
