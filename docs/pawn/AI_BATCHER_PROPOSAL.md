<!-- Written by Claude (claude-opus-5-5), 2026-12-08. A proposal, agreed by the owner; rounds 1 and 2 are built (section 9). -->

# An opt-in AI batcher (proposal)

**Status:** agreed by the owner ("as long as we maintain flexibility"). Rounds 1 (decide only) and 2 (sense and remember) are built and measured: section 9.

**In short:**
- One opt-in GameMode module, `AIBatchRunner`, runs the AI step of every pawn that joins it as a short list of **phases**: sense, remember, decide (target, state, behaviour), switch. Then each pawn acts, as today.
- Each phase crosses into C++ **once for all its pawns**, not once per pawn per piece. C++ reads per-pawn columns and writes answers. GDScript applies only the answers that changed something.
- The per-pawn brain stays the core and the default. A pawn that opts out, or a piece that only GDScript can answer (a `score()` override, a code-only condition, a custom sense), is handed back to GDScript inside the batch.
- The batch adds **loops, not logic**: each C++ batch call loops over the same row function the per-pawn path already calls. No behaviour goes into C++.
- The pattern is borrowed from ECS system phases, as in Unreal's Mass (processors over fragments, run in processing phases, with a deferred command buffer). It's kept to four processors and one command rule.
- **Expected gain:** on paper, the AI step goes from 3.36 to about 1.3 to 1.9 ms a tick at the R9 mass battle (about 1.5 to 2 ms saved). Past rounds' estimates ran two to four times too high, so I'd plan on **0.8 to 1.2 ms** (7 to 11% of the tick) until round 1 measures it.
- **Round 1 is the decide phase only**, with the other phases run as plain GDScript loops in the same order.

Design references: pawn spec 16.1 and 16.5 (a brain per pawn; the batch runner is opt-in), scaling spec 6.2 (data in, data out; deciding apart from acting) and 6.3 (significance manager), PER_PAWN_COST_PROPOSAL.md (what GDScript cuts gave).

---

## 1. Today

### What was measured

The R9 profile: the mass battle at size 45, about 166 AI pawns, 60 ticks a second, load step 4 (`build/profiles/*_R9_after.txt`). Detailed timers are on. About 33.5 pawns run their AI step each tick (the significance manager has nearly every pawn on every 4th tick). About 16 of them decide.

| Row | ms a tick | calls a tick | µs a call |
|---|---|---|---|
| `ai.run_covering.4` (the AI step) | 3.36 | 33.5 | 100 |
| `ai.sensing` | 1.14 | 34.7 | 33 |
| → `ai.sense.Sight.full` | 0.30 | 13.5 | 22 |
| → `ai.sense.Hearing.full` | 0.24 | 13.5 | 18 |
| → `ai.sense.Sight.refresh` | 0.20 | 13.5 | 15 |
| → `ai.memory.forget` | 0.10 | 13.5 | 8 |
| `ai.check_running` | 0.24 | 33.7 | 7 |
| `ai.decide` | 1.19 | 33.7 | 35 |
| → `ai.decide.target` | 0.27 | 15.1 | 18 |
| → `ai.decide.state` | 0.39 | 15.1 | 26 |
| → `ai.decide.behaviour` | 0.55 | 16.0 | 34 |
| → → `ai.decide.cpp` | 0.21 | 16.0 | 13 |
| → → → `ai.decide.cpp.native` | 0.13 | 16.0 | 8 |
| → → `ai.decide.switch` | 0.21 | 2.4 | 87 |
| `ai.behaviours` | 0.50 | 33.7 | 15 |

`ai.decide.behaviour` has 0.9 more calls than the target and state rows. Those are decisions made inside `ai.behaviours` when a running behaviour ends.

### One think, step by step

`Pawn._tick_input` calls `AIManager.run_ai`, which calls `think(tick)`. Pawns run one after another, in the order they registered with the TickDriver. Each pawn's AI step is followed at once by its own controller input. Here is one think, with every crossing between GDScript and C++.

