<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the streaming system's running changelog (the owner's call: history leaves the
code comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code does
now, this says how it got here and why. -->

# Streaming changelog

Streaming is this folder: `ChunkStreamer`, `StreamingSource` and `PawnStreamingSource` (the part that makes a pawn a source). Design: [docs/streaming/STREAMING_SPEC.md](../../../docs/streaming/STREAMING_SPEC.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

None in this folder yet. Serving one terrain only is a "not yet" (streaming spec, section 7), not a refactor: more terrains, props by chunk and blended generators come with the world spec's end goal.

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-03

- **`ChunkStreamer.land_wanted_now(budget_usec, points)`**, for a loading phase: lands the ground under every point given and every joined entity (each counts as a source for this), then every chunk inside a source's load distance, nearest first, within the budget; true once none is left. Landings are recorded on the held tick, as `land_now`'s are. The determinism check agrees run to run, and in real time at the slowest catch-up dilation against `--fixed-fps 60`, with the mass battle's loading start.

## 2026-11-23

- **Script warnings:** a local named `ready` renamed (it shadowed the `ready` signal).
- **`ChunkStreamer.land_now(key)`**: lands one chunk now if it isn't loaded, for a spawn that can't wait (`SpawnManager`); streamers join the `chunk_streamers` group so others can find a terrain's streamer. Test: `_test_edit_while_held` in `chunk_streaming_selftest` (with the terrain fix). Comments and this header brought up to date.

## 2026-11-22

- **Chunks land on ticks** (state store spec 13.12, agreed with the owner after the determinism check found streaming a source of difference): with the tick driver running, what's wanted is decided on ticks, each new chunk gets a landing tick (`landing_delay_ticks`, `max_landings_per_tick`), frames build only up to publishing, and chunks are published before their landing tick runs (finished first if need be: `landing_waits`). Unloads happen before ticks too, in a fixed order. Each landing goes in the `LandingLog`. `get_landing_tick` (new); `queued` counts scheduled chunks. Without a running tick driver it works as before. Tests: the budget checks run with the driver paused; new `_test_landing_schedule` (the same ticks after asking, fast or slow); the tests' `_until_done` (and `terrain_edit_selftest`'s) waits on ticks, not drawn frames.

## 2026-11-19

- **`PawnStreamingSource`** (new, a default pawn part): a pawn's streaming source, counting while a player has the pawn or with `keeps_world_loaded` on, with the game's distances (`PawnDefaultsRes`). It replaces the source contract the pawn held itself (pawn slimming: source), so every source is a `StreamingSource` node now.
- **`StreamingSource`**: in the group only while it might count (`_might_count`, always for a plain source); `active` has a setter; `load_distance` and `nav_distance` read through `_distance_in_use`, which a subclass may override.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): moved to the README: `ChunkStreamer`'s unload margin, the ground-under-sources budget rule and its odd cases (no terrain, no sources, over the limit, no `TickDriver`, no streamer). The source contract stays in `StreamingSource`, shortened. No stale comments found.

## 2026-11-17

- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup. The source contract now names all four readers (the streamer, the nav feeder, the AI switch-off and the replay), and the "how to use" steps say the `WorldCoordinator` connects the streamer and turns off `build_on_start` itself.

## 2026-11-16

- **Pawns are sources** (pawn M2, the owner's call: a flag on the pawn, the streamer holding the code). A `Pawn` no longer makes its own `StreamingSource` while possessed or while `ai_loads_chunks` was on; it's a source itself, through the source contract written in `StreamingSource.gd`, and the streamer reads any `Node3D` in the group. A pawn is in the group only while it might keep the world loaded, so the group holds the few sources, not every pawn (the wider code audit).
- **One ground check a tick.** With a TickDriver, only the check before each tick runs; the per-physics-frame one is for a scene without a driver. Both used to run every physics frame (the wider code audit).
- **Timed for diagnostics:** the ground check and the chunk work report to `PerfScopes` (diagnostics v0).

## 2026-11-07

- **Multiplayer streaming.** `StreamingSource.counts_on_this_machine()`: on the server or offline every source counts; on a client only its own pawn's, since a pawn exists on every machine. The chunk limit is per source (`max_chunks_per_source`), not one total: at the defaults a source wants about 37 chunks, so a total of 256 ran out at about 7 players far apart.
- **The ground guarantee.** The chunks under a source, or about to be, are built at once before each tick, after a snapshot may have moved a pawn (`process_physics_priority` -200, before TickDriver's -100). It replaced the rule that a pawn over a missing chunk held still: the ground is generated first (the owner's rule). After a rollback the check runs again.
- **Nav moved out.** Keeping nav built around sources moved from the streamer to `world/TerrainNavFeeder`, when terrain and nav split apart. Systems renamed so each name says what it does.

## 2026-11-06

- **`ChunkStreamer` and `StreamingSource`**: chunks load around active sources, nearest first, a few milliseconds a frame (`max_ms_per_frame`), and unload past `load_distance + unload_margin`. `nav_distance` is separate from `load_distance` because nav has about 100 tiles per chunk at 128 m. Performance target: the bottom third or so of Steam machines (streaming spec, section 2).
