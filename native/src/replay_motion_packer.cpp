// Written by Claude (claude-opus-5-5), 2026-11-17. History: native/CHANGELOG.md.
// ReplayMotionPacker: the replay's motion packing in C++. Described in replay_motion_packer.h.
#include "replay_motion_packer.h"

#include "replay_bytes.h"

#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/core/object.hpp>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>

using namespace godot;

namespace {
// The flag bit that says a record's position is whole, not a change (ReplayMotionChannel._WHOLE_POSITION).
constexpr uint8_t WHOLE_POSITION = 128;
// ReplayMotionChannel's flags, in its order.
constexpr uint8_t FLAG_GROUNDED = 1, FLAG_DEAD = 2, FLAG_FROZEN = 4, FLAG_SLEEPING = 8, FLAG_HAS_SOURCE = 16, FLAG_HAS_PLAYER = 32;
} // namespace

using namespace replay_bytes;

PackedByteArray ReplayMotionPacker::pack(const PackedInt64Array &ids, const PackedVector3Array &positions, const PackedFloat64Array &yaws,
		const PackedVector3Array &velocities, const PackedByteArray &flags, bool keyframe) {
	PackedByteArray result;
	const int64_t given = ids.size();
	if (positions.size() != given || yaws.size() != given || velocities.size() != given || flags.size() != given) {
		UtilityFunctions::push_error("ReplayMotionPacker.pack: the lists must all have one entry per pawn.");
		return result;
	}
	// Which pawns are written, and their position changes, before any byte: the count comes first.
	std::vector<int64_t> written;
	// Four numbers per written pawn: its x, y and z changes (or whole position), then -1 if the position is whole, else 0.
	std::vector<int64_t> changes;
	written.reserve(size_t(given));
	changes.reserve(size_t(given) * 4); // four numbers per pawn
	for (int64_t i = 0; i < given; ++i) {
		const int64_t id = ids[i];
		const Vector3 at = positions[i];
		const double yaw = yaws[i];
		const Vector3 velocity = velocities[i];
		const uint8_t pawn_flags = flags[i];
		auto found = _last.find(id);
		if (!keyframe && found != _last.end() && found->second.position == at && found->second.yaw == yaw &&
				found->second.velocity == velocity && found->second.flags == pawn_flags) {
			continue; // nothing changed at all
		}
		const int64_t mm[3] = { whole_mm(at.x), whole_mm(at.y), whole_mm(at.z) };
		const bool whole = keyframe || found == _last.end();
		for (int axis = 0; axis < 3; ++axis) {
			changes.push_back(whole ? mm[axis] : mm[axis] - found->second.mm[axis]);
		}
		Last &last = _last[id];
		last.position = at;
		last.yaw = yaw;
		last.velocity = velocity;
		last.flags = pawn_flags;
		last.mm[0] = mm[0];
		last.mm[1] = mm[1];
		last.mm[2] = mm[2];
		written.push_back(i);
		changes.push_back(whole ? -1 : 0);
	}
	// Then the bytes, a column at a time (see the header).
	size_t count = written.size();
	if (count > 65535) {
		ERR_PRINT("ReplayMotionPacker: more than 65535 pawns in one tick; the rest aren't recorded (the count is 16 bits in the file).");
		count = 65535;
		written.resize(count);
	}
	_bytes.clear();
	_bytes.reserve(2 + count * 25);
	put_u16(_bytes, uint16_t(count));
	for (int64_t i : written) {
		put_u32(_bytes, uint32_t(ids[i]));
	}
	for (int axis = 0; axis < 3; ++axis) {
		for (size_t w = 0; w < count; ++w) {
			put_u32(_bytes, uint32_t(int32_t(changes[w * 4 + size_t(axis)])));
		}
	}
	for (int64_t i : written) {
		// Wrapped, so a pawn that has turned many times keeps its precision: GDScript's wrapf, through the engine.
		put_half(_bytes, wrap_angle(yaws[i]));
	}
	for (int axis = 0; axis < 3; ++axis) {
		for (int64_t i : written) {
			put_half(_bytes, velocities[i][axis]);
		}
	}
	for (size_t w = 0; w < count; ++w) {
		const int64_t i = written[w];
		_bytes.push_back(uint8_t(flags[i] | (changes[w * 4 + 3] < 0 ? WHOLE_POSITION : 0)));
	}
	result.resize(int64_t(_bytes.size()));
	std::copy(_bytes.begin(), _bytes.end(), result.ptrw());
	return result;
}

