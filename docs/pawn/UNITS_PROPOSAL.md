# Step 10: units (proposal)

**Status:** built (2026-11-30), as below; see "As built" at the end. Decisions 1 to 6 are settled, and combos moved onto the status system (decision 7). Pawn spec 16.10 step 10. Its design is agreed in pawn spec 16.3 ("Building pawns: definitions, sets and spawning", 2026-11-23 and 2026-11-24). Step 11 (content: the swordsman and the archer, four factions on one body scene, the eight role scenes gone) follows it.

The goal: a designer makes a unit from data (an archetype, the sets it carries, the faction it fights for), and spawning takes that data. No hand-made scene per unit and faction.

## Today, in short

- **Units are scenes.**
  - The mass battle registers eight role scenes (`faction_goblin_melee.tscn`, `faction_goblin_blue_archer.tscn` and the rest), one per faction and role.
  - Each archer scene inherits its faction's base scene and overrides one ability (`RangedAttack` with `archer_bolt_attack.tres`). Team and look live on the base scenes.
- **The pawn initializer** (`PawnInitializer`) fills in a pawn's parts from `PawnDefaultsRes.parts`, a list of part scenes, with an `ai_brain` special case that swaps one part for another. The pawn scene's own parts win. There's no per-unit layer between the scene and the game's defaults.
- **Definitions** exist for abilities (`AbilityDefinition` with variants), projectiles and AI behaviours (`AIBehaviourDefinition`). `DefinitionRegistry` gives each definition file a small index the same on every machine. There's no `PawnDefinition`, ability or behaviour set, faction or spawn list.
- **Spawning** is by registered type name: `NetworkSession.register_type(name, scene)`, then `SpawnManager.spawn(type, group)`, and `PawnSpawner.pawn_type`. The spawn message carries the type name. Team comes from the scene or is set after the spawn. Respawn and body delays already go through the tick scheduler (step 1).
- **Team attitudes** are `TeamAttitude` resources on the `TeamRegistry` module, by team number.
- **Spawn cost:** 6.3 ms a spawn in the mass battle after the caches of 2026-11-29. Building the scene is 0.7 ms of that, and entering the tree 3.1 ms.

## The parts

| Part | What | Needs | Tests |
|---|---|---|---|
| **10a** | **`PawnDefinition`:** an archetype resource (the body scene; per part a scene, a definition or nothing; tags given at spawn; the eye height; **starting values**). The initializer reads it: the pawn scene's own part, then the definition's, then the game's default. The `ai_brain` special case goes | — | a pawn from a definition matches one built by hand; precedence both ways; starting values applied |
| **10b** | **Ability sets:** `AbilitySet` (abilities, each a scene or a definition). `AbilityManager.grant_set(set, source)` and `revoke_set(source)`, used by spawning; a definition lists its sets | 10a | grant and revoke by source; a name clash: the later set wins; rollback unchanged |
| **10c** | **Behaviour sets:** `BehaviourSet`; `AIBehaviourManager.grant_set` and `revoke_set`, **swappable in play** (the AI is server-only and never rolls back): a change waits for the pawn's next AI step, keeps the name order, and gives the C++ decider the new brain | 10a | a swap mid-fight; C++ against GDScript after a swap; the order by name |
| **10d** | **Factions and spawn lists:** `Faction` (name, team, look, its spawn list, its attitudes to other factions) and `SpawnList` (pawn definitions with weights). `TeamRegistry` reads attitudes from factions | 10a | a mixed squad from one list in the same order on every machine; a faction's look and attitudes |
| **10e** | **Spawning by definition:** `SpawnManager.spawn_unit(definition, faction, place)`; `PawnSpawner` takes a spawn list or a definition, and a faction. The spawn message says "pawn definition, faction, sets" by registry index. Each definition is built once into a packed scene in memory, and spawns instance that | 10a–10d | a networked spawn by index on a client; spawn cost against today's 6.3 ms; the determinism check |

Order: 10a, then 10b and 10c (independent), then 10d, then 10e.

## The shapes

### The pawn definition (10a)

- **Today:** a role scene per unit and faction, and one game-wide list of default parts.
- **Proposal:**
  - **`PawnDefinition`** (a `Resource`, in the definitions folder so it gets a registry index) holds:
    - the body scene (the pawn scene, `pawn.tscn` by default);
    - a list of part overrides, each a part name with a scene, a definition, or "leave out";
    - the ability and behaviour sets it carries (10b, 10c);
    - tags given at spawn;
    - the eye height;
    - **starting values:** stat name to its starting base (Health 120, MoveSpeed 4). This is the owner's spawn profile idea: one place per unit type for the values a fresh unit starts with, which later perks or upgrades can change for every future spawn of that type.
  - **The initializer** builds each part from the scene's own node (kept), then the definition's override, then the game's default (`PawnDefaultsRes.parts`), in the fixed part order. That's the precedence spec 16.3 agreed: a pawn built by hand in the editor still works.
  - **A part from a definition:** the part's script is made in code and given the definition (`apply_definition`). Names come from the scene's root or the definition, never from build order, since names set the decider's order, random numbers and rollback paths.
  - **The `ai_brain` special case goes:** a definition replaces the AI part like any other.
  - **Starting values** are applied as the status manager gets ready, before the first tick is recorded, so rollback sees them as the pawn's first state.

