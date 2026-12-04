# Roadmap

*Written by Claude (claude-opus-5-5), 2026-11-16, from the owner's decisions. Kept up to date as plans change; each item's detail lives in its own spec.*

## Now

**The pawn redesign is finished** (item 5a below): all eleven steps of pawn spec 16.10 built by 2026-11-30, the last two being units and content ([UNITS_PROPOSAL.md](pawn/UNITS_PROPOSAL.md)). The 2026-11-28 snapshot [PAWN_CHECKPOINT.md](pawn/PAWN_CHECKPOINT.md) is kept as history.

**Current work, by department** (2026-12-02): gameplay-net, the netcode review to-dos and save/load steps 2 to 5 (To-do below) and the C++ side of effects; animation, foot IK and the head look (built), then tuning; VFX, graphics quality settings and a polish pass before the first playtest; UI and dialogue, the HUD and menus (built) and audio's next steps (occlusion, the mix: [AUDIO_SPEC.md](audio/AUDIO_SPEC.md)); art, characters and their handbooks ([docs/art/](art/README.md)).

**Diagnostics v0** *(built; was "Now" from 2026-11-16)* *(the owner's call, 2026-11-16: "make a v0 diagnostic suite next", before the roadmap below, so that work is measured as it goes)*. **Built** (docs/diagnostics/DIAGNOSTICS_SPEC.md), with replay safeguards (replay spec 3.1). Next: the owner's run at their workstation, with the editor and 3 instances, to read the session logs. It comes first because the mass battle's frame rate in play (under 30 fps from the editor, with 3 instances) couldn't be reproduced outside the editor, and a proper set of tools is needed to see where the time goes wherever the game runs.

Owner's decisions, 2026-11-16:
- **Diagnostics hook into replay v0.** The replay's recorder and writer thread also store the diagnostics, so one recording holds the game and its performance, side by side.
- **Recordings and session logs are always on** in debug builds.
- **One key per panel,** for readability, in a smaller font that doesn't overlap.
- **Switched on through a project setting** with a release override, so release builds leave diagnostics out.
- **The performance baseline check runs on request.** Claude suggests a run when one is warranted.

## Next: the agreed roadmap, in order

1. **Abilities made of steps, and hits through the AbilityManager** (pawn spec 13 #3, and the 2026-11-15 discussions):
   - Unreal's stepwise ability-task pattern: each ability tracks its current step, with cancel windows per step
   - a TurnToFace step that uses a TurnSpeed stat, with a default in each ability
   - combo follow-ups gated by a tag the basic attack's timed effect switches on
   - a slightly longer basic attack cooldown
   - hit interceptors replacing the parry and dash special cases (pawn spec 14, "Shortcuts to redo") *(built 2026-11-17, pawn spec 8.23; state tags wait for the stats and mechanics pass)*
2. **Slimming the pawn** (M1 to M6). The pawn keeps the body and its tick order, its part references and its general flags:
   - **M1** *(built 2026-11-16)*: a TeamRegistry module; the sleeping and frozen renames; the AI's ordered step moved into AIContextComponent. Each part cleaning up on `died` itself moved to M3, which moves the signal
   - **M2** *(built 2026-11-16)*: a `keeps_world_loaded` flag on the pawn, with distances from the GameMode (`PawnDefaultsRes`), and the chunk streamer, nav feeder and replay reading pawns through the source contract *(2026-11-19: replaced by a `PawnStreamingSource` part, state store step 3)*
   - **M3** *(built 2026-11-16)*: hits, death and their signals on the AbilityManager, each part cleaning up on `died` itself (pawn spec 8.16). Parry and dash as hit interceptors stay with the ability-steps work
   - **M4** *(built 2026-11-16)*: input and possession on the ControllerManager, which stays optional and is added by default; abilities read input through helpers (pawn spec 8.17)
   - **M5** *(built 2026-11-16)*: one camera per player, on the PlayerController, attaching to a CameraMount on the pawn (pawn spec 8.18)
   - **M6:** a VisualSmoother (folded into animation v0's visuals manager); detectability as a stat, mirrored into the pawn table (C++) *(Claude 2026-11-17: the stat and its mirror built with the C++ bundle. 2026-11-19: the VisualSmoother built; 2026-11-21: `VisualPlacer` places every drawn body in one pass, C++ `VisualPlacement`)*
   - **Optional C++ bundle with M6:** stat columns in the pawn table, the per-pawn tick step from distance in whole chunks, and replay motion packing in C++ *(built 2026-11-17, the C++ bundle)*. The tick step stayed in GDScript, counted in whole rings of chunks: it's a few sums per pawn, spread over frames
   - **Also in the C++ bundle** *(the owner's call, 2026-11-16: everything that needs a rebuild goes in one batch)*. *Claude 2026-11-17: all built, in four stages (the owner: "begin and continue through all stages"); passed on Windows and Linux. Notes below each item.*
     - updating godot-cpp from the 4.4 bindings to 4.7 (10.0.0-stable, already fetched; `api_version=4.7`, then `compatibility_minimum = "4.7"` in `bin/navcore.gdextension`) *(built 2026-11-17, the C++ bundle)*: three small source changes (an include for `Ref`, `Math::PI` and `Math::TAU`)
     - the tile commit fix (navigation and terrain track below) *(built 2026-11-17, the C++ bundle)*: nav_selftest's `_test_remade_tile_builds_once`, which fails without the fix
     - a partial flag for paths found without links: `find_path_now` gives only points, so `NavigationManager.is_partial()` is false with `use_links` off. One method giving `{points, link_ids, partial}` either way. *(built 2026-11-17, the C++ bundle)*: `NavServer.find_path_now_result(from, to, tier, use_links)`
     - *(Claude 2026-11-16, the owner's call)* the delta snapshots' change check in C++: `NetworkSession._delta_entity_bytes` compares each entity's state list with its baseline and builds the masks in GDScript, which raised the host's snapshot sending from 1.9 to 2.3 ms a tick at 154 pawns (netcode spec 11.4.1). A `NetCodec` method taking both lists and returning the encoded delta, with `net_codec_selftest` comparing it to the GDScript one *(built 2026-11-17, the C++ bundle)*: `NetCodec.delta_state`, giving the state lists to send; the rest of the entry is encoded as before
     - *(Claude 2026-11-16, the owner's call in the code audit: walls belong in navigation)* the crowd mover's wall check against the navmesh, Detour's `moveAlongSurface`, so nav walking stays on the navmesh like Unreal's NavWalking and works for any pawn, shaped or not (today: a sweep of its collision shape, and a pawn with none moves by physics) *(built 2026-11-17, the C++ bundle)*: in `CrowdBatch`. A pawn walks along the nav mesh only where its nav tier's radius covers its body; otherwise the physics sweep, with a warning to set the tiers' radii. *Claude 2026-11-17, the owner: "turn it on by default":* nav's default `agent_radius` (tier 0) is now 0.4 m, the default pawn's, so the samples walk the nav mesh. Heroes (0.6 m) still use the sweep, since t0 builds only tier 0. Walls and props reach the nav mesh through `BodyNavFeeder` (boxes only); the mass battle has two walls at its centre
     - *(Claude 2026-11-16, the owner's call)* the crowd mover's batch in C++ (pawn spec 8.22): `CrowdMover._move_batch` takes plain lists already, so a C++ version takes the same, with its rays against `SightGeometry`'s copy of the ground instead of the physics world, on the job scheduler's worker threads. The GDScript batch costs about 10 microseconds a pawn (0.9 ms of 1.35 at 130 pawns is GDScript) *(built 2026-11-17, the C++ bundle)*: `CrowdBatch`, with the ground from `SightGeometry.ground_at`
     - *(Claude 2026-11-16)* swing hit checks through the pawn grid (`AIPawnGrid`) in C++ instead of physics sphere queries *(built 2026-11-17, the C++ bundle)*: `AIPawnGrid.find_touching`, exact against each pawn's capsule where it is now; a swing that rewinds pawns (a player's, with lag compensation) still uses physics
     - *(Claude 2026-11-17, from the wider code audit; the owner kept C++ out of that round)* pawn paths through the budgeted queue across links (`PathQueue` with `use_links`), so a mass repath is spread over ticks instead of all on the main thread at once; bounds and null checks on `AIMemoryStore`'s `*_at` functions, `NavServer` with no tier radii and `TileManager`'s dirty rectangles; fewer engine calls per sensed candidate after the sensing job; one `state_encoding.h` for the encoding rules the codec and the recorder each copy; one connection per shape in `SightGeometry` (Godot counts a function as connected whatever is bound to it, checked in 4.7, so a second body sharing a shape isn't watched today); the sensing job's mutation guard on the table, grid and geometry themselves; `SightGeometry.sync` skipping static bodies; tile builds editing span columns in place; a terrain edit dirtying only the nav tiles it touches *(built 2026-11-17, the C++ bundle)*. Notes: paths go through the queue only beyond `NavigationManager.paths_now_per_tick` (8) a tick, so small scenes behave as before; the bounds checks print an error and return a harmless value; `state_encoding.h`; `SightGeometry` keeps one connection per shape and checks static bodies every 16 ticks; the guards are a reader list on each (`change_guard.h`); the engine calls per candidate were the ids and layers read again; the span columns are edited in place; a terrain edit passes its area on (`TerrainGenerator.edit_area`)
     - rebuild on Windows and Linux, then the nav, codec and tick_state tests *(built 2026-11-17, the C++ bundle)*: on Linux, in a scratch copy in WSL, with 12 C++-backed suites; the owner's own Linux clone wasn't touched
3. **Tick driver update** (variable tick rate):
   - fine ticks counting at 120, with 60 by default *(left for later, with networking T1.1: not needed for dropping to 30)*
   - per-pawn steps of 2 or 4 by distance, in multiples of the chunk size *(built 2026-11-16, pawn spec 8.21: the AIActivationManager picks them)*
   - the whole game dropping to 30 under load, announced ahead *(built 2026-11-16 as the load ladder: every AI pawn at most every 2nd or 4th tick; players' pawns every tick, so no announcement is needed)*
   - *(Done 2026-11-16, after the owner's 6 fps playtest.)* Catch-up is capped at 3 ticks a frame, and Godot's own physics-step limit follows TickDriver's, which was the real cap (8) before, with nothing dropped. Dropped time shows in diagnostics.
   - timers that advance by a step *(built 2026-11-16: `Pawn.ticks_elapsed`, and `fired_since_last_run` for the AI's schedules)*
   - **A batched mover** *(the owner's call, 2026-11-16)*. Every pawn runs its abilities first, then one central step moves them all, still with Godot's move_and_slide. The gains:
     - every swing and query sees the same moment
     - one place to swap in the C++ mover from the wishlist
     - one place for per-pawn steps and skipping sleeping pawns
     - one place to measure
   - **The fallback:** the path is chosen once, when a pawn starts. Without TickDriver and the mover, the pawn moves itself, as today. A pawn in the batch that reaches the end of a tick unmoved moves itself and warns once (session log, F8), so a break is never silent.
4. **Performance.** Start from the findings of 2026-11-16 (the owner's memory notes and the replay spec's measurements):
   - hosting costs about 1.4 ms a tick with no clients connected
   - the tick spikes at the first clash
   - a late frame triggers catch-up ticks that make the next frame late too
   - irregular stalls in "rest" (drawing, waiting for the screen, deferred frees), where the frame's other parts are normal
   - **The state store** *(the owner's call, 2026-11-19; a draft spec, [docs/state_store/STATE_STORE_SPEC.md](state_store/STATE_STORE_SPEC.md))*: one central C++ record of every gameplay entity's state per tick, with a tick history, that rollback, lag compensation, snapshots, replay, AI sensing and diagnostics all read, around a refactor of the tick driver and deterministic replay. It takes in the next item. The code audit and measurements are done (2026-11-19); the overview is [docs/ARCHITECTURE.md](ARCHITECTURE.md). Steps 1 to 5 and abilities parts 1 to 5 (state pushed, deadlines, definitions, step timelines, projectiles, hits) are built (2026-11-22); next for hits is the history query and the batched C++ call ([ability spec](abilities/ABILITY_SPEC.md) 13). Built on its own branch from master as a full refactor of everything that runs on ticks, rewriting classes in place (the owner): the tick driver and the store, the pawn and movement, abilities v2 ([docs/abilities/ABILITY_SPEC.md](abilities/ABILITY_SPEC.md)), the AI, netcode, replay and diagnostics, the directors. *(2026-11-19: step 1, the store and the tick driver's commit, built on `refactor/tick-core`; spec 13.4.)*
   - **Recording on worker threads first** *(the owner's call, 2026-11-16)*: replay packing, snapshot encoding and the rollback record, from the pawn table, sent off without waiting for a result. It's the easiest fit for workers.
   - **AI decisions in C++** *(agreed 2026-11-17, scaling spec 6.2, steps 5a to 5f)*: conditions as data over per-pawn inputs, no behaviour written in C++, events where they apply; C++ is the main path and GDScript a dormant backup (the owner's call). 5a and 5b built 2026-11-17; 5c (C++ makes the decisions) 2026-11-18.
   - **Target and state choice in C++** *(parked, the owner's call 2026-11-18)*: about 0.85 ms a tick at 600 pawns, but another set of rules written twice (the GDScript backup and C++), the ownership of state and target turned round, forces and taunts as events, and custom states or target scoring as special minds. Revisit when the AI's main-thread cost matters again; sensing and the ability manager's per-tick work are worth about three times as much each.
   - **Per-pawn persistence masks** *(the owner, 2026-11-18)*: the hooks are built (`AIBehaviourManager.set_persistence_mask`, in C++ too); still to come are the things that use them, such as effects or states that reshape one pawn's persistence curve, and their designer controls.
   - **An event scheduler, with the significance manager** *(the owner's question, 2026-11-18)*: a timer wheel that pawns book their next jobs into (a sensing pass, a refresh, a decision, a behaviour's wake-up), firing only what's due each tick, so a pawn with nothing due doesn't run its AI at all. Small gain today, when most pawn runs have something due (about 4 in 5 at 600 pawns on the load ladder); worth it once the significance manager gives idle and distant pawns long intervals. One item: "the significance manager decides how often; the scheduler fires what's due".
   - **A significance manager** *(the owner's idea, 2026-11-17; scaling spec 6.3, later)*: one place that works out how much each pawn matters and how much time the tick has, which every system reads its level from (tick step, decision interval made dynamic, movement, visual and replay detail), instead of each scaling its own work.
   - **More work on worker threads** *(the owner's question, 2026-11-16)*. Today only nav tile builds, AI sensing (search and visibility), the crowd batch and replay writing run off the main thread; path searches run on the main thread, in the budgeted queue. At 153 pawns on the main thread:
     - `move_and_slide`: about 3.6 ms a frame. It can't run on workers as it is; it would need a C++ mover for AI pawns.
     - the AI's decisions and behaviours: about 1 ms. This is scaling step 5, set aside 2026-11-09.
     - the per-frame visuals: about 1.9 ms. Animation v0's single loop and level of detail address these, rather than workers.
     - recording and snapshots: about 1–2 ms. Encoding could move to workers, from the pawn table.
5. **Docs, class by class,** once the code has stopped moving. *(Claude 2026-11-17: started early, at the owner's call, as the documentation pass.)* Each system gets a `README.md`, a generated `REFERENCE.md` and a `CHANGELOG.md` beside its code; dated notes leave the code for the changelog; `REFACTOR:` marks code that doesn't fit the project's goals, listed in each changelog. Done for every system on 2026-11-17 (piloted on `navigation/`, then rolled out): about 1,700 dated notes moved to 24 changelogs, 68 `REFACTOR:` tags (the wiki's refactor board gathers them).
   - **A wiki** *(the owner's idea, 2026-11-17)*: once the code is more mature, maybe after tier 1, built from the READMEs and references. Specified alongside the documentation pass so each feeds the other: [docs/wiki/WIKI_SPEC.md](wiki/WIKI_SPEC.md) (a draft, with open questions). *(2026-11-17, the owner: start the base now.)* Built: `tools/docs/build_wiki.py` with MkDocs Material, the home, getting-started and glossary pages, and the generated systems, class index, refactor board and recent changes pages.
5a. **The pawn redesign** *(agreed 2026-11-23 and 2026-11-24 in a component-by-component review; [pawn spec 16](pawn/PAWN_SPEC.md), decision log [REDESIGN_LOG.md](pawn/REDESIGN_LOG.md))*: six pawn components; pawns built from definitions with ability and behaviour sets; one step system for abilities and behaviours; controllers that only give input; a status manager with one modifier rule; hits resolved by a scheduled hit ability; fact-table memory fed by stimuli, with sight, hearing and a damage sense; shared services (entity number and registry, entity table, tick scheduler, deterministic random). Built in the order of 16.10. Ability grants during play are tier 1. *(Steps 1 to 7 built 2026-11-24 to 2026-11-27; step 8 next.)*
6. **Animation v0 and the design studio:** *(proposal for the pawn side and VFX hooks, 2026-12-01: [ANIMATION_PROPOSAL.md](animation/ANIMATION_PROPOSAL.md); agreed and built the same day, `assets/scripts/animation/`; tuning with art and VFX)*
   - one visuals manager instead of three scripts per pawn
   - visuals driven by ability events and steps
   - level of detail and other performance settings hooked in here
   - cheaper drawing
   - waddle and held-item profiles as data
   - built to accept other ways of animating later: keyframe tools, IK, data-driven animation, particles and other effects
7. **Effects handler v0.** *(Visual effects became VFX v0, built: see Done recently. A handler for gameplay effects beyond visuals is still open.)*
8. **UI v0** *(the owner's call, 2026-11-16; built 2026-11-30, then the HUD pass and menus from reusable parts on 2026-12-02: [UI_V0_PROPOSAL.md](ui/UI_V0_PROPOSAL.md), `assets/scripts/ui/`)*: readable on-screen text and panels, without the overlaps and overruns of today's debug overlays.

## Done recently

- **Dialogue, audio and save/load step 1** *(2026-11-30 to 12-01)*: the typewriter and the mumble voice (steps 0 to 5: [DIALOGUE_PROPOSAL.md](dialogue/DIALOGUE_PROPOSAL.md)); sounds as data, pawns' sounds, the voice in the world and rooms ([AUDIO_SPEC.md](audio/AUDIO_SPEC.md)); saving entities by identity ([SAVE_LOAD_PROPOSAL.md](save_load/SAVE_LOAD_PROPOSAL.md), step 1). The original to-do, as logged:
  - **Dialogue: the typewriter and the mumble voice** *(the owner, 2026-11-30)*. Text revealed letter by letter, with a voice made in code: syllables, one tone per character modulated into consonants, formant vowels, prosody from punctuation. Agreed in [DIALOGUE_PROPOSAL.md](dialogue/DIALOGUE_PROPOSAL.md) (2026-11-30); steps 0 to 5 (the bus layout; line data, markup and reveal schedule; the text box and `dialogue_sample`; syllables and the speech melody; the synthesized voice and its tuner; recorded voices, tested on stand-ins) built the same day. Next: the owner's recordings (three held vowels and three beeps per character, `assets/audio/voices/README.md`), then tuning by ear.

- **VFX v0** *(the vfx instance, 2026-12-01 to 12-02; [docs/vfx/](vfx/VFX_RUNTIME.md))*:
  - **The fork:** maneki-vfx, forked (`addons/maneki_vfx/`).
  - **The game's side:** `VfxManager` (cues keyed for rollback and replay, budgets, sockets, pooling), cue tags from `GameplayCues`, and projectile effects.
  - **Effects:** the base abilities' effects, the courier's missile and shield, and the eldritch blast.
  - **Performance** (with gameplay-net): time curves, held clocks, particles and beams on the GPU (route B), and the per-frame glue going to C++ (route A, in progress). A bolt went from 1.65 ms to 71 µs a frame.
  - **Next:**
    - graphics quality settings for effects ([VFX_QUALITY_PROPOSAL.md](vfx/VFX_QUALITY_PROPOSAL.md), approved 2026-12-02: measure first);
    - impact effects for melee hit cues;
    - **before the first playtest:** a visual polish pass on each effect *(the owner, 2026-12-02)*. Until then, VFX work is workflows and tooling, and effects stay first passes.

- Pawn spec 8.15 (`65792c8`): parry, heroes, Go To Point, the mass battle, and the fix for a hero falling through unloaded ground.
- Replay v0 (`60d6bc9`): recorder, reader and viewer, with motion version 2 at 2.7 MB a minute for 153 pawns.

## Networking track *(the networking assessment, 2026-11-16; the owner adopted it as the networking sub-roadmap, without reordering the plan above)*

- **T1.0** *(N1 to N3 built 2026-11-16)*:
  - **N1:** no snapshot is gathered or encoded when no client can receive it. This was the 1.4 ms a tick a host spent alone.
  - **N2:** input packets are validated (a count of 0, an impossible tick, a wrong field count) before their timing counts.
  - **N3:** entities with only sync properties replicate.
  - **N4, minimal** *(built 2026-11-16)*: a snapshot list of the wrong size for an entity is refused, counted (`stats.schema_mismatches`) and warned about once per entity type, rather than read as empty (`NetworkSession._snapshot_lists_fit`, `TickStateComponent.get_list_sizes`).
  - **Still to do:** the rest of N4 (an explicit effective schema, agreed in the handshake) and diagnostics for networking.
- **T1.1:** the time contract, designed with the tick driver update:
  - the 120-unit fine clock, with snapshot IDs separate from simulation time
  - step schedules decided by the server and announced ahead
  - each entity's state time, and presses kept within slower steps
- **T1.2:** capturing an unchanging copy of state, then encoding it on workers, with an overload rule for each consumer. This is the performance phase's "recording on workers first".
- **T1.3:** deltas against acknowledged baselines, with full-state recovery (netcode v1). *(Claude 2026-11-16: built in GDScript, with snapshots cut into parts under ENet's packet size and cheaper placing of remote pawns, after the networked mass battle lagged and dropped its client: netcode spec 11.4.1. Acknowledgements from a client that controls nothing: built the same day, an `ACK` packet. The change check in C++: built 2026-11-17, the C++ bundle.)*
- **T1.4:** input batching, and making lifecycle, teleport and late join wait on the world state they need.
- **T1.5:** a soak test and validation across machines.
- **Netcode v2** *(direction agreed 2026-11-23, [netcode spec 19](netcode/NETCODE_SPEC.md))*: targets of 100-200 players and 1000 pawns, player-hosted first; snapshots as the backbone with orders for AI crowds to try; relevancy by chunk rings; a per-client bandwidth budget with priorities; one tick scheduler for hand-offs, spawns and builds. First step: profiling snapshots, commands and orders side by side with bot clients. *(Claude 2026-11-23: profiled offline (orders 50 to 130 times cheaper than snapshots), and orders alone rebuild a 1000-pawn battle exactly. Pending, for the behaviour and ability sets pass: behaviours giving persistent orders instead of one a tick, and the AI giving no orders on death; refactor rows in the AI and controllers changelogs.)*

## Navigation and terrain track *(the navigation and terrain assessment, 2026-11-16; adopted by the owner. Each claim was checked against the code and confirmed)*

- **Small fixes** *(built 2026-11-16)*:
  - **Path states** instead of a silent straight line: `NavigationManager.get_path_state()` is NONE, FOLLOWING, PENDING (nav still being built and none under the pawn yet; it retries every `pending_retry_ticks` and gives up after `pending_give_up_ticks`), ARRIVED or UNREACHABLE, and `is_partial()` says a path ends at the closest reachable point. The straight line is a choice, `straight_line_without_nav`, on by default. Controllers follow `is_under_way()`. The partial flag for paths without links: built 2026-11-17 with the C++ bundle.
  - **A generator version in the terrain's compatibility hash.** `TerrainGenerator.generator_version`, in `ground_settings_hash()`: raise it when a subclass's `_shape_height` changes the ground.
- **With the C++ bundle (M6):** fix `TileManager::commit_finished` clearing a tile's in-flight marker before its version check. A stale result can clear a recreated tile's newer build, so the tile gets built twice. Add a regression test. *(built 2026-11-17, the C++ bundle)*
- **With the tick driver update:**
  - link completion that checks height, not just horizontal distance (corner checks drop y)
  - grounded or airborne state where it matters
  - link timeouts in simulation time rather than a count of calls at the engine's physics rate
- **Performance phase:** queued path requests. *(Built 2026-11-17: paths beyond `NavigationManager.paths_now_per_tick` go through the budgeted queue, timed by the `nav.find_path` scope.)* Still to do: one request per pawn, newer requests replacing older ones, and request IDs so late results can't overwrite a newer goal.
- **T1 terrain, when a game edits terrain heavily:**
  - builds that know which terrain revision they started from, instead of finishing every half-built chunk before an edit
  - collision published at a defined point in the tick
  - paths re-planned after edits, with a watchdog for progress
- **Later:** checkpoints of the edit log per chunk, catch-up for late joiners in bounded batches, and shared or hierarchical routes, where profiling justifies them. Replacing Recast/Detour, flow fields and threaded pawn movement are not planned.

## To-do *(logged as they come up, so nothing is lost)*

- **Per-pawn cost: design around fewer full-brain pawns** *(the owner, 2026-12-03: "write it down as to do"; slim everything down in the meantime)*. Profiling ([scaling spec 0.2](scaling/SCALING_SPEC.md)) after many cut passes:
  - **AI: accept the per-pawn brain's cost.** Each pawn's own brain is what makes the AI good (~30 µs a pawn a tick). Rather than forcing it to also serve huge crowds, the base promises a number of full-brain pawns at load step 1 (today ~95 at 50% of the tick, limit ~170), and the netcode's 1000-pawn aspiration becomes full brains up to that number and **horde AI** beyond it: an option a game picks, with one brain per group, flow fields instead of a path per pawn, and per-pawn work only near players. To decide: the promised number, and horde AI's design (after tier 1).
  - **Input-based replay** *(agreed 2026-12-03)*: record inputs and orders, re-simulate, with staggered per-entity state corrections every few ticks that also detect desyncs. Replaces per-tick state recording (~0.57 ms a tick). A proposal comes first.
  - **Host snapshot sending grows by ~0.7 ms a tick per client** *(measured 2026-12-03 with 1-8 clients, all seeing ~95 pawns: 1.5, 2.3, 3.4, 6.2 ms a tick; [scaling spec 0.2](scaling/SCALING_SPEC.md))*. The main thread is one limit; bandwidth is the other for player hosting (the owner's target, 2026-12-03: about 15 KB/s a client on the wire, so 40-50 players fit a home upload; [bandwidth proposal](netcode/BANDWIDTH_AND_COMMAND_STREAM_PROPOSAL.md), 16-21 KB/s after send rates and int patches, 2026-12-04). 100 clients seeing everything would be ~75 ms a tick, so for the 100-200 player target, in rough order of gain:
    - **The per-client assembly in C++**: *done 2026-12-03* (`NetCodec.encode_entity`, then `NetSnapshotBuilder.build_for_peer`): ~0.25 ms per extra client, from ~0.7. Still GDScript, once a snapshot rather than per client: gathering each entity's side lists (~0.5 ms with ~95 pawns).
    - **Shared baselines**: an entity's encoding is shared only between clients that acknowledged the same tick, which seldom happens. Deltas against a few shared recent ticks (each client's baseline rounded down to one of them) would let most clients share most encodings, at a few bytes more.
    - **Relevancy does most of the work at scale**: with players spread over a map, each sees a fraction of the pawns, and the cost follows what each sees, not the total. The measure's worst case (everyone in one fight) is the one to budget for, with priorities and the bandwidth budget deciding what's sent less often.
    - **Spreading clients over ticks**: each client's snapshots on its own tick in the snapshot interval (30 a second at 60 ticks: half the clients each tick), so a tick's cost is even rather than every second tick carrying everyone. Same total, smaller worst tick.
  - **Entity interpolation on clients** (applying snapshots to remote pawns and smoothing them between snapshots, 3-4 ms a tick at ~100 pawns): grows with how many pawns each client is shown.
  - **Spawning**: pacing spawns only moves the cost (8 a tick on the host, 4 builds a frame on clients) and the packed-scene cache lost in battle; a match start hold covers the start and joining, pooling (below) is what makes mid-match spawns cheaper, and the hold is where its stock would be built.
  - **Abilities** (~2.3 ms a tick): the scaling spec's lever B, built-in abilities in C++, is a design to discuss.
- **Match start, after the offline loading phase** *(built offline 2026-12-03: `MatchStarter`, begin play)*:
  - **The network loading barrier**: *built 2026-12-03 (protocol 8, `MATCH_STATE` and `LOADED`).* Late joiners load on their own while the server runs, as before.
  - **A held game for overload** (the owner's freeze idea): *built 2026-12-03 (`OverloadGuard`, `TickDriver.hold`).* Not yet: holding for one client that lags (its inputs late), rather than for the server's load or clients still building.
  - **Nav in the loading phase**: nav still lands on ticks after play begins, as before; pumping NavServer while loading would have AI paths ready on tick 1.
  - **The loading screen proper** is the UI framework's: the mass battle's black fade and numbers are a test bed's stand-in, driven by `MatchStarter.state_changed` and `countdown_changed`.
  - **Pooling's stock** can be built in the loading phase (see pooling below).

- **Reusing pawn nodes (pooling)** *(the owner, 2026-11-29: "probably worth doing eventually")*. A despawned pawn parked by type and handed to the next spawn of that type, instead of built again. It would save about 3 ms of a mass battle spawn's 6.3 ms (building the scene and the parts' `_ready`), on top of the spawn caches of 2026-11-29. Its cost is the reset contract: every component's live state back to as-new, signal connections from outside dropped, references by instance id (generation counters), nodes added in play, and a test that a reused pawn matches a fresh one. The spawn profile (starting values per pawn type, open to perks) goes with `PawnDefinition` in pawn spec 16.10 step 10.

- **Netcode review follow-ups** *(the owner, 2026-12-01: "log this as Todo for now"; from the review whose fixes went in as 09677f5)*.
  - **Build deadlines by relevance.** The owner: the snapshot interval and the other network timings are the hard cap on how long a spawn can wait to be built, especially a relevant one, while less relevant ones have leeway to miss cycles. Since 09677f5 a queued spawn's full snapshot entries are acknowledged while it waits, so waiting costs the network nothing, and one the client can't read a delta for is built next. Still open: a deadline per spawn from its relevance (in view and near: within a snapshot interval or two; far or out of view: as the frame budget allows), in place of the fixed `max_builds_per_frame` with its three ranks. `netcode/NetSpawnQueue.gd`.
  - **A cull isn't a despawn.** On a client, an entity leaving its range arrives as a DESPAWN, so `entity_despawned` fires as for a death; a kill feed, death effects or team counts would miscount. A reason byte in DESPAWN (protocol 8, both codecs) or a separate signal.
  - **The client's view is trusted.** A client can claim any VIEW position and be told of everything near it. Clamping it to near the client's own entities waits for the anti-cheat pass.
  - **Toys built twice in the mass battle.** `MassBattleSample._dress` runs after `_ready` built the body's default toy, so three factions of four build theirs twice per spawn; and `ToyWaddle.set_toy` frees the old toy without removing it first. Small, but it's spawn cost.
  - **Send where a pawn looks** *(2026-12-02)*: done as a flag, off by default: `Pawn.replicate_look` sends look yaw and pitch to the machines drawing the pawn, refreshed past `look_send_degrees`; off, it costs nothing and heads follow facing.
  - **Load wiring (save/load steps 2 to 5).** A load now warns, but the possessed pawn, respawns, spawners' lists and scheduled actions aren't restored yet.
- **Tuning** *(the owner, 2026-11-25: feel is tuned once a game needs it)*.
- **Look Toward's step aside.** Before pawn spec 16.10 step 6a it held -0.3 for 10 s, then faded out over 5 s (a persistence fade). Persistence is gone, so it's now a flat -0.3 for 15 s (`modifier_on_start`, 900 ticks), and the step aside ends abruptly. The stealth tests pass. To tune: the length, and whether a fade is wanted back (a modifier with a fading amount would be new machinery). `ai/behaviours/AILookTowardBehaviour.gd`.

## Wishlist

- **A C++ mover replacing move_and_slide** *(the owner asked 2026-11-16, then put it here: a bigger job than expected, with more knock-on effects than the rest of the performance work)*. A batched, deterministic collide-and-slide:
  - terrain on a fast height-and-slope path
  - swept spheres against static geometry shared with SightGeometry
  - soft separation between pawns
  - run once per tick after every pawn's abilities, from the pawn table, on workers, with a GDScript fallback
  
  It would save about 3.6 ms of a 9.6 ms tick at 153 pawns. Roughly 2 to 3 weeks of work. Movement would feel slightly different, and Godot's rigid bodies wouldn't block pawns unless they're fed in.

## Open, older items

- The tuning panel
- A networked test of combos and over-time effects
- The deferred effect items
- The Tag Picker UI, not yet checked in the editor
- Updating godot-cpp from the 4.4 bindings to 4.7: moved into the C++ bundle with M6 (2026-11-16) *(built 2026-11-17, the C++ bundle)*
- Deterministic physics: deferred until a game truly depends on physics; replays use keyframe correction
