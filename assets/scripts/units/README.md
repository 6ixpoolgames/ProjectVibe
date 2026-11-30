<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the units overview, beside its code. -->

# Units

What a kind of unit is, as data: a swordsman or an archer is a `PawnDefinition` file, not a scene of its own. A `Faction` is a side, and a `SpawnList` says what a spawner fields.

**Status:** built, tier 0 (step 10 of [docs/pawn/UNITS_PROPOSAL.md](../../../docs/pawn/UNITS_PROPOSAL.md)). Not yet: a look per faction (the graphics pass), pooling (a ROADMAP to-do).

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class, setting and function, generated from the code's doc comments (`python tools/docs/make_reference.py units`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| `PawnDefinition.gd` | A unit's archetype: its body, part replacements and leave-outs, ability and behaviour sets, starting tags and stat values |
| `Faction.gd` | A side: its team, its spawn list, and how it regards other factions in general |
| `SpawnList.gd` | Units by weight, picked by share in a fixed order |
| `tests/units_selftest` | The definition's wiring, behaviours swapped in play, the scene cache and its timing, spawn lists, factions |

## Spawning a unit

```gdscript
var swordsman: PawnDefinition = load("res://units/swordsman.tres")
var red: Faction = load("res://units/red_goblins.tres")
GameMode.spawn_manager.spawn_unit(swordsman, red)          # at a spawn point for red's team
```

A `PawnSpawner` with a `spawn_list` (or just a `faction`, using the faction's list) does the same on its own. On a network, the server sends the definition's and faction's resource UIDs and every client builds the same pawn, so both must be saved files.

## How a pawn is built from its definition

For each default part and component, by name: the pawn scene's own node wins, then the definition's `replacements`, then the game's (`PawnDefaultsRes.replacements`), then the default; `leave_out` names are skipped. Then, as the parts start: the ability sets' abilities and the behaviour sets' behaviours are added with the definition as their source (`unit:<uid>`), the tags are added as loose tags (so they roll back), and `starting_values` set each stat's base before its first value is taken. A perk that changes every future unit of a kind changes these values.

Every pawn is built from its definition's body by default. With `cache_scenes` on, each definition keeps one packed scene with the parts already filled in (`spawn_scene()`), built at its first spawn and again when the game's pawn defaults change; it's off because it measured slower in a running battle (`samples/tests/unit_spawn_measure`: a swordsman 4.25 ms cached against 3.23 ms from its body).

## Factions and hostility

A faction's `dispositions` go into the team attitude table (`TeamRegistry`) the first time one of its pawns spawns. Memory reads them as `disposition`, the general attitude, kept apart from `hostility`, what each pawn found by sensing. The AI's hostile-target check passes on either.

## Abilities and behaviours in play

Sets can be granted and revoked while playing: `pawn.ability_manager.grant_set(set, source)` / `revoke(source)` and `ai_behaviour_manager.grant_set(set, source)` / `revoke_set(source)`. Abilities travel in the ability section, so snapshots, rollback and replays follow; behaviours are server-only and change at the next AI step.
