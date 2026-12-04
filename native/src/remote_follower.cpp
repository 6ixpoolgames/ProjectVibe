// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
#include "remote_follower.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cmath>

using namespace godot;

RemoteFollower::Entity *RemoteFollower::entity_at(int64_t id) {
	if (id < 0 || id >= (int64_t)m_entities.size() || !m_entities[size_t(id)].used || m_entities[size_t(id)].removed) {
		return nullptr;
	}
	return &m_entities[size_t(id)];
}

const RemoteFollower::Entity *RemoteFollower::entity_at(int64_t id) const {
	if (id < 0 || id >= (int64_t)m_entities.size() || !m_entities[size_t(id)].used || m_entities[size_t(id)].removed) {
		return nullptr;
	}
	return &m_entities[size_t(id)];
}

int64_t RemoteFollower::add(Object *root, const Array &nodes, const Array &properties, const PackedInt32Array &flags,
		int64_t position_index, int64_t velocity_index, const PackedInt64Array &ring_ticks, const Array &ring_values, int64_t newest,
		int64_t refresh_interval, int64_t refresh_phase, int64_t extrapolation_cap_ticks, bool extrapolate_vertical, int64_t hook,
		Object *placement, int64_t placement_slot, const StringName &yaw_property) {
	Node3D *root3d = Object::cast_to<Node3D>(root);
	const int64_t count = nodes.size();
	if (m_following) {
		return -1; // a setter asked for it during follow(): adding could move the entities follow() is placing; asked again next tick
	}
	if (root3d == nullptr || properties.size() != count || flags.size() != count || ring_ticks.is_empty() ||
			ring_values.size() != ring_ticks.size()) {
		return -1;
	}
	Entity e;
	e.used = true;
	e.root_id = root3d->get_instance_id();
	e.entries.resize(size_t(count));
	for (int64_t i = 0; i < count; i++) {
		Object *node = nodes[i];
		if (node == nullptr) {
			return -1; // an entry without a node: GDScript keeps it, and binds it when it can
		}
		Entry &entry = e.entries[size_t(i)];
		entry.node_id = node->get_instance_id();
		entry.property = properties[i];
		entry.plain = entry.property.get_name_count() == 1 && entry.property.get_subname_count() == 0;
		if (entry.plain) {
			entry.name = entry.property.get_name(0);
		}
		const int32_t f = flags[i];
		entry.angle = (f & ENTRY_ANGLE) != 0;
		if ((f & ENTRY_ROOT_POSITION) != 0 && node == root) {
			entry.kind = KIND_ROOT_POSITION;
		}
	}
	e.position_index = position_index < count ? position_index : -1;
	e.velocity_index = velocity_index < count ? velocity_index : -1;
	if (e.velocity_index >= 0) {
		Object *node = nodes[e.velocity_index];
		e.velocity_type = node->get_indexed(e.entries[size_t(e.velocity_index)].property).get_type();
	}
	const int64_t size = ring_ticks.size();
	e.ring_ticks.resize(size_t(size));
	e.ring_values.resize(size_t(size));
	for (int64_t i = 0; i < size; i++) {
		e.ring_ticks[size_t(i)] = ring_ticks[i];
		e.ring_values[size_t(i)] = ring_values[i]; // the same list GDScript holds, not a copy
	}
	e.newest = newest;
	e.written.resize(size_t(count));
	e.written_set.assign(size_t(count), 0);
	e.refresh_interval = refresh_interval;
	e.refresh_phase = refresh_phase;
	e.extrapolation_cap_ticks = extrapolation_cap_ticks;
	e.extrapolate_vertical = extrapolate_vertical;
	e.hook = hook;
	if (hook == HOOK_PLACEMENT) {
		e.placement = Ref<VisualPlacement>(Object::cast_to<VisualPlacement>(placement));
		e.placement_slot = placement_slot;
		e.yaw_property = yaw_property;
		if (e.placement.is_null() || placement_slot < 0) {
			e.hook = HOOK_CALL;
		}
	}
	int64_t id = 0;
	if (!m_free.empty()) {
		id = m_free.back();
		m_free.pop_back();
	} else {
		id = (int64_t)m_entities.size();
		m_entities.emplace_back();
	}
	m_entities[size_t(id)] = std::move(e);
	m_count++;
	return id;
}

