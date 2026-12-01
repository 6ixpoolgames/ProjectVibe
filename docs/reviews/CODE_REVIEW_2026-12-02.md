<!-- Written by Claude (claude-opus-5-5), 2026-12-02: a code review of every system on master 947f64b, for the owner and every instance. -->

# Code review, 2026-12-02

**The owner's request:** "There's been a lot of commits and progress to the project lately. We should do a code review for all the
systems again."

**How it was done:**
- **Reviewers:** seven independent reviewers, one per area, each reading the code fresh. Only code was read: nothing was run or
  edited.
- **Weight:** extra weight on the 60 commits since 2026-11-30, but each covered its whole area.
- **What's listed:** about 75 findings. "Confirmed" means traced in the code; "plausible" means the reasoning holds but wasn't
  run. Six of the most serious were checked again by hand before this was written; all six hold.
- **Owners** are per `docs/agents/WORKING_IN_PARALLEL.md`: gameplay-net (GN), ui-dialogue (UI), vfx (VFX).

## Status

**Fixed** (2026-12-02):
- **gameplay-net:** everything in its sections, in 7de319d (GDScript) and the C++ commit after it, except what's listed as kept in
  the changelogs:
  - the bolt windup stays a number;
  - far animation tiers sample cues every few frames by design;
  - the native attitude table stays process-wide;
  - record sections are still found by shape;
  - a tile build that throws (the library has no exceptions).
- **ui-dialogue:** every finding, merged at 835659a.
- **vfx:** every finding on work/vfx, waiting for the owner's merge, except headless key counting (kept by design).

## Fix first

| # | Owner | What's wrong | Where | What happens |
|---|---|---|---|---|
| 1 | GN | Player input reaches the pawn while a menu takes all input. | `PlayerController.take_input_command`, `_process` | With options or a dialogue open, a click on a button swings and WASD walks. Nothing on the game side asks `UIManager.blocks_game_input()`. |
| 2 | GN | A save drops a frozen pawn's state. | `SaveGame` → `TickStateComponent.save_values` | Pawns frozen for unloaded ground have no store row. They're saved with sync entries only, and come back at full health with fresh abilities. |
| 3 | VFX | VfxManager's rollback handler reads the wrong tick. | `VfxManager._on_rollback` | Mispredicted effects never fade: a dash the server rejects plays in full. `vfx_selftest` calls it with the arguments swapped, so it passes. |
| 4 | UI | A screen closed any way but `UIManager.close()` stays "open". | `UIManager._open` | A scene change from the pause menu, or a screen freed directly, leaves the game paused with input blocked, reading a freed screen. |
| 5 | GN | Spawner refills run once a frame, not once a tick. | `PawnSpawner` (`after_tick_loop`) | A frame with two ticks spawns on different ticks than two frames with one. Replays and orders-only runs drift; `--fixed-fps` hides it. |
| 6 | GN | The team attitude table is never reset, and it's filled in arrival order. | `TeamRegistry` (static `_table`) | A second match keeps the last one's dispositions. A client shown factions in another order can disagree with the server on who is friendly. |
| 7 | GN | Every player's pawn animates at full detail on a host. | `AnimationPass` (`has_player()` is true for any peer) | With 100 or more players, every one is near: full tree, springs and shadows, whatever the distance. |
| 8 | GN | Toggled "until removed" effects lose their cues after the first time. | `PawnAnimator._read_status` (key `[id, ends]`, ends always `UNTIL_REMOVED`) | Guard, release, then guard again within 10 s: no guard cue or end cue. |
| 9 | GN | Adding an entity table column races the AI sensing threads. | `entity_table.cpp` `add_column`, `add_typed_column` | The push comes before `before_change()`. Latent (columns are added at setup), but a mid-match column could crash. |

## Gameplay and networking (gameplay-net)

**Networking and save/load:**
- **A late ACK after a cull and re-introduction** still restores a baseline the client dropped (`NetSnapshotSender.on_ack`): the 09677f5
  guard only checks `known`. Fix: set `view_since[id]` at a cull instead of erasing it. Narrow window.
