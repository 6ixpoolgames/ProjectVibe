# Bandwidth for 40-50 players, and the command stream: a proposal

*Written by Claude (claude-opus-5-5), 2026-12-03, at the owner's request ("we need to do way better for the 40-50 player realistic range"; "go with all 3": an audit, compression, and a command stream proposal). To agree before anything is built. Builds on netcode spec 19 (decided 2026-11-23) and the input-based replay agreed on 2026-12-03 (ROADMAP).*

## 1. The target

A player-hosted match of **40-50 players**, the host on a home connection **below the low end of home upload: ~8 Mbit/s**, of which the game takes ~6 Mbit/s. That is **~15 KB/s per client** on the wire, downstream. The mass battle (~91 pawns, every client seeing all of them) is the case to budget for.

## 2. Today (measured 2026-12-03)

- **On the wire: ~35 KB/s per client** (4 clients, 30 snapshots a second; 1.4-1.5 MB each over 40 s). The game hands ENet ~67 KB/s, ~2.2-2.5 KB a snapshot, and ENet's range coder, on by default since 2026-11-30, takes ~48% off. 50 clients would need **~14 Mbit/s** of host upload: a 2.3× cut is needed.
  - Measuring caveat: the bandwidth figures in `NetworkSession.stats`, and so the 128/16 KB/s trip wire, are bytes **before** compression. `mass_battle_net_measure` printed "compression none" while the range coder ran (label fixed 2026-12-03).
- **Where the bytes go** (`net_cost_measure -- --size=25 --spawn-distance=40`, changed values, before compression): positions 50%, `AbilityManager:ability_records` 31%, yaw 10%, `StatusManager:active_effects` 9%. Unchanged pawns cost nothing. About 10-12 bytes of framing per sent entity sit on top.
- **Upstream** (inputs, acks, view) is ~4-5 KB/s per client: fine.

### 2.0 Progress (measured on the wire, 4 clients, ~91 pawns in one fight)