| # | Step (GDScript) | Crossings into C++ |
|---|---|---|
| 1 | `apply_pending` (behaviour grants), `apply_requests` (the request inbox) | none |
| 2 | `tick_sensing`: is a full pass or a refresh due? | none |
| 2a | Full pass, sight: `AIMemory.apply_sight` | `AISensingJob.has_result`, `AIMemoryWriter.apply_sight` (the job's candidates, sight rules, memory written) |
| 2b | Full pass, hearing: `AINoise.between` in GDScript, then `apply_hearing_from_job` | `AIMemoryWriter.apply_hearing_from_job` |
| 2c | Forget: `AIMemory.forget_old` | `AIFactTable.forget` |
| 2d | Or a refresh: `SightSense.refresh` | `AIMemoryWriter.refresh_sight` |
| 2e | Is the next run's full pass due? If so, queue for the sensing job | none here; `add_request` runs later, in `after_tick` |
| 3 | `is_decision_tick`, then `check_running` (`refresh_modifiers`, tag and modifier versions) | none |
| 4 | Target: `AITargetSelector.update_target` | `AIFactTable.run_query_and_write`, `node_at` |
| 5 | State: `inputs.begin_decision`, `placed_decider`, `AIDeciderBridge.pick_state` (copies changed facts first) | 0 to 6 `set_*` calls, `pick_state`, `row_of` for the target's row; asks back for any state that isn't data |
| 6 | Behaviour: `refresh_modifiers`, `begin_decision`, `AIDeciderBridge.decide` (copies changed facts again) | 0 to 6 `set_*` calls, `decide_pawn`; asks back through `answer()` for action readiness, scripted availability and scores, and inputs GDScript works out |
| 7 | Switch: `_switch_to` (exit, steps ended, modifiers, order events, enter, signal) | none |
| 8 | `tick_running`: is the running behaviour due? If so, its `tick()` | whatever its steps call |

A full pass and a decision each cross about five to eight times, plus the asks back. Each crossing from GDScript costs one or two microseconds before C++ does any work. The 2026-11-17 measure put C++'s own choosing at 0.2 to 0.4 µs a decision. So most of the 8 µs in `ai.decide.cpp.native` is the call itself and the asks back into GDScript, not the choosing. Round 1 should time the asks to confirm.

### Where the 100 µs of one think goes

Per AI step (33.5 a tick). The rows that call C++ (sight, hearing, refresh, forget, the target query) hold some real C++ work that isn't timed on its own. So the true glue is somewhat below the 92 µs the brief assumes. My guess is 75 to 90 µs.

| Part | µs per step | What it is |
|---|---|---|
| Sensing schedule and dispatch | about 9 | `ai.sensing` minus its children: due checks, the job queue, timers |
| Sight full pass | about 9 | one C++ call per pass, plus its setup; C++ share unknown |
| Hearing full pass | about 7 | noises filtered per pawn in GDScript, then one C++ call |
| Sight refresh | about 6 | one C++ call, plus `detectability_of` |
| Forget | about 3 | one C++ call, plus a signal check |
| `check_running` | about 7 | modifier refresh and version checks, every step, nearly always no change |
| Target | about 8 | one C++ query, `node_at`, setting the target |
| State | about 12 | version checks, `begin_decision`, the bridge, `pick_state`, state changes, and new pawns building their bridge |
| Behaviour, other than C++ and the switch | about 4 | `refresh_modifiers`, `begin_decision`, the bridge's checks |
| The C++ decider call | about 6 | 2 of wrapper and fact copies, 4 for `decide_pawn` and its asks |
| Switch | about 6 | real acting work: exit, enter, steps, order events |
| Behaviours ticking | about 15 | Chase and Look Toward acting (about 7); the rest is the due check and other behaviours |
| The rest of `think` | about 9 | grants, inbox, possession checks, the decision-tick check, timers |
| **Total** | **about 101** | |

Two things stand out.
- **Detailed timers cost part of this.** A think opens 10 to 15 timers at about 0.5 µs each: 5 to 8 µs a step. A batch opens one per phase.
- **The C++ cores are already fast.** Rounds 6 to 9 moved small pieces into C++. Each piece was still called once per pawn from GDScript, so the crossing cost about as much as the work it saved. What's left is mostly the cost of visiting each pawn's nodes, one at a time, in GDScript.

---

## 2. Proposal

### 2.1 The pattern

**Borrowed:** ECS system phases, as Unreal's Mass runs them. Each processor runs over every entity that has the data it needs, in a fixed phase order, and structural changes wait in a command buffer until the phase ends. Unity DOTS (systems, `EntityCommandBuffer`) is the same idea.

**Kept small:**
- one runner, `AIBatchRunner`, a GameMode module, off by default;
- four processors in a fixed order, each a small class with a GDScript loop and one C++ batch call;
- columns that already exist, grouped per phase. There's no new entity store. The C++ `AIDecider` already holds many rows ("a batch runner can hold many rows in one"), and each memory is already a C++ `AIFactTable`;
- one rule for changes that cross pawns: they apply at the next tick (section 2.6).

### 2.2 The phases

**Today:** one `think()` per pawn, all steps in a row, then that pawn's controller input, then the next pawn.

**Proposal:** the runner is a TickDriver participant, registered to run in the input phase before the pawns. On each tick (server and offline only, never while resimulating) it runs these steps:

```
 AIBatchRunner, input phase, before any pawn's input
 ─────────────────────────────────────────────────────────────────────────────────
 0. gather       which joined pawns run this tick (load step), and which phases each is due for
 1. inbox        each due pawn's grants and requests (GDScript, per pawn: they're rare)
 2. sense        sensor processors: read the sensing job's results (already batched, on the workers)
 3. remember     memory writes for every pawn with a pass or refresh due, then forgetting: one C++ call
 4. decide       for every pawn with a decision waiting: target query, then state, then behaviour pick, one C++ call
 5. switch       per pawn whose answer changed: set the target, change the state, start or stop the behaviour (GDScript)
 6. act          per pawn whose behaviour is due: tick() (GDScript, as today)
 ─────────────────────────────────────────────────────────────────────────────────
 then each pawn's _tick_input runs as today, skipping run_ai when its AI is batched
```

- **Sense and remember** split the way the code already splits them: senses find what's there, memory applies it (Unreal's perception split, pawn spec 16.6). Today the C++ memory writer does both in one call per pawn. In the batch, the sight, hearing and refresh calls become one call each over a list of pawns and their tables, and forgetting becomes one call. Noises are gathered once a tick, not once per listening pawn.
- **Decide** keeps today's order inside each row: target first (states read it), then state (a change raises the event priority), then the behaviour pick with that priority. C++ already runs each of the three for one pawn (`run_query_and_write`, `pick_state`, `decide_pawn`). The batch call loops over the rows and runs all three for each.
- **Switch** is GDScript, because it touches nodes: `exit()`, `enter()`, steps, signals and order events. It runs only for rows whose target, state or behaviour changed. At R9 that's about 2.4 behaviour switches a tick, plus target and state changes.
- **Act** is unchanged. Behaviours keep acting in GDScript (scaling spec 6.2).

