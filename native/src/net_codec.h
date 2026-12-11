// Written by Claude (claude-opus-5-5), 2026-11-05. History: native/CHANGELOG.md.
// NetCodec: writes and reads the entities in a snapshot, and works out delta snapshots' changes, as NetworkSession's fast path.
// NetworkSession and NetPackets.gd make one when the library is loaded, and use it if its get_protocol_version() matches.
// NetPackets.gd holds the same format in GDScript, and runs where this library isn't available. The two give exactly the same
// bytes and values, which tests/net_codec_selftest checks, so machines using either can play together.
//
// Why this exists: writing and reading took about 9 and 11 microseconds per pawn in GDScript, and about 0.5 here (netcode spec,
// section 14.1). It's plain data: nothing here touches the scene or the game.
// REFACTOR: kept twice, here and in NetPackets.gd (reusable, extensible); see the row in native/CHANGELOG.md.
#pragma once

#include "state_encoding.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class NetCodec : public RefCounted {
	GDCLASS(NetCodec, RefCounted)

public:
	NetCodec();

	// The packet format this was built for. NetworkSession doesn't use a library that disagrees with NetPackets.
	int64_t get_protocol_version() const;

	// Eight items per entity, one after another: id, state values, state encodings, sync values, sync encodings,
	// input values, input encodings, custom values. Encodings are names, as in NetPackets.write_list. Ids ascending (empty if not),
	// each written as its gap from the one before; a delta whose ticks back is common_back leaves it out (NetPackets.write_world).
	PackedByteArray write_world(const Array &entries, int64_t common_back = 0);
	// Starts at byte `start`. An Array of [id, state, sync, input, custom] per entity, or null if the packet is broken.
	Variant read_world(const PackedByteArray &bytes, int64_t start, int64_t count, int64_t common_back = 0);

	// A snapshot's parts from each entity's bytes written alone (encode_entity_into, write_world of one), as NetPackets frames them:
	// the ticks back most deltas share (deltas from a like entity don't count; the smaller on a tie; 0 with none), and one entity
	// reframed into a part: its id as a gap from previous_id, its ticks back left out when it's common_back.
	static int64_t common_ticks_back_of(const std::vector<const std::vector<uint8_t> *> &chunks);
	static int64_t chunk_id(const uint8_t *data, size_t size);
	static void frame_chunk(const uint8_t *data, size_t size, int64_t previous_id, int64_t common_back, std::vector<uint8_t> &out);
	// The same for GDScript's tests (NetPackets.common_ticks_back and frame_part): [bytes, ids in their order].
	int64_t common_ticks_back(const Array &chunks) const;
	Array frame_part(const Array &chunks, const PackedInt32Array &ids, int64_t common_back) const;

	// One list at a time, the same as NetPackets.write_list and read_list.
	void begin_write();
	void write_u32(int64_t value);
	void write_list(const Array &values, const Array &encodings);
	PackedByteArray get_written() const;
	// A snapshot part packed by the game's own compression (net_pack.h): the packed packet, or an empty array when packing wouldn't
	// make it smaller (send it raw). unpack_part undoes it; an empty array for a packet that isn't a well-formed packed part.
	static PackedByteArray pack_part(const PackedByteArray &raw);
	static PackedByteArray unpack_part(const PackedByteArray &packed);
	void begin_read(const PackedByteArray &bytes);
	int64_t get_available_bytes() const;
	int64_t read_u32(); // 0 if there aren't 4 bytes left: check get_available_bytes first
	Variant read_list(); // an Array, or null if the packet is broken

	// The delta snapshots' change check (netcode spec 11.4.1), as
	// NetworkSession.delta_state_lists in GDScript, which tests/net_codec_selftest compares it with. now and then are an entity's
	// state values at this tick and at its baseline, encodings its state encodings. Returns [values, encodings]: the state list
	// and encodings to send, [ticks_back, mask, mask, ..., each changed value], with one bit per entry in each mask (mask_bits
	// entries a mask) set when that entry changed. Empty if the lists differ in length or the result is too long for one list
	// (it then goes in full). A value counts as unchanged when its type and value are both the same, as in GDScript.
	// hidden: entries never sent as a change (a client isn't sent them). A vector kept in steps goes as its change in steps (Vector3i).
	Array delta_state(const Array &now, const Array &then, const Array &encodings, int64_t ticks_back, int64_t mask_bits,
			const PackedInt32Array &hidden = PackedInt32Array()) const;

	// One entity encoded for a client's snapshot, its state read straight from the C++ StateStore (no copies out to GDScript and
	// back): the twin of NetSnapshotSender._entity_bytes_gd, which tests/net_session_selftest compares it with byte for byte. As a
	// delta from baseline when the store holds both rows (id | delta_id_bit, then delta_state's list), else in full with the hidden
	// entries missing. extras: [sync values, sync encodings, input values, input encodings, custom values], as write_world takes them.
	// Returns [bytes, unchanged] (unchanged: a delta with no changed entry), or an empty Array when store isn't the C++ StateStore.
	// With baseline_handle 0 or more, the baseline is that entity's row at baseline (one of the same kind), its ticks back sent as a
	// Vector2i with baseline_entity_id; never unchanged.
	// encode_entity for C++: the bytes into out (cleared first), unchanged set; false when store isn't the C++ StateStore. Reuses this
	// codec's scratch rows, so the snapshot builder's workers allocate little (one codec per thread).
	bool encode_entity_into(Object *store, int64_t handle, int64_t tick, int64_t baseline, int64_t entity_id, int64_t delta_id_bit,
			int64_t mask_bits, const PackedInt32Array &hidden, const Array &state_encodings, const Array &extras, int64_t baseline_entity_id,
			int64_t baseline_handle, std::vector<uint8_t> &out, bool &unchanged);
	Array encode_entity(Object *store, int64_t handle, int64_t tick, int64_t baseline, int64_t entity_id, int64_t delta_id_bit,
			int64_t mask_bits, const PackedInt32Array &hidden, const Array &state_encodings, const Array &extras,
			int64_t baseline_entity_id = -1, int64_t baseline_handle = -1);

