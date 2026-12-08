<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the spawning system's running changelog. History leaves the code comments and lives
here, next to the code. Newest first. -->

# Spawning changelog

Spawning is this folder (`PawnSpawner`, `SpawnPoint`) and the `SpawnManager` GameMode module in `game_mode/`. Design: [docs/pawn/PAWN_SPEC.md](../../../docs/pawn/PAWN_SPEC.md) section 8.9. Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals. Each is marked `REFACTOR:` in the code. Sizes: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|


## 2026-12-08

- **`SpawnSetupQueue`: a new pawn's setup that can wait, spread over the ticks after its spawn** (perf round S1, spawn spikes). The `SpawnManager` owns one and runs it in `before_tick`: steps in order of deadline (the tick the pawn first thinks), entity number and the order they came, as many a tick as fit in its budget (`setup_budget_ms`, 1 ms), at least one a tick, and every step whose deadline has come. Only steps the simulation can't see go in, so how many fit in a tick (machine time) changes nothing; the deadline it can see is a tick number. Today it holds one step a pawn, the AI's C++ decider bridge (`AIManager.prepare_ahead`). A dedicated server already builds no visuals (`RunEnvironment.runs_visuals`: the toys, the sword and the animator skip their build headless), so there was nothing of that kind to move. The README's `max_spawns_per_tick` default said 8; it is 1 now (was 4).

## 2026-12-03

- **`PawnSpawner.GROUP`, `is_filled()`, `update_now()`**, for `MatchStarter`'s loading phase: every spawner is in the group, says when it has nothing to spawn, and spawns what's missing now, outside a tick, within the spawn manager's loading budget.

## 2026-12-02

- **Spawners refill once a tick, not once a frame** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md), so a frame running two ticks spawns as two frames of one would, and replays agree. A revived pawn counts towards `keep_alive` again, and its replacement is dropped if it hasn't come.

## 2026-12-01

- **One "is the ground loaded here" rule:** `TerrainGenerator.ground_loaded_around(terrains, position, margin)`, used by `PawnSpawner._ground_loaded` and `SignificanceManager`, which each had a copy.

## 2026-11-30

- **PawnSpawner spawns units** (step 10 of docs/pawn/UNITS_PROPOSAL.md): `spawn_list` (a `SpawnList`, picked by share for its nth spawn) and `faction` (its list when no `spawn_list`; its team). `pawn_type` still works.

## 2026-11-24

- **`max_spawns_per_tick` 1 → 8** (the owner's call: fill faster, still spread out; the internal build accepts the cost of bigger spawn frames).
- **One pawn a tick:** `PawnSpawner` spawns at most what `SpawnManager.spawns_left_this_tick()` allows (`max_spawns_per_tick`, 1 by default), shared by every spawner, so a wave is spread over ticks; `refill_now` fills up as fast as that allows.
- **Ticks at 60 a second** (the pawn redesign's build step 1, foundations (pawn spec 16.10)): `PawnSpawner.respawn_seconds` (5) and `body_seconds` (3) are now `respawn_ticks` (300) and `body_ticks` (180); the mass battle's hero spawners were converted (30 s → 1800). Body removal goes through `SpawnManager.after_ticks`, booked with the tick scheduler.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): the `PawnSpawner` and `SpawnPoint` class comments shortened (what it does, between ticks, moved to the README's "How it works"). `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup.

## 2026-11-16

- **No default pawn type** (the wider audit): `pawn_type` is empty by default (it was "goblin", a type only the samples register); empty, it spawns nothing and warns once.
- **Deaths through the AbilityManager** (pawn M3): a spawner listens to `pawn.ability_manager.died`.

## 2026-11-10

- **`PawnSpawner` and `SpawnPoint`** (pawn spec 8.9): a spawner keeps a number of pawns of one type alive, replacing the dead after a delay, around itself or at spawn points in a group; a spawn point is a spot with a team, a group and a scatter radius.