void RemoteFollower::remove(int64_t id) {
	Entity *e = entity_at(id);
	if (e == nullptr) {
		return;
	}
	if (m_following) {
		// A setter ended it while follow() is placing: marked now (nothing reads it again), reset once the loop ends.
		e->removed = true;
		m_removed_while_following.push_back(id);
		m_count--;
		return;
	}
	remove_now(id);
	m_count--;
}

void RemoteFollower::remove_now(int64_t id) {
	m_entities[size_t(id)] = Entity();
	m_free.push_back(id);
}

void RemoteFollower::push(int64_t id, int64_t tick, const Array &values) {
	Entity *e = entity_at(id);
	if (e == nullptr || tick < 0) {
		return;
	}
	// TickStateComponent has already kept it (a late packet or a list of the wrong size never gets here), so this only mirrors it.
	const size_t slot = size_t(tick % (int64_t)e->ring_ticks.size());
	e->ring_ticks[slot] = tick;
	e->ring_values[slot] = values;
	if (tick > e->newest) {
		e->newest = tick;
	}
}

void RemoteFollower::clear(int64_t id) {
	if (Entity *e = entity_at(id)) {
		std::fill(e->ring_ticks.begin(), e->ring_ticks.end(), -1);
		for (Array &values : e->ring_values) {
			values = Array();
		}
		e->newest = -1;
		forget_cache(*e);
	}
}

void RemoteFollower::forget(int64_t id) {
	if (Entity *e = entity_at(id)) {
		forget_cache(*e);
	}
}

void RemoteFollower::forget_cache(Entity &e) {
	e.follow_before = -1;
	e.follow_after = -1;
	std::fill(e.written_set.begin(), e.written_set.end(), uint8_t(0));
}

Variant RemoteFollower::get_derived_velocity(int64_t id) const {
	const Entity *e = entity_at(id);
	return e ? e->derived_velocity : Variant();
}

void RemoteFollower::set_derived_velocity(int64_t id, const Variant &velocity) {
	if (Entity *e = entity_at(id)) {
		e->derived_velocity = velocity;
	}
}

int64_t RemoteFollower::get_count() const {
	return m_count;
}

bool RemoteFollower::has(int64_t id) const {
	return entity_at(id) != nullptr;
}

bool RemoteFollower::is_missing(const Variant &value) const {
	return value.get_type() == Variant::STRING_NAME && StringName(value) == m_missing;
}

int64_t RemoteFollower::find_authoritative(const Entity &e, int64_t from_tick, int64_t step) const {
	const int64_t size = (int64_t)e.ring_ticks.size();
	int64_t t = from_tick;
	for (int64_t i = 0; i < size / 2; i++) {
		if (t < 0) {
			return -1;
		}
		if (e.ring_ticks[size_t(t % size)] == t) {
			return t;
		}
		t += step;
	}
	return -1;
}

