// Written by Claude (claude-opus-5-5), 2026-11-05. History: native/CHANGELOG.md.
// NetCodec: snapshot encoding in C++. Described in net_codec.h. Every rule here copies assets/scripts/netcode/NetPackets.gd,
// and tests/net_codec_selftest fails if the two ever give different bytes or values. Change them together.
#include "net_codec.h"
#include "net_pack.h"
#include "state_store.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <cstdlib>
#include <cstdint>
#include <vector>
#include <algorithm>

using namespace godot;

namespace {

// The same numbers as NetPackets.Tag.
enum Tag : uint8_t {
	TAG_MISSING = 0,
	TAG_VECTOR3_MM,
	TAG_VECTOR3_CM,
	TAG_VECTOR2_MM,
	TAG_ANGLE_U16,
	TAG_ANGLE_BYTE,
	TAG_FLOAT32,
	TAG_BOOL_FALSE,
	TAG_BOOL_TRUE,
	TAG_INT32,
	TAG_INT64,
	TAG_OTHER,
	// Small ints in 1 or 2 bytes instead of 4. At the end so the numbers above don't move.
	TAG_INT8,
	TAG_INT16,
	// A record section and its patch (the ability section), in their own compact layout.
	TAG_RECORDS,
	TAG_RECORD_PATCH,
	// A Vector3i in 1 or 2 bytes an axis: how a vector's change from the baseline goes in a delta (in steps of its encoding).
	TAG_VECTOR3I_8,
	TAG_VECTOR3I_16,
	// An int array's change from its baseline, slot by slot (a timeline's state, a status manager's effects).
	TAG_INT_ARRAY_PATCH,
	// An int array whole, each number a zigzagged variable-length int.
	TAG_INT_ARRAY,
	// A millimetre vector's change in centimetre steps (ENC_DRAWN_CM), read back as millimetre steps (ten times).
	TAG_VECTOR3I_CM_8,
	TAG_VECTOR3I_CM_16,
};

bool fits_section(const Array &value);
int64_t steps_of(double value, double step);
bool in_step_range(const Vector3 &v, double step);
bool fits_patch(const Array &value);
bool fits_record(const Variant &record);
bool is_int_patch(const Variant &value);

// The encoding numbers and the rounding steps (MM, CM, PI_VALUE, TAU_VALUE, U16_STEP and BYTE_STEP) come from state_encoding.h,
// shared with StateStore.
using namespace state_encoding;

const int64_t PROTOCOL_VERSION = 13; // the same as NetPackets.PROTOCOL_VERSION: bump both when the format changes
const int64_t WORLD_ENTRY_SIZE = 8; // the same as NetPackets.WORLD_ENTRY_SIZE
const int64_t MAX_LIST_SIZE = 255;
const int64_t INT24_LIMIT = 8388607;
// An int array patch's slot changes are smaller than this in size, so their zigzag form fits 63 bits (NetDeltas.INT_PATCH_LIMIT).
const int64_t INT_PATCH_LIMIT = int64_t(1) << 62;
const int64_t VARINT_MAX_BYTES = 9; // NetPackets.VARINT_MAX_BYTES
// A snapshot entity's layout (NetPackets.write_world): the delta bit of its id in the list, the most masks a delta holds, the entries
// a mask covers (NetDeltas.MASK_BITS), and its flags, the low 4 bits of its first varint.
const int64_t DELTA_ID_BIT = int64_t(1) << 31;
const int64_t MAX_DELTA_MASKS = 9;
const int64_t FROM_OTHER = 128; // in a delta's mask-count byte: its baseline is another entity's (NetPackets._FROM_OTHER)
const int64_t OWN_BACK = 64; // in a delta's mask-count byte: its own ticks back follows, not the part's common one (NetPackets._OWN_BACK)
const int64_t DELTA_MASK_BITS = 30;
const uint64_t HAS_DELTA = 1;
const uint64_t HAS_SYNC = 2;
const uint64_t HAS_INPUT = 4;
const uint64_t HAS_CUSTOM = 8;

int64_t bit_count(int64_t value) {
	int64_t count = 0;
	while (value != 0) {
		count += value & 1;
		value >>= 1;
	}
	return count;
}

// How many masks a delta's state list holds, or 0 if it isn't that shape. The same as NetPackets._delta_mask_count.
int64_t delta_mask_count(const Array &values) {
	if (values.size() < 2 || values.size() > MAX_LIST_SIZE) {
		return 0;
	}
	const Variant &back = values[0];
	if (back.get_type() == Variant::INT) {
		if (int64_t(back) < 0) {
			return 0;
		}
	} else if (back.get_type() == Variant::VECTOR2I) {
		const Vector2i pair = back;
		if (pair.x < 0 || pair.y < 0) {
			return 0;
		}
	} else {
		return 0;
	}
	int64_t changed = 0;
	const int64_t last = values.size() - 1 < MAX_DELTA_MASKS ? values.size() - 1 : MAX_DELTA_MASKS;
	for (int64_t m = 1; m <= last; ++m) {
		if (values[m].get_type() != Variant::INT) {
			return 0;
		}
		const int64_t mask = values[m];
		if (mask < 0 || mask >= (int64_t(1) << DELTA_MASK_BITS)) {
			return 0;
		}
		changed += bit_count(mask);
		if (1 + m + changed == values.size()) {
			return m;
		}
	}
	return 0;
}

// 0, -1, 1, -2, 2... as 0, 1, 2, 3, 4. The same as NetPackets.zigzag; the size is under INT_PATCH_LIMIT, so nothing overflows.
uint64_t zigzag(int64_t value) {
	return value >= 0 ? uint64_t(value) * 2 : uint64_t(-value) * 2 - 1;
}

int64_t unzigzag(uint64_t value) {
	return (value & 1) ? -int64_t(value >> 1) - 1 : int64_t(value >> 1);
}

// Over the full 64 bits: the same as NetPackets.zigzag64 and unzigzag64.
uint64_t zigzag64(int64_t value) {
	return (uint64_t(value) << 1) ^ uint64_t(value >> 63);
}

int64_t unzigzag64(uint64_t value) {
	return int64_t((value >> 1) ^ (uint64_t(0) - (value & 1)));
}

int64_t varint_size(uint64_t value) {
	int64_t size = 1;
	while (value >= 128) {
		value >>= 7;
		size += 1;
	}
	return size;
}

// The engine's own wrapf and roundi. godot-cpp's Math::wrapf is 32-bit and leaves out the check at the top of the range, so
// using it could round an angle differently from GDScript.
bool engine_is_equal_approx(float a, float b) {
	if (a == b) {
		return true;
	}
	float tolerance = 0.00001f * std::fabs(a);
	if (tolerance < 0.00001f) {
		tolerance = 0.00001f;
	}
	return std::fabs(a - b) < tolerance;
}

double engine_wrapf(double value, double min, double max) {
	const double range = max - min;
	const double result = value - (range * std::floor((value - min) / range));
	return engine_is_equal_approx((float)result, (float)max) ? min : result;
}

int64_t engine_roundi(double value) {
	return (int64_t)std::round(value);
}

// An angle rounded to the very end of its range wraps to the other end, the same direction.
int64_t wrap_steps(int64_t steps, int64_t half_range) {
	return steps >= half_range ? steps - 2 * half_range : steps;
}

Vector3 rounded_vector3(double x, double y, double z, double step) {
	const float float_step = (float)step;
	return Vector3((float)x, (float)y, (float)z).snapped(Vector3(float_step, float_step, float_step));
}

} // namespace

NetCodec::NetCodec() :
		m_missing("__tick_state_missing__"), m_patch_mark("~p"), m_raw("raw") {}

int64_t NetCodec::get_protocol_version() const {
	return PROTOCOL_VERSION;
}

// Through the shared names in state_encoding.h. A name that isn't an encoding is sent
// raw, as NetPackets does.
int NetCodec::encoding_id(const Variant &name) const {
	const Encoding id = m_encoding_names.id_of(StringName(name));
	return id == ENC_UNKNOWN ? int(ENC_RAW) : int(id);
}

// --- Writing ---------------------------------------------------------------------------------------

void NetCodec::put_u8(uint8_t value) {
	m_written.push_back(value);
}

void NetCodec::put_u16(uint16_t value) {
	const size_t at = m_written.size();
	m_written.resize(at + 2);
	std::memcpy(m_written.data() + at, &value, 2); // the machines Godot targets here are little-endian, as StreamPeerBuffer writes
}

