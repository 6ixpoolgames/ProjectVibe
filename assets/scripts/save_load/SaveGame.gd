# Written by Claude (claude-opus-5-5), 2026-12-01. History: save_load/CHANGELOG.md.
## Saves a running game to a file and loads it back, so it carries on as if nothing happened (Unreal's SaveGame).
##
## A save holds every entity: who it is (its type, or its unit definition and faction, by resource UID; its id and owner) and its saved
## state, each [TickStateComponent] entry not marked [code]unsaved[/code], by name ([method TickStateComponent.save_values]). Saving
## happens between ticks, on the authority (offline, or a server or host). Loading clears every entity, sets the tick, builds each
## saved entity again under its own id and puts its values back through the rollback load path. Names, not positions, so a save made
## before an entry was added or removed still loads. Design: docs/save_load/SAVE_LOAD_PROPOSAL.md.
## [codeblock]
## SaveGame.request_save("user://saves/slot1.sav", "Before the bridge")   # at the next tick boundary
## SaveGame.load_now("user://saves/slot1.sav")                            # between ticks
## [/codeblock]
## Step 1 of the proposal: entities, offline or a server with no clients connected. World systems (spawners, terrain, factions), the
## AI's mind, scheduled actions and loading with clients connected come next.
class_name SaveGame
extends RefCounted

## The file's own format number. A file with a higher one is refused; older ones load through migrations as the format grows.
const FORMAT_VERSION := 2 # 2: int arrays in the compact NetPackets.Tag.INT_ARRAY (version 1 files still load)
## The first four bytes of every save file.
const MAGIC := "PBSV"
## The largest body a file may claim once decompressed: past it the file counts as broken (a corrupt one could claim gigabytes).
const MAX_BODY_BYTES := 256 * 1024 * 1024
## The largest entity id a save may hold: spawn packets carry ids in 32 bits.
const MAX_ENTITY_ID := 0xFFFFFFFF
## What a save is written to first, beside the slot, before it replaces the slot.
const TEMP_SUFFIX := ".tmp"


## Saves now, between ticks: the state as recorded at the last tick. Returns OK, or why not (a client can't save; during a tick or a
## rollback's replay it can't either, so use [method request_save]).
static func save_now(path: String, save_name := "") -> Error:
	if NetworkSession.is_client():
		push_warning("SaveGame: only the server, a host or an offline game saves.")
		return ERR_UNAUTHORIZED
	if TickDriver.is_in_tick() or TickDriver.is_resimulating():
		push_warning("SaveGame: not during a tick; use request_save, which waits for the next tick boundary.")
		return ERR_BUSY
	var bytes := to_bytes(gather(TickDriver.tick, save_name))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	# Written beside the slot, then put in its place, so a crash or a full disk part way leaves the last good save as it was.
	var temp := path + TEMP_SUFFIX
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	if error != OK:
		DirAccess.remove_absolute(temp)
		return error
	error = DirAccess.rename_absolute(temp, path)
	if error != OK and FileAccess.file_exists(path):
		# Some platforms won't rename over a file: the old one goes first. The new one is already complete beside it.
		DirAccess.remove_absolute(path)
		error = DirAccess.rename_absolute(temp, path)
	return error


## Saves at the next tick boundary (before the next tick starts), so every value comes from one tick. Safe to call any time.
static func request_save(path: String, save_name := "") -> void:
	TickDriver.scheduler.book(TickDriver.tick + 1, func() -> void: save_now(path, save_name))