A decision that a state change wakes in the same tick is handled inside the decide call, as today: the state's priority becomes the event priority of the behaviour pick on that row. A decision woken by a behaviour ending in the act phase is made per pawn in GDScript at once, as today. It's under one a tick at R9. It could join the next tick's batch instead, but that would change behaviour, so it stays.

### 2.3 Which pawns join, and when

**Today:** every pawn that runs this tick runs `think()`. Most steps inside it then find nothing due and return.

**Proposal:** a pawn joins the runner once, when its AI is ready and the module is on. Each tick, it joins only the phases it's due for. Each one is a tick deadline or an event flag, as the base's timers already are.

| Phase | A pawn joins when | Kept as |
|---|---|---|
| any | it runs this tick (`Pawn` load step, `_prepare_run`), it's alive, its AI runs here, and `while_possessed` allows the phase | the pawn's own flags |
| sense, remember | its full pass or refresh is due (offset by its entity number, at least `interval_floor_ticks`) | `next_full_pass_tick`, `next_refresh_tick` deadlines |
| decide | a decision is waiting: its regular interval came round, or an event woke it (a hit, a swing coming, a new or certain memory entry, a state change, a modifier with `wakes_decision`, `check_running` finding the running behaviour must go) | `decision_waiting`, `event_priority`, `event_normal`; `next_decision_tick` deadline |
| switch | its target, state or behaviour answer changed | the decide call's `changed` flags |
| act | its running behaviour is due: woken, its `wake_tick`, or its `tick_interval` deadline | `next_tick_due`, `wake_tick`, `woken` (on the behaviour node, as today) |

- `check_running` becomes event-driven. It runs only for pawns whose owned tags, modifiers or switched-on behaviours changed since the last look. Today it runs every step. Those changes already raise version counters, and the batch keeps a list of pawns whose counters moved.
- A pawn with nothing due in any phase costs one deadline check in the gather loop, about 1 µs. Today it costs a full `think()`.
- `AIManager.next_deadline` (for sleeping pawns) reads the same deadlines.

### 2.4 Columns, and who owns them

**Today:** before each decision, `AIDeciderBridge._write_changed` compares six version counters in GDScript and copies whatever changed into the pawn's own `AIDecider`. It does this twice a decision: once for the state, once for the behaviour.

**Proposal:** facts are **written through when they change**. Each owner pushes its pawn into a per-phase dirty list when it raises its version counter, as it raises it today. At the start of a phase, the runner flushes the dirty rows in one call: packed arrays of rows and values. A pawn whose facts didn't change costs nothing here.

Every row lives in one **shared** `AIDecider` (made by the runner), not one decider per pawn. Brains and state sets are already shared, in a static store.

