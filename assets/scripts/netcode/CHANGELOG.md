<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the netcode's running changelog (the owner's call: history leaves the code
comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code does
now, this says how it got here and why. -->

# Netcode changelog

The netcode is this folder (`TickStateComponent`, `StateEncoding`, `NetworkEntity`, `NetPackets`, `NetClock`, `LagCompensation`), the `NetworkSession` autoload (`singletons/NetworkSession.gd`), the C++ codec and recorder (`NetCodec`, `TickStateRecorder` in `native/src/`), and the test tools in `debug/`. It runs on `TickDriver` (`singletons/`), which has its own history. Design: [docs/netcode/NETCODE_SPEC.md](../../../docs/netcode/NETCODE_SPEC.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly; production code kept apart from test and debug code). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| Split `NetworkSession` into helpers with one job each | `singletons/NetworkSession.gd` | About 2000 lines doing many jobs: connecting and the handshake, the entity list and spawning, the clock and time dilation, inputs, encoding and acknowledging snapshots (deltas, parts), reconciliation, interpolation, world and client channels, connection statistics. Helpers (a snapshot sender and receiver, a clock, the channels) would be easier to read, test and extend, with the autoload keeping the public API | L |
| Stop the session naming `NetMonitors` | `NET_MONITORS_SCRIPT` in `NetworkSession` | A base autoload names a file in `netcode/debug/`; `docs/TEST_AND_DEBUG_CODE.md` says a base class should never name a debug class. NetMonitors could attach itself, from an editor-only plugin or a module like `DiagnosticsManager` | S |
| Let systems add their own part to the content hash | `content_hash()` in `NetworkSession` | The netcode names other systems' tables (`TagRegistry`, `InputActions`). A list systems register into would let a game's own table join the handshake check without editing the session | S |
| Export the packet limits and `bind_address` | `max_packets_per_second`, `max_bytes_per_second`, `max_packet_bytes`, `bind_address` in `NetworkSession` | Plain vars, unlike the session's other settings, so a designer can't set them without code | S |
| A `LinkRecord` class for connection statistics | `_new_link()`, `_links` in `NetworkSession` | A Dictionary read by string keys, where the server's other per-client record is a class (`PeerRecord`); a class catches a mistyped key when the script loads | S |
| A separate part for following the server | `TickStateComponent.gd` | Two jobs in one class: recording and replaying this machine's own state, and placing an entity drawn from server data (`follow_server_at`, the follow cache, extrapolation, about 300 lines) | M |
| Drop or keep the dictionary form of server state | `receive_authoritative_state()` in `TickStateComponent` | Only tests call it (snapshots use `receive_authoritative_values`): a test-only door in production code. The tests could build the list themselves, or the owner may keep it as a by-name convenience | S |
| Size the lag compensation record from the rewind cap | `HIT_HISTORY_SIZE` in `NetworkEntity` | A fixed 64 ticks, while how far back lag compensation goes is a setting (`rewind_cap_seconds`). A cap above about 1 s, or a higher tick rate, silently rewinds nothing | S |
| A public way to sync a body's collision now | `NetworkEntity.rewind_to`, `restore_after_rewind` | They call `TickStateComponent._sync_collision`, a private function of another class | S |


## 2026-11-30