void NetCodec::put_u32(uint32_t value) {
	const size_t at = m_written.size();
	m_written.resize(at + 4);
	std::memcpy(m_written.data() + at, &value, 4);
}

void NetCodec::put_float(float value) {
	const size_t at = m_written.size();
	m_written.resize(at + 4);
	std::memcpy(m_written.data() + at, &value, 4);
}

void NetCodec::put_int24(int64_t value) {
	const int64_t clamped = value < -INT24_LIMIT ? -INT24_LIMIT : (value > INT24_LIMIT ? INT24_LIMIT : value);
	const size_t at = m_written.size();
	m_written.resize(at + 3);
	uint8_t *out = m_written.data() + at;
	out[0] = (uint8_t)(clamped & 0xFF);
	out[1] = (uint8_t)((clamped >> 8) & 0xFF);
	out[2] = (uint8_t)((clamped >> 16) & 0xFF);
}

void NetCodec::put_vector3(uint8_t tag, const Vector3 &value, double step) {
	put_u8(tag);
	put_int24(engine_roundi((double)value.x / step));
	put_int24(engine_roundi((double)value.y / step));
	put_int24(engine_roundi((double)value.z / step));
}

void NetCodec::put_angle_u16(double value) {
	put_u8(TAG_ANGLE_U16);
	put_u16((uint16_t)(int16_t)wrap_steps(engine_roundi(engine_wrapf(value, -PI_VALUE, PI_VALUE) / U16_STEP), 32768));
}

void NetCodec::put_int(int64_t value) {
	// The smallest size that holds it. Most networked ints (held actions, counters, small ids) fit in one byte.
	if (value >= -128 && value <= 127) {
		put_u8(TAG_INT8);
		put_u8((uint8_t)(int8_t)value);
	} else if (value >= -32768 && value <= 32767) {
		put_u8(TAG_INT16);
		put_u16((uint16_t)(int16_t)value);
	} else if (value >= -2147483648LL && value <= 2147483647LL) {
		put_u8(TAG_INT32);
		put_u32((uint32_t)(int32_t)value);
	} else {
		put_u8(TAG_INT64);
		const size_t at = m_written.size();
		m_written.resize(at + 8);
		std::memcpy(m_written.data() + at, &value, 8);
	}
}

void NetCodec::write_plain(const Variant &value) {
	switch (value.get_type()) {
		case Variant::BOOL:
			put_u8((bool)value ? TAG_BOOL_TRUE : TAG_BOOL_FALSE);
			break;
		case Variant::INT:
			put_int((int64_t)value);
			break;
		case Variant::FLOAT:
			put_u8(TAG_FLOAT32);
			put_float((float)(double)value);
			break;
		case Variant::VECTOR3I: {
			const Vector3i v = value;
			// In 64 bits: the absolute value of the smallest 32-bit int doesn't fit in 32.
			const int64_t biggest = std::max(std::max(std::llabs(int64_t(v.x)), std::llabs(int64_t(v.y))), std::llabs(int64_t(v.z)));
			if (biggest <= 127) {
				put_u8(TAG_VECTOR3I_8);
				put_u8((uint8_t)(int8_t)v.x);
				put_u8((uint8_t)(int8_t)v.y);
				put_u8((uint8_t)(int8_t)v.z);
				break;
			}
			if (biggest <= 32767) {
				put_u8(TAG_VECTOR3I_16);
				put_u16((uint16_t)(int16_t)v.x);
				put_u16((uint16_t)(int16_t)v.y);
				put_u16((uint16_t)(int16_t)v.z);
				break;
			}
			// Wider than 16 bits an axis: as Godot encodes it, below.
			const PackedByteArray encoded = UtilityFunctions::var_to_bytes(value);
			put_u8(TAG_OTHER);
			put_u32((uint32_t)encoded.size());
			const size_t at = m_written.size();
			m_written.resize(at + encoded.size());
			std::memcpy(m_written.data() + at, encoded.ptr(), encoded.size());
			break;
		}
		case Variant::OBJECT:
			put_u8(TAG_MISSING); // objects never go over the wire
			break;
		case Variant::PACKED_INT32_ARRAY:
		case Variant::PACKED_INT64_ARRAY: {
			// Each number as a variable-length int, as NetPackets does: these hold ticks, ids and counts more often than not.
			const int64_t count = value.get_type() == Variant::PACKED_INT32_ARRAY ? PackedInt32Array(value).size() : PackedInt64Array(value).size();
			if (count <= 255) {
				write_int_array(value);
				break;
			}
			const PackedByteArray encoded = UtilityFunctions::var_to_bytes(value);
			put_u8(TAG_OTHER);
			put_u32((uint32_t)encoded.size());
			const size_t at = m_written.size();
			m_written.resize(at + encoded.size());
			std::memcpy(m_written.data() + at, encoded.ptr(), encoded.size());
			break;
		}
		case Variant::ARRAY: {
			// A record section or its patch (the ability section) in its own compact layout, an int array's patch in its own; any
			// other list as Godot encodes it.
			const Array list = value;
			if (is_int_patch(list)) {
				write_int_patch(list);
				break;
			}
			if (fits_patch(list)) {
				write_record_patch(list);
				break;
			}
			if (fits_section(list)) {
				put_u8(TAG_RECORDS);
				put_u8((uint8_t)list.size());
				for (int64_t i = 0; i < list.size(); ++i) {
					write_record(list[i]);
				}
				break;
			}
			[[fallthrough]];
		}
		default: {
			// A length, then Godot's own encoding: what StreamPeerBuffer.put_var writes.
			const PackedByteArray encoded = UtilityFunctions::var_to_bytes(value);
			put_u8(TAG_OTHER);
			put_u32((uint32_t)encoded.size());
			const size_t at = m_written.size();
			m_written.resize(at + encoded.size());
			if (encoded.size() > 0) {
				std::memcpy(m_written.data() + at, encoded.ptr(), encoded.size());
			}
		}
	}
}

void NetCodec::write_value(const Variant &value, int encoding) {
	const Variant::Type type = value.get_type();
	if (type == Variant::NIL || (type == Variant::STRING_NAME && (StringName)value == m_missing)) {
		put_u8(TAG_MISSING);
		return;
	}
	if (encoding == ENC_AUTO) {
		encoding = type == Variant::VECTOR3 ? ENC_VECTOR3_MM : (type == Variant::VECTOR2 ? ENC_VECTOR2_MM : (type == Variant::FLOAT ? ENC_FLOAT : ENC_RAW));
	}
	switch (encoding) {
		case ENC_VECTOR3_MM:
			if (type == Variant::VECTOR3) {
				put_vector3(TAG_VECTOR3_MM, value, MM);
				return;
			}
			break;
		case ENC_VECTOR3_CM:
			if (type == Variant::VECTOR3) {
				put_vector3(TAG_VECTOR3_CM, value, CM);
				return;
			}
			break;
		case ENC_DRAWN_CM:
			if (type == Variant::VECTOR3) {
				const Vector3 v = value;
				if (in_step_range(v, CM)) {
					// Rounded as its changes are (steps_of: halves up), not as vector3_cm's own (halves away from zero): a millimetre
					// value is often an exact half centimetre, and the two would leave the client a centimetre off.
					put_u8(TAG_VECTOR3_CM);
					put_int24(steps_of(v.x, CM));
					put_int24(steps_of(v.y, CM));
					put_int24(steps_of(v.z, CM));
				} else {
					put_vector3(TAG_VECTOR3_CM, v, CM);
				}
				return;
			}
			if (type == Variant::VECTOR3I) { // a change in centimetre steps (delta_state keeps it within 16 bits an axis)
				const Vector3i v = value;
				const int64_t biggest = std::max(std::max(std::llabs(int64_t(v.x)), std::llabs(int64_t(v.y))), std::llabs(int64_t(v.z)));
				if (biggest <= 127) {
					put_u8(TAG_VECTOR3I_CM_8);
					put_u8((uint8_t)(int8_t)v.x);
					put_u8((uint8_t)(int8_t)v.y);
					put_u8((uint8_t)(int8_t)v.z);
				} else {
					put_u8(TAG_VECTOR3I_CM_16);
					put_u16((uint16_t)(int16_t)v.x);
					put_u16((uint16_t)(int16_t)v.y);
					put_u16((uint16_t)(int16_t)v.z);
				}
				return;
			}
			break;
		case ENC_VECTOR2_MM:
			if (type == Variant::VECTOR2) {
				const Vector2 v = value;
				put_u8(TAG_VECTOR2_MM);
				put_int24(engine_roundi((double)v.x / MM));
				put_int24(engine_roundi((double)v.y / MM));
				return;
			}
			break;
		case ENC_ANGLE_U16:
			if (type == Variant::FLOAT) {
				put_angle_u16((double)value);
				return;
			}
			break;
		case ENC_ANGLE_BYTE:
			if (type == Variant::FLOAT) {
				put_u8(TAG_ANGLE_BYTE);
				put_u8((uint8_t)(int8_t)wrap_steps(engine_roundi(engine_wrapf((double)value, -PI_VALUE, PI_VALUE) / BYTE_STEP), 128));
				return;
			}
			break;
		case ENC_FLOAT:
			if (type == Variant::FLOAT) {
				put_u8(TAG_FLOAT32);
				put_float((float)(double)value);
				return;
			}
			break;
		default:
			break;
	}
	write_plain(value);
}