PackedInt64Array RemoteFollower::follow(double render_tick, bool allow_extrapolation, double tick_dt, int64_t newest_snapshot_tick) {
	PackedInt64Array dropped_ids;
	m_following = true; // no add moves m_entities, and no removal resets an entity, until the loop ends
	const int64_t count = (int64_t)m_entities.size();
	for (int64_t id = 0; id < count; id++) {
		Entity &e = m_entities[size_t(id)];
		if (!e.used || e.removed) {
			continue;
		}
		e.root = Object::cast_to<Node3D>(ObjectDB::get_instance(e.root_id));
		if (e.root == nullptr) {
			dropped_ids.push_back(id);
			remove(id);
			continue;
		}
		place(e, render_tick, allow_extrapolation, tick_dt, newest_snapshot_tick);
		if (e.removed) {
			continue; // a setter ended its following: GDScript has it
		}
		// A setter may have freed the root: found again before it's written.
		e.root = Object::cast_to<Node3D>(ObjectDB::get_instance(e.root_id));
		if (e.root == nullptr) {
			dropped_ids.push_back(id);
			remove(id);
			continue;
		}
		const bool dropped = e.lost_node; // a write found its node gone
		finish_transform(e);
		// As Pawn._on_network_interpolated and NetworkEntity.follow_server: told every tick, moved or not.
		if (e.hook == HOOK_PLACEMENT) {
			e.placement->note_moved(e.placement_slot, e.root->get_global_position(), double(e.root->get(e.yaw_property)));
		} else if (e.hook == HOOK_CALL) {
			e.root->call(m_hook_method); // the hook may end its following too: nothing below reads the entity's nodes
		}
		if (dropped && !e.removed) {
			dropped_ids.push_back(id);
			remove(id);
		}
	}
	m_following = false;
	for (int64_t id : m_removed_while_following) {
		remove_now(id);
	}
	m_removed_while_following.clear();
	return dropped_ids;
}

// The same steps, short cuts and cases as TickStateComponent.follow_server_at.
void RemoteFollower::place(Entity &e, double render_tick, bool allow_extrapolation, double tick_dt, int64_t newest_snapshot_tick) {
	if (e.ring_ticks.empty() || e.newest < 0) {
		return;
	}
	const int64_t size = (int64_t)e.ring_ticks.size();
	const int64_t whole = (int64_t)std::floor(render_tick);
	if (whole - e.newest > size / 2) {
		return;
	}
	const int64_t before = find_authoritative(e, whole, -1);
	int64_t after = -1;
	if (before != e.newest) {
		after = find_authoritative(e, before >= 0 ? before + 1 : whole + 1, 1);
	}
	if (before < 0) {
		if (after >= 0) {
			const Array oldest = e.ring_values[size_t(after % size)]; // all the data is newer: hold at the oldest
			place_between(e, after, after, oldest, oldest, 0.0, tick_dt, false);
		}
		return;
	}
	// Copies (a reference count each), so a setter that clears or refills the ring while it's placed changes nothing under it.
	const Array older = e.ring_values[size_t(before % size)];
	if (after < 0) {
		// Newer snapshots came without it: the server left it out as unchanged, so it hasn't moved. It holds.
		const bool silent = newest_snapshot_tick > before;
		place_between(e, before, before, older, older, 0.0, tick_dt, silent);
		if (allow_extrapolation && !silent && !e.removed) {
			extrapolate(e, before, render_tick - double(before), tick_dt);
		}
		return;
	}
	const Array newer = e.ring_values[size_t(after % size)];
	const double weight = Math::clamp((render_tick - double(before)) / double(after - before), 0.0, 1.0);
	place_between(e, before, after, older, newer, weight, tick_dt, false);
}

// TickStateComponent._extrapolate: on from the newest snapshot by its velocity (or the one worked out from positions), up to the cap.
void RemoteFollower::extrapolate(Entity &e, int64_t base_tick, double ticks, double tick_dt) {
	if (e.position_index < 0 || e.velocity_index < 0) {
		return;
	}
	const Array saved = e.ring_values[size_t(base_tick % (int64_t)e.ring_ticks.size())];
	const Variant from = saved[e.position_index];
	Variant velocity = saved[e.velocity_index];
	if (is_missing(velocity) && e.derived_velocity.get_type() != Variant::NIL) {
		velocity = e.derived_velocity;
	}
	const Variant::Type type = from.get_type();
	if (type != velocity.get_type() || !(type == Variant::VECTOR3 || type == Variant::VECTOR2)) {
		return;
	}
	const double capped = Math::min(ticks, double(e.extrapolation_cap_ticks));
	const double seconds = capped * tick_dt;
	if (type == Variant::VECTOR3) {
		Vector3 v = velocity;
		if (!e.extrapolate_vertical) {
			v.y = 0.0;
		}
		write(e, e.position_index, Vector3(from) + v * real_t(seconds));
	} else {
		write(e, e.position_index, Vector2(from) + Vector2(velocity) * real_t(seconds));
	}
	// The next placement writes the position again, even between the same pair, so it doesn't hold the extrapolated position.
	e.written_set[size_t(e.position_index)] = 0;
	e.follow_before = -1;
}

