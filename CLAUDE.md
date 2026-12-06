# ProjectBase: notes for Claude

A Godot 4.7 base for real-time 3D games (GDScript, with hot paths in a C++ GDExtension, `native/`). 3D only; an RTS counts as real-time 3D. Early and experimental: this framework is the product being explored. History lives in each system's `CHANGELOG.md` and in git, not here.

## Rules

1. **Rapid prototyping of architecture** (the owner, 2026-11-18). Fast, measured experiments; a ground-up rewrite may follow once it's clear what works. Summaries stay short.
2. **Use standard terms and practice.** The owner's wording is often informal or shorthand: follow the standard, don't turn a loose phrase into a rule, and say the standard term when the owner uses another. When naming something, pick the conventional name where one exists. Discuss big designs before building them.
3. **Names say what things do** (controller manager, terrain generator); code reads `parent.thing.does_this()`.
4. **Designer-first:** defaults that work, settings in the inspector, data over code where it's cheap. Settings are easy to reason about: AI timings in ticks (written for 60 a second, converted with `TickDriver.ticks_at_rate`), a half-life only where it really is one. Every timer is a tick deadline (the tick it ends), never a countdown, unless there's a good reason.
5. **Legacy files may change** (`assets/legacy/`, `docs/legacy/`): the owner keeps a copy elsewhere, so they can be changed or removed when that helps. Removing one that old scenes still need is the owner's call.
6. **Keep test code out of shipping code.** Test hooks go in `tests/` or `samples/` (see `docs/TEST_AND_DEBUG_CODE.md`). Samples are test beds: what they do for convenience isn't a rule of the base.
7. **Few autoloads:** only truly universal services (`singletons/`). Game rules and per-game defaults are GameMode modules.
8. **Twins stay in step:** where C++ and GDScript do the same job (the AI decider, the AI fact table and memory's writer, the entity table, packet encoding, the state store, `StateEncoding.quantize`, the crowd mover, the visual placement, the remote follower, a client's delta rebuilds), a change goes in both and the comparison tests must pass. C++ is the main path; GDScript is the backup.
9. **Sign changes, keep history out of code:**
   - A new script starts with `# Written by Claude (<model id>), <date>. History: <system>/CHANGELOG.md.`
   - Comments describe the code as it is now, with no dates. What changed and why goes in the system's `CHANGELOG.md` (newest first), in the same change. Tests, samples and tools may keep dated notes.
   - Code that works but misses a goal gets `# REFACTOR: <what and why>` and a row in its changelog's refactor table.
   - `.tscn`, `.tres` and `project.godot` changes are listed in the commit message and the chat summary (scene files can't hold comments).
10. **Comments are the reference.** `##` doc comments become each system's `REFERENCE.md` and the wiki: a class gets a one-line summary and a short paragraph; a member or function gets one or two lines. Plain `#` comments only give a non-obvious why. Longer explanations go in the system's README. Godot markup: `[br]`, `[codeblock]`, `[method x]`, `[member x]`.
11. **Privacy:** the repository and wiki are public. No local paths (the user folder has the owner's name), keys, codes or emails. Machine-specific notes go in `CLAUDE.local.md` (not committed). Run `python tools/docs/check_privacy.py` before every commit and push.
12. **Git:** each instance works in its own worktree and branch and merges into `master` through the integration lock (`docs/agents/WORKING_IN_PARALLEL.md`). Commit and push only when asked; push only to `vibe`, never to `origin`. Never commit `native/thirdparty/recastnavigation`, `bin/~navcore*` or `.so` files.

## Working

- **Tests:** `bash tools/run_tests.sh <parts of suite names>`, `commit`, `full`, or `full net` (`net_selftest` runs only when named; about 8 minutes). A suite passes only on exit 0, `ALL PASSED`, and no `FAIL` or `SCRIPT ERROR`. A suite's line adds `leaked=` and `resources_in_use=` when Godot reports anything left alive at exit (not a failure, but fix it; `--verbose` names them). A failed suite's whole output is kept in `build/test_logs/`. Per change: the affected suites plus the arena smoke tests (`arena`). Before a commit: `commit` (29 suites, one or two per system, about 2 minutes). Every 5 commits and before a push: `full` (about 5 minutes; `commit` says how many commits ago it last passed). The network tests when netcode changes. Suites run with `--fixed-fps 60` (the game plays out the same, faster) except those listed in the runner's `REAL_TIME`; `REAL_TIME_ALL=1` runs everything in real time, worth doing now and then. After adding a `class_name`, run `--headless --import --path .` once. Tests extend `tests/SelfTest.gd`. The project runs on Jolt; `-- --tick-rate=30` runs anything at 30 ticks a second.
- **Godot:** the editor binary beside the project folder (`../Godot_v4.7.2-stable_win64_console.exe`). Don't edit `project.godot` while the editor is open.
- **Several instances work at once:** read `docs/agents/WORKING_IN_PARALLEL.md` at the start of a session (worktrees, who owns what, messages, claims, merging).
- **Runs are coordinated**: set `TEST_LOCK_WHO` to your area's name, check `python tools/test_lock.py status` before anything heavy, run tests with `run_tests.sh` (it takes the run lock) and any other Godot run with `bash tools/godot_run.sh ...`. Measures, profiles, stress runs, imports and the same suite twice never overlap; every other test run may, network suites included (rerun a timing check that fails under load, or `TEST_EXCLUSIVE=1`). A suite stops itself on a script error, 3 minutes without output or its runner gone, and a stale class cache is imported first. Rebuild the C++ library only when no Godot runs. Leave notes for the others with `test_lock.py note`. Details: `tools/README.md`.
- **C++ library:** `python -m SCons -j8` in `native/` (godot-cpp 10, Godot 4.7's API), with the editor closed (it holds the DLL). Linux builds in WSL (see `CLAUDE.local.md`); the Linux `.so` isn't committed.
- **Docs:** each system folder has a `README.md`, a generated `REFERENCE.md` (`python tools/docs/make_reference.py <system>`) and a `CHANGELOG.md`. Tags: `tools/tags/apply_redirects.py` (rewrites renamed tags in saved files) and `make_tag_reference.py` (`docs/tags/TAGS.md`). Also `make_class_index.py`, `check_links.py`, `check_refactor_tags.py` (every `REFACTOR:` tag has a changelog row, and every row a tag), `check_comments_only.py` (proves a cleanup changed only comments) and `build_wiki.py` (the wiki, published by GitHub Actions on push). Rules: `tools/docs/README.md`.
- **Determinism:** `python tools/determinism/run_determinism_check.py` plays the mass battle several times and names the first entity and column that differ (state store spec 13.11). Across separate sessions, from their replay recordings: `python tools/determinism/compare_replays.py --sessions 3 --size 100` (or two files, or `--latest`). Across machines or platforms: `run_determinism_check.py --compare A B` on fingerprint files from each. From orders alone: the run's `--record-orders`, then `--replay-orders` with the AI off (netcode spec 19.10).
- **Measuring:** `python tools/profiling/profile_mass_battle.py` profiles the mass battle over several runs and averages them (`--runs`, `--size`, `--compare` an earlier summary in `build/profiles/`); the diagnostics README explains it. `samples/tests/mass_battle_measure.tscn` (`-- --size=N --scopes`, `--ai-shadow`, `--ai-gdscript`), `mass_battle_net_measure.tscn` over a real network, `net_cost_measure.tscn` for what snapshots, commands and orders would cost (netcode spec 19.10); `replay_spike_report.tscn -- <replay> [ms]` lists a recording's spikes with the spawns in each frame; F4 in a sample shows timings. The measure's own 10 s rows cost a ~100 ms frame, so ignore spikes on whole 10 s marks.

## Map

Each system's README has the detail. Designs are in `docs/`, by department (pawn, abilities, state store, scaling, navigation, netcode, world, streaming, replay, diagnostics, tags, save and load, art, animation, VFX, UI, dialogue, audio, wiki; on the wiki under Designs); the plan is `docs/ROADMAP.md`; how the modules connect is `docs/ARCHITECTURE.md`; every class is listed in `docs/CLASS_INDEX.md`.

| Folder (`assets/scripts/`) | What it is |
|---|---|
| `singletons/` | The autoloads: `TickDriver` (the tick everything runs on, the load ladder, rollback), `NetworkSession`, `GameMode`, `NavMarkerManager` |
| `entities/` | The one join point (`EntityRegistry`) and the shared entity table (`SharedEntityTable`, C++ `EntityTable`, twin `EntityTableGD`) |
| `pawn/` | The body every character is; runs its parts in a fixed order each tick |
| `controllers/` | Who drives a pawn: input commands, the controller manager, the player's step host, the thin AI controller |
| `player/`, `camera/` | The player's side: input, the world cursor, one camera per player, the spectator |
| `steps/` | The step core (`Step`, `StepTimeline`) and the step library (move, look, buttons, flow), which abilities and AI behaviours run their steps on |
| `abilities/` | Everything a pawn does, started by named actions: definitions (shared settings with variants), steps on timelines, combos (windows are status effects), hits and the hit ability, projectiles |
| `status/` | The status manager: a pawn's stats and the effects on it in one component; thresholds and their events |
| `effects/` | What abilities and hits do to pawns: damage, heals, pushes, boosts, resistances |
| `stats/` | A pawn's numbers (Health, speeds) as nodes, under the status manager |
| `ai/` | Sensing, memory, target, states, behaviours; decisions in C++ (`AIDecider`, one per pawn, through `AIDeciderBridge`) |
| `movement/` | The crowd mover: AI pawns moved together once a tick |
| `navigation/` | The path follower, nav markers and links |
| `state_store/` | The central record of every entity's state, tick by tick (`StateStoreGD`, twin of C++ `StateStore`); `TickDriver.store` |
| `netcode/` | Rollback state, entities, packets, prediction, lag compensation |
| `replay/` | Records every pawn every tick; the viewer |
| `diagnostics/` | Frame timings, session logs, spikes, panels (F1) |
| `game_mode/`, `spawning/` | Optional game rules: possession, AI activation, teams, pawn defaults, spawning |
| `units/` | Units as data: `PawnDefinition` (a unit's archetype), `Faction`, `SpawnList` |
| `save_load/` | Saving a running game and loading it back (`SaveGame`): entities by identity and saved state |
| `animation/` | Characters drawn and animated from gameplay: `PawnAnimator` (a pawn part), `CharacterLook`, the shared humanoid graph (`AnimationSetup`), clips named by abilities and effects (`ActionClip`), cues and sockets for VFX (`GameplayCues`) |
| `vfx/` | Visual effects in the game: `VfxManager` plays effects from gameplay cues (keyed for rollback and replay, budgets, sockets, pooling, quality presets); the runtime is the maneki-vfx fork in `addons/maneki_vfx/`, with C++ in `native/src/vfx/` |
| `audio/`, `dialogue/` | Buses, sounds as data (`SoundDefinition`, `SoundManager`, `PawnAudio`) and rooms; dialogue's typewriter text and mumble voice |
| `terrain/`, `streaming/`, `world/` | Chunked low-poly terrain, chunk streaming, putting a level together |
| `jobs/`, `platform/`, `tags/`, `resources/`, `ui/`, `visuals/` | Worker threads, run environment, tag bits, designer resources, menus, toy visuals |

Samples (`assets/scenes/samples/`, scripts in `assets/scripts/samples/`): `pawn_sample` (the main scene), `arena_sample`, `faction_arena_sample`, `mass_battle_sample`, `net_sample`, and one per system. Native classes (`native/src/`): `NavServer`, `NavHooks`, `AIFactTable`, `AIMemoryWriter`, `AIPawnGrid`, `AISensingJob`, `AIDecider`, `SightGeometry`, `EntityTable`, `JobScheduler`, `StateStore`, `NetCodec`, `NetSnapshotBuilder`, `CrowdBatch`, `ReplayMotionPacker`, `ReplayInputPacker`, `VisualPlacement`, `RemoteFollower`, `ClientSnapshotDecoder`, `VfxStrips`, `VfxCurves`.

## Legacy

Old code in `assets/legacy/` and old docs in `docs/legacy/`, kept so old scenes open; nothing new uses them. The owner keeps a copy elsewhere, so they can be changed or removed (rule 5). Three old autoloads (`GlobalTools`, `GlobalAICoordinator`, `ResourcePreloadManager`) stay registered for those scenes.