protected:
	static void _bind_methods();

private:
	void put_u8(uint8_t value);
	void put_u16(uint16_t value);
	void put_u32(uint32_t value);
	void put_float(float value);
	void put_int24(int64_t value);
	void put_vector3(uint8_t tag, const Vector3 &value, double step);
	void put_angle_u16(double value);
	void put_int(int64_t value);
	void write_value(const Variant &value, int encoding);
	void write_plain(const Variant &value);
	// Record sections and their patches (the ability section), in a compact layout: see NetPackets._write_record in GDScript.
	void put_short_string(const String &text);
	void write_record(const Array &record);
	void write_record_patch(const Array &patch);
	bool get_short_string(String &out);
	bool read_record(Array &out);
	bool read_records(Variant &out);
	bool read_record_patch(Variant &out);
	// An int array's patch (NetDeltas.int_array_patch): see NetPackets._write_int_patch in GDScript.
	void put_varint(uint64_t value);
	void write_int_patch(const Array &patch);
	bool read_int_patch(Variant &out);
	// An int array whole, each number a zigzagged variable-length int: see NetPackets._write_int_array in GDScript.
	void write_int_array(const Variant &value);
	bool read_int_array(Variant &out);

	int32_t get_int24();
	bool read_value(Variant &out);
	bool read_list_into(Array &out);
	// One snapshot entity in the compact layout: see NetPackets.write_world in GDScript. id carries the delta bit.
	void write_entity(int64_t id, const Array &state, const Array &state_encodings, const Array &sync, const Array &sync_encodings,
			const Array &input, const Array &input_encodings, const Array &custom);
	void write_delta_state(const Array &values, const Array &encodings);
	bool get_varint(uint64_t &out);
	bool read_delta_state(Array &out, int64_t common_back);

	int encoding_id(const Variant &name) const;

	std::vector<uint8_t> m_written;
	int64_t m_previous_id = 0; // the id written last, for the next one's gap (write_entity); 0 at begin_write
	int64_t m_common_back = 0; // the ticks back a delta being written leaves out (write_world); 0 at begin_write
	// encode_entity_into's rows, kept between calls: one codec per thread, so they're reused without allocating (Godot's allocations
	// don't scale across worker threads).
	Array m_scratch_now;
	Array m_scratch_then;

	PackedByteArray m_read_bytes; // keeps the bytes alive while m_read points into them
	const uint8_t *m_read = nullptr;
	int64_t m_read_size = 0;
	int64_t m_read_at = 0;

	// Godot's interned names, made once here because they can't exist before the engine has started.
	StringName m_missing;
	StringName m_patch_mark; // "~p", the first value of a record patch
	StringName m_raw; // "raw"
	bool m_reading_records = false; // reading a record section or patch: another inside it is refused
	// The encoding names, shared with StateStore (state_encoding.h).
	state_encoding::EncodingNames m_encoding_names;
};

} // namespace godot