static bool blends(const Variant &a, const Variant &b) {
	const Variant::Type type = a.get_type();
	if (type != b.get_type() || !(type == Variant::VECTOR3 || type == Variant::VECTOR2 || type == Variant::FLOAT)) {
		return false;
	}
	return a != b;
}

// StateEncoding.blend, with GDScript's types: a weight goes to the vector's real_t, floats stay double.
static Variant blend(const Variant &a, const Variant &b, double weight, bool angle) {
	if (a.get_type() != b.get_type()) {
		return a;
	}
	switch (a.get_type()) {
		case Variant::VECTOR3:
			return Vector3(a).lerp(Vector3(b), real_t(weight));
		case Variant::VECTOR2:
			return Vector2(a).lerp(Vector2(b), real_t(weight));
		case Variant::FLOAT:
			if (angle) {
				return Math::lerp_angle(double(a), double(b), weight);
			}
			return Math::lerp(double(a), double(b), weight);
		default:
			return a;
	}
}

// StateEncoding.copy_value: arrays and dictionaries are shared when assigned, so the node gets its own copy.
static Variant copy_value(const Variant &value) {
	const Variant::Type type = value.get_type();
	if (type == Variant::ARRAY || type == Variant::DICTIONARY) {
		return value.duplicate(true);
	}
	if (type >= Variant::PACKED_BYTE_ARRAY && type < Variant::VARIANT_MAX) {
		return value.duplicate();
	}
	return value;
}

void RemoteFollower::place_between(Entity &e, int64_t before, int64_t after, const Array &older, const Array &newer, double weight,
		double tick_dt, bool silent) {
	const int64_t count = (int64_t)e.entries.size();
	if (before != e.follow_before || after != e.follow_after || silent != e.follow_silent) {
		// TickStateComponent._refresh_follow_if_due: now and then everything is written again.
		if (e.refresh_interval > 0) {
			if (e.refreshed < 0) {
				e.refreshed = before - e.refresh_phase;
			} else if (std::llabs(before - e.refreshed) >= e.refresh_interval) {
				e.refreshed = before;
				std::fill(e.written_set.begin(), e.written_set.end(), uint8_t(0));
			}
		}
		e.follow_before = before;
		e.follow_after = after;
		e.follow_silent = silent;
		e.moving.clear();
		derive_velocity(e, before, after, older, newer, tick_dt, silent);
		for (int64_t i = 0; i < count && !e.removed; i++) {
			const Variant value = older[i];
			if (is_missing(value)) {
				continue;
			}
			if (blends(value, newer[i])) {
				e.moving.push_back(int32_t(i));
				e.written_set[size_t(i)] = 0; // written every tick below; a later pair compares with the real value again
				continue;
			}
			if (e.written_set[size_t(i)] != 0) {
				const Variant &written = e.written[size_t(i)];
				if (written.get_type() == value.get_type() && written == value) {
					continue;
				}
			}
			write(e, i, copy_value(value));
			e.written[size_t(i)] = value;
			e.written_set[size_t(i)] = 1;
		}
	}
	for (size_t k = 0; k < e.moving.size() && !e.removed; k++) {
		const int32_t i = e.moving[k];
		write(e, i, blend(older[i], newer[i], weight, e.entries[size_t(i)].angle));
	}
}

