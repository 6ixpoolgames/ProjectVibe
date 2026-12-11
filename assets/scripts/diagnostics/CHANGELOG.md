<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the diagnostics system's running changelog (the owner's call: history leaves
the code comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code
does now, this says how it got here and why. -->

# Diagnostics changelog

Diagnostics is this folder: `PerfScopes`, `DiagnosticsManager`, `DiagnosticsFrameHistory`, `DiagnosticsLogger`, `DiagnosticsPanels`, `MoveSanityCheck`, `ProjectileTraceView` (F5), `AIReadoutView` (F11) and `NavDebugView` (whose history is in [navigation's changelog](../navigation/CHANGELOG.md)), plus `replay/ReplayDiagnosticsChannel` (in [replay's changelog](../replay/CHANGELOG.md)). Design: [docs/diagnostics/DIAGNOSTICS_SPEC.md](../../../docs/diagnostics/DIAGNOSTICS_SPEC.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| Split the manager | `DiagnosticsManager` | One 700-line class measures frames, writes the session log, takes captures, feeds the editor's monitors, starts recordings and sets the window title. A session log writer and a capture taker of their own would each be easier to read and to swap | M |
| The diagnostics keys are fixed | `DiagnosticsPanels._unhandled_input` | F1 to F12 are physical keycodes, so they can't be rebound and aren't in Godot's InputMap with the game's bindings. Input actions (`debug_*`, in `project.godot`) make them rebindable and listed with the rest; game input already goes through InputMap | S |

## 2026-12-08

- **`AIDecisionChecks.check_every_decision`** (AI batcher round 1): the fact check before every C++ decision, not sampled; the batch comparison test turns it on, so a fact the batch runner failed to write through fails the test.
- **The profile reports the worst ticks** (perf round S1, spawn spikes; the average hides spikes). `mass_battle_measure` works out from the frame history, for each 10 s row, the worst tick, the 99th percentile, the ticks a unit spawned on (`spawning.spawn`: their mean and worst) beside the others' mean, which scopes a spawn tick spends more in (`spawn_excess`) and the worst tick's costliest scopes; `tools/profiling/profile_mass_battle.py` prints them under the tick line (the worst over all runs) and compares them with an earlier profile that has them. A new pawn's `pawn.setup.*` scopes are listed inside `netcode.spawn.unit.enter_tree`.

## 2026-12-06

- **`AIDecisionChecks.compare_state`**: shadow mode compares the state C++ picks with GDScript's (`states_checked`, `states_differ` in the counts), now that the state check runs in C++ too (simulation round 4). The mass battle measure prints them with `--ai-shadow`.

## 2026-12-05

- **`physics.engine_step`**: Godot's own physics step (collision, Jolt) each frame, timed from the end of the physics scripts (a new marker that runs last in physics) to the next physics step or the frame's process. 0.53-0.63 ms a tick in the mass battle at size 45.
- New detailed scopes elsewhere, listed in the README: the tick driver's `driver.<phase>.<kind>` per participant, the pawn's `pawn.bookkeeping.*`, `ai.run_covering.<N>`, and `pawn.abilities.timers`, `.every_tick` and `.records`.

## 2026-12-01

- **Small refactors, diagnostics batch.** "Late" and "very late" are settings (`late_frame_ms`, 20, and `very_late_frame_ms`, 34); the F4 graph draws its lines there and the replay viewer's strip takes them from the module (it had 17.5). The window title is a setting (`title_with_role`) and only changes in debug builds. Always-on recordings moved to `ReplayRecorder.always_on`. The network summary's counters are listed (`SUMMARY_COUNTERS`) and checked against `NetworkSession.COUNTING_STATS` at start, so a rename says so. `DiagnosticsPanels.get_text` moved into `diagnostics_selftest`. The debugger graphs (`NetMonitors`) are added from here now, not by the session.

## 2026-11-30

- **Ticks a frame are ticks run** (`TickDriver.ticks_run`), not how far the tick number moved: a client's resync jumps that, which showed as negative ticks a second and a 4 s tick in a row.
## 2026-11-29

- **Removing the diagnostics module no longer reports an engine error.** `remove_module` calls `_on_module_removed` and then `_exit_tree`, and both removed the logger, so the second removal printed "Could not remove logger". It's removed once now. Found when the stress tests started removing the module (their numbers read 0 while it emptied TickDriver's profile each frame).

## 2026-11-28

