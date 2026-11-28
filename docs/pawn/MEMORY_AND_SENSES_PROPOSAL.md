<!-- Written by Claude (claude-opus-5-5), 2026-11-28. A proposal for the owner's review: how to build pawn spec 16.10 step 8. Once agreed, what's built folds into pawn spec 16.6 and the AI changelog. -->

# Step 8: memory and senses (proposal)

**Status:** agreed with the owner (2026-11-28), with four additions from the review: the column flags and a column design step 9 reuses (8b), recorded columns in replay (8c), and attitude and hostility (8h). Being built: **8a built** (F11, `AIReadoutView`, in diagnostics); **8b built** (`AIFactTable`, `AIFactColumn`, the blackboard), not yet used by live memory (option C, below); **8c built** (`ReplayColumnChannel`, `recorded` on state entries and `Stat`).

The design is already agreed in [pawn spec 16.6](PAWN_SPEC.md); the reasons are in [REDESIGN_LOG.md](REDESIGN_LOG.md), "Memory and senses". This proposal is about **how to build it**:
- the parts and their order;
- how the C++/GDScript twin is kept cheap;
- the concrete shapes (columns, stimuli, selectors, queries);
- the first default numbers;
- what changes in behaviour.

The decisions it needs are gathered at the end.

## Today, in short

| Piece | Today | Size |
|---|---|---|
| **Memory** (`AIMemory`, `AIMemoryStoreGD`, C++ `AIMemoryStore`) | One row per sensed pawn, **keyed by Godot instance id**. Fixed fields: last known position, last seen tick, last checked tick, awareness when seen, a **certain flag** (latched the first time awareness reaches 1), and threat. Awareness fades by a `FadeProfile`, one for certain rows and one for uncertain ones, each after a delay. A row is forgotten when its entity is gone or dead, or its fade has ended | 257 + 310 GDScript, 582 C++ |
| **Sight** (`AISensingManager`, `SightSense`, C++ `AISensingJob`) | A full pass every 10 ticks and a refresh of the target every 5. Candidates are other-team pawns from the C++ pawn grid. Workers work out visibility between ticks; the main thread casts the remaining rays and **the memory store records sightings itself**. The sight rule exists three times: C++, the GDScript store, and `SightSense` (tests and readouts only) | 264 + 239 GDScript, 464 C++ |
| **Hits** | Not in memory. The AI manager keeps the last hit (tick, attacker, where from) and the incoming attack. Threat is added to an existing row on damage taken | in `AIManager` |
| **Inputs** (`AIInputs`) | Named numbers worked out per decision: `target_distance`, `most_aware_certain` and `most_aware_uncertain`, `ticks_since_unknown_hit`, `incoming_attack` (and its tick and attacker), `ticks_since_target_seen`, `group_distance/<g>` and `group_found/<g>`, `action_ready/<a>`, plus any a game sets. C++ computes most of them from the native memory store | 322 GDScript, part of the 1,520-line C++ decider |
| **Target** (`AITargetSelector`) | `awareness × 1 + nearness × 0.5 (over 25 m) + threat × 1`, plus a 0.3 bonus for the current target that holds 60 ticks and fades over 60. Ties go nearer first, then by instance id. Looped in C++ (`best_target`) unless a script overrides `target_priority` | 131 |
| **States** | `AIAwarenessState`, with settings for awareness, certain, seen within, hit within, and known or unknown attacker. Alert: any row at 0.3 awareness, or hit by an unknown attacker within 300 ticks. Combat: the target is certain and seen within 120 ticks, or a hit by a known attacker within 120 | 76 |

**Where C++ comes in today:**
- The decider reads the native memory store directly.
- A pawn whose memory is in GDScript, or has a custom fade, decides in GDScript.

## The parts

Ten parts, in order. Each part:
- passes the AI suites plus `arena`;
- is measured at size 25;
- gets its own commit, as steps 5 to 7 did.