// TickStateComponent._derive_velocity: a velocity the server didn't send, from the pair's positions.
void RemoteFollower::derive_velocity(Entity &e, int64_t before, int64_t after, const Array &older, const Array &newer, double tick_dt,
		bool silent) {
	if (e.velocity_index < 0 || e.position_index < 0 || !is_missing(older[e.velocity_index])) {
		return;
	}
	// A pair that is one snapshot, extrapolating from the newest: it and the snapshot received before it, so it keeps moving. Not
	// when it's silent (left out of newer snapshots as unchanged): then it's still, and the velocity is zero.
	Array from_values = older;
	if (before == after && !silent) {
		const int64_t previous = find_authoritative(e, before - 1, -1);
		if (previous >= 0) {
			before = previous;
			from_values = e.ring_values[size_t(previous % (int64_t)e.ring_ticks.size())];
		}
	}
	const Variant from = from_values[e.position_index];
	const Variant to = newer[e.position_index];
	const Variant::Type type = from.get_type();
	if (type != to.get_type() || !(type == Variant::VECTOR3 || type == Variant::VECTOR2)) {
		return;
	}
	const double seconds = double(after - before) * tick_dt;
	if (type == Variant::VECTOR3) {
		const Vector3 a = from;
		const Vector3 b = to;
		e.derived_velocity = seconds > 0.0 ? (b - a) / real_t(seconds) : b - b;
	} else {
		const Vector2 a = from;
		const Vector2 b = to;
		e.derived_velocity = seconds > 0.0 ? (b - a) / real_t(seconds) : b - b;
	}
	if (e.velocity_type == e.derived_velocity.get_type()) {
		write(e, e.velocity_index, e.derived_velocity);
	}
}

void RemoteFollower::write(Entity &e, int64_t index, const Variant &value) {
	if (e.removed) {
		return; // a setter ended its following during this placement
	}
	const Entry &entry = e.entries[size_t(index)];
	if (entry.kind == KIND_ROOT_POSITION && value.get_type() == Variant::VECTOR3) {
		e.set_position = true;
		e.position = value;
		return;
	}
	Object *node = ObjectDB::get_instance(entry.node_id);
	if (node == nullptr) {
		e.lost_node = true; // follow() hands the entity back
		return;
	}
	if (entry.plain) {
		node->set(entry.name, value);
	} else {
		node->set_indexed(entry.property, value);
	}
}

// The root's position, written once at the end of its placement.
void RemoteFollower::finish_transform(Entity &e) {
	if (e.set_position) {
		e.root->set_position(e.position);
	}
	e.set_position = false;
}

void RemoteFollower::_bind_methods() {
	ClassDB::bind_method(D_METHOD("add", "root", "nodes", "properties", "flags", "position_index", "velocity_index", "ring_ticks",
								 "ring_values", "newest", "refresh_interval", "refresh_phase", "extrapolation_cap_ticks",
								 "extrapolate_vertical", "hook", "placement", "placement_slot", "yaw_property"),
			&RemoteFollower::add);
	ClassDB::bind_method(D_METHOD("remove", "id"), &RemoteFollower::remove);
	ClassDB::bind_method(D_METHOD("push", "id", "tick", "values"), &RemoteFollower::push);
	ClassDB::bind_method(D_METHOD("clear", "id"), &RemoteFollower::clear);
	ClassDB::bind_method(D_METHOD("forget", "id"), &RemoteFollower::forget);
	ClassDB::bind_method(D_METHOD("follow", "render_tick", "allow_extrapolation", "tick_dt", "newest_snapshot_tick"), &RemoteFollower::follow,
			DEFVAL(-1));
	ClassDB::bind_method(D_METHOD("get_derived_velocity", "id"), &RemoteFollower::get_derived_velocity);
	ClassDB::bind_method(D_METHOD("set_derived_velocity", "id", "velocity"), &RemoteFollower::set_derived_velocity);
	ClassDB::bind_method(D_METHOD("get_count"), &RemoteFollower::get_count);
	ClassDB::bind_method(D_METHOD("has", "id"), &RemoteFollower::has);
	BIND_ENUM_CONSTANT(HOOK_NONE);
	BIND_ENUM_CONSTANT(HOOK_PLACEMENT);
	BIND_ENUM_CONSTANT(HOOK_CALL);
	BIND_ENUM_CONSTANT(ENTRY_ANGLE);
	BIND_ENUM_CONSTANT(ENTRY_ROOT_POSITION);
}
