<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the spawning system's overview, beside its code. -->

# Spawning

Where pawns appear and how they're kept topped up: spawn points placed in a level, and spawners that replace pawns as they die.

**Status:** built, tier 0. Not yet: spawn waves and rules beyond "keep N alive" (those belong in a game's GameMode modules).

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and setting, generated from the code's doc comments (`python tools/docs/make_reference.py spawning`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, and the refactor candidates |

## The pieces

- **`SpawnPoint`**: a spot in a level with a `team`, a `group` and a `scatter_radius`, like Unreal's PlayerStart. It spawns nothing itself.
- **`PawnSpawner`**: keeps `keep_alive` pawns of one `pawn_type` alive, on the server or offline, replacing each that dies after `respawn_ticks`.
- **`SpawnManager`** (`game_mode/`): the GameMode module both go through; it picks points and brings players back after dying.
- **`SpawnSetupQueue`**: the part of a new pawn's setup that can wait, done over the ticks after its spawn; the spawn manager owns one.

## How to use it

**Keep a group of enemies alive.** Put a `PawnSpawner` in the level, set `pawn_type` (a type registered with `NetworkSession.register_type`) and `keep_alive`. Pawns appear around it, or at spawn points if you set `spawn_group`.

**Place where players start.** Put `SpawnPoint`s on the floor, turned the way pawns should face, with a `team` (-1 for anyone).

## How it works

- **PawnSpawner** fills up to `keep_alive` as soon as it's switched on, and after that whenever it has fewer living pawns and no replacement is waiting. A pawn of its own that dies has its body removed after `body_ticks` and a replacement due `respawn_ticks` after the death (ticks at 60 a second); spawners share the spawn manager's `max_spawns_per_tick` (1), so a big wave is spread over ticks; the replacement is a fresh pawn, so its AI starts with no memory of the fight. A pawn removed another way counts as a death with no body to remove. `total_limit` above 0 stops it after that many in all. With `only_where_loaded` on it waits while the ground around it isn't loaded (the `SignificanceManager` rule; no terrain counts as loaded). All delays count ticks.
- **Spawning without a spike.** A unit costs about 4 ms to spawn at the mass battle's size, mostly its abilities (built and set up for rollback), which the simulation needs from its first tick. Two things keep that from piling up in one tick: spawners spawn at most `max_spawns_per_tick` a tick (1), and what can wait is queued: a pawn spawned in play doesn't think until `setup_window_ticks` (2) after the next tick, and its AI's C++ decider bridge (about 0.65 ms: its brain's description and key) is built in between by the `SpawnSetupQueue`, within `setup_budget_ms` (1 ms) a tick, at least one step a tick, and on its deadline whatever is left. The deadline is a tick number, so every run waits the same; only steps the simulation can't see go in the queue, so how many fit in a tick (which depends on the machine) changes nothing. A dedicated server builds no visuals in the first place (`RunEnvironment.runs_visuals`). Pawns spawned in a loading phase, restored from a save or spawned without the spawn manager don't wait.
- **Where pawns appear.** With `spawn_group` empty, within `scatter_radius` of the spawner facing its way; with a group, at `SpawnPoint`s in it that accept the pawn's team. A request with no group may use any point its team may use. How a point is chosen: the game_mode README.

## Tests

No tests of its own; `game_mode/tests/spawn_manager_selftest` covers spawn points and spawners, and the arena samples' tests use spawners.
