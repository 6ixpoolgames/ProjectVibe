<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the save and load system's running changelog. Newest first. -->

# Save and load changelog

Save and load is this folder: `SaveGame` (saving, loading and the file format). Design: [docs/save_load/SAVE_LOAD_PROPOSAL.md](../../../docs/save_load/SAVE_LOAD_PROPOSAL.md). Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-10

- **The AI's first-think wait is saved** (the AI changelog has how): save_load_selftest spawns a unit in play, saves while it waits to think, plays past the wait, loads, and checks the wait and the tick it waited from come back as saved, and that its AI doesn't think before then.


## 2026-12-04

- **Format 2**: saved state uses the codec's protocol 9, where int arrays of up to 255 slots have their own compact encoding. Version 1 saves still load (their arrays are in Godot's encoding, which the reader still knows).

## 2026-12-02

- **Review fixes** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md).
  - **Frozen pawns** keep their state.
  - **Owners:** a saved owner who isn't here on load (a departed client) gives the entity to nobody.
  - **Bookings:** the old timeline's scheduler bookings are cleared on load (the later steps save them).
  - **Match seed:** it's saved and restored.
  - **Tests:** `save_load_selftest` checks frozen pawns and owners.

## 2026-12-01

- **Review fixes.** A save is written beside the slot (`.tmp`) and then replaces it, so a crash or a full disk leaves the last good save. Every entity is checked before a load removes anything: a missing position, an id past 32 bits or a bad header tick makes the file broken. A save from another tick rate isn't loaded (its timers are tick deadlines). Lingering entities aren't saved (they came back active). Saving warns about units whose definition or faction was made in code (a load can't find them). Loading warns that a possessed pawn, respawns and spawners aren't restored yet (step 1). New checks in `save_load_selftest`.
- **Step 1: entities** (the owner agreed the proposal on 2026-11-30, with the AI's mind saved too). `SaveGame.save_now`, `request_save` (at the next tick boundary), `load_now`, `read_header`, and the file format (`PBSV`, format 1, zstd, `NetPackets` values, checked before it's trusted). Each entity's identity and its saved state entries by name; loading rebuilds entities under their ids through the rollback load path and records the loaded tick. New elsewhere: the `unsaved` entry word and `save_values` / `load_saved_values` (`TickStateComponent`), `restore_entity`, `remove_all_entities`, `get_next_entity_id`, `set_next_entity_id` and `has_clients` (`NetworkSession`), and `TickDriver.commit_now`. `save_load_selftest`: a mass battle saved mid-fight, played on 60 ticks, loaded, and saved again at the same tick gives the same entities and values; broken, cut-short, newer and foreign files are refused.
