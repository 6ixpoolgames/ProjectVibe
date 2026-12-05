// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
// NetPack: the game's own compression of packets (snapshot parts from a server, inputs from a client), so a server's runs on the job
// workers with each client's build instead of in ENet's flush on the main thread (netcode N1). A packet is compressed on its own
// (packets are unreliable, so nothing is shared between them):
// an adaptive binary range coder (the LZMA kind) over a bit tree of each byte, its probabilities in 4 contexts by the previous byte's
// top 2 bits, adapting fast at first and then slower. On the mass battle's parts it saves ~33% (ENet's range coder ~38%, deflate ~34%).
//
// Packed packet: [NetPackets.Type.PACKED][the raw part's length, u16 little-endian][the coded part]. The raw part keeps its own
// type byte. Its GDScript twin is NetPackets.pack_part / unpack_part; both must give the same bytes.
#pragma once

#include <cstddef>
#include <cstdint>
#include <vector>

namespace netpack {

// The packet type of a packed part (NetPackets.Type.PACKED).
constexpr uint8_t PACKED_TYPE = 17;
// Bytes before the coded part: the type and the raw length.
constexpr size_t PACKED_HEADER = 3;
// The longest packet packed or unpacked (NetPackets.PACK_MAX_RAW): a server unpacks what clients send, so a short packet can't make it
// build a large one.
constexpr size_t MAX_RAW = 8192;

// Packs a raw part into out (cleared first). False, with out empty, when packing wouldn't make it smaller or it's too long for the
// length field: send the raw part then.
bool pack(const uint8_t *raw, size_t size, std::vector<uint8_t> &out);
// Unpacks a packed packet (with its header) into out (cleared first). False if it isn't a well-formed packed part.
bool unpack(const uint8_t *packed, size_t size, std::vector<uint8_t> &out);

} // namespace netpack
