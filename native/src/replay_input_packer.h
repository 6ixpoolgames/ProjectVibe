// Written by Claude (claude-opus-5-5), 2026-12-06. History: native/CHANGELOG.md.
// ReplayInputPacker: the replay's input channel for a whole tick in one call (replay spec 1). replay/ReplayInputChannel.gd uses it
// when the library is loaded, else writes the same bytes in GDScript (ReplayEntityChannel.write_tick with the channel's
// same_as_last, remember and write_record): count (u16), then for each pawn whose input changed since it was last written (every pawn
// on a keyframe) its replay id (u32) and a 20-byte record: move input (3 x half), look yaw wrapped to -pi..pi (half), look pitch
// (half), held actions (u64), view ticks behind (half). A pawn without a controller manager records nothing pressed and its own yaw.
// replay_selftest records the same pawns both ways and compares the bytes.
// REFACTOR: kept twice, here and in ReplayInputChannel.gd (reusable, extensible); see the row in native/CHANGELOG.md.
//
// It reads each pawn's controller manager from its node (move_input, look_yaw, look_pitch, held_actions, view_ticks_behind; the
// pawn's yaw without one), and keeps each pawn's last record itself, so forget() a pawn that leaves and clear() at the end.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace godot {

class ReplayInputPacker : public RefCounted {
	GDCLASS(ReplayInputPacker, RefCounted)

public:
	// One tick: instance_ids are the pawn nodes', ids their replay ids, in the channel's order. A pawn whose node is gone is left out;
	// one whose input is exactly as last written is too, unless keyframe is on. Returns the tick's bytes.
	PackedByteArray pack_pawns(const PackedInt64Array &instance_ids, const PackedInt64Array &ids, bool keyframe);
	void forget(int64_t id);
	void clear();

protected:
	static void _bind_methods();

private:
	struct Input {
		Vector3 move;
		double look_yaw = 0.0;
		double look_pitch = 0.0;
		int64_t held = 0;
		double view_ticks_behind = 0.0;
		bool operator==(const Input &other) const {
			return move == other.move && look_yaw == other.look_yaw && look_pitch == other.look_pitch && held == other.held &&
					view_ticks_behind == other.view_ticks_behind;
		}
	};
	std::unordered_map<int64_t, Input> _last;
	std::vector<uint8_t> _bytes; // reused each tick
	// The members it reads, made with the packer (Godot's interned names can't be made before the engine starts).
	StringName _controller_manager{ "controller_manager" };
	StringName _yaw{ "yaw" };
	StringName _move_input{ "move_input" };
	StringName _look_yaw{ "look_yaw" };
	StringName _look_pitch{ "look_pitch" };
	StringName _held_actions{ "held_actions" };
	StringName _view_ticks_behind{ "view_ticks_behind" };
};

} // namespace godot
