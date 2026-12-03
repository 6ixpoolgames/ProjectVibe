<!-- Written by Claude (claude-opus-5-5), 2026-11-29: the entities system's running changelog. Newest first. Add an entry with every
change; code comments say what the code does now, this says how it got here and why. -->

# Entities changelog

The entities system is this folder: `EntityRegistry`, `SharedEntityTable` and `EntityTableGD`, with the C++ `EntityTable` in native/. Design: [docs/pawn/ENTITIES_PROPOSAL.md](../../../docs/pawn/ENTITIES_PROPOSAL.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-03

- **Begin play** (the owner's design, 2026-12-03: hold the tick driver at frame 0, load everything, then a "full ready" for everything before tick 1; Unreal's BeginPlay). An entity with `_begin_play()` gets it once in its life, after its `_ready`: at `begin_play()` for those joined in a loading phase (`wait_for_begin_play()`, both called by the tick driver), and right after its ready for one joining once play has begun, which is from the start when there's no loading phase. Once only, even if it leaves and joins again (moved in the tree); one joined before it's ready waits for its ready. `has_begun_play()`.

## 2026-11-29

- **Steps 9c to 9h** (the rest of docs/pawn/ENTITIES_PROPOSAL.md): `EntityTableGD` gains `add_typed_column` and tags columns (words per tag category, `set_tag_words`), as the C++ table does with `column_types.h`; `SharedEntityTable` adds the `owned_tags` column as it makes the table, and `push_tags` for `OwnedTags`, which works under any entity now (tags changelog). The rest of step 9 is in the pawn (facing, sleeping, linger), netcode (the `lingers` flag) and game_mode (`SignificanceManager`, `LoadLadder`) changelogs.
- **The entity registry and the entity table** (steps 9a and 9b of docs/pawn/ENTITIES_PROPOSAL.md, agreed with the owner: "the most forward facing version").
  - **`EntityRegistry` (new):** a static class with no autoload, the one join point. A pawn calls `join` in `_enter_tree` instead of reaching the pawn table, the crowd mover, the tick driver and AI activation itself, and a projectile joins too.
    - The entity table hears first. Then the subscribers hear in order: the tick driver, the crowd mover, AI activation (once the pawn is ready, which is why the pawn added it in `_ready` before), and the team counts (which watched the tree's `node_added` before).
    - Leaving goes in the reverse order.
    - A late subscriber hears about everything already joined, which replaces the crowd mover's and the team registry's scans of the tree.
  - **`SharedEntityTable` (was `SharedPawnTable`, in pawn/):** it makes the C++ `EntityTable` (was `PawnTable`) or its new GDScript twin, `EntityTableGD`.
    - Keys are entity numbers (`EntityNumber.of`), so C++ reads an entity's number from its slot. Memory's C++ writer stopped calling `entity_number()` through GDScript for each sight candidate.
    - Each row has a kind (pawn, projectile, other), and `dead` is a core column next to `team`.
    - Slots are fixed. A freed slot waits `reuse_delay` ticks, then is reused with its generation raised. The grid and the sensing job skip empty slots and other kinds, and break ties by key, not slot.
    - A pawn renamed after joining is re-keyed (`Pawn._notification`, `NOTIFICATION_PATH_RENAMED`). Its offline number is its path's hash, and pawns added under one name and renamed shared a number until this, which the decider's replay test caught.
  - **Tests:**
    - `entity_registry_selftest` (new).
    - `entity_table_selftest` (was `pawn_table_selftest`), with both twins, fixed slots and generations, kinds and dead, the grid against brute force with slots out of key order, 3000 random steps that must agree, and the cost of each twin.
