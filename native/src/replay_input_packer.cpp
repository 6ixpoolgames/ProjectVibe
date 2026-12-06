// Written by Claude (claude-opus-5-5), 2026-12-06. History: native/CHANGELOG.md.
// ReplayInputPacker: the replay's input channel in C++. Described in replay_input_packer.h.
#include "replay_input_packer.h"

#include "replay_bytes.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>

#include <algorithm>

using namespace godot;
using namespace replay_bytes;

PackedByteArray ReplayInputPacker::pack_pawns(const PackedInt64Array &instance_ids, const PackedInt64Array &ids, bool keyframe) {
	PackedByteArray result;
	ERR_FAIL_COND_V_MSG(instance_ids.size() != ids.size(), result, "ReplayInputPacker.pack_pawns: one replay id per pawn.");
	_bytes.clear();
	put_u16(_bytes, 0); // the count, filled in at the end
	uint32_t count = 0;
	for (int64_t i = 0; i < ids.size(); ++i) {
		Object *pawn = ObjectDB::get_instance(uint64_t(instance_ids[i]));
		if (pawn == nullptr) {
			continue; // freed without leaving: GDScript's is_instance_valid() skips it too
		}
		Input now;
		Object *controllers = pawn->get(_controller_manager);
		if (controllers != nullptr) {
			now.move = controllers->get(_move_input);
			now.look_yaw = controllers->get(_look_yaw);
			now.look_pitch = controllers->get(_look_pitch);
			now.held = controllers->get(_held_actions);
			now.view_ticks_behind = controllers->get(_view_ticks_behind);
		} else {
			now.look_yaw = pawn->get(_yaw); // ReplayInputChannel.remember: nothing pressed, its own yaw
		}
		const int64_t id = ids[i];
		auto found = _last.find(id);
		if (!keyframe && found != _last.end() && found->second == now) {
			continue;
		}
		_last[id] = now;
		put_u32(_bytes, uint32_t(id));
		put_half(_bytes, now.move.x);
		put_half(_bytes, now.move.y);
		put_half(_bytes, now.move.z);
		put_half(_bytes, wrap_angle(now.look_yaw));
		put_half(_bytes, now.look_pitch);
		put_u64(_bytes, uint64_t(now.held));
		put_half(_bytes, now.view_ticks_behind);
		count++;
	}
	// As StreamPeerBuffer.put_u16 keeps the low 16 bits.
	_bytes[0] = uint8_t(count);
	_bytes[1] = uint8_t(count >> 8);
	result.resize(int64_t(_bytes.size()));
	std::copy(_bytes.begin(), _bytes.end(), result.ptrw());
	return result;
}

void ReplayInputPacker::forget(int64_t id) {
	_last.erase(id);
}

void ReplayInputPacker::clear() {
	_last.clear();
}

void ReplayInputPacker::_bind_methods() {
	ClassDB::bind_method(D_METHOD("pack_pawns", "instance_ids", "ids", "keyframe"), &ReplayInputPacker::pack_pawns);
	ClassDB::bind_method(D_METHOD("forget", "id"), &ReplayInputPacker::forget);
	ClassDB::bind_method(D_METHOD("clear"), &ReplayInputPacker::clear);
}