void NetCodec::put_short_string(const String &text) {
	const PackedByteArray bytes = text.to_utf8_buffer();
	put_u8((uint8_t)bytes.size());
	const size_t at = m_written.size();
	m_written.resize(at + bytes.size());
	if (bytes.size() > 0) {
		std::memcpy(m_written.data() + at, bytes.ptr(), bytes.size());
	}
}

void NetCodec::write_record(const Array &record) {
	put_u8((uint8_t)record.size());
	put_short_string(record[0]);
	put_int((int64_t)record[1]);
	put_short_string(String((StringName)record[2]));
	for (int64_t k = 3; k < record.size(); ++k) {
		write_value(record[k], ENC_AUTO);
	}
}

void NetCodec::write_record_patch(const Array &patch) {
	put_u8(TAG_RECORD_PATCH);
	const Array changed = patch[1];
	put_u8((uint8_t)changed.size());
	for (int64_t i = 0; i < changed.size(); ++i) {
		const Array entry = changed[i];
		put_u8((uint8_t)(int64_t)entry[0]);
		put_int((int64_t)entry[1]);
		put_u8((uint8_t)(entry.size() - 2));
		for (int64_t k = 2; k < entry.size(); ++k) {
			write_value(entry[k], ENC_AUTO);
		}
	}
	const Array added = patch[2];
	put_u8((uint8_t)added.size());
	for (int64_t i = 0; i < added.size(); ++i) {
		write_record(added[i]);
	}
	const Array removed = patch[3];
	put_u8((uint8_t)removed.size());
	for (int64_t i = 0; i < removed.size(); ++i) {
		put_u8((uint8_t)(int64_t)removed[i]);
	}
}

void NetCodec::put_varint(uint64_t value) {
	while (value >= 128) {
		put_u8(uint8_t((value & 127) | 128));
		value >>= 7;
	}
	put_u8(uint8_t(value));
}

void NetCodec::write_int_array(const Variant &value) {
	put_u8(TAG_INT_ARRAY);
	if (value.get_type() == Variant::PACKED_INT32_ARRAY) {
		const PackedInt32Array numbers = value;
		put_u8(0);
		put_u8((uint8_t)numbers.size());
		for (int64_t i = 0; i < numbers.size(); ++i) {
			put_varint(zigzag64(numbers[i]));
		}
		return;
	}
	const PackedInt64Array numbers = value;
	put_u8(1);
	put_u8((uint8_t)numbers.size());
	for (int64_t i = 0; i < numbers.size(); ++i) {
		put_varint(zigzag64(numbers[i]));
	}
}

bool NetCodec::read_int_array(Variant &out) {
	if (get_available_bytes() < 2) {
		return false;
	}
	const int64_t kind = m_read[m_read_at];
	const int64_t size = m_read[m_read_at + 1];
	m_read_at += 2;
	if (kind > 1) {
		return false;
	}
	PackedInt32Array narrow;
	PackedInt64Array wide;
	for (int64_t i = 0; i < size; ++i) {
		uint64_t read = 0;
		bool ended = false;
		for (int64_t b = 0; b < 10; ++b) {
			if (get_available_bytes() < 1) {
				return false;
			}
			const uint8_t byte = m_read[m_read_at];
			m_read_at += 1;
			if (b == 9 && byte > 1) {
				return false; // past bit 63
			}
			read |= uint64_t(byte & 127) << (7 * b);
			if (byte < 128) {
				ended = true;
				break;
			}
		}
		if (!ended) {
			return false;
		}
		const int64_t number = unzigzag64(read);
		if (kind == 0) {
			if (number > 2147483647LL || number < -2147483648LL) {
				return false;
			}
			narrow.push_back(int32_t(number));
		} else {
			wide.push_back(number);
		}
	}
	if (kind == 0) {
		out = narrow;
	} else {
		out = wide;
	}
	return true;
}

void NetCodec::write_int_patch(const Array &patch) {
	const PackedInt64Array changes = patch[3];
	put_u8(TAG_INT_ARRAY_PATCH);
	put_u8((uint8_t)(int64_t)patch[1]);
	put_u8((uint8_t)(int64_t)patch[2]);
	put_u8((uint8_t)(changes.size() / 2));
	for (int64_t k = 0; k < changes.size(); k += 2) {
		put_u8((uint8_t)changes[k]);
		put_varint(zigzag(changes[k + 1]));
	}
}

bool NetCodec::read_int_patch(Variant &out) {
	if (get_available_bytes() < 3) {
		return false;
	}
	const int64_t kind = m_read[m_read_at];
	const int64_t size = m_read[m_read_at + 1];
	const int64_t count = m_read[m_read_at + 2];
	m_read_at += 3;
	if (kind > 1 || size == 0 || count > size) {
		return false;
	}
	PackedInt64Array changes;
	for (int64_t i = 0; i < count; ++i) {
		if (get_available_bytes() < 1) {
			return false;
		}
		const int64_t index = m_read[m_read_at];
		m_read_at += 1;
		uint64_t change = 0;
		bool ended = false;
		for (int64_t b = 0; b < VARINT_MAX_BYTES; ++b) {
			if (get_available_bytes() < 1) {
				return false;
			}
			const uint8_t byte = m_read[m_read_at];
			m_read_at += 1;
			change |= uint64_t(byte & 127) << (7 * b);
			if (byte < 128) {
				ended = true;
				break;
			}
		}
		// 9 bytes of 7 bits never reach bit 63, but they can reach 2^62: past the limit, refused as GDScript refuses it.
		const int64_t value = unzigzag(change);
		if (!ended || index >= size || value >= INT_PATCH_LIMIT || value <= -INT_PATCH_LIMIT) {
			return false;
		}
		changes.push_back(index);
		changes.push_back(value);
	}
	Array patch;
	patch.push_back(StringName("~i"));
	patch.push_back(kind);
	patch.push_back(size);
	patch.push_back(changes);
	out = patch;
	return true;
}

void NetCodec::begin_write() {
	m_written.clear(); // keeps its memory, so later packets don't allocate
	m_previous_id = 0;
	m_common_back = 0;
}

void NetCodec::write_u32(int64_t value) {
	put_u32((uint32_t)value);
}

void NetCodec::write_list(const Array &values, const Array &encodings) {
	const int64_t count = values.size() < MAX_LIST_SIZE ? values.size() : MAX_LIST_SIZE;
	put_u8((uint8_t)count);
	for (int64_t i = 0; i < count; i++) {
		write_value(values[i], i < encodings.size() ? encoding_id(encodings[i]) : (int)ENC_AUTO);
	}
}

PackedByteArray NetCodec::write_world(const Array &entries, int64_t common_back) {
	begin_write();
	int64_t previous = 0;
	for (int64_t at = 0; at + WORLD_ENTRY_SIZE <= entries.size(); at += WORLD_ENTRY_SIZE) {
		const int64_t raw = int64_t(entries[at]) & 0x7FFFFFFF;
		if (raw < previous) {
			return PackedByteArray(); // ids as gaps need them ascending
		}
		previous = raw;
	}
	m_common_back = common_back;
	for (int64_t at = 0; at + WORLD_ENTRY_SIZE <= entries.size(); at += WORLD_ENTRY_SIZE) {
		write_entity(entries[at], entries[at + 1], entries[at + 2], entries[at + 3], entries[at + 4], entries[at + 5], entries[at + 6],
				entries[at + 7]);
	}
	return get_written();
}

