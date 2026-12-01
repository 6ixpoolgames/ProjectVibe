# VFX: changelog

Newest first. The effect files, tools and fork have their own changelogs: `docs/vfx/CHANGELOG.md` and `tools/vfx/CHANGELOG.md`.

## Refactor tags

| Where | What and why |
|---|---|

## 2026-12-01: VfxManager (proposal step 3)

- **`VfxManager`,** a GameMode module, added to `project_base/game_mode/modules`. It plays cues:
  - keyed by entity, definition, start tick and salt,
  - never started on re-run ticks,
  - predicted cues a rollback took away fade out,
  - seeded from the key,
  - starting part way through when they arrive late, and seekable for replays,
  - capped by budget classes and an overall cap,
  - bound to sockets (named node, bone, or stand-in bone),
  - scaled to the body for body-wrapping effects,
  - warmed up at start.

  Ability cues need no code: the manager watches each pawn's abilities (only when its `readiness_version` moves) and plays the mapped cue from the ability's replicated `started_at`.
- **A code-made definition** is keyed by its settings, never its instance id, which differs between machines and would change keys and seeds. Two definitions made in code with the same effect had shared a key.
- **Where nothing draws,** one-shots end on the tick their effect's duration gives, so headless runs and servers don't keep them.
- **`VfxCueDefinition`, `VfxBudget`, `VfxInstance`;** tests in `tests/vfx_selftest`.