| Part | What | Replaces | Behaviour |
|---|---|---|---|
| **8a** | **A debug readout above each AI pawn:** its state, its target, its top memory rows (awareness, certainty), and its top three behaviour scores. A debug module, outside shipping code (spec 13 #10). It reads today's data and switches to the new columns as they land | tuning blind | none |
| **8b** | **The fact table:** columns, write rules, fades, sources and the `self` source. Built and tested on its own, **keyed by entity number**, with today's memory as columns giving today's awareness; live memory moves onto it in 8d (option C, below). The column description is the one step 9's entity table reuses, with its flags (below) | (in 8d) the store's fixed fields | none until 8d |
| **8c** | **Recorded columns in replay:** one generic channel writes the columns marked `recorded` that changed, from the state store and from fact tables. The viewer and the compare tool list fields from the column list in the header. Health and owned tags first; the AI's state, target and top scores through `self` columns | nothing (new data in replays) | none |
| **8d** | **Stimuli:** senses send them and memory applies them. Sight moves out of memory into its sense, and the **certainty** column comes in | the store's sight check, `SightSense`'s copy of the rule, the certain flag | "certain" becomes certainty reaching 1 (below) |
| **8e** | **Selectors,** and **states as conditions** over them. The AI's own facts (game inputs, `action_ready`, the incoming attack) move to the `self` source | `AIInputs`, `AIAwarenessState` | the same states from the same facts |
| **8f** | **Queries,** with **the target as a query**: weighted terms, a switch margin, ties by entity number | `AITargetSelector` | the switch margin replaces the fading bonus |
| **8g** | **The damage sense, hearing with footsteps, and `AIStimulusSource`** | the AI manager's last-hit facts | hits and footsteps make memory rows |
| **8h** | **Attitude and hostility:** a team attitude table (a floor and a cap per pair) in the `TeamRegistry`, copied to C++, and a `hostility` meter per memory row. Senses notice by attitude | the `team != team` checks in sensing, hits and projectiles | none with the default table; a game adds neutrals and suspicion |
| **8i** | **Steps that use memory:** `RunQuery`, `GrantTag`, and step values from selectors | what step 7 left | none |
| **8j** | **The C++ port:** the fact table, applying stimuli, the selector operators and queries. The decider reads selectors. Parity tests against GDScript; measured | the C++ store's fixed fields, C++'s own inputs | none (the parity test) |

### How the twin stays cheap

Two rules, from the earlier discussion:

1. **Twin cost scales with operators, not columns.** Columns are data. Only these are written twice:
   - the five write rules;
   - the fade;
   - the selector operators;
   - the query's terms.

   A game's own column needs no code in either language.
2. **GDScript first, C++ once it settles.** Parts 8b to 8i are built and changed in GDScript only, while the design is still moving. 8j ports the settled shape in one go, and the comparison tests catch any drift afterwards.

**Option C** (the owner, 2026-11-28, found while starting 8b): the sensing job and the pawn grid only run with the C++ memory store, which reads the job's results itself. Moving memory to GDScript in 8b would have moved sight onto the main thread too. So:
- **8b and 8c don't change live memory.** The fact table is built and tested on its own; memory keeps its C++ store.
- **8d switches memory once,** straight onto stimuli. The sensing job gains a call that hands each candidate's visibility and line of sight to GDScript (the hand-off stimuli need anyway), so workers keep the expensive part.
- **From 8d to 8j, AI pawns decide in GDScript,** and the mass battle is slower for that stretch. Measured at 8d. If it's too slow to work with, 8j can move earlier, straight after 8f.
- Manual testing works as today until 8d; the owner is fine without it until the pass ends.

**What stays C++ throughout:** the pawn grid, the sensing job, line of sight (`SightGeometry`), and the visibility rule (`ai_sight_rules.h`, with its GDScript fallback).

## The shapes

### The fact table (8b)

`AIFactTable` is one class for every source: an AI's own memory, its `self` row, and any shared table.
- **Rows** are keyed by entity number (`EntityNumber.of`).
- **Columns** are parallel packed arrays, grouped by type, and never one dictionary per row.

**A column** (`AIFactColumn`, a resource in the AI definition) has:

| Setting | What |
|---|---|
| `name` | `awareness`, `last_known`, `threat`, or a game's own (`weak_to_fire`) |
| `type` | number, ticks, position, true or false, tags, or entity |
| `default` | what a new row gets |
| `write_rule` | **add**, **keep the larger**, **overwrite**, **add tags**, or **mark the tick** (writes the current tick: "when did this last happen") |
| `min_value`, `max_value` | a number column stays within them after any write (add up to a cap is add with a `max_value`) |
| `fade` | a `FadeProfile` and a delay, worked out when read, from the tick it was last written (a fading column keeps a second array of written ticks). Optionally chosen by another column (`alternative_when`: a fade for certain rows and another for uncertain ones, as today) |
| `held_by` | a ticks column holding a deadline: no fade while it lasts (memory's "in view") |
| `recorded` | written to replays (8c), on disk. Off by default |
| `replicated` | sent to clients, with a condition (everyone, the owner, nobody). Memory columns are always nobody: the AI runs on the server only. Not in `AIFactColumn`: added with the entity table (step 9), the first columns it matters for |
| `saved` | kept in a save. Not in `AIFactColumn` yet: save/load gets its own design |

**One column design** (pawn spec 16, step 9): the name, type, encoding and the three flags are one description, shared by fact tables, step 9's entity table and the state store's columns (`TickStateComponent` entries). 8b builds it for fact tables in a form step 9 takes over, so the entity table doesn't redo it. The flags are separate on purpose: recording a field for debugging must never add bytes for clients.

**Forgetting** is a rule on the table: a row goes when its entity is gone or dead, or its `awareness` has faded to 0 and isn't in view. That's today's rule, as data.

**Sources:**
- **The AI's own table** is `AIMemory`, as now.
- **The `self` source** is a one-row table on the AI manager: the blackboard.
- **Shared tables** (a squad's, the world's) are registered by name in a static registry, with no autoload.
- Tier 0 builds the machinery and tests it with one shared table. The samples need none yet.

**Today's memory as columns** (8b, the same behaviour):

| Column | Type | Rule | Fade |
|---|---|---|---|
| `awareness` | number | add, up to 1 | a delay, then linear. Chosen by certainty: uncertain 300 + 300 ticks, certain 0 + 1200 |
| `last_known` | position | overwrite | — |
| `last_seen` | ticks | mark the tick | — |
| `threat` | number | add (no cap) | — |
| `certain` (8b only, gone in 8d) | true or false | overwrite | — |

"In view" (awareness held while sighted continuously, 30 ticks) is a column: `in_view_until`, a deadline a sighting sets to 30 ticks on and a check that misses clears, which `awareness` is `held_by`. As built, the test (`ai_fact_table_selftest`) runs the same sightings through today's store and these columns and gets the same awareness.

### Recorded columns in replay (8c)

**Today:** each replay channel is written by hand (motion, input, events). Health, owned tags and memory aren't recorded. The state store already holds every entity's state in named columns, and its README says replay moves onto it later. Full replay isn't in scope; this prepares for it.

**Proposal:**
- **One generic channel** (`ReplayColumnChannel`) writes, each tick, the `recorded` columns that changed, per entity. Pushed columns already know when they were pushed, so there's no scan.
- **Its sources:** the state store's columns (through each `TickStateComponent` entry's `recorded` flag) and fact tables (memory and `self`), both through one small column interface.
- **The column list** (field names) goes in the stream as each first appears and again at every keyframe, so old files stay readable and new columns need no reader code. *(As built: not the header, since columns can be made mid-match; each value carries its type.)*
- **The viewer** lists the selected pawn's recorded fields from that list; **the compare tool** compares them. Neither needs code for a new column.
- **`Stat.recorded`:** on by default for stats that change during play (Health), off for the rest. It records `current`.
- **Owned tags:** changes recorded as tag lists, filtered by a tag query on the recorder (default: `status.*` and the AI state tags).
- **The AI's readout:** its state, target and top three scores become `self` columns marked `recorded`, so the 8a readout and the replay read the same data. *(As built: the state is recorded through its `ai.state` tag, and the target and behaviour already are, as gameplay events. The top scores wait for the AI deciding in GDScript, from 8d: while C++ decides, GDScript doesn't work them out, and doing it only for the replay would cost every pawn every decision.)*
- **Cost:** disk only, change-only. Health changes on hits and heals; tags rarely. The AI columns change on decisions (about 6 a pawn a second): an estimated 15 KB/s before compression at 100 pawns.

