// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// column_types: the column types every table of facts shares (step 9c of docs/pawn/ENTITIES_PROPOSAL.md, "one column architecture"):
// the AI's fact tables (AIFactTable) and the entity table (EntityTable). In GDScript they're AIFactColumn.Type, in the same order, so
// a column is described the same way whichever table it's in. The state store adopts them in its own refactor.
#pragma once

#include <godot_cpp/variant/variant.hpp>

namespace godot {
namespace column_types {

// AIFactColumn.Type, in its order.
enum Type {
	NUMBER = 0, // a float
	TICKS = 1, // a tick, -1 for never
	POSITION = 2, // a Vector3
	FLAG = 3, // true or false, kept as 0 or 1
	TAGS = 4, // owned tags as bits, one word per tag category
	ENTITY = 5, // an entity number, -1 for none
};

inline const char *name_of(int type) {
	static const char *names[] = { "NUMBER", "TICKS", "POSITION", "FLAG", "TAGS", "ENTITY" };
	return type >= 0 && type <= ENTITY ? names[type] : "?";
}

// The Variant type a column of this type holds one value as (tags: a PackedInt64Array of words).
inline Variant::Type variant_type_of(int type) {
	switch (type) {
		case NUMBER:
			return Variant::FLOAT;
		case TICKS:
		case ENTITY:
			return Variant::INT;
		case POSITION:
			return Variant::VECTOR3;
		case FLAG:
			return Variant::BOOL;
		case TAGS:
			return Variant::PACKED_INT64_ARRAY;
	}
	return Variant::NIL;
}

} // namespace column_types
} // namespace godot
