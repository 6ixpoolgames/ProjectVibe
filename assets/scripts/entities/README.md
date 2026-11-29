# Entities

Anything that matters to gameplay is an **entity**: a pawn, a projectile, a crate a game adds. It joins once, has one number, and the systems that care about it find it in one table. Design: [docs/pawn/ENTITIES_PROPOSAL.md](../../../docs/pawn/ENTITIES_PROPOSAL.md) (pawn spec 16.10, step 9). History: [CHANGELOG.md](CHANGELOG.md). Every class and function: [REFERENCE.md](REFERENCE.md).

## The parts

| Class | What it does |
|---|---|
| `EntityRegistry` | The one join point. An entity calls `join` as it enters the tree and `leave` as it exits. The entity table hears first, then each subscriber by its order; leaving goes in the reverse order |
| `SharedEntityTable` | Makes the one shared table (C++ `EntityTable` with the library, else the twin `EntityTableGD`) and the grid of pawns built on it (`AIPawnGrid`) |
| `EntityTableGD` | The GDScript twin of the C++ `EntityTable`: the same functions and rules |

## Joining

```gdscript
func _enter_tree() -> void:
    EntityRegistry.join(self)

func _exit_tree() -> void:
    EntityRegistry.leave(self)
```

Pawns and projectiles do this already. A game's own entity (a door, a dropped item) does the same and gets a row, kind `OTHER`.

**Subscribers**, in order (`EntityRegistry.Order`):

1. the tick driver, which registers pawns as tick participants;
2. the crowd mover, for its members;
3. AI activation, once the pawn is ready;
4. the team counts.

A subscriber is any object with `entity_joined(entity)` and `entity_left(entity)`. It may ask for pawns only, and to hear of an entity only once it's ready. One that subscribes late hears at once about every entity already joined.

## The entity table

- **A row per entity,** keyed by its entity number (`EntityNumber.of`). A pawn renamed offline, whose number is its path's hash, is re-keyed.
- **Core columns:** key, kind (`PAWN`, `PROJECTILE`, `OTHER`), position, team and dead, read once a tick at the first `refresh(tick)`. Optional columns (velocity, yaw, grounded, detectability, a game's own) are off until required or enabled. Pushed ones change only through `set_value`.
- **Fixed slots.** A slot never moves. A freed slot waits `reuse_delay` ticks (64, the rollback history's depth), then is reused with its generation raised, so a `(slot, generation)` reference knows when its entity is gone. Readers skip empty slots, and break ties by key, never by slot.
- **Twins.** `entity_table_selftest` runs every rule on both twins, and a long run of random changes that must agree.
- **Cost, on the owner's machine:** a refresh costs 0.22 µs per entity in C++ and 1.9 µs in GDScript; joining costs 0.9 µs in C++ and 4 µs in GDScript.
- **The grid** (`AIPawnGrid`, C++ only) holds live pawns only. Without the C++ table, sensing and hits fall back to physics queries.

## Tests

- `entity_registry_selftest`
- `entity_table_selftest`