## Loads a save now, between ticks: every entity there is goes, and the saved ones come back as they were. Returns OK, or why not:
## a client, during a tick, clients connected (not yet: step 4), a file that isn't a save or is broken (checked in full before anything
## is removed), one made by different content (its content hash, the one the network handshake compares), or at another tick rate
## (its timers are tick deadlines). Step 1 restores entities only: a possessed pawn, respawns and spawners' lists aren't restored yet,
## and loading warns when the game has them.
static func load_now(path: String) -> Error:
	if NetworkSession.is_client():
		return ERR_UNAUTHORIZED
	if TickDriver.is_in_tick() or TickDriver.is_resimulating():
		return ERR_BUSY
	if NetworkSession.has_clients():
		push_warning("SaveGame: loading with clients connected comes later; disconnect them first.")
		return ERR_UNAVAILABLE
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var data := from_bytes(FileAccess.get_file_as_bytes(path))
	if data.is_empty():
		return ERR_FILE_CORRUPT
	var header: Dictionary = data.header
	if int(header.get("content_hash", 0)) != NetworkSession.content_hash():
		push_warning("SaveGame: %s was made by a build with other content; it isn't loaded." % path)
		return ERR_INVALID_DATA
	if int(header.get("tick_rate", 0)) != TickDriver.get_tick_rate():
		push_warning("SaveGame: %s was saved at %d ticks a second and the game runs at %d; its timers would be wrong, so it isn't loaded."
			% [path, int(header.get("tick_rate", 0)), TickDriver.get_tick_rate()])
		return ERR_INVALID_DATA
	_warn_what_isnt_restored()
	apply(data)
	return OK


# Step 1 restores entities, not the wiring around them; until the later steps, a load with these in play says so.
static func _warn_what_isnt_restored() -> void:
	var missing: Array[String] = []
	var coordinator: PossessionCoordinator = GameMode.possession_coordinator
	if coordinator and coordinator.get_pawn_of() != null:
		missing.append("the player's pawn isn't possessed again and won't respawn")
	var root := (Engine.get_main_loop() as SceneTree).root
	for node in root.find_children("*", "Node3D", true, false):
		if node is PawnSpawner and (node as PawnSpawner).active:
			missing.append("spawners keep their lists and may refill on top of the loaded units")
			break
	if not missing.is_empty():
		push_warning("SaveGame: loading restores entities only so far (save/load step 1): %s." % "; ".join(missing))


