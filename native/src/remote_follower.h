// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
// RemoteFollower: on a client, places every entity drawn from snapshots (REMOTE_FOLLOWING) in one call a tick, instead of one
// GDScript follow_server_at per entity. NetSnapshotReceiver owns it and runs it from move_remote_entities.
//
// Each entity keeps a ring of what the server said, filled beside TickStateComponent's own ring (the same lists, not copies). Every
// tick it finds the snapshots around the render tick and does what TickStateComponent._place_between does: on a new pair it writes
// what differs from what it last wrote and notes what moves; every tick it blends what moves, with StateEncoding.blend's maths. The
// root's position (and a "rotation:y" entry on the root) go in one transform write. Then it tells the pawn's VisualPlacement slot the
// body moved, as Pawn._on_network_interpolated does, or calls that hook on any other root.
//
// With nothing newer than the render tick it extrapolates as _extrapolate does: on from the newest snapshot by its velocity, up to the
// cap. GDScript places an entity again only once this lets go of it (its role changed, it left the tree, a node it writes was freed):
// whichever side places it after the other forgets its write cache and writes everything again, with the same values, so nothing
// jumps.
//
// Twin: TickStateComponent.follow_server_at is the GDScript backup and the reference; netcode/tests/remote_follower_selftest
// compares the two value for value, hand-offs included.
// REFACTOR: kept twice, here and in TickStateComponent's follow path (reusable, extensible); see the row in native/CHANGELOG.md.
#pragma once

#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/node_path.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <vector>

#include "visual_placement.h"

namespace godot {

class RemoteFollower : public RefCounted {
	GDCLASS(RemoteFollower, RefCounted)

public:
	// How the root hears it was moved.
	enum Hook {
		HOOK_NONE = 0,
		HOOK_PLACEMENT = 1, // VisualPlacement.note_moved(slot, the root's global position, the root's yaw property)
		HOOK_CALL = 2, // root._on_network_interpolated()
	};
	// Flags per state entry.
	enum EntryFlag {
		ENTRY_ANGLE = 1, // an angle encoding: floats blend with lerp_angle
		ENTRY_ROOT_POSITION = 2, // the root's "position": goes in the root's one transform write
		ENTRY_ROOT_ROTATION_Y = 4, // the root's "rotation:y": the same
	};

	// Starts following an entity. nodes and properties give each state entry's node and property, in declared order; flags the
	// EntryFlags; position_index and velocity_index where "position" and "velocity" are (-1: not listed). ring_ticks and ring_values
	// are TickStateComponent's ring as it is now (history_size slots), newest its newest tick. refresh_interval is
	// follow_refresh_seconds in ticks (0: off) and refresh_phase the entity's turn in it. hook says how the root hears it moved:
	// placement and placement_slot for HOOK_PLACEMENT, read with yaw_property. extrapolation_cap_ticks and extrapolate_vertical are
	// the component's settings, read when it starts. Returns the entity's number here, or -1 if refused.
	int64_t add(Object *root, const Array &nodes, const Array &properties, const PackedInt32Array &flags, int64_t position_index,
			int64_t velocity_index, const PackedInt64Array &ring_ticks, const Array &ring_values, int64_t newest, int64_t refresh_interval,
			int64_t refresh_phase, int64_t extrapolation_cap_ticks, bool extrapolate_vertical, int64_t hook, Object *placement,
			int64_t placement_slot, const StringName &yaw_property);
	// Stops following it; its number is reused.
	void remove(int64_t id);
	// What the server says its state was on a tick: the list TickStateComponent.receive_authoritative_values just kept.
	void push(int64_t id, int64_t tick, const Array &values);
	// Forgets all server data (TickStateComponent.clear_authoritative_state): a teleport or a respawn.
	void clear(int64_t id);
	// Something else wrote its properties: the next placement writes everything.
	void forget(int64_t id);
	// Places every entity for render_tick. tick_dt is the tick driver's seconds a tick. Returns the entities it let go of because a
	// node it writes was freed (removed here: GDScript places them from now on).
	PackedInt64Array follow(double render_tick, bool allow_extrapolation, double tick_dt);
	// The velocity it last worked out from positions (the entity isn't sent its velocity), or null.
	Variant get_derived_velocity(int64_t id) const;
	// Carries on from the one GDScript worked out, when it takes an entity over.
	void set_derived_velocity(int64_t id, const Variant &velocity);
	// Entities followed.
	int64_t get_count() const;
	// Whether this number is an entity it follows.
	bool has(int64_t id) const;

protected:
	static void _bind_methods();

private:
	enum Kind : uint8_t { KIND_GENERIC, KIND_ROOT_POSITION, KIND_ROOT_ROTATION_Y };

	struct Entry {
		uint64_t node_id = 0;
		NodePath property;
		StringName name; // the property, for a plain one (a set() is cheaper than set_indexed())
		bool plain = false;
		bool angle = false;
		Kind kind = KIND_GENERIC;
	};

	struct Entity {
		bool used = false;
		uint64_t root_id = 0;
		Node3D *root = nullptr;
		std::vector<Entry> entries;
		int64_t position_index = -1;
		int64_t velocity_index = -1;
		Variant::Type velocity_type = Variant::NIL; // the velocity property's type, read when it starts
		// The ring: slot tick % size.
		std::vector<int64_t> ring_ticks;
		std::vector<Array> ring_values;
		int64_t newest = -1;
		// The write cache, as TickStateComponent's _follow_before, _follow_after, _follow_moving and _follow_written.
		int64_t follow_before = -1;
		int64_t follow_after = -1;
		std::vector<int32_t> moving;
		std::vector<Variant> written;
		std::vector<uint8_t> written_set;
		int64_t refresh_interval = 0;
		int64_t refresh_phase = 0;
		int64_t refreshed = -1;
		Variant derived_velocity;
		int64_t extrapolation_cap_ticks = 0;
		bool extrapolate_vertical = false;
		bool lost_node = false; // a node it writes was freed
		int64_t hook = HOOK_NONE;
		Ref<VisualPlacement> placement;
		int64_t placement_slot = -1;
		StringName yaw_property;
		// This tick's transform writes, made once at the end.
		bool set_position = false;
		bool set_rotation_y = false;
		Vector3 position;
		double rotation_y = 0.0;
	};

	Entity *entity_at(int64_t id);
	const Entity *entity_at(int64_t id) const;
	bool nodes_alive(Entity &e) const;
	int64_t find_authoritative(const Entity &e, int64_t from_tick, int64_t step) const;
	void place(Entity &e, double render_tick, bool allow_extrapolation, double tick_dt);
	void extrapolate(Entity &e, int64_t base_tick, double ticks, double tick_dt);
	void place_between(Entity &e, int64_t before, int64_t after, const Array &older, const Array &newer, double weight, double tick_dt);
	void derive_velocity(Entity &e, int64_t before, int64_t after, const Array &older, const Array &newer, double tick_dt);
	void write(Entity &e, int64_t index, const Variant &value);
	void finish_transform(Entity &e);
	void forget_cache(Entity &e);
	bool is_missing(const Variant &value) const;

	std::vector<Entity> m_entities;
	std::vector<int64_t> m_free;
	int64_t m_count = 0;
	StringName m_missing = StringName("__tick_state_missing__");
	StringName m_hook_method = StringName("_on_network_interpolated");
};

} // namespace godot

VARIANT_ENUM_CAST(RemoteFollower::Hook);
VARIANT_ENUM_CAST(RemoteFollower::EntryFlag);
