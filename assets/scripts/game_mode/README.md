<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the game mode's overview, beside its code. -->

# Game mode

The game's rules, in small optional pieces: who spawns where, who controls which pawn, which pawns run and how often, and what every pawn starts with. A game keeps, swaps or drops each piece on its own.

**Status:** built, tier 0. Not yet: telling the server who is spectating, simulating switched-off AI some cheaper way, and a game-level respawn queue or scoreboard.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview: what's here and how to use it |
| [REFERENCE.md](REFERENCE.md) | Every class, setting and function, generated from the code's doc comments (`python tools/docs/make_reference.py game_mode`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first, and the refactor candidates |
| [PAWN_SPEC.md](../../../docs/pawn/PAWN_SPEC.md) section 11, [PLAYER_AND_CAMERA.md](../../../docs/pawn/PLAYER_AND_CAMERA.md) section 5 | The design: the pawn initializer, possession and the game mode |

## The pieces

```
 GameMode (autoload, singletons/GameMode.gd)
   │  starts the modules listed in the project setting project_base/game_mode/modules
   ├─ PawnInitializer ────── every pawn's default parts (resources/pawn_defaults.tres)
   ├─ PossessionCoordinator ─ the PlayerController; who controls which pawn; spectating
   ├─ SignificanceManager ── freezes AI where the ground isn't loaded; each pawn's tick step
   ├─ SpawnManager ───────── pawns in at SpawnPoints; players back after dying
   ├─ TeamRegistry ───────── how many pawns on each team
   ├─ MatchStarter ───────── a game's loading phase: holds the ticks, builds the world, counts down, begins play (added by the game)
   ├─ OverloadGuard ──────── holds the game for a moment when the server can't keep up (added by the game)
   └─ modules from other folders: replay/ReplayRecorder, movement/CrowdMover, diagnostics/DiagnosticsManager
```