- **Shift+F1, every key binding** (the owner's request): a panel listing each input action in Godot's InputMap with what it's bound to, read when shown, so actions a level adds while it runs (the samples' kill and parry keys) are listed; Godot's own `ui_` actions are counted, not listed. The diagnostics keys stay fixed keycodes for now, a refactor row above. Test: `diagnostics_selftest`.
- **`AIReadoutView`, F11** (pawn spec 13 #10; step 8a of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md): a readout over each AI pawn near the camera, where its AI runs: its state and running behaviour; its target (marked >) and the pawns it's most aware of, with distance, awareness, C when certain and threat; and its top three behaviour scores, the running one marked *. Scores are each candidate's score with modifiers after the hard rules, before availability and jitter, so it reads the same whichever decider ran; a behaviour with a `score()` of its own shows `script`. The nearest 24 within 40 m, refreshed every 0.1 s; debug builds only; hidden, it costs nothing. It reads today's memory and switches to the fact table's columns as step 8 lands them. The arena sample's F3 readout stays (samples are test beds). Test: `ai_readout_view_selftest`.

## 2026-11-27

- **The profiling suite** (the owner's request: where the time goes, averaged over a few runs against noise). `tools/profiling/profile_mass_battle.py` runs `mass_battle_measure` several times with the new `--json=<file>` (each row as a line of JSON, every scope, detailed ones on), drops the march, averages rows then runs, and prints a tree of scopes with their spread; summaries saved in `build/profiles/` compare with `--compare`. First profile, size 25, 3 runs: tick 10.94 ms ±0.25.
- **Detailed scopes per pawn**, for that profile: `ai.check_running`, `pawn.input.blocked_check`, `pawn.input.behaviour_steps`, `pawn.abilities.effects`, `pawn.abilities.locomotion`, `pawn.abilities.actions`, and `step.<class>` for each step's tick (named once per entry when a `StepTimeline` is built). Measured: a detailed scope with timing off costs 0.25 µs (two static calls), or 0.07 µs when the caller checks `PerfScopes.detailed` first, so these do; `PerfScopes`' doc gives the pattern.

## 2026-11-26

- **`AIDecisionChecks`** (new; pawn spec 16.5, step 6d): the AI's decision checks, moved out of the `AIDecisionModule`, which is gone: shadow mode (`set_check_against_gdscript`), the sampled fact check in debug builds, the switch that moves every pawn to GDScript (`set_all_in_gdscript`, F10 in the panels now, listed in F1 as before) and the counts (`get_counts`, `reset_counts`). All static.

## 2026-11-25

- **The pawn panel lists behaviour definitions to check** (F7), as it does abilities': a behaviour with settings of its own, a definition saved inside a scene, or one of another kind (pawn spec 16.10 step 6c).
- **The frame history is a ring buffer** (`DiagnosticsFrameHistory`, new; the owner's call, as the replay already keeps the whole session). It was a list of every frame's record from the last 30 s, with no limit, trimmed by a `pop_front` each frame, which moves the whole array. A test run with `--fixed-fps` makes about 15,000 frames a second, so a waiting test process grew to 2 GB. After one long frame, the trim had thousands of records to drop, each moving the whole array, and froze the process for up to a minute at a time. That was `net_projectile_selftest`'s lossy failure: the test froze between starting the server and its clients, so the clients started after the server had finished and never joined (4 of 19 runs; every run lost about two minutes). Now the newest `history_frames` (3600) frames' numbers sit in one packed array, each new frame overwriting the oldest, with each frame's scopes beside them: fixed memory, nothing moved. `history_seconds` is gone. `get_history()` gives the ring buffer (the F2 graph reads it); `get_frames(newest)` builds records for tests and tools. A summary over more time than the history holds covers what it has, and its `seconds` says so. `diagnostics_selftest` checks the ring.

## 2026-11-23

- **`MoveSanityCheck` allows for crowd pushes:** the crowd mover's separation pushes a pawn at up to `max_push_speed` without changing its velocity, so a pawn running every 4th tick could be pushed 0.67 m in one run, past the slack, and was warned about (the owner saw nine in a 3.5-minute four-faction battle with the load ladder on). The push is real movement, so the allowance now adds it for a pawn the crowd mover moves. A local named `owner` renamed (it shadowed `Node.owner`).
- **Documentation pass:** `_net_summary` (network stats named twice) and `DiagnosticsPanels.get_text` (read only by tests) flagged `REFACTOR:` (rows above); `check_moves` added to the README's settings.

## 2026-11-22

- The F5 trace plans each projectile's path to the end worked out at its launch, and reads its hit run's log.

- **F5 projectile trace** (`ProjectileTraceView`, new, the owner's request; debug builds): each projectile's planned path, where it flew, what it met and where it ended, kept 3 s. Shift+F5 stays the net test bench's.

## 2026-11-21

- **The pawn panel lists "definitions to check"**: abilities whose settings don't come from a definition file (embedded in a scene, written on the node) or whose definition was of another kind (`AbilityBase.definition_note`, ability spec 3).

- **The pawn panel reads abilities' time left and cooldowns from their deadlines** (`ticks_left()`, `cooldown_ticks_left()`), now that timers are tick deadlines (state store spec 13.10).

- **`MoveSanityCheck` runs in every build**, not only debug ones (owner's call): its first pass is now the store's `find_long_moves`, 0.03 ms a tick at 300 pawns instead of 0.12.

## 2026-11-20

- **`MoveSanityCheck`** (new): in debug builds, after each tick, warns once per entity that moved further than its velocity explains and didn't teleport (`Pawn.teleport`). Reads only the state store; 0.12 ms a tick at 300 pawns. Switched by `check_moves` (new, on); `get_move_check()` (new).

## 2026-11-19

- **The tick total counts the tick driver's new commit phase** (`tick.commit`, the state store's end-of-tick pass), so a tick's cost includes it.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): class and member comments shortened, `GDScript note:` and "the owner's call" wording removed (the measuring method, PerfScopes' cost note and release-build behaviour kept). The frame-measuring explanation, the panels' contents and the `get_summary` keys moved to a new "How it works" section of the README. No stale comments found.
- **F1 lists F10** (the AI decision module's key: every pawn's decisions in GDScript and back), and no longer says the panels are debug-only (they ship in release builds; F9 and F10 are debug-only).

## 2026-11-17

- **Detail for timing scopes:** `PerfScopes.detailed` and `begin_detailed()`, for scopes that run very often (the AI's per state, per behaviour and per sense ones). They time only while detail is on, which the F4 timings panel switches on while it's open, and `mass_battle_measure --scopes` too. A scope costs about a microsecond; the AI's fine scopes measured about 0.2 ms a frame at 600 pawns, and they also inflate the numbers they sit inside (a check timed in three nested parts read nearly twice its real cost).
- **F9, the nav view.** `NavDebugView` draws the nav mesh, nav links and nav markers around the camera, made the first time F9 is pressed (debug builds only). Its history is in navigation's changelog.
- **Health in the pawn inspector** reads `stat_manager.get_health()` only when the pawn has a StatManager.
- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup. Fixed on the way: `PerfScopes` said nothing listens in a release build (the manager ships in release now); `get_summary`'s key list lacked `load_step` and `step_counts`; `get_last_summary` said the editor's monitors read it (nothing in the base does); the F4 and F6 panel descriptions ("every scope", "the slowest frames") now match what they show. The F1 panel's first line still says "debug builds only", which is out of date; it's text in code, so it waits for the next code change.

## 2026-11-16

- **Diagnostics v0** (the owner's request after the mass battle ran under 30 fps in play but not in Claude's runs): `PerfScopes`, `DiagnosticsManager` (frames measured from the end of one frame's scripts to the next, history, spikes, session logs, captures, the editor's monitors), `DiagnosticsLogger`, `DiagnosticsPanels` (F1, F2, F4, F6, F7, F8, F12), the replay's diagnostics channel, and recordings started whenever play starts. The old `PerformanceOverlay` went.
- **In release builds** (the owner's call, for bug reports): the manager moved from `debug/` to `diagnostics/`, and the `modules` setting's `.release` override lists it.
- **Headless runs apart** (the owner's call: test runs were deleting playtest logs): runs with no display write into `folder/headless`.
- **Profiling the networked mass battle:** each frame records what the session's counters added (`net_` keys, named from `NetworkSession.COUNTING_STATS` rather than hard-coded), summaries gain a `net` part (bandwidth, snapshots and their size, largest packets, round trip, loss, corrections, resyncs, underruns), and why a connection ended goes into the session log. Snapshot sizes count like with like: snapshots sent and their bytes on a server, received on a client (before, every client's bytes were divided by one count).
- **The server's tick rate** (the owner's request, for profiling on different hardware): `server` in summaries and `get_server_ticks()`, how fast the server's ticks really went (from snapshots on a client), with its load and load step; shown in F4, the session log and a monitor.
- **The load ladder and tick steps** (pawn spec 8.21): the load step, and how many AI pawns run every tick, every 2nd and every 4th.
- **An animation figure** (the owner's request): every `animation.` scope added up, in F4, the session log and a monitor.
- **The wider audit:** TickDriver's counts (rollbacks) are no longer shown as times; pawns are counted from `Pawn.GROUP`.
- **Ability steps** show in the pawn inspector (pawn spec 8.20), and its input comes from the ControllerManager (pawn M4).