void NetCodec::write_entity(int64_t id, const Array &state, const Array &state_encodings, const Array &sync, const Array &sync_encodings,
		const Array &input, const Array &input_encodings, const Array &custom) {
	const bool delta = (id & DELTA_ID_BIT) != 0;
	const uint64_t flags = (delta ? HAS_DELTA : 0) | (sync.is_empty() ? 0 : HAS_SYNC) | (input.is_empty() ? 0 : HAS_INPUT) |
			(custom.is_empty() ? 0 : HAS_CUSTOM);
	const int64_t raw = id & 0x7FFFFFFF;
	put_varint((uint64_t(raw - m_previous_id) << 4) | flags);
	m_previous_id = raw;
	if (delta) {
		write_delta_state(state, state_encodings);
	} else {
		write_list(state, state_encodings);
	}
	const Array no_encodings;
	if (!sync.is_empty()) {
		write_list(sync, sync_encodings);
	}
	if (!input.is_empty()) {
		write_list(input, input_encodings);
	}
	if (!custom.is_empty()) {
		write_list(custom, no_encodings);
	}
}

void NetCodec::write_delta_state(const Array &values, const Array &encodings) {
	const int64_t masks = delta_mask_count(values);
	const bool from_other = masks > 0 && values[0].get_type() == Variant::VECTOR2I;
	const bool own_back = masks > 0 && !from_other && (m_common_back <= 0 || int64_t(values[0]) != m_common_back); // 0: no common one
	put_u8((uint8_t)(masks | (from_other ? FROM_OTHER : 0) | (own_back ? OWN_BACK : 0)));
	if (masks == 0) {
		write_list(values, encodings);
		return;
	}
	if (from_other) {
		const Vector2i pair = values[0];
		put_varint(uint64_t(pair.x));
		put_varint(uint64_t(pair.y));
	} else if (own_back) {
		put_varint(uint64_t(int64_t(values[0])));
	}
	for (int64_t m = 0; m < masks; ++m) {
		put_varint(uint64_t(int64_t(values[1 + m])));
	}
	for (int64_t k = 1 + masks; k < values.size(); ++k) {
		write_value(values[k], k < encodings.size() ? encoding_id(encodings[k]) : (int)ENC_AUTO);
	}
}

PackedByteArray NetCodec::get_written() const {
	PackedByteArray out;
	out.resize((int64_t)m_written.size());
	if (!m_written.empty()) {
		std::memcpy(out.ptrw(), m_written.data(), m_written.size());
	}
	return out;
}

// --- Reading ---------------------------------------------------------------------------------------

void NetCodec::begin_read(const PackedByteArray &bytes) {
	m_read_bytes = bytes;
	m_read = m_read_bytes.ptr();
	m_read_size = m_read_bytes.size();
	m_read_at = 0;
}

int64_t NetCodec::get_available_bytes() const {
	return m_read_size - m_read_at;
}

int64_t NetCodec::read_u32() {
	if (get_available_bytes() < 4) {
		return 0;
	}
	uint32_t value;
	std::memcpy(&value, m_read + m_read_at, 4);
	m_read_at += 4;
	return value;
}

int32_t NetCodec::get_int24() {
	const uint8_t *in = m_read + m_read_at;
	m_read_at += 3;
	const int32_t value = (int32_t)in[0] | ((int32_t)in[1] << 8) | ((int32_t)in[2] << 16);
	return value >= (1 << 23) ? value - (1 << 24) : value;
}

// False for anything truncated or unknown. Objects are never decoded, and a claimed length is checked before it's used.
bool NetCodec::read_value(Variant &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const uint8_t tag = m_read[m_read_at];
	m_read_at += 1;
	switch (tag) {
		case TAG_MISSING:
			out = m_missing;
			return true;
		case TAG_VECTOR3_MM:
		case TAG_VECTOR3_CM: {
			if (get_available_bytes() < 9) {
				return false;
			}
			const double step = tag == TAG_VECTOR3_MM ? MM : CM;
			const double x = get_int24() * step;
			const double y = get_int24() * step;
			const double z = get_int24() * step;
			out = rounded_vector3(x, y, z, step);
			return true;
		}
		case TAG_VECTOR2_MM: {
			if (get_available_bytes() < 6) {
				return false;
			}
			const double x = get_int24() * MM;
			const double y = get_int24() * MM;
			const float step = (float)MM;
			out = Vector2((float)x, (float)y).snapped(Vector2(step, step));
			return true;
		}
		case TAG_ANGLE_U16: {
			if (get_available_bytes() < 2) {
				return false;
			}
			int16_t steps;
			std::memcpy(&steps, m_read + m_read_at, 2);
			m_read_at += 2;
			out = (double)(float)(steps * U16_STEP);
			return true;
		}
		case TAG_ANGLE_BYTE: {
			if (get_available_bytes() < 1) {
				return false;
			}
			const int8_t steps = (int8_t)m_read[m_read_at];
			m_read_at += 1;
			out = (double)(float)(steps * BYTE_STEP);
			return true;
		}
		case TAG_FLOAT32: {
			if (get_available_bytes() < 4) {
				return false;
			}
			float value;
			std::memcpy(&value, m_read + m_read_at, 4);
			m_read_at += 4;
			out = (double)value;
			return true;
		}
		case TAG_BOOL_FALSE:
			out = false;
			return true;
		case TAG_BOOL_TRUE:
			out = true;
			return true;
		case TAG_INT8: {
			if (get_available_bytes() < 1) {
				return false;
			}
			out = (int64_t)(int8_t)m_read[m_read_at];
			m_read_at += 1;
			return true;
		}
		case TAG_INT16: {
			if (get_available_bytes() < 2) {
				return false;
			}
			int16_t value;
			std::memcpy(&value, m_read + m_read_at, 2);
			m_read_at += 2;
			out = (int64_t)value;
			return true;
		}
		case TAG_INT32: {
			if (get_available_bytes() < 4) {
				return false;
			}
			int32_t value;
			std::memcpy(&value, m_read + m_read_at, 4);
			m_read_at += 4;
			out = (int64_t)value;
			return true;
		}
		case TAG_INT64: {
			if (get_available_bytes() < 8) {
				return false;
			}
			int64_t value;
			std::memcpy(&value, m_read + m_read_at, 8);
			m_read_at += 8;
			out = value;
			return true;
		}
		case TAG_VECTOR3I_8: {
			if (get_available_bytes() < 3) {
				return false;
			}
			out = Vector3i((int8_t)m_read[m_read_at], (int8_t)m_read[m_read_at + 1], (int8_t)m_read[m_read_at + 2]);
			m_read_at += 3;
			return true;
		}
		case TAG_VECTOR3I_16: {
			if (get_available_bytes() < 6) {
				return false;
			}
			int16_t axes[3];
			std::memcpy(axes, m_read + m_read_at, 6);
			m_read_at += 6;
			out = Vector3i(axes[0], axes[1], axes[2]);
			return true;
		}
		case TAG_VECTOR3I_CM_8: { // centimetre steps, read as millimetre steps
			if (get_available_bytes() < 3) {
				return false;
			}
			out = Vector3i((int8_t)m_read[m_read_at], (int8_t)m_read[m_read_at + 1], (int8_t)m_read[m_read_at + 2]) * 10;
			m_read_at += 3;
			return true;
		}
		case TAG_VECTOR3I_CM_16: {
			if (get_available_bytes() < 6) {
				return false;
			}
			int16_t axes[3];
			std::memcpy(axes, m_read + m_read_at, 6);
			m_read_at += 6;
			out = Vector3i(axes[0], axes[1], axes[2]) * 10;
			return true;
		}
		case TAG_INT_ARRAY_PATCH:
			return read_int_patch(out);
		case TAG_INT_ARRAY:
			return read_int_array(out);
		case TAG_RECORDS:
		case TAG_RECORD_PATCH: {
			// Never one inside another: their fields are read with read_value, so a packet nesting them over and over would recurse
			// until the stack ran out (a client could crash the server with one input packet). The same as NetPackets._read_nested.
			if (m_reading_records) {
				return false;
			}
			m_reading_records = true;
			const bool read = tag == TAG_RECORDS ? read_records(out) : read_record_patch(out);
			m_reading_records = false;
			return read;
		}
		case TAG_OTHER: {
			if (get_available_bytes() < 4) {
				return false;
			}
			int32_t claimed;
			std::memcpy(&claimed, m_read + m_read_at, 4);
			if (claimed < 0 || get_available_bytes() < 4 + (int64_t)claimed) {
				return false;
			}
			m_read_at += 4;
			out = UtilityFunctions::bytes_to_var(m_read_bytes.slice(m_read_at, m_read_at + claimed));
			m_read_at += claimed;
			return true;
		}
		default:
			return false;
	}
}

