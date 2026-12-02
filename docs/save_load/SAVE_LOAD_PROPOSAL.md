<!-- Written by Claude (claude-opus-5-5), 2026-11-30: a proposal for save and load; agreed, partly built (status below). -->

# Save and load: proposal

**Status:** agreed (the owner, 2026-11-30): every recommendation below, except that AI memory **is** saved (decision 2). Step 1 built 2026-12-01 (entities saved by identity, with their state: [save_load README](../../assets/scripts/save_load/README.md)); steps 2 to 5 to come (ROADMAP, to-do).

**Goal:** save a running game (offline, or on the server or host) and load it back so it carries on as if nothing happened. That covers checkpoints, autosaves and quitting mid-game. A player-hosted world must stay loadable long after any official service ends (netcode targets).

**The standard this borrows from:** Unreal's SaveGame (a save object written to a slot) and its actor serialization (each actor writes the properties flagged `SaveGame`). Here the state store already holds every entity's state by named column, so most of the work is choosing what's saved and writing it out.

## Today

- **Entity state:** each entity declares its state in its `TickStateComponent`: input, state and sync entries, with flags such as `pushed` and `recorded` and an encoding (`@angle_u16`). The state store records it every tick for rollback, snapshots and replays.
- **An entity's identity:** its type name, or its unit definition and faction by resource UID. The spawn packet already carries these, and a client builds the same pawn from them.
- **Abilities:** one pushed section per pawn (`AbilityManager.ability_records`). Loading it rebuilds granted abilities from their origin and switches off the rest. A rollback already does exactly this.
- **World systems** keep their own state:
  - `TerrainEditLog` saves itself to a file (`save_to_file`).
  - Spawners keep counts and tick deadlines.
  - `TeamRegistry` keeps the factions in play.
  - The tick scheduler keeps its bookings.
  - `TickDriver` keeps the tick.
  - Random numbers come from the tick and a seed (`DeterministicRandom`).
- **AI memory:** a fact table per pawn (C++ `AIFactTable`), kept only while the game runs: "no persistence" in the AI design decisions (2026-11-24) meant no carrying it across sessions, which saving now adds.
- **Replays** record every pawn every tick, but they're for playback, not for resuming.

## Proposal

### 1. What's saved

- **Entity state:** every rollback state entry, by default.
  - **Why by default:** it's already the simulation's truth, and a rollback can rebuild an entity from it.
  - **Leaving one out:** an entry can say `unsaved` (derived or cosmetic values), next to the flags it has now (`pushed`, `recorded`).
  - **Columns by name:** a save stores columns by name, not by index. A column added since the save gets its default; one removed is skipped.
- **Entity identity:**
  - **What's stored:** its entity id, type or definition and faction UIDs, and its owner policy.
  - **Owner policy:** players' pawns are saved without owners, and players take them back on joining.
- **World systems:** each joins through one small interface, a `SaveParticipant` with a stable name, `save_data() -> Dictionary` and `load_data(Dictionary)`. The first participants:
  - the terrain edit log
  - spawners: their counts and deadlines
  - `TeamRegistry`: the factions in play
  - the game mode's own rules: scores and phases
  - the tick scheduler's bookings (point 5 below)
  - `TickDriver`: the tick and the seed
- **The AI's mind** (the owner's call: a game saved and loaded over and over mustn't make the AI forget, the way Skyrim's AI loses its place after a reload):
  - each pawn's memory (its fact table: awareness, certainty, hostility, last known positions, labels such as "attacked me"), by entity id, which loading keeps the same
  - its state, target and running behaviour with its timers (tick deadlines), and its blackboard
  - **A setting:** on by default, for single-player and small co-op; a large server can switch it off for smaller, faster saves (the AI then senses afresh).
- **Not saved:**
  - visuals
  - anything a tick works out fresh: paths, scores, sensing schedules

### 2. The file

- **Header:**
  - a format version
  - the content hash, which is the same one the network handshake compares
  - the game's name and the save's name
  - the tick, the tick rate and the date
- **Sections:** world (each participant by name), then entities (identity, then saved columns by name).
- **Encoding:** values are written with `NetPackets.write_value`, which is already typed, versioned and checked against hostile input. The whole file is compressed with zstd, as replays are.
- **Debug export:** a JSON export for reading a save by eye.
- **Version changes:** a migration step per format version, so an old save still loads after a change.