### Ability and behaviour sets (10b, 10c)

- **Today:** abilities and behaviours are children in a scene; a unit that differs needs its own scene.
- **Proposal:**
  - **`AbilitySet` and `BehaviourSet`:** lists of entries, each a premade scene or a definition (with its variant).
  - **Combining:** behaviours are kept sorted by name, so the order sets came in never changes a decision. Two entries with the same name: the later one replaces the earlier (set order, then entry order).
  - **Granting by source:** `grant_set(set, source)` and `revoke_set(source)` on both managers. A unit's own sets come from its definition, with the definition as their source; a pickup's would come from the pickup.
  - **In play:**
    - **Behaviour swaps in tier 0.** The AI is server-only and never rolls back. A change waits for the pawn's next AI step, and the C++ decider gets the new brain (`AIDecider.add_brain` already shares brains by content).
    - **Ability grants in play are tier 1** (spec 16.3). They need a rolled-back granted list, a scheduled tick, and the AI gaining a behaviour for a new ability. In t0, sets are granted at spawn only, before the first tick, which rollback already handles.

### Factions and spawn lists (10d)

- **Today:** team and look are on base scenes, attitudes by team number.
- **Proposal:**
  - **`Faction`:** name, team number, its default spawn list, and its disposition to other factions (floor and cap, as `TeamAttitude` now). No look: that's the graphics pass (decision 5).
  - **`SpawnList`:** pawn definitions with weights. Who comes next is picked with `DeterministicRandom` (the spawner's number and its spawn count), so every machine and every replay spawns the same squad. Shares ("a quarter archers") are weights, kept exact by a running count.
  - **`TeamRegistry`** fills its attitude table from the factions in play, beside its own `attitudes` list.

### Spawning by definition (10e)

- **Today:** registered type names and a scene per unit.
- **Proposal:**
  - **`SpawnManager.spawn_unit(definition, faction, place)`** and **`PawnSpawner`'s** `spawn_list` or `definition`, with `faction`. `pawn_type` stays for a game that registers its own scenes.
  - **The network:** the spawn message carries the definition's and the faction's registry indexes (and the sets', when a spawner adds any). A client builds the same pawn from the same files. The join check already compares definition files.
  - **Built once:** the first spawn of a definition builds the pawn from its data, then packs it (`PackedScene.pack`) and keeps it in memory, and later spawns instance it. Spec 16.3 suggested this if building in code is slow. It also puts the definition's work into the 0.7 ms instance step rather than the 3.1 ms entering-the-tree step.

## What it touches

- **GDScript:**
  - `PawnDefinition`, `AbilitySet`, `BehaviourSet`, `Faction`, `SpawnList` (new resources).
  - `PawnInitializer` (definitions, precedence, no `ai_brain`), `PawnDefaultsRes`.
  - `AbilityManager` and `AIBehaviourManager` (`grant_set`, `revoke_set`), `StatusManager` (starting values).
  - `SpawnManager`, `PawnSpawner`, `NetworkSession` (spawn by index), `TeamRegistry` (factions' attitudes), `DefinitionRegistry` (the new folders).
- **C++:** none expected. The decider already takes new brains.
- **Scenes:** none changed in step 10. Step 11 replaces the eight role scenes with definitions.
- **Tests:** a new `units_selftest`; the decider's comparison after a behaviour swap; the determinism check; spawn cost.

## Decisions for the owner

1. **Starting values in the pawn definition.** *Decided: yes* (the owner: "the respawn/refresh definition"). Stat name to base value, applied at spawn. Perks wait for the stats pass.
2. **Abilities granted and revoked in play, fully** (the owner asked for the whole of it, no interim step).
   - **What it needs:**
     - **State with room to change:** the store fixes an entity's cells when it's made, so a new ability has nowhere to put its state.
     - **The list of abilities as the truth, rolled back:** after any load (a rollback, a snapshot, a replay seek), the ability manager makes its nodes match the list, making the missing ones and switching off the ones not in it.
     - **Ids the same everywhere:** a granted ability's definition registry index; one built into a scene, its node name.
     - **Node lifetime:** a revoked node is kept, switched off, for the history depth (64 ticks), then freed, so a rollback can bring it back.
     - **The AI:** a behaviour for a granted ability (its definition's `ai_behaviour`) when none uses its tag.
   - **Design: one section of the pawn's state holding a record per ability** (the owner's idea): `[ability id, source, started_at, ends_at, ready_at, charges, ..., timeline_state]`, appended and removed as abilities come and go, one pushed cell written when any ability's state changes. Every ability goes through it, the ones a unit starts with too, so there is one path. The standard design: Unreal GAS keeps a pawn's granted abilities as one replicated array with per-item changes (`FastArraySerializer`).
   - **Cost:** CPU is negligible (a few ints per ability, written only on a change). Bandwidth is the real cost: delta snapshots compare whole cells, so one cooldown starting sends the section (about 100 bytes for ten abilities, against 2 to 4 for one cell today). The fix, also standard, is per-record delta in the codec (`NetCodec` and `NetPackets`): only changed records against the client's baseline.
   - **Order:** the section and reconciling, with whole-cell snapshots; measure the bytes (`net_cost_measure`); per-record delta in the codec. First in step 10, since ability sets build on it.
3. **Built once and kept as a packed scene.** *Decided: yes,* profiled well (a spawn built from data against one instanced from the packed scene, alone and in the mass battle) before it's kept.
4. **Factions and hostility.** *Decided* (the owner, 2026-11-29: keep memory's hostility apart from the faction's, since it opens design space; the AI checks either):
   - **Faction disposition** (global): how one faction regards another in general, the table `TeamRegistry` holds, keyed by faction (and by team number for a game without factions).
   - **Hostility** (local, per pawn): what its memory gathered from what it sensed (acts, damage), fading. It's memory's own column, no longer raised to a team floor.
   - Memory has two selectors, `target/disposition` (the faction table's value for the entity, once recognised) and `target/hostility` (the pawn's own), and the AI checks either (`AIAnyCondition`): attack when the disposition is hostile, or the hostility has reached 1.
   - **This changes step 8h:** the floored hostility column becomes `disposition` (the faction's floor once recognised, within its cap), and `hostility` is what was gained. The built-in behaviours' conditions become "any of" checks.
5. **A faction's look.** *Decided: none for now* (the owner: no hard-coded tint; that's the graphics pass). The mass battle tells factions apart by model already, so there's no placeholder shader.
6. **Spawning by type name.** *Decided: both stay.* `spawn("goblin_melee")` (a scene registered under a name) beside `spawn_unit(definition, faction)` (built from data), as calls in code.
7. **Combos on the status system.** *Decided* (the owner, 2026-11-30: one system for timed pawn state, like a stance system). A hit applies a timed effect to its own pawn granting a window tag (`status.combo.1`); a follow-up requires it in its start requirements and uses it up when it starts (`consumes`). Narrower gates come from the tag tree (`status.combo.2.stance_x` passes a requirement for `status.combo.2`). Effects a pawn applies to itself run on the predicting client, so windows are predicted.

## As built

- **10a, the pawn definition:** `PawnDefinition` (`units/`), read by `PawnInitializer` (replacements and leave-outs; `PawnDefaultsRes.replacements` replaces `ai_brain`), `AbilityManager` and `AIBehaviourManager` (their sets, at ready), `OwnedTags` (tags), `StatusManager` (starting values) and `Pawn` (eye height).
- **10b, abilities:** the ability section (`AbilityManager.ability_records`), grants and revokes by source, `AbilitySet`; per-record delta in `NetCodec` and `NetworkSession`, in a compact layout of its own (the mass battle's snapshots: 14,092 bytes before the section, 13,394 with it).
- **10c, behaviours:** `BehaviourSet`; `AIBehaviourManager.grant_set`/`revoke_set`, applied at the pawn's next AI step.
- **10d, factions:** `Faction`, `SpawnList`, `TeamRegistry.bring_into_play`; memory's `hostility` and `disposition` apart.
- **10e, spawning:** `SpawnManager.spawn_unit`, `PawnSpawner.spawn_list`/`faction`, the spawn packet carries the definition's and faction's UIDs. The scene cache: 2.7 ms a pawn built from the body against 1.85 ms from the cached scene (`units_selftest`), so it's kept.
- **Step 11, content (2026-11-30):** the swordsman and the archer (`assets/scripts/resources/units/`) on one body (`unit_body.tscn`), four factions, the mass battle spawning from them with each faction's look put on by the sample, and the eight role scenes gone.
- **The cache inside the mass battle (measured 2026-11-30, `unit_spawn_measure`):** it loses there. A cached swordsman's spawn is 4.25 ms against 3.23 ms built from its body (an archer 3.37 against 3.01): the packed scene with every part filled in costs more to instance than the initializer saves. Decision 3 asked for it to profile well before it's kept, so it waits on the owner's call. A client joining the 400-pawn battle builds 399 units at about 3.3 ms each, 1.3 s in one frame.
