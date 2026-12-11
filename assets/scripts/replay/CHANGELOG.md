<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the replay system's running changelog (the owner's call: history leaves the
code comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code does
now, this says how it got here and why. -->

# Replay changelog

Replay is this folder: `ReplayRecorder`, `ReplayWriter`, `ReplayReader`, `ReplayViewer` and the channels (`ReplayChannel` and the classes extending it), plus the viewer's scene `assets/scenes/replay/replay_viewer.tscn` and the C++ `ReplayMotionPacker` (`native/src/`). Design: [docs/replay/REPLAY_SPEC.md](../../../docs/replay/REPLAY_SPEC.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| An index of blocks | `ReplayReader.open` | Opening reads the whole file into memory and decompresses every block once just to learn its ticks. At mass-battle sizes (about 160 MB an hour) a long recording is slow to open and heavy to hold; an index (at the end of the file, or a block header outside the compression) would fix both | M |

## 2026-12-08

- **The columns channel remembers which tags are in a recorded category** (simulation round 9): `_in_recorded_category` built two strings per tag per category for every owned tag of every pawn it read, and for every tag change during simulate; now each tag is worked out once a recording. The same bytes (a 2400-tick mass battle recorded before and after compares equal).
- **What `replay.record` spends, measured** (size 45, load step 4, ~0.62 ms a tick): motion ~0.25 (already C++, `ReplayMotionPacker.pack_pawns`), columns ~0.15, input ~0.08 (C++), diagnostics ~0.06, gameplay, world and spawns ~0.06 together. Reading the state store instead of the nodes in the motion packer was looked at: the store holds four of the ten values it writes (position, velocity, yaw, grounded); position and velocity are already read natively, and the flags (dead, frozen, sleeping, a streaming source, a player) are script members the store doesn't have, so it would save two of eight script reads a pawn, about 0.03 ms. Not done.

## 2026-12-06

- **Motion and input recorded in one C++ call a tick** (simulation round 4). With the library, `ReplayMotionChannel.write_tick` hands the pawns' instance ids and replay ids to `ReplayMotionPacker.pack_pawns`, and `ReplayInputChannel.write_tick` to the new `ReplayInputPacker`, which read the nodes and pack in C++; `use_cpp_packing` off (or no library) keeps the whole GDScript path as the twin. `ReplayEntityChannel` keeps the two id lists beside `_pawns`. The bytes are the same: replay_selftest now records the same pawns both ways over the whole scene (freeing, arriving, leaving and rejoining, flags and input changing, keyframes) and compares them. The GDScript path also stopped erroring on a pawn freed without leaving (it was typed before it was checked). Mass battle size 45, load step 4: replay.record 936 to 683 µs a tick (motion 397 to 284, input 239 to 79).

## 2026-12-02

- **A restart that fails records nothing** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md): after a tick jump with no disk, no tick is written to ended channels.

## 2026-12-01

