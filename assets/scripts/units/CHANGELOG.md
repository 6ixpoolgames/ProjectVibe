<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the units system's running changelog. Newest first. -->

# Units changelog

Units are this folder: `PawnDefinition` (a unit's archetype, as data), `Faction` (a side and its dispositions) and `SpawnList` (what a spawner fields, by weight). Design: [docs/pawn/UNITS_PROPOSAL.md](../../../docs/pawn/UNITS_PROPOSAL.md), pawn spec 16.3. Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-02

- **`SpawnList.pick(n)` keeps its picks** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md): spawn n costs only the spawns not worked out yet, the same sequence as before. A spawner's count grows without end over a long match. The faction test checks the attitude table doesn't depend on arrival order.

## 2026-11-30

- **The scene cache is off by default** (the owner, after the step 11 profiling): `PawnDefinition.cache_scenes` is false, so every spawn builds from the body, which measured faster in a running battle. It stays as a switch for comparing.
- **Spawn cost in the mass battle, measured** (step 11; new `samples/tests/unit_spawn_measure.tscn`, `--breakdown` for each node's `_ready` and the sample's handler step by step). With 200 pawns fighting, a unit's spawn was about 6.3 ms; 2.7 ms of it was the sample's `_lengthen_cooldowns` making definitions unique, setting cooldowns and gathering the abilities again (1.6 ms) for every pawn. The units now carry those cooldowns in their data (`sample_sprint`, `sample_jump`, `sample_dash` definitions on `unit_abilities.tscn`; the swings had theirs already), and the sample skips an ability that has its cooldown already, so a spawn is 3.0 to 4.3 ms. **The scene cache loses here:** a cached swordsman 4.25 ms against 3.23 ms built from its body (archer 3.37 against 3.01), consistent over five runs; the packed scene with every part filled in costs more to instance (1.17 against 0.69 ms) than the initializer saves. Left on pending the owner's call. A client joining the 400-pawn battle builds 399 units at about 3.3 ms each (0.9 ms building, 2.4 ms entering the tree): the 1.3 s join stall is that, in one frame (`mass_battle_net_measure` now prints a client's unit spawns and their cost).
- **Step 11, the first content** (docs/pawn/UNITS_PROPOSAL.md): a swordsman and an archer as unit definitions (`resources/units/swordsman.tres`, `archer.tres`) on one body (`scenes/samples/unit_body.tscn`, the faction goblin with no ranged attack or archer behaviours, `unit_abilities.tscn`). The swordsman's ability set grants the plain bolts (a player who takes one can still shoot); the archer's grants the 6-bolt magazine (`archer_bolt_attack.tres`) and its behaviour set Shoot and Keep Distance (new `ai_behaviours/keep_distance.tres`). Four factions (`red_goblins`, `blue_goblins`, `green_goblins`, `soldiers`, teams 1, 2, 3 and 0), whose own spawn list is the swordsmen; `archers.tres` for the archer spawners. The mass battle spawns them all from these, puts each faction's look on by team (the base gives a faction no look), and the eight role scenes (`faction_*_melee`, `faction_*_archer`) and `faction_goblin_green.tscn` are gone. `archer_switch_selftest` finds archers by their definition.
- **Built** (step 10 of docs/pawn/UNITS_PROPOSAL.md): `PawnDefinition` (body, replacements, leave-outs, ability and behaviour sets, tags, starting values, eye height), `Faction`, `SpawnList`, and the scene cache: each definition keeps one packed scene with the game's default parts filled in (`PawnDefinition.cache_scenes`). Measured in `units_selftest` (30 pawns each way, three runs): 2.7 ms a pawn built from the body, 1.85 ms from the cached scene, so it's kept. Every node is made local when packing, since a packed scene can't delete a node of an instanced sub-scene (a left-out component), and the definition isn't saved in the scene (the two would hold each other and never be freed).