bool NetCodec::get_short_string(String &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t size = m_read[m_read_at];
	m_read_at += 1;
	if (get_available_bytes() < size) {
		return false;
	}
	out = size > 0 ? m_read_bytes.slice(m_read_at, m_read_at + size).get_string_from_utf8() : String();
	m_read_at += size;
	return true;
}

bool NetCodec::read_record(Array &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t size = m_read[m_read_at];
	m_read_at += 1;
	if (size < 3) {
		return false;
	}
	String name;
	Variant origin;
	String source;
	if (!get_short_string(name) || !read_value(origin) || origin.get_type() != Variant::INT || !get_short_string(source)) {
		return false;
	}
	out.clear();
	out.push_back(name);
	out.push_back(origin);
	out.push_back(StringName(source));
	for (int64_t k = 3; k < size; ++k) {
		Variant value;
		if (!read_value(value)) {
			return false;
		}
		out.push_back(value);
	}
	return true;
}

bool NetCodec::read_records(Variant &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t count = m_read[m_read_at];
	m_read_at += 1;
	Array list;
	for (int64_t i = 0; i < count; ++i) {
		Array record;
		if (!read_record(record)) {
			return false;
		}
		list.push_back(record);
	}
	out = list;
	return true;
}

bool NetCodec::read_record_patch(Variant &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t changed_count = m_read[m_read_at];
	m_read_at += 1;
	Array changed;
	for (int64_t i = 0; i < changed_count; ++i) {
		if (get_available_bytes() < 1) {
			return false;
		}
		Array entry;
		entry.push_back((int64_t)m_read[m_read_at]);
		m_read_at += 1;
		Variant mask;
		if (!read_value(mask) || mask.get_type() != Variant::INT || get_available_bytes() < 1) {
			return false;
		}
		entry.push_back(mask);
		const int64_t values = m_read[m_read_at];
		m_read_at += 1;
		for (int64_t k = 0; k < values; ++k) {
			Variant value;
			if (!read_value(value)) {
				return false;
			}
			entry.push_back(value);
		}
		changed.push_back(entry);
	}
	Variant added;
	if (!read_records(added) || get_available_bytes() < 1) {
		return false;
	}
	const int64_t removed_count = m_read[m_read_at];
	m_read_at += 1;
	if (get_available_bytes() < removed_count) {
		return false;
	}
	Array removed;
	for (int64_t i = 0; i < removed_count; ++i) {
		removed.push_back((int64_t)m_read[m_read_at + i]);
	}
	m_read_at += removed_count;
	Array patch;
	patch.push_back(m_patch_mark);
	patch.push_back(changed);
	patch.push_back(added);
	patch.push_back(removed);
	out = patch;
	return true;
}

bool NetCodec::read_list_into(Array &out) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t count = m_read[m_read_at];
	m_read_at += 1;
	out.resize(count);
	for (int64_t i = 0; i < count; i++) {
		Variant value;
		if (!read_value(value)) {
			return false;
		}
		out[i] = value;
	}
	return true;
}

Variant NetCodec::read_list() {
	Array out;
	if (!read_list_into(out)) {
		return Variant();
	}
	return out;
}

bool NetCodec::get_varint(uint64_t &out) {
	out = 0;
	for (int64_t b = 0; b < VARINT_MAX_BYTES; ++b) {
		if (get_available_bytes() < 1) {
			return false;
		}
		const uint8_t byte = m_read[m_read_at];
		m_read_at += 1;
		out |= uint64_t(byte & 127) << (7 * b);
		if (byte < 128) {
			return true;
		}
	}
	return false;
}

bool NetCodec::read_delta_state(Array &out, int64_t common_back) {
	if (get_available_bytes() < 1) {
		return false;
	}
	const int64_t count_byte = m_read[m_read_at];
	m_read_at += 1;
	if (count_byte == 0) {
		return read_list_into(out);
	}
	const int64_t masks = count_byte & ~(FROM_OTHER | OWN_BACK);
	if (masks == 0 || masks > MAX_DELTA_MASKS || ((count_byte & FROM_OTHER) && (count_byte & OWN_BACK))) {
		return false;
	}
	uint64_t ticks_back = uint64_t(common_back < 0 ? 0 : common_back);
	if (count_byte & (FROM_OTHER | OWN_BACK)) {
		if (!get_varint(ticks_back)) {
			return false;
		}
	} else if (common_back < 1) {
		return false; // no common ticks back in this part: a delta carries its own
	}
	if (ticks_back > 0x7FFFFFFF) {
		return false;
	}
	out.clear();
	if (count_byte & FROM_OTHER) {
		uint64_t other = 0;
		if (!get_varint(other) || other > 0x7FFFFFFF) {
			return false;
		}
		out.push_back(Vector2i(int32_t(ticks_back), int32_t(other)));
	} else {
		out.push_back(int64_t(ticks_back));
	}
	int64_t changed = 0;
	for (int64_t m = 0; m < masks; ++m) {
		uint64_t mask = 0;
		if (!get_varint(mask) || mask >= (uint64_t(1) << DELTA_MASK_BITS)) {
			return false;
		}
		out.push_back(int64_t(mask));
		changed += bit_count(int64_t(mask));
	}
	if (1 + masks + changed > MAX_LIST_SIZE) {
		return false;
	}
	for (int64_t k = 0; k < changed; ++k) {
		Variant value;
		if (!read_value(value)) {
			return false;
		}
		out.push_back(value);
	}
	return true;
}

Variant NetCodec::read_world(const PackedByteArray &bytes, int64_t start, int64_t count, int64_t common_back) {
	begin_read(bytes);
	// An entity takes at least 2 bytes, so a forged count can't ask for a huge list here.
	if (start < 0 || start > m_read_size || count < 0 || count > (m_read_size - start) / 2) {
		return Variant();
	}
	m_read_at = start;
	Array out;
	out.resize(count);
	int64_t previous = 0;
	for (int64_t i = 0; i < count; i++) {
		uint64_t head = 0;
		if (!get_varint(head) || (head >> 4) > 0x7FFFFFFF || previous + int64_t(head >> 4) > 0x7FFFFFFF) {
			return Variant();
		}
		int64_t id = previous + int64_t(head >> 4);
		previous = id;
		Array state, sync, input, custom;
		bool read = true;
		if (head & HAS_DELTA) {
			id |= DELTA_ID_BIT;
			read = read_delta_state(state, common_back);
		} else {
			read = read_list_into(state);
		}
		read = read && (!(head & HAS_SYNC) || read_list_into(sync));
		read = read && (!(head & HAS_INPUT) || read_list_into(input));
		read = read && (!(head & HAS_CUSTOM) || read_list_into(custom));
		if (!read) {
			return Variant();
		}
		Array item;
		item.resize(5);
		item[0] = id;
		item[1] = state;
		item[2] = sync;
		item[3] = input;
		item[4] = custom;
		out[i] = item;
	}
	return out;
}

