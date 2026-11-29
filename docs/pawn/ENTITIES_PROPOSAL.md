# Step 9: entities (proposal)

**Status:** proposed (2026-11-29), not yet discussed. Pawn spec 16.10 step 9; its outline is agreed in 16.2 ("one join point", "linger is general", "sleeping until the next deadline", `facing`) and 16.9 ("the entity registry and the entity table", "tags on any entity", "the significance manager"). This works the outline down to parts, in build order, with what's there today, and lists the decisions for the owner at the end.

The goal: anything in the world that matters to gameplay (a pawn, a projectile, a door, a dropped item) is an **entity**. It joins once, it has one number, and the systems that care about it find it in one table, without each one reaching into nodes.

## Today, in short

- **Joining.** `Pawn._enter_tree` reaches five services itself: `SharedPawnTable.join`, `CrowdMover.add_pawn`, `PawnInitializer.initialize`, `TickDriver.register`, and `AIActivationManager.add_pawn` when it comes back into the tree. `TeamRegistry` counts teams from the tree's `node_added` and `node_removed`. Anything that isn't a pawn joins none of these.
- **The pawn table** (`PawnTable`, C++ only, made by `SharedPawnTable`):
  - One slot per pawn, kept in key order. The core columns are the key, the node, the position and the team. Optional columns (velocity, yaw, grounded, detectability, a game's own) are switched on when something needs them. Pushed columns only change through `set_value`.
  - It's read from the nodes once a tick, and worker jobs read it: the sensing job and `AIPawnGrid`, which hits use too.
  - Pawns only. The key is the network entity id or, offline, a join counter. That isn't the entity number (offline, a hash of the node's path), so C++ that needs a pawn's entity number calls `Pawn.entity_number()` through GDScript, as memory's C++ writer does for every candidate.
- **Columns, three ways.**
  - The pawn table: number, whole number, Vector3, with required, enabled and pushed flags.
  - The AI's fact tables (`AIFactTable` and `AIFactTableGD`): number, ticks, position, flag, tags and entity, with write rules, fades and the replay's `recorded` flag.
  - The state store: Variant cells per entry, named by `"path:property"` strings.
- **`dead` and `team`.** These are properties on `Pawn`. The pawn table has the team. C++ reads `dead` from each node (`get("dead")`), per candidate, in memory's writer and the decider.
- **Owned tags.** `OwnedTags` is a pawn part (`pawn.owned_tags`, 39 uses), found through its parent, which must be a `Pawn`.
- **Linger.** Only a pawn with projectiles in flight lingers: `Pawn.linger_until`, `NetworkEntity.linger_until_tick`, and `NetworkSession.despawn` waiting. While it lingers, the pawn hides and stops colliding (`_on_lingering_started`). Effects it applied, sounds and scheduled actions don't hold it.
- **Facing.** `yaw`, one angle, is used in 149 places. A flyer can't face up or down.
- **Sleeping.** A pawn's `due_tick` only follows its load step. A pawn at step 1 runs every tick, even standing still with nothing due.
- **Significance.** `AIActivationManager` (a GameMode module) freezes AI pawns where the ground isn't loaded, and sets each pawn's `tick_step` by distance in chunk rings. The load ladder (`TickDriver.load_step`) lives in the tick driver and caps those steps.

## The parts

| Part | What | Needs | Tests |
|---|---|---|---|
| **9a** | **The entity registry:** one join point. Any entity joins once, in `_enter_tree`, and leaves once; the registry tells the services that subscribe, in a fixed order | — | joining and leaving in order, for a pawn and a non-pawn; services see each entity once |
| **9b** | **The entity table:** `PawnTable` becomes `EntityTable` (and `SharedPawnTable` becomes `SharedEntityTable`). It holds any entity that joins, keyed by entity number, with `team` and `dead` as pushed columns and the body optional | 9a | the grid, sensing and hits unchanged (their suites); a projectile in the table; C++ reads `dead` and the entity number from the table |
| **9c** | **One column architecture:** the column types and flags shared by the entity table and the fact tables, in one C++ header and one GDScript enum. The state store follows in its own refactor | 9b | both tables' suites; a column defined once and used in both |
| **9d** | **Owned tags on any entity:** `OwnedTags` works under any entity, not just a pawn. An entity's owned tags are a pushed tags column in the table, so C++ can read them (sight seeing hostile acts, step 8's open item) | 9b, 9c | tags on a projectile and a door; the tags column follows `OwnedTags`; rollback unchanged |
| **9e** | **General linger:** any entity lingers, hidden, not ticking and not colliding, until everything that still needs it ends (`linger_until(tick)` keeps the latest): projectiles, effects it applied, scheduled actions it booked | 9a | a pawn despawned with a poison running, a projectile in flight, a booked hit; it goes the tick after the last ends |
| **9f** | **The significance manager:** `AIActivationManager` and the load ladder's overload rule in one GameMode module, `SignificanceManager`. The tick driver measures load and applies steps; the module decides them | 9a | today's activation and ladder tests, unchanged; the mass battle profile reports the same steps |
| **9g** | **`facing`:** a unit Vector3 replaces `yaw` as the stored direction, sent as yaw and pitch. `yaw` stays as a read and write shortcut for the flat case | — | rollback and snapshots of facing; a flyer facing up; the 149 uses read the same |
| **9h** | **Sleeping until the next deadline:** an idle pawn's `due_tick` jumps to its components' earliest deadline, and anything that could change it (input, a hit, a push, possession) wakes it | 9a, 9f | a still pawn wakes for its cooldown, a hit and a push; the determinism check; a measurement with idle crowds |