| Step | Built | Per client on the wire |
|---|---|---|
| Before | | ~35 KB/s (the "~67" above is before compression, which has been on since 2026-11-30) |
| A4 | 2026-12-03: the trip wire counts wire bytes; host total | measurement |
| A1 | 2026-12-04: **int array patches** instead of owner-only fields: any int array (a timeline's step state, status effects) goes as the slots that changed, or whole in a compact varint form. Generic, so abilities keep any parameters. Ability records 11.1 → 4.4 KB/s, status 3.3 → 1.0, before compression | |
| A2 | 2026-12-04: **send rates by distance** (Unreal's net update frequency by distance) rather than a full priority accumulator: every snapshot within 15 m, every 3rd from 60 m, distance weighted by facing; own and predicted entities always | **16-21 KB/s** (spawn bursts 34-38) |
| A3 | 2026-12-04: **compact entity framing** (an id-and-flags varint, untagged ticks back and masks, empty side lists left out): 12 → 5 bytes a changed entity, snapshots -30% before compression but -7% compressed. Yaw as a change priced at under 1% and dropped | host to 4 clients -11%, **~17 KB/s** a client |

**What's left** (the real stream, `mass_battle_net_measure --snapshot-breakdown`, before compression): pawns sent in full ~30% (each new pawn every snapshot until acknowledged, 2-3 times, ~480 bytes, half the ability section), ability records in deltas ~19%, positions ~18% (mostly 16-bit steps), delta framing ~20%, yaw 7%. Levers, largest first, to agree with the owner:

1. **Fewer full resends**: *built 2026-12-04* (`unacked_full_baseline_ticks`): full sends a client 780 → ~420 in 40 s, ~30% → ~19% of snapshot bytes; host 3.1 → 2.8 MB on the wire to 4 clients, **clients 15-18 KB/s** in play.
2. **Smaller full pawns**: *built 2026-12-04* as deltas from a like entity (`deltas_from_like_entities`): a new pawn goes as its changes from another of its kind the client has acknowledged (Unreal's archetype deltas, with a live entity as the archetype), rather than names as indices (a table to keep in step, ~140 bytes at best). Full sends a client 420 -> ~200 in 40 s; host 2.8 -> 2.5 MB on the wire to 4 clients; **clients mostly 14 KB/s** in play, 15-17 at times.
3. **Centimetres for pawns a client only draws**: most position changes fit 8-bit steps. ~-6%.

### 2.2 The baseline at 60 snapshots a second (the owner, 2026-12-04)

The figures above are at the default 30 snapshots a second (one every 2 ticks). The owner: baseline at the full 60, since production decisions follow from how far the netcode can be pushed. `mass_battle_net_measure -- --snapshot-rate=60`, same run (4 clients, size 25, spawns 40 m out, 40 s, levers 1 and 2 on), against 30 on the same build:

| | 30 a second | 60 a second |
|---|---|---|
| Host to 4 clients on the wire | 2.4 MB | 4.0 MB (×1.67) |
| A client in play, on the wire | 13-15 KB/s | **22-28 KB/s** |
| Bytes a sent entity (delta) | 18.7, framing 5.4 | 18.4, framing 5.4 |
| Baselines, ticks back | mostly 4-6 | mostly 3-4 |
| Interpolation underruns a client (first 5 s) | 36-90 | 47-150 |

A delta barely shrinks at 60: the baseline is as old as the acknowledgement round trip, not the snapshot interval, so twice the snapshots is nearly twice the bytes. Shares are the same at both rates: ability records ~25%, positions ~23%, delta framing ~29% of a delta, yaw ~9%, status effects 5%. At 60, 15 KB/s needs about a 45% cut from here; 50 clients at 25 KB/s would need ~10 Mbit/s of host upload.

**60 is the baseline** (the owner, 2026-12-04). Rates stay whole tick intervals (60, 30, 20, 15 at 60 ticks): 40 was dropped, since its 1-2 tick gaps need the interpolation delay of 30 for ~1.33x the bytes.

### 2.3 Roadmap: 15 KB/s a client at 60 snapshots a second, ~100 pawns (the owner, 2026-12-04)

From ~25 KB/s at ~91-107 pawns, about a 45% cut. Shares of a client's stream at 60: ability records ~26%, positions ~24%, delta framing ~27% (5.4 of 18.4 bytes a delta), yaw ~9%, status effects ~5%, fulls 4-7%, headers 4%. Each step is measured at 60 on the standard run (4 clients, ~100 pawns), against the step before.

| Step | What | Standard | Guess |
|---|---|---|---|
| R1 | *Built 2026-12-04 (net-coder, a244d20): near 15 m, far 60 -> 40 m, slowest every 3rd -> 4th; -18% bytes a snapshot at ~100 pawns (0.44 -> 0.36 KB, ~26 -> ~22 KB/s a client at a true 60).* **Send rates by distance retuned for 60**: dials only (`send_rate_near_distance`, `send_rate_far_distance`, `slowest_send_interval`), the slowest interval kept within the interpolation delay. Also the ~100-pawn baseline itself | Unreal's net update frequency | -10-20% |
| R2 | *Built 2026-12-06 (net-coder): cue records (`AbilityManager.ability_cues`, `followers_only`) for followers, the full section `owner_only`; a delta -14% (14.6 -> 12.6 bytes), ability data 36% -> 24% of a client's bytes, median download 22.9 -> 20.5 KB/s; fulls barely shrink (the cue section still names every ability). The local cosmetic guess of a reaction isn't built: hit cues still fire on the server only.* **Ability records for pawns a client only draws**: what drawing needs (which ability, when it started, its step) rather than the full step state every tick it runs; full records still to clients that simulate the pawn (their own, predicted ones). Surveyed first: what the animator, VFX cues and hit reactions read on a client | Unreal's replication conditions (`COND_OwnerOnly`, `COND_SkipOwner`) | -15-20% |
| R3 | *Built 2026-12-06 (net-coder, protocol 13): -7.5% a part's bytes, -8.4% packed, on the same stream (50 clients, ~125-150 pawns); framing 5.1-5.5 -> 3.8 bytes a delta; a client's median download 23.7 -> 22.0 KB/s.* **Leaner framing**: ticks back once per snapshot (per entity only where it differs), entity ids as gaps in id order | Quake 3 / Tribes snapshot headers | -8-10% |
| R4 | *Option A built 2026-12-06 (net-coder, protocol 13): centimetres and byte yaw for followers (`coarser_for_followers`), no prediction; a delta -9% (16.0 -> ~14.5 bytes), drawn error average 0.02 -> 0.20 cm. Prediction (B, C) waits until after R2, measured first.* **Positions as errors from a prediction** (the baseline moved on by its velocity), so most changes fit 8-bit steps; centimetres and 8-bit yaw for pawns a client only draws (old lever 3) | dead reckoning, Halo / Overwatch-style | -10-15% |

Together ~0.55-0.65 of today, about the cut needed; R2 and R4 carry the risk. Order: R1 first (dials, quick, and it sets the 100-pawn baseline), then R2, R3, R4.

**Agreed (the owner, 2026-12-04):** the roadmap as above. For R2: a client gets the minimum for pawns it only draws, what its visual cues for abilities need (Unreal GAS's gameplay cues), plus enough to guess how a pawn will react. The client fires that guess on its side as a cosmetic prediction (GAS's locally predicted cues); the server alone registers the gameplay effects (damage, status, knockback) and sends them out as now, correcting the guess. Hits stay server-side (step 9's decision). The survey of what the animator, VFX cues and hit reactions read on a client comes first, as part of R2's build.

### 2.4 The CPU track: sending to 50 clients at 60 (the owner, 2026-12-04)

Encoding per client is the dedicated server's cost. Measured 2026-12-03 at 30 a second, every client seeing ~95 pawns: ~0.25 ms per client per snapshot, ~2.6 µs a pawn, on the main thread. At 60 that's every tick, and encodings are shared only between clients with the same baseline tick, which at 60 is rarely. Projected for 50 clients at 60 with ~100 pawns each in view (estimates): ~13 ms a tick today, ~8 with R1's send rates, ~1.3-1.5 built on 6 workers, under 1 with shared baselines. At 1000 entities the relevancy pass (every entity against every client, 50,000 checks) breaks first. Measured with R1 (net-coder, ~100 pawns, shared PC): ~1.2 ms a snapshot fixed plus ~0.45 per client, so **~24 ms a tick at 50 clients** projected, worse than the estimate. Leads for C2: per-client records are Godot Dictionaries marshalled into C++ every snapshot; the encode cache rarely hits across clients; the like-entity donor scan runs before the not-due check (quadratic in spawn bursts, both twins). **Target: sending to 50 clients at 60 within ~2 ms a tick on a dedicated server.** R1 and R2 help here too (fewer pawns and fields sent).

| Step | What | Standard |
|---|---|---|
| C1 | *Built 2026-12-04 (net-coder, 6f4e866): `mass_battle_net_measure -- --dedicated --fake-clients=N`; matches real clients within ~5-10% once their shared CPU is allowed for.* **A swarm of fake clients** (`net_swarm`): one headless process with N real ENet connections (a `SceneMultiplayer` each), each doing the real handshake, acknowledging what it receives, sending inputs every tick and its view every 6 with a viewer moving through the battle; no pawns built. Reports the server's sending cost per tick and per client, and each fake client's KB/s; 1-2 real clients alongside for quality. Scale curve at 4, 10, 25, 50 clients, then a 1000-entity world | Bot / headless load-test clients |
| C5 | **The fixed part in C++**: gathering every entity's lists and adding them to the C++ builder, ~1.3 ms a snapshot whatever the client count; read from the state store in C++ instead of marshalling Godot dictionaries per entity | Scaling spec 9 |
| C2 | **Each client's snapshot built on workers** (`NetSnapshotBuilder` per client is already one C++ call) on the job scheduler | Scaling spec 9 |
| C3 | **Relevancy by range query** on the pawn grid (a refactor row in the netcode changelog) | Unreal's replication graph spatial grid |
| C4 | **Shared baselines**, only if C2 isn't enough: clients take baselines from a coarser set of ticks so one encoding serves most of them, priced against R3/R4's savings | Unreal's shared serialization |

Order: C1 right after R1, so every later step is measured on both bytes and CPU.

**Measured with C1** (dedicated server, 60 a second, 100-165 pawns, fake clients):

| Clients | Server ticks/s | Tick ms | Sending ms a snapshot | Per client | Client KB/s |
|---|---|---|---|---|---|
| 4 | 60 | 11.1-11.8 | 2.2-2.4 | 0.56-0.59 | 22.5-23.7 |
| 10 | 59 | 12.5 | 3.3 | 0.33 | 20.1 |
| 25 | 44-46 | 16.2-16.9 | 6.4-6.7 | 0.25-0.27 | 14-15 (fewer snapshots arrive) |
| 50 | 25 | 26.4 | 13.3 | 0.27 | 8.9 (26 snapshots/s) |

Sending is ~1.3 ms a snapshot fixed plus ~0.24 ms a client (~1.8 µs a pawn a client): **~7x over the target at 50**. The fixed part is most of the 2 ms on its own, hence C5; C2 and C4 work on the per-client part. Toward 1000 pawns (`--size=250`, 10 clients) the whole server falls over, the AI first (input and AI 21-113 ms a tick), sending ~25% of the tick: 1000 entities is a simulation target as much as a netcode one. `NetworkSession.host()` takes 32 clients unless told otherwise (64 since C5).

**C5, built 2026-12-04 (net-coder; replaces C2/C5 above, the owner's plan: profile split, register once and track changes, client records in C++, builds on workers):** sending at 50 clients 13.3 → ~5 ms a tick (`snapshot_build_mode` WORKERS, the default; OVERLAPPED ~3.5 at one tick's delay), the fixed part 1.4 → 0.13 ms, relevancy spread over ticks (a ~10 ms spike every 6 ticks → flat ~0.4), packets unchanged. At 50 clients the server is still over budget on the rest of its tick (12+ ms, the simulation). Next: profiles of a dedicated server (8 cores) and a consumer host (6 cores, windowed) to set entity-count targets, with upload capped a little above consumer plans (server ~50 Mbit/s, host 10-20; the owner, 2026-12-04).

**N1, the main thread's remaining netcode costs (the owner, 2026-12-05: the higher target stands; netcode goes as far as it can before gameplay-side optimisation).** Profiles (SCALING_SPEC 0.2): a dedicated 8-core server holds ~50 players x ~100 pawns at 60 or 30 snapshots; upload is never the limit. Step 1, snapshot parts handed to ENet from C++ with one flush a snapshot (same packets): ~1-1.5 ms saved at 100 clients, and it showed the real cost is ENet's range coder compressing every datagram at flush (3.4-4.2 ms a tick at 100 clients, ~150 pawns; 10-11 ms at ~540 pawns). Agreed order: spread joins out; **our own compression of snapshot parts on the workers with ENet's range coder off (a protocol change)**; staggered sends at any rate (60/30/20/15, and 80 ticks with 80/40/20); fewer allocations per build (workers cost ~2x the main thread's time per build). At 100 clients and ~540 pawns a steady tick is ~39 ms: simulation ~20, ENet flush 10-11, waiting for builds 6-8. Steps 2-3 (net-coder, 42e222d and ab0232b): joins spread out (introductions ranked in C++, 48 a tick shared by turns): join work 85-100 -> ~2-6 ms a tick at 100 clients x ~540 pawns, all 100 welcomed (88 before). Our own adaptive binary range coder (`net_pack`, GDScript twin) packs snapshot parts on the workers, protocol 12, ENet compression off: ~33% saved against ENet's ~38% (deflate ~34%, on ~3000 real parts); ENet flush 3.4-4.2 -> 0.8 ms (~150 pawns) and ~10 -> 0.9-1.5 ms (~540 pawns); ticks a second 28.8 -> 33.5 and 8.3 -> 9.5. Also measured: Godot allocations don't scale across workers (1.1x at 8 workers, against 6.5x for C++ allocations), which explains the slower builds on workers. Steps 5-6 (9023b64, 1d38b8d): relevancy passes batched on the workers, 1.5-1.6 -> 0.56 ms a tick at 100 clients x ~540 pawns; staggered snapshot sends (each client its own slot, same contents): at 30 snapshots, 60 ticks, 50 clients, ~100 pawns, 57.9 -> 59.9 ticks a second, worst tick 18.2 -> 15.6 ms, sending and quiet ticks now even (p50 8.4 / 8.9 ms), 13.5 KB/s a client, so P1's edge point holds at 30. At 80 ticks with 40 snapshots only ~58 of 80 ticks a second fit: the simulation doesn't fit 12.5 ms. Review fixes (0bb6f93): a client's packed packet is refused before decoding when it claims more than 2048 bytes or 16x its size, decoders fail on reading past the end, unpacked bytes count against the limits. Builds in C++ buffers (d5dafb2) barely moved the build wait: the cost was per-entity lookups in each client's hash maps (~2 us an entity a client), not allocation. Flat per-client records (2e2ba7b): each entity a stable slot, records in arrays checked by entity id, an entity pass on the workers encoding each distinct choice once, then lock-free client passes; packets byte-identical. At 100 clients: ~150 pawns, build wait 3.5-3.7 -> 1.8-2.7 ms, ticks a second 33.1 -> 40.2, sending 7.1 -> 4.8 ms a tick; ~540 pawns, per-client build 1399 -> 593 us, build wait 6-15 -> 5-10 ms, still simulation-bound at ~10 ticks a second. Inputs are read with the C++ codec (01e50f4). On the client, a C++ remote follower places every remotely followed entity in one call a tick, extrapolation included (76cac5a, e0d5c5f): remote pawns 4.54 -> 2.15 ms at ~150 pawns and 8.8-9.9 -> 3.1-3.6 ms at ~400. A C++ twin of the delta applier decodes snapshots (bfbed6d): snapshots in 3.28 -> 2.38 ms. Decoding on the workers was dropped: what's left is applying to nodes, which stays on the main thread. Review fixes (6d256aa, 92375c0): hostile client packets refused; an entity left out of newer snapshots holds still and extrapolates only when snapshots are lost; baselines and last-sent records dropped at despawn. N1 closes here: netcode is now well ahead of the simulation (at ~540 pawns the server runs ~10 ticks a second whatever netcode does), so further netcode CPU work waits for the simulation. The owner, 2026-12-05: stay at 60 ticks; code stays tick-rate agnostic so 80 (80/40/20) is a settings change, with every timing through `TickDriver.ticks_at_rate`.

### 2.1 The audit: what's built against spec 19

| Spec 19 asks for | Today | Gap |
|---|---|---|
| Relevancy (19.5) | Built: per entity, by distance from the client's camera, with a leave margin; facing orders introductions | Chunk rings and clusters not built; every entity scanned for every client |
| Delta compression | Built: baselines from acknowledged parts, change masks, unchanged entities skipped (refreshed every 24 ticks), `owner_only` and `server_only` entries | Sync and custom lists go whole when an entity is sent; ~10-12 bytes of framing per entity |
| Fewer bytes per update (19.6.1) | Positions in mm, deltas of 1-2 bytes an axis against the baseline; yaw 3 bytes, always whole; a 1-byte tag on every value; packet compression on | Precision never drops with distance; no bit packing; no velocity prediction |
| A budget with priorities (19.6.2) | A byte budget per client (512 KB/s), cutting own entities first, then last snapshot's left-outs | **No priority accumulator, no per-entity rate**: every changed relevant pawn goes in every snapshot |
| Events for one-off things (19.3) | Ability records go as state, each with every step's rollback fields, which change every tick while it runs; status effects as a raw int64 array, whole on any change. Gameplay cues are derived on each machine | Observers get rollback bookkeeping they never read; no event path for abilities |
| Rates per kind, keyframes, orders, the command stream (19.3, 19.11) | One global snapshot rate (30). Orders recorded and replayed offline only (the determinism check, a verbose test format); the replay records per-tick state and input | Not built |
| Error-based updates, groups, relays (19.6.3-4) | Not built | |

The spec is behind the code in places: 19's intro and 19.6 say "nothing built", 19.10 and 19.11.3 say every entity goes in every snapshot, 19.11.2 says the budget is unlimited, 11.4.1 lists relevancy as not yet, ROADMAP says "bandwidth isn't the limit". Fixed in the same change as whatever we build first.

## 3. Proposal: two tracks

The 15 KB/s target is reachable with state snapshots alone (track A). The command stream (track B) is the long-term route (1000 pawns, replays, lockstep) and needs no changes from track A, so the two don't collide.

### Track A: snapshots to 15 KB/s (no new formats)

In order, each measured on the wire before the next:

| Step | What | Expected |
|---|---|---|
| A1 | **Observers get only what they draw from abilities**: the ability, its phase and its start tick. Step rollback fields become owner-only per field (the replication condition we have per entry, made per field). Status effects get a narrow encoding (small ints, patched per effect like ability records) | Ability and status bytes ~40% → ~5%: **~0.65×** |
| A2 | **A priority accumulator** (19.6.2, Unreal's net priority): each entity builds up priority every snapshot, faster when near the client's pawn, in view, targeting it, or changing a lot; the snapshot sends the highest first until the budget is spent, and the sent ones start again from zero. Near pawns every snapshot, far ones every 3rd-6th. Clients already cope with entities skipped (unchanged skipping exercises it) | **~0.5-0.6×** with a fight spread over 40-80 m |
| A3 | **Fewer bytes a value**: yaw as a delta, centimetres for pawns only drawn, the per-value tags dropped where the schema already knows the type (in the C++ codec) | ~0.8× |
| A4 | Lower the trip wire to the target and make it count **wire** bytes; add a host-upload total | Measurement |

Together, roughly 35 × 0.65 × 0.55 × 0.8 ≈ **10 KB/s per client**, room under 15 for 40-50 player pawns on top of the AI. These are estimates; each step reports its measured number.

### Track B: the command stream (one format, three uses)

Spec 19.3: orders and the commands pawns apply, with keyframes and a checksum, are the same data whether recorded (input-based replay), streamed (orders for AI crowds), or exchanged by every machine (lockstep). **Build it for replay first**: offline, no network risk, and it pays for itself (per-tick state recording costs ~0.57 ms a tick today).

**What a tick of the stream holds**, each entry stamped with its tick and entity:

| Entry | Contents | Where it comes from today |
|---|---|---|
| Input | A player pawn's applied input (move, look, held actions), only when changed | `ControllerManager`'s applied input; the replay's `input` channel |
| Order | An AI behaviour starting or stopping a step, with the step's values (Follow pawn 1234, LookAt point) | `AIBehaviourManager.order_listener` (built 2026-11-27; the order-only replay matches the recording) |
| Scheduled action | Spawns, despawns, possession, chunks, load ladder steps: everything the tick scheduler books (19.4) | The landing log |
| Event | One-off happenings a client can't derive: a projectile fired with its seed, a death the server decided | Today derived on each machine from state |
| Correction | One entity's whole state, staggered (each entity every N ticks, a few a tick), so drift is put right and detected | The state store's rows |
| Checksum | A hash of the tick's state, to name the first tick two machines disagree | The determinism check's fingerprint |

**The format**: little-endian, written and read in C++ (`NetCodec`'s style: ids as u24, kinds as u8, step values in the state encodings already defined), the same bytes in a replay channel (`commands`, replacing `motion` and `input` once it plays back true) and, later, in a network packet type.

**Stages:**
1. B1 **Input-based replay**: record inputs, orders, scheduled actions, corrections and checksums; play back by re-simulating. Proves the format and determinism on real games. Offline only.
2. B2 **Orders for AI over the network** (the hybrid, 19.3): clients simulate AI pawns from orders, with corrections from snapshots; the priority accumulator (A2) then sends those pawns' state rarely. This is where ability **events** come in: a client simulating a pawn needs to know it started an ability; one that only draws it gets it from state (A1).
3. B3 Lockstep, for an RTS: the far end of the dial. Not planned.

## 4. Decided (the owner, 2026-12-03)

1. **Order:** track A first, starting with A4 (the trip wire counting wire bytes, so every later step is measured right), then A1, A2, A3; then track B.
2. **Replays record AI orders**, not re-run the AI: playback needs no AI (cheaper) and survives AI changes, for ~3-10 KB/s of file.
3. **Corrections scale with relevancy.** Two dials, not one number:
   - **In a replay**, re-simulation in the same build is exact, so corrections only detect a desync and give seek points: every entity once a second (60 ticks), spread evenly, as a default.
   - **Online (B2)**, a client simulating pawns from orders drifts when it lacks something the server had; correcting them is the priority accumulator's job (A2), so near and important pawns are corrected every snapshot or two and far ones rarely.
4. **Replays re-simulate only in the build that made them**, with reasonable effort for backwards compatibility and little upkeep: each file carries its own layout (entry kinds, step values and their encodings, in the header), and a replay from another build plays back from its corrections, smoothed between them, instead of re-simulating. Old files stay viewable at lower fidelity with no per-version converters to maintain.