### 3. When it saves

- **Timing:** a save can be asked for at any moment. It happens at the next tick boundary (`BEFORE_TICK` of tick + 1, the scheduled-ticks pattern), so every value comes from one tick.
- **Where:** on the authority only, offline or on the server or host.
- **Writing:** gathering the values is a copy of one frame of the store, done on the main thread (about 1 ms for 400 pawns, to be measured). Compressing and writing run on a writer thread, as the replay writer does, so the game doesn't stall on a slow disk.

### 4. How it loads

Between ticks, in this order:

1. **Clear:** remove every entity.
2. **Clock:** set the tick (`TickDriver.set_tick`) and the seed.
3. **World:** each participant loads its data.
4. **Entities:** spawn each entity from its identity, with its saved id (`NetworkSession` keeps ids, and its next id is restored too). Then write its saved columns into the store and load the row onto its nodes. That's the rollback load path the netcode already runs every correction, so there's one way to put state back.
5. **Re-gather:** systems that gather on spawn (the AI, the crowd mover) gather again.

**With clients connected:** clients stay connected.
- **Clearing:** every entity is removed on their machines (the same as culling).
- **Rebuilding:** relevancy introduces the loaded world again, paced 4 a tick, nearest first.
- **Possession:** players are offered back the pawns they had, through the possession coordinator.

### 5. Scheduled actions saved by name

- **The problem:** today a booking holds a `Callable`. A closure, such as a revoked ability's drop or a spawner's respawn, can't be written to a file.
- **The proposal:** bookings that must survive a save name an action and its arguments (`&"spawner.respawn", [spawner_path, count]`), from a registry of named actions.
- **The rest:** bookings that don't (a revoked ability's node kept 64 ticks for rollback) stay as closures and are dropped on load, which is right for them.
- **Standard:** this is how Unreal's latent actions and timers are usually made saveable.

### 6. Player profiles

- **What they are:** a player's own data (unlocks, settings, a character) kept apart from world saves, on each player's machine, as Unreal keeps per-user save slots.
- **For later:** a client could send its profile to the server on joining, which is the "clients may request game data" note. That's v1.

## Tests

- **Round trip:**
  1. Save the mass battle at tick T and load it.
  2. The store's frame checksum (`StateStore.frame_checksum`) at T matches the original's.
  3. Then run both forward 600 ticks; the determinism check names the first entity and column that differ.
- **Version tolerance:** a save made, then a column added and another removed, still loads.
- **Hostile files:** a cut-short or corrupt save is refused cleanly, with no crash (as replays are).
- **Networked:** a host with one client saves and loads, and the client ends up with the same world.

## Build order

1. The `unsaved` flag; the file format with its header, sections and checks; saving entities and loading them offline; the round-trip test.
2. `SaveParticipant` and the first participants (terrain, spawners, team registry, tick and seed).
2a. The AI's mind: each pawn's fact table, state, target, running behaviour and blackboard, with a round-trip test that a pawn hunting a foe before the save hunts the same foe after it.
3. Scheduled actions by name.
4. Loading with clients connected (through relevancy), and the networked test.
5. The writer thread, measured on the mass battle.

## Decisions for the owner

1. **Saved by default, or by choice?** *Recommended:* every rollback entry by default, with `unsaved` to leave one out. Forgetting to mark one breaks loads quietly; this way, forgetting costs a few bytes.
2. **AI memory?** *Decided: saved* (the owner, 2026-11-30), for single-player and small co-op, so reloading never makes the AI lose its place (Skyrim's AI after a reload is the example to avoid). A setting switches it off for large servers. The recommendation had been not to save it.
3. **Loading with clients connected?** *Recommended:* they stay connected, and relevancy re-introduces the loaded world. The alternative is disconnecting them and having them rejoin, which is simpler but rougher.
4. **Format?** *Recommended:* binary values (`NetPackets`) compressed with zstd, plus a JSON export for debugging.
5. **Player profiles?** *Recommended:* kept apart from world saves, and later (v1).
6. **Autosaves?** *Recommended:* the base provides `save(name)` and `load(name)`, and the game mode decides when (a checkpoint, a timer, on quitting).
