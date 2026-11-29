# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## A set of AI behaviours a designer combines (melee fighter, ranged), each a premade behaviour scene or an [AIBehaviourDefinition],
## granted together by a source ([method AIBehaviourManager.grant_set]) and revoked together ([method AIBehaviourManager.revoke_set]).
## A [PawnDefinition] lists the sets its unit's AI weighs. Behaviours are kept sorted by name, so the order sets come in never changes a
## decision; two entries with the same name: the later one replaces the earlier. Design: pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md.
class_name BehaviourSet
extends Resource

## The behaviours, each a premade scene (its root a behaviour) or a behaviour definition.
@export var behaviours: Array[Resource] = []
