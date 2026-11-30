<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the units system's running changelog. Newest first. -->

# Units changelog

Units are this folder: `PawnDefinition` (a unit's archetype, as data), `Faction` (a side and its dispositions) and `SpawnList` (what a spawner fields, by weight). Design: [docs/pawn/UNITS_PROPOSAL.md](../../../docs/pawn/UNITS_PROPOSAL.md), pawn spec 16.3. Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-11-30

- **Step 11, the first content** (docs/pawn/UNITS_PROPOSAL.md): a swordsman and an archer as unit definitions (`resources/units/swordsman.tres`, `archer.tres`) on one body (`scenes/samples/unit_body.tscn`, the faction goblin with no ranged attack or archer behaviours, `unit_abilities.tscn`). The swordsman's ability set grants the plain bolts (a player who takes one can still shoot); the archer's grants the 6-bolt magazine (`archer_bolt_attack.tres`) and its behaviour set Shoot and Keep Distance (new `ai_behaviours/keep_distance.tres`). Four factions (`red_goblins`, `blue_goblins`, `green_goblins`, `soldiers`, teams 1, 2, 3 and 0), whose own spawn list is the swordsmen; `archers.tres` for the archer spawners. The mass battle spawns them all from these, puts each faction's look on by team (the base gives a faction no look), and the eight role scenes (`faction_*_melee`, `faction_*_archer`) and `faction_goblin_green.tscn` are gone. `archer_switch_selftest` finds archers by their definition.
- **Built** (step 10 of docs/pawn/UNITS_PROPOSAL.md): `PawnDefinition` (body, replacements, leave-outs, ability and behaviour sets, tags, starting values, eye height), `Faction`, `SpawnList`, and the scene cache: each definition keeps one packed scene with the game's default parts filled in (`PawnDefinition.cache_scenes`). Measured in `units_selftest` (30 pawns each way, three runs): 2.7 ms a pawn built from the body, 1.85 ms from the cached scene, so it's kept. Every node is made local when packing, since a packed scene can't delete a node of an instanced sub-scene (a left-out component), and the definition isn't saved in the scene (the two would hold each other and never be freed).