## A save's header without loading it, for a menu: name, tick, date and so on. Empty if the file isn't a save.
static func read_header(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data := from_bytes(FileAccess.get_file_as_bytes(path))
	return data.get("header", {})


## Everything a save holds at this tick, as {header, entities}: each entity
## [code]{id, type, owner, position, definition, faction, values}[/code]. What [method save_now] writes.
static func gather(tick: int, save_name := "") -> Dictionary:
	var entities: Array = []
	var unsaved_resources := 0
	for entity: NetworkEntity in NetworkSession.get_entities():
		if entity.is_lingering:
			continue # despawned already, only waiting on its own code; it would come back active
		var pawn := entity.get_parent() as Pawn
		# A definition or faction made in code has no UID, so a load couldn't find it again.
		if pawn and ((pawn.definition and PawnDefinition.uid_of(pawn.definition) == 0) or (pawn.faction and PawnDefinition.uid_of(pawn.faction) == 0)):
			unsaved_resources += 1
		entities.append({
			"id": entity.entity_id,
			"type": entity.type_name,
			"owner": entity.owner_peer,
			"position": entity.get_position_or_null(),
			"definition": PawnDefinition.uid_of(pawn.definition) if pawn and pawn.definition else 0,
			"faction": PawnDefinition.uid_of(pawn.faction) if pawn and pawn.faction else 0,
			"values": entity.state.save_values(tick) if entity.state else {},
		})
	if unsaved_resources > 0:
		push_warning("SaveGame: %d units use a definition or faction made in code (no resource file), which a load can't find again; save them as .tres files." % unsaved_resources)
	return {
		"header": {
			"format": FORMAT_VERSION,
			"content_hash": NetworkSession.content_hash(),
			"name": save_name,
			"tick": tick,
			"tick_rate": TickDriver.get_tick_rate(),
			"match_seed": GameMode.match_seed,
			"saved_at": Time.get_datetime_string_from_system(true),
			"next_entity_id": NetworkSession.get_next_entity_id(),
			"entity_count": entities.size(),
		},
		"entities": entities,
	}


## Puts a gathered save back: clears every entity, sets the tick, builds the saved ones under their ids, then gives each its values
## and records that tick, so the history holds it as the save had it.
static func apply(data: Dictionary) -> void:
	var header: Dictionary = data.header
	var tick := int(header.tick)
	NetworkSession.remove_all_entities()
	if not NetworkSession.get_entities().is_empty():
		NetworkSession.remove_all_entities() # one spawned while the others were removed would hold a saved id
	# The old timeline's bookings (respawns, body removal) would fire on the wrong tick, or all at once; the later save/load steps
	# save them. Until then they go.
	TickDriver.scheduler.clear()
	TickDriver.set_tick(tick)
	if header.get("match_seed") is int:
		GameMode.match_seed = int(header.match_seed) # random rolls go on as they would have
	var made: Array = [] # [entity, values]
	var saved: Array = data.entities
	saved.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	for entry: Dictionary in saved:
		var definition: PawnDefinition = PawnDefinition.from_uid(int(entry.definition)) if int(entry.definition) != 0 else null
		var faction: Faction = Faction.from_uid(int(entry.faction)) if int(entry.faction) != 0 else null
		if int(entry.definition) != 0 and definition == null:
			push_warning("SaveGame: entity %d's unit definition isn't in this build; it isn't restored." % int(entry.id))
			continue
		# A player who owned it then isn't here now (loading needs the clients gone): a saved owner other than this machine's own
		# would be an id that never comes back, so it belongs to nobody, and possession can give it out again.
		var owner := int(entry.owner)
		if owner != 0 and owner != NetworkSession.get_local_peer():
			owner = 0
		var entity := NetworkSession.restore_entity(int(entry.id), String(entry.type), owner, entry.position, definition, faction)
		if entity:
			made.append([entity, entry.values])
	# Values after every entity is built, so one that names another (a target, an owner) finds it.
	for pair: Array in made:
		var entity: NetworkEntity = pair[0]
		if is_instance_valid(entity) and entity.state:
			entity.state.load_saved_values(pair[1], tick)
	NetworkSession.set_next_entity_id(int(header.get("next_entity_id", 1)))
	TickDriver.commit_now(tick)


## A gathered save as file bytes: the magic, the format, the body's sizes, then the body (header and entities, as NetPackets values)
## compressed with zstd.
static func to_bytes(data: Dictionary) -> PackedByteArray:
	var body := NetPackets.new_buffer()
	NetPackets.write_value(body, data.header, StateEncoding.RAW)
	body.put_u32((data.entities as Array).size())
	for entry: Dictionary in data.entities:
		NetPackets.write_value(body, entry, StateEncoding.RAW)
	var raw := body.data_array
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := StreamPeerBuffer.new()
	out.put_data(MAGIC.to_ascii_buffer())
	out.put_u16(FORMAT_VERSION)
	out.put_u32(raw.size())
	out.put_u32(packed.size())
	out.put_data(packed)
	return out.data_array


## File bytes back as {header, entities}; empty if they aren't a save, are cut short or corrupt, claim too much, or come from a newer
## format. Everything is checked before it's trusted: a save is a file anyone could edit.
static func from_bytes(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 14 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		return {}
	var reader := StreamPeerBuffer.new()
	reader.data_array = bytes
	reader.seek(4)
	var format := reader.get_u16()
	var raw_size := reader.get_u32()
	var packed_size := reader.get_u32()
	if format < 1 or format > FORMAT_VERSION or raw_size > MAX_BODY_BYTES or packed_size != bytes.size() - 14:
		return {}
	var raw := bytes.slice(14).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return {}
	var body := NetPackets.reader(raw)
	var header: Variant = NetPackets.read_value(body)
	if not (header is Dictionary) or not (header as Dictionary).get("tick") is int or int(header.tick) < 0 \
			or not (header as Dictionary).get("next_entity_id", 1) is int or body.get_available_bytes() < 4:
		return {}
	var count := body.get_u32()
	if count > raw_size: # each entity takes at least a byte
		return {}
	var entities: Array = []
	for i in count:
		var entry: Variant = NetPackets.read_value(body)
		if not (entry is Dictionary) or not _entity_fits(entry):
			return {}
		entities.append(entry)
	return {"header": header, "entities": entities}


# True if a read entity has what loading needs, of the right types: checked for every entity before a load removes anything.
static func _entity_fits(entry: Dictionary) -> bool:
	var position: Variant = entry.get("position", 0)
	return entry.get("id") is int and int(entry.id) > 0 and int(entry.id) <= MAX_ENTITY_ID and entry.get("type") is String \
		and entry.get("owner") is int and entry.get("definition") is int and entry.get("faction") is int and entry.get("values") is Dictionary \
		and (position == null or position is Vector3 or position is Vector2)