| Columns | Read by | Written by | Lives in |
|---|---|---|---|
| Join and schedule: entity number, row, due deadlines, opt-out flags | gather | the runner (from the AI components' settings) | the runner (GDScript packed arrays) |
| Memory: awareness, certainty, last known position, threat, tags | remember, decide (selectors, target query) | remember (the C++ memory writer) | each pawn's `AIFactTable`, as today |
| Blackboard (`self`): target, query results, a game's own values | decide, steps | decide (the target query), steps, game code through the inbox | each pawn's blackboard table, as today |
| Decision state: running behaviour, when it started, each behaviour's last end | decide | decide (the switch C++ applies to its own copy), the switch phase when a behaviour stops on its own | the shared `AIDecider`'s rows |
| Facts: owned tag words, last hit, swing coming, modifiers, disabled mask, kept inputs | decide | their owners when they change (`OwnedTags`, `AIManager.note_hit` and `note_incoming_attack`, `AIBehaviourManager`, `AIInputs.set_input`), flushed by the runner | the shared `AIDecider`'s rows |
| Action readiness (`action_ready/<action>`) | decide | the `AbilityManager`, when its `readiness_version` moves (as `AIInputs.action_ready` reads it today); always asked for actions whose readiness follows the body | the shared `AIDecider`'s rows |
| Event flags: decision waiting, priority, normal | gather, decide | `AIManager.request_decision` | the runner |
| Answers: target entity and row, state index, behaviour slot, kept, changed flags, handed-back pieces | switch | decide | packed arrays returned by the decide call |

Action readiness as a column removes the most common ask back (`COULD_PRESS`) from the decide call. Today the decider asks GDScript for it as it walks the candidates.

### 2.5 Opting out, and GDScript inside a batch

**Today:** a pawn decides in C++ or GDScript (`AIBehaviourManager.decides_in`, the project setting, F10). Inside a C++ decision, C++ asks GDScript for what only GDScript knows, one callback at a time.

**Proposal:** three levels, from the coarsest to the finest.

1. **The game.** `AIBatchRunner` is a GameMode module, off by default. Off, nothing changes anywhere.
2. **One pawn.** `AIManager.batched` (on by default while the module is on). Off: the pawn runs today's `think()` from its own `_tick_input`, at its own time. So does a pawn that decides in GDScript (`decides_in`, the project setting, F10). A pawn can switch either way between ticks.
3. **One piece of one pawn, handed back.** The batch keeps the pawn, and GDScript answers only for the piece that needs it.
   - **A scripted behaviour** (`is_available()` or `score()` of its own, or a condition C++ doesn't read): C++ asks through the pawn's asker, as today, only when its walk reaches that behaviour. These asks are rare and are the designer's choice. Keeping the callback keeps the walk exact: nothing is asked that GDScript's own walk wouldn't ask.
   - **A state that isn't data:** asked the same way.
   - **A target selector with its own `target_priority()`:** the decide call skips the target for that row and lists the row. GDScript runs `update_target` for the listed rows, then a second, small decide call finishes them. Two calls, not one per pawn.
   - **A sense with no batch form** (a game's own `AISenseBase`): the sense phase calls its `full_pass` per pawn in GDScript, after the batched senses. A sense says whether it has a batch form (`AISenseBase.batch_processor()`, null by default).

A pawn with handed-back pieces costs about what it costs today for those pieces, plus a little. The rest of its row is still batched.

### 2.6 One rule for changes between pawns

**Today:** a request from outside the AI waits in the pawn's inbox for its next AI step. If pawn A's AI asks something of pawn B, and B runs later in the same tick, B applies it this tick. If B ran earlier, it applies it next tick. So the result already depends on registration order. Nothing in the base relies on it, but a game's behaviour could.

**Proposal:** a request made during the AI step applies at the start of the **next** tick's AI step, for every pawn, in both paths. This is the command buffer the pattern uses. With it, the per-pawn path and the batch give the same answers whatever order pawns run in. Structural changes (a pawn added or removed, a brain changed) also wait for the phase boundary. The C++ decider already warns that an asker adding a pawn mid-decision would move the rows it reads, so the boundary has a second reason too.

### 2.7 The per-pawn path stays the default and the twin

- `AIManager.think()` stays as it is: the default, the path for opted-out pawns, and the reference.
- The runner's phases are made of the same functions `think()` calls, split where `think()` already has seams. Round 1 makes the split explicit: `think()` becomes a short list of calls to those functions, and the runner calls the same ones per phase.
- In C++, every batch call is a loop over the row function the per-pawn call already uses (`decide_pawn`'s body, `pick_state`, `run_query_and_write`, the memory writer's per-table functions). No decision rule exists only in the batch.
- The GDScript backup decider (`AIBehaviourManager.decide`) stays the twin of the C++ decider, as today. The batch adds no third decider.
- **The comparison test:** the mass battle and the arena run with the batch on and off, and must give identical results: the same decision records (`AIDecisionRecorder`), the same order stream per pawn, and the same determinism fingerprint. Shadow mode (`--ai-shadow`) keeps working inside the batch: GDScript decides beside C++ for each row and compares.

---

## 3. Flexibility

**Swapping or adding a phase.** The runner holds its processors in an exported, ordered list (`AIBatchRunner.processors: Array[AIBatchProcessor]`). The base fills in the four. A game can:
- replace one: its own decide processor, say, that runs a different target query for all its pawns;
- add one between two, in the order listed (Mass's "execute after" kept as plain list order);
- remove one: that phase then runs per pawn in GDScript, as `think()` runs it.

Each processor says which pawns it wants (a due check) and runs over them. A processor can be pure GDScript. That's slower, but it works and keeps the order.

**Adding a sensor node.** A new `AISenseBase` works at once, handed back per pawn (2.5). To batch it, it gives a batch processor that takes the list of due pawns and calls one C++ function, or reads the sensing job as sight and hearing do.

**Adding conditions or inputs.**
- A game's own input (`set_input(&"morale", 0.4)`) is a kept input. It's written through when it changes, and the batch reads it like any other. Nothing to add.
- A new selector or input kind, or a new condition kind, goes into both deciders (C++ and the GDScript twin), as today. The batch gets it for free, because it calls the same row function.
- A code-only condition makes its behaviour scripted, and that behaviour is asked of GDScript (2.5). Designers keep full control: anything that can be written in GDScript still works inside a batch.

**A squad or swarm coordinator later.** Not built here. What the batch gives it:
- **The same columns, in one place, at a fixed point in the tick.** A coordinator is one more processor, placed between remember and decide. It reads the joined pawns' memory and blackboard columns (who sees what, each pawn's target and state), and writes back through the doors the base already has: blackboard keys, a shared source table (a squad's memory, pawn spec 16.6), behaviour modifiers and tags through the inbox (pawn spec 16.5: "a squad coordinator is game code using the inbox, tags, modifiers and memory sources").
- **Each pawn still decides for itself.** The coordinator shapes the inputs (a squad target, an attack token, a role as a status effect); each brain's own decide row picks the behaviour. This keeps the owner's 2026-11-17 call (each pawn decides for itself) and keeps the per-pawn path working: an opted-out pawn reads the same blackboard keys and modifiers.
- A coordinator processor written in GDScript loops over its squads, not its pawns, so it's cheap however it's written. If one grows heavy, it gets a C++ batch call like the others.

---

## 4. Determinism, rollback and replays

**Order.** The batch visits rows in **entity number** order, in every phase and in every handed-back list. Today pawns run in registration order. The two give the same results once requests between pawns wait for the next tick (2.6). A pawn's random numbers are a hash of seed, entity number, tick and salt, so they don't depend on order either. The comparison test (2.7) is what proves it.

**Worker threads.** None in rounds 1 to 3: every batch call runs on the main thread, at the moment `think()` would have run it. So results don't depend on thread count. The sensing job keeps running on the workers, as today.

**Rollback.** The AI runs only on the server (or offline) and never during a resimulation. The runner checks `TickDriver.is_resimulating()` as `run_ai` does. Nothing in the batch rolls back.

**What's saved.** Nothing new. The batch's columns are a cache of what the AI components hold:
- the decision state is copied from the behaviour nodes (`copy_state`, as today);
- the facts come from their owners;
- memory and blackboards are the same tables.

After a save is loaded (SAVE_LOAD_PROPOSAL.md: AI memory is saved), the runner marks every row dirty and rebuilds. A test loads a save mid-fight with the batch on and compares with the batch off.

**Replays.** The order stream (`AIBehaviourManager.order_listener`) still hears every start and stop, per pawn. Within one tick, events arrive grouped by phase rather than pawn by pawn. Replay and the determinism check key by pawn, so they're unaffected. Anything that compares the raw order of the stream across batch on and off must compare per pawn. Order-only replay (`--replay-orders` with the AI off) is unchanged: with the AI off, the runner doesn't run.

---

## 5. Expected gain

Per row, at R9 (33.5 AI steps a tick), after rounds 1 to 3. "After" is my estimate on paper: a GDScript loop visit at about 0.5 to 1 µs a pawn per phase, one C++ call per phase, and the C++ work that's already inside each row.

| Row | Today, ms | After, ms | Why |
|---|---|---|---|
| Sensing schedule and dispatch | 0.30 | 0.05 to 0.10 | deadlines read in one gather loop |
| Sight full pass | 0.30 | 0.10 to 0.15 | one call for all passes; the C++ work stays |
| Hearing full pass | 0.24 | 0.08 to 0.12 | noises gathered once a tick; one call |
| Sight refresh | 0.20 | 0.05 to 0.08 | one call |
| Forget | 0.10 | 0.02 to 0.04 | one call over the tables |
| `check_running` | 0.24 | 0.02 to 0.05 | only for pawns whose tags, modifiers or switches changed |
| Target | 0.27 | 0.03 to 0.08 | inside the decide call |
| State | 0.39 | 0.05 to 0.15 | inside the decide call; state changes' enter and exit, and new pawns' first bridge, stay |
| Behaviour pick (other than the switch) | 0.34 | 0.05 to 0.10 | inside the decide call; action readiness as a column |
| Switch | 0.21 | 0.21 | **no change**: real work on nodes |
| Behaviours acting | 0.50 | 0.35 to 0.45 | only the due check shrinks; Chase and the rest act as today |
| The rest of `think` | 0.29 | 0.05 to 0.10 | done once a tick, not once a pawn |
| New: flushing dirty facts, applying answers | 0 | 0.10 to 0.30 | |
| **AI step** | **3.36** | **about 1.2 to 1.9** | **about 1.5 to 2.1 saved on paper** |

**Honestly:**
- **Past estimates were high.** PER_PAWN_COST_PROPOSAL.md estimated 1.5 to 2 ms for its part A, and measured 0.44. Small calls hide costs that only a profile shows. I'd plan on **0.8 to 1.2 ms a tick saved** (7 to 11% of the 10.76 ms tick) until round 1 measures it.
- **The C++ share inside the sensing and query rows isn't timed on its own.** If more of those rows is real C++ work than I've assumed, the sensing gain shrinks.
- **Batches are small.** At load step 4, only about 34 pawns run a tick, 16 decide, and 13 sense. One call amortises over 16 rows, not 166. Per-row GDScript (building the row list, reading the answers) doesn't go away; it only gets cheaper.
- **The gain grows with AI steps a tick, not with pawns.** At load step 1 (size 25, about 94 pawns, every pawn every tick), there are about three times as many steps a tick, so the saving should be larger in absolute terms. Round 1 profiles both.

**Where it would NOT help:**
- **Behaviours acting** (`ai.behaviours`, 0.50, mostly Chase) and the **behaviour steps** inside `pawn.input` (0.65). That's acting on nodes, which scaling spec 6.2 keeps in GDScript. It's PER_PAWN_COST_PROPOSAL.md's part B, a separate design.
- **Switches** (0.21): `exit()`, `enter()`, steps and signals are per pawn by nature.
- **Abilities** (1.96), the crowd mover, replay recording, physics: outside the AI.
- **The sensing job** itself: already batched, on the workers.
- **Opted-out pawns and handed-back pieces:** they cost what they cost today.
- **Spawns:** a new pawn's first decision builds its brain description (about 0.44 ms, once per pawn). The batch doesn't change that. Keying the description per pawn definition would, but that's separate work.

---

## 6. Risks, and what we'd give up

**Risks:**
- **Three ways to run the same AI.** The per-pawn C++ path, the GDScript backup and now the batch. Mitigation: the batch adds loops, not rules (2.7), and the on/off comparison test runs in the `commit` set.
- **A missed write-through leaves a stale fact.** A fact changed without its dirty mark is a silent wrong decision. Mitigation: the existing stale-fact check (`AIDecisionChecks`) runs on the batch too: in tests, it compares each row's facts with a fresh copy before deciding.
- **Timing of requests between pawns** (2.6) changes by up to one tick for requests that today happened to land in the same tick. It could change how a game's scripted behaviour plays out. Mitigation: the change is made in both paths, in round 1, on its own, with its own determinism check.
- **Re-entry.** A scripted answer or an `enter()` that adds or removes a pawn during a batch call would move rows under C++. Mitigation: structural changes wait for the phase boundary (2.6); C++ refuses them during a call, with an error.
- **Debugging is harder.** You can't step through one pawn's whole think in one place any more. Mitigation: a pawn can be switched to the per-pawn path live (2.5, level 2). The AI debug tools read the components, which the batch keeps current.
- **The estimate may disappoint**, as part A's did. Mitigation: round 1 is cheap and measured. If it saves under about 0.3 ms, we stop and keep the phase split, which is useful on its own for the coordinator.

**What we'd give up:**
- Same-tick reactions to another pawn's AI requests (they never were reliable; now they're reliably next tick).
- Running a pawn's AI and its controller input back to back. All batched AI runs before all input. Input reads only positions, which don't change in the input phase, so this shouldn't matter. The comparison test checks it.
- Some simplicity: one module, four processors and a dirty-list rule more than today.

---

## 7. Rounds

Each round is shippable on its own. Each passes the affected suites, the arena smoke tests, `commit`, the batch on/off comparison and the determinism check, and is profiled at R9 (size 45, load step 4) and at size 25 (load step 1), reporting the ladder step.

| Round | What | Must show |
|---|---|---|
| **1. Decide only** | `AIBatchRunner` module, off by default; `think()` split into the phase functions; the runner runs inbox, sense, remember and act as plain GDScript loops in phase order, and **decide as one C++ call** over every waiting pawn (target, state, behaviour), in one shared `AIDecider`; facts written through with dirty lists; action readiness as a column; requests between pawns wait for the next tick (both paths); handed-back target overrides; the on/off comparison test | Identical results on and off. `ai.decide` 1.19 → under 0.6 ms at R9 (paper: 0.35 to 0.55). If it saves under 0.3 ms, stop and report |
| 2. Sense and remember | Batch calls for sight, hearing, refresh and forget; noises gathered once a tick; `AISenseBase.batch_processor()`; custom senses handed back | `ai.sensing` 1.14 → under 0.5 ms; perception tests unchanged on and off |
| 3. Only what's due | Deadlines and event flags for joining phases; `check_running` only on changes; pawns with nothing due skip their think entirely | `ai.check_running` and the rest of `think` together 0.53 → under 0.15 ms |
| Later, measured first | The decide call on the worker threads, applied next tick (scaling spec 5e); a coordinator processor in a sample | Only if rounds 1 to 3 leave the AI as the largest main-thread cost; needs the owner's OK (decisions a tick later) |

**Round 1 proves the idea cheaply.** It touches only the decide path, which already has C++ for all three pieces, a GDScript twin and shadow mode. It also builds the phase split, which every later round and a future coordinator need. And it measures the real crossing saving before we spend anything on sensing.

---

## 8. Open questions for the owner

1. **Requests between pawns at the next tick (2.6).** Requests made during the AI step would apply at the next tick for every pawn, in both paths. It's what makes the batch match the per-pawn path. All right?
2. **How fine the opt-out is.** I propose three levels: the game, one pawn, and one handed-back piece. Is a per-pawn switch enough, or do you want a pawn definition to opt out of single phases too (say, batched decisions but its own sensing)?
3. **The mass battle and arena with the batch on.** Should the samples turn the module on, so it's tested every day, while the base keeps it off by default?
4. **Worker threads later.** The batch makes the decide call easy to move onto the workers (scaling spec 5e), at the cost of decisions a tick later. Keep that on the list for after round 3, or drop it?

---

## 9. Round 1, as built and measured

*(Added 2026-12-08, as round 1 lands; sections 1 to 8 are the proposal as agreed.)*

**Requests between pawns (2.6), first and on its own.** Built in both paths: a request another pawn's AI makes during its AI step (the inbox's requests, `request_decision`, `note_hit`, `note_incoming_attack`, behaviour grants and revokes) waits for the next tick's AI step, and wakes the pawn for that tick. Measured: nothing in the base makes such a request (swings and hits are noted from abilities, in simulate), so old and new play the same. The determinism fingerprints of the mass battle (size 20, 2400 ticks) and a recorded replay (size 40, 3000 ticks) agree, old against new, tick for tick.

**Round 1, decide only.** Built as section 7 says, with the owner's answers to section 8: `AIBatchRunner` (a GameMode module, off in the base, on in the arena and mass battle samples); `think()` split into the phase functions, which the runner calls; inbox, sense and the decision checks as GDScript loops; every waiting decision as one C++ call (`AIDecider.decide_batch`: per row the target query, the state, the behaviour, by the row functions the per-pawn calls use) in one shared `AIDecider`; facts written through with a dirty list; action readiness as a column; opting out by game, by pawn (`AIManager.batched`) and by piece; no worker threads. Where it differs from sections 2 and 7, and why:
- **The switch and the act phase run in each pawn's own input turn**, not as loops after the call. A step the switch starts can search a path at once against a budget every pawn shares in a tick (`PathFollower.paths_now_per_tick`); in each pawn's turn, budgets like it are spent in the same order with the runner on or off. It also keeps each pawn's AI and its input back to back (section 6 listed that as given up).
- **The phases visit pawns in the tick driver's order, not by entity number.** Entity numbers aren't all known as pawns join, and anything shared that's queued in order within a tick (the sensing job's requests) then goes the same way on and off.
- **A state change finishes its row per pawn.** Entering a state is GDScript (its `enter()` and `exit()`, its tag), so C++ stops that row once its state changes, and that pawn's behaviour is decided per pawn in its turn. About 0.7 rows a tick at R9.
- **Handed-back target selectors run before the call**, not in a second call: a target reads only the pawn's own memory, so nothing in the call can change it.
- **Action readiness as a column carries what GDScript already knows and is still current**, not every action's readiness worked out up front. The first version worked them all out whenever `readiness_version` moved (between most decisions in the mass battle) and cost about 25 µs a decision, more than the asks it saved.
- **Found on the way, not fixed here:** with worker threads, the mass battle isn't always the same run to run (about one 900-tick run in four, batch on or off, parts late on by one pawn's position); with every job on the main thread it is. The comparison test runs that way. It predates the batcher.

