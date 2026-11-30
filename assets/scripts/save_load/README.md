<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the save and load overview, beside its code. -->

# Save and load

Saves a running game to a file and loads it back, so it carries on as if nothing happened (Unreal's SaveGame). One class, `SaveGame`, with static calls.

**Status:** step 1 of [docs/save_load/SAVE_LOAD_PROPOSAL.md](../../../docs/save_load/SAVE_LOAD_PROPOSAL.md) built: entities, offline or a server with no clients connected. Still to come, in order:
- world systems as save participants (spawners, terrain edits, factions, the game mode's rules)
- the AI's mind (memory, state, target, running behaviour, blackboard)
- scheduled actions saved by name
- loading with clients connected
- writing on a thread of its own

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview |
| [REFERENCE.md](REFERENCE.md) | Every class and function, generated from the code's doc comments (`python tools/docs/make_reference.py save_load`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first |
| `SaveGame.gd` | Saving, loading, reading a save's header; the file format |
| `tests/save_load_selftest` | A mass battle saved mid-fight and loaded back, entity by entity; broken and foreign files refused |

## Saving and loading

```gdscript
SaveGame.request_save("user://saves/slot1.sav", "Before the bridge")   # at the next tick boundary
SaveGame.save_now("user://saves/slot1.sav")                            # between ticks only
SaveGame.load_now("user://saves/slot1.sav")                            # between ticks: OK, or why not
SaveGame.read_header("user://saves/slot1.sav")                         # name, tick, date, for a menu
```

**What's saved:**
- **Each entity's identity:** its id, its type (or its unit definition and faction, by resource UID), its owner and its position.
- **Its saved state:** every `TickStateComponent` state entry, by name, unless the entry says `unsaved`, and its sync entries (as `sync:<name>`).

Names, not positions in a list: an entry added since the save keeps its value, and a saved one no longer listed is skipped.

**What loading does:**
1. Removes every entity.
2. Sets the tick.
3. Builds each saved entity again under its own id, in id order.
4. Writes its values back through the same path a rollback load uses (`TickStateComponent.load_saved_values`).
5. Records the tick (`TickDriver.commit_now`), so the history holds what the save had.

A unit built from its definition gets its ability and behaviour sets, then its saved ability section rebuilds anything granted or revoked since.

**The file:**
- **Header:** `PBSV`, the format number, and the body's raw and compressed sizes.
- **Body (zstd):** the header values (format, content hash, name, tick, tick rate, date, next entity id, entity count), then each entity. Values are written with `NetPackets.write_value`.
- **Refused:** a file is refused if it's cut short, claims too much, comes from a newer format, or was made by a build with other content (the content hash the network handshake compares).

## Not yet

- **World systems:** spawners keep their own lists, so a test switches them off before a round trip. Until step 2, a loaded game's spawners don't know the pawns they had.
- **The player's pawn:** after a load the player doesn't possess it again (the possession coordinator joins in step 2).
- **AI memory:** a loaded AI senses afresh until step 2a.