### Stimuli (8d)

A stimulus is what one sense noticed about one entity, on this tick:

| Field | What |
|---|---|
| entity | its entity number, and the node while it lives |
| awareness gain, certainty gain | each 0 to 1 |
| position, precision | where it seems to be; precision 1 is exact |
| observed tags | the entity's tags as sensed, masked by what the sense can see |
| labels | interactions (`attacked_me`) |
| urgency | wakes a decision at this priority (a grenade) |

**The shape:** senses fill an `AIStimulusBatch`, parallel arrays with one entry per stimulus. Memory applies the batch at the pawn's AI step, in a fixed order (sense, then entity number), with each column's write rule. No objects are made per stimulus, so footsteps at crowd scale stay cheap to pass around.

**Certainty replaces the certain flag:**
- Sight gives a certainty gain equal to its awareness gain, so sight alone behaves as today.
- "Certain" becomes `certainty ≥ 1`, and certainty fades too, so the latch goes.

**What changes:** a target lost from view for long enough stops being certain, while today it stays certain until its row is forgotten. I think that's the intended meaning, but it is a change (decision 3).

**Observed tags:**
- Sight carries the entity's owned tags, filtered by a mask on the sight sense (default: `status.*`).
- A condition reads them only above a certainty threshold (default 0.5).