- **`GameMode`** (the autoload, in `singletons/`) holds the modules and does almost nothing itself. Each module is reached by name (`GameMode.spawn_manager`), or null when the game leaves it out, so check first.
- **`GameModeModule`** is the base every module extends: `_on_module_added`, `_on_module_removed`, and `get_match_options` for the settings a start menu may offer.
- **`PawnInitializer`**: a `Pawn` calls it from `_enter_tree`, and it adds each default part the pawn's scene doesn't already have, in the same order on every machine. It also hands out the game's default AI brain.
- **`PossessionCoordinator`**: a player possesses and lets go of pawns through it; in multiplayer the server decides. The pawn's `ControllerManager` hears about it, and its AI takes over when no player has it.
- **`SignificanceManager`**: watches every pawn, freezes AI pawns (`Pawn.set_frozen`) where the chunks around them aren't built, and sets how often the rest run (`Pawn.tick_step`) by distance from the viewers and `TickDriver.load_step`.
- **`SpawnManager`**: spawns through `NetworkSession`, picks a free spot at a `SpawnPoint` for the pawn's team, and brings players back. Works with `spawning/PawnSpawner`.
- **`TeamRegistry`**: counts pawns per team, so AI sensing can skip looking when there's nobody on another team.
- **`MatchStarter`**: not started by default; a game adds it for a loading phase (the mass battle sample does, offline). `start_match()` holds the tick driver, lands the ground under every entity and spawner and around the streaming sources, fills the spawners a few pawns a frame, waits for every entity to be ready, counts down, then begins play: every entity's `_begin_play()` (Unreal's BeginPlay; `EntityRegistry`) and ticks from the next frame. A loading screen listens to `state_changed` and `countdown_changed`. Spawning, streaming and building cost nothing in play this way, and the start is the same on every run (the determinism check covers it). Online it's a loading barrier: the server's clients are held with it, told of the entities meanwhile, and it waits until they've built them (or `client_wait_seconds`); a client calls `follow_server()` so its loading screen mirrors the server's.
- **`OverloadGuard`**: not started by default; a game adds it. When the game has run below half speed for 2 s (`TickDriver.sim_speed`, the catch-up budget's slowdown), it holds the ticks for a moment so work outside ticks can finish, then, on a server, while clients are still building what they were sent; its clients are held with it. `hold_changed` gives the reason for an indicator ("server busy", "waiting for players"). It won't hold again for 10 s, so a game that's simply too heavy stays slow rather than stopping over and over.

## How to use it

**Choose a game's modules.** Set the project setting `project_base/game_mode/modules` to the list of module scripts (and `.release` for release builds). An empty list runs none, and the game still runs.

**Change what every pawn starts with.** Edit `resources/pawn_defaults.tres`: its parts list, the default AI brain, and how far a player's pawn loads the world. To override one part on one pawn, put a part with the same name in its scene; to skip some, list them in `Pawn.skip_default_parts`. A part's components are filled in the same way: a pawn with its own `AIManager` holding only an `AIBehaviourManager` gets the default sensing, memory and the rest, and `skip_default_parts` can name a component (`AIMemory`).

**Spawn a pawn, or a player.** On the server or offline:
```gdscript
GameMode.spawn_manager.spawn("goblin", &"red_base")   # at a SpawnPoint in that group
GameMode.spawn_manager.spawn_player(peer)             # possessed for that player, back after dying
```
Place `SpawnPoint` nodes in the level; a point says which teams and group it serves.

**Let a player take a pawn.** `GameMode.possession_coordinator.possess(pawn)`; `release()` lets go and the pawn's AI takes over. `spectate()` flies the free camera instead.

**Write a game's own rule.** Extend `GameModeModule`, add the script to the modules setting (or call `GameMode.add_module`), and find it with `GameMode.get_module(MyScript)`.

## Settings worth knowing

| Setting | Where | Default | What it does |
|---|---|---|---|
| `project_base/game_mode/modules` | project setting | the base's modules | Which modules start with the game |
| `edge_margin` | `SignificanceManager` | 2 m | How close an AI pawn may get to unbuilt ground before it's frozen |
| `full_rate_within_chunks` | `SignificanceManager` | 2 | Chunks from a viewer within which AI runs every tick |
| `every_4th_tick_beyond_chunks` | `SignificanceManager` | 4 | Beyond this, AI runs every 4th tick; between, every 2nd |
| `ai_interval_at_step_2_ticks`, `ai_interval_at_step_4_ticks` | `SignificanceManager` | 0 (off) | While an AI pawn runs every 2nd (4th) tick, its sensing passes, refreshes and regular decisions come at most this often, in ticks at 60 a second (`AIManager.interval_floor_ticks`); each keeps its own interval when that's longer |
| `distant_beyond_chunks`, `distant_ai_interval_ticks` | `SignificanceManager` | 8, 0 (off) | Beyond this many chunks of the nearest viewer, a pawn's sensing and decisions come at most every `distant_ai_interval_ticks` |
| `respawn_players` | `SpawnManager` | on | Players' pawns come back after dying |
| `player_respawn_ticks` | `SpawnManager` | 180 (3 s) | How long a player's pawn stays dead, in ticks at 60 a second |
| `max_spawns_per_tick` | `SpawnManager` | 1 | The most pawns spawners may spawn in one tick; the rest wait for the next ticks. 0: no limit |
| `setup_window_ticks` | `SpawnManager` | 2 | Ticks a pawn spawned in play waits before its AI first thinks, while the setup that can wait is done (`SpawnSetupQueue`). 0: no wait |
| `setup_budget_ms` | `SpawnManager` | 1 ms | How long that setup may take a tick; at least one step a tick, and all of a pawn's by its deadline |
| `clearance_radius` | `SpawnManager` | 0.6 m | How far another pawn must be for a spot to count as free |
| `replacements` | `pawn_defaults.tres` | none | Scenes that replace a part or component of the same name for every pawn, such as an AI brain (an AIBehaviourManager scene in place of the AIManager's empty one). A unit's `PawnDefinition` can replace them again |

## How it works

- **How a spawn point is chosen** (`SpawnManager`): every enabled `SpawnPoint` that accepts the pawn's team and the group asked for, in an order shuffled with `DeterministicRandom` (so it's repeatable). On each point it tries up to `tries_per_point` spots inside the point's `scatter_radius` and the first free one wins: no pawn body within `clearance_radius` of where the new one's middle would be, and no spot handed out in the last `claim_ticks` ticks within twice that (physics only sees a pawn after its next step, so two pawns spawned in one tick would otherwise land inside each other). If every spot is taken it uses a spot on the first point anyway; with no point at all it warns and nothing spawns.
- **Player respawn.** A pawn from `spawn_player` that dies comes back after `player_respawn_ticks` with full Health. It's the same pawn, so its player keeps it. With `player_respawn_at_spawn_point` on it moves to a point for its team first; on a client the move shows as a quick slide (the correction smoothing). Delays (`after_ticks`) are booked with the tick scheduler and run just before the tick they're due on, so pausing the tick driver pauses them.
- **SignificanceManager** is a first pass for tier 0, meant to be replaced or added to: a game that needs AI simulated out of sight (ecology, migration, faction wars) can listen to `ai_deactivated` and `ai_activated` and simulate those pawns more cheaply. Distance for the tick step is counted in whole chunk rings around the viewer's chunk (0 its own, 1 the eight around it), so two pawns fighting side by side never run at different rates; a ring counts as within a setting when it's below it. Odd cases (`tests/game_mode_selftest.gd`): no terrain keeps every pawn on; on a client it does nothing; a freed pawn is dropped; removing the module puts every pawn back on at every tick.
- **PawnInitializer** adds to the pawn from the pawn's own `_enter_tree` because Godot doesn't let a child add to its parent while the scene is starting up. It skips empty slots, warns and adds nothing with no or a wrong defaults file, and adds nothing twice when a pawn re-enters the tree.
- **PossessionCoordinator.** The spectator is a `FreeFlyCamera`, not a `Pawn`, because nearly the whole game looks for `Pawn` (abilities, AI, teams, kill floor, replays, spawning) and a spectator should be in none of it. Like Unreal's it's local: telling the server (for a respawn queue or scoreboard) waits until something needs it. A dedicated server has no player, so it never spectates. Odd cases (`pawn/tests/possession_selftest.gd`, `net_pawn_selftest.gd`): a pawn that isn't possessable, has no ControllerManager, is held by someone else or is freed is refused (the `refused` signal); a possessed pawn that's removed leaves the player with none; a leaving player lets go and the pawn stays; a broken client request is ignored.

## Tests

`game_mode/tests/`: `game_mode_selftest` (loading modules, odd settings, match options, the AI switch-off), `pawn_initializer_selftest`, `spawn_manager_selftest`, `team_registry_selftest`, `match_starter_selftest` (the loading phase, on the mass battle), `overload_guard_selftest`. Possession is checked in `pawn/tests/possession_selftest` and, over real connections, `net_pawn_selftest`; tick steps in `pawn/tests/tick_step_selftest`. Run them with `bash tools/run_tests.sh <name>`.
