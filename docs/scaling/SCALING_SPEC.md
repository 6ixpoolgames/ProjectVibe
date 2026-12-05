<!-- Written by Claude (claude-opus-5-5), 2026-11-09: the tier 1 plan for running many more pawns on a server: plain data, worker threads and the owner's scheduler. From the 2026-11-09 discussion with the owner. A draft to agree, nothing built. -->

# Scaling Spec v1.1 (tier 1, being built)

**Status:** agreed by the owner on 2026-11-09 ("Ok. Proceed") and being built, step by step (section 10). **Built:** step 1, the pawn table (3.1); step 2, the job scheduler, the table's columns and the sensing job (3.2, 4.2); step 3, the contract's exceptions (5.1); step 4, line of sight in C++ (6.1); step 6, the tick rate chosen per match (7.2). Step 5 is under way: 5a to 5c built, 5d in part (6.2). The groundwork it stands on is pawn spec 15.
**Scope:** how a server runs many more pawns: a shared table of plain pawn data, worker threads with the owner's scheduler, the AI on workers, simulating far-away pawns less often, crowd movement for AI units, and per-client network work. Clients change little.
**Why:** on the owner's PC, which is above average, about 235 fighting pawns fit in a 60 Hz tick today (pawn spec 15.6), so about **145 on the target machine** (section 0). The owner's words: "My machine is above average and 250ish units networked is far from ideal."
**Numbers** marked "guess" are estimates until a step is built and measured.

**Revisions:**
- v0.1 (2026-11-09): first draft.
- v0.2 (2026-11-09): the owner's corrections: spec for a low-end machine with 4 cores at most, not the owner's PC (section 0), and share the work out according to the machine it runs on (4.1).
- v0.3 (2026-11-09): the owner's answers. Tier 1 goes ahead. No crowd movement yet (8 moves after tier 1). Props block sight (6). Decisions one tick later is fine. The numbers are for a **dedicated server** on the target machine, aiming at **500 fighting units** (0.1).
- v0.4 (2026-11-09): the owner's calls: the tick rate is **chosen before a match starts**, so every machine agrees; changing it during a match, and per-pawn rates for distant units, are for later rounds (7). Settings counted in ticks keep ticks, at a reference rate of 60 (7).
- v0.5 (2026-11-09): agreed; step 1 built (3.1). The table is read at the first use in a tick, not in the record phase (3).
- v0.6 (2026-11-09): step 2 built (4.2). The owner's calls: the table's fields are columns with automatic and manual switches, and a game can add its own (3.2); network replication stays declared in `TickStateComponent`, not flagged on the table (3.2). The main thread's budget and deferral move to step 5, where there's first main-only work to defer (4.2).
- v0.7 (2026-11-09): step 3 built (5.1): forces and taunts asked for during a tick are queued for the pawn's next AI step.
- v0.9 (2026-11-09): step 5 set aside for now, the owner's call: the built-in behaviours score with fixed numbers, not curves, so considerations as data would be a new scoring system, and decisions were only about 0.7 ms a tick at 200 pawns. Step 6 built (7.2): physics steps at the tick rate too; the netcode's margins stay in whole ticks.
- v1.0 (2026-11-17, Claude, a draft for the owner): step 5 revisited after the mass battle measurements (AI 7.4 of 23.2 ms at 600 pawns): AI decisions in C++ on the worker threads, deciding split from acting (6.2), with four questions.
- v0.8 (2026-11-09): step 4 built (6.1). The terrain is triangles, not a heightmap, so line of sight holds the same triangles physics has, and triangle meshes are exact instead of bounding boxes. Recording what's seen stays on the main thread for now (6.1).
- v1.1 (2026-12-03, Claude): working targets and measured hotspots (0.2). The owner's call: the targets steer, they aren't a bar; if incremental cuts don't get close, pivot to a larger change.

---

## 0. The target machine

**The owner's call (2026-11-09): spec for a lower-end machine with 4 cores at most, not the owner's PC.**