**Interaction labels:**
- Each label is a ticks column with "mark the tick" (`attacked_me_at`).
- A label reads as true while it's younger than its lifetime.
- **Why not one tags column:** one tags column would need a deadline per row per label anyway. This uses the existing machinery, and a selector names a label the same way either way (`target/interaction/attacked_me`).

### Selectors (8e)

A selector is a name, `[<source>:]<what>/<column>`, worked out once per decision. Each brain lists the selectors it reads.

| Operator | Reads | Example |
|---|---|---|
| `target` | the current target's row | `target/certainty`, `target/distance`, `target/last_seen` |
| `max` | the largest value over rows | `max/awareness`, `max/certainty` |
| `count` | rows with the column above 0 (or owning a tag) | `count/attacked_me_at` |
| `nearest/<tag>` | the nearest row whose observed tags match | `nearest/hazard.grenade/distance` |
| `self` | the one-row blackboard | `self/action_ready/primary`, `self/morale`, `self/incoming_attack_tick` |

- `distance` is computed: metres from the pawn to the row's `last_known`.
- A ticks column reads as **ticks since** it was written.
- With no source named, the AI's own memory is used; `squad:target/threat` reads a shared table.

**Today's inputs, mapped:**

| Today | Selector |
|---|---|
| `target_distance` | `target/distance` |
| `most_aware_certain` | `max/certainty` ≥ 1 |
| `most_aware_uncertain` | `max/awareness` ≥ x and `max/certainty` < 1 |
| `ticks_since_target_seen` | `target/last_seen` |
| `ticks_since_unknown_hit` | gone in 8g: a hit makes a row, so the attacker is always known (below) |
| `incoming_attack`, its tick and attacker | `self/incoming_attack_tick`, `self/incoming_attacker` (the AI's own fact, written by the attacker's warning) |
| `action_ready/<a>` | `self/action_ready/<a>` (the same readiness cache) |
| `group_distance/<g>`, `group_found/<g>` | kept as a `group` operator for now (it reads the scene tree, not memory). Later, map knowledge in a shared world table |
| a game's `set_input(&"morale", 0.4)` | the same call, writing `self/morale` |

**States become conditions** (the same condition classes as behaviours):
- **Alert:** `max/awareness ≥ 0.3`, or `count/attacked_me_at` within 300 ticks.
- **Combat:** `target/certainty ≥ 1` and `target/last_seen ≤ 120`; or `target/attacked_me_at ≤ 120` and `target/certainty ≥ 0.5`.
  - Today's two rules are joined by "or": the target is certain and seen recently, or a hit came from a known attacker.
  - "Known" today means the attacker was already in memory. After 8g every attacker has a row, so certainty stands in for "known". A hit alone gives +0.3, so an unseen attacker leaves the pawn in Alert.
- Idle has none. `AIAwarenessState` goes.

### Queries (8f)

A query scores the rows of a source with weighted terms and writes the best to a `self` key. **The target query** is the first one:

