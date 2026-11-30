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
const FORMAT_VERSION := 1
## The first four bytes of every save file.
const MAGIC := "PBSV"
## The largest body a file may claim once decompressed: past it the file counts as broken (a corrupt one could claim gigabytes).
const MAX_BODY_BYTES := 256 * 1024 * 1024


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
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(bytes)
	var error := file.get_error()
	file.close()
	return error


## Saves at the next tick boundary (before the next tick starts), so every value comes from one tick. Safe to call any time.
static func request_save(path: String, save_name := "") -> void:
	TickDriver.scheduler.book(TickDriver.tick + 1, func() -> void: save_now(path, save_name))


## Loads a save now, between ticks: every entity there is goes, and the saved ones come back as they were. Returns OK, or why not:
## a client, during a tick, clients connected (not yet: step 4), a file that isn't a save or is broken, or one made by different
## content (its content hash, the one the network handshake compares).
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
	apply(data)
	return OK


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
	for entity: NetworkEntity in NetworkSession.get_entities():
		var pawn := entity.get_parent() as Pawn
		entities.append({
			"id": entity.entity_id,
			"type": entity.type_name,
			"owner": entity.owner_peer,
			"position": entity.get_position_or_null(),
			"definition": PawnDefinition.uid_of(pawn.definition) if pawn and pawn.definition else 0,
			"faction": PawnDefinition.uid_of(pawn.faction) if pawn and pawn.faction else 0,
			"values": entity.state.save_values(tick) if entity.state else {},
		})
	return {
		"header": {
			"format": FORMAT_VERSION,
			"content_hash": NetworkSession.content_hash(),
			"name": save_name,
			"tick": tick,
			"tick_rate": TickDriver.get_tick_rate(),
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
	TickDriver.set_tick(tick)
	var made: Array = [] # [entity, values]
	var saved: Array = data.entities
	saved.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	for entry: Dictionary in saved:
		var definition: PawnDefinition = PawnDefinition.from_uid(int(entry.definition)) if int(entry.definition) != 0 else null
		var faction: Faction = Faction.from_uid(int(entry.faction)) if int(entry.faction) != 0 else null
		if int(entry.definition) != 0 and definition == null:
			push_warning("SaveGame: entity %d's unit definition isn't in this build; it isn't restored." % int(entry.id))
			continue
		var entity := NetworkSession.restore_entity(int(entry.id), String(entry.type), int(entry.owner), entry.position, definition, faction)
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
	if not (header is Dictionary) or not (header as Dictionary).has("tick") or body.get_available_bytes() < 4:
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


# True if a read entity has what loading needs, of the right types.
static func _entity_fits(entry: Dictionary) -> bool:
	return entry.get("id") is int and entry.get("type") is String and entry.get("owner") is int and entry.get("definition") is int \
		and entry.get("faction") is int and entry.get("values") is Dictionary
