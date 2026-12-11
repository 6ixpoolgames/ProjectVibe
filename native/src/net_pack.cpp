// Written by Claude (claude-opus-5-5), 2026-12-05. History: native/CHANGELOG.md.
#include "net_pack.h"

#include <algorithm>

namespace netpack {

namespace {

constexpr int PROBABILITY_BITS = 12; // probabilities of a 0 bit, out of 4096
constexpr uint16_t HALF = 1 << (PROBABILITY_BITS - 1);
constexpr uint16_t LOWEST = 31; // kept off the ends, so a surprise never costs too much
constexpr uint16_t HIGHEST = (1 << PROBABILITY_BITS) - 31;
constexpr uint32_t TOP = 1u << 24;
constexpr int CONTEXTS = 4; // the previous byte's top 2 bits
// How far the decoder may read past a packet's end before it's refused: a well-formed part needs none (the encoder writes every byte
// the decoder reads), so a short packet claiming a long part fails at once instead of decoding zeros (netcode N1 review).
constexpr size_t MAX_OVERRUN = 4;

// One part's model: a probability and a count of updates for each context and bit-tree node (1..255).
struct Model {
	uint16_t probability[CONTEXTS][256];
	uint8_t seen[CONTEXTS][256];
	Model() {
		std::fill(&probability[0][0], &probability[0][0] + CONTEXTS * 256, HALF);
		std::fill(&seen[0][0], &seen[0][0] + CONTEXTS * 256, uint8_t(0));
	}
	// After a bit: fast at first (shift 1, 2, ...) and then at 5, so a few bytes already teach it something.
	void learn(int context, int node, int bit) {
		uint16_t &p = probability[context][node];
		uint8_t &n = seen[context][node];
		const int shift = std::min(1 + int(n), 5);
		if (n < 4) {
			n++;
		}
		int value = p;
		if (bit == 0) {
			value += ((1 << PROBABILITY_BITS) - value) >> shift;
		} else {
			value -= value >> shift;
		}
		p = uint16_t(std::clamp<int>(value, LOWEST, HIGHEST));
	}
};

struct Encoder {
	std::vector<uint8_t> &out;
	uint64_t low = 0;
	uint32_t range = 0xFFFFFFFFu;
	uint8_t cache = 0;
	uint64_t cache_size = 1;
	explicit Encoder(std::vector<uint8_t> &into) :
			out(into) {}
	void shift_low() {
		if (uint32_t(low) < 0xFF000000u || (low >> 32) != 0) {
			uint8_t carry = uint8_t(low >> 32);
			uint8_t temp = cache;
			do {
				out.push_back(uint8_t(temp + carry));
				temp = 0xFF;
			} while (--cache_size != 0);
			cache = uint8_t(uint32_t(low) >> 24);
		}
		cache_size++;
		low = uint64_t(uint32_t(low) << 8);
	}
	void bit(uint16_t probability, int value) {
		const uint32_t bound = (range >> PROBABILITY_BITS) * probability;
		if (value == 0) {
			range = bound;
		} else {
			low += bound;
			range -= bound;
		}
		while (range < TOP) {
			range <<= 8;
			shift_low();
		}
	}
	void finish() {
		for (int i = 0; i < 5; ++i) {
			shift_low();
		}
	}
};

struct Decoder {
	const uint8_t *in;
	size_t size;
	size_t at = 0;
	uint32_t range = 0xFFFFFFFFu;
	uint32_t code = 0;
	Decoder(const uint8_t *data, size_t length) :
			in(data), size(length) {
		for (int i = 0; i < 5; ++i) {
			code = (code << 8) | next();
		}
	}
	size_t overrun = 0; // bytes read past the end (as zeros)
	uint8_t next() {
		if (at < size) {
			return in[at++];
		}
		overrun++;
		return 0;
	}
	int bit(uint16_t probability) {
		const uint32_t bound = (range >> PROBABILITY_BITS) * probability;
		int value;
		if (code < bound) {
			range = bound;
			value = 0;
		} else {
			code -= bound;
			range -= bound;
			value = 1;
		}
		while (range < TOP) {
			range <<= 8;
			code = (code << 8) | next();
		}
		return value;
	}
};

} // namespace

bool pack(const uint8_t *raw, size_t size, std::vector<uint8_t> &out) {
	out.clear();
	if (size == 0 || size > MAX_RAW) {
		return false;
	}
	out.reserve(size + 8);
	out.push_back(PACKED_TYPE);
	out.push_back(uint8_t(size & 0xFF));
	out.push_back(uint8_t(size >> 8));
	Model model;
	Encoder encoder(out);
	int previous = 0;
	for (size_t i = 0; i < size; ++i) {
		const int context = previous >> 6;
		const int byte = raw[i];
		int node = 1;
		for (int k = 7; k >= 0; --k) {
			const int value = (byte >> k) & 1;
			encoder.bit(model.probability[context][node], value);
			model.learn(context, node, value);
			node = (node << 1) | value;
		}
		previous = byte;
	}
	encoder.finish();
	if (out.size() >= size) {
		out.clear();
		return false;
	}
	return true;
}

bool unpack(const uint8_t *packed, size_t size, std::vector<uint8_t> &out) {
	out.clear();
	if (size < PACKED_HEADER || packed[0] != PACKED_TYPE) {
		return false;
	}
	const size_t length = size_t(packed[1]) | (size_t(packed[2]) << 8);
	if (length == 0 || length > MAX_RAW) {
		return false;
	}
	out.reserve(length);
	Model model;
	Decoder decoder(packed + PACKED_HEADER, size - PACKED_HEADER);
	int previous = 0;
	for (size_t i = 0; i < length; ++i) {
		const int context = previous >> 6;
		int node = 1;
		for (int k = 0; k < 8; ++k) {
			const int value = decoder.bit(model.probability[context][node]);
			model.learn(context, node, value);
			node = (node << 1) | value;
		}
		if (decoder.overrun > MAX_OVERRUN) {
			out.clear();
			return false;
		}
		const int byte = node & 0xFF;
		out.push_back(uint8_t(byte));
		previous = byte;
	}
	return true;
}

} // namespace netpack