Order: 9a to 9f first; they're the foundation step 10 (units, spawning by definition) builds on. 9g and 9h stand on their own and can wait (decisions 4 and 5).

## The shapes

### The entity registry (9a)

- **Today:** five services, called by the pawn itself, in the pawn's own order. A projectile joins none of them.
- **Proposal:** `EntityRegistry`, a static class with no autoload, like `EntityNumber` and `AIFactTables`. It's universal: every entity uses it, whichever game modules are there.
  - `EntityRegistry.join(entity)` and `leave(entity)`: an entity calls these from `_enter_tree` and `_exit_tree`. Pawns, projectiles and anything with a `NetworkEntity` do it through one shared helper.
  - **Subscribers** register with a priority, which is the fixed order they hear in: the entity table, the tick driver, the crowd mover, the significance manager, the team registry. A GameMode module subscribes when it starts and unsubscribes when it stops. A subscriber says which entities it wants (pawns only, or any), so the crowd mover never sees a door.
  - `PawnInitializer` stays in `Pawn._enter_tree`, before joining: it fills in the pawn's parts, which isn't a service hearing about an entity.
  - The standard idea is Unreal's world registration of actors and components, or an ECS world's "entity created" hook.

### The entity table (9b)

- **Today:** pawns only, keyed by network id or a join counter, `team` as a core column, `dead` read per node.
- **Proposal:**
  - **Any entity that joins,** keyed by **entity number** (`EntityNumber.of`), the same number memory, hits and ties already use. So C++ reads an entity's number from its slot, without calling GDScript.
  - **Kinds.** A `kind` column (pawn, projectile, prop, a game's own) lets the grid and sensing look only at pawns, as they do today.
  - **The body** stays optional: an entity without a collision shape has none, and hit searches skip it.
  - **`team` and `dead`** become pushed columns. `Pawn.team`'s setter and the Death ability's `dead` already change in one place each, so they push there. C++ stops reading them from nodes.
  - **The same API** as today: `require_column`, `enable_column`, `add_column`, `add_pushed_column`, `set_value`, and the change guard for worker jobs. The rename is mechanical.

### One column architecture (9c)

- **Today:** two column systems with different type names and flags, plus the state store's strings.
- **Proposal:**
  - **One set of column types:** number, whole number (ticks and entity numbers), position (Vector3), flag and tags. That's the fact table's set, with the pawn table's whole number folded into ticks and entity.
  - **One set of flags:**
    - required and enabled (the pawn table's);
    - pushed (the pawn table's), against read each tick;
    - recorded (to replays, the fact table's);
    - replicated and saved, for later: step 8b reserved them.
  - **Where:** in a C++ header (`column_types.h`) and in `AIFactColumn.Type`, which the entity table's `add_column` takes too.
  - **Not yet:** the state store keeps its entries until the store refactor (its own spec), which the memory notes plan "with dynamic columns". This makes sure that refactor has one column design to adopt, not two.

### Owned tags on any entity (9d)

- **Today:** `OwnedTags` needs a `Pawn` parent.
- **Proposal:**
  - `OwnedTags` works under any entity: `entity` (a `Node3D`) is the holder, and `pawn` stays as a typed shortcut, null outside a pawn.
  - Rollback stays as it is: entities with a `TickStateComponent` push their loose tags, as pawns do.
  - **A tags column:** an entity's owned tags, as words, are a pushed tags column in the entity table, updated when they change (`OwnedTags.changed`). That lets C++ sight notice tags ("attacking"), which step 8 left open for hostile acts.

### General linger (9e)

- **Today:** a pawn with projectiles in flight. Its hiding is pawn code.
- **Proposal:**
  - **`linger_until(tick)` on any entity,** through its `NetworkEntity` (the latest tick wins), as today.
  - **What can hold an entity:** a projectile it fired (as today), an effect it applied that's still running on someone (its end tick), and an action it booked on the tick scheduler (a delayed hit).
  - **While it lingers:** an entity has a `lingering_started` signal (there today) and a default behaviour: hidden, not ticking, collision off. A pawn keeps its own version, and other kinds get the default.
  - **Why:** a poisoned target keeps the poisoner's number as its source. Today the poisoner can vanish while the damage it causes is still being dealt.

### The significance manager (9f)

- **Today:** `AIActivationManager` decides who's frozen and each pawn's step by distance. The tick driver's load ladder decides `load_step`, and its overload rule lives in the tick driver.
- **Proposal:**
  - `SignificanceManager`, a GameMode module that takes over `AIActivationManager` and the ladder's rule. The tick driver keeps measuring tick cost and applying each pawn's step; the module decides the steps.
  - **The standard idea:** Unreal's significance manager, in which each object gets a significance from its distance to viewers and from load, and systems scale their work by it.
  - **Behaviour stays the same:** the rules move as they are, so the tests and the profile show the same steps. Later rules (an entity's importance, a game's own) then have one home.

### `facing` (9g)

- **Today:** `yaw`, 149 uses.
- **Proposal:**
  - **Storage:** a unit Vector3, `facing`, is stored and rolled back. On the network it's sent as yaw and pitch, quantized. The octahedral encoding is the alternative if pitch needs more precision.
  - **Shortcut:** `yaw` stays as a read and write shortcut (setting it keeps pitch 0), so most of the 149 uses don't change.
  - **Flyers:** they set `facing` directly.

### Sleeping until the next deadline (9h)

- **Today:** a pawn at load step 1 runs every tick.
- **Proposal:**
  - **When it sleeps:** a pawn sleeps when nothing about it can change on its own. That means it's on the floor, not moving, has no input since its last run, and no ability step is running. Its `due_tick` is then the earliest of its components' next deadlines (the status manager's, the abilities' cooldowns and charges, the AI's next decision and sensing pass) and its load step's.
  - **What wakes it:** anything that could change it, through one call (`wake()`). That's input from a controller, a hit or event (`send_event`), a push, possession, and a teleport.
  - **The standard term:** physics engines call this sleeping (a body at rest skips simulation until something touches it). It's apart from frozen (switched off by significance) and paused (the whole game), as the owner asked to keep them apart.
  - **Who it helps:** idle crowds, such as towns, guards and bodies, not a battle where every pawn is busy. It would need measuring with a scene of idle pawns first.

## What it touches

- **C++:**
  - `pawn_table.*` renamed to `entity_table.*`, with the kind, team, dead and tags columns and keys by entity number.
  - `AIPawnGrid` (pawns by kind), the sensing job and memory's writer (entity numbers and `dead` from the table), the decider's `dead` read.
  - A new `column_types.h`.
- **GDScript:**
  - `EntityRegistry` (new) and `SharedEntityTable` (renamed).
  - `Pawn` (one join, `facing`), `NetworkEntity` (linger), `OwnedTags` (any entity), `Projectile` (joins).
  - `TeamRegistry` (subscribes instead of watching the tree).
  - `SignificanceManager` (from `AIActivationManager` and part of `TickDriver`).
- **Scenes:** none expected. A pawn's parts stay the same.
- **Tests:** every suite that touches the pawn table, AI activation or the ladder, plus a new `entity_registry_selftest`.

## Decisions for the owner

1. **Slot order in the entity table.**
   - **Today:** slots are kept in key order, so they shift when an entity joins. Ties in searches go by slot, which is deterministic on every machine.
   - **The state store refactor's direction:** slots never move, freed slots are reused after the history's depth, with generation counters.
   - **Proposal:** keep key order (by entity number) now, because ties then don't depend on join history. Adopt stable slots with generations when the store refactor does, for both at once.
2. **C++ only.** The pawn table has no GDScript twin, and without the library sensing falls back to physics queries. Proposal: the entity table stays C++ only. A GDScript twin would be one more copy to keep in step for little use, while the library is the main path on every platform built so far.
3. **The registry's home.** Proposal: a static class, `EntityRegistry`, because every entity uses it whichever game modules run, as with `EntityNumber`. The alternative is a GameMode module, which would make joining depend on the game mode being there.
4. **`facing` now or later.** Proposal: later, after step 10. Nothing in t0 flies, and the shortcut keeps it cheap whenever it comes. Its place is the network encoding, which the netcode track touches anyway.
5. **Sleeping now or later.** Proposal: later, measured first with an idle crowd. The battle wouldn't show a gain, and waking has to be complete, or a sleeping pawn misses a hit. That risk is worth taking only with a scene that pays for it.
6. **What lingers.** Proposal: projectiles, effects still running and booked actions. Sounds are left out until there's a sound system.