PackedByteArray ReplayMotionPacker::pack_pawns(const PackedInt64Array &instance_ids, const PackedInt64Array &ids, bool keyframe) {
	ERR_FAIL_COND_V_MSG(instance_ids.size() != ids.size(), PackedByteArray(), "ReplayMotionPacker.pack_pawns: one replay id per pawn.");
	const int64_t given = ids.size();
	_ids.resize(given);
	_positions.resize(given);
	_yaws.resize(given);
	_velocities.resize(given);
	_flags.resize(given);
	int64_t *out_ids = _ids.ptrw();
	Vector3 *positions = _positions.ptrw();
	double *yaws = _yaws.ptrw();
	Vector3 *velocities = _velocities.ptrw();
	uint8_t *flags = _flags.ptrw();
	int64_t count = 0;
	for (int64_t i = 0; i < given; ++i) {
		Object *pawn = ObjectDB::get_instance(uint64_t(instance_ids[i]));
		Node3D *body = Object::cast_to<Node3D>(pawn);
		if (body == nullptr) {
			continue; // freed without leaving: GDScript's is_instance_valid() skips it too
		}
		out_ids[count] = ids[i];
		positions[count] = body->get_global_position();
		yaws[count] = double(pawn->get(_yaw));
		CharacterBody3D *character = Object::cast_to<CharacterBody3D>(pawn);
		velocities[count] = character ? character->get_velocity() : Vector3(pawn->get(StringName("velocity")));
		// ReplayMotionChannel.flags_of, read straight from the members its functions return.
		uint8_t pawn_flags = 0;
		if (bool(pawn->get(_grounded))) {
			pawn_flags |= FLAG_GROUNDED;
		}
		if (bool(pawn->get(_dead))) {
			pawn_flags |= FLAG_DEAD;
		}
		if (bool(pawn->get(_frozen))) {
			pawn_flags |= FLAG_FROZEN;
		}
		if (bool(pawn->get(_is_sleeping))) {
			pawn_flags |= FLAG_SLEEPING;
		}
		Object *source = pawn->get(_streaming_source);
		if (source != nullptr && bool(source->call(_counts_on_this_machine))) {
			pawn_flags |= FLAG_HAS_SOURCE;
		}
		Object *controllers = pawn->get(_controller_manager);
		if (controllers != nullptr && bool(controllers->get(_has_player))) {
			pawn_flags |= FLAG_HAS_PLAYER;
		}
		flags[count] = pawn_flags;
		count++;
	}
	_ids.resize(count);
	_positions.resize(count);
	_yaws.resize(count);
	_velocities.resize(count);
	_flags.resize(count);
	return pack(_ids, _positions, _yaws, _velocities, _flags, keyframe);
}

void ReplayMotionPacker::forget(int64_t id) {
	_last.erase(id);
}

void ReplayMotionPacker::clear() {
	_last.clear();
}

void ReplayMotionPacker::_bind_methods() {
	ClassDB::bind_method(D_METHOD("pack", "ids", "positions", "yaws", "velocities", "flags", "keyframe"), &ReplayMotionPacker::pack);
	ClassDB::bind_method(D_METHOD("pack_pawns", "instance_ids", "ids", "keyframe"), &ReplayMotionPacker::pack_pawns);
	ClassDB::bind_method(D_METHOD("forget", "id"), &ReplayMotionPacker::forget);
	ClassDB::bind_method(D_METHOD("clear"), &ReplayMotionPacker::clear);
}
