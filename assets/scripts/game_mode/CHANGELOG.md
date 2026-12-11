<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the game mode's running changelog (the owner's call: history leaves the code
comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code does now,
this says how it got here and why. -->

# Game mode changelog

The game mode is this folder (`GameModeModule`, `PawnInitializer`, `PossessionCoordinator`, `AIActivationManager`, `SpawnManager`, `TeamRegistry`) and the `GameMode` autoload that holds them (`singletons/GameMode.gd`). Modules from other folders (`replay/ReplayRecorder`, `movement/CrowdMover`, `diagnostics/DiagnosticsManager`) keep their own history. Design: [PAWN_SPEC.md](../../../docs/pawn/PAWN_SPEC.md) section 11 and [PLAYER_AND_CAMERA.md](../../../docs/pawn/PLAYER_AND_CAMERA.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| Modules name themselves on GameMode | the module lines (`spawn_manager`, `crowd_mover`...) in `singletons/GameMode.gd` | The autoload names every base module, from three folders, so adding one to the base means editing the autoload. Modules registering their own name, with `get_module` for the rest, would keep the autoload universal | M |


## 2026-12-08

- **Spawn spikes: a unit's spawn measured, one spawn a tick, and the AI's setup moved out of the spawn** (perf round S1). Mass battle, size 45, load step 4: a unit cost about 4 ms to spawn and spawners put up to 4 in one tick, so a tick with a spawn averaged 15.7 ms against 10.6 without, and the worst reached 29-34 ms (two or three spawns). Where the 4 ms go (detailed scopes, µs a spawn): `netcode.spawn.unit.build` 750 (instancing the body 690), `netcode.spawn.unit.enter_tree` 3220: the abilities 1810 (`pawn.setup.abilities.grant` 65, `.collect` 1550, `.rollback` 195; inside collect, 15 abilities: their steps made 325 and their timelines built 360, settings 215, rollback records 190, effects 85), the AI's parts 455 (`pawn.setup.ai`; the behaviour manager 180), the pawn initializer's parts 420, joining the registry 55, the samples' `entity_spawned` listeners 140, the rest (TickState, entity, status) about 300. The spawns happen in `after_tick` (PawnSpawner), and a new pawn's first thought, with its C++ decider bridge (`ai.bridge.*`: describe 470, key 105, brain 16, row and states 55), came on a later tick, not the spawn tick.
  - What stays in the spawn tick: everything the simulation or netcode reads from the pawn's first tick: the body, its transform, team and collision, the entity and its registration, its parts, its abilities (hits can arrive on its next tick, and the ability section is its rollback rows) and the state store rows. What moved: the C++ decider bridge, built by the `SpawnSetupQueue` (above) before the pawn's first thought. `setup_window_ticks` (2, ticks at 60 a second): a pawn spawned in play waits that long after the next tick before its AI first thinks (`AIManager.wait_to_think`), and its first step catches up a sensing pass or decision that fell due meanwhile, so it doesn't stand idle longer than the wait. 0 waits for nothing (the old behaviour). Not for pawns spawned in a loading phase (they start as play begins, as before), restored from a save, or spawned without the spawn manager.
  - `max_spawns_per_tick` 4 -> 1: with a spawn at about 4 ms, two in a tick put a busy 60 Hz tick over budget; one a tick is still 60 a second, and the loading phase keeps its own 4 a frame.
  - Measured back to back (3 runs each, the old dials `--spawn-setup-window=0 --max-spawns-per-tick=4` against the new defaults): average tick 11.17 -> 11.13 ms, worst tick 30.8 -> 23.1, 99th percentile 20.1 -> 18.3, a spawn tick 15.7 -> 14.8 (worst 29.2 -> 22.0), the other ticks 10.55 -> 10.43; the bridge now costs 0.69 ms in a `before_tick` of its own (`spawning.setup`). The new worst tick is a spawn on a tick when many pawns ran their AI and the replay recorded a lot (`replay.record` 4.6 ms there).
  - Same results where the dials are the old ones: a 2400-tick mass battle recorded with the old code and with the new code at `setup_window_ticks` 0 and `max_spawns_per_tick` 4 gave identical replays. With the new defaults the battle plays differently from the first spawn in play on (new pawns appear a tick apart and think two ticks later), the same on every run (the determinism check passed).
- **SignificanceManager's per-pawn check reads a Pawn's members directly** (simulation round 9): `ai.activation` was 0.24 ms a tick at size 45 (a sixth of the pawns checked each tick, ~9 us each, ~3.7 of it the ground check). A Pawn's `tick_step`, `ai` and controller manager are read as members rather than by name (`in`, `get`), and whether it has a player is asked once, not twice (`_step_for`, `_interval_floor_for`); other nodes keep the old path. 0.24 -> 0.22 ms. The same steps and AI intervals: a 2400-tick mass battle recorded before and after gave identical replays. Left: the ground check (TerrainGenerator.ground_loaded_around); a yes kept per pawn could outlive a chunk being built again, so it is asked each time.

## 2026-12-05

- **SignificanceManager: `spread_over_ticks` is in ticks at 60 a second (C6)**, converted to the tick rate when the checks are spread.

- **AI intervals on the `SignificanceManager`** (simulation profiling, Phase B): `ai_interval_at_step_2_ticks`, `ai_interval_at_step_4_ticks`, and `distant_beyond_chunks` (8) with `distant_ai_interval_ticks`, in ticks at 60 a second, set each AI's `interval_floor_ticks` as its step is set: its sensing passes, refreshes and regular decisions come at most that often. Why: profiling showed a pawn running every 4th tick still senses and decides as often per second as one running every tick (those are deadlines, caught up on each run), so the load ladder's step 4 saved only about 30% of the AI. All 0 by default (today's behaviour). Measured, mass battle size 45, load step 4 forced, `--light`, `--ai-intervals=10,20`: 11.88 -> 10.24 ms a tick (input 5.68 -> 4.13), deaths in the fight about the same. `step_for` is unchanged; `interval_floor_for(pawn)` is new.

## 2026-12-03

- **New `OverloadGuard`** (the owner's idea: a brief server-wide freeze with an indicator, to let the server catch up): a module a game adds. When `TickDriver.sim_speed` stays below `hold_below_speed` (0.5) for `slow_seconds` (2), it holds the ticks (`TickDriver.hold`) for at least `min_hold_seconds` (1), so work outside ticks (spawns to build, chunks, worker jobs) finishes; on a server it then keeps holding while clients still build what they were sent (`peers_loaded`), up to `max_hold_seconds` (5). Reasons `BUSY` and `WAITING_FOR_PLAYERS`, sent to clients as `MATCH_STATE` statuses; `hold_changed` for the indicator, and `follow_server()` on a client. No hold within `cooldown_seconds` (10) of the last, so a game that's simply too heavy isn't stopped over and over: it stays slow. Server only by default (`offline_too`). The mass battle adds it online, with a line at the top of the screen. New `overload_guard_selftest`.
- `MatchStarter` takes only `BEGUN` as the end of a match start, so a hold's statuses don't end one.
- **`MatchStarter` online (the loading barrier)**: on a server every state change goes to the clients (`NetworkSession.send_match_state`), and loading also waits until every client has built what it was told of (`peers_loaded`), or `client_wait_seconds` (30) after the world was built here, then warns and counts down without them. A client calls `follow_server()` instead of `start_match()`: its starter mirrors the server's states and countdown for its loading screen; the session holds and begins its ticks. The arena samples host and join through it when `starts_with_loading` is on (the mass battle).
- **New `MatchStarter`** (the owner's design, 2026-12-03: hold the tick driver at frame 0, load everything, then a "full ready" for everything before tick 1; Unreal's BeginPlay): a module a game adds for a loading phase. `start_match()` holds the ticks (`TickDriver.wait_to_begin_play`), then a frame at a time lands the ground under every entity and spawner and around the streaming sources (`ChunkStreamer.land_wanted_now`), fills the spawners once the ground is in, waits for every entity to be ready, counts down `countdown_seconds` of real time with the world still held, and begins play. States `WAITING_TO_START`, `LOADING`, `COUNTDOWN`, `IN_PROGRESS` (Unreal's match states); `state_changed` and `countdown_changed` for a loading screen. A spawner that stops making progress for `stall_frames` is warned about and left to fill on ticks; removing the module mid-load begins play. Nav still lands on ticks. Offline first; the network side followed the same day (above). New `match_starter_selftest` on the mass battle: no tick while held, spawners filled, every pawn begun, ground under every pawn.
- **`SpawnManager.max_spawns_per_loading_frame`** (4): in a loading phase the tick stands still, so the spawn budget counts frames instead; claims on spots handed out stay until play begins, so the free-spot checks don't depend on how many physics steps ran between loading frames.

## 2026-12-02

- **Review fixes** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md).
  - **Team attitude table:** it's rebuilt in a fixed order (factions by file, name and team) whenever one comes into play, so server and clients agree whatever order factions arrived in. It's emptied when the module starts and when the scene changes (a new match).
  - **SignificanceManager:** its loops over pawns are untyped, so a freed pawn reaches the checks.
  - **SpawnManager:** the team cache is keyed by the body scene (code-made definitions have no path), and the spawn height comes from the terrain the point is on.

## 2026-12-01

- **Small refactors, game mode batch.** `GameMode.DEFAULT_MODULES` lists `DiagnosticsManager` too, so it matches the project's modules setting again, and `game_mode_selftest` checks the two stay alike. `SpawnManager._is_free` makes its sphere query once and reuses it, so a wave of spawns allocates nothing.

## 2026-11-30

- **Spawners spawn at most 4 pawns a tick** (`SpawnManager.max_spawns_per_tick`, was 8): a pawn costs about 3 ms, so 8 in a tick was about 26 ms, over a 60 Hz tick; clients build them at the same pace (`NetworkSession.max_introductions_per_tick`).
- **Units** (step 10 of docs/pawn/UNITS_PROPOSAL.md): `SpawnManager.spawn_unit(definition, faction, group, place)` and `spawn_unit_near`. `PawnInitializer`: for each part and component, the pawn scene's own node, else its definition's replacement, else the defaults' (`PawnDefaultsRes.replacements`, which replaces `ai_brain`), else the default; the definition's `leave_out` skipped. `TeamRegistry.bring_into_play(faction)` puts a faction's dispositions in the table the first time one of its pawns spawns.

## 2026-11-29

- **`SignificanceManager` (was `AIActivationManager`)** and **`LoadLadder` (new)**. The refactor row "split the tick-step rule out of `AIActivationManager`" is closed: the module's two jobs, switching pawns off and choosing their step, are what a significance manager does, so the rename answers it, and the load ladder joined them (9f, step 9 of docs/pawn/ENTITIES_PROPOSAL.md). The module keeps the switch-off where the ground isn't loaded and the steps by distance, and now owns the load ladder's rule too, as a designer resource (`load_ladder`, the base's numbers when empty), moved unchanged from `TickDriver`. GameMode's `ai_activation_manager` is `significance_manager`; the module's path changed in `project.godot`. It hears of pawns through `EntityRegistry`, once each is ready (9a), as `TeamRegistry` does as they join, instead of watching the tree.
- **`TeamRegistry` sends the team attitude table to C++** (`AIMemoryWriter.set_team_attitudes`, on every `set_attitude` and `reset_attitudes`), with the same 32-bit numbers its `Vector2` entries hold, for memory's C++ half and sight's foe check (step 8j of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md).
- **The team attitude table** (step 8h of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md): `TeamRegistry.set_attitude(team, other, floor, cap)`, `hostility_floor`, `hostility_cap`, `is_friendly`, `is_hostile`, `reset_attitudes` and `attitude_version`, static, so they work without the module; `TeamRegistry.attitudes`, a list of `TeamAttitude` resources (new), fills it when the module starts. Without an entry, the same team is friendly (0, 0) and other teams hostile (1, 1), as before.

## 2026-11-25

- **No `NavigationManager` in the defaults** (pawn spec 16.10 step 5c): the defaults list is 6 parts. Paths are followed by whoever walks the pawn (`navigation/PathFollower`).

- **A part's components are filled in too** (pawn spec 16.10 step 5b). `PawnInitializer` treats the children a default part's scene instances from scenes of their own as that part's components: a pawn's own part gets each one it lacks, by name (`_add_missing_components`), and a part made from its default scene loses the ones `skip_default_parts` names (`_trim_components`). The game's `ai_brain` goes in place of the part or component of its name, now the AIManager's `AIBehaviourManager`. `components_of(scene)` reads them without making the scene, once per scene. The defaults list went from 12 parts to 7: one `AIManager` holds the AI. Test: `pawn_initializer_selftest`.


## 2026-11-24

- **`max_spawns_per_tick` 1 → 8** (the owner's call: fill faster, still spread out; the internal build accepts the cost of bigger spawn frames).
- **Spawns spread over ticks** (the owner's request, to cut load spikes): `SpawnManager.max_spawns_per_tick` (1; 0 for no limit) caps what spawners spawn in one tick, and `spawns_left_this_tick()` tells them what's left; players' pawns are never held back. Each spawn is timed as `spawning.spawn`. *Why:* the mass battle's replays showed a spawn costs about 12 ms, and a frame with three replacements took 42-44 ms of physics. *Measured* (windowed, `--size=25`, 150 s, from the replays' diagnostics): frames over 45 ms that were mostly physics went from 17 to 3, and over 30 ms from 140 to 55; frames with a spawn in them still average about 16 ms of physics against 7 without, as one spawn is still about 12 ms.
- **Delays on the tick scheduler, rolls from `DeterministicRandom`** (the pawn redesign's build step 1, foundations (pawn spec 16.10)): `SpawnManager.after_seconds(seconds, callable)` is now `after_ticks(ticks, callable)` (ticks at 60 a second), booked with `TickDriver.scheduler`, which runs it just before its tick instead of after the frame's tick loop; its own list is gone. `player_respawn_seconds` (3) is now `player_respawn_ticks` (180). Spawn-spot rolls use `DeterministicRandom` with a roll count instead of a seeded generator. `GameMode.match_seed` sets the match's random seed.

## 2026-11-23

- **`AIActivationManager` runs on ticks:** its checks run from `TickDriver.before_tick` (skipped while resimulating) instead of once a physics frame, so which pawns are frozen depends on ticks, not frame timing; a chunk being removed checks its pawns at once, before the chunk's ground goes. `spread_over_frames` and `max_checks_per_frame` are now `spread_over_ticks` and `max_checks_per_tick` (no saved scene set them). Without a tick driver it still runs per frame.
- **`SpawnManager` lands a spawn's chunk through the streamer** (`ChunkStreamer.land_now`), so a spawn no longer builds terrain outside the landing schedule (state store spec 13.12).

## 2026-11-20

- **SpawnManager**: a respawn moves the pawn with `Pawn.teleport`, so its Visual doesn't glide from where it died and the crowd and the move check know.

## 2026-11-19

- **`AIActivationManager` reads the pawn's streaming source:** `Pawn.is_keeping_world_loaded()` for leaving a pawn on, and `PawnStreamingSource.pawn` for players' positions in the sources' group.

- **The PawnInitializer gives each pawn the game's crowd mover** as its `mover`, if it has none, before filling in default parts (and even when a pawn takes no default parts).

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): class comments of `AIActivationManager`, `PawnInitializer`, `PossessionCoordinator`, `SpawnManager` and `TeamRegistry` shortened (spawn-point choice, respawn, the chunk-ring rule, the spectator's reasoning and the odd cases moved to the README's "How it works"); `SpawnManager`'s "see the class description" pointers now point to the README. History kept here: `AIActivationManager` was a first pass chosen for tier 0 (and the tick step the owner's call); `SpawnManager` follows Unreal's GameMode (the owner's call); team counts in a GameMode module rather than the pawn (the owner's call); the spectator as its own kind of thing (the owner's call). `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **Tick steps in whole chunks** (the C++ bundle, stage 3; roadmap: "in whole chunks"). `AIActivationManager` measures a pawn's distance from the nearest viewer in rings of chunks, not metres, so every pawn in one chunk runs at the same rate and two pawns fighting side by side never differ.
- **`possessable` is the ControllerManager's** (the wider audit). `PossessionCoordinator` reads it there; it was on `Pawn`.
- `SpawnManager`'s unused `_spawn_count` went (rolls use `_roll_count`).
- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup. Stale comments fixed: `PawnInitializer` listed the parts of 2026-11-07 (ControllerManager, StatManager, AbilityManager with Walk, Sprint and Jump), now the whole list; `PossessionCoordinator` said "an AI controller will ask here too" and that letting go was "the controller manager's job when it's built" (the AI never asks; the ControllerManager hands over); `AIActivationManager` said a pawn calls `add_pawn` "when it's an AI pawn" (every pawn does, in `_ready`); `SpawnManager._next_rng` said the spawn count was the key (it's the roll count); `GameMode`'s module list left out `CrowdMover`.

## 2026-11-16

- **`TeamRegistry`** (pawn M1, the owner's call: team counts are a GameMode module's job, not the pawn's). It replaced a shared counter on `Pawn` (`count_pawns_not_on_team`). The wider audit gave pawns their own group, `Pawn.GROUP`, which it counts from.
- **Every pawn watched by `AIActivationManager`** (pawn M2). A pawn that keeps the world loaded is left running, checked each time, so nothing has to tell the module when that changes; a possession is checked at once. `set_simulation_active(active)` became `set_frozen(frozen)` (pawn M1). Pawn M3 and M4 moved `died`, `revive` and `possession_changed` to the AbilityManager and ControllerManager, and the modules followed.
- **Tick steps** (pawn spec 8.21, scaling spec 7.1, the owner's call). `AIActivationManager` sets each AI pawn's `tick_step`: every tick near a viewer, every 2nd or 4th further off, and at least `TickDriver.load_step`. A player's pawn always runs every tick. `get_step_counts()` for diagnostics; its work is timed with `PerfScopes` (diagnostics v0).
- **Match options** (the owner's request, proving out the GameMode's modularity). `GameModeModule.get_match_options()` names settings a start menu may offer; `AIActivationManager` and `SpawnManager` name theirs.
- **Spectating** (the owner's call). `PossessionCoordinator.spectate()`, `stop_spectating()`, `is_spectating()`: the spectator is a `FreeFlyCamera`, not a Pawn, and it's local to this machine.
- **A default AI brain.** `PawnDefaultsRes.ai_brain` goes in place of the plain `AIBehaviourManager` on any pawn without one. From the audit: its name is read once per pawn, not per part, and a brain whose root matches no part warns once.
- **`CrowdMover`** (pawn spec 8.22) joins the default modules.
- **Wider audit fixes.** `PossessionCoordinator` refuses a pawn with no ControllerManager before changing anything (it used to change the pawn's owner, then stop on an error), and a client drops a peer's out-of-date wait for a pawn (one that spawned later went to a peer that had let go). `AIActivationManager` finds viewers among the streaming sources rather than every watched pawn every frame, and reads `TickDriver.load_step` from the autoload rather than by path for every pawn.

## 2026-11-15

- **`ReplayRecorder`** joins the default modules; it records nothing until the game starts a recording (replay spec).

## 2026-11-13

- **No more pawns spawned inside each other.** Physics only sees a pawn just placed after its next step, so two pawns spawned or brought back in one tick found the same spot free and landed 0 m apart; physics then pushed them around at up to 36 m/s and into the ground (the owner's report). `SpawnManager` now remembers spots it handed out for `claim_ticks`, and counts every roll, respawns too (`_roll_count`), so rolls in one tick differ.

## 2026-11-12

- A local variable in `SpawnManager` renamed from `ready` to `come`: it clashed with Node's `ready` signal, an editor warning.

## 2026-11-10

- **`SpawnManager`** (pawn spec 8.9, the owner's call: Unreal's GameMode does the same job). Spawns at `SpawnPoint`s by team and group, `spawn_near` for `PawnSpawner`, players brought back after `player_respawn_seconds`, delays counted in ticks between ticks.

## 2026-11-08

- **`PawnInitializer`** (pawn spec section 11, step 4): every pawn's default parts from one list per game (`PawnDefaultsRes`), in place of the old nexus node on every pawn. `GroundMovement` left the defaults when abilities replaced it.

## 2026-11-07

- **The game mode**: the `GameMode` autoload holding optional `GameModeModule`s, with `PossessionModule` (the PlayerController, and who controls which pawn) and `AIActivityModule` (freezing AI where no source keeps the ground loaded). Players leaving let go of their pawn.
- **Names say what they do**: `AIActivityModule` became `AIActivationManager` and `PossessionModule` became `PossessionCoordinator`, reached as `GameMode.ai_activation_manager` and `GameMode.possession_coordinator` (were `ai_activity` and `possession`).