- **The GDScript netcode pass** (the owner's call after a review against industry practice, 2026-11-30). Measured in the mass battle (100 a faction, spawns 40 m out, a dedicated server and one client on one machine, 45 s; the server was overloaded at about 23 ticks a second either way, so treat the numbers as relative):
  - **Who a state entry is sent to** (a replication condition, Unreal's `COND_OwnerOnly`): entry words `owner_only` (only clients that simulate the entity: its owner, and any predicting it) and `server_only` (none). `TickStateComponent.SendTo`, `get_hidden_entries`. A client that only draws an entity gets those entries as missing; one that is sent no velocity works it out from the two positions it draws between (`_derive_velocity`), for animation and extrapolating. A change of owner sends the entity in full, since its baseline lacks what the new owner gets. The pawn's `velocity`, `ControllerManager:previous_held_actions`, `_last_run_tick` and `_last_run_slept` are `owner_only`.
  - **Unchanged entities left out** (`NetworkSession.skip_unchanged_entities`, Quake 3's way): an entity with no change since a client's baseline, in its state as that client gets it or its sync and custom values, isn't in that client's snapshot; it's sent again at least every `unchanged_refresh_ticks` (24) so its baseline stays fresh. Never for the client's own entities or predicted ones. Counted in `stats.entities_left_out`.
  - Together (`net_cost_measure`, as a client that only draws the pawns): snapshots 13,394 to 8,883 bytes (-34%), 23% of pawns left out each snapshot. Over the network: 175 to 119 KB/s a client received, average snapshot 16.0 to 12.5 KB. The server's encoding went from 4.9 to 6.3 ms a tick (the masked copies of each row, in GDScript; the C++ pass moves the masking into `NetCodec.delta_state`).
  - **Packet compression** (`packet_compression`, both ends; default the range coder): 44% off the bytes on the wire (6.1 MB to 3.4 MB received in 45 s), the same for zstd; no visible cost in the tick. `mass_battle_net_measure -- --compression=X` reports ENet's real bytes.
  - **Input redundancy that follows loss** (to do 30): `input_redundancy_on_loss` (6) for `loss_redundancy_seconds` (3) after the server reports a missed input, else `input_redundancy` (3). `get_input_redundancy()`. In the overloaded run the client's upload went from 5 to 8 KB/s, since the server missed inputs now and then.
  - **Disconnecting floods** (to do 19): a client over the packet limits for `flood_disconnect_seconds` (5) seconds in a row is disconnected (`stats.flood_disconnects`).
  - **Checked:** Godot's ENet peer sends reliable and unreliable packets on separate internal channels, unreliable ones unsequenced, so a reliable message can't hold snapshots up behind it.
  - **Snapshots never grow past 255 parts** (a bug from before this pass, found tracing a 148 KB packet): a snapshot whose entities needed more parts than its byte for the part number put all the rest in its last part. A client joining the 300-pawn mass battle got every pawn in full, so that part was about 150 KB with about 150 pawns, cut into ENet fragments; one lost fragment lost it all, its pawns were never acknowledged, went in full again every snapshot, and were lost again: that client never saw those pawns move (compression only hid it, by making the part small enough to arrive). Now `_cut_into_parts` stops at `MAX_SNAPSHOT_PARTS` and names the rest, and the next snapshot sends them first (`stats.entities_without_room`), a first step to the per-client budget (spec 19.11). Same run after the fix: no packet over 1.1 KB, worst correction 0.00 m. `mass_battle_net_measure` names any packet over 10 KB it sends or receives.
- **Record sections sent as patches** (step 10 of docs/pawn/UNITS_PROPOSAL.md): a changed record section (the ability section) goes in a delta snapshot as `["~p", changed, added, removed]` by record and field (the FastArraySerializer pattern) instead of whole; GDScript twin of `NetCodec`'s. Changed and removed records are named by their index in the baseline. `NetPackets` writes sections and patches in their own compact layout (tags `RECORDS` and `RECORD_PATCH`: one-byte counts and indices, short strings, each field as `write_value` with AUTO) instead of Godot's generic encoding, which cost 4 to 8 bytes a number: 2000 random patches went from 243 KB to 51 KB. The mass battle's snapshots (`net_cost_measure`, 100 a faction): 14,092 bytes before the section, 16,055 with it in the generic encoding, 13,394 now.

## 2026-11-29

- **Linger is a flag** (9e, step 9 of docs/pawn/ENTITIES_PROPOSAL.md; the owner: "any entity that has it true will need to manually call the function to force free itself"). `NetworkEntity.lingers` (off by default): a despawn leaves it lingering, switched off, until `stop_lingering()`, which `NetworkSession.end_linger` carries out. `linger_until_tick` and the session's polling of it are gone.
- **`TickStateComponent` builds its state list and joins the store once per spawn.** Parts add their entries as they get ready (`StatusManager`, `OwnedTags`, `AbilityManager`, then the pawn); each `add_state_properties` parsed the whole list again and joined the store again. While the root isn't ready, entries are only added, and the list is built and joined when the root's `ready` arrives; added later, it's at once, as before. Parsed entries are kept by their text (`_parsed`) and copied for each component, since every pawn of a type lists the same ones. A goblin's spawn went from about 4.7 to 2.6 ms entering the tree.

## 2026-11-28

- **`recorded` on state entries** (step 8c of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md): a trailing word, like `pushed` and in either order, marks an entry to be written to replays (`ReplayColumnChannel`). `TickStateComponent.get_recorded_values()`, `has_recorded()`, and the signal `recorded_value_pushed`, sent when a recorded pushed entry is pushed. Recording only: the store's layout and what reaches clients don't change.

## 2026-11-25

- **Tests: `NetRun` keeps only the newest 20 runs** (`RUNS_KEPT`; `prune_runs()`, also used by the networked mass battle measure): every test process left a folder in `user://net_test`, 2.4 GB by then. **And it gives the server 0.3 s of real time** before starting the clients. It waited on a timer, which counts game time, so under `--fixed-fps` the server had about 2 ms (ENet's retries covered it). The lossy failure of `net_projectile_selftest` was the test process freezing, not the netcode; see [diagnostics' changelog](../diagnostics/CHANGELOG.md).

## 2026-11-24

- **Follow refresh spread by entity number** (the pawn redesign's build step 1, foundations (pawn spec 16.10)): `TickStateComponent` spreads entities' refresh turns by their entity number instead of their instance id.

## 2026-11-23

- **Script warnings:** `NetworkEntity.lingering_started` is marked as emitted elsewhere (by `NetworkSession.despawn`), which the checker can't see.
- **Documentation pass:** `NetClock.get_jitter_usec` removed (nothing called it) and its doc no longer assumes 60 ticks; `NetworkEntity.keep_history_offline` says what it keeps now (state is recorded either way); `StateEncoding` names its two C++ twins. README: server projectiles are built, relevancy is the netcode spec 19 direction.

## 2026-11-22

- **One tag fingerprint in the handshake:** `content_hash` takes `TagRegistry.content_hash()` once, covering every category (navigation's included), in place of the ability and nav tag sets' two (tag spec step 1).
- **Lingering despawns** (the owner's call, ability spec 13.5): `NetworkEntity.linger_until_tick` and its `lingering_started` signal (new). `NetworkSession.despawn` of an entity whose wait is still ahead keeps it, switched off by its holder, and despawns it the tick after (`_despawn_lingerers`, from after_tick). A dead body's removal and a leaver's entities go through it unchanged.

## 2026-11-19

- **`NetworkEntity.role_changed`** (new signal): sent when its role or owner changes while running, after its parent's `_on_network_role`. The ControllerManager listens.

- **Pushed entries and recording only when changed** (state store step 2): an entry ending in `pushed` is read once, then recorded from `push_value()`, which its owner's setter calls; `record_only_when_changed` has the store copy the last row forward on ticks nothing called `mark_changed()`.
- **`TickStateComponent` records into the state store** (refactor step 1). It joins `TickDriver.store` when ready (one layout per state list), matches entries to nodes and settles encodings as before, and binds them so the store's commit reads them; until then, or when a node goes away, `_store_gather()` writes the row from GDScript. Its own state ring and the C++ `TickStateRecorder` are gone; custom state (`save_state`) keeps its ring beside the store (quarantined, spec 6.4), and inputs keep theirs until the netcode step. `get_store_handle()` and `set_recording()` are new; `NetworkEntity.set_paused` calls the latter.
- **State is recorded and rounded every tick on every machine** (state store spec 9, deterministic replay needs it offline too). `history_interval_ticks`, `rounds_every_tick` and `use_native` are removed, and `NetworkEntity.refresh_input_saving` now only decides which inputs are saved. A server now keeps every tick, not only snapshot ticks; offline rounds every tick, as online always did.

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): every class, member and function comment is now one or two lines, with the class comments cut to a summary, a short paragraph and an example. The long explanations moved to the README's new "How it works" section (roles and hooks, what a `TickStateComponent` lists and its custom state, rounding and the physics-body rules, following the server, lag compensation, the clock, the wire format). Twin-parity notes (`TickStateRecorder`, `state_encoding.h`, `NetCodec`), packet and encoding details, rollback rules and `REFACTOR:` tags stay in the code. The `debug/` files lost their dated notes and now start with a plain `#` header line, so the reference page no longer opens with it. Stale comment fixed: `NetTestBench.toggle_feature` pointed at `NetworkSession.FEATURES`, which is `NetDebugModule.FEATURES`.

## 2026-11-17

- **Rounding every tick only where something replays** (the owner: "the skip"). A tick whose state isn't saved was still rounded on every machine, so a client replaying it matches the server. Where no machine replays an entity, that was work for nothing, and measured at 600 pawns offline it was 5.0 of the record phase's 5.8 ms a tick. `TickStateComponent.rounds_every_tick` (on by default) is now off offline (unless `keep_history_offline`) and, on a server, for an entity no client predicts: not owned by a client, not `is_predicted`, and `default_predicted` off. AI pawns and the host's own pawn. Saved ticks are rounded either way, so snapshots carry the same values, and a change of owner (possession) sets it again. `round_position` follows it. Checked in `net_selftest`.
- **The change check for deltas in C++** (C++ bundle stage 3). `NetCodec.delta_state` compares an entity's state with its baseline when the library is there; `NetworkSessionSingleton.delta_state_lists` is the GDScript version, split out of `_delta_entity_bytes` so `net_codec_selftest` can compare the two.
- **Hits without a rewind.** `LagCompensation.would_rewind()` says whether a check would move other entities back in time (`_ticks_to_rewind`, split out of `_rewind_others`). When it wouldn't (every AI swing, all offline play), `MeleeSweepStep` asks the pawn grid in C++ where pawns are now.
- **Comments corrected:** `NetClock` said time dilation was still to come; `NetworkSession`'s header said snapshots were still sent in full; `TickStateComponent` said parts came from "the nexus", which was never built; ACKs are per part, not per snapshot; `MAX_INBOX_PER_PEER` got its own comment; `receive_authoritative_state` is for tests. Commits 23d4c85 (networked mass battle fixes, code audits) and 15b25b6 (the C++ bundle).
- **Documentation pass.** Dated notes moved here; doc comments in Godot's markup; `README.md` and this file. Stale comments fixed against the code: `NetworkSession.content_hash` said it covered the tick rate (it hasn't since 2026-11-16); `_is_in_snapshot` said an entity with only sync properties never goes in a snapshot (it has since N3, 2026-11-16); `_peers` was described as a Dictionary of welcomed and connected_at (it holds `PeerRecord`s), and `_on_peer_connected` said the per-client records were declared there; `_within_limits` described what pings used to do; `TickStateComponent.get_schema` said the handshake "will" compare its hash (it does); `NetworkEntity.set_role` said it was for the test switches (it's how every feature switch reaches an entity); `LagCompensation` said it rewinds once per attack (once per check: `melee_spheres` checks many spheres in one); the session's "one tick on a client" left out world messages and ACKs. Refactor candidates listed above.

## 2026-11-16

- **Delta snapshots** (netcode spec 11.4.1, networking T1.3, the owner's call after the networked mass battle dropped its client). Each client gets each entity's changes since its baseline for that client (`DELTA_ID_BIT`, change masks of `DELTA_MASK_BITS`, `DELTA_MAX_BASELINE_AGE`), encoded once per entity and baseline and shared between clients; a client keeps `BASELINE_RING` ticks of what it received per entity to decode them. `delta_snapshots_enabled` turns it off to compare. Snapshots are cut into parts of at most `SNAPSHOT_PART_BYTES` (1100), each its own packet, under ENet's 1392-byte packet size. The mass battle's snapshots went from 44 KB to 4.5 KB and its client from 14 to 144 fps.
- **Per-part acknowledgements.** A new `ACK` packet type (added at the end, so the numbers before it don't move) says which parts of which snapshots a client read in full, sent after every tick whether or not the client controls anything. Each entity's baseline is the newest snapshot whose part holding it was acknowledged. The first version acknowledged whole snapshots inside input packets: at 300 pawns a snapshot was about 70 parts and almost never arrived whole, and a spectating client, sending no inputs, never acknowledged anything. `MAX_ACK_ENTRIES` (8) and one entry per tick keep a forged ACK cheap.
- **Remote entities write only what changes** (`TickStateComponent._place_between`). A client placed 154 remote pawns by writing all 42 of each one's values every tick, 9.5 ms a tick. It now writes what differs from what it last wrote, and blends only what moves; `follow_refresh_seconds` (0.5, entities taking turns) writes everything again now and then, in case something else wrote a property. Snapshots are stored as lists (`receive_authoritative_values`), without a dictionary per entity.
- **Diagnostics from the session** (profiling the networked mass battle). `connection_ended(peer, reason, details)` says why a connection ended, with ENet's round trip and loss (`get_link_stats`); stats gained snapshots sent and their bytes, parts received, deltas without a baseline and the largest packet each way; `COUNTING_STATS` names the ones diagnostics turns into rates (the owner's call: no hard-coded names in diagnostics). Snapshots carry the server's tick load and load step (`server_load_percent`, `server_load_step`), and `get_newest_snapshot_tick()` lets the samples show how fast the server really ticks (the owner's request). `get_match_options()` offers `snapshot_rate` and `delta_snapshots_enabled` in a start menu.
- **From the networking assessment** (T1.0). N1: with no welcomed client, the server gathers and encodes nothing (a host alone spent 1.4 ms a tick). N2: input packets that are empty, claim a tick too far ahead, or have the wrong number of fields are rejected before their timing counts. N3: an entity with only sync properties records its ticks and goes into snapshots. N4: snapshot lists of the wrong size are refused, counted (`schema_mismatches`) and warned about once per entity type, rather than read as empty.
- **Pawn M4 and 8.22.** `NetworkEntity.input_owner`: the server's input hooks go to the node holding the input (a pawn's ControllerManager). `TickStateComponent.round_position()` lets the CrowdMover round a position the way recording will (the owner's call: fold the crowd mover's guardrail into quantisation).
- **Audit fixes.** `PeerRecord`, `SnapshotPart`, `PartsRead` and `BaselineRing` replace dictionaries and lists read by position (tests make peers with `_new_peer`). `NetPackets.UNRELIABLE_TYPES` and `is_unreliable()` list unreliable types once (NetDebugModule had to be patched by hand for ACK). `StateEncoding.as_float32`, `NetworkSession.refresh_entities`, `send_now`, `handle_packet` and `set_tick_factor` lost their underscores, since other classes call them. NetMonitors is found by its file, so an export without `netcode/debug/` still loads. The tick rate left the content hash (the server hands it over in WELCOME, after the check, so a client at the default rate was refused by a 30-tick server). A client that stops sending inputs gets no margins and runs at normal speed, instead of acting on old ones until its clock resynced. A client no longer caps what its server sends (two large snapshots in one frame lost the newest). With no time to go back, `LagCompensation` rewinds nothing, instead of asking every entity. `follow_server_at` skips its searches for a frozen entity. Each list's encodings are kept rather than rebuilt for every snapshot. Commits 3dd18ba and 493d561.

## 2026-11-12

- Whole-number divisions marked as meant, and a Vector3-or-null return written as an `if`, so the editor doesn't warn.

## 2026-11-10

- **Several spheres in one rewind.** `LagCompensation.melee_spheres` checks the spots a sweeping swing passes through in one tick with one rewind; `melee` is a list of one.
- **Graphs in the editor's debugger.** `debug/NetMonitors` adds the netcode's numbers to Debugger > Monitors while the editor's debugger is attached.
- `NetworkSession.get_type_scene()`, which SpawnManager reads a type's team from. The tick rate chosen per match (tier 1 step 6): the server sends it in WELCOME. Commits cc5c8c9, fd9b3db, 22c60cf.

## 2026-11-09

- **Saving only what's read** (pawn spec 12.1). `TickStateComponent.history_interval_ticks`: a server saves state only on snapshot ticks, offline nothing (unless `NetworkEntity.keep_history_offline`), a client every tick; other ticks are only rounded. Saving was the biggest cost per pawn. `get_snapshot_interval()`, and changing `snapshot_rate` tells every entity.
- **Recording in C++.** `TickStateRecorder` records the state list with exactly the same values as GDScript once every entry is matched and its encoding settled; `TickStateComponent.use_native` (or `-- --gdscript-record`) compares. Commits ce7eeef and 696f755.

## 2026-11-07

- **Test tools out of the session.** The fake network and live feature switches moved to `debug/NetDebugModule`, an optional child that fills `packet_filter`; without one, the session does none of it (`docs/TEST_AND_DEBUG_CODE.md`).
- **Owners and pausing.** `set_entity_owner` (an `OWNER_CHANGED` packet, `NetworkEntity.change_owner`, `entity_owner_changed`) for swapping pawns; `player_leaving` fires before a leaving client's entities are removed, so PossessionCoordinator can keep a possessed pawn. `NetworkEntity.set_paused` stops every tick an entity causes; `_apply_role_to_driver` became the one place that decides what ticks. A player joining spawns nothing by itself.
- **World and client channels** (`WORLD_MESSAGE`, `CLIENT_MESSAGE`): systems that aren't entities, such as terrain edits, send their own messages, with a catch-up for late joiners.
- **Smaller packets and missing input.** Small ints take 1 or 2 bytes (`INT8`, `INT16`, `PROTOCOL_VERSION` 5). A missing input repeats for `missing_input_hold_ticks`, then fades over `missing_input_fade_ticks`. `TickStateComponent.add_state_properties()` adds entries for parts added after the scene was made (pawn spec step 6).
- **From the audit of 6df1464:** world messages are cleared on leave; the named input actions are part of the content hash; an entity whose only state is `save_state()` data goes into snapshots. Commits 7034e97, cf91dbb, 846a72d, 6df1464.

## 2026-11-06

- Navigation's own tags (`NavTags`) joined the content hash.

## 2026-11-05

- **Snapshots encoded in C++** (`NetCodec`, `use_native_encoding`), with `NetPackets.write_world`, moved from the session, as the fallback; the same bytes either way, and a library built for another format is refused.
- **Custom state in snapshots.** What `save_state()` returns goes to clients and is corrected like list entries (`PROTOCOL_VERSION` 4).
- **A real build check.** `content_hash()` covers the engine build, every physics setting and the game's files, not only the entity lists, or a build id (`BUILD_ID_SETTING`). It's worked out at host or join, not during the handshake.
- **Per-client limits.** `max_packets_per_second`, `max_bytes_per_second`, `max_packet_bytes`, checked before anything else; until the handshake only HELLO is accepted. An input packet is read whole before its timing counts.
- The server stops saving inputs nobody reads (`skip_input_capture`). The clock's drift is checked every frame. Network parts of a tick appear in the driver's profile. Commits 201c960 to 4aea6ae (profiling, Jolt, the networked nav stress test, review fixes in time dilation and the test bench).

## 2026-11-04

- **Rollback state** (netcode spec sections 5 and 6): `TickStateComponent` and `StateEncoding`, with following the server (`FOLLOW_SERVER`, `follows_during_rollback`, `follow_server_radius`, extrapolation) and replay fixes.
- **Stage v0 multiplayer:** `NetworkSession`, `NetworkEntity`, `NetPackets`, `NetClock`, `LagCompensation`: connection and handshake, prediction and reconciliation, interpolation, lag compensation.
- **Time dilation and the test bench:** clients run faster or slower to keep their lead (`from_lowest` leads), adaptive interpolation, and `NetFakeConditions` and `NetTestBench` for testing at a bad network's worst. Commits 0b9616f, 6a55405, 5d9659c.