**Measured** (the mass battle, three single runs each, batch off and on alternating, the same session; detailed timers on; `build/profiles/*_B1_ab*`). The AI step is `ai` plus `ai.batch`; with the runner on, `ai` is what each pawn still does in its turn (the switch, the act phase).

| | R9: size 45, load step 4 (166 pawns at every 4th tick) | | | Size 25, load step 1 (92 pawns at every tick) | | |
|---|---|---|---|---|---|---|
| | off | on | change | off | on | change |
| `ai.decide` | 1.22 | 0.79 | −0.43 | 0.75 | 0.51 | −0.24 |
| AI step | 3.53 | 3.10 | −0.42 | 2.93 | 2.77 | −0.16 |
| Input phase | 5.23 | 4.57 | −0.66 | 5.77 | 5.29 | −0.48 |
| Tick | 11.19 | 10.56 | −0.63 | 12.03 | 11.54 | −0.48 |
| Worst tick | 22.6 | 21.2 | −1.4 | 24.7 | 24.3 | −0.3 |
| 99th percentile | 17.95 | 17.54 | −0.41 | 18.76 | 18.27 | −0.50 |

- **Against the estimate:** `ai.decide` went from 1.22 to 0.79 ms, short of the 0.6 the round aimed for (the paper said 0.35 to 0.55). What's left of it: the switch (0.21, real work on nodes, as section 5 said), decisions made per pawn (0.20: behaviours ending in the act phase, and state changes), the C++ call itself (0.18, asks included), and each row's GDScript (about 0.2: placing, readiness, the target query's settings check, the reason, the record). The tick saved 0.63 ms at R9 and 0.48 at size 25, over the 0.3 ms stop line, in the 0.8 to 1.2 ms range section 5 planned on for rounds 1 to 3 together. The tick saves more than the AI step's own rows show: per-pawn timer and call overhead outside those rows goes too (section 1).
- **The runner's own cost:** the gather (which pawns run this tick, in the driver's order) 0.23 ms at R9 and 0.33 at size 25; the inbox loop 0.08 and 0.13. `check_running` (inside the decide-preparation loop) went from 0.24 to 0.20 and 0.26 to 0.20: fewer timers. Round 3's "only what's due" is aimed at the gather and those checks.
- **Round 2 (sense and remember)** is where most of what's left is: `ai.sensing` is 1.02 ms at R9 with the runner on.