What the Steam Hardware Survey shows (October 2026, from Valve's page and press coverage of it; the survey is voluntary, so it describes the people who answer it):

| Physical cores | Share of Steam machines | Running total from the bottom |
|---|---|---|
| 2 | about 1 to 2% | about 2% |
| 4 | about 12 to 13% | about 14% |
| 6 | about 27 to 28% | about 42% |
| 8 | about 28 to 29% | about 71% |
| 12, 16, 24 and more | the rest | 100% |

- **4 cores is roughly the bottom 14%:** a stricter bar than the bottom fifth (20%) or third (33%) asked about. The bottom fifth to third falls inside the 6-core machines, mostly older ones such as an Intel i5-8400 or i5-9400F (6 cores, 6 threads) or a Ryzen 5 2600 (6 cores, 12 threads).
- So **designing for 4 cores covers the bottom fifth to third with room to spare.** The streaming spec's target ("about 4 to 6 older cores", `docs/streaming/STREAMING_SPEC.md` section 2) is the same range; this spec takes its lower end.
- **Speed per core matters as much as the count,** because the main thread runs on one core. Older budget chips manage roughly 60 to 65% of the owner's Ryzen 9 5900X on one core (a guess from public single-thread benchmarks). So **anything measured on the owner's PC is multiplied by about 1.6** for the target here.
- **The rest of the target machine,** from the same survey: 16 GB of memory (the most common size) and an entry-level graphics card. Graphics matter for a player hosting a game, who renders too; a dedicated server doesn't.

**The target machine for this spec:**
- 4 cores, possibly without hyper-threading, so up to 3 worker threads besides the main thread, and fewer if the machine also renders the game (4.1)
- about 1.6 times slower per core than the owner's PC
- 16 GB of memory

**A dedicated server** *(v0.3, the owner's call)*: the numbers in this spec are for a dedicated server on the target machine, which renders nothing. So it has 3 worker threads besides the main thread, and nearly the whole tick for the simulation.

**How it's measured** without such a machine: `pawn_stress` and `net_stress` get the same trick `chunk_stress` uses (a pretend slower CPU, `streaming/tests/SlowChunkStreamer.gd`): the main thread's work is stretched by a factor (1.6), and the workers are capped at 3. Checked against a real low-end machine when one is available.

How to read this:
- Sections 1 and 2: where the time goes, and the rules every tier 1 piece follows.
- Sections 3 to 9: the pieces, in the order they'd be built.
- Sections 10 and 11: the build order with what each step must show, and the open questions.

### 0.1 The target: 500 fighting units *(v0.3)*

The owner asked whether 500 fighting units on a 4-core dedicated server is reachable. Claude's working, all guesses until measured, in microseconds of main-thread time per fighting unit on the target machine (the owner's PC's numbers × 1.6):

| Part | Today | After tier 1 steps 1 to 7, no crowd movement |
|---|---|---|
| AI | ~37 | ~6: gathering and applying; the rest on workers (6) |
| Abilities, GDScript | ~13 | ~13 |
| `move_and_slide`, gravity | ~22 | ~22 |
| Recording | ~8 | ~8 |
| Physics engine step | ~8 | ~8 |
| Network and the rest, on a dedicated server | ~5 | ~5 |
| **Total** | **~93** | **~62** |
| **Units in a 60 Hz tick** (about 15 ms usable) | **~160** | **~240 to 270** |

**So at 60 ticks a second, without crowd movement, 500 isn't reachable on this machine.** With everything below added at 60 Hz, the estimate tops out at about 350 to 400. What stays on the main thread is moving every unit through `move_and_slide` and its abilities, every tick. Ways to close the gap, which can be combined:

| Lever | What it does | Guess |
|---|---|---|
| **A. A tick rate chosen per match, such as 30** (7) | Twice the time per tick at 30. Drawing stays smooth, because pawns are drawn between ticks already. Many large online games simulate at 20 to 30 a second | ~62 µs fits about 480 to 530 units at 30: about 500 on its own, with little margin |
| **B. Built-in abilities as data, in C++** | Walk, Sprint, Jump, Dash, MeleeAttack, Knockback and Death as a fast path, like the recorder; a designer's GDScript ability still works, on the main thread, and a test checks both paths agree | abilities ~13 → ~2: about 300 at 60 Hz, about 600 at 30 Hz |
| **C. A cheaper `move_and_slide`** | Fewer slide iterations and collision checks, measured first; no behaviour change allowed | perhaps −20% of ~22 |
| D. Per-pawn rates for distant units | A later round of optimisation (the owner's call, v0.4; 7.1) | depends on the map |
| E. Crowd movement | Not in tier 1 (the owner's call) | the largest, later |

**Claude's suggestion: A and B together** reach about 500 with a margin; C adds headroom. **A has a cost to weigh:**
- A possessed pawn answers input up to about 17 ms later on average, and hits are judged on a coarser clock.
- **Settings counted in ticks would change meaning** if nothing were done: MeleeAttack's 8-tick wind-up would become 0.27 s instead of 0.13 s. Section 7 keeps them meaning the same time.
- The network tests haven't been run at 30 yet.

Open question 7.

### 0.2 Working targets and hotspots *(2026-12-03)*

**Targets steer the work, they aren't a bar** (the owner's call): if incremental cuts aren't getting close, pivot to a larger change (a 30 Hz tick, built-in abilities in C++, crowd movement) rather than chasing small savings.

| Target | Where it was (2026-12-02, owner's PC) |
|---|---|
| **Tick:** 100 units (`--size=25`) at load step 1, under 50% of the tick (8.3 ms), about 80 µs a pawn | ~10.5 ms (62-65%), load step 2-4, ~105 µs a pawn. Flat since 2026-11-28 (10.5 ms after the per-pawn cuts, `docs/pawn/PER_PAWN_COST_PROPOSAL.md`); it doubled from 5.0 ms between 11-19 and 11-28 as AI memory and senses, ability steps, the state store and replay recording landed |
| **Player host:** a windowed host with 100 animated units and effects holds 60 fps: about one tick a frame, per-frame scripts ≤ 3 ms, drawing CPU ≤ 3 ms | ~48 ms frames (20 fps), 2.8 ticks a frame (catch-up loop), per-frame scripts ~9-10 ms. With the catch-up budget (2026-12-03): 23-26 fps, 2 ticks a frame, the game at ~82% speed; a networked host's tick is ~10-12 ms, so 2 ticks plus ~10 ms of per-frame scripts is the frame |
| **Dedicated server:** builds and runs nothing visual | Met: animator, toys, swords and effects switch off with no display (`RunEnvironment.runs_visuals`, `VfxManager.draws`) |

**Hotspots to assess** (`mass_battle_measure -- --size=25 --spawn-distance=40 --scopes`, headless, ms a tick; scopes add some overhead):

| Hotspot | Cost | Notes |
|---|---|---|
| AI (`ai`) | ~3.0 | deciding 1.1 (behaviour 0.6, state 0.3, target 0.27, C++ 0.3), sensing 0.95 (sight refresh 0.26, hearing full pass 0.17, sight full pass 0.16), behaviour ticks 0.35, running checks 0.2, activation 0.13 |
| Abilities (`pawn.abilities`) | ~2.3 | actions 0.8, locomotion 0.33 |
| Input (`pawn.input`) | ~1.2 | behaviour steps 0.7 |
| State store commit | ~0.2 | was ~1.0: containers deep-copied on every commit, fixed 2026-12-03 |
| After the tick | 1.2-1.7 | replay recording 0.57, the spawner 0.36 (spawn waves), the sight job start 0.12, terrain nav feeder 0.05 |
| Crowd movement | ~0.5 | |
| Before the tick | ~0.25 | significance manager 0.14, chunk streamer 0.1 |
| Unscoped in input and simulate | ~0.4 each | per-pawn calls outside the scopes, spread thin |
| Spawning | 3.5-4 ms a unit | 0.7 building, ~3.1 entering the tree (gameplay parts, not visuals); the 60-100 ms worst frames in waves |
| Host only: sending snapshots | 0.8 (1 client), 1.0 (2), 1.5 (4), 2.5 (8); was 1.5, 2.3, 3.4, 6.2 before encoding and then the per-client loop moved to C++ (2026-12-03) | ~0.25 ms per extra client now (was ~0.7); measured 2026-12-03, every client seeing all ~95 pawns (`mass_battle_net_measure -- --size=25 --spawn-distance=40 --clients=N`, headless, clients on the same PC): 100 such clients would still need ~25 ms a tick: shared baselines next, then relevancy. Bandwidth is fine: 55-70 KB/s a client before ENet's compression (target 128). At 8 clients the host's tick was 18 ms, over budget (the clients share its CPU here). Levers in the ROADMAP to-do |
| Client: placing remote pawns | 3-4 | per tick |
| Host only: per-frame scripts | ~10 ms a frame | character animation ~6 (the player's camera close in, so many near-tier characters with foot IK and head look; ~0.5 offline with a far camera), `VfxManager`'s ability watcher ~3 (every pawn's abilities fetched and hashed each frame), effect updates ~0.9, smoothing 0.4, diagnostics 0.35. Offline in a window with mannequins: 59 fps, scripts 3.4 ms; the catch-up loop is a host problem |
| Character animation, per character (mannequins, ~100 forced to one tier) | near ~75-87 µs a frame; frozen ~5.5 µs | near: `AnimationTree.advance` ~30-38 µs (the engine), the animator's reads and parameter writes ~20-25 µs (GDScript), the rest of `update` ~20 µs; foot IK and head look run as skeleton modifiers outside the pass (~20-25 µs more, animation's measure). The tier is by distance only, so a crowd around the player's camera puts ~70 characters on near. Candidates: a cap on how many are near (nearest N, the rest mid), reads and writes only when their inputs change |

**The full picture, 2026-12-03 (evening)**, after the state store, catch-up budget, loading phase and snapshot work (`mass_battle_measure -- --scopes` offline; `mass_battle_net_measure -- --size=25 --spawn-distance=40` with 4 headless clients, a dedicated server with 4, and a windowed host with mannequins and 1 client; rows from 20 s on; every client sees all ~95 pawns):

| Machine | Per tick (ms) | Per frame | Netcode's share |
|---|---|---|---|
| Offline, headless | 8-10.5: input and AI 3.4-5.6, simulate 2.5-3.5, after the tick 1.0-1.3, before 0.25, commit 0.2, record 0.13 | | none |
| Host, 4 clients, headless | 10.3-11.6 (load step 4): input and AI 3.5-4.1, simulate 2.4-2.9, reading clients' inputs 0.65-0.7, sending snapshots 1.5-1.7, the rest ~2 | | ~2.3 ms, ~21% of the tick |
| Dedicated server, 4 clients | 11.2-12.1 (load step 4): the same parts | | ~2.3 ms, ~20% |
| Client (any of the 4) | 5.1-5.8: placing remote pawns 2.8-3.3, reading snapshots 0.8-1.0, its own pawn ~0.3, the rest ~1.2 | 7.3-7.5 ms headless | ~3.9 ms, ~70% of the tick |
| Windowed host, mannequins, 1 client | 9.1-9.3, 2 ticks a frame (the catch-up budget) | 36-37 ms (28 fps): ticks ~18.5, per-frame scripts 10.2-11.3 (animation and effects), drawing and the rest ~4.3 | ~1.2 ms a tick, ~7% of the frame |

Reading it: on a server, netcode is a fifth of the tick and grows with clients (sending ~0.25 ms and reading inputs ~0.15 ms per client); the simulation (AI and abilities, ~6-7 ms a tick) is most of it. On a client, netcode is most of the tick: placing the server's pawns and reading snapshots. A player-host's 60 fps needs the tick near 5 ms and per-frame scripts near 3 ms; netcode alone can't get it there.

#### Profiles *(2026-12-04, netcode P1)*

Two machines to set entity-count targets by (the owner's call): a **dedicated server** and an **average consumer host** that also plays and draws the game. The aspirational 100-200 players and 1000 pawns are dedicated-server numbers, with clients on consumer connections. Both are emulated on the owner's PC (Ryzen 9 5900X, 12 cores, 24 threads) by pinning the server's process to some logical cores (`--server-cores`), with the job system's workers set to match (`--workers`, default cores - 1), and the swarm and the one real client on the other cores. Pinning took: the affinity read back as asked every run, and the server used 1.0-1.9 of its cores (it's bound by its main thread). Upload caps are measured, not enforced.

| Profile | Machine | Settings | Upload cap |
|---|---|---|---|
| Dedicated | 8 logical cores (a typical 8 vCPU cloud machine), 7 workers; 16 checked | headless, `--dedicated`, `WORKERS` (and `WORKERS_OVERLAPPED` at the edge) | 50 Mbit/s (~6 MB/s for all clients): a little better than a consumer plan |
| Consumer host | 6 cores / 12 threads, 11 workers | `--host-window --look=mannequin --near-middle`: draws and animates mannequins, its camera in the crowd | 10 and 20 Mbit/s (~1.25 and ~2.5 MB/s) |

**What holds** is 60 ticks a second, the 99th-percentile tick (p99) under 16.7 ms, at most 15 KB/s on the wire per client, and total upload under the cap. The measure gives each 5 s row's tick percentiles (p50, p95, p99 and the worst of ~300 ticks), and the numbers below average the rows in play. **Raw** numbers are this PC's; **×1.6** projects them to the target machine (section 0). That projection is shown beside them, not folded in. Pawns include one per player: 15 a faction is ~55-110 pawns as clients join, 28 is ~100-165 and 45 is ~155-285.

Dedicated, 8 cores, **60 snapshots a second**:

| Pawns × clients | Ticks/s | Tick p99, raw (×1.6) | Sending ms a tick | KB/s a client | Upload KB/s | Holds? |
|---|---|---|---|---|---|---|
| ~55 × 10 | 60.1 | 10.3 (16.5) | 1.05 | 13.3 | 146 | yes, ×1.6 at the edge |
| ~75 × 25 | 60.1 | 10.1 (16.1) | 1.87 | 12.4 | 323 | **yes**, ×1.6 at the edge |
| ~100 × 50 | 57.4 | 15.7 (25.2) | 3.40 | 15.5 | 792 | at the edge raw; overlapped 58.7, p99 12.7, 16.0 KB/s |
| ~160 × 100 | 26.5 | 37.0 | 15.1 (~9 in play) | 16.0 | 1615 | no: sending |
| ~100 × 10 | 60.0 | 11.8 (18.8) | 1.36 | 19.6 | 216 | no: bytes |
| ~120 × 25 | 58.8 | 13.9 (22.3) | 2.26 | 20.5 | 534 | no: bytes |
| ~150 × 50 | 43.7 | 22.3 | 4.47 | 19.3 | 986 | no: simulation and sending |
| ~175 × 10 | 45.9 | 17.8 | 2.08 | 27.1 | 298 | no: simulation |

Dedicated, 8 cores, **30 snapshots a second** (`--send-rates=15,40,2`: far pawns still 15 updates a second):

| Pawns × clients | Ticks/s | Tick p99 (×1.6) | Sending ticks p50 / p99 | Other ticks p50 / p99 | KB/s a client | Upload KB/s | Holds? |
|---|---|---|---|---|---|---|---|
| ~55 × 10 | 60.0 | 9.9 (15.8) | 7.5 / 11.0 | 6.5 / 9.6 | 10.8 | 119 | yes, also ×1.6 |
| ~70 × 25 | 60.0 | 10.3 (16.5) | 7.3 / 13.0 | 5.6 / 9.7 | 10.7 | 278 | **yes**, ×1.6 at the edge |
| ~100 × 50 | 57.9 | 13.7 (22.0) | 10.3 / 20.0 | 6.9 / 12.2 | 12.2 | 621 (~5 Mbit/s) | at the edge: the sending ticks' spikes |
| ~155 × 100 | 37.5 | 37.2 | 18.6 / 43.7 | 9.6 / 18.7 | 17.2 | 1733 | no: sending |
| ~105 × 10 | 60.2 | 12.1 (19.4) | 9.2 / 13.1 | 7.4 / 11.0 | 17.8 | 196 | no: bytes |
| ~115 × 25 | 59.9 | 13.4 (21.5) | 10.3 / 16.8 | 8.0 / 12.7 | 17.7 | 461 | no: bytes |
| ~145 × 50 | 49.5 | 20.0 | 13.5 / 27.0 | 9.4 / 16.9 | 17.2 | 876 | no: simulation and sending |

Consumer host, 12 logical cores, windowed, mannequins (60 and 30 snapshots a second):

| Pawns × clients | Ticks/s 60 / 30 | Tick p99 60 / 30 | Frame p99 | KB/s a client 60 / 30 | Upload KB/s 60 / 30 | Holds? |
|---|---|---|---|---|---|---|
| ~60 × 4 | 60.4 / 60.2 | 8.5 / 8.5 | 33-35 | 14.3 / 12.0 | 72 / 60 | ticks yes; frames ~30 fps |
| ~65 × 8 | 60.0 / 60.5 | 9.0 / 8.8 | 33 | 14.0 / 11.9 | 126 / 107 | ticks yes; frames ~30 fps |
| ~70 × 16 | 59.1 / 59.5 | 10.5 / 11.0 | 39-42 | 15.0 / 13.3 | 255 / 227 | ticks at the edge; frames no |
| ~85 × 32 | 54.6 / 55.8 | 14.4 / 15.5 | 47-49 | 16.7 / 15.0 | 551 / 494 | no: ticks and frames |
| ~110 × 4-8 | 50-54 / 51-53 | 12.9-13.0 / 12.2-13.0 | 49-53 | 22 / 19 | 113-197 / 94-171 | no: simulation, frames, bytes |
| ~180 × 4-32 | 17-29 | 19-48 | 65-93 | 11-19 | 73-373 | no: simulation |

**The frontier:**
- **Dedicated** (raw): **~50 clients × ~100 pawns** at the edge, 60 or 30 snapshots a second; ~25 × ~75 holds with room. With ×1.6, ~25 × ~75 at the edge.
  - **Clients are capped by sending on the main thread.** At 100 clients it's ~9 ms a tick in play: handing packets to ENet 4-5 ms (~0.05 ms a client), waiting for the builds ~3 ms, relevancy 0.5 ms. The joins add a stall of ~70 ms ticks.
  - **Pawns are capped by the simulation** above ~150: input and AI 6-10 ms plus simulate 4-7 ms, with AI at load step 4 throughout.
  - **Bytes cap pawns in view:** over ~100 in view, a client gets 17-27 KB/s at 60 or 30 snapshots a second. Send rates by distance already apply.
  - **16 cores change nothing** (the same ticks and p99 within noise), as the main thread is the limit. `WORKERS_OVERLAPPED` lowers the p99 by ~3 ms at the edge (15.7 to 12.7 at ~100 × 50).
- **Consumer host:** **~70 pawns × 16 clients** for ticks, but it **never holds 60 fps**: the frame p99 is 33 ms or more even with 4 clients (animating and drawing mannequins, per-frame scripts). The host's frame is the limit, not netcode.
- **Upload is not a limit** at these sizes. The dedicated server peaked at ~1.7 MB/s against the ~6 MB/s cap. The host peaked at ~0.55 MB/s, under both 1.25 and 2.5 MB/s. ENet's host bandwidth limit (`ENetConnection.bandwidth_limit`) can't emulate a cap honestly: it throttles by dropping unreliable packets, with no queueing delay, so it was left off.
- **30 against 60 snapshots a second** at ~100 pawns and 50 clients: 12.2 against 15.5 KB/s a client, 5 against 6.3 Mbit/s upload. Sending is ~4.2 ms a snapshot against 3.4 (+23%: older baselines). Ticks that send run ~3.3 ms over those that don't at the p50, and their spikes decide the edge. **Staggered snapshot sends** (half the clients on each tick) would put ~half that on every tick: an estimated p99 of ~12-13 ms instead of 14-16 at ~100 × 50. Not built.

**Against the aspirational targets** (100-200 players, 1000 pawns, dedicated): the sweep reaches ~50 players and ~100 pawns. Netcode's share of what it would take: sending off the main thread or batched (the hand-off to ENet, ~0.05 ms a client), joins spread out, staggered snapshot sends, and fewer bytes per client with more pawns in view (C4 shared baselines, R2-R4). The rest is simulation scaling: AI and simulate are 10-17 ms a tick at ~150-200 pawns.

Measure commands (logs aren't kept in the repository):
`mass_battle_net_measure.tscn -- --dedicated --size=S --spawn-distance=40 --countdown=1 --seconds=40 --snapshot-rate=60 --clients=1 --fake-clients=N --server-cores=8 --build-mode=workers` (the host: `--host-window --look=mannequin --near-middle --server-cores=12`; 30 a second: `--snapshot-rate=30 --send-rates=15,40,2`), for S in 15, 28, 45 and N in 10, 25, 50, 100 (the host: 4, 8, 16, 32).


---

## 1. Where the time goes now

A fighting pawn on the server, microseconds per tick, from `pawn_stress` at 400 pawns on the owner's PC (pawn spec 12.1, 15.6), and the same times 1.6 for the target machine (section 0, a guess):

| Part | Owner's PC, µs | Target machine, µs (guess) | Runs on | Tier 1 answer |
|---|---|---|---|---|
| AI: sensing, decisions, behaviours | ~23 | ~37 | main thread; memory and sight in C++ | AI on workers (6) |
| Simulate: `move_and_slide`, gravity | ~14 | ~22 | main thread, engine C++ | crowd movement (8), simulation level of detail (7) |
| Simulate: abilities | ~8 | ~13 | main thread, GDScript | stays; crowd units use a small fixed set (8) |
| Other phases: inputs, snapshots | ~14 in `pawn_stress`, less on a real server | ~22 | main thread | per-client network work on workers (9) |
| Physics engine step | ~5 | ~8 | engine | fewer bodies with crowd movement (8) |
| Recording | ~5 | ~8 | main thread, C++ | stays |
| **Total** | **~69** | **~110** | | |
| **Fighting pawns per 60 Hz tick** | **~235** | **~145** | | |

**Standing pawns** already cost about 28 µs, mostly outside simulate, since they rest.

**Amdahl's law** (the gain is limited by what must stay on one thread) is the reason for the order below: threads only help once the work is plain data, and the biggest main-thread costs are the AI and `move_and_slide`.

**On 4 cores, cutting main-thread work matters more than spreading it.** With at most 3 workers, and fewer when the machine also renders, threads can take maybe two to three times the main thread's own share of work, not ten. So every step below is judged first by what it takes off the main thread.

---

## 2. The rules

These extend the per-tick contract (pawn spec 15.1).

1. **Server-centred.** Plain data and worker threads are for work the server (or an offline game) does: AI, AI movement, hits, snapshots. A client predicts only its own pawn or two, at full detail on real nodes, and draws the rest from snapshots. Its path doesn't change.
2. **Gather, compute, apply.**
   - *Gather*, on the main thread: copy what jobs need into the pawn table (3).
   - *Compute*, on any thread: each job reads only the frozen table and writes only its own pawns' result slots. No locks, no node access.
   - *Apply*, on the main thread: results go back to nodes in entity-id order.
3. **Results land on a fixed tick.** A job started on tick T is applied on tick T + its due delay (usually 1). If it isn't done in time, the main thread waits for it or finishes it itself. Results never depend on how fast a machine is, so tests and replays repeat exactly, and an overloaded machine slows down rather than doing something different.
4. **Built-ins fast, custom code slow, same answer.** Standard behaviours, considerations and movement run as data. A designer's GDScript (an overridden score, a custom ability) still works, on the main thread. Like `AIMemoryStore` and `TickStateRecorder`, a test compares the fast and slow paths and they must agree exactly.
5. **Graceful overload.** When there's more work than time, the scheduler defers what can wait (AI decisions, far-away pawns) by count, not by milliseconds, before it lets the tick run long.
6. **Measure every step.** Each step in section 10 says what it must show in `pawn_stress`, `ai_stress` or `net_stress` before the next starts.

---

## 3. The pawn table

One shared table of plain pawn data on the server, in C++ (`PawnTable`): **one array per field, one slot per pawn**, so slot 7 in every array is the same pawn.

- **Fields, first version:** entity id, team, position, velocity, yaw, grounded, Health, detectability, and flags (dead, resting, possessed, relevant to a player). *(v0.6: every field past the core ones is a column that's switched on when something reads it, 3.2.)*
- **Slots:** an entity id to slot map. A despawned pawn's slot is filled by the last one, so the arrays stay packed, then the slots are put back into entity-id order once a tick, so jobs and results walk pawns in a fixed order.
- **Filled once a tick,** read from the pawns at the first use in a tick (`refresh(tick)`), before anything reads it. *(v0.5: this said "in the record phase", by the recorder's pass. Reading at the start of the tick instead means a pawn moved by code between ticks, a teleport or a test placing it, is seen at once, as the grid always saw it; reading in the record phase would show it a tick late. Tier 1's jobs gather at the start of a tick anyway.)*
- **Read-only for jobs.** Jobs read the copy from the end of the previous tick (rule 3 of pawn spec 15.1).
- **`AIPawnGrid`** is built from the table instead of from nodes.

### 3.1 Step 1, as built *(Claude 2026-11-09)*

- **`PawnTable`** (`native/src/pawn_table.*`): one array per field (position, velocity, yaw, team, grounded, detectability), slots kept sorted by key. `add(pawn, key)`, `remove(pawn)`, `refresh(tick)` (reads once a tick; freed pawns are dropped), `version()` for readers, and `get_keys()`, `get_slot()`, `get_row()` for GDScript tests and readouts.
- **Pawns join and leave it themselves,** in `Pawn._enter_tree` and `_exit_tree`, with their entity id as the key (`SharedPawnTable.get_table()`). Pawns no network session configured, as in most tests, get keys from `SharedPawnTable.KEYS_WITHOUT_ID` (2^40) up, in the order they joined, after every networked pawn.
- **`AIPawnGrid`** now reads the table (`set_table`), rebuilding its cells when the table's version changes; `track` and `untrack` are gone, and `AISensingManager` makes the shared grid from the table. Equally distant pawns now come back in entity-id order; before, they came in hash order, which could differ between runs.
- **Test:** `pawn/tests/pawn_table_selftest`: slot order and keys, reading once a tick, leaving and coming back, and the grid against a brute-force search (1,920 queries, nearest first, ties by entity id, all equal).
- **Cost:** a refresh reads a pawn in about 0.3 µs on the owner's PC, against the step's budget of 1. `pawn_stress` at 400 fighting pawns: input and AI 9.05 ms, the same as before (9.06). Every other suite passes unchanged.

### 3.2 Columns, switched on when they're needed *(v0.6, the owner's request; built with step 2)*

The owner's words: "We want the array structure to be modular and extensible probably with flags for which to track per game", and "Can we have manual and automatic switches?" So the table's arrays are columns, made when something needs them, rather than a fixed list:

- **Core columns, always there:** the key (entity id), the node, the position and the team. The table's order and the grid need them.
- **Built-in optional columns:** velocity, yaw, grounded and detectability. Off until switched on: a column that's off holds nothing and isn't read, so it costs nothing.
- **Switched on automatically** by a system that reads one: `require_column(name)`. The sensing job requires detectability, for example. Nobody has to remember to switch on what a system needs.
- **Switched on by hand** with `enable_column(name)`, from a `GameMode` module or a game's own code, for its own readers or readouts. `disable_column(name)` undoes that, but a column a system requires stays on, with a warning: a game can't switch off what a system needs by mistake.
- **A game's own columns:** `add_column(name, type, property, default)`, a number, whole number, true/false or Vector3, read from that property of each pawn, or the default where a pawn doesn't have it. No C++ needed. Added columns are on.
- **Whenever:** a column can be switched on at any time; the next refresh fills it. Unknown names are refused with an error that lists the built-in ones.
- **The table never changes under a job.** Before anything changes it (a pawn joining or leaving, a refresh that reads, a column switched), it calls a change guard, which the job scheduler sets to finish every job still running. So jobs can read it without locks.
- **Not for the network** *(the owner asked whether replication needs a flag)*: the table is the server's own working data for jobs and doesn't go over the network. What's sent stays declared once, in each pawn's `TickStateComponent`, which the handshake compares between machines. If snapshots are later built from table columns (section 9), the choice of what's sent still comes from that declaration, so there's never a second list to disagree with it.
- Readers in GDScript: `get_row(slot)` (every column that's on), `get_column(name)` (one column as a packed array), `get_column_names()`, `is_column_on(name)`.

---

## 4. Jobs and the scheduler

The owner's design: the main thread runs ticks, and work that doesn't fit overflows to worker threads, with the scheduler learning how long each kind of task takes and spacing tasks so they finish in time. With the adjustments agreed in discussion:

- **Every job declares where it may run:** *main only* (touches nodes or GDScript) or *any thread* (plain data only). Only any-thread jobs ever leave the main thread.
- **A shared queue,** not tasks placed on particular threads. Idle workers take the next job ("work stealing"), which balances itself. Jobs are batches of pawn slots (say 32 to 64 pawns each), so there are enough to spread.
- **Cost estimates** per job kind: a running average in microseconds per pawn, kept by the scheduler. They decide what to defer when over budget (rule 5), and roughly how many batches to make.
- **Due ticks:** each job has a due tick (rule 3). The main thread checks completions at the start of the apply step; a late job is waited for or finished on the main thread, and counted, so overload shows in the numbers.
- **The main thread's budget:** milliseconds per tick for main-only work, measured from the machine (4.1). Main-only work beyond it is deferred by count where it can be: AI decisions wait their turn (a queue in pawn-id order), far-away pawns simulate less often (7).
- **Threads:** the existing `navcore` worker pool (`native/src/worker_pool.*`), grown to take a batch of jobs and wait for them. How many: 4.1.
- **Determinism:** the thread count never changes a result: jobs write only their own slots, and results are applied in entity-id order.

### 4.2 Step 2, as built *(Claude 2026-11-09)*

**The scheduler** (`JobScheduler`, `native/src/job_scheduler.*`), one shared by every job kind (`TickJobs.get_scheduler()`, `assets/scripts/jobs/TickJobs.gd`, static, not an autoload):
- A job kind starts a run: a number of items (pawns) and a function that does items *begin..end*. The scheduler cuts it into batches of about 100 µs of work each, sized from what that kind has been measured to cost (a running average per item), and puts them in one shared queue. Idle workers take the next batch.
- When a result is needed, the job kind calls `finish()`: the main thread runs any batches nobody has taken, then waits for the rest. A run that wasn't done in time is counted as a wait.
- **Workers:** sized to the machine (4.1): logical cores, minus one for the main thread, minus one more when the machine draws the game, at least 1, at most `max_workers` (8 by default). `TickJobs.set_worker_count()` fixes a number (tests do); 0 means none, and every batch runs on the main thread when it's needed, with the same answer. The threads start on the first run.
- **Readout:** `get_stats()`: workers, and for each kind its runs, items, batches, batches the main thread ran, waits, and measured µs per item.
- **Not built yet:** the main thread's budget and deferring work by count (rule 5, 4.1). There's no main-only work to defer until step 5 moves decisions to data, so it comes with step 5. *(v0.6)*
- Nav's tile builds keep their own threads (`WorkerPool`): they're long and come in bursts, and would hold up sensing batches queued behind them. Sharing one pool is for later; on the target machine the two together can mean more threads than cores while tiles stream.

**The first job kind, sensing** (`AISensingJob`, `native/src/ai_sensing_job.*`):
- **What it does on a worker:** for each pawn whose full sensing pass is due, the "who's near me" search in the grid (now read-only, `AIPawnGrid.find_slots`, so many threads can search at once) and how visible each candidate is: distance × angle × detectability, from the one copy of that rule in `ai_sight_rules.h`, which the main-thread check uses too.
- **What stays on the main thread:** the physics rays and recording what's seen (`AIMemoryStore.sight_check_prepared`), because physics rays can't safely run off the main thread. Step 4 moves line of sight into C++.
- **When:** during tick T, each pawn whose full pass is on tick T+1 adds itself to a list (`AISensingManager.tick_sensing`). At the end of tick T (`TickDriver.after_tick`), each asks the job, with where its eyes face, and the job reads the table and starts. The workers have the time between the two ticks. On tick T+1, the pawn's pass takes its result. So this is rule 3 exactly: started on T, applied on T+1, from the copy at the end of T.
- **The same answers:** because the job reads where tick T left every pawn, which is what the pass on T+1 always saw, the results are identical to the main-thread pass, not a tick older. The decision delay agreed in open question 3 isn't needed here. The one difference: something that moves a pawn between ticks (a teleport, a test placing a pawn) isn't seen by that pass.
- **Fallbacks:** a pass with no result for its tick (a pawn that wasn't due, one just spawned, a test calling `full_pass` directly) runs the old way. A pawn that died after asking doesn't ask. Without the C++ library, with `AIMemory.use_native` off, or with `TickJobs.enabled` off, nothing changes from before.
- **Test** (`ai/tests/ai_sensing_job_selftest`):
  - 64 pawns in three teams, with walls and mixed detectability, over six passes: the job's answers equal the main-thread check's exactly, with 0, 1, 2, 3 and the machine's number of workers.
  - A pawn leaving while the job runs waits for the job.
  - A 240-tick fight of 24 goblins in three teams ends exactly the same with the job (3 workers) as without it: every goblin's place, Health and memory. It's first run twice without the job, to show the fight repeats at all.
- **Stress tests** get the section 0 switches: `pawn_stress -- --workers=3 --stretch=1.6` (and `--no-jobs` to compare), `net_stress -- --workers=3 --stretch=1.6` for its server, and `ai_stress -- --no-jobs --workers=`. The stretch slows the main thread only; worker threads and the physics engine run at full speed, so it's a rough guide.
- **Measured** (owner's PC): the job's search and visibility take about 3 to 5 µs a pawn on a worker. At 400 fighting pawns (`pawn_stress`), every sensing batch ran on a worker with no waits; the input phase, where the AI runs, went from 9.39 to 8.65 ms a tick, and all phases from 26.2 to 25.6 (that includes starting the job at the end of each tick). With `--workers=3 --stretch=1.6`: all phases 43.6 to 42.1. `ai_stress`, the AI per tick: 7.46 to 6.94 ms at 400 pawns, 3.52 to 3.19 at 200, about 7 to 9% less. That's what this step can take off: most of sensing that's left on the main thread is the physics rays (about 1.3 of the 2.7 ms at 200 pawns before, `ai_stress --breakdown`), which step 4 moves.

### 4.3 Reference: step 2's classes and functions

**`PawnTable`** (C++, additions; the rest is in 3.1)
- `require_column(name)`: the automatic switch, for a system that reads the column. Stays on.
- `enable_column(name)`, `disable_column(name)`: the manual switch. Disabling a required column warns and leaves it on.
- `add_column(name, type, property, default_value)`: a game's own column: `TYPE_FLOAT`, `TYPE_INT`, `TYPE_BOOL` or `TYPE_VECTOR3`, read from `property`, on once added.
- `is_column_on(name)`, `has_column(name)`, `get_column_names()`, `get_column(name)`: what there is, and one column's values as a packed array.
- `get_row(slot)`: now the core values plus every column that's on.
- For C++ readers: `column_index(name)`, `numbers(column)`, `whole_numbers(column)`, `vectors(column)`, `id_at(slot)`, `key_at(slot)`, and `set_change_guard(function)`, called before anything changes the table.

**`AIPawnGrid`** (C++, additions)
- `prepare(tick)`: on the main thread: refreshes the table for this tick and rebuilds the cells if it changed.
- `find_slots(origin, radius, own_team, exclude_slot, max_results, found)`: read-only, for any number of threads at once: the nearest pawns' slots, ties by slot. `query()` is now `prepare` then `find_slots`, with the same answers.

**`JobScheduler`** (C++, new)
- `set_worker_count(count)`, `get_worker_count()`, `workers_for_machine()`, `set_max_workers(count)`, `get_max_workers()`: how many worker threads (above).
- `finish_all()`: finishes every run still going.
- `get_stats()`, `reset_stats()`: the readout.
- For job kinds in C++: `kind(name, first_guess_usec)` (a kind's number), `start(kind, item_count, function)` (a run; returns a handle), `finish(handle)` (returns once it's done, helping on the main thread), `is_finished(handle)`.

**`AISensingJob`** (C++, new)
- `setup(scheduler, grid)`: what runs it and what it searches. Requires the table's detectability column and sets the table's change guard.
- `add_request(observer, eye_yaw, reach, max_candidates, sight_settings)`: one pawn's pass for the tick after the next `start`.
- `start(tick)`: reads the table and starts the work for the passes on tick + 1; drops the last tick's results.
- `has_result(observer, tick)`, `get_candidates(observer, tick)`: whether there's a result, and its candidates as nodes, for senses other than sight.
- `get_stats()`, `reset_stats()`: requests, results taken, and how many were asked for at the last start.
- For C++: `take(observer, tick, count, eye)`, which `AIMemoryStore.sight_check_prepared` uses.

**`AIMemoryStore`** (C++, addition)
- `sight_check_prepared(job, observer, tick)`: the sight check with the job's candidates and visibility: the rays and the record, exactly as `sight_check` does them. Both share `check_one` and the rule in `ai_sight_rules.h` (`sight_rules::Settings`, `facing_from_yaw`, `visibility`).

**`TickJobs`** (GDScript, new, static)
- `enabled`: off means no jobs, everything the old way. Read when parts are ready.
- `get_scheduler()`: the shared scheduler, or null without the library or with `enabled` off.
- `set_worker_count(count)`, `get_worker_count_setting()`.

**`AISensingManager`** (GDScript, additions)
- `tick_sensing` now also adds the pawn to the list for the job when its next tick is a full pass, and `full_pass` takes the job's result when there is one.
- `_shared_job()` (static): the shared job, made on first use. `_start_job(dt, tick)` (static, on `TickDriver.after_tick`): asks for every listed pawn and starts the job. `_ask_job()`: one pawn's request, skipped in the cases that would find nothing and for a dead pawn.

**`SightSense`** (GDScript, additions)
- `ask_job(job, reach, max_candidates)`: its request, with where the eyes face now.
- `full_pass_prepared(job, tick)`: the full pass from the job's result.
- `_fill_settings()`: its settings in the store's order, which both use.

### 4.1 Sharing the work out by machine *(the owner's request, v0.2)*

The same game runs on 4 cores and on 24, as a dedicated server or as a player hosting while playing. So the scheduler sizes itself to the machine, at start and while running:

- **How many workers.** From `OS.get_processor_count()` (logical cores): that minus one for the main thread, minus one more when this machine also renders the game (a player hosting, or a client), at least 1, and capped by a setting. On the target machine that's 2 workers when hosting while playing, 3 on a dedicated server. On the owner's PC, 22.
- **The main thread's budget, measured.** The tick's length (16.7 ms at 60 Hz), minus what rendering and the physics engine are measured to take on this machine, minus a safety margin. A fast machine gets more room for main-only work; a slow one less. A setting can fix it instead.
- **Cost estimates, measured live.** Each job kind's running average, per pawn, on this machine (4). So a slow machine knows it's slow without being told, and the scheduler plans with real numbers.
- **What gives way first, in order,** when the measured work doesn't fit: far pawns simulate less often (7), then AI decisions wait their turn, by count, in pawn-id order (rule 5), then far pawns' AI thinks less often. Only after all of that does the tick run long, and the game slows down instead of freezing (pawn spec 12.1's overload notes).
- **Shown in a debug readout:** workers, budget, each job kind's cost, and what's being deferred, so a designer can see what a machine is doing.

**What this does and doesn't change:**
- **Timing adapts; results don't, except where the server decides on purpose.** The thread count and the speed of the machine never change a result (rules 2 and 3). What a slower server defers, such as a decision a few ticks later or a far pawn simulated less often, does change what happens, but only on the server, which is the authority. Clients still match the server exactly, because they receive its results.
- **Tests pin the settings** (worker count, budget, deferral off), so they repeat exactly on any machine.
- **Clients size themselves too,** for their own work: rendering, placing remote pawns, predicting their own pawn. They never defer anything the server needs.

---

## 5. Tidying the contract's exceptions

Before AI work moves to threads, the two exceptions in pawn spec 15.1 go:
- `AITargetSelector.force_target` (a taunt) writing into another pawn's AI at once becomes a queued request, applied in the input phase.
- Sensing reads other pawns through the pawn table (3) instead of the nodes.

### 5.1 Step 3, as built *(Claude 2026-11-09)*

- **Forces asked for during a tick wait for the pawn's next AI step.** `AITargetSelector.force_target` (a taunt) and `release_forced_target`, and `AIStateManager.force_state` and `release_forced_state`, called while a tick runs (`TickDriver.is_in_tick()`, from before_tick to after_tick: another pawn's ability, behaviour or hit, say) are queued on that pawn. They're applied at the start of its next AI step (`Pawn._tick_ai`, now `AIContextComponent.run_ai`, `apply_queued`), before anything else and even while possessed, in the order they were asked for. So the result never depends on which pawn went first, and nothing writes into another pawn's AI while it, or a job, might be using it.
- **Called between ticks** (game code, a UI, a test), they apply at once, as before: nothing is running then. So every existing use and test is unchanged.
- **What a queued call returns:** true, meaning queued. A missing state is still refused at once; a weaker force is refused, and logged, when it's applied, as it would have been. *`force_state` wasn't listed in pawn spec 15.1's exceptions but had the same problem, so it's handled the same way.*
- **Sensing** already reads other pawns through the table for its search and visibility (4.2). What it still reads from nodes on the main thread, whether a target is dead or in the tree and the physics rays, is read-only and sees last tick's results (rule 3 of pawn spec 15.1); step 4 takes the rays into C++.
- **Test:** `ai_state_manager_selftest`'s `_test_forcing_during_a_tick`: forces, a taunt and releases asked for from after_simulate wait for the next AI step, and two equal forces apply in the order they were asked for. `ai_stealth_selftest`, `ai_perception_selftest`'s taunt checks and the other forcing checks pass unchanged.

---

## 6. The AI on worker threads

Today the AI is about a third of a fighting pawn's cost.

- **Sensing as a job:** candidates from the grid, then the sight check, writing into the pawn's memory slots.
  - **Line of sight in C++, against the terrain heightmap and props,** instead of physics rays, which can't safely run off the main thread.
    - The terrain is a heightmap already, and a ray against one is cheap.
    - **Props block sight** *(v0.3, the owner's call)*. Each prop that blocks sight gives the sight system simple shapes (boxes, spheres, capsules), kept in C++ in a grid like the pawn grid. By default they come from the prop's collision shapes on a "blocks sight" physics layer, so a designer only ticks a layer; a prop can also list its own shapes. A prop that moves updates its shapes when it moves, applied between ticks like everything else.
    - A ray first walks the heightmap, then tests the shapes in the grid cells it passes. A comparison test checks it agrees with physics rays on a map with props.
    - Collision shapes that aren't simple (a triangle mesh, say) are stood in for by their bounding box, with a warning, unless the prop lists its own shapes.
### 6.1 Step 4, as built *(Claude 2026-11-09)*

**Line of sight in C++** (`SightGeometry`, `native/src/sight_geometry.*`), so the rays run on worker threads with the rest of the sensing job:
- **What it holds:** a copy of every body that can block sight, as the shapes physics has for it, in world space. `TerrainGenerator` (and the nav test terrain) give physics a triangle mesh of jittered points, not a heightmap, so the geometry holds **the same triangles**, and the terrain blocks sight exactly as it blocks a physics ray. Boxes, spheres, capsules, cylinders and world boundaries are tested exactly. Anything else (a convex hull, a heightmap shape) stands in as its bounding box, with a warning once per body, as this section planned for props. *(v0.8: the plan said the terrain was a heightmap and triangle meshes would be bounding boxes; neither fit the terrain we have.)*
- **Layers:** each piece keeps its body's collision layer, and a ray meets only the layers in its sense's `sight_blocking_mask`, as a physics ray does. So a designer makes a prop block sight by putting it on a layer in that mask (layer 1, the world, by default).
- **Kept up to date:** `SightGeometryFeeder` (static, `assets/scripts/ai/senses/`) adds every body in the tree on first use, then follows the tree: bodies entering and leaving, collision shape nodes added to or taken from a body. The geometry itself notices, once a tick (`sync`), a body that moved or changed layer, and a shape resource that changed, such as a terrain chunk's triangles after an edit. Changes wait in a list until `sync`, which runs on the main thread and calls the scheduler's change guard first, so the geometry never changes while a job reads it.
- **Fast enough:** a grid of 4 m cells over the ground, each with the lowest and highest point of what's in it, so a ray skips cells it passes over; very large pieces (a 400 m floor) are in a short list every ray tests. A ray costs about the same as a physics ray did (1.3 µs either way, called from GDScript), but runs on a worker.
- **What's left out:** areas, which sight's rays never stopped at, and pawns, which move every tick. A sense whose mask includes the pawns' own layer keeps physics rays on the main thread, as before (`AIMemoryStore.check_one`).
- **Where it's used:** both sight checks, so they still agree exactly: the sensing job tests the ray on a worker (a candidate's `ray`), and the main-thread check (refreshes, and passes with no job result) tests it there. `SightGeometryFeeder.enabled` off goes back to physics rays.

**Death as plain data:** C++ used to ask each pawn `is_dead()` through GDScript, for every candidate and every remembered entry: about a third of sensing's main-thread time. Now `Pawn.dead` is a plain value the Death ability keeps current (`AbilityBase._running_changed`, called from the `ticks_left` setter, so rollback updates it too), `is_dead()` returns it, and C++ reads the property.

**What's still on the main thread:** recording what was seen into each pawn's memory (about 19 µs a full pass at 200 pawns, roughly 0.6 µs a candidate), forgetting, and the small GDScript cost of each pawn's sensing turn. Writing memory from workers would clash with anything reading memory between ticks (the arena's readouts, debug tools), so it waits for step 5, where decisions read memory as data too. So sensing isn't yet fully off the main thread, as this step's check in section 10 asked.

**Tests:**
- `ai/tests/sight_geometry_selftest`: 20,000 random rays over hilly terrain and 160 props (rotated boxes, spheres, capsules, cylinders, on two layers, with three kinds of mask), 29% of them blocked: line of sight agrees with physics rays on **100%**. And it keeps up as bodies are added, moved, resized, put on another layer and removed, and as the terrain is edited and freed.
- `ai/tests/ai_sensing_job_selftest`: with the geometry too, the job's answers equal the main-thread check's with every worker count, and remember exactly what physics rays did.
- Every other suite passes unchanged, the stealth tests with their walls included.

**Measured** (owner's PC): `ai_stress`, the AI per tick: 6.11 ms at 400 pawns against 7.54 with no jobs and physics rays, and 2.52 against 3.30 at 200: about a fifth less. Sensing alone at 200 pawns: 1.48 ms, from 2.67 before step 2. `pawn_stress`, 400 fighting pawns: the input phase 8.11 ms against 9.40, all phases 27.1 against 28.4; with `--workers=3 --stretch=1.6`, 45.4 against 46.3. Every sensing batch ran on a worker, with no waits.

- **Thinking as data ("considerations"):** a behaviour's score as a list of inputs (distance to target, awareness, health, time in state...), each through a `Curve` and a weight, multiplied together. Computed in jobs.
  - This is how the AI spec already treats scores, written down as data instead of code. Jitter, persistence and interrupts stay as they are (pawn spec 10.7).
  - A behaviour that overrides `score()` in GDScript runs on the main thread, and a test checks both paths agree for the built-ins.
- **Behaviours' ticks** (Chase re-aiming, Attack pressing) stay main-thread GDScript for now: they run every 5 ticks and cost little.
- **Decisions apply one tick later** than today (due delay 1): about 17 ms more reaction time. *(v0.3: agreed by the owner.)*
- Guess: the main thread's AI cost per fighting pawn from about 23 µs to about 3 to 5 (gathering and applying).

---

### 6.2 Step 5 revisited: AI decisions in C++ on the workers *(agreed with the owner, Claude 2026-11-17)*

**Why now.** Step 5 was set aside (v0.9) when decisions cost about 0.7 ms a tick at 200 pawns. Measured on 2026-11-17 with the mass
battle at 600 fighting pawns (headless, after the C++ bundle), the AI is the largest cost in the tick: 7.4 of 23.2 ms. Deciding
3.05, sensing's main-thread part 2.15 (recording what was seen into memory), behaviours acting 1.14. It grows with every pawn, and
it all runs on the main thread while the worker threads mostly wait. The C++ bundle's lesson applies: the crowd mover's batch
(every pawn in one call, on the workers) halved its cost, while code that calls C++ once per pawn from GDScript barely moved.

**The idea: split deciding from acting.** The standard data-oriented pattern (Unreal's Mass AI processors, Unity's DOTS): the
deciding is arithmetic over plain data, so it runs as a batch over every AI pawn on the worker threads; the acting touches nodes,
abilities and paths, so it stays GDScript on the main thread.

```
 tick T, main thread                         between T and T+1, workers                   tick T+1, main thread
 ───────────────────                         ──────────────────────────                   ─────────────────────
 pawns simulate, record    ──► table and ──► sensing job: who's near, sight  ──► results ──► each AI pawn applies its decision:
 behaviours act (GDScript)     memory        decision job: target, state,         per pawn    state / target / behaviour changes,
                                             behaviour scores and the pick                    then the running behaviour acts
```

**The owner's calls (2026-11-17):**
- Decisions only: target, state and behaviour pick. Behaviours keep acting in GDScript. Decisions apply one tick later (open
  question 3).
- **Each pawn decides for itself** (safer for more kinds of game than group or squad decisions), whichever language makes the
  decision.
- **C++ is the main path; GDScript is a dormant backup** *(the owner, 2026-11-17: "GD script is there as a backup and should be
  dormant unless things are broken. C++ is main")*. Once the batch's answers are used (5e), every pawn's decision is made in C++ and
  GDScript's decider doesn't run at all; it takes over only without the C++ library, or when switched to by hand to find a fault.
  Until then the batcher ran in shadow mode, checking C++ against GDScript; since 5c, `AIDecisionModule` decides in C++ and `--ai-shadow` keeps the check.
- **Data in, data out.** C++ never calls GDScript while deciding: it reads a small set of per-pawn columns and writes its answers
  to an array. No behaviour is written in C++.
- Shadow tests first, at normal size (does it work) and at stress (where it breaks).
- The GDScript decider stays as the backup: the fallback without the C++ library, and the reference the tests compare with. Its
  cost matters only when it runs, so speed work goes into the C++ path.

**Measured on the way (2026-11-17, 600 pawns):**
- Choosing between behaviours in C++ costs 0.2 to 0.4 µs a decision; GDScript about 50 µs. Nearly all of GDScript's cost is
  collecting what the choice needs: availability checks, `AbilityManager.can_start`, state checks, and reading settings from each
  behaviour node.
- A pawn decides every `decision_interval_ticks` (15, four times a second) and at events (state changes, hits, swings coming,
  behaviours finishing). About 54 decisions a tick at 600 pawns. Deciding twice a second (30) saved only about 20% (3.3 to 2.6 ms
  a tick), because events drive about 40% of decisions in a fight. The fight went about the same. The interval stays 15 for now;
  it becomes one of the settings a significance manager scales with load and distance (section 6.3).
- Behaviours' ticks cost about 1.3 ms a tick, most of it Chase re-aiming and Go To Point checking whether it has arrived.

**Conditions: availability as data** *(the owner: "data as IO for C++ looks like the winning move")*. Utility AI's usual answer
(the Infinite Axis Utility System's "considerations"): a behaviour says when it may run with a list of small checks over named
inputs, and C++ knows only the kinds of check, never the behaviours.
- **Inputs** (`AIInputs`, one per pawn, `context.inputs`): named numbers with a slot each, the same slots for every pawn, so a
  crowd's inputs are one table. Built-in ones are worked out once per decision from what the AI already knows (target distance,
  the most aware memory entry, an unknown attacker's hit, a swing coming, the distance to the nearest node in a group, whether an
  action could start). A game adds its own by writing them when they change (`set_input(&"morale", 0.4)`). Names starting
  `ticks_` are times, converted to the match's rate like every AI setting.
- **Conditions** (`ai/conditions/`, Resources made in the inspector): `AICompareCondition` (an input against a number or another
  input), `AIChanceCondition` (a replayable roll, optionally once per event, such as once per swing), `AIAnyCondition` (any one of
  a list). All of a behaviour's conditions must pass.
- **Score curves** *(replaced 2026-11-27 by modifier curves: pawn spec 10.13, AI_SCORING_PROPOSAL.md)*: a behaviour modifier can follow a drawn
  curve over an input or over time, from -1 to 1, scaling its multiply and add; both deciders read the same baked table.
- **Each built-in behaviour builds its own conditions from its settings** (Attack: target within its swing's reach minus
  `approach_margin`; Parry: a swing coming and a roll under `parry_chance`), and a designer adds more in the inspector
  (`conditions`, curved modifiers) without code. Nothing about a particular behaviour is in C++.
- **Behaviours with their own code** (a game's behaviour that overrides `is_available` or `score`) still work everywhere. The
  batch asks GDScript for their answers, as shadow mode does today. A mixed brain costs a little more; that's for a later pass.
- **"Could this action start?"** is the input `action_ready/<action>`, kept up to date by events *(the owner: "event based seems to
  be better overall where applicable")*: the AbilityManager counts every change that can affect it (`readiness_version`: an
  ability starting, finishing or being cancelled, a cooldown or combo window running out), and the input is asked again only
  after one. An ability whose readiness follows the body (Jump needs the ground) says so (`ready_follows_body`) and is always asked.

**Event wake-ups for behaviours.** A running behaviour sleeps until something it waits for happens, the observer pattern Unreal's
ability tasks and behaviour-tree "wait" nodes use, instead of checking every few ticks: arriving at the end of a path, an ability
on its action finishing or being cancelled, or a tick it asked to be woken at (the end of a pause). `tick_interval_ticks` stays as
the longest it sleeps, a safety net. The one doing the watching already watches (the navigation manager follows the path; the
ability manager runs the swing's timer), so telling the behaviour costs one signal per event, rather than one check per pawn per
tick. Chase stays on its interval: following a moving target is regular work.

**The data the batch reads**, all of it plain:

| What | Where it lives | Built |
|---|---|---|
| Each pawn's inputs | `AIInputs` (GDScript now; worked out in C++ from memory and the pawn table in 5d) | 5b |
| Memory: awareness, certain, last seen, last known position | `AIMemoryStore` (C++) | before |
| Position, facing, team | the pawn table | before |
| The brain: behaviours, their settings, conditions and curves | `AIBehaviourManager.describe()`, added once per brain | 5a, 5b |
| Each pawn's decision state: running behaviour and since when, cooldowns, and the numbers its behaviour modifiers leave *(2026-11-25: persistence and its masks are gone, pawn spec 16.10 step 6a)* | `AIBatchDecider`'s pawn rows (C++), kept in step by events | 5c |

**Built differently from the plan (2026-11-18):** C++ decides one pawn at a time, at the moment GDScript decided (`decide_pawn`), not in
a batch applied the next tick. The C++ call costs a microsecond or two, the same-tick timing keeps decisions exactly as they were, and
the comparison with GDScript stays exact. Batching onto the worker threads (5e) is worth it only for work that's heavy in C++; it's
measured before it's built.

**Per-pawn persistence masks** *(the owner, 2026-11-18: hooks now, uses later. 2026-11-25: gone with persistence, pawn spec 16.10 step 6a; a behaviour modifier reshapes one pawn's behaviour instead)*: a pawn's own fade multiplied with a behaviour's
persistence fade (`AIBehaviourManager.set_persistence_mask`, `AIBatchDecider.set_persistence_mask`), so something can reshape one
pawn's persistence without changing the brain the others share. A mask whose script has its own `value_at()` makes the pawn a special
mind.

**Determinism.** Results never depend on the number of threads or their timing. Pawns are decided in pawn-id order; each pawn's
result depends only on the data from the end of the last tick. Random numbers are a hash of the pawn's seed and number, the tick
and what they're for, worked out the same in C++ and GDScript. Parry's roll is once per swing, keyed by the swing's start tick and
the attacker's pawn number (it was the attacker's instance id, which differs between runs).

**Build order** (replaces step 5's row in section 10):

| # | Step | Must show | Status |
|---|---|---|---|
| 5a | Timings per state, behaviour and sense; a recorder of decisions; `AIBatchDecider` choosing from given answers; shadow mode | The same choices as GDScript, at 150 and 600 pawns | **Built 2026-11-17**: 100% agreement, 0.2 to 0.4 µs a decision in C++ |
| 5b | Inputs, conditions and score curves in GDScript and C++; the built-in behaviours as conditions; `action_ready` kept by events; event wake-ups | Shadow mode agrees with every decision; gathering a row costs less | **Built 2026-11-17**: every decision agreed (290 989 at 600 pawns, 72 461 at 150); a row 33 µs to gather (was 45); GDScript's own deciding about the same (50 µs a decision against 46); Go To Point's ticks a ninth as many |
| 5c | Each pawn's decision state in C++; C++ makes the decisions (the main path), GDScript the backup: the pawn's `decides_in`, the game mode's override (`AIDecisionModule.decider`), special minds and a missing library to GDScript, F10 to switch | Shadow agreement from C++'s own state; C++ driving plays the same game as GDScript | **Built 2026-11-18**: every decision agreed (1 461 in a real fight); the same 1 164 changes of behaviour driving from C++ as from GDScript |
| 5d | Inputs worked out in C++ from memory and the pawn table; target and state rules in C++ | The same targets and states as GDScript | **Part built 2026-11-18**: the memory-based inputs, and every fact written through when it changes (the owner's call), so a decision gathers nothing: choosing 1.15 ms a tick at 600 pawns (GDScript 2.67); target and state rules parked (the owner's call 2026-11-18: about 0.85 ms a tick for another set of twin rules; ROADMAP.md) |
| 5e | The decision job on the workers, chained after sensing; the batch's answers used (opt-in), applied the next tick | Identical results with 0 to N workers; main-thread AI time down | |
| 5f | Deferral by count when the tick runs out of time (rule 5): decisions wait their turn in pawn-id order | Graceful overload in the 600-pawn battle | |

### 6.3 Later: one place for scaling work to load *(the owner's idea, 2026-11-17; not built)*

Today several systems each scale their own work: the AIActivationManager's tick steps by distance, TickDriver's load ladder, the
crowd mover's choices, the decision interval. The standard pattern is a **significance manager** (Unreal has one by that name): one
place works out how much each pawn matters (distance to players, on screen, in a fight) and how much time the tick has to spare,
and each system reads its level from it: tick step, decision interval, movement, visual detail, replay detail. A dynamic decision
interval belongs there rather than in the AI. To design when the per-system rules have settled. *(2026-11-18, the owner's
question: with it, an event scheduler, a timer wheel pawns book their next jobs into, so a pawn with nothing due doesn't run its AI;
see ROADMAP.md.)*

## 7. The tick rate, chosen per match *(v0.4)*

**The owner's call:** for tier 1, the tick rate is decided before a match starts, so every machine is in step from the first tick. It doesn't change during the match.

- **Who decides:** the game, through the existing project setting (`project_base/network/tick_rate`), or a dedicated server at start-up. A server can pick from the machine it's on, measured as in 4.1: say 60 where the work fits, 30 where it doesn't. Clients learn the rate in the handshake and use it.
- **Settings counted in ticks keep ticks,** as the owner prefers for AI timings, at a **reference rate of 60**. Each one is converted once when the match starts: ticks used = round(setting × rate ÷ 60), at least 1 where the setting is above 0. So an 8-tick wind-up is 8 ticks at 60 and 4 at 30, the same 0.13 s either way, and a designer tunes in the same numbers whatever a game's rate.
  - There are 38 such settings today, across the AI, abilities, resting and the netcode. Each gets its conversion in the one place it's read, through one helper on `TickDriver`.
  - Rounding: a setting that doesn't divide evenly is up to half a tick off at 30 (8 ms). Settings that must stay exact can be chosen as even numbers.
- **Things sized in ticks become sized in time:** the rollback history (64 ticks at 60 is about 1 s, so 32 at 30), lag compensation's history, the snapshot interval, which already comes from the rate.
- **Ability durations and cooldowns** are already in seconds, converted to ticks, so they need nothing.
- **Tests:** the network tests and `pawn_stress` run at 30 as well as 60; a check that a sample of converted settings last the same time at both.

### 7.2 Step 6, as built *(Claude 2026-11-09)*

- **Choosing the rate:** `TickDriver.tick_rate`, the project setting `project_base/network/tick_rate`, or, for a dedicated server at start-up, `-- --tick-rate=30` after Godot's own arguments, which wins over the setting. The server sends its rate in the handshake (this was already there), so clients run at it before anything spawns. It isn't changed during a match.
- **Physics steps at the tick rate:** `TickDriver.physics_follows_tick_rate`, on by default, sets Godot's physics rate to the tick rate whenever the autoload's rate is chosen. So at 30 there's one physics step per tick, not two, which is what the 500-unit estimate (0.1) assumed. Pawns are drawn between ticks already. Turn it off to keep physics at the project's rate with ticks at another.
- **Settings counted in ticks** are written for 60 a second (`TickDriver.REFERENCE_RATE`) and converted where they're read, with `TickDriver.ticks_at_rate()`: round(ticks × rate ÷ 60), at least 1 above 0; 0 and -1 keep their meanings; at 60 nothing changes. Converting where they're read, rather than once at match start, can't go stale and is one call. Converted:
  - AI: `decision_interval_ticks`, `sense_interval_ticks`, `refresh_interval_ticks`, sight's `max_gain_ticks`, memory's two fade delays and `continuous_sighting_ticks`, `FadeProfile`'s `hold_ticks`, `fade_ticks` and `half_life_ticks` (in GDScript, and in the C++ memory store through `set_tick_rate`), behaviours' `cooldown_ticks`, `min_run_ticks` and `tick_interval_ticks`, Chase's `repath_ticks`, Look Toward's `look_ticks`, Search's `pause_ticks`, Wander's two pauses, the hit-memory settings (through `AIContextComponent.was_hit_within`), the hold of a forced state or a forced target (taunts);
  - abilities: MeleeAttack's `windup_ticks`, `hit_ticks`, `recovery_ticks` and `knockback_ticks` (the other abilities' durations and cooldowns were already in seconds);
  - the pawn: `rest_check_ticks` (now `sleep_check_ticks`), and the missing-input hold and fade (the pawn's own or `NetworkSession`'s).
- **Amounts per tick** go the other way, with `TickDriver.per_tick_at_rate()` (× 60 ÷ rate): sight's `fill_rate`, so awareness fills at the same speed per second.
- **Left in whole ticks, on purpose:** the netcode's lead, resync and dilation margins (`lead_margin_ticks`, `resync_*`, `dilation_margin_*`). They measure how many whole ticks early inputs arrive; scaling 1 and 2 at 30 would make both 1. At 30 a tick is already twice as much time. *(This differs from the plan above, which counted them among the settings to convert.)*
- **Sizes in ticks** (the rollback history, 64 ticks, and hit history) are left as they are: at 30 they hold 2 s instead of 1, only a little more memory. Lag compensation's limit, interpolation and the snapshot interval were already in seconds or from the rate.
- **Tests:**
  - `singletons/tests/tick_rate_selftest` (new): the conversions; physics following the rate; a sample of settings lasting the same time at 30 and 60 (the swing 0.4 s at both; every one within half a tick); the C++ and GDScript memory stores fading exactly alike at 30; and a goblin becoming certain of someone in front of it in 0.67 s at 60 and 0.63 s at 30.
  - Every suite runs at 30 with `-- --tick-rate=30` (network tests pass it on to their machines, `NetRun`). The suites that check exact tick counts at 60 (ability, combat, pawn, state manager, behaviour manager, perception, fade profile, rollback) pin the reference rate, as section 4.1 says tests pin their settings; the rest run at 30. `net_pawn_selftest`'s settling window is now in seconds.
- **Measured:** `pawn_stress`, fighting, as the target machine (`--workers=3 --stretch=1.6`): a tick costs about the same at either rate (500 pawns: a physics frame of 53.8 ms at 60, 55.8 at 30; 400: 42.3 and 45.3), so a second costs half as much at 30. That's about 300 fighting pawns in a 33 ms tick at 30 on the target machine, against about 155 in 16.7 ms at 60: twice as many, but not 500. The estimate in 0.1 (about 62 µs a unit after steps 1 to 7) was optimistic: this measures about 112 µs a pawn a tick on the target machine, though `pawn_stress` pawns also save their inputs every tick, which a real server skips. Reaching 500 needs the other levers in open question 7: built-in abilities in C++ and a cheaper `move_and_slide` (step 9).

### 7.1 Later: rates that change during play

*(Claude 2026-11-16: per-pawn rates for distant units, and the whole game's AI dropping under load, are built: pawn spec 8.21. The whole game changing its tick length mid-match is still later.)*

**Not tier 1** (the owner's call, v0.4). Kept here so tier 1 doesn't get in their way.

- **The whole game changing rate mid-match** needs every running timer and setting rescaled on the same tick on every machine, announced ahead, and a rollback history that can hold ticks of two lengths.
- **Per-pawn rates for distant units** (simulation level of detail): pawns far from every player simulate every 2nd or 4th tick with a longer step, and past a cutoff they pause, which `NetworkEntity.set_paused` and `AIActivationManager` already do. Safe for the netcode, because only the server simulates them.
- **Levels of abstraction** beyond that, such as resolving a distant fight by numbers instead of simulating it, depend on the game.

**They overlap where it counts.** Both rates that change and per-pawn rates need **timers that can advance by more than one tick at a time**: a pawn simulated every 2nd tick moves its timers on by 2, and a game switching from 60 to 30 rescales them. Tier 1's conversion at match start (7) is the first half of that, done once: every tick-counted setting already passes through one helper that knows the rate. So the later work changes how often that helper is used, not every system that uses it.

---

## 8. Crowd movement for AI units *(after tier 1)*

*(v0.3: the owner's call, "no crowds yet". Kept here as the plan for later; nothing in tier 1 depends on it.)*

This is the step that takes `move_and_slide` off the main thread for AI units, and the largest lever past 500.

- **AI units in big fights move as plain data:** steering along the nav mesh, separation from neighbours through the grid, and ground height from the terrain heightmap, in C++ jobs. No `CharacterBody3D` while in crowd mode.
- **Two ways to build it:**
  - **Detour's crowd module** (`DetourCrowd`, already in `native/thirdparty/recastnavigation`, not yet compiled): proven local steering and avoidance on the nav mesh, made for hundreds of agents. It isn't built to give identical results on two machines, which only matters if clients predicted crowd units. They don't (rule 1).
  - **Our own steering:** simpler, fully ours to make repeatable, more work. Flowfields fit here later, for many units heading to one place. The owner placed flowfields after t0.
- **Players and possessed units keep full pawns.** Possessing a crowd unit swaps it to a full pawn at the same position and velocity, and letting go swaps it back.
- **Abilities in crowd mode:** a small fixed set as data (walk, attack, knockback, death). Custom abilities need a full pawn. Open question 1.
- **Collisions with players:** crowd units treat players as agents to avoid. The player's body bumps into crowd units through a light physics shape each unit keeps, moved with it.
- **The network doesn't change:** crowd units still send position, velocity and yaw in snapshots.
- Guess: simulate for an AI unit from about 22 µs to 2 to 3 on the main thread (gather and apply), with the rest spread across workers.

---

## 9. Network work per client

- **Interest management** (relevancy): each client gets only the pawns near it, or that matter to it. That cuts bandwidth, about 0.9 KB/s per pawn per client today (netcode spec 14.1), and makes each client's snapshot its own job.
- **Per-client snapshots on workers:** gathering and encoding (`NetCodec`) per client, in parallel.
- **Delta compression** (sending only what changed) after that, from netcode spec step 4.
- **Clients:** placing remote pawns in one C++ batch call, like the recorder: about 8 µs to about 1 per remote pawn (guess).

---

## 10. Build order

Each step ends with tests passing on Windows and Linux, and the measurement it names.

| # | Step | Must show |
|---|---|---|
| 1 | **Pawn table**, `AIPawnGrid` built from it (3). **Built 2026-11-09 (3.1)** | Nothing behaves differently: every suite passes; `pawn_stress` costs no more than 1 µs per pawn extra. *Measured: 0.3 µs per pawn; every suite passes* |
| 2 | **Job system and scheduler** in `navcore`: batches, due ticks, cost estimates, the main thread's budget, late-job counting, sizing to the machine (4, 4.1). One job kind to start: the sight checks. `pawn_stress` and `net_stress` get the slower-CPU stretch and worker cap (section 0). **Built 2026-11-09 (4.2), with the table's columns (3.2); the budget moves to step 5** | The same results with 0, 1, 2, 3 and N worker threads, compared exactly; `ai_stress` main-thread time down. *Measured: identical with every worker count and in a whole fight; the AI's main-thread time 7 to 9% less (`ai_stress`); the rays, most of what's left, go in step 4* |
| 3 | **Contract exceptions tidied** (5). **Built 2026-11-09 (5.1)** | `ai_stealth_selftest`, taunt tests unchanged. *Unchanged, and a new check of forces asked for during a tick* |
| 4 | **Line of sight in C++, against the heightmap and props** (6). **Built 2026-11-09 (6.1), against the terrain's own triangles** | Agrees with physics rays on a map with props, in a comparison test; sensing fully off the main thread. *Agrees on 100% of 20,000 rays; the AI's main-thread time about a fifth less; recording what's seen is still on the main thread, for step 5* |
| 5 | **Considerations as data** for the built-in behaviours (6), and the main thread's budget with deferral by count (4, 4.1; moved from step 2 in v0.6). **Set aside for now (v0.9, the owner's call).** *Revisited 2026-11-17 and agreed: AI decisions in C++ on the workers, in steps 5a to 5f (6.2); 5a to 5c built, 5d in part* | Scores equal to the GDScript ones on recorded situations; decisions off the main thread; ~235 → ~350 fighting pawns (guess) |
| 6 | **Tick rate chosen per match** (7): the reference-rate conversion for the 38 tick settings, history sized in time, the rate in the handshake. **Built 2026-11-09 (7.2)** | Every suite and network test passes at 60 and at 30; converted settings last the same time at both |
| 7 | **Interest management and per-client snapshots on workers** (9) | Bandwidth per client and server snapshot time in `net_stress` |
| 8 | **Client batch placement** (9) | Client cost per remote pawn in `net_profile` |
| 9 | **The other levers for 500** chosen in open question 7 (0.1): built-in abilities as data, a cheaper `move_and_slide` | 500 fighting units on a 4-core dedicated server at the chosen rate, measured with the slower-CPU stretch and 3 workers (section 0) |
| — | After tier 1: crowd movement (8), rates that change during play and per-pawn rates (7.1) | — |

Steps 1 to 5 are mostly independent of the crowd decision (open question 1), so they can start as soon as this is agreed.

---

## 11. Open questions

| # | Question | Claude's suggestion |
|---|---|---|
| 1 | Should AI units in big fights drop full physics for crowd movement (8)? | **Settled 2026-11-09:** not yet. No crowd movement in tier 1 |
| 2 | Line of sight from the heightmap only, ignoring props? | **Settled 2026-11-09:** no, props block sight (6) |
| 3 | AI decisions one tick later than today (about 17 ms)? | **Settled 2026-11-09:** yes |
| 4 | The target? | **Settled 2026-11-09:** a dedicated server on the target machine (section 0), aiming at 500 fighting units. How: open question 7 |
| 5 | Detour's crowd module or our own steering for crowd movement (8)? | After tier 1, with crowd movement |
| 6 | The scheduler's main-thread budget: a fixed setting, or measured from the machine? | Measured, as in 4.1, with a setting to fix it. *(v0.2: the owner asked for sharing work out by machine.)* |
| 7 | Which levers reach 500 (0.1)? | *v0.4: the tick rate per match is in (7); per-pawn rates are later.* Built-in abilities as data in C++ too, and a cheaper `move_and_slide` for headroom. Steps 1 to 8 don't depend on the answer |
| 8 | Tick settings at a reference rate of 60, converted at match start (7)? | Yes: designers keep thinking in ticks, and the numbers mean the same time at any rate |