namespace {

// A record section (AbilityManager.ability_records): a list of records, each a list whose first value is its name (a String). Sent as
// a patch against the baseline instead of whole, when a value of that shape changed (pawn spec 16.3; Unreal's FastArraySerializer).
bool is_record_section(const Variant &value) {
	if (value.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array list = value;
	for (int64_t i = 0; i < list.size(); ++i) {
		const Variant &record = list[i];
		if (record.get_type() != Variant::ARRAY || Array(record).is_empty() || Array(record)[0].get_type() != Variant::STRING) {
			return false;
		}
	}
	return true;
}

// What the compact layout can hold: see NetPackets._fits_record in GDScript (one-byte counts, indices and string lengths).
bool fits_record(const Variant &record) {
	if (record.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array r = record;
	return r.size() >= 3 && r.size() <= 255 && r[0].get_type() == Variant::STRING && r[1].get_type() == Variant::INT &&
			r[2].get_type() == Variant::STRING_NAME && String(r[0]).to_utf8_buffer().size() <= 255 &&
			String((StringName)r[2]).to_utf8_buffer().size() <= 255;
}

bool fits_section(const Array &value) {
	if (value.is_empty() || value.size() > 255) {
		return false;
	}
	for (int64_t i = 0; i < value.size(); ++i) {
		if (!fits_record(value[i])) {
			return false;
		}
	}
	return true;
}

bool fits_patch(const Array &value) {
	if (value.size() != 4 || value[0].get_type() != Variant::STRING_NAME || (StringName)value[0] != StringName("~p")) {
		return false;
	}
	for (int64_t k = 1; k < 4; ++k) {
		if (value[k].get_type() != Variant::ARRAY || Array(value[k]).size() > 255) {
			return false;
		}
	}
	const Array changed = value[1];
	for (int64_t i = 0; i < changed.size(); ++i) {
		if (changed[i].get_type() != Variant::ARRAY) {
			return false;
		}
		const Array entry = changed[i];
		if (entry.size() < 2 || entry.size() > 257 || entry[0].get_type() != Variant::INT || (int64_t)entry[0] < 0 ||
				(int64_t)entry[0] > 255 || entry[1].get_type() != Variant::INT) {
			return false;
		}
	}
	const Array added = value[2];
	for (int64_t i = 0; i < added.size(); ++i) {
		if (!fits_record(added[i])) {
			return false;
		}
	}
	const Array removed = value[3];
	for (int64_t i = 0; i < removed.size(); ++i) {
		if (removed[i].get_type() != Variant::INT || (int64_t)removed[i] < 0 || (int64_t)removed[i] > 255) {
			return false;
		}
	}
	return true;
}

// A rounded value's whole steps, as StateEncoding rounds: floor(v / step + 0.5). The same as NetworkSession._steps_of in GDScript.
int64_t steps_of(double value, double step) {
	return int64_t(std::floor(value / step + 0.5));
}

// Finite, and no axis past what 24 bits of steps hold (the most the encodings keep): only those are sent as a change in steps. Else the
// conversion to whole steps overflows, and the two twins would differ. The same as NetworkSession._in_step_range.
bool in_step_range(const Vector3 &v, double step) {
	const double limit = 8388607.0 * step;
	return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z) && std::abs(double(v.x)) <= limit &&
			std::abs(double(v.y)) <= limit && std::abs(double(v.z)) <= limit;
}

bool same_value(const Variant &a, const Variant &b) {
	return a.get_type() == b.get_type() && a == b;
}

// True for an int array's patch that fits its wire layout. The same as NetDeltas.is_int_patch.
bool is_int_patch(const Variant &value) {
	if (value.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array patch = value;
	if (patch.size() != 4 || patch[0].get_type() != Variant::STRING_NAME || StringName(patch[0]) != StringName("~i")) {
		return false;
	}
	if (patch[1].get_type() != Variant::INT || patch[2].get_type() != Variant::INT || patch[3].get_type() != Variant::PACKED_INT64_ARRAY) {
		return false;
	}
	const int64_t kind = patch[1];
	const int64_t size = patch[2];
	if (kind < 0 || kind > 1 || size < 1 || size > 255) {
		return false;
	}
	const PackedInt64Array changes = patch[3];
	if (changes.size() % 2 != 0 || changes.size() / 2 > size) {
		return false;
	}
	for (int64_t k = 0; k < changes.size(); k += 2) {
		if (changes[k] < 0 || changes[k] >= size || changes[k + 1] >= INT_PATCH_LIMIT || changes[k + 1] <= -INT_PATCH_LIMIT) {
			return false;
		}
	}
	return true;
}

// An int array's change from its baseline, slot by slot: ["~i", kind, size, [slot, change, ...]], the baseline cut or grown to the new
// size first (new slots 0). Nil when they aren't int arrays of one kind with 1 to 255 slots (the baseline 0 to 255), nothing changed,
// a change is too big, or the whole array would be as small. The same as NetDeltas.int_array_patch, byte for byte (both work out the
// sizes the same way).
Variant int_array_patch(const Variant &now, const Variant &then) {
	int64_t kind = -1;
	if (now.get_type() == Variant::PACKED_INT32_ARRAY && then.get_type() == Variant::PACKED_INT32_ARRAY) {
		kind = 0;
	} else if (now.get_type() == Variant::PACKED_INT64_ARRAY && then.get_type() == Variant::PACKED_INT64_ARRAY) {
		kind = 1;
	} else {
		return Variant();
	}
	// Read as int64 either way, as GDScript does.
	std::vector<int64_t> a;
	std::vector<int64_t> b;
	if (kind == 0) {
		const PackedInt32Array n = now;
		const PackedInt32Array t = then;
		a.assign(n.ptr(), n.ptr() + n.size());
		b.assign(t.ptr(), t.ptr() + t.size());
	} else {
		const PackedInt64Array n = now;
		const PackedInt64Array t = then;
		a.assign(n.ptr(), n.ptr() + n.size());
		b.assign(t.ptr(), t.ptr() + t.size());
	}
	const int64_t size = int64_t(a.size());
	const int64_t old_size = int64_t(b.size());
	if (size == 0 || size > 255 || old_size > 255) {
		return Variant();
	}
	PackedInt64Array changes;
	int64_t patch_bytes = 4; // its tag, kind, size and count
	for (int64_t i = 0; i < size; ++i) {
		const int64_t x = a[i];
		const int64_t y = i < old_size ? b[i] : 0;
		if (x == y) {
			continue;
		}
		// x - y checked before it's worked out, as it could overflow 64 bits.
		if ((y < 0 && x > INT64_MAX + y) || (y > 0 && x < INT64_MIN + y)) {
			return Variant();
		}
		const int64_t change = x - y;
		if (change >= INT_PATCH_LIMIT || change <= -INT_PATCH_LIMIT) {
			return Variant();
		}
		changes.push_back(i);
		changes.push_back(change);
		patch_bytes += 1 + varint_size(zigzag(change));
	}
	// Whole, it goes as OTHER: a tag, a length, Godot's header (type and count), then each slot.
	// Whole, it takes its tag, kind and count, then each number (NetPackets.int_array_bytes).
	int64_t whole_bytes = 3;
	for (int64_t i = 0; i < size; ++i) {
		whole_bytes += varint_size(zigzag64(a[i]));
	}
	if ((changes.is_empty() && old_size == size) || patch_bytes >= whole_bytes) {
		return Variant();
	}
	Array patch;
	patch.push_back(StringName("~i"));
	patch.push_back(kind);
	patch.push_back(size);
	patch.push_back(changes);
	return patch;
}

// The patch: ["~p", changed, added, removed]. changed: [index, mask, each changed value], the record by its index in the baseline
// (both sides hold it sorted by name), the mask's bit k for value k + 1 (the name never changes); added: whole new records; removed:
// baseline indices. The same as NetworkSession._record_patch in GDScript.
Array record_patch(const Array &now, const Array &then) {
	Dictionary before;
	Dictionary index_of;
	for (int64_t i = 0; i < then.size(); ++i) {
		const Array record = then[i];
		before[record[0]] = record;
		index_of[record[0]] = i;
	}
	Array changed;
	Array added;
	Dictionary present;
	for (int64_t i = 0; i < now.size(); ++i) {
		const Array record = now[i];
		present[record[0]] = true;
		if (!before.has(record[0])) {
			added.push_back(record);
			continue;
		}
		const Array old = before[record[0]];
		if (old.size() != record.size() || record.size() > 63) {
			added.push_back(record); // its shape changed: whole
			continue;
		}
		int64_t mask = 0;
		Array values;
		for (int64_t k = 1; k < record.size(); ++k) {
			if (!same_value(record[k], old[k])) {
				mask |= int64_t(1) << (k - 1);
				// An int array field (a timeline's state, changing a slot or two a tick while it runs): only the slots that changed.
				const Variant int_patch = int_array_patch(record[k], old[k]);
				values.push_back(int_patch.get_type() == Variant::ARRAY ? int_patch : record[k]);
			}
		}
		if (mask != 0) {
			Array entry;
			entry.push_back(index_of[record[0]]);
			entry.push_back(mask);
			entry.append_array(values);
			changed.push_back(entry);
		}
	}
	Array removed;
	for (int64_t i = 0; i < then.size(); ++i) {
		const Array record = then[i];
		if (!present.has(record[0])) {
			removed.push_back(i);
		}
	}
	Array patch;
	patch.push_back(StringName("~p"));
	patch.push_back(changed);
	patch.push_back(added);
	patch.push_back(removed);
	return patch;
}

} // namespace

// See the header. The same as NetworkSession.delta_state_lists in GDScript, which costs the host about 0.4 ms a tick more at
// 154 pawns.
// True if a and b go over the wire as the same value: centimetre vectors with the same steps, byte angles with the same step. Such a
// change isn't sent; the server works out every change from its own values in those steps, so nothing builds up. Twin of
// NetDeltas.same_on_the_wire.
static bool same_on_the_wire(const Variant &a, const Variant &b, int encoding) {
	if ((encoding == ENC_VECTOR3_CM || encoding == ENC_DRAWN_CM) && a.get_type() == Variant::VECTOR3 && b.get_type() == Variant::VECTOR3) {
		const Vector3 u = a;
		const Vector3 v = b;
		return in_step_range(u, CM) && in_step_range(v, CM) && steps_of(u.x, CM) == steps_of(v.x, CM) && steps_of(u.y, CM) == steps_of(v.y, CM) &&
				steps_of(u.z, CM) == steps_of(v.z, CM);
	}
	if (encoding == ENC_ANGLE_BYTE && a.get_type() == Variant::FLOAT && b.get_type() == Variant::FLOAT) {
		const auto byte_steps = [](double angle) {
			return wrap_steps(engine_roundi(engine_wrapf(angle, -PI_VALUE, PI_VALUE) / BYTE_STEP), 128);
		};
		return byte_steps(double(a)) == byte_steps(double(b));
	}
	return false;
}

Array NetCodec::delta_state(const Array &now, const Array &then, const Array &encodings, int64_t ticks_back, int64_t mask_bits,
		const PackedInt32Array &hidden) const {
	Array result;
	const int64_t count = now.size();
	if (count != then.size() || mask_bits <= 0 || mask_bits > 62) {
		return result;
	}
	// Entries this client isn't sent (owner_only, server_only): never a change, so never sent.
	std::vector<bool> skip(size_t(count), false);
	for (int64_t k = 0; k < hidden.size(); ++k) {
		if (hidden[k] >= 0 && hidden[k] < count) {
			skip[size_t(hidden[k])] = true;
		}
	}
	const int64_t masks_needed = (count + mask_bits - 1) / mask_bits; // rounded up
	std::vector<int64_t> masks(size_t(masks_needed), 0);
	std::vector<int64_t> changed;
	changed.reserve(size_t(count));
	// The whole lists first, as GDScript does: an unchanged entity costs one comparison. It also has to match GDScript exactly: Godot
	// compares whole lists in a way that counts NaN as equal to itself (inside a Vector3, say), where comparing two values doesn't.
	const bool all_same = now == then;
	for (int64_t i = 0; i < count && !all_same; ++i) {
		const Variant &a = now[i];
		const Variant &b = then[i];
		if (skip[size_t(i)] || (a.get_type() == b.get_type() && a == b)) {
			continue;
		}
		if (same_on_the_wire(a, b, i < encodings.size() ? encoding_id(encodings[i]) : ENC_RAW)) {
			continue; // a change finer than its encoding carries: the client holds the same value either way
		}
		masks[size_t(i / mask_bits)] |= int64_t(1) << (i % mask_bits);
		changed.push_back(i);
	}
	const int64_t total = 1 + masks_needed + int64_t(changed.size());
	if (total > MAX_LIST_SIZE) {
		return result;
	}
	const StringName &raw = m_raw;
	Array values;
	Array codes;
	values.resize(total);
	codes.resize(total);
	int64_t at = 0;
	values[at] = ticks_back;
	codes[at++] = raw;
	for (int64_t mask : masks) {
		values[at] = mask;
		codes[at++] = raw;
	}
	for (int64_t i : changed) {
		const Variant &value = now[i];
		const Variant &before = then[i];
		if (is_record_section(value) && is_record_section(before)) {
			values[at] = record_patch(value, before); // only what changed, by record and by field
			codes[at++] = raw;
			continue;
		}
		const Variant int_patch = int_array_patch(value, before); // an int array: only the slots that changed, when that's smaller
		if (int_patch.get_type() == Variant::ARRAY) {
			values[at] = int_patch;
			codes[at++] = raw;
			continue;
		}
		// A vector kept in steps (millimetres or centimetres): its change from the baseline in steps, 1 or 2 bytes an axis instead of 3.
		if (value.get_type() == Variant::VECTOR3 && before.get_type() == Variant::VECTOR3) {
			const int encoding = i < encodings.size() ? encoding_id(encodings[i]) : ENC_RAW;
			const double step = (encoding == ENC_VECTOR3_MM || encoding == ENC_AUTO) ? MM : ((encoding == ENC_VECTOR3_CM || encoding == ENC_DRAWN_CM) ? CM : 0.0);
			const Vector3 a = value;
			const Vector3 b = before;
			if (step > 0.0 && in_step_range(a, step) && in_step_range(b, step)) {
				const int64_t dx = steps_of(a.x, step) - steps_of(b.x, step);
				const int64_t dy = steps_of(a.y, step) - steps_of(b.y, step);
				const int64_t dz = steps_of(a.z, step) - steps_of(b.z, step);
				if (std::abs(dx) <= 32767 && std::abs(dy) <= 32767 && std::abs(dz) <= 32767) {
					values[at] = Vector3i(int32_t(dx), int32_t(dy), int32_t(dz));
					// Centimetre steps of a millimetre entry get their own tags, which read back as millimetre steps.
					codes[at++] = encoding == ENC_DRAWN_CM ? encodings[i] : Variant(raw);
					continue;
				}
			}
		}
		values[at] = value;
		codes[at++] = i < encodings.size() ? encodings[i] : Variant(raw);
	}
	result.push_back(values);
	result.push_back(codes);
	return result;
}

Array NetCodec::encode_entity(Object *store, int64_t handle, int64_t tick, int64_t baseline, int64_t entity_id, int64_t delta_id_bit,
		int64_t mask_bits, const PackedInt32Array &hidden, const Array &state_encodings, const Array &extras, int64_t baseline_entity_id,
		int64_t baseline_handle) {
	Array result;
	std::vector<uint8_t> bytes;
	bool unchanged = false;
	if (!encode_entity_into(store, handle, tick, baseline, entity_id, delta_id_bit, mask_bits, hidden, state_encodings, extras,
				baseline_entity_id, baseline_handle, bytes, unchanged)) {
		return result; // the GDScript store (--gdscript-store): GDScript encodes
	}
	PackedByteArray packed;
	packed.resize(int64_t(bytes.size()));
	if (!bytes.empty()) {
		std::memcpy(packed.ptrw(), bytes.data(), bytes.size());
	}
	result.push_back(packed);
	result.push_back(unchanged);
	return result;
}

bool NetCodec::encode_entity_into(Object *store, int64_t handle, int64_t tick, int64_t baseline, int64_t entity_id, int64_t delta_id_bit,
		int64_t mask_bits, const PackedInt32Array &hidden, const Array &state_encodings, const Array &extras, int64_t baseline_entity_id,
		int64_t baseline_handle, std::vector<uint8_t> &out, bool &unchanged) {
	const bool from_other = baseline_handle >= 0;
	out.clear();
	unchanged = false;
	StateStore *states = Object::cast_to<StateStore>(store);
	if (states == nullptr || extras.size() < 5) {
		return false;
	}
	// The rows as plain Arrays over the held cells: each Variant is shared, not copied (a held value is never changed in place), so this
	// costs a pointer per entry. The Arrays are this codec's own, kept between calls, so resizing them doesn't allocate.
	int64_t width = 0;
	const Variant *now_cells = states->peek_row(handle, tick, width);
	Array &now = m_scratch_now;
	now.resize(now_cells != nullptr ? width : 0);
	for (int64_t c = 0; c < now.size(); c++) {
		now[c] = now_cells[c];
	}
	if (baseline >= 0 && !now.is_empty()) {
		int64_t then_width = 0;
		const Variant *then_cells = states->peek_row(from_other ? baseline_handle : handle, baseline, then_width);
		if (then_cells != nullptr && then_width == width) {
			Array &then = m_scratch_then;
			then.resize(width);
			for (int64_t c = 0; c < width; c++) {
				then[c] = then_cells[c];
			}
			const Array lists = delta_state(now, then, state_encodings, tick - baseline, mask_bits, hidden);
			if (!lists.is_empty()) {
				Array values = lists[0];
				if (from_other) {
					values[0] = Vector2i(int32_t(tick - baseline), int32_t(baseline_entity_id));
				}
				begin_write();
				write_entity(entity_id | delta_id_bit, values, lists[1], extras[0], extras[1], extras[2], extras[3], extras[4]);
				out = m_written;
				unchanged = !from_other && values.size() == 1 + (width + mask_bits - 1) / mask_bits;
				return true;
			}
		}
	}
	// In full: the entries this client isn't sent go as missing (null), as NetDeltas.without_hidden does.
	if (!hidden.is_empty() && !now.is_empty()) {
		Array shown = now.duplicate(); // a shallow copy: only the hidden places change
		for (int64_t k = 0; k < hidden.size(); ++k) {
			if (hidden[k] >= 0 && hidden[k] < shown.size()) {
				shown[hidden[k]] = Variant();
			}
		}
		begin_write();
		write_entity(entity_id, shown, state_encodings, extras[0], extras[1], extras[2], extras[3], extras[4]);
	} else {
		begin_write();
		write_entity(entity_id, now, state_encodings, extras[0], extras[1], extras[2], extras[3], extras[4]);
	}
	out = m_written;
	return true;
}

PackedByteArray NetCodec::pack_part(const PackedByteArray &raw) {
	std::vector<uint8_t> packed;
	PackedByteArray out;
	if (netpack::pack(raw.ptr(), size_t(raw.size()), packed)) {
		out.resize(int64_t(packed.size()));
		std::copy(packed.begin(), packed.end(), out.ptrw());
	}
	return out;
}

PackedByteArray NetCodec::unpack_part(const PackedByteArray &packed) {
	std::vector<uint8_t> raw;
	PackedByteArray out;
	if (netpack::unpack(packed.ptr(), size_t(packed.size()), raw)) {
		out.resize(int64_t(raw.size()));
		std::copy(raw.begin(), raw.end(), out.ptrw());
	}
	return out;
}

// --- A snapshot part's framing (NetPackets.frame_part) ----------------------------------------------------------------------------

namespace {

// A varint at data[at], moving at past it; false past the end.
bool chunk_varint(const uint8_t *data, size_t size, size_t &at, uint64_t &out) {
	out = 0;
	for (int64_t b = 0; b < VARINT_MAX_BYTES; ++b) {
		if (at >= size) {
			return false;
		}
		const uint8_t byte = data[at++];
		out |= uint64_t(byte & 127) << (7 * b);
		if (byte < 128) {
			return true;
		}
	}
	return false;
}

void push_varint(std::vector<uint8_t> &out, uint64_t value) {
	while (value >= 128) {
		out.push_back(uint8_t((value & 127) | 128));
		value >>= 7;
	}
	out.push_back(uint8_t(value));
}

// An entity written alone: its own ticks back if it's a delta from its own baseline, else 0 (NetPackets._chunk_ticks_back).
int64_t chunk_ticks_back(const uint8_t *data, size_t size) {
	size_t at = 0;
	uint64_t head = 0;
	if (!chunk_varint(data, size, at, head) || !(head & HAS_DELTA) || at >= size) {
		return 0;
	}
	if (!(data[at++] & OWN_BACK)) {
		return 0;
	}
	uint64_t back = 0;
	return chunk_varint(data, size, at, back) ? int64_t(back) : 0;
}

} // namespace

int64_t NetCodec::common_ticks_back_of(const std::vector<const std::vector<uint8_t> *> &chunks) {
	std::vector<std::pair<int64_t, int64_t>> counts; // ticks back -> how many; a handful at most
	for (const std::vector<uint8_t> *chunk : chunks) {
		const int64_t back = chunk_ticks_back(chunk->data(), chunk->size());
		if (back <= 0) {
			continue;
		}
		bool found = false;
		for (std::pair<int64_t, int64_t> &entry : counts) {
			if (entry.first == back) {
				entry.second++;
				found = true;
				break;
			}
		}
		if (!found) {
			counts.emplace_back(back, 1);
		}
	}
	int64_t best = 0;
	int64_t best_count = 0;
	for (const std::pair<int64_t, int64_t> &entry : counts) {
		if (entry.second > best_count || (entry.second == best_count && entry.first < best)) {
			best = entry.first;
			best_count = entry.second;
		}
	}
	return best;
}

int64_t NetCodec::chunk_id(const uint8_t *data, size_t size) {
	size_t at = 0;
	uint64_t head = 0;
	return chunk_varint(data, size, at, head) ? int64_t(head >> 4) : -1;
}

void NetCodec::frame_chunk(const uint8_t *data, size_t size, int64_t previous_id, int64_t common_back, std::vector<uint8_t> &out) {
	size_t at = 0;
	uint64_t head = 0;
	if (!chunk_varint(data, size, at, head)) {
		return; // never: the codec wrote it
	}
	push_varint(out, (uint64_t(int64_t(head >> 4) - previous_id) << 4) | (head & 15));
	if ((head & HAS_DELTA) && at < size) {
		const uint8_t count_byte = data[at++];
		uint64_t back = 0;
		if ((count_byte & OWN_BACK) && chunk_varint(data, size, at, back)) {
			if (common_back > 0 && int64_t(back) == common_back) {
				out.push_back(uint8_t(count_byte & ~OWN_BACK));
			} else {
				out.push_back(count_byte);
				push_varint(out, back);
			}
		} else {
			out.push_back(count_byte);
		}
	}
	out.insert(out.end(), data + at, data + size);
}

int64_t NetCodec::common_ticks_back(const Array &chunks) const {
	std::vector<std::vector<uint8_t>> copies(size_t(chunks.size()));
	std::vector<const std::vector<uint8_t> *> pointers;
	for (int64_t i = 0; i < chunks.size(); ++i) {
		const PackedByteArray bytes = chunks[i];
		copies[size_t(i)].assign(bytes.ptr(), bytes.ptr() + bytes.size());
		pointers.push_back(&copies[size_t(i)]);
	}
	return common_ticks_back_of(pointers);
}

Array NetCodec::frame_part(const Array &chunks, const PackedInt32Array &ids, int64_t common_back) const {
	std::vector<int64_t> order(size_t(chunks.size()));
	for (size_t i = 0; i < order.size(); ++i) {
		order[i] = int64_t(i);
	}
	std::sort(order.begin(), order.end(), [&](int64_t a, int64_t b) { return ids[a] < ids[b]; });
	std::vector<uint8_t> out;
	PackedInt32Array sorted;
	int64_t previous = 0;
	for (const int64_t i : order) {
		const PackedByteArray bytes = chunks[i];
		frame_chunk(bytes.ptr(), size_t(bytes.size()), previous, common_back, out);
		previous = chunk_id(bytes.ptr(), size_t(bytes.size()));
		sorted.push_back(ids[i]);
	}
	PackedByteArray framed;
	framed.resize(int64_t(out.size()));
	if (!out.empty()) {
		std::memcpy(framed.ptrw(), out.data(), out.size());
	}
	Array result;
	result.push_back(framed);
	result.push_back(sorted);
	return result;
}

void NetCodec::_bind_methods() {
	ClassDB::bind_static_method("NetCodec", D_METHOD("pack_part", "raw"), &NetCodec::pack_part);
	ClassDB::bind_static_method("NetCodec", D_METHOD("unpack_part", "packed"), &NetCodec::unpack_part);
	ClassDB::bind_method(D_METHOD("get_protocol_version"), &NetCodec::get_protocol_version);
	ClassDB::bind_method(D_METHOD("begin_write"), &NetCodec::begin_write);
	ClassDB::bind_method(D_METHOD("write_u32", "value"), &NetCodec::write_u32);
	ClassDB::bind_method(D_METHOD("write_list", "values", "encodings"), &NetCodec::write_list);
	ClassDB::bind_method(D_METHOD("write_world", "entries", "common_back"), &NetCodec::write_world, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("common_ticks_back", "chunks"), &NetCodec::common_ticks_back);
	ClassDB::bind_method(D_METHOD("frame_part", "chunks", "ids", "common_back"), &NetCodec::frame_part);
	ClassDB::bind_method(D_METHOD("get_written"), &NetCodec::get_written);
	ClassDB::bind_method(D_METHOD("begin_read", "bytes"), &NetCodec::begin_read);
	ClassDB::bind_method(D_METHOD("get_available_bytes"), &NetCodec::get_available_bytes);
	ClassDB::bind_method(D_METHOD("read_u32"), &NetCodec::read_u32);
	ClassDB::bind_method(D_METHOD("read_list"), &NetCodec::read_list);
	ClassDB::bind_method(D_METHOD("read_world", "bytes", "start", "count", "common_back"), &NetCodec::read_world, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("encode_entity", "store", "handle", "tick", "baseline", "entity_id", "delta_id_bit", "mask_bits", "hidden",
			"state_encodings", "extras", "baseline_entity_id", "baseline_handle"), &NetCodec::encode_entity, DEFVAL(-1), DEFVAL(-1));
	ClassDB::bind_method(D_METHOD("delta_state", "now", "then", "encodings", "ticks_back", "mask_bits", "hidden"), &NetCodec::delta_state,
			DEFVAL(PackedInt32Array()));
}