**Same results.** `ai_batch_compare_selftest` (in the `commit` set) plays the mass battle with the runner off and on, at load steps 4 and 1: every entity's row every tick, every decision record and every order, pawn by pawn, are the same, and no fact was stale before any batched decision. Old code (before round 1) against new with the runner on: the determinism fingerprints (size 20, 2400 ticks) agree tick for tick, and a recorded replay (size 40, 3000 ticks) has every pawn the same every tick; its events differ only in their order within a tick (the decide phase's target and state events come grouped), as section 4 expected.

### Round 2, sense and remember

*(Added 2026-12-10.)*

**Built.** The sense phase queues every batched pawn's due full pass or refresh (`AISenseBatch`) and runs them in one C++ call, `AIMemoryWriter.sense_batch`. Per row it runs sight's full pass from the sensing job, hearing's (footsteps, then the tick's noises), or sight's refresh of the current target, then forgetting. Each uses the functions the per-pawn calls use: those calls were split into their searches and `apply`'s loop, and the batch loops over the same pieces. Noises are gathered once a tick. A sense says what it is to the batch (`AISenseBase.batch_kind()`, standing in for section 2.5's `batch_processor()`). A game's own sense, or a subclass of the base's, keeps its pawn's passes in GDScript. So does a pawn the sensing job has no result for this tick: C++ hands its row back untouched. A tick deadline (`AISensingManager.next_sensing_tick`) lets a pawn with nothing due skip its schedule, in both paths.

Where it differs from sections 2 and 7, and why:
- **A pawn with a custom sense keeps all its sensing in GDScript**, not just that sense. Its senses run in tree order and each writes the same memory, so splitting them would change the order of writes.
- **The schedule stays per pawn in GDScript**: which pass is due, and when to ask the sensing job. Moving it into the gather loop or into C++ is round 3's "only what's due".

**Measured** (the mass battle, three single runs each, sensing batch off and on alternating, one session; detailed timers on; `build/profiles/*_R2_ab*`). Off is round 1 plus the deadline, which both paths have.

| | R9: size 45, load step 4 | | | Size 25, load step 1 | | |
|---|---|---|---|---|---|---|
| | off | on | change | off | on | change |
| `ai.sensing` | 1.27 | 1.03 | −0.24 | 0.72 | 0.70 | −0.01 |
| → the C++ call (`ai.sense.batch`) | | 0.37 | | | 0.19 | |
| → schedules and queueing (`ai.sense.schedule`) | | 0.57 | | | 0.47 | |
| → applying the answers (`ai.sense.apply`) | | 0.08 | | | 0.04 | |
| AI batch phase (`ai.batch`) | 2.76 | 2.27 | −0.49 | 2.11 | 1.93 | −0.18 |
| Input phase | 5.72 | 4.91 | −0.81 | 5.54 | 5.34 | −0.20 |
| Tick | 13.39 | 11.61 | −1.78 | 11.76 | 11.43 | −0.34 |
| Worst tick | 61.6 | 49.5 | | 43.7 | 24.3 | |
| 99th percentile | 26.26 | 20.62 | −5.65 | 17.84 | 17.01 | −0.83 |

- **Noisy at R9.** The "off" runs' ticks were 13.4, 15.6 and 11.1 ms (other sessions shared the machine), so R9's tick, worst tick and 99th percentile changes are mostly noise. The scope rows are steadier. Size 25's runs were within 1 ms of each other.
- **Against the aim:** `ai.sensing` went 1.27 to 1.03 at R9, short of the under 0.5 section 7 set. The batched passes cost 0.37 ms in C++: that's the real work, which section 5 couldn't time. It checks each of the job's candidates (alive, team, can be seen, through Godot property reads) and writes memory. The off path spent about 0.95 ms on the same passes, so batching saved about 0.6 ms there. The per-pawn GDScript left (each pawn's schedule, about 20 calls for a pawn that senses, and its row's columns) is 0.57, more than the 0.33 the schedule cost before, because queueing a row costs about what the old per-sense call did. The phase as a whole (`ai.batch`) saved 0.49 at R9 and 0.18 at size 25, because the per-pawn timers outside the sensing rows went too.
- **What would close the gap:** round 3's deadlines in the gather loop, so only pawns with something due are visited. The candidate checks could read team and death from the entity table instead of the nodes, but the table is read once a tick and a pawn can die mid-tick, so results could change: only with a determinism check.
- **The pawn grids** (the brief's part B) were timed first: the pawn grid's rebuilds 0.012 ms a tick at R9 (two a tick) and 0.007 at size 25; its main-thread queries (the hit checks' `find_touching`) 0.03 and 0.015; the crowd's separation grid 0.013 and 0.007. That's under 0.06 ms together, so neither the flat counting-sort grid nor a shared grid was built. A shared grid wouldn't fit anyway. The pawn grid holds the table's positions as read for the tick (8 m cells, by table slot). The crowd's holds this tick's wanted positions of the movers plus the other pawns (2 m cells, by its own list), built once the moves are known.

**Same results.** `ai_batch_compare_selftest` passes with sensing batched: every entity's row every tick, every decision and every order, pawn by pawn, are the same with the runner off and on, at load steps 4 and 1, and rows were sensed in C++. The deadline's on/off fingerprints and decisions are byte-identical. The determinism check (8 runs of 1200 ticks, size 20) agreed in 7 runs of 8. One run had one pawn's velocity differ for 5 ticks from tick 795, positions the same. The same difference shows on master (7f47795) in 1 run of 12, so it predates round 2 and isn't part of it.