- **Loaded pawns can belong to departed players.** Their saved `owner_peer` is an ENet id that never returns, so they're stranded
  forever. Map unknown owners to 0 on load.
- **`leave()` doesn't restore the tick rate.** After a 30-tick server, offline play stays at 30 Hz, and 60-tick saves are refused.
- **The tick scheduler isn't cleared on load or leave:** bookings fire at the wrong time.
- **Join cost:** `NetRelevancy._introduction_order` re-sorts every waiting entity every tick while a client joins. Pick the top k
  instead.
- **NetClock:** pace is measured over the newest 2 s, but the estimate extrapolates from the fastest sample, which can be 4 s old.
  After a hitch it can be short enough to resync backwards (plausible).
- **Low:**
  - saves trust their values' inner types;
  - `match_seed` isn't saved;
  - the snapshot byte budget ignores interval rounding (25% under at 30 ticks);
  - `hold_input_from` allocates for every remote predicted entity on every snapshot.

**Pawn and abilities:**
- **A revoked or replaced charged ability leaves its `has_charges_tag`** owned for good (`_switch_off` doesn't clear it), so Keep
  Distance stays allowed with no shots.
- **The cursor change of 3509c9b goes back to the wrong state:**
  - a menu closed after the pawn died captures the mouse with nothing to drive;
  - a pawn taken while a menu is open leaves it visible.

  It's superseded by the agreed split, where UIManager owns the cursor, once ui-dialogue's merge lands.
- **The bolt's windup hand-copies the release marker** (22 ticks) instead of using `length_from_marker`. While the shooter turns, the
  clip's release cue fires before the bolt leaves.
- **Marker-timed step lengths are cached once,** and a marker not listed in the look loads the character scene mid-tick, on the server
  too.
- **Spent charges can exceed a shrunk maximum** when a timed `add_max_charges_change` ends.
- **Low:**
  - `ability_charges_selftest` hard-codes 60 ticks a second (`first + 30`), so it fails at `--tick-rate=30`;
  - a step's and its ability's identical running effect are removed by id together;
  - `_add_impact` is deferred on a definition resource, which a code-made definition doesn't keep alive;
  - `RangedAttackAbility`'s doc says `primary`, but the bolt uses `ability_3`, which `PlayerController.action_keys` doesn't map.

**AI, world and spawning:**
- **`SpawnList.pick(n)` replays from 0 each spawn:** O(n × units). It grows without bound over a long match, to several ms a frame
  after about 10k spawns.
- **Typed loop variables over `_pawns`** in `SignificanceManager` (and `CrowdMover._members`) fail on a freed pawn. It's the same
  pitfall just fixed in `ground_loaded_around`.
- **A revived spawner pawn** isn't counted again, so `keep_alive` overfills.
- **The C++ and GDScript fact tables disagree** when the main fade is removed but an alternative fade is picked.
- **Low:**
  - SpawnManager's team cache is keyed by `resource_path`, which is empty for code-made definitions;
  - `_ground_height` uses the first terrain only;
  - `has_ground_around` checks only corners and the centre;
  - switching a behaviour off doesn't wake a sleeping pawn (a delay, not a stuck AI).

**Animation, replay and diagnostics:**
- **The pass uses the default setup's distances,** not each animator's own `setup`.
- **A held pose ignores its clip's slot:** guarding while walking holds the legs and slides. `fit` and `speed` are ignored for held
  clips too.
- **Short or far actions can miss their cues:** sampled once an update, every 4 to 8 frames on far tiers. On snapshot pawns,
  "running" uses current state, not the drawn tick.
- **A corrected start fires its cues twice:** predicted 100, server says 101, so it fires an end and a new start.
- **Footstep cues** run on every tier and each is keyed by wall time. That's about 10k keys every 10 s at 400 pawns, and the prune walks
  them all in one frame.
- **Looping clips fire their markers on the first loop only.**
- **The `--look` sample option** is ignored once the animator has bound (`look` is read once).
- **ReplayRecorder:** a failed restart after a tick jump still writes a tick to ended channels.
- **ReplayReader** reads and decompresses the whole file to open it (already a refactor row).
- **Docs say more than the code does:**
  - `dead` drives nothing;
  - the viewer draws no characters;
  - `loop_mode` is set on imported clips shared with other scenes.

**The C++ library:**
- **AIDecider:** an asker's GDScript that removes or changes its own pawn's row mid-decision causes a use-after-free the M9 check
  misses (plausible).
- **StateStore `write_through`** holds a reference across GDScript setters that could reallocate the store (plausible).
- **Grid queries:** NaN, infinite or huge radii are undefined behaviour or loop for billions of iterations (`ai_pawn_grid`, `crowd_batch`).
- **StateStore `write_row`** doesn't check the tick window.
- **Low:**
  - AIMemoryWriter's team attitude table is process-global;
  - a tile build that throws ends the process;
  - the replay motion count is u16;
  - a record section is detected by its shape.
- **Found sound:** NetCodec decoding, JobScheduler, ChangeGuard coverage, determinism and the twins' delta rules.

## UI, dialogue and audio (ui-dialogue)

- **Settings and layout files are trusted.** A wrong type is a script error. `scale=nan` survives the clamp and is saved back, breaking
  the UI every session. `text_speed` 0 is instant text.
- **Muffling builds up** on a game's own `AudioVolume.heed()` player that replays (another -10 dB each time).
- **World sounds keep playing under the pause menu** (SoundManager is `PROCESS_MODE_ALWAYS`), while the dialogue voice stops.
- **PawnAudio:** dynamic calls per pawn per frame before its range check, and `_heard` is never pruned.
- **ConfirmDialog Back** emits `chosen` deferred on a freed node, so an `await` can hang (plausible).
- **Low:**
  - UI sounds cut each other off (one player);
  - reopening a lower menu leaves the stack inconsistent;
  - per-sound physics queries every frame;
  - a click on a window under a modal reorders it;
  - the scale slider applies mid-gesture.

## VFX (vfx)

- **Once the rollback fix is in,** correctly predicted one-shots will fade if the ability ended before the rollback (re-confirmation
  only while it runs).
- **Nothing calls `seek_to_tick`.** A save load or tick reset leaves stale keys, so a repeated cue doesn't play and "future" cues
  keep drawing.
- **Ability restarts** that don't flip the running state, or a corrected `started_at`, are missed (`readiness_version`).
- **Per frame:** the key prune walks every key once there are more than 256.
- **Warm-up** probably compiles nothing: its viewport is freed before it draws (plausible).
- **Headless servers** still do all the cue work.
- **`socket_stand_ins` name the old VRoid bones,** not the humanoid profile's. Socket lookup runs `find_child` and makes an attachment
  on every play, and takes the first skeleton it finds.
- **Socketed effects can't fade:** their attachment is freed at once.
- **The hero budget is never used** for the local player's cues.
- **Tooling edges:** `preview.sh` deletes `*.rgb` wherever `VFX_PREVIEW_OUT` points, `make_previews.py` breaks on JSON without a
  `name`, and the samples' `--record` doesn't check the file opened.
- **Not a bug:** "nothing subscribes to GameplayCues" and "the watcher doesn't skip" describe master; both are on work/vfx, waiting
  for the merge.

## Test gaps worth closing

- Menus: a player with a menu open (input and cursor).
- Save and load:
  - with frozen pawns, and with client-owned pawns;
  - a game that continues identically after a load;
  - scheduler bookings across a load.
- Networking:
  - a cull, then re-introduction, then a late ACK;
  - leave and rejoin at another tick rate.
- Spawning: refills at two ticks a frame (real time); the attitude table across a restart and a client order.
- Animation and VFX:
  - a guard toggled twice within 10 s;
  - a `started_at` correction;
  - level-of-detail cue behaviour;
  - VfxManager rollback through TickDriver itself.
- C++: a decider asker that changes its own row; non-finite radii; a randomised fuzz of `NetCodec.read_world`.
- UI: screens freed outside `close()`; bad settings files.
