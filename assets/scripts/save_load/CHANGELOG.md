<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the save and load system's running changelog. Newest first. -->

# Save and load changelog

Save and load is this folder: `SaveGame` (saving, loading and the file format). Design: [docs/save_load/SAVE_LOAD_PROPOSAL.md](../../../docs/save_load/SAVE_LOAD_PROPOSAL.md). Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-01

- **Step 1: entities** (the owner agreed the proposal on 2026-11-30, with the AI's mind saved too). `SaveGame.save_now`, `request_save` (at the next tick boundary), `load_now`, `read_header`, and the file format (`PBSV`, format 1, zstd, `NetPackets` values, checked before it's trusted). Each entity's identity and its saved state entries by name; loading rebuilds entities under their ids through the rollback load path and records the loaded tick. New elsewhere: the `unsaved` entry word and `save_values` / `load_saved_values` (`TickStateComponent`), `restore_entity`, `remove_all_entities`, `get_next_entity_id`, `set_next_entity_id` and `has_clients` (`NetworkSession`), and `TickDriver.commit_now`. `save_load_selftest`: a mass battle saved mid-fight, played on 60 ticks, loaded, and saved again at the same tick gives the same entities and values; broken, cut-short, newer and foreign files are refused.