- **Review fixes.** Always-on recordings start offline again: the possession signal carries -1 offline (`PossessionCoordinator.OFFLINE_PEER`), not 0, so the old rule (moved from diagnostics) never fired; the self-test called it with 0 and hid that. The tick jumping back more than `RESTART_BACK_SECONDS` (2 s: a save loaded, a rejoin) ends the recording and starts a new one in the same role; before, nothing was recorded until play passed the old tick. `base_channels`' doc no longer took `begin`'s.
- **Small refactors, replay batch.** `ReplayChannel.base_channels(with_diagnostics)` is the one list of the base's channels (the recorder leaves diagnostics to `DiagnosticsManager`, the reader reads it). `ReplayReader.get_block_ticks(index)` replaces the viewer reading the reader's blocks. `ReplayViewer.get_visible_ghost_count` and `get_reader` moved into `replay_selftest`. `ReplayRecorder.always_on` (on by default) starts a recording when play starts and none is running, which `DiagnosticsManager` did, so a game without that module still gets one. The viewer's strip colours follow `late_frame_ms` and `very_late_frame_ms`.
- **Stopping a recording no longer stalls the game** (the external code review's M7; the owner: "that sounds bad"). `stop_recording` waited on the main thread for the writer to write everything queued, up to `max_queued_blocks` (60) blocks on a slow disk, which is exactly when the safeguard stops a recording. Now the writer writes what's left and closes the file on its own thread (`ReplayWriter.close_later`, `is_finished`, `finish`); the recorder frees each finished writer from `_process`. `stop_recording(true)` and `wait_for_writes()` wait for code that reads the file next (two tests and `mass_battle_measure`); quitting and removing the module wait too, so a file is always complete. `replay_selftest` checks closing returns at once with blocks still queued.
## 2026-11-30

- **Code review fixes** (code review, 2026-11-30): `ReplayWriter`'s error and counters are read and written under its lock (they change on the writer's thread, H15). `ReplayReader` caps a block's claimed size (`MAX_BLOCK_BYTES`, 64 MB), returns an empty frame for a block with no ticks it knows, and stops reading tick sizes past the end of the data (H16). `ReplayColumnChannel` writes an empty tick without a buffer when nothing changed.

## 2026-11-28

- **The columns channel** (7, `ReplayColumnChannel`; step 8c of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, preparing for full replay): records anything marked `recorded`, field by field when it changes and all of it on a keyframe, from three places: `TickStateComponent` entries marked `recorded`, the owned tags in `recorded_tag_categories` (`status`, `ai.state`), and blackboard columns marked `recorded`. Each value carries its type (number, integer, Vector3, bool, names, or a plain Variant without objects). Field names go in the stream as they first appear and again at every keyframe, not in the header as the proposal had it, since columns can be made mid-match. It costs nothing per pawn per tick: the sources signal a change (`TickStateComponent.recorded_value_pushed`, `OwnedTags.changed` in a recorded category, `AIFactTable.recorded_changed`) and only those pawns are read at the next tick. Measured at size 25 (3 runs): recording 0.61 to 0.73 ms a tick, mostly the keyframe once a second; a first version that checked versions per pawn per tick cost 0.96. `ReplayReader.get_frame` gives each pawn its `columns`; the viewer lists them for the selected pawn; `replay_compare` compares them field by field. The AI's top scores aren't recorded yet: while C++ decides, GDScript doesn't work them out, so they wait for the AI deciding in GDScript (step 8d on). Test: `replay_selftest`.

## 2026-11-24

- **`hit_blocked` replaces `hit_intercepted`** (pawn spec 16.7): a hit that arrived but was blocked, with who sent it and why (parried, invulnerable, dead). The hit ability's start isn't recorded as `ability_started`: the hit events already say it.

