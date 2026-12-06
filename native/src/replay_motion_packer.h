// Written by Claude (claude-opus-5-5), 2026-11-17. History: native/CHANGELOG.md.
// ReplayMotionPacker: the replay's motion channel's packing in C++ (replay spec 3). replay/ReplayMotionChannel.gd makes one when
// the library is loaded, else packs in GDScript. The channel gathers each pawn's position, yaw, velocity and flags once a tick;
// this compares them with what was last written for that pawn and writes the tick's bytes, in exactly the layout the GDScript
// version writes (ReplayMotionChannel.gd, version 2): count (u16); ids (u32 each); position x, y, z changes (i32 each, whole millimetres); yaws (half); velocities x, y, z (half);
// flags (u8, bit 7 meaning "the position is whole, not a change"). replay_selftest compares the two byte for byte.
// REFACTOR: kept twice, here and in ReplayMotionChannel.gd (reusable, extensible); see the row in native/CHANGELOG.md.
//
// It keeps each pawn's last record itself, as the GDScript version keeps _last, so forget() a pawn that leaves and clear() at the end.
//
// pack_pawns() is the whole tick in one call: it reads each pawn's values from its node here (what ReplayMotionChannel.write_tick and
// flags_of read in GDScript), then packs them as pack() does. The nodes, not the state store: the store holds no row for a pawn it
// doesn't commit (a client's drawn pawns, a frozen one), and nothing for the flags. It reads the Pawn's members by name: grounded,
// dead, _frozen (is_frozen()), is_sleeping, yaw, streaming_source (is_keeping_world_loaded() asks it counts_on_this_machine()) and
// controller_manager's _has_player (has_player()); those functions say so beside them.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class ReplayMotionPacker : public RefCounted {
	GDCLASS(ReplayMotionPacker, RefCounted)

public:
	// One tick: a pawn whose position, yaw, velocity and flags are all exactly as last written is left out, unless keyframe is on,
	// which writes every pawn with its whole position. yaws are the pawns' own (wrapped to -pi..pi here), as doubles, so a change too
	// small for a 32-bit float still counts, as in GDScript. Returns the tick's bytes; empty with an error if the lists differ in length.
	PackedByteArray pack(const PackedInt64Array &ids, const PackedVector3Array &positions, const PackedFloat64Array &yaws,
			const PackedVector3Array &velocities, const PackedByteArray &flags, bool keyframe);
	// The same from the pawns themselves: instance_ids are the pawn nodes', ids their replay ids, in the channel's order. A pawn
	// whose node is gone is left out, as GDScript's is_instance_valid() leaves it out.
	PackedByteArray pack_pawns(const PackedInt64Array &instance_ids, const PackedInt64Array &ids, bool keyframe);
	void forget(int64_t id);
	void clear();

protected:
	static void _bind_methods();

private:
	struct Last {
		Vector3 position;
		double yaw = 0.0;
		Vector3 velocity;
		uint8_t flags = 0;
		int64_t mm[3] = { 0, 0, 0 };
	};
	std::unordered_map<int64_t, Last> _last;
	std::vector<uint8_t> _bytes; // reused each tick
	// pack_pawns' lists, reused each tick.
	PackedInt64Array _ids;
	PackedVector3Array _positions;
	PackedFloat64Array _yaws;
	PackedVector3Array _velocities;
	PackedByteArray _flags;
	// The Pawn's members it reads, made with the packer (Godot's interned names can't be made before the engine starts).
	StringName _grounded{ "grounded" };
	StringName _dead{ "dead" };
	StringName _frozen{ "_frozen" };
	StringName _is_sleeping{ "is_sleeping" };
	StringName _yaw{ "yaw" };
	StringName _streaming_source{ "streaming_source" };
	StringName _counts_on_this_machine{ "counts_on_this_machine" };
	StringName _controller_manager{ "controller_manager" };
	StringName _has_player{ "_has_player" };
};

} // namespace godot
