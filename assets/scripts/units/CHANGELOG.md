<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the units system's running changelog. Newest first. -->

# Units changelog

Units are this folder: `PawnDefinition` (a unit's archetype, as data), `Faction` (a side and its dispositions) and `SpawnList` (what a spawner fields, by weight). Design: [docs/pawn/UNITS_PROPOSAL.md](../../../docs/pawn/UNITS_PROPOSAL.md), pawn spec 16.3. Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-11-30

- **Built** (step 10 of docs/pawn/UNITS_PROPOSAL.md): `PawnDefinition` (body, replacements, leave-outs, ability and behaviour sets, tags, starting values, eye height), `Faction`, `SpawnList`, and the scene cache: each definition keeps one packed scene with the game's default parts filled in (`PawnDefinition.cache_scenes`). Measured in `units_selftest` (30 pawns each way, three runs): 2.7 ms a pawn built from the body, 1.85 ms from the cached scene, so it's kept. Every node is made local when packing, since a packed scene can't delete a node of an instanced sub-scene (a left-out component), and the definition isn't saved in the scene (the two would hold each other and never be freed).