| Setting | Default (today's numbers) |
|---|---|
| filter | `awareness ≥ 0.3` |
| terms | `awareness × 1`, nearness `× 0.5` over 25 m, `threat × 1` |
| switch margin | 0.3 (replaces the fading bonus) |
| ties | entity number |
| writes | `self/target` (an entity) |

- **What changes:** a challenger must beat the current target by 0.3 every time. Today the bonus fades to 0 after 2 s, so after that a near-equal challenger wins. The margin is one number instead of a fade, as agreed in the log; it can be tuned.
- **Custom target scoring:** `target_priority()` stays for scripted scoring, as `score()` does for behaviours.
- **Other queries** (cover, a flank point) use the same class from a `RunQuery` step (8i).

### The damage sense, hearing and stimulus sources (8g)

**The damage sense** (event-driven): each hit that arrives (`hit_arrived`) is a stimulus for the attacker:
- awareness +1;
- certainty +0.3 (it knows something hit it, not exactly where the attacker is);
- the attacker's position, with precision falling with distance;
- the label `attacked_me`;
- threat from the damage;
- a wake-up urgency.

It replaces the AI manager's last hit and `ticks_since_unknown_hit`. **What changes:**
- **An unseen attacker:** today the pawn goes to Alert and investigates "the unknown hit point". After 8g, it knows the attacker's rough place with low certainty, so it goes to Alert, then Look Toward and Investigate, then Combat once it sees the attacker.
- **The investigate point:** it becomes the attacker's last known position instead of where the hit came from.

**Hearing** (event-driven): Unreal's term is a noise event.
- `AINoise.report(source, position, loudness)`, from anything.
- **Footsteps:** each moving pawn makes one every 30 ticks while walking and every 20 while sprinting, with loudness 1 and 1.5. Faster movement makes them louder and more often.
- **Delivery:** noises are gathered during the tick. Each listener's hearing reads the previous tick's noises at its AI step, through the pawn grid, within `range × loudness` (15 m at loudness 1).
- **A heard footstep gives:** awareness +0.25 at 1 m, falling linearly to 0 at the edge; certainty +0.05; precision 0.5.
- **Other-team only,** as sight is, so friendly footsteps never start a search (the loop the 2026-11-09 decision worried about). From 8h, "hostile only" by the attitude table, which is the same with the default table.
- **Measured at crowd scale,** as the owner asked: it's why hearing is in tier 0.

**`AIStimulusSource`:**
- **What it holds:** the senses that can detect the entity (sight and hearing by default), its kind as tags, and a loudness multiplier.
- **Detectability** stays the stat it is today.
- **Where it lives:** pawns get one as a default component. In tier 0 only pawns are sensed, since the pawn grid holds pawns; other entities are sensed once the entity registry exists (step 9).

### Attitude and hostility (8h)

**Today:** a pawn has a `team` number (on the pawn, and in C++'s `PawnTable`). Anyone on another team is hostile the moment it's sensed; there are no neutrals. Sensing, hits and projectiles each compare `team != team`.

**Proposal:** faction says who an entity belongs to; attitude says how one side sees another (Unreal's team attitude: friendly, neutral, hostile). Attitude is relative to the observer, so it's a table, not a tag on the observed entity.

| Piece | Where | Read by | Cost |
|---|---|---|---|
| **Faction** | today's `team` number on the pawn; a column of step 9's entity table. A `Faction` resource (step 10) gives it, and may give a faction tag (`faction.goblin`) for conditions | hot paths, as an int | nothing new |
| **The team attitude table** | the `TeamRegistry` (a GameMode module): per pair of teams a **floor** and a **cap** for hostility. Copied to C++ when it changes | `GameMode.team_registry.attitude(a, b)`; C++ `table[a * n + b]` | a few bytes; one lookup where an int compare was |
| **Hostility** | a number column per memory row, 0 to 1 | selectors: `target/hostility`, `max/hostility` | one column and one fade, as awareness |

**Hostility is a meter:**
- **Bands:** suspicious from 0.3, hostile at 1 (settings).
- **Gains** come with interactions, scaled by how certain the interaction is: a hit (damage sense) is certain, +1; a game's hostile act seen dimly (a tag such as `status.stealing`, read at certainty 0.3) gives its gain × 0.3, so the pawn turns suspicious, not hostile. The acts are a list on the AI definition (a tag query and a gain each), empty by default.
- **It fades** back down, so suspicion calms.
- **The table's floor applies once the faction is recognised,** at certainty ≥ 0.5 (the observed-tags threshold). Hostility reads as the larger of the column and the floor. A dim figure from an enemy team is "something's there" first, an enemy once recognised; Combat already needs certainty 1, so this is today's behaviour.
- **The cap** stops a pair ever reaching hostile: friendly pairs default to 0, so an ally's stray swing never makes anyone suspicious.

**Defaults** (today's behaviour): same team friendly (floor 0, cap 0); other teams hostile (floor 1, cap 1). A game's neutral pair: floor 0, cap 1.

**Who gets into memory:**
- Senses notice by attitude, a setting per sense: hostile only by default, as today.
- A neutral enters memory only through an interaction (the damage sense, a game's hostile act), never by being seen or heard.

**What reads it:**
- Alert's condition gains `max/hostility ≥ 0.3`: a suspicious pawn watches and investigates.
- Attack and Chase gate on `target/hostility ≥ 1`.
- The target query's filter adds `hostility ≥ 0.3`.
- **Hits follow the table, not a pawn's local hostility.** Whether a hit lands is a game rule (friendly fire), so a pawn that turns on an ally can't hurt it unless the game allows it.

**Bandwidth:** none. The faction goes in the spawn message once; memory is never replicated.

### Steps that use memory (8i)

- **`RunQuery`** runs a query and writes its result to a `self` key, for the steps after it (move to the chosen cover).
- **`GrantTag`** owns a tag on the pawn while it runs.
- **Selector values:** a step's value may name a selector (`goal: target/last_known`). It's read when the step starts and, for a moving value, again on the step's repath deadline.

## The first numbers

These are dials for the humanoid default, not tuning. They're chosen so the samples behave as today wherever today has an equivalent.

| Dial | First value |
|---|---|
| Sight: awareness and certainty gain | as today's fill rate × visibility, for both |
| Sight: observed tags mask; certainty to read them | `status.*`; 0.5 |
| Hearing: range at loudness 1; awareness; certainty; precision | 15 m; +0.25 falling to 0; +0.05; 0.5 |
| Footsteps: interval; loudness | 30 ticks walking, 20 sprinting; 1 and 1.5 |
| Damage: awareness; certainty | +1; +0.3 |
| Certainty fade | as awareness's certain fade (0 + 1200 ticks) |
| `attacked_me` lifetime | 300 ticks |
| Target switch margin | 0.3 |
| Hostility: suspicious; hostile; faction recognised at | 0.3; 1; certainty 0.5 |
| Hostility: a hit; fade | +1; a delay of 300 ticks, then linear over 900 |
| Attitude table | same team friendly (0, 0); other teams hostile (1, 1) |
| `Stat.recorded` | on for stats that change during play |

## What it touches

- **The AI folder:** memory, the sensing manager and sight, inputs, the target selector, the states, the AI manager's hit facts, and every condition (they read selectors).
- **C++:** the memory store (reworked in 8j), the decider's input code (it reads selectors), and the sensing job (it returns visibility for stimuli, as now).
- **Elsewhere:** `StepCondition`'s target distance, the diagnostics AI panel and decision checks, the replay gameplay channel (`target_changed`), and the arena sample's readout.
- **8c:** `Stat`, `TickStateComponent`'s entries (the `recorded` flag), the replay recorder, reader, viewer and `replay_compare`.
- **8h:** the `TeamRegistry`, `AIPawnGrid` and `AISensingJob` (the attitude lookup), `HitDefinition.allows` and `Projectile` (friendly fire by the table).
- **Tests:** perception, stealth, sensing job, conditions, state manager, decider, behaviour manager, recorder, and the decider comparison tool. Some expectations change with the behaviour changes above; each change gets its own row in the changelog.

## Decisions for the owner

All agreed by the owner (2026-11-28), as written. 10 to 13 came from the review.

1. **The twin plan:** GDScript first, with pawns deciding in GDScript from 8b until the C++ port in 8j, and a measurement at 8b to judge the dip. Or port each part as it lands. *(Changed to option C while starting 8b: live memory switches in 8d, measured there.)*
2. **The order of the parts,** and whether the readout (8a) comes first.
3. **Certainty replaces the certain flag:** a target out of sight long enough stops being certain.
4. **The target's switch margin** (0.3 every time) replaces the fading bonus.
5. **Interaction labels** as ticks columns read against a lifetime, rather than one tags column.
6. **The damage sense:** an unseen attacker becomes a low-certainty row, so "hit by an unknown attacker" goes.
7. **Hearing** hears other-team pawns only, as sight does.
8. **Only pawns are sensed in tier 0;** other entities wait for the entity registry (step 9).
9. **The first numbers** above, as defaults to tune later.
10. **One column design** with separate `recorded`, `replicated` and `saved` flags, shared with step 9's entity table and the state store.
11. **Replay records columns** marked `recorded` through one generic channel; `Stat.recorded` on for stats that change during play.
12. **Attitude is a table** (a floor and a cap per team pair), not a tag; faction stays the team number until step 10.
13. **Hostility is a meter** with a suspicious band, gains scaled by certainty; neutrals enter memory only through interactions.