- **`keep_recordings` 10 → 100** (the owner's call, for now): enough sessions to look back over a profiling round. `max_folder_megabytes` (4096) still caps each role's folder; the mass battle at size 25 records about 4.4 MB a minute.

## 2026-11-23

- **The code pass:** `ReplayRecorder`'s id-to-pawn map and its `write_on_thread` switch removed (nothing read or set them); `ReplayWriter.use_thread`'s doc says what it's for; `ReplayViewer`'s test-only reads flagged `REFACTOR:` (row above).

## 2026-11-22

- **Comparing recordings** (the owner's request: judge determinism across separate sessions from their replays): `samples/tests/replay_compare.tscn` reads two recordings with `ReplayReader` and names the first tick, pawn and field that differ (pawns, their motion and input, and events other than diagnostics), then the totals; `--latest=FOLDER --count=N` compares the newest N, each with the oldest. `tools/determinism/compare_replays.py` runs it, on two files, the newest recordings, or after playing the mass battle in N separate headless sessions (`--sessions`). The mass battle sample takes `--team-size`, `--quit-after-ticks` and `--no-load-ladder` for those sessions.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): class comments cut to a summary and a short paragraph, member comments to a line, `GDScript note:` and "the owner's call" wording removed. The gameplay events' data, the file layout, the writer thread, the safeguards and the viewer's keys and colours moved to a new "How it works" section of the README. Stale comments fixed: `ReplayReader.get_header` and the header comment now list `first_tick` and `block_seconds` too.

## 2026-11-17

- **Hits a HitInterceptor stopped** go into the gameplay channel as `hit_intercepted` (by, interceptor), pawn spec 8.23.
- **The AI's parts through its context.** The gameplay channel reaches the AI's state manager, behaviour manager and target selector through `pawn.ai_context`, after the audit moved them there.
- **Motion packing in C++** (the C++ bundle, stage 3). `ReplayMotionChannel` gathers each pawn's values and `pack_lists` packs them in C++ (`ReplayMotionPacker`) when the library is loaded, with the same bytes; `use_cpp_packing` off, or no library, packs in GDScript as before. The packer forgets pawns as they leave.
- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup. Fixed on the way: `ReplayEntityChannel` said three overrides where there are four, and that the reader drops a gone pawn's record (it keeps it, and only lists pawns the spawns channel has); the world channel's source events and snapshot described "on/off" states it no longer records; the gameplay channel's list lacked `hit_intercepted`; `add_channel` said the base's ids are 1 to 5 (1 to 99, with diagnostics at 6); the diagnostics channel said it's filled only in debug builds (diagnostics ship in release too); `keep_recordings` 0 also skips the folder size limit, now said.

## 2026-11-16

- **Safeguards** (the owner asked that recording can never run away): `max_recording_seconds` (3 hours), `max_file_megabytes` (2 GB), `min_free_megabytes` (1 GB, checked every minute), `max_folder_megabytes` (4 GB, oldest deleted first, never the file being recorded or one another instance has open), and the writer's queue (`max_queued_blocks`, 60 blocks, raised from 30 at the owner's call). Each stops the recording with a warning (`get_stopped_reason`); after a failed write the writer writes nothing more.
- **Diagnostics in the replay.** Channel 6, `ReplayDiagnosticsChannel`, holds each frame's timings and scopes, warnings and captures (filled by `DiagnosticsManager`). The reader gives `frame.diagnostics` and `get_diagnostics()`, and the viewer shows a strip of the slowest frames above its slider; click it to jump there. The panel moved up to make room.
- **Headless runs apart** (the owner's call: test runs were deleting playtest recordings): runs with no display record into `folder/headless/<role>`.
- **Match options:** `enabled` is offered in a start menu (`get_match_options`).
- **The wider audit:** a tick that isn't after the last one recorded is left out, since a client's clock can jump back and the reader counts on ticks only going up (the same ticks twice gave it the wrong frames); the input channel compares and writes value by value instead of building a list three times per pawn per tick; pawns already there at the start come from `Pawn.GROUP`; `write_on_thread` left the inspector, since it's for tests.
- **The pawn rebuild:** hits and deaths come from the AbilityManager (pawn M3); input and "a player has it" from the ControllerManager (pawn M4); pawns can be chunk sources, so the world channel tracks only sources that count on this machine, and a source switched off is `source_removed` (`source_on`, `source_off` still read in old files) (pawn M2).
- **Ability steps** in the gameplay channel: `step_started` and `step_finished` (pawn spec 8.20).
- **Recording timed** for diagnostics, as the `replay.record` scope.

## 2026-11-15

- **Replay v0** (the owner's decisions the same day): `ReplayRecorder`, `ReplayWriter` on its own thread, `ReplayReader`, `ReplayViewer`, and five channels: motion, input, spawns, world and gameplay. 1 s blocks opening with keyframes, zstd-compressed; a file cut short opens up to its last whole block, and unknown channels are skipped.
- **Motion version 2** (the owner's request for better compression): positions as whole-millimetre changes since the pawn's last record, laid out field by field, so zstd packs them far better. 2.7 MB a minute at mass-battle sizes instead of 6.4. Version 1 files still read (`file_version`).
