# Written by Claude (claude-opus-5-5), 2026-11-04. History: netcode/CHANGELOG.md.
## The multiplayer session (autoload "NetworkSession"): connects machines, spawns entities on all of them, and moves inputs and
## snapshots between them. Offline it does nothing and entities play as single player.
##
## The standard model for competitive action games: the server is the authority and clients send it inputs only; a client runs ahead so
## its input for tick T arrives before the server runs T; its own pawn is predicted and corrected (reconciliation); everything else is
## drawn in the past between snapshots (interpolation); the server checks attacks (LagCompensation). It all runs inside TickDriver's
## ticks. Non-entity systems, such as terrain edits, send their own messages through world and client channels.
## [codeblock]
## NetworkSession.register_type("pawn", preload("res://pawn.tscn"))  # same types in the same order on every machine
## NetworkSession.world_root = $Entities
## NetworkSession.host(port)   # or NetworkSession.join(address, port)
## NetworkSession.spawn("pawn", peer_id, Vector3(0, 1, 0))   # on the server; a joining player spawns nothing by itself
## [/codeblock]
## Design: netcode spec 4, 6, 10, 11. Tick order, packet formats, time dilation and the rules: singletons/README.md.
extends Node
class_name NetworkSessionSingleton
# REFACTOR: one class doing many jobs, about 2000 lines: the connection and handshake, the entity list and spawning, the clock and
# time dilation, inputs, encoding and acknowledging snapshots (deltas, parts), reconciliation, interpolation, world and client
# channels, and connection statistics. Helpers with one job each (a snapshot sender and receiver, a clock, the channels) would be
# easier to read, test and extend; the autoload would keep the public API (reusable, extensible). See netcode/CHANGELOG.md.

## Server: hosting has started.
signal hosted
## Client: connected, past the handshake, and ticking.
signal joined
## Client: couldn't join, and why.
signal refused(reason: String)
## The connection ended; [signal connection_ended] was sent just before, with the reason.
signal disconnected
## Server: a client passed the handshake.
signal player_connected(peer: int)
## Server: a client has gone, and what it owns hasn't been removed yet, so a listener can keep something by giving it a new owner.
signal player_leaving(peer: int)
## Server: a client has gone, and what it owned has been removed.
signal player_left(peer: int)
## An entity was made on this machine, by spawn or a spawn packet.
signal entity_spawned(entity: NetworkEntity)
## An entity was removed on this machine.
signal entity_despawned(entity_id: int)
## An entity has a new owner, on every machine.
signal entity_owner_changed(entity: NetworkEntity)
## A connection ended, and why, for diagnostics. peer is 1 on a client (sent just before [signal disconnected]); on a server, once per client
## that goes, and 0 when the server stops. details: seconds_connected, seconds_since_heard, rtt_ms, loss_percent (-1: never measured).
signal connection_ended(peer: int, reason: String, details: Dictionary)

## Whether this machine is offline, a server, or a client.
enum Mode { OFFLINE, SERVER, CLIENT }

## The settings the server decides for everyone, so snapshots say what they are.
const SERVER_FEATURES: Array[String] = ["lag_compensation_enabled", "default_predicted"]
## What snapshots say when a client has sent no input lately.
const NO_MARGIN := 32767
## How many recent input packets count for the quick check that speeds up: half a second at 60 a second.
const MARGIN_SHORT_WINDOW := 30
## How many recent input packets count for the slow check that slows down: 5 seconds at 60 a second.
const MARGIN_LONG_WINDOW := 300

## Snapshots per second.
@export var snapshot_rate: int = 30
## How far in the past remote entities are drawn. Enough to always have two snapshots to blend between.
@export var interpolation_seconds: float = 0.1
## The most the adaptive version may draw in the past. Also limits how far back a client may claim to see.
@export var max_interpolation_seconds: float = 0.2
## Extra ticks of lead beyond half the round trip, so input still arrives on time when the connection wobbles.
@export var lead_margin_ticks: int = 3
## How far from its lead a client can drift before it jumps back, with dilation off.
@export var resync_threshold_ticks: int = 4
## How far ahead of its lead a client can drift before it jumps back, with dilation on. Dilation corrects gently, so this only
## covers things too big for that.
@export var resync_threshold_with_dilation_ticks: int = 15
## With dilation on, being behind is treated more urgently than being ahead: a tick behind is an input lost.
@export var resync_behind_with_dilation_ticks: int = 6
@export_group("Time dilation")
## Inputs should arrive at least this many ticks early. Below this in the last half second, the client speeds up.
@export var dilation_margin_low_ticks: int = 1
## If even the worst of the last 5 seconds is above this, the client is further ahead than it needs to be, and slows down.
@export var dilation_margin_high_ticks: int = 2
## How much to change speed per tick outside that range. Low enough not to overshoot on a late answer.
@export var dilation_gain: float = 0.02
## The fastest a client will run, as a fraction above normal speed. A few percent isn't noticeable.
@export var dilation_max_speedup: float = 0.05
## The slowest a client will run, as a fraction below normal speed.
@export var dilation_max_slowdown: float = 0.03
@export_group("Features")
## Your own pawn reacts at once and gets corrected. Off: it waits for the server, so what you do shows up after your ping.
@export var prediction_enabled: bool = true
## Your own pawn is corrected when the server disagrees. Off: it drifts, which shows what prediction alone would do.
@export var reconciliation_enabled: bool = true
## Remote entities are drawn in the past between snapshots. Off: they jump to each newest snapshot.
@export var interpolation_enabled: bool = true
## Remote entities move on from the newest snapshot if nothing newer has arrived. Off: they hold.
@export var extrapolation_enabled: bool = true
## The visible model hides a correction's jump. Off: you see the jump.
@export var correction_smoothing_enabled: bool = true
## During a rollback, remote entities stand on server data rather than where they're drawn. See TickStateComponent.
@export var follow_during_rollback: bool = false
## A client's lead follows its connection. Off: it's set once, and jumps back when it drifts.
@export var time_dilation_enabled: bool = true
## More jitter draws remote entities further in the past. Off: always interpolation_seconds.
@export var adaptive_interpolation_enabled: bool = true
## Snapshots send each entity's changes since its baseline for that client: the newest snapshot whose part holding it the client
## acknowledged reading (per-part ACKs), instead of everything. Off: every entity in full, to compare.
@export var delta_snapshots_enabled: bool = true
@export_group("Relevancy")
## How far from a client's viewer (its camera, or its own pawn until its camera's view arrives) an entity is relevant to it, in metres:
## only relevant entities are spawned on its machine and in its snapshots, and one that stops being relevant is removed there.
## Below 0, the default: the game's world load distance ([member PawnDefaultsRes.world_load_distance]), so a client is told of what
## stands on ground it has loaded. 0: everything is relevant. Its own entities and [member NetworkEntity.always_relevant] ones always are.
@export var relevancy_distance := -1.0
## An entity stops being relevant this share further out than it starts (0.1: 10%), so one at the edge doesn't come and go.
@export_range(0.0, 1.0, 0.01) var relevancy_leave_margin := 0.1
## How often each client's relevant entities are worked out, in ticks at 60 a second.
@export_range(1, 60, 1) var relevancy_interval_ticks := 6
## Client: how often it sends the server its view (its camera's position and facing), in ticks at 60 a second.
@export_range(1, 60, 1) var view_interval_ticks := 6
@export_group("")
## How far back lag compensation may go. At 200 ms ping a shooter sees others about 350 ms behind its own tick (round trip,
## margin and interpolation), so this covers that and not much more. Past it, players have to lead their shots.
@export var rewind_cap_seconds: float = 0.35
## Turns lag compensation off, to compare.
@export var lag_compensation_enabled: bool = true
## Project default for is_predicted on every entity. Entities can also turn it on for themselves.
@export var default_predicted: bool = false
## How many inputs each input packet carries, the newest and some past ones, in case some are lost. Each extra one adds about
## 1.7 KB/s of upload. At 3, three packets in a row must be lost for an input to go missing.
@export var input_redundancy: int = 3
## How many while the server has been missing this client's inputs lately ([member loss_redundancy_seconds]): more repeats on a
## lossy link, and back to [member input_redundancy] once it's clean (Overwatch does the same). At most 16.
@export_range(1, 16, 1) var input_redundancy_on_loss: int = 6
## How long after the server last reported a missed input the higher redundancy stays, in seconds.
@export var loss_redundancy_seconds: float = 3.0
## Leaves an entity out of a client's snapshot while nothing about it changed since what that client has (its state, as that client
## gets it, and its server-only values), as Quake 3 does. It's sent again at least every [member unchanged_refresh_ticks], so its
## baseline stays fresh. Never for the client's own entities or ones others predict (they carry input).
@export var skip_unchanged_entities: bool = true
## The longest an unchanged entity is left out of a client's snapshots, in ticks. Below [constant DELTA_MAX_BASELINE_AGE], or it
## would come back in full.
@export_range(2, 47, 1) var unchanged_refresh_ticks: int = 24
## The most snapshot bytes one client is sent a second (before compression), spread evenly over the snapshots. What doesn't fit waits
## for the next snapshot and goes first in it, so a big change (a client joining 300 pawns, each sent in full) arrives over several
## snapshots instead of flooding the link: a flood makes ENet's packet throttle drop most snapshot packets before sending, and those
## that never arrive go in full again (measured: 3.9 MB/s handed to ENet, 0.2 MB/s on the wire, for about 6 s). 0: no budget.
@export var snapshot_bytes_per_second: int = 512 * 1024
## The most entities one client is told about a tick: each it learns of is spawned on its machine (about 3 ms for a pawn), so a
## client joining a crowded game builds them over several frames instead of freezing in one; its own entities first, then the
## nearest to them. An entity a client doesn't know of yet is in none of its snapshots, despawns or owner changes. 0: no limit.
## Every new entity goes this way, mid-game too. Each client's list of what it knows is what relevancy decides later.
@export_range(0, 64, 1, "or_greater") var max_introductions_per_tick: int = 4
## Client: the most spawns it builds a frame. The server's pace ([member max_introductions_per_tick]) is a tick's; packets arrive in
## bursts (a slow server, a late frame), so a frame could still get dozens. The rest wait for the next frames, its own entities first;
## until one is built, the parts of snapshots that hold it aren't acknowledged, so the server sends its state again. 0: no limit.
@export_range(0, 64, 1, "or_greater") var max_builds_per_frame: int = 4
## On, ENet's own packet throttle runs: when a connection's round trip rises, it drops a share of unreliable packets (snapshots,
## inputs) before sending them. Off (the default), it never does, and the snapshot budget ([member snapshot_bytes_per_second]) is what
## holds sending to what a link carries. The throttle reacts to round-trip spikes, not to loss: a client busy spawning 300 pawns
## answered late, and ENet dropped nearly every snapshot packet to it for about 2 s, which arrived only as more full resends.
@export var enet_throttle: bool = false
## How ENet compresses every packet, on both ends (set before hosting or joining; a server and client that differ can't talk). By
## default the range coder, ENet's own: in the mass battle it took 44% off the bytes on the wire, as zstd did, for less CPU.
@export var packet_compression: PacketCompression = PacketCompression.RANGE_CODER
## Server: a client over [member max_packets_per_second] or [member max_bytes_per_second] for this many seconds in a row is
## disconnected (0: only its packets are dropped).
@export var flood_disconnect_seconds: int = 5

## How ENet compresses packets ([member packet_compression]).
enum PacketCompression { NONE, RANGE_CODER, FASTLZ, ZLIB, ZSTD }
## On the server, when a client's input goes missing, the last one repeats in full for this many ticks. Most losses are a tick or
## two. An entity can use its own number instead (ControllerManager.missing_input_hold_ticks).
@export var missing_input_hold_ticks: int = ControllerManager.MISSING_INPUT_HOLD_TICKS
## Then its direction fades to nothing over this many ticks, so a pawn whose player lost connection doesn't walk on forever. A
## pawn's ControllerManager can override it with missing_input_fade_ticks.
@export var missing_input_fade_ticks: int = ControllerManager.MISSING_INPUT_FADE_TICKS
## Snapshots go through NetCodec in C++ when that library is here. Off, or with no library for this platform, they go through
## NetPackets instead. The bytes are the same, so machines of either kind can play together. Takes effect at host or join.
@export var use_native_encoding: bool = true
## The type name a unit spawned from a [PawnDefinition] carries (its entity's [member NetworkEntity.type_name]).
const UNIT_TYPE := "unit"

## Where spawned entities go. Defaults to the current scene.
var world_root: Node = null
## Which address the server listens on. "*" is all of them.
var bind_address: String = "*"
# REFACTOR: the three packet limits below and bind_address are plain vars, not exports like the settings above, so a designer can't
# set them without code (designer friendly). See netcode/CHANGELOG.md.
## Server: most packets one client may send a second, so a broken or hostile client can't bury the server. Over it, [member max_bytes_per_second]
## or [member max_packet_bytes], packets are dropped and counted in stats (0: no limit). A pawn costs a client about 60 packets and 6 KB a second.
var max_packets_per_second: int = 2000
## Server: the most bytes one client may send a second. See [member max_packets_per_second].
var max_bytes_per_second: int = 256 * 1024
## Server: the largest packet a client may send. See [member max_packets_per_second].
var max_packet_bytes: int = 64 * 1024
## Something that can hold packets back on their way out and in, or null, which is normal. NetDebugModule fills it with its fake
## network. It has hold_outgoing(peer, bytes, reliable), hold_incoming(peer, bytes), release_due(now_usec) and clear().
var packet_filter: Object = null
## Bytes, packets and more, for diagnostics. A server counts snapshots_sent and snapshot_bytes (one per client per snapshot); a client
## snapshot_bytes_received, snapshot_parts_received and deltas_without_baseline; both the largest packet each way.
var stats := {"bytes_sent": 0, "bytes_received": 0, "packets_sent": 0, "packets_received": 0, "snapshots_received": 0,
		"corrections": 0, "correction_total": 0.0, "correction_worst": 0.0, "jump_total": 0.0, "jump_worst": 0.0, "resyncs": 0,
		"bad_packets": 0, "packets_over_limit": 0, "rejected_inputs": 0, "snapshots_encoded": 0, "schema_mismatches": 0, "interpolation_underruns": 0, "margin_total": 0, "margin_reports": 0,
		"margin_lowest": NO_MARGIN, "speed_lowest": 1.0, "speed_highest": 1.0, "snapshots_sent": 0, "snapshot_bytes": 0, "snapshot_bytes_received": 0,
		"snapshot_parts_received": 0, "deltas_without_baseline": 0, "largest_packet_sent": 0, "largest_packet_received": 0,
		"entities_left_out": 0, "entities_without_room": 0, "flood_disconnects": 0}
## The stats that only ever count up, which diagnostics turns into rates and averages per frame. Diagnostics' network summary also
## reads several by name (DiagnosticsManager._net_summary), so a rename goes there too.
const COUNTING_STATS: Array[String] = ["bytes_sent", "bytes_received", "snapshots_encoded", "snapshots_sent", "snapshot_bytes", "snapshots_received",
	"snapshot_bytes_received", "corrections", "resyncs", "interpolation_underruns"]
## Client: which tick of the server's remote entities are being drawn at. -1 before the first snapshot.
var render_tick: float = -1.0
## Client: how loaded the server's ticks are, as a percentage of their budget (TickDriver.load_average), from the newest snapshot.
## -1 before the first. The samples' status line shows it, for profiling different hardware.
var server_load_percent: int = -1
## Client: the server's load ladder step (TickDriver.load_step), from the newest snapshot. -1 before the first.
var server_load_step: int = -1

## Seconds a new connection has to pass the handshake before the server drops it.
const HANDSHAKE_TIMEOUT := 5.0
## Pongs a client waits for before it sets its clock and starts ticking.
const SAMPLES_BEFORE_TICKING := 6
## Seconds between a client's pings while it's setting its clock.
const PING_INTERVAL_STARTING := 0.05
## Seconds between a client's pings once its clock is set.
const PING_INTERVAL := 0.25
## The project setting that names a build. See [method content_hash].
const BUILD_ID_SETTING := "project_base/network/build_id"
## The file types [method content_hash] reads when no build id is set.
const HASHED_FILE_TYPES: PackedStringArray = ["gd", "gdc", "tscn", "scn", "tres", "res"]
## Most packets the server keeps from one client between ticks, so one client can't crowd out others. A client sends one per pawn per tick,
## so 128 holds 4 pawns through a half-second freeze. A client doesn't cap what its server sends (see handle_packet).
const MAX_INBOX_PER_PEER := 128
## Most inputs one packet may carry. Fixed, because input_redundancy is a setting each machine has its own copy of.
const MAX_INPUTS_PER_PACKET := 16
## Snapshots are split into parts of at most this many bytes of entities, each its own packet, so none goes over ENet's packet size
## (1392 bytes) and the loss of one piece doesn't lose the whole snapshot.
const SNAPSHOT_PART_BYTES := 1100
## The most parts one snapshot to one client may have (the part number is a byte). What doesn't fit waits for the next snapshot.
const MAX_SNAPSHOT_PARTS := 255
## An entity's id with this bit set means its state list is a delta: [ticks back to the baseline, the change masks, the changed
## values]. Ids never get this high.
const DELTA_ID_BIT := 1 << 31
## How many state entries each change mask covers. 30 keeps a mask an int of at most 5 bytes, and 1 or 2 when only the first few
## entries changed.
const DELTA_MASK_BITS := 30
## The oldest baseline a delta may use, in ticks. Both sides keep 64 ticks, so this leaves room. A client that hasn't acknowledged
## anything this recent gets everything in full.
const DELTA_MAX_BASELINE_AGE := 48
## How many ticks of received state a client keeps per entity, for decoding deltas.
const BASELINE_RING := 64
# REFACTOR: a base autoload naming a file in netcode/debug/; docs/TEST_AND_DEBUG_CODE.md says a base class should never name a debug
# class (production kept apart from debug code). NetMonitors could attach itself instead, from an editor-only plugin or a
# DiagnosticsManager-style module. See netcode/CHANGELOG.md.
## The debugger graphs' script, loaded only if it's there (see _ready).
const NET_MONITORS_SCRIPT := "res://assets/scripts/netcode/debug/NetMonitors.gd"
## The most ticks one ACK packet may name. A client sends at most this many, and the server refuses a packet claiming more, so one
## packet can't make it walk through a long made-up list.
const MAX_ACK_ENTRIES := 8

# Small records with named fields, instead of lists read by position.
## What the server keeps about one connected client. Tests make theirs with _new_peer too.
class PeerRecord:
	var welcomed := false             # passed the handshake
	var connected_at := 0             # Time.get_ticks_usec() when it connected, for the handshake's time limit
	var margins: Array = []           # how early its recent inputs arrived, in ticks, for time dilation
	var newest_input := -1            # the newest tick it has sent input for
	var acknowledged_snapshot := -1   # the newest snapshot tick it says it read, for lag compensation
	var baselines: Dictionary = {}    # entity id -> the tick it last acknowledged that entity at (delta snapshots)
	var sent_parts: Dictionary = {}   # tick -> each part's entity ids, for the snapshots it may still acknowledge
	var dropping := false             # disconnected for flooding: its packets are ignored until ENet says it's gone
	var limit_second := -1            # the second its packet counts below are for
	var limit_packets := 0
	var limit_bytes := 0
	var over_limit_this_second := false
	var seconds_over_limit := 0       # seconds in a row it went over a limit (flood_disconnect_seconds)
	var simulates: Dictionary = {}    # entity id -> whether its baseline was made for a client that simulates it (owner_only entries)
	var view_since: Dictionary = {}   # entity id -> the snapshot tick that view began: an older baseline lacks what it now gets
	var left_out: Dictionary = {}     # entity id -> true, for those the last snapshot had no room for: sent first in the next
	var known: Dictionary = {}        # entity id -> true: it was told of these (sent their spawn); only these reach it
	var waiting: Dictionary = {}      # entity id -> true: replicated entities it isn't told of yet (max_introductions_per_tick)
	var has_view := false             # it has sent its view (VIEW packets)
	var view_position := Vector3.ZERO # its camera, for relevancy and priority
	var view_yaw := 0.0               # its camera's facing, in radians


## A new client's record. Tests make theirs with this too.
func _new_peer(welcomed: bool) -> PeerRecord:
	var record := PeerRecord.new()
	record.welcomed = welcomed
	record.connected_at = Time.get_ticks_usec()
	return record

## One part of a snapshot on its way to a client: its encoded entities and their ids, so the client's ACK can say which arrived.
class SnapshotPart:
	var bytes := PackedByteArray()
	var ids := PackedInt32Array()

## Client: the parts of one snapshot read since the last ACK: how many parts it has, and a bit for each read.
class PartsRead:
	var part_count := 0
	var bits := PackedByteArray()

## Client: what the server sent for one entity over the last BASELINE_RING ticks: the tick in each slot and its state list.
class BaselineRing:
	var ticks := PackedInt64Array()
	var lists: Array = []


var _mode: Mode = Mode.OFFLINE
var _driver: Node = null
var _types: Dictionary = {}          # name -> PackedScene
var _type_order: Array[String] = []
var _entities: Dictionary = {}       # id -> NetworkEntity
var _entity_list: Array[NetworkEntity] = []
var _entity_list_dirty := true
var _next_entity_id := 1
var _peers: Dictionary = {}          # server: peer -> PeerRecord
var _inbox: Array = []               # [peer, bytes] waiting for the next tick
var _world_channels := {} # channel name's hash -> {"receive": Callable, "catch_up": Callable}
var _world_inbox: Array[PackedByteArray] = []
var _client_channels := {} # channel name's hash -> Callable(peer, bytes)
var _schema_warned := {} # entity types already warned about a schema mismatch, so it's said once each
var _inbox_counts: Dictionary = {}   # peer -> how many of those are theirs
var _codec: Object = null             # NetCodec, or null to use NetPackets
var _cached_hash := 0                # content_hash is costly and a client can ask for it, so it's kept
var _hash_is_cached := false
var _clock := NetClock.new()
var _clock_ready := false
var _next_ping_usec := 0
var _newest_snapshot_tick := -1
# Client: which parts of the newest snapshot have come (part -> true), so a duplicate is read once.
var _parts_got: Dictionary = {}
# Client: the parts read since the last ACK went, tick -> PartsRead, sent at the end of the tick; and the newest tick with any part
# read, which input packets carry for lag compensation. Parts are acknowledged one by one because a large snapshot almost never
# arrives whole (netcode spec 11.4.1).
var _acks_to_send: Dictionary = {}
var _newest_read_tick := -1
# Client: entity id -> BaselineRing (BASELINE_RING slots of ticks and state lists), what the server sent for it, to decode deltas
# against. Separate from the TickStateComponent's history, which a respawn clears.
var _baselines: Dictionary = {}
var _reconcile_values: Dictionary = {} # entity id -> {"state": Dictionary, "input": Dictionary} for the newest snapshot
var _spawn_queue: Array = [] # client: spawns waiting to be built, oldest first: [entity id, type, owner, position, definition, faction]
var _server_pace := 1.0 # client: how fast the server's ticks really go (NetClock.get_pace); part of the driver's tick_factor
var _dilation_factor := 1.0 # client: time dilation's part of the driver's tick_factor (set_tick_factor)
var _reconcile_tick := -1
var _input_margin := NO_MARGIN         # client: the worst margin the server last reported
var _missed_inputs := 0                # client: how many of its inputs the server has lacked
var _missed_rose_usec := -1            # client: when that count last went up (get_input_redundancy)
var _extras_sent := {}                 # server: entity id -> its sync and custom lists as last sent
var _extras_changed_at := {}           # server: entity id -> the snapshot tick those last changed
var _last_feedback_usec := 0
var _last_snapshot_usec := 0
var _last_snapshot_tick := -1
var _snapshot_jitter_usec := 0.0
# Each connection's last known numbers, peer -> {"connected_usec", "heard_usec", "rtt_ms", "loss_percent", "reason"}, kept so they
# can still be reported once the connection has gone. On a client the one link is peer 1.
var _links: Dictionary = {}
var _next_link_check_usec := 0
# Why this game is about to call leave(), when it knows; leave() reports it and clears it.
var _ending_reason := ""
## How often each connection's round trip and packet loss are read from ENet, in microseconds.
const LINK_CHECK_INTERVAL_USEC := 500000


func _ready() -> void:
	process_priority = -200
	process_physics_priority = -200
	_driver = get_node_or_null("/root/TickDriver")
	if _driver == null:
		push_warning("[NetworkSession] no TickDriver autoload; multiplayer won't run")
		set_process(false)
		return
	_driver.before_tick.connect(_on_before_tick)
	_driver.after_tick.connect(_on_after_tick)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	(multiplayer as SceneMultiplayer).peer_packet.connect(_on_packet)
	(multiplayer as SceneMultiplayer).server_relay = false
	# The netcode's graphs in the editor's Debugger > Monitors, only while that debugger is attached. Loaded by file, not class name, so a
	# game exported without netcode/debug/ still loads this script. Deferred, so it runs after this frame's setup.
	if EngineDebugger.is_active() and ResourceLoader.exists(NET_MONITORS_SCRIPT):
		(load(NET_MONITORS_SCRIPT) as GDScript).call_deferred(&"on", self)


func _process(_delta: float) -> void:
	_pump()
	if not _spawn_queue.is_empty():
		_build_queued_spawns()


func _physics_process(_delta: float) -> void:
	_pump()
	if _mode == Mode.CLIENT and _clock_ready:
		_jump_back_if_drifted()


func _pump() -> void:
	var now := Time.get_ticks_usec()
	if packet_filter:
		packet_filter.release_due(now)
	if _mode == Mode.CLIENT and is_connected_to_session():
		_ping_if_due()
		# No news for a while, in a dropout say: don't keep correcting on an old answer.
		if _clock_ready and now - _last_feedback_usec > 500000:
			set_tick_factor(1.0)
	if _mode == Mode.SERVER:
		_drop_silent_peers()
	_check_links(now)


# --- Connecting --------------------------------------------------------------------------------

## Adds a type of entity that can be spawned. Every machine must add the same ones.
func register_type(type_name: String, scene: PackedScene) -> void:
	if not _types.has(type_name):
		_type_order.append(type_name)
	_types[type_name] = scene
	_hash_is_cached = false


## The scene registered for this type name, or null. SpawnManager reads a type's team from it.
func get_type_scene(type_name: String) -> PackedScene:
	return _types.get(type_name)


## Starts a server. Returns OK or an error.
func host(port: int, max_clients: int = 32) -> Error:
	if _driver == null:
		return ERR_UNAVAILABLE # no tick driver, so nothing could run
	leave()
	content_hash() # it reads files, so now rather than as a hitch when the first client arrives
	_codec = _make_codec(NetPackets.PROTOCOL_VERSION)
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_address)
	var error := peer.create_server(port, max_clients)
	if error != OK:
		return error
	_set_compression(peer)
	multiplayer.multiplayer_peer = peer
	_mode = Mode.SERVER
	_driver.active = true
	hosted.emit()
	return OK


## Connects to a server. joined or refused follows later. Returns OK or an error.
func join(address: String, port: int) -> Error:
	if _driver == null:
		return ERR_UNAVAILABLE
	leave()
	content_hash() # it reads files, so now rather than during the handshake
	_codec = _make_codec(NetPackets.PROTOCOL_VERSION)
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		return error
	_set_compression(peer)
	multiplayer.multiplayer_peer = peer
	_mode = Mode.CLIENT
	_links[1] = _new_link() # the server's connection, from the moment of trying
	_driver.active = false # nothing ticks until the clock is set
	return OK


func _set_compression(peer: ENetMultiplayerPeer) -> void:
	var modes := [ENetConnection.COMPRESS_NONE, ENetConnection.COMPRESS_RANGE_CODER, ENetConnection.COMPRESS_FASTLZ,
		ENetConnection.COMPRESS_ZLIB, ENetConnection.COMPRESS_ZSTD]
	if peer.host:
		peer.host.compress(modes[packet_compression])


## Ends the session and removes everything it spawned. Safe to call at any time.
func leave() -> void:
	var was_online := _mode != Mode.OFFLINE
	# Say why it ended, while the connection's numbers are still here. A client reports its link to the
	# server; a server reports that it stopped, as peer 0. With no reason given, this game chose to leave.
	if was_online:
		var reason := _ending_reason if _ending_reason != "" else "this game left the session"
		if _mode == Mode.CLIENT:
			connection_ended.emit(1, reason, _link_details(1))
		else:
			connection_ended.emit(0, reason, {})
	_ending_reason = ""
	_links.clear()
	for entity_id: int in _entities.keys():
		_remove_entity(entity_id)
	_entities.clear()
	_entity_list_dirty = true
	_peers.clear()
	_inbox.clear()
	_inbox_counts.clear()
	_world_inbox.clear() # world messages from the last session mustn't reach the next one
	_reconcile_values.clear()
	_spawn_queue.clear()
	_schema_warned.clear() # a new session warns afresh
	_reconcile_tick = -1
	_clock.reset()
	_server_pace = 1.0 # a new connection starts at the server's tick rate
	_clock_ready = false
	_newest_snapshot_tick = -1
	server_load_percent = -1
	server_load_step = -1
	_parts_got.clear()
	_acks_to_send.clear()
	_newest_read_tick = -1
	_baselines.clear()
	render_tick = -1.0
	_next_entity_id = 1
	if packet_filter:
		packet_filter.clear()
	_input_margin = NO_MARGIN
	_missed_inputs = 0
	_last_feedback_usec = 0
	_last_snapshot_usec = 0
	_last_snapshot_tick = -1
	_snapshot_jitter_usec = 0.0
	if _driver:
		_driver.tick_factor = 1.0
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_mode = Mode.OFFLINE
	if _driver:
		_driver.active = true
	if was_online:
		disconnected.emit()


## Whether this machine is offline, a server or a client.
func get_mode() -> Mode:
	return _mode


## True on a server (a host).
func is_server() -> bool:
	return _mode == Mode.SERVER


## The settings a start menu may offer before a match (MatchOptionsPanel.add_from_autoloads): the snapshots. The host's decide for
## everyone.
func get_match_options() -> PackedStringArray:
	return PackedStringArray(["snapshot_rate", "delta_snapshots_enabled"])


## Client: the tick of the newest snapshot that has arrived, -1 before any. How fast it climbs is how fast the server is really
## ticking, which the samples' status line shows.
func get_newest_snapshot_tick() -> int:
	return _newest_snapshot_tick


## True on a client, from join until it leaves.
func is_client() -> bool:
	return _mode == Mode.CLIENT


## Server: true while at least one client has passed the handshake.
func has_clients() -> bool:
	return _mode == Mode.SERVER and _has_welcomed_peer()


## This machine's peer id. Offline, and on the server, it's 1.
func get_local_peer() -> int:
	return 1 if _mode != Mode.CLIENT else multiplayer.get_unique_id()


## True while a real connection is up (not offline, and connected).
func is_connected_to_session() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer) and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Client: the measured round trip in milliseconds.
func get_rtt_ms() -> float:
	return _clock.get_rtt_usec() / 1000.0


## Client: how many ticks ahead of the server it's actually running.
func get_lead_ticks() -> float:
	if _mode != Mode.CLIENT or not _clock_ready:
		return 0.0
	return _driver.tick - _clock.estimate_server_tick(Time.get_ticks_usec(), _tick_usec())


## Client: how many ticks behind its own tick remote entities are drawn. Attacks send this, for lag compensation.
func get_view_ticks_behind() -> float:
	if _mode != Mode.CLIENT or render_tick < 0.0:
		return 0.0
	return maxf(_driver.tick - render_tick, 0.0)


## Client: how fast its ticks are running compared to normal.
func get_tick_factor() -> float:
	return _driver.tick_factor if _driver else 1.0


## Client: the worst the server has lately seen its inputs arrive, in ticks early. Negative is late. NO_MARGIN if unknown.
func get_input_margin() -> int:
	return _input_margin


## Client: how many of its inputs the server has had to do without.
func get_missed_inputs() -> int:
	return _missed_inputs


## How many ticks behind its own tick a client can believably be drawing others (lag compensation): no newer than its last acknowledged
## snapshot, no further behind that than the interpolation limit, and none past the rewind cap. Offline, the host's own pawn and AI aren't limited.
func limit_view_ticks_behind(peer: int, claimed: float, tick: int) -> float:
	if not _peers.has(peer):
		return claimed
	var acknowledged: int = _peers[peer].acknowledged_snapshot
	var age: int = tick - acknowledged
	if acknowledged < 0 or age > rewind_cap_seconds * _driver.get_tick_rate():
		return 0.0
	var interpolation_limit: float = max_interpolation_seconds * _driver.get_tick_rate()
	return minf(claimed, age + interpolation_limit + 1.0) # a client that acknowledges late on purpose gets through: it looks like high ping


## A number that's the same on two machines only if they run the same content; the handshake refuses a client whose differs. It covers the
## packet format, tag sets, input actions, engine build, physics settings, entity schemas, and the game's files (or [constant BUILD_ID_SETTING] if set).
func content_hash() -> int:
	if _hash_is_cached:
		return _cached_hash
	# REFACTOR: the netcode names other systems' tables here (TagRegistry, InputActions). A list that systems add their own part to
	# would let a game's own table join the check without editing the session (extensible). See netcode/CHANGELOG.md.
	var parts := PackedStringArray()
	parts.append(str(NetPackets.PROTOCOL_VERSION))
	parts.append(str(TagRegistry.content_hash())) # every category's tags, navigation's included
	# The named actions in bit order, so peers agree on what each input bit means even when a build id replaces the file part below.
	parts.append(",".join(InputActions.get_actions()))
	parts.append(String(Engine.get_version_info()["hash"]))
	# The tick rate isn't part of this. The server chooses it for the match and hands it over in WELCOME, but the hash is checked
	# before that, so a client started at the default rate must still match a 30-tick server.
	var setting_names: Array[String] = []
	for property: Dictionary in ProjectSettings.get_property_list():
		if String(property["name"]).begins_with("physics/"):
			setting_names.append(property["name"])
	setting_names.sort()
	for setting_name in setting_names:
		parts.append("%s=%s" % [setting_name, ProjectSettings.get_setting(setting_name)])
	var build_id := str(ProjectSettings.get_setting(BUILD_ID_SETTING, ""))
	if build_id != "":
		parts.append(build_id)
	else:
		_add_file_hashes("res://", parts)
	for type_name in _type_order:
		parts.append(type_name)
		var instance: Node = _types[type_name].instantiate()
		for child in instance.get_children():
			if child is TickStateComponent:
				parts.append_array(child.get_schema())
		instance.free()
	_cached_hash = hash("|".join(parts))
	_hash_is_cached = true
	return _cached_hash


## The name and contents of every script, scene and resource in this folder and below. Folders starting with
## a dot are skipped: that's Godot's cache, and git's. An exported game has the same kinds of files, in their packed forms.
func _add_file_hashes(folder: String, parts: PackedStringArray) -> void:
	var files := DirAccess.get_files_at(folder)
	files.sort()
	for file_name in files:
		if HASHED_FILE_TYPES.has(file_name.get_extension()):
			var path := folder.path_join(file_name)
			parts.append(path)
			parts.append(FileAccess.get_md5(path))
	var folders := DirAccess.get_directories_at(folder)
	folders.sort()
	for folder_name in folders:
		if not folder_name.begins_with("."):
			_add_file_hashes(folder.path_join(folder_name), parts)


# --- Entities ----------------------------------------------------------------------------------

## Server or offline: makes an entity on this machine and on every client. owner_peer sends its input; 0 is the server itself.
## With a definition ([PawnDefinition]) it's a unit: built from the definition, not a registered type (type_name is ignored), on its
## faction's team; every machine finds both by their resource UIDs, so they must be saved files.
func spawn(type_name: String, owner_peer: int, at: Variant, definition: PawnDefinition = null, faction: Faction = null) -> Node:
	if _mode == Mode.CLIENT:
		push_warning("[NetworkSession] only the server spawns entities")
		return null
	if definition == null and not _types.has(type_name):
		push_warning("[NetworkSession] unknown entity type '%s'" % type_name)
		return null
	if definition and _mode == Mode.SERVER and (PawnDefinition.uid_of(definition) == 0 or (faction and PawnDefinition.uid_of(faction) == 0)):
		push_warning("[NetworkSession] a unit's definition and faction must be saved files to spawn on clients; not spawned.")
		return null
	var entity_id := _next_entity_id
	_next_entity_id += 1
	var entity := _create_entity(entity_id, type_name, owner_peer, at, definition, faction)
	if entity and entity.is_replicated and _mode == Mode.SERVER:
		# Each client is told of it in its turn (_introduce_entities, after this tick), not all at once.
		for peer: int in _peers:
			var info: PeerRecord = _peers[peer]
			if info.welcomed and _relevant_to(peer, info, entity, false):
				info.waiting[entity_id] = true
	return entity.get_parent() if entity else null


## Server or offline: makes an entity under a given id, as a load puts a saved one back ([SaveGame]); otherwise as [method spawn].
## Null if that id is taken or the type isn't known. Later spawns get ids after the highest restored.
func restore_entity(entity_id: int, type_name: String, owner_peer: int, at: Variant, definition: PawnDefinition = null,
		faction: Faction = null) -> NetworkEntity:
	if _mode == Mode.CLIENT or entity_id <= 0 or _entities.has(entity_id):
		return null
	if definition == null and not _types.has(type_name):
		push_warning("[NetworkSession] a saved entity's type '%s' isn't registered; it isn't restored" % type_name)
		return null
	var entity := _create_entity(entity_id, type_name, owner_peer, at, definition, faction)
	_next_entity_id = maxi(_next_entity_id, entity_id + 1)
	if entity and entity.is_replicated and _mode == Mode.SERVER:
		for peer: int in _peers:
			var info: PeerRecord = _peers[peer]
			if info.welcomed and _relevant_to(peer, info, entity, false):
				info.waiting[entity_id] = true
	return entity


## Server or offline: removes every entity at once, everywhere, as a load begins. Lingering ones go too.
func remove_all_entities() -> void:
	if _mode == Mode.CLIENT:
		return
	for entity_id: int in _entities.keys():
		if _entities.has(entity_id):
			_remove_and_tell(entity_id)


## The id the next spawned entity gets. A save keeps it, so ids never repeat after a load.
func get_next_entity_id() -> int:
	return _next_entity_id


## Sets the id the next spawned entity gets; never below one already used. For loading a save.
func set_next_entity_id(value: int) -> void:
	var highest := 0
	for entity_id: int in _entities:
		highest = maxi(highest, entity_id)
	_next_entity_id = maxi(value, highest + 1)


## Server or offline: removes an entity everywhere. One with [member NetworkEntity.lingers] on lingers instead, switched off, until it
## calls [method NetworkEntity.stop_lingering] (a pawn with projectiles in flight, when they've ended).
func despawn(entity_id: int) -> void:
	if _mode == Mode.CLIENT or not _entities.has(entity_id):
		return
	var leaving: NetworkEntity = _entities[entity_id]
	if leaving.lingers and not leaving.is_lingering:
		leaving.is_lingering = true # it frees itself later (NetworkEntity.stop_lingering)
		leaving.lingering_started.emit(leaving)
		return
	if leaving.is_lingering:
		return # despawned already; only stop_lingering ends it
	_remove_and_tell(entity_id)


## Ends a lingering entity's wait: it's removed now, everywhere. [method NetworkEntity.stop_lingering] calls it.
func end_linger(entity_id: int) -> void:
	var entity: NetworkEntity = _entities.get(entity_id)
	if entity == null or not entity.is_lingering or _mode == Mode.CLIENT:
		return
	entity.is_lingering = false
	_remove_and_tell(entity_id)


func _remove_and_tell(entity_id: int) -> void:
	var replicated: bool = _entities[entity_id].is_replicated
	var knowing: Array[int] = _peers_knowing(entity_id) # before it's forgotten
	_remove_entity(entity_id)
	if replicated and _mode == Mode.SERVER:
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.DESPAWN)
		buffer.put_u32(entity_id)
		for peer in knowing: # one it was never told of hears nothing
			_send(peer, buffer.data_array, true)


## Server or offline: gives an entity to another player, or to nobody with 0. Every client hears about it. From
## then on, its input comes from the new owner, and the new owner's machine predicts it.
func set_entity_owner(entity_id: int, new_owner: int) -> void:
	if _mode == Mode.CLIENT or not _entities.has(entity_id):
		return
	var entity: NetworkEntity = _entities[entity_id]
	_apply_owner(entity, new_owner)
	if entity.is_replicated and _mode == Mode.SERVER:
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.OWNER_CHANGED)
		buffer.put_u32(entity_id)
		buffer.put_u32(new_owner)
		for peer in _peers_knowing(entity_id): # the others are sent the new owner with its spawn
			_send(peer, buffer.data_array, true)


func _apply_owner(entity: NetworkEntity, new_owner: int) -> void:
	var local := new_owner == get_local_peer() and new_owner != 0
	entity.change_owner(new_owner, local, _role_for(entity, local))
	entity_owner_changed.emit(entity)


func _on_owner_changed(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() != 9:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var entity_id := buffer.get_u32()
	var new_owner := buffer.get_u32()
	var entity: NetworkEntity = _entities.get(entity_id, null)
	if entity:
		_apply_owner(entity, new_owner)
	else:
		var queued := _queued_index(entity_id)
		if queued >= 0:
			_spawn_queue[queued][2] = new_owner # built with it


## The entity with this id, or null.
func get_entity(entity_id: int) -> NetworkEntity:
	return _entities.get(entity_id, null)


## Every live entity, in id order. The same list each time, rebuilt only when entities come and go, because several per-tick paths
## use it. Read it, don't change it.
func get_entities() -> Array[NetworkEntity]:
	if _entity_list_dirty:
		_entity_list_dirty = false
		var ids: Array = _entities.keys()
		ids.sort()
		_entity_list.clear()
		for entity_id: int in ids:
			var entity: NetworkEntity = _entities[entity_id]
			if is_instance_valid(entity):
				_entity_list.append(entity)
	return _entity_list


func _create_entity(entity_id: int, type_name: String, owner_peer: int, at: Variant, definition: PawnDefinition = null,
		faction: Faction = null) -> NetworkEntity:
	var started := PerfScopes.begin() # timed for diagnostics: netcode.spawn[.unit].build, then .enter_tree
	var root: Node = null
	if definition:
		type_name = UNIT_TYPE
		root = definition.spawn_scene().instantiate()
		var pawn := root as Pawn
		if pawn == null:
			push_warning("[NetworkSession] %s's body isn't a pawn" % definition.resource_path)
			root.free()
			return null
		pawn.definition = definition # before it enters the tree: its parts read it then
		if faction:
			TeamRegistry.bring_into_play(faction)
			pawn.faction = faction
			pawn.team = faction.team
		root.name = "%s_%d" % [definition.resource_path.get_file().get_basename() if definition.resource_path != "" else "unit", entity_id]
	else:
		root = _types[type_name].instantiate()
		root.name = "%s_%d" % [type_name, entity_id]
	var entity: NetworkEntity = null
	for child in root.get_children():
		if child is NetworkEntity:
			entity = child
	if entity == null:
		push_warning("[NetworkSession] entity type '%s' has no NetworkEntity child" % type_name)
		root.free()
		return null
	var local := owner_peer == get_local_peer() and owner_peer != 0
	entity.configure(entity_id, type_name, owner_peer, _role_for(entity, local), local, self)
	if entity.state:
		entity.state.follows_during_rollback = follow_during_rollback
	if at != null and "position" in root:
		root.position = at
	var parent: Node = world_root if is_instance_valid(world_root) else get_tree().current_scene
	_entities[entity_id] = entity
	_entity_list_dirty = true
	# However it goes, even if the game frees it directly, it stops being listed.
	root.tree_exited.connect(_forget_entity.bind(entity_id), CONNECT_ONE_SHOT)
	# Units apart from other types (projectiles are many and cheap), so a unit's cost reads on its own.
	PerfScopes.end(&"netcode.spawn.unit.build" if definition else &"netcode.spawn.build", started)
	started = PerfScopes.begin()
	parent.add_child(root)
	entity_spawned.emit(entity)
	PerfScopes.end(&"netcode.spawn.unit.enter_tree" if definition else &"netcode.spawn.enter_tree", started)
	return entity


func _role_for(entity: NetworkEntity, local: bool) -> NetworkEntity.Role:
	if _mode != Mode.CLIENT:
		return NetworkEntity.Role.AUTHORITY
	if local:
		return NetworkEntity.Role.LOCAL_PREDICTED if prediction_enabled else NetworkEntity.Role.LOCAL_UNPREDICTED
	if entity.is_predicted or default_predicted:
		return NetworkEntity.Role.REMOTE_PREDICTED
	return NetworkEntity.Role.REMOTE_FOLLOWING


## A switch changed: every entity works out its role again. NetDebugModule calls it after a feature switch, and a client after the
## server's features arrive.
func refresh_entities() -> void:
	for entity: NetworkEntity in get_entities():
		entity.set_role(_role_for(entity, entity.is_local))
		entity.refresh_input_saving() # a server's role doesn't change with default_predicted, but this does
		if entity.state:
			entity.state.follows_during_rollback = follow_during_rollback


func _forget_entity(entity_id: int) -> void:
	_entities.erase(entity_id)
	_baselines.erase(entity_id)
	_extras_sent.erase(entity_id)
	_extras_changed_at.erase(entity_id)
	for info: PeerRecord in _peers.values(): # server: and each client's baseline for it
		info.baselines.erase(entity_id)
		info.simulates.erase(entity_id)
		info.view_since.erase(entity_id)
		info.known.erase(entity_id)
		info.waiting.erase(entity_id)
	_entity_list_dirty = true


func _remove_entity(entity_id: int) -> void:
	var entity: NetworkEntity = _entities.get(entity_id, null)
	_forget_entity(entity_id)
	if is_instance_valid(entity):
		var root := entity.get_parent()
		if root.get_parent():
			root.get_parent().remove_child(root)
		root.queue_free()
	entity_despawned.emit(entity_id)


func _spawn_packet(entity: NetworkEntity) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.SPAWN)
	buffer.put_u32(entity.entity_id)
	buffer.put_u32(entity.owner_peer)
	NetPackets.write_value(buffer, entity.type_name, StateEncoding.RAW)
	NetPackets.write_value(buffer, entity.get_position_or_null(), StateEncoding.AUTO)
	# A unit's definition and faction, by resource UID (0: none).
	var pawn := entity.get_parent() as Pawn
	NetPackets.write_value(buffer, PawnDefinition.uid_of(pawn.definition) if pawn and entity.type_name == UNIT_TYPE else 0, StateEncoding.RAW)
	NetPackets.write_value(buffer, PawnDefinition.uid_of(pawn.faction) if pawn and entity.type_name == UNIT_TYPE else 0, StateEncoding.RAW)
	return buffer.data_array


# --- Sending and receiving ---------------------------------------------------------------------

func _send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	stats["bytes_sent"] += bytes.size()
	stats["packets_sent"] += 1
	stats["largest_packet_sent"] = maxi(stats["largest_packet_sent"], bytes.size())
	if packet_filter == null or not packet_filter.hold_outgoing(peer, bytes, reliable):
		send_now(peer, bytes, reliable)


## Sends bytes straight away, past [member packet_filter]. NetDebugModule hands it to its fake network to send what it held back.
func send_now(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	if not is_connected_to_session():
		return
	# The server's own record of who's connected (a dictionary lookup), not the peer list built for every packet.
	if _mode == Mode.SERVER and (not _peers.has(peer) or (_peers[peer] as PeerRecord).dropping):
		return
	var mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	(multiplayer as SceneMultiplayer).send_bytes(bytes, peer, mode)


## Everything arriving comes through here. Connection packets act at once. Inputs and snapshots wait for the next tick, so
## they're applied at a fixed point in the tick's order.
func _on_packet(peer: int, bytes: PackedByteArray) -> void:
	stats["bytes_received"] += bytes.size()
	stats["packets_received"] += 1
	# The biggest packet so far, and when this peer was last heard from (before any limit drops it: a peer over the limit is still
	# talking).
	stats["largest_packet_received"] = maxi(stats["largest_packet_received"], bytes.size())
	if _links.has(peer):
		_links[peer]["heard_usec"] = Time.get_ticks_usec()
	if bytes.is_empty():
		stats["bad_packets"] += 1
		return
	# Before anything else, so what's over the limit costs next to nothing.
	if _mode == Mode.SERVER and not _within_limits(peer, bytes):
		stats["packets_over_limit"] += 1
		return
	if packet_filter == null or not packet_filter.hold_incoming(peer, bytes):
		handle_packet(peer, bytes, true)


## Server: may this client send this packet now? Until it has passed the handshake, it may only send the packet that does that.
## Every packet counts against the per-second limits, pings included.
func _within_limits(peer: int, bytes: PackedByteArray) -> bool:
	if not _peers.has(peer):
		return false
	var info: PeerRecord = _peers[peer]
	if info.dropping:
		return false
	if not info.welcomed and int(bytes[0]) != NetPackets.Type.HELLO:
		return false
	var oversized := max_packet_bytes > 0 and bytes.size() > max_packet_bytes
	@warning_ignore("integer_division") # whole numbers on purpose
	var second := Time.get_ticks_msec() / 1000
	if int(info.limit_second) != second:
		# A new second: one over a limit counts towards a disconnect, a clean one starts the count again.
		info.seconds_over_limit = info.seconds_over_limit + 1 if info.over_limit_this_second and second == int(info.limit_second) + 1 \
			else (1 if info.over_limit_this_second else 0)
		info.over_limit_this_second = false
		info.limit_second = second
		info.limit_packets = 0
		info.limit_bytes = 0
	info.limit_packets += 1
	info.limit_bytes += bytes.size()
	var within := not oversized and (max_packets_per_second <= 0 or int(info.limit_packets) <= max_packets_per_second) \
		and (max_bytes_per_second <= 0 or int(info.limit_bytes) <= max_bytes_per_second)
	if not within:
		info.over_limit_this_second = true
		if flood_disconnect_seconds > 0 and info.seconds_over_limit >= flood_disconnect_seconds:
			_disconnect_flooding(peer)
	return within


# A client over the packet limits for flood_disconnect_seconds in a row: disconnected. Its record stays until ENet reports it gone, so
# _on_peer_disconnected cleans up as for anyone (its leave signals, its entities despawned); meanwhile its packets are ignored.
func _disconnect_flooding(peer: int) -> void:
	stats["flood_disconnects"] = int(stats.get("flood_disconnects", 0)) + 1
	(_peers[peer] as PeerRecord).dropping = true
	if _links.has(peer):
		_links[peer]["reason"] = "dropped: over the packet limits for %d s" % flood_disconnect_seconds
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.disconnect_peer(peer)


## Acts on one arrived packet, after [member packet_filter]. NetDebugModule hands it to its fake network to deliver what it held back.
func handle_packet(peer: int, bytes: PackedByteArray, _reliable: bool) -> void:
	match int(bytes[0]):
		NetPackets.Type.HELLO:
			_on_hello(peer, bytes)
		NetPackets.Type.WELCOME:
			_on_welcome(peer, bytes)
		NetPackets.Type.REFUSED:
			_on_refused(peer, bytes)
		NetPackets.Type.PING:
			_on_ping(peer, bytes)
		NetPackets.Type.PONG:
			_on_pong(peer, bytes)
		NetPackets.Type.SPAWN:
			_on_spawn(peer, bytes)
		NetPackets.Type.DESPAWN:
			_on_despawn(peer, bytes)
		NetPackets.Type.WORLD_MESSAGE:
			_on_world_message(peer, bytes)
		NetPackets.Type.OWNER_CHANGED:
			_on_owner_changed(peer, bytes)
		NetPackets.Type.CLIENT_MESSAGE:
			_on_client_message(peer, bytes)
		NetPackets.Type.ACK:
			_on_ack(peer, bytes)
		NetPackets.Type.VIEW:
			_on_view(peer, bytes)
		NetPackets.Type.INPUT, NetPackets.Type.SNAPSHOT:
			var from_peer: int = _inbox_counts.get(peer, 0)
			if not _driver.active:
				pass # dropped: a client whose clock isn't set yet has no tick to put them on
			# The cap is the server's guard against a client flooding it. A client doesn't cap what its server sends: a large snapshot
			# is many parts, and two arriving in one frame would go over the cap and lose the newest.
			elif _mode == Mode.SERVER and from_peer >= MAX_INBOX_PER_PEER:
				stats["bad_packets"] += 1
			else:
				_inbox_counts[peer] = from_peer + 1
				_inbox.append([peer, bytes])
		_:
			stats["bad_packets"] += 1


# --- Handshake ---------------------------------------------------------------------------------

func _on_peer_connected(peer: int) -> void:
	_configure_throttle(peer)
	if _mode == Mode.SERVER:
		_peers[peer] = _new_peer(false) # PeerRecord holds everything the server keeps about it
		_links[peer] = _new_link()


# ENet's packet throttle for this connection ([member enet_throttle]): left as ENet sets it, or held at its top so it never drops
# unreliable packets (no deceleration).
func _configure_throttle(peer: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var connection: ENetPacketPeer = enet.get_peer(peer) if enet else null
	if connection == null or enet_throttle:
		return
	# ENet's own interval (5000 ms) and top (32), and no deceleration, so it stays at the top.
	connection.throttle_configure(5000, 32, 0)


func _on_peer_disconnected(peer: int) -> void:
	# Reported first, including a peer _drop_silent_peers already removed from _peers. ENet can't tell a
	# client closing the connection from one that stopped answering; seconds_since_heard in the details can.
	if _mode == Mode.SERVER and _links.has(peer):
		var given: String = _links[peer]["reason"]
		connection_ended.emit(peer, given if given != "" else "the client closed the connection or stopped answering", _link_details(peer))
		_links.erase(peer)
	if _mode != Mode.SERVER or not _peers.has(peer):
		return
	var welcomed: bool = _peers[peer].welcomed
	_peers.erase(peer)
	# After the erase, so nothing is sent to the peer that's gone, and before the loop, so anything given a new
	# owner here isn't removed. A listener can also despawn things, because the loop below only looks at what's left afterwards.
	if welcomed:
		player_leaving.emit(peer)
	for entity_id: int in _entities.keys():
		var entity: NetworkEntity = _entities.get(entity_id)
		if entity and entity.owner_peer == peer: # one despawned along with an earlier one is gone by now
			despawn(entity_id)
	if welcomed:
		player_left.emit(peer)


func _on_connected_to_server() -> void:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.HELLO)
	buffer.put_u32(NetPackets.PROTOCOL_VERSION)
	buffer.put_64(content_hash())
	_send(1, buffer.data_array, true)


func _on_connection_failed() -> void:
	_ending_reason = "could not reach the server"
	leave()
	refused.emit("could not reach the server")


func _on_server_disconnected() -> void:
	# ENet can't tell the server closing the connection from it no longer answering. ENet gives up on a
	# connection whose reliable packets go unanswered for several seconds, so a long seconds_since_heard in the details means that.
	_ending_reason = "the server closed the connection or stopped answering"
	leave()


func _on_hello(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or not _peers.has(peer) or _peers[peer].welcomed:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	if not NetPackets.has_bytes(buffer, 12):
		stats["bad_packets"] += 1
		return
	var protocol := buffer.get_u32()
	var their_hash := buffer.get_64()
	if protocol != NetPackets.PROTOCOL_VERSION or their_hash != content_hash():
		var refusal := NetPackets.new_buffer()
		refusal.put_u8(NetPackets.Type.REFUSED)
		refusal.put_utf8_string("version mismatch: this server runs protocol %d, content %d" % [NetPackets.PROTOCOL_VERSION, content_hash()])
		_send(peer, refusal.data_array, true)
		return # they leave when they read it; if they don't, _drop_silent_peers removes them
	_peers[peer].welcomed = true
	var welcome := NetPackets.new_buffer()
	welcome.put_u8(NetPackets.Type.WELCOME)
	welcome.put_u16(_driver.get_tick_rate())
	_send(peer, welcome.data_array, true)
	# Every entity there is waits its turn (_introduce_entities): a crowded game arrives over several frames, its own entities first.
	var record: PeerRecord = _peers[peer]
	for entity: NetworkEntity in get_entities():
		if entity.is_replicated and _relevant_to(peer, record, entity, false):
			record.waiting[entity.entity_id] = true
	_send_world_catch_up(peer)
	player_connected.emit(peer)


func _on_welcome(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 3:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	_driver.tick_rate = buffer.get_u16()
	_clock.reset()
	_server_pace = 1.0 # a new connection starts at the server's tick rate
	_next_ping_usec = 0


func _on_refused(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1:
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var reason := buffer.get_utf8_string()
	_ending_reason = "refused: " + reason
	leave()
	refused.emit(reason)


## A client that connected but never finished the handshake, or was refused and stayed.
func _drop_silent_peers() -> void:
	var now := Time.get_ticks_usec()
	for peer: int in _peers.keys():
		var info: PeerRecord = _peers[peer]
		if not info.welcomed and now - int(info.connected_at) > int(HANDSHAKE_TIMEOUT * 1000000.0):
			_peers.erase(peer)
			if _links.has(peer): # reported when ENet says it's gone
				_links[peer]["reason"] = "dropped: no handshake within %.0f s" % HANDSHAKE_TIMEOUT
			if multiplayer.multiplayer_peer:
				multiplayer.multiplayer_peer.disconnect_peer(peer)


# REFACTOR: a Dictionary read by string keys, where the server's other per-client record is a class (PeerRecord). A small LinkRecord
# class would catch a mistyped key when the script loads (reusable). See netcode/CHANGELOG.md.
## A new connection's numbers.
func _new_link() -> Dictionary:
	var now := Time.get_ticks_usec()
	return {"connected_usec": now, "heard_usec": now, "rtt_ms": -1, "loss_percent": -1.0, "reason": ""}


## Every LINK_CHECK_INTERVAL_USEC, each connection's round trip and packet loss as ENet measures them, kept because ENet can't be asked
## once a connection has gone. Skipped when the peer isn't an ENetMultiplayerPeer (a test's own kind).
func _check_links(now: int) -> void:
	if now < _next_link_check_usec or _links.is_empty():
		return
	_next_link_check_usec = now + LINK_CHECK_INTERVAL_USEC
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	var connected := multiplayer.get_peers() # asked first: ENet complains about a peer it no longer has
	for peer: int in _links:
		if not connected.has(peer):
			continue
		var connection := enet.get_peer(peer)
		if connection == null:
			continue
		_links[peer]["rtt_ms"] = int(connection.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
		_links[peer]["loss_percent"] = 100.0 * connection.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / ENetPacketPeer.PACKET_LOSS_SCALE


## Each connection's last known numbers, peer -> {"seconds_connected", "seconds_since_heard", "rtt_ms",
## "loss_percent"}. On a client the one connection is peer 1, the server. Diagnostics shows these in its summaries.
func get_link_stats() -> Dictionary:
	var out := {}
	for peer: int in _links:
		out[peer] = _link_details(peer)
	return out


func _link_details(peer: int) -> Dictionary:
	var link: Dictionary = _links.get(peer, {})
	if link.is_empty():
		return {}
	var now := Time.get_ticks_usec()
	return {"seconds_connected": (now - int(link["connected_usec"])) / 1000000.0, "seconds_since_heard": (now - int(link["heard_usec"])) / 1000000.0,
		"rtt_ms": link["rtt_ms"], "loss_percent": link["loss_percent"]}


# --- Clock -------------------------------------------------------------------------------------

func _tick_usec() -> float:
	return 1000000.0 / _driver.get_tick_rate()


func _ping_if_due() -> void:
	var now := Time.get_ticks_usec()
	if now < _next_ping_usec:
		return
	_next_ping_usec = now + int((PING_INTERVAL if _clock_ready else PING_INTERVAL_STARTING) * 1000000.0)
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.PING)
	buffer.put_u64(now)
	_send(1, buffer.data_array, false)


func _on_ping(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or bytes.size() < 9 or not _peers.has(peer):
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var pong := NetPackets.new_buffer()
	pong.put_u8(NetPackets.Type.PONG)
	pong.put_u64(buffer.get_u64())
	pong.put_u32(_driver.tick)
	_send(peer, pong.data_array, false)


func _on_pong(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 13:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var sent := buffer.get_u64()
	var server_tick := buffer.get_u32()
	var now := Time.get_ticks_usec()
	_clock.add_sample(sent, now, server_tick, _tick_usec())
	_follow_server_pace()
	if not _clock_ready:
		if _clock.get_sample_count() >= SAMPLES_BEFORE_TICKING:
			_clock_ready = true
			_driver.set_tick(_target_tick(now))
			_driver.active = true
			joined.emit()


# Client: the server's measured pace becomes part of this machine's tick speed, beside dilation.
func _follow_server_pace() -> void:
	var pace := _clock.get_pace(_tick_usec())
	if is_equal_approx(pace, _server_pace):
		return
	_server_pace = pace
	stats["server_pace_lowest"] = minf(float(stats.get("server_pace_lowest", 1.0)), pace)
	_driver.tick_factor = _dilation_factor * _server_pace


## Client: jumps the tick back to its target if it has drifted too far. Checked every frame, so a client that froze is back on time at
## once. The clock goes by the fastest recent ping, so a lag spike doesn't look like falling behind.
func _jump_back_if_drifted() -> void:
	var target := _target_tick(Time.get_ticks_usec())
	var behind: int = target - _driver.tick
	var too_far := absi(behind) > resync_threshold_ticks
	if time_dilation_enabled:
		too_far = behind > resync_behind_with_dilation_ticks or behind < -resync_threshold_with_dilation_ticks
	if too_far:
		stats["resyncs"] += 1
		_driver.set_tick(target)


func _target_tick(now_usec: int) -> int:
	# With dilation on, from the fastest recent ping, so a jump during a spike doesn't land on an inflated lead
	# that takes a long time to give back. If that's too little, dilation adds more.
	return roundi(_clock.estimate_server_tick(now_usec, _tick_usec())) + _clock.get_lead_ticks(_tick_usec(), lead_margin_ticks, time_dilation_enabled)


# --- Spawning, on a client ---------------------------------------------------------------------

func _on_spawn(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	if not NetPackets.has_bytes(buffer, 8):
		stats["bad_packets"] += 1
		return
	var entity_id := buffer.get_u32()
	var owner_peer := buffer.get_u32()
	var type_name: Variant = NetPackets.read_value(buffer)
	var at: Variant = NetPackets.read_value(buffer)
	var definition_uid: Variant = NetPackets.read_value(buffer)
	var faction_uid: Variant = NetPackets.read_value(buffer)
	if not (type_name is String) or is_same(at, NetPackets.BAD) or _entities.has(entity_id) or not (definition_uid is int) or not (faction_uid is int):
		stats["bad_packets"] += 1
		return
	var definition: PawnDefinition = null
	var faction: Faction = null
	if type_name == UNIT_TYPE:
		definition = PawnDefinition.from_uid(definition_uid)
		faction = Faction.from_uid(faction_uid)
		if definition == null or (faction_uid != 0 and faction == null):
			push_warning("[NetworkSession] the server spawned a unit this build doesn't have (definition %d, faction %d)" % [definition_uid, faction_uid])
			stats["bad_packets"] += 1
			return
	elif not _types.has(type_name):
		stats["bad_packets"] += 1
		return
	if _queued_index(entity_id) >= 0:
		stats["bad_packets"] += 1 # told of twice
		return
	_spawn_queue.append([entity_id, type_name, owner_peer, null if is_same(at, TickStateComponent.MISSING) else at, definition, faction])


func _on_despawn(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 5:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var entity_id := buffer.get_u32()
	var queued := _queued_index(entity_id)
	if queued >= 0:
		_spawn_queue.remove_at(queued) # never built: nothing to remove
		return
	_remove_entity(entity_id)


# --- World messages ----------------------------------------------------------------------------
# For changes to the world that aren't entities (terrain edits). The server sends reliably and in order, and each client gets them at the
# start of a tick. A channel's name is the same on every machine; one nobody registered is ignored.

## Sets up a channel. receive(bytes) runs on clients. catch_up() runs on the server when a client joins, and returns the bytes
## to send it, or empty for nothing.
func register_world_channel(channel: String, receive: Callable, catch_up: Callable = Callable()) -> void:
	_world_channels[hash(channel)] = {"receive": receive, "catch_up": catch_up}


## Removes a channel set up with [method register_world_channel].
func unregister_world_channel(channel: String) -> void:
	_world_channels.erase(hash(channel))


## Server: sends bytes to every client on a channel. Does nothing anywhere else.
func send_world_message(channel: String, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER:
		return
	var packet := _world_packet(hash(channel), bytes)
	for peer: int in _peers:
		if _peers[peer].welcomed:
			_send(peer, packet, true)


func _world_packet(channel_hash: int, bytes: PackedByteArray) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.WORLD_MESSAGE)
	buffer.put_u32(channel_hash)
	buffer.put_data(bytes)
	return buffer.data_array


func _send_world_catch_up(peer: int) -> void:
	for channel_hash: int in _world_channels:
		var catch_up: Callable = _world_channels[channel_hash]["catch_up"]
		if catch_up.is_valid():
			var bytes: PackedByteArray = catch_up.call()
			if not bytes.is_empty():
				_send(peer, _world_packet(channel_hash, bytes), true)


## Only a server sends these, so anyone else sending one is misbehaving.
func _on_world_message(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 5:
		stats["bad_packets"] += 1
		return
	_world_inbox.append(bytes)


func _deliver_world_messages() -> void:
	if _world_inbox.is_empty():
		return
	var waiting := _world_inbox
	_world_inbox = []
	for bytes: PackedByteArray in waiting:
		var buffer := NetPackets.reader(bytes)
		buffer.get_u8()
		var channel: Dictionary = _world_channels.get(buffer.get_u32(), {})
		if not channel.is_empty() and channel["receive"].is_valid():
			channel["receive"].call(bytes.slice(5))


# --- Client messages ---------------------------------------------------------------------------
# The other direction: a client asks the server for something, so the session needn't know what. Reliable and in order, handled as they
# arrive. A client can send anything, so whatever receives these has to check it.

## Sets up a channel. receive(peer, bytes) runs on the server.
func register_client_channel(channel: String, receive: Callable) -> void:
	_client_channels[hash(channel)] = receive


## Removes a channel set up with [method register_client_channel].
func unregister_client_channel(channel: String) -> void:
	_client_channels.erase(hash(channel))


## Client: sends bytes to the server on a channel. Does nothing anywhere else.
func send_to_server(channel: String, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT:
		return
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.CLIENT_MESSAGE)
	buffer.put_u32(hash(channel))
	buffer.put_data(bytes)
	_send(1, buffer.data_array, true)


func _on_client_message(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or not _peers.has(peer) or not _peers[peer].welcomed or bytes.size() < 5:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var receive: Callable = _client_channels.get(buffer.get_u32(), Callable())
	if receive.is_valid():
		receive.call(peer, bytes.slice(5))
	else:
		stats["bad_packets"] += 1


# --- Once per tick -----------------------------------------------------------------------------

func _on_before_tick(_dt: float, tick: int) -> void:
	if _mode == Mode.OFFLINE:
		return
	var profiling: bool = _driver.profile_enabled
	var mark := Time.get_ticks_usec() if profiling else 0
	_deliver_world_messages() # first, so a snapshot after it is read in the world it describes
	var waiting := _inbox
	_inbox = []
	_inbox_counts.clear()
	for item: Array in waiting:
		var bytes: PackedByteArray = item[1]
		if int(bytes[0]) == NetPackets.Type.INPUT:
			_on_input(item[0], bytes, tick)
		else:
			_on_snapshot(item[0], bytes)
	if profiling:
		mark = _profile_part(&"flush", mark)
	if _mode == Mode.CLIENT:
		_reconcile()
		if profiling:
			mark = _profile_part(&"reconcile", mark)
		_move_remote_entities()
		if profiling:
			_profile_part(&"remote", mark)


func _on_after_tick(_dt: float, tick: int) -> void:
	var profiling: bool = _driver.profile_enabled
	var mark := Time.get_ticks_usec() if profiling else 0
	if _mode == Mode.CLIENT:
		_send_inputs(tick)
		if tick % maxi(TickDriver.ticks_at_rate(view_interval_ticks), 1) == 0:
			_send_view()
		# Which snapshot parts it read, in an ACK of their own, whether or not it controls anything: a spectating client sends no
		# inputs, but still acknowledges what it read.
		_send_part_acks()
		if profiling:
			_profile_part(&"send_inputs", mark)
	elif _mode == Mode.SERVER:
		if tick % maxi(TickDriver.ticks_at_rate(relevancy_interval_ticks), 1) == 0:
			_update_relevancy()
		_introduce_entities()
		if tick % _snapshot_interval() == 0:
			_send_snapshots(tick)
			if profiling:
				_profile_part(&"send_snapshots", mark)


## Adds the time since mark to one network part of a tick, in the driver's timing record. Returns now, the next part's mark.
func _profile_part(part: StringName, mark: int) -> int:
	var now := Time.get_ticks_usec()
	_driver.profile[part] = int(_driver.profile.get(part, 0)) + now - mark
	return now


func _snapshot_interval() -> int:
	return maxi(1, roundi(float(_driver.get_tick_rate()) / maxi(1, snapshot_rate)))


## Ticks between snapshots: a server sends one when the tick is a multiple of this. 1 without a tick driver.
func get_snapshot_interval() -> int:
	return _snapshot_interval() if _driver else 1


# --- Inputs ------------------------------------------------------------------------------------

## Client: sends this tick's input for each entity it controls, plus a few past ones in case some were lost.
func _send_inputs(tick: int) -> void:
	for entity: NetworkEntity in get_entities():
		if not entity.is_local or entity.state == null:
			continue
		var buffer := NetPackets.new_buffer()
		buffer.put_u8(NetPackets.Type.INPUT)
		buffer.put_u32(entity.entity_id)
		buffer.put_u32(tick)
		# The newest snapshot this client has read any of, for lag compensation (how far back it can be seeing). Delta baselines come
		# from ACK packets. -1 if none yet.
		buffer.put_32(_newest_read_tick)
		var count := 0
		for t in range(tick, tick - mini(get_input_redundancy(), MAX_INPUTS_PER_PACKET), -1):
			if entity.state.get_input_values(t).is_empty():
				break
			count += 1
		buffer.put_u8(count)
		var encodings := entity.state.get_input_encodings()
		# The newest whole, then each older one as its changes from the one after it: held inputs repeat, so a repeat costs a few bytes.
		var newer: Array = entity.state.get_input_values(tick)
		NetPackets.write_list(buffer, newer, encodings)
		for i in range(1, count):
			var older: Array = entity.state.get_input_values(tick - i)
			var changes: Array = delta_state_lists(older, newer, encodings, 0)
			if changes.is_empty():
				changes = [[], []] # can't be put as changes: an empty list, which the server refuses, ends the packet's inputs there
			NetPackets.write_list(buffer, changes[0], changes[1])
			newer = older
		_send(1, buffer.data_array, false)


## Client: how many inputs each packet carries now: [member input_redundancy_on_loss] while the server reported a missed input in the
## last [member loss_redundancy_seconds], else [member input_redundancy].
func get_input_redundancy() -> int:
	if _missed_rose_usec >= 0 and Time.get_ticks_usec() - _missed_rose_usec < int(loss_redundancy_seconds * 1000000.0):
		return maxi(input_redundancy, input_redundancy_on_loss)
	return input_redundancy


## Client: says which snapshot parts it has read since the last time, one ACK packet a tick at most: type, count u8 (up to 8, newest first),
## then per tick its tick u32, part count u8 and a bit per part (1: read, every entity in it). Unreliable: a lost ACK only keeps older baselines in use.
func _send_part_acks() -> void:
	if _acks_to_send.is_empty():
		return
	var ticks: Array = _acks_to_send.keys()
	ticks.sort()
	ticks.reverse()
	ticks = ticks.slice(0, MAX_ACK_ENTRIES)
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.ACK)
	buffer.put_u8(ticks.size())
	for tick: int in ticks:
		var entry: PartsRead = _acks_to_send[tick]
		buffer.put_u32(tick)
		buffer.put_u8(entry.part_count)
		buffer.put_data(entry.bits)
	_acks_to_send.clear()
	_send(1, buffer.data_array, false)


## Client: notes that it read a part of a snapshot, every entity in it, for the next ACK.
func _note_part_read(tick: int, part: int, part_count: int) -> void:
	if not _acks_to_send.has(tick):
		var entry := PartsRead.new()
		entry.part_count = part_count
		entry.bits.resize(ceili(part_count / 8.0))
		entry.bits.fill(0)
		_acks_to_send[tick] = entry
	var read: PartsRead = _acks_to_send[tick]
	@warning_ignore("integer_division") # whole numbers on purpose: which byte
	read.bits[part / 8] |= 1 << (part % 8)
	_newest_read_tick = maxi(_newest_read_tick, tick)


## Server: a client says which parts of which snapshots it read. Each entity in a read part gets that tick as its baseline for this client
## if newer. Unknown parts and future ticks are ignored. It also counts for lag compensation (only moves forward).
func _on_ack(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or not _peers.has(peer) or not _peers[peer].welcomed or bytes.size() < 2:
		stats["bad_packets"] += 1
		return
	var info: PeerRecord = _peers[peer]
	var sent_parts: Dictionary = info.sent_parts
	var baselines: Dictionary = info.baselines
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var entries := buffer.get_u8()
	# No more entries than a real client sends, and each tick once. Without these, one packet
	# could name the same snapshot over and over and have the server go through all its entities each time.
	if entries > MAX_ACK_ENTRIES:
		stats["bad_packets"] += 1
		return
	var ticks_done := PackedInt64Array()
	for e in entries:
		if not NetPackets.has_bytes(buffer, 5):
			stats["bad_packets"] += 1
			return
		var tick := buffer.get_u32()
		var part_count := buffer.get_u8()
		var mask_size := ceili(part_count / 8.0)
		if not NetPackets.has_bytes(buffer, mask_size):
			stats["bad_packets"] += 1
			return
		var mask: PackedByteArray = buffer.get_data(mask_size)[1]
		if tick > _driver.tick or ticks_done.has(tick):
			continue
		ticks_done.append(tick)
		info.acknowledged_snapshot = maxi(int(info.acknowledged_snapshot), tick)
		var parts: Variant = sent_parts.get(tick)
		if parts == null or (parts as Array).size() != part_count:
			continue
		for part in part_count:
			@warning_ignore("integer_division") # whole numbers on purpose: which byte
			if mask[part / 8] & (1 << (part % 8)) == 0:
				continue
			for entity_id in (parts[part] as PackedInt32Array):
				if int(baselines.get(entity_id, -1)) < tick:
					baselines[entity_id] = tick


## Server: stores a client's inputs for the ticks they belong to. Only the owner may send them, and they're cleaned first.
func _on_input(peer: int, bytes: PackedByteArray, tick: int) -> void:
	if not _peers.has(peer):
		return # its last packets, still waiting here when it left
	if _mode != Mode.SERVER or not _peers[peer].welcomed:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	if not NetPackets.has_bytes(buffer, 13):
		stats["bad_packets"] += 1
		return
	var entity_id := buffer.get_u32()
	var newest := buffer.get_u32()
	var acknowledged := buffer.get_32()
	var count := buffer.get_u8()
	var entity: NetworkEntity = get_entity(entity_id)
	# An empty packet is rejected too (count 0), and so is one claiming a newest tick further ahead than any history could hold, which
	# can't be real and would otherwise push this client's timing marker past every honest packet.
	if entity == null or entity.owner_peer != peer or entity.state == null or count == 0 or count > MAX_INPUTS_PER_PACKET \
			or newest >= tick + entity.state.history_size:
		stats["rejected_inputs"] += 1
		return
	# The whole packet is read first, so a broken one never counts towards the timing that drives time dilation and lag compensation.
	var lists: Array = []
	# Each input must have exactly this entity's input fields, checked before the timing is used.
	var encodings := entity.state.get_input_encodings()
	var field_count: int = encodings.size()
	for i in count:
		var values: Variant = NetPackets.read_list(buffer)
		# After the first, each is the changes from the one before it in the packet (a newer tick).
		if i > 0 and values is Array and not (values as Array).is_empty():
			values = apply_changes(lists[i - 1], values, encodings, false)
		if values == null or (values as Array).size() != field_count:
			if i > 0:
				count = i # an older input that can't be read: the newer ones still count
				break
			stats["bad_packets"] += 1
			return
		lists.append(values)
	_note_input_timing(peer, newest, acknowledged, tick)
	for i in count:
		var values: Array = lists[i]
		var input_tick := newest - i
		# Already run: too late, and the server never rewinds for movement. Far ahead: can't be real.
		if input_tick < tick or input_tick >= tick + entity.state.history_size:
			continue
		entity.state.receive_input(input_tick, entity.clean_input(entity.state.input_values_to_dictionary(values)))


## Server: the two timing reports for a client's next snapshot: its worst margin over the last half second and over the last 5; NO_MARGIN if
## unknown. A client silent for the short window (spectating, dead pawn) gets NO_MARGIN for both and its margins are dropped.
func _margins_to_report(info: PeerRecord, tick: int) -> PackedInt32Array:
	var margins: Array = info.margins
	if not margins.is_empty() and tick - int(info.newest_input) > _driver.ticks_at_rate(MARGIN_SHORT_WINDOW):
		margins.clear()
	if margins.is_empty():
		return PackedInt32Array([NO_MARGIN, NO_MARGIN])
	# The long check only counts once it covers the whole 5 seconds. A few calm packets prove nothing.
	return PackedInt32Array([margins.slice(-MARGIN_SHORT_WINDOW).min(), margins.min() if margins.size() >= MARGIN_LONG_WINDOW else NO_MARGIN])


## Server: how early this input packet arrived, for time dilation. Only packets with something new count (a duplicate isn't late input).
## What a client acknowledges only moves forward, and a client can't have seen the future.
func _note_input_timing(peer: int, newest: int, acknowledged: int, tick: int) -> void:
	var info: PeerRecord = _peers[peer]
	if newest > int(info.newest_input):
		info.newest_input = newest
		var margins: Array = info.margins
		margins.append(clampi(newest - tick, -30000, 30000))
		if margins.size() > MARGIN_LONG_WINDOW:
			margins.pop_front()
	if acknowledged <= tick:
		info.acknowledged_snapshot = maxi(int(info.acknowledged_snapshot), acknowledged)


# --- Snapshots ---------------------------------------------------------------------------------

## NetCodec if it's usable. Falls back to NetPackets if the library is missing, or was built for another
## packet format and would need rebuilding. Asking for it by name means this script still runs on a platform without the library.
func _make_codec(expected_protocol: int) -> Object:
	if not use_native_encoding or not ClassDB.class_exists(&"NetCodec"):
		return null
	var codec: Object = ClassDB.instantiate(&"NetCodec")
	if codec.call(&"get_protocol_version") != expected_protocol:
		push_warning("[NetworkSession] the C++ library uses another packet format; rebuild native/. Using the GDScript encoding for now")
		return null
	return codec


## True if snapshots are going through C++ right now.
func is_using_native_encoding() -> bool:
	return _codec != null


## Whether an entity goes in this tick's snapshot: it does if it recorded this tick, even with no state list (only save_state() data or
## sync properties). A paused entity records nothing, so it's left out.
func _is_in_snapshot(entity: NetworkEntity, tick: int) -> bool:
	return entity.is_replicated and entity.state != null and entity.state.has_state(tick)


# Client, once a frame: builds up to max_builds_per_frame of the queued spawns, this machine's own first, then those in its camera's
# view, then the rest in the order they came (the server sends the nearest first).
func _build_queued_spawns() -> void:
	var limit := max_builds_per_frame if max_builds_per_frame > 0 else _spawn_queue.size()
	var local := get_local_peer()
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	# 0: its own; 1: in the camera's view; 2: the rest. The client knows its camera exactly, so what's on screen is built first.
	var rank := func(queued: Array) -> int:
		if int(queued[2]) == local:
			return 0
		if camera and camera.is_inside_tree() and queued[3] is Vector3 and camera.is_position_in_frustum(queued[3]):
			return 1
		return 2
	for wanted in 3:
		var i := 0
		while i < _spawn_queue.size() and limit > 0:
			var queued: Array = _spawn_queue[i]
			if rank.call(queued) != wanted:
				i += 1
				continue
			_spawn_queue.remove_at(i)
			limit -= 1
			if not _entities.has(int(queued[0])):
				_create_entity(queued[0], queued[1], queued[2], queued[3], queued[4], queued[5])
		if limit <= 0:
			return


# Where a queued spawn is in the queue, or -1.
func _queued_index(entity_id: int) -> int:
	for i in _spawn_queue.size():
		if int(_spawn_queue[i][0]) == entity_id:
			return i
	return -1


## Client: how many spawns are waiting to be built ([member max_builds_per_frame]).
func get_queued_spawn_count() -> int:
	return _spawn_queue.size()


# Server, after each tick: each client is told of up to max_introductions_per_tick of the entities it's waiting for, its own first, then
# the nearest to its own (or in id order when it has none), and from then on they're in its snapshots. A spawn packet is made once for
# every client told of that entity this tick.
func _introduce_entities() -> void:
	var packets: Dictionary = {} # entity id -> its spawn packet, made once
	for peer: int in _peers:
		var info: PeerRecord = _peers[peer]
		if not info.welcomed or info.dropping or info.waiting.is_empty():
			continue
		for entity_id: int in _introduction_order(peer, info):
			var entity: NetworkEntity = _entities.get(entity_id)
			info.waiting.erase(entity_id)
			if entity == null or not entity.is_replicated:
				continue
			if not packets.has(entity_id):
				packets[entity_id] = _spawn_packet(entity)
			_send(peer, packets[entity_id], true)
			info.known[entity_id] = true
			stats["introductions"] = int(stats.get("introductions", 0)) + 1


# The entities this client is told of this tick, in order: all it waits for when they fit the limit (in id order); else its own, then
# the nearest to its own entities, up to the limit.
func _introduction_order(peer: int, info: PeerRecord) -> Array:
	var ids: Array = info.waiting.keys()
	ids.sort()
	if max_introductions_per_tick <= 0 or ids.size() <= max_introductions_per_tick:
		return ids
	var focus: Variant = _viewer_of(peer, info)
	var facing := Vector2(-sin(info.view_yaw), -cos(info.view_yaw)) # the camera looks along its -z
	var ranked: Array = [] # [own first (0) or not (1), distance weighted by facing, id]
	for entity_id: int in ids:
		var entity: NetworkEntity = _entities.get(entity_id)
		if entity == null:
			ranked.append([1, 0.0, entity_id]) # gone: dropped from the list as it comes up
			continue
		var own := 0 if entity.owner_peer == peer else 1
		var at: Variant = entity.get_position_or_null()
		var weight := INF
		if focus is Vector3 and at is Vector3:
			var offset: Vector3 = at - focus
			weight = offset.length()
			if info.has_view:
				# In front of the camera counts as it is, to the side twice as far, behind three times (Unreal's net priority does the same).
				var flat := Vector2(offset.x, offset.z)
				var dot := flat.normalized().dot(facing) if flat.length_squared() > 0.0001 else 1.0
				weight *= 2.0 - dot
		ranked.append([own, weight, entity_id])
	ranked.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and (a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]))))
	var order: Array = []
	for i in max_introductions_per_tick:
		order.append(ranked[i][2])
	return order


# --- Relevancy ---------------------------------------------------------------------------------


## The distance entities are relevant within, in metres ([member relevancy_distance]); 0 when everything is.
func get_relevancy_distance() -> float:
	if relevancy_distance >= 0.0:
		return relevancy_distance
	var initializer: Variant = GameMode.pawn_initializer if GameMode else null
	var defaults: PawnDefaultsRes = initializer.defaults if initializer else null
	return defaults.world_load_distance if defaults else 320.0


# Where this client sees from: its camera (its VIEW packets), else its first own entity with a position, else null (not known yet).
func _viewer_of(peer: int, info: PeerRecord) -> Variant:
	if info.has_view:
		return info.view_position
	for own: NetworkEntity in get_entities():
		if own.owner_peer == peer:
			var at: Variant = own.get_position_or_null()
			if at != null:
				return at
	return null


# True if this entity is relevant to this client. keeping: it's known or waiting already, so it stays until the leaving distance.
func _relevant_to(peer: int, info: PeerRecord, entity: NetworkEntity, keeping: bool) -> bool:
	if entity.owner_peer == peer or entity.always_relevant:
		return true
	var distance := get_relevancy_distance()
	var viewer: Variant = _viewer_of(peer, info)
	var at: Variant = entity.get_position_or_null()
	if distance <= 0.0 or viewer == null or at == null:
		return true # nothing to measure from or to: relevant
	var reach := distance * (1.0 + relevancy_leave_margin) if keeping else distance
	return (at as Vector3).distance_squared_to(viewer) <= reach * reach


# Server, every relevancy_interval_ticks: works out each client's relevant entities. One newly relevant waits to be told of
# (_introduce_entities); one no longer relevant is dropped from its waiting list, or, if it was told of it, removed on its machine (a
# DESPAWN) and forgotten for it, so it's told of it again, in full, if it comes back.
# REFACTOR: a scan of every entity for every client; for many players, a range query on the pawn grid (C++) per client. See CHANGELOG.md.
func _update_relevancy() -> void:
	for peer: int in _peers:
		var info: PeerRecord = _peers[peer]
		if not info.welcomed or info.dropping:
			continue
		for entity: NetworkEntity in get_entities():
			if not entity.is_replicated:
				continue
			var entity_id := entity.entity_id
			var known := info.known.has(entity_id)
			var waiting := info.waiting.has(entity_id)
			var relevant := _relevant_to(peer, info, entity, known or waiting)
			if relevant and not known and not waiting:
				info.waiting[entity_id] = true
			elif not relevant and waiting:
				info.waiting.erase(entity_id)
			elif not relevant and known:
				_cull_for(peer, info, entity_id)


# Removes an entity from one client's machine, as a despawn does there, and forgets what was sent it about that entity.
func _cull_for(peer: int, info: PeerRecord, entity_id: int) -> void:
	info.known.erase(entity_id)
	info.baselines.erase(entity_id)
	info.simulates.erase(entity_id)
	info.view_since.erase(entity_id)
	info.left_out.erase(entity_id)
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.DESPAWN)
	buffer.put_u32(entity_id)
	_send(peer, buffer.data_array, true)
	stats["culls"] = int(stats.get("culls", 0)) + 1


# Client, every view_interval_ticks: its camera's position and facing, for the server's relevancy and priority (VIEW: x, y, z, yaw,
# as floats). With no camera, its own first pawn's; with neither, nothing (the server goes by its pawn).
func _send_view() -> void:
	var at: Variant = null
	var yaw := 0.0
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	if camera and camera.is_inside_tree():
		at = camera.global_position
		var forward := -camera.global_basis.z
		yaw = atan2(-forward.x, -forward.z)
	else:
		var local := get_local_peer()
		for own: NetworkEntity in get_entities():
			var root := own.get_parent() as Node3D
			if own.owner_peer == local and root:
				at = root.global_position
				yaw = root.global_rotation.y
				break
	if at == null:
		return
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.VIEW)
	buffer.put_float((at as Vector3).x)
	buffer.put_float((at as Vector3).y)
	buffer.put_float((at as Vector3).z)
	buffer.put_float(yaw)
	_send(1, buffer.data_array, false)


# Server: a client's view. Checked before it's trusted, as everything from a client is.
func _on_view(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or bytes.size() != 17 or not _peers.has(peer) or not (_peers[peer] as PeerRecord).welcomed:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var at := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
	var yaw := buffer.get_float()
	if not at.is_finite() or not is_finite(yaw):
		stats["bad_packets"] += 1
		return
	var info: PeerRecord = _peers[peer]
	info.has_view = true
	info.view_position = at
	info.view_yaw = yaw


# The welcomed clients that were told of this entity.
func _peers_knowing(entity_id: int) -> Array[int]:
	var out: Array[int] = []
	for peer: int in _peers:
		var info: PeerRecord = _peers[peer]
		if info.welcomed and info.known.has(entity_id):
			out.append(peer)
	return out


## Server: true once this client has been told of this entity (sent its spawn); only then is it in that client's snapshots.
func peer_knows(peer: int, entity_id: int) -> bool:
	return _peers.has(peer) and (_peers[peer] as PeerRecord).known.has(entity_id)


## Server: how many entities this client is still to be told of.
func peer_waiting_count(peer: int) -> int:
	return (_peers[peer] as PeerRecord).waiting.size() if _peers.has(peer) else 0


# True if at least one client has passed the handshake.
func _has_welcomed_peer() -> bool:
	for peer: int in _peers:
		if _peers[peer].welcomed:
			return true
	return false


## Server: sends the world to every client, with a note for each on how its input is arriving, for time dilation.
func _send_snapshots(tick: int) -> void:
	# With no welcomed client nothing is gathered or encoded. Recording for rollback and lag compensation is TickStateComponent's and carries on;
	# a client that joins later gets a full snapshot at the next snapshot tick.
	if not _has_welcomed_peer():
		return
	# Each client gets each entity's changes since its baseline: the newest snapshot whose part holding that entity it acknowledged (_on_ack).
	# An encoding is made once per entity and baseline and shared. Entities are encoded one by one and cut into parts (SNAPSHOT_PART_BYTES), each
	# its own packet with the same tick; which entities went in which part is kept per client, so an ACK can say which arrived.
	var in_snapshot: Array[NetworkEntity] = []
	for entity: NetworkEntity in get_entities():
		if _is_in_snapshot(entity, tick):
			in_snapshot.append(entity)
	var server_features := 0
	for i in SERVER_FEATURES.size():
		if get(SERVER_FEATURES[i]):
			server_features |= 1 << i
	var missed_by_peer: Dictionary = {}
	for entity: NetworkEntity in get_entities():
		missed_by_peer[entity.owner_peer] = int(missed_by_peer.get(entity.owner_peer, 0)) + entity.missed_inputs
	# Each entity's server-only values (sync and custom) as sent now, and the tick they last changed: an entity is left out of a
	# client's snapshot only if these didn't change since its baseline either.
	for entity: NetworkEntity in in_snapshot:
		var extras := [entity.state.get_sync_values(), entity.state.get_custom_values(tick)]
		var sent: Variant = _extras_sent.get(entity.entity_id)
		if sent == null or sent != extras:
			_extras_sent[entity.entity_id] = extras
			_extras_changed_at[entity.entity_id] = tick
	# Key: (entity id, baseline tick, whether the client simulates it); baseline -1 is "in full". Holds [bytes, unchanged].
	var encoded: Dictionary = {}
	stats["snapshots_encoded"] += 1
	# The server's load, the same for every client and part, worked out once.
	var load_byte := clampi(roundi(_driver.load_average * 100.0), 0, 255)
	for peer: int in _peers:
		var info: PeerRecord = _peers[peer]
		if not info.welcomed:
			continue
		var baselines: Dictionary = info.baselines
		var sent_parts: Dictionary = info.sent_parts
		var chunks: Array[PackedByteArray] = []
		var ids := PackedInt32Array()
		for entity: NetworkEntity in in_snapshot:
			if not info.known.has(entity.entity_id):
				continue # not told of it yet (_introduce_entities)
			# A client that simulates it (its owner, or anyone when it's predicted) gets every entry; one that only draws it, not the
			# owner_only ones. Others predicting it need its input too, so it's never left out for them.
			var predicted := entity.is_predicted or default_predicted
			var simulates := predicted or entity.owner_peer == peer
			var baseline: int = baselines.get(entity.entity_id, -1) if delta_snapshots_enabled else -1
			if baseline >= tick or tick - baseline > DELTA_MAX_BASELINE_AGE:
				baseline = -1
			# Its baseline holds what this client was sent then: after a change of owner it lacks entries it now gets, so in full, and
			# no baseline from before the change is used afterwards, even one acknowledged later (the client's copy of it lacks them).
			if info.simulates.get(entity.entity_id, simulates) != simulates:
				info.view_since[entity.entity_id] = tick
			info.simulates[entity.entity_id] = simulates
			if baseline >= 0 and baseline < int(info.view_since.get(entity.entity_id, -1)):
				baseline = -1
			var key := Vector3i(entity.entity_id, baseline, 1 if simulates else 0)
			if not encoded.has(key):
				encoded[key] = _entity_bytes(entity, tick, baseline, entity.state.get_hidden_entries(simulates))
			var made: Array = encoded[key]
			# Nothing changed since its baseline, which is recent: left out (B). Its baseline isn't refreshed, so it goes again later.
			if made[1] and skip_unchanged_entities and not simulates and tick - baseline < unchanged_refresh_ticks \
					and int(_extras_changed_at.get(entity.entity_id, tick)) <= baseline:
				stats["entities_left_out"] = int(stats.get("entities_left_out", 0)) + 1
				continue
			chunks.append(made[0])
			ids.append(entity.entity_id)
		# In order: the client's own entities, then those the last snapshot had no room for, then the rest, so a snapshot over its
		# budget or its parts never leaves the same ones out twice.
		var own: Array[PackedByteArray] = []
		var own_ids := PackedInt32Array()
		var waited: Array[PackedByteArray] = []
		var waited_ids := PackedInt32Array()
		var rest: Array[PackedByteArray] = []
		var rest_ids := PackedInt32Array()
		for k in ids.size():
			var owned: bool = _entities.has(ids[k]) and (_entities[ids[k]] as NetworkEntity).owner_peer == peer
			if owned:
				own.append(chunks[k])
				own_ids.append(ids[k])
			elif info.left_out.has(ids[k]):
				waited.append(chunks[k])
				waited_ids.append(ids[k])
			else:
				rest.append(chunks[k])
				rest_ids.append(ids[k])
		own.append_array(waited)
		own.append_array(rest)
		own_ids.append_array(waited_ids)
		own_ids.append_array(rest_ids)
		chunks = own
		ids = own_ids
		info.left_out = {}
		@warning_ignore("integer_division") # whole bytes
		var budget: int = snapshot_bytes_per_second / maxi(snapshot_rate, 1) if snapshot_bytes_per_second > 0 else 0
		var parts := _cut_into_parts(chunks, ids, info.left_out, budget)
		stats["entities_without_room"] = int(stats.get("entities_without_room", 0)) + info.left_out.size()
		# Which entities went in which part, for this client's ACKs; older snapshots than a baseline may use are forgotten.
		var part_ids: Array[PackedInt32Array] = []
		for part in parts:
			part_ids.append(part.ids)
		sent_parts[tick] = part_ids
		for old_tick: int in sent_parts.keys():
			if old_tick < tick - DELTA_MAX_BASELINE_AGE:
				sent_parts.erase(old_tick)
		# The header, the same for every part of this client's snapshot, made once; each part adds its number.
		var margins := _margins_to_report(info, tick)
		var header := NetPackets.new_buffer()
		header.put_u8(NetPackets.Type.SNAPSHOT)
		header.put_u32(tick)
		header.put_16(margins[0])
		header.put_16(margins[1])
		header.put_u32(missed_by_peer.get(peer, 0))
		header.put_u8(server_features)
		header.put_u8(load_byte) # the server's tick load (percent of the budget) and load step, for clients' diagnostics
		header.put_u8(_driver.load_step)
		var header_bytes := header.data_array
		stats["snapshots_sent"] += 1 # one per client, with the bytes it carries below
		for i in parts.size():
			var packet := NetPackets.new_buffer()
			packet.put_data(header_bytes)
			packet.put_u8(i) # which part this is, and how many there are
			packet.put_u8(parts.size())
			packet.put_u16(parts[i].ids.size())
			packet.put_data(parts[i].bytes)
			stats["snapshot_bytes"] += parts[i].bytes.size()
			_send(peer, packet.data_array, false)


## One entity's lists for the codec, as write_world takes them, with the given id and state list.
func _snapshot_entry(entity: NetworkEntity, tick: int, id: int, state_values: Array, state_encodings: Array) -> Array:
	return [id, state_values, state_encodings, entity.state.get_sync_values(), entity.state.get_sync_encodings(),
		# Other clients predicting this entity need to know what it wants. An empty list keeps it small otherwise.
		entity.state.get_input_values(tick) if (entity.is_predicted or default_predicted) else [], entity.state.get_input_encodings(),
		# What save_state returned, so clients can correct it. One byte if there's none.
		entity.state.get_custom_values(tick)]


func _encode_entities(entries: Array) -> PackedByteArray:
	return _codec.write_world(entries) if _codec != null else NetPackets.write_world(entries)


## An entity encoded for a client: as its changes since baseline, or in full (no baseline, nothing saved for that tick, or a list too
## long). The entries at hidden are left out (sent as missing in full, never as a change). Returns [bytes, unchanged]: unchanged is
## true for a delta with no changed state entry.
func _entity_bytes(entity: NetworkEntity, tick: int, baseline: int, hidden: PackedInt32Array) -> Array:
	var now := entity.state.get_state_values(tick)
	if baseline >= 0 and not now.is_empty() and entity.state.has_state(baseline):
		var then := entity.state.get_state_values(baseline)
		if then.size() == now.size():
			var encodings := entity.state.get_state_encodings()
			# NetCodec.delta_state in C++ when the library is there, delta_state_lists otherwise. Same lists (tests/net_codec_selftest
			# compares them). Hidden entries are skipped inside, with no copy of the lists.
			var lists: Array = _codec.delta_state(now, then, encodings, tick - baseline, DELTA_MASK_BITS, hidden) if _codec != null \
				else delta_state_lists(now, then, encodings, tick - baseline, hidden)
			if not lists.is_empty():
				var unchanged: bool = (lists[0] as Array).size() == 1 + ceili(now.size() / float(DELTA_MASK_BITS))
				return [_encode_entities(_snapshot_entry(entity, tick, entity.entity_id | DELTA_ID_BIT, lists[0], lists[1])), unchanged]
	return [_encode_entities(_snapshot_entry(entity, tick, entity.entity_id, _without(now, hidden), entity.state.get_state_encodings())), false]


# A state list with the entries at hidden as null (written as missing; null against null is no change).
static func _without(values: Array, hidden: PackedInt32Array) -> Array:
	if hidden.is_empty() or values.is_empty():
		return values
	var out := values.duplicate()
	for i in hidden:
		if i < out.size():
			out[i] = null
	return out


## The change check for a delta: returns the values and encodings to send, laid out as ticks_back, masks, then each changed value. Empty if
## the lists differ in length or the result is too long. A value is unchanged if type and value match. Twin of NetCodec.delta_state (C++).
## Static, so it can be called without a session.
static func delta_state_lists(now: Array, then: Array, encodings: Array, ticks_back: int, hidden := PackedInt32Array()) -> Array:
	if now.size() != then.size():
		return []
	var skip := {}
	for i in hidden:
		skip[i] = true
	var masks_needed := ceili(now.size() / float(DELTA_MASK_BITS))
	var values: Array = [ticks_back]
	var codes: Array = [StateEncoding.RAW]
	var masks: Array = []
	masks.resize(masks_needed)
	masks.fill(0)
	values.append_array(masks)
	for i in masks_needed:
		codes.append(StateEncoding.RAW)
	# Arrays compare element by element in C++, so an unchanged entity costs one comparison.
	if now != then:
		for i in now.size():
			var a: Variant = now[i]
			var b: Variant = then[i]
			if skip.has(i) or (typeof(a) == typeof(b) and a == b):
				continue
			@warning_ignore("integer_division") # whole numbers on purpose: which mask
			values[1 + i / DELTA_MASK_BITS] |= 1 << (i % DELTA_MASK_BITS)
			if _is_record_section(a) and _is_record_section(b):
				values.append(_record_patch(a, b)) # only what changed, by record and by field
				codes.append(StateEncoding.RAW)
				continue
			# A vector kept in steps (millimetres or centimetres): its change from the baseline in steps, 1 or 2 bytes an axis.
			var step := _vector_step(encodings[i] if i < encodings.size() else StateEncoding.RAW) if a is Vector3 and b is Vector3 else 0.0
			if step > 0.0 and _in_step_range(a, step) and _in_step_range(b, step):
				var d := Vector3i(_steps_of(a.x, step) - _steps_of(b.x, step), _steps_of(a.y, step) - _steps_of(b.y, step), _steps_of(a.z, step) - _steps_of(b.z, step))
				if absi(d.x) <= 32767 and absi(d.y) <= 32767 and absi(d.z) <= 32767:
					values.append(d)
					codes.append(StateEncoding.RAW)
					continue
			values.append(a)
			codes.append(encodings[i] if i < encodings.size() else StateEncoding.RAW)
	if values.size() > NetPackets.MAX_LIST_SIZE:
		return []
	return [values, codes]


## The step a vector with this encoding is kept in (millimetres for mm and auto, centimetres for cm), or 0 for one that isn't.
static func _vector_step(encoding: Variant) -> float:
	match StringName(encoding):
		StateEncoding.VECTOR3_MM, StateEncoding.AUTO:
			return StateEncoding.MM
		StateEncoding.VECTOR3_CM:
			return StateEncoding.CM
	return 0.0


## Finite, and no axis past what 24 bits of steps hold: only such vectors go as a change in steps (else whole steps overflow, and the
## twins would differ). Twin of NetCodec's in_step_range.
static func _in_step_range(v: Vector3, step: float) -> bool:
	var limit := 8388607.0 * step
	return v.is_finite() and absf(v.x) <= limit and absf(v.y) <= limit and absf(v.z) <= limit


## A rounded value's whole steps, as StateEncoding rounds: floor(v / step + 0.5). Twin of NetCodec's steps_of.
static func _steps_of(value: float, step: float) -> int:
	return floori(value / step + 0.5)


## True for a record section (AbilityManager.ability_records): a list of records, each a list whose first value is its name. Sent as a
## patch against the baseline instead of whole (pawn spec 16.3; Unreal's FastArraySerializer). Twin of NetCodec's is_record_section.
static func _is_record_section(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY:
		return false
	for record: Variant in value:
		if typeof(record) != TYPE_ARRAY or (record as Array).is_empty() or typeof(record[0]) != TYPE_STRING:
			return false
	return true


## The patch for a record section: ["~p", changed, added, removed]. changed: [index, mask, each changed value], the record by its index in
## the baseline (both sides hold it sorted by name), the mask's bit k for value k + 1 (the name never changes); added: whole new records
## (and ones whose shape changed); removed: baseline indices. NetPackets writes it compactly. Twin of NetCodec's record_patch.
static func _record_patch(now: Array, then: Array) -> Array:
	var before := {}
	var index_of := {}
	for i in then.size():
		before[then[i][0]] = then[i]
		index_of[then[i][0]] = i
	var changed: Array = []
	var added: Array = []
	var present := {}
	for record: Array in now:
		present[record[0]] = true
		if not before.has(record[0]):
			added.append(record)
			continue
		var old: Array = before[record[0]]
		if old.size() != record.size() or record.size() > 63:
			added.append(record)
			continue
		var mask := 0
		var values: Array = []
		for k in range(1, record.size()):
			if not (typeof(record[k]) == typeof(old[k]) and record[k] == old[k]):
				mask |= 1 << (k - 1)
				values.append(record[k])
		if mask != 0:
			changed.append([index_of[record[0]], mask] + values)
	var removed: Array = []
	for i in then.size():
		if not present.has(then[i][0]):
			removed.append(i)
	return [&"~p", changed, added, removed]


## A record section rebuilt from the baseline's and a patch ([method _record_patch]), sorted by name as AbilityManager keeps it. Null if
## the patch doesn't fit the baseline.
static func _apply_record_patch(base: Variant, patch: Array) -> Variant:
	# Everything checked before it's trusted: a patch comes off the wire.
	if typeof(base) != TYPE_ARRAY or patch.size() != 4:
		return null
	for k in range(1, 4):
		if typeof(patch[k]) != TYPE_ARRAY:
			return null
	for entry: Variant in patch[1]:
		if typeof(entry) != TYPE_ARRAY or (entry as Array).size() < 2 or typeof(entry[0]) != TYPE_INT or typeof(entry[1]) != TYPE_INT \
				or entry[1] < 0:
			return null
	for record: Variant in patch[2]:
		if typeof(record) != TYPE_ARRAY or (record as Array).is_empty() or typeof(record[0]) != TYPE_STRING:
			return null
	var by_name := {}
	var listed: Array = base
	for record: Variant in listed:
		if typeof(record) == TYPE_ARRAY and not (record as Array).is_empty():
			by_name[record[0]] = (record as Array).duplicate()
	for entry: Array in patch[1]:
		var at: int = entry[0]
		if at < 0 or at >= listed.size() or typeof(listed[at]) != TYPE_ARRAY or (listed[at] as Array).is_empty():
			return null
		var record: Variant = by_name.get(listed[at][0])
		if record == null:
			return null
		var mask: int = entry[1]
		var next := 2
		var k := 1
		while mask != 0:
			if mask & 1:
				if k >= (record as Array).size() or next >= entry.size():
					return null
				record[k] = entry[next]
				next += 1
			mask >>= 1
			k += 1
	for record: Array in patch[2]:
		by_name[record[0]] = record.duplicate()
	for at: Variant in patch[3]:
		if typeof(at) != TYPE_INT or at < 0 or at >= listed.size():
			return null
		by_name.erase(listed[at][0])
	var names: Array = by_name.keys()
	names.sort()
	return names.map(func(record_name: Variant) -> Array: return by_name[record_name])


## Groups encoded entities into parts of at most SNAPSHOT_PART_BYTES (a bigger one goes alone), with each chunk's entity id in ids. Always at
## least one part, so an empty snapshot still arrives; at most [constant MAX_SNAPSHOT_PARTS], and at most max_bytes of entities in all
## (0: no limit; the first always goes). Entities that don't fit are left out, and their ids put in left_out: the next snapshot sends
## them first.
func _cut_into_parts(chunks: Array[PackedByteArray], ids: PackedInt32Array, left_out: Dictionary = {}, max_bytes := 0) -> Array[SnapshotPart]:
	var parts: Array[SnapshotPart] = []
	var part := SnapshotPart.new()
	var total := 0
	for i in chunks.size():
		var chunk := chunks[i]
		if max_bytes > 0 and total > 0 and total + chunk.size() > max_bytes:
			for k in range(i, chunks.size()):
				left_out[ids[k]] = true
			break
		total += chunk.size()
		if not part.ids.is_empty() and part.bytes.size() + chunk.size() > SNAPSHOT_PART_BYTES:
			if parts.size() + 1 >= MAX_SNAPSHOT_PARTS:
				# No part left. Putting the rest in the last one made a packet of hundreds of KB, cut into ENet fragments: one lost
				# fragment lost it all, its entities were never acknowledged, so they went in full again every snapshot and were lost
				# again (a joining client of the 300-pawn mass battle never got about 150 pawns).
				for k in range(i, chunks.size()):
					left_out[ids[k]] = true
				break
			parts.append(part)
			part = SnapshotPart.new()
		part.bytes.append_array(chunk)
		part.ids.append(ids[i])
	parts.append(part)
	return parts


## Client: the features the server decides are whatever it says. default_predicted changes roles, so this matters in a real game too.
func _apply_server_features(mask: int) -> void:
	var changed := false
	for i in SERVER_FEATURES.size():
		var on: bool = mask & (1 << i) != 0
		if get(SERVER_FEATURES[i]) != on:
			set(SERVER_FEATURES[i], on)
			changed = true
	if changed:
		refresh_entities()


## Client: remote entities store what the snapshot says. Predicted ones keep it aside for _reconcile, newest only.
func _on_snapshot(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	if not NetPackets.has_bytes(buffer, 19): # the header below: tick, margins, missed, features, load, step, part, part count, count
		stats["bad_packets"] += 1
		return
	var tick := buffer.get_u32()
	var margin := buffer.get_16()
	var margin_long := buffer.get_16()
	var missed := buffer.get_u32()
	var server_features := buffer.get_u8()
	var load_percent := buffer.get_u8()
	var load_step := buffer.get_u8()
	var part := buffer.get_u8()
	var part_count := buffer.get_u8()
	var count := buffer.get_u16()
	# A snapshot comes in parts with the same tick, so only an older tick is out of date.
	if tick < _newest_snapshot_tick or part >= part_count:
		return # arrived out of order; a newer one already replaced it
	# The header above stays in GDScript, and the entities are read in one call.
	var parsed: Variant = _codec.read_world(bytes, buffer.get_position(), count) if _codec != null else NetPackets.read_world(buffer, count)
	if parsed == null:
		stats["bad_packets"] += 1
		return
	if tick > _newest_snapshot_tick:
		# The first part of a new snapshot: what the header says applies once per snapshot.
		_note_snapshot_timing(tick)
		_newest_snapshot_tick = tick
		if missed > _missed_inputs:
			_missed_rose_usec = Time.get_ticks_usec()
		_missed_inputs = missed
		stats["snapshots_received"] += 1
		_update_dilation(margin, margin_long)
		_apply_server_features(server_features)
		server_load_percent = load_percent
		server_load_step = load_step
		_reconcile_values.clear()
		_parts_got.clear()
	if _parts_got.has(part):
		return # a duplicate
	_parts_got[part] = true
	stats["snapshot_parts_received"] += 1
	stats["snapshot_bytes_received"] += bytes.size() # snapshots only, for their average size
	_reconcile_tick = tick # per part, so a part that comes after this tick's reconcile is still checked
	var all_read := true # every entity in this part read, so it can be acknowledged
	for item: Array in parsed:
		var entity_id: int = item[0] & ~DELTA_ID_BIT
		var entity: NetworkEntity = get_entity(entity_id)
		if entity == null or entity.state == null:
			all_read = false # its spawn hasn't arrived yet; the next snapshot covers it, and this part isn't acknowledged
			continue
		# A delta is rebuilt into the full list from the baseline it names.
		if item[0] & DELTA_ID_BIT:
			var rebuilt: Variant = _rebuild_from_delta(entity, tick, item[1])
			if rebuilt == null:
				all_read = false
				stats["deltas_without_baseline"] += 1
				continue
			item[1] = rebuilt
		# Lists of the wrong size are refused and reported, rather than read as empty, which would silently stop the entity updating.
		if not _snapshot_lists_fit(entity, item):
			all_read = false
			continue
		var state_list: Array = item[1]
		_keep_baseline(entity_id, tick, state_list)
		entity.state.apply_sync_values(item[2])
		# The list as it is, without a dictionary in between (receive_authoritative_values). Kept for all, so a switch takes effect
		# at once. Only entities this client predicts need the dictionary, for reconciling.
		entity.state.receive_authoritative_values(tick, state_list) # an empty list is fine: nothing that tick
		if not entity.follows_snapshots():
			_reconcile_values[entity_id] = {"state": entity.state.state_values_to_dictionary(state_list), "input": entity.state.input_values_to_dictionary(item[3]), "custom": item[4]}
	# Every entity in it read: this part goes in the next ACK.
	if all_read:
		_note_part_read(tick, part, part_count)


## Client: the full state list from a delta ([ticks back, masks..., changed values]) and what this
## client kept for that entity at the baseline tick. Null if the baseline isn't here or the delta doesn't fit.
func _rebuild_from_delta(entity: NetworkEntity, tick: int, delta: Array) -> Variant:
	var size: int = entity.state.get_list_sizes()[0]
	var masks_needed := ceili(size / float(DELTA_MASK_BITS))
	if size == 0 or delta.size() < 1 + masks_needed or typeof(delta[0]) != TYPE_INT:
		return null
	var base: Variant = _baseline_at(entity.entity_id, tick - int(delta[0]))
	if base == null or (base as Array).size() != size:
		return null
	return apply_changes(base, delta, entity.state.get_state_encodings())


## A list rebuilt from base and changes laid out as delta_state_lists gives them ([ticks back, masks..., changed values]), with a
## vector's change from base applied in steps of its encoding. Null if they don't fit. Static: the server rebuilds a client's
## redundant inputs with it too.
static func apply_changes(base: Array, delta: Array, encodings: Array, allow_patches := true) -> Variant:
	var size := base.size()
	var masks_needed := ceili(size / float(DELTA_MASK_BITS))
	if size == 0 or delta.size() < 1 + masks_needed:
		return null
	var rebuilt: Array = (base as Array).duplicate() # shallow: an array inside is shared, but nothing changes them
	var next := 1 + masks_needed
	for m in masks_needed:
		var mask: Variant = delta[1 + m]
		if typeof(mask) != TYPE_INT:
			return null
		var bit := 0
		while mask != 0 and bit < DELTA_MASK_BITS:
			if mask & 1:
				var i := m * DELTA_MASK_BITS + bit
				if i >= size or next >= delta.size():
					return null
				var value: Variant = delta[next]
				# A vector's change from the baseline, in steps of its encoding: a Vector3i where the baseline holds a vector. Where it
				# holds nothing (an entry this client wasn't sent), there's nothing to change, so the delta is refused and the entity comes
				# in full; where it holds something else, the Vector3i is the value itself.
				if value is Vector3i and is_same(rebuilt[i], TickStateComponent.MISSING):
					return null
				if value is Vector3i and rebuilt[i] is Vector3:
					var encoding: StringName = encodings[i] if i < encodings.size() else StateEncoding.RAW
					var step := _vector_step(encoding)
					if step <= 0.0:
						return null
					value = StateEncoding.quantize(rebuilt[i] + Vector3(value) * step, StateEncoding.VECTOR3_CM if encoding == StateEncoding.VECTOR3_CM else StateEncoding.VECTOR3_MM)
				# A record section's patch: applied to the baseline's section.
				if typeof(value) == TYPE_ARRAY and (value as Array).size() == 4 and typeof(value[0]) == TYPE_STRING_NAME and value[0] == &"~p":
					if not allow_patches:
						return null # a client's input never holds a record section, so a patch in one is refused
					value = _apply_record_patch(rebuilt[i], value)
					if value == null:
						return null
				rebuilt[i] = value
				next += 1
			mask >>= 1
			bit += 1
	# An if, not a ternary: an Array and null aren't one type.
	if next != delta.size():
		return null
	return rebuilt


## Client: keeps what the server sent for an entity on a tick, to decode later deltas against.
func _keep_baseline(entity_id: int, tick: int, values: Array) -> void:
	var ring: BaselineRing = _baselines.get(entity_id)
	if ring == null:
		ring = BaselineRing.new()
		ring.ticks.resize(BASELINE_RING)
		ring.ticks.fill(-1)
		ring.lists.resize(BASELINE_RING)
		_baselines[entity_id] = ring
	var slot := tick % BASELINE_RING
	ring.ticks[slot] = tick
	ring.lists[slot] = values


func _baseline_at(entity_id: int, tick: int) -> Variant:
	var ring: BaselineRing = _baselines.get(entity_id)
	if ring == null or tick < 0 or ring.ticks[tick % BASELINE_RING] != tick:
		return null
	return ring.lists[tick % BASELINE_RING]


# True if a snapshot's lists for this entity have the sizes its TickStateComponent expects (state, sync, input, custom: item[1] to item[4]). An empty
# list is fine: the server had nothing that tick. Another size means the builds differ (the content hash should have caught it): counted in
# stats.schema_mismatches, warned once per entity type, and the entity is skipped for this snapshot.
func _snapshot_lists_fit(entity: NetworkEntity, item: Array) -> bool:
	var sizes := entity.state.get_list_sizes()
	for i in sizes.size():
		var list: Variant = item[i + 1]
		var size := (list as Array).size() if list is Array else -1
		if size == 0 or size == sizes[i]:
			continue
		stats["schema_mismatches"] += 1
		if not _schema_warned.has(entity.type_name):
			_schema_warned[entity.type_name] = true
			var which: String = ["state", "sync", "input", "custom"][i]
			push_warning("[NetworkSession] entity type '%s': the server sent %d %s values, this machine declares %d. The two builds differ; its snapshots are ignored." % [entity.type_name, size, which, sizes[i]])
		return false
	return true


## Client: compares predictions with the newest snapshot, and if any are wrong, corrects them and resimulates from there.
func _reconcile() -> void:
	if _reconcile_tick < 0 or not reconciliation_enabled:
		_reconcile_tick = -1
		return
	var tick := _reconcile_tick
	_reconcile_tick = -1
	var corrected := false
	var before: Dictionary = {}
	# In entity order, not the order the snapshot listed them: the result never depends on how a packet was put together.
	var reconciled: Array = _reconcile_values.keys()
	reconciled.sort()
	for entity_id: int in reconciled:
		var entity: NetworkEntity = get_entity(entity_id)
		if entity == null:
			continue
		var values: Dictionary = _reconcile_values[entity_id]["state"]
		var custom: Array = _reconcile_values[entity_id]["custom"]
		if entity.role == NetworkEntity.Role.REMOTE_PREDICTED:
			entity.state.hold_input_from(tick, _reconcile_values[entity_id]["input"])
		if entity.state.matches_state(tick, values, custom):
			continue
		if not entity.state.has_state(tick) and tick >= _driver.tick:
			continue # the client has fallen behind the server; the clock check deals with that
		var predicted: Dictionary = entity.state.get_state(tick)
		if predicted.has("position") and values.has("position"):
			var error: float = (predicted["position"] - values["position"]).length()
			stats["corrections"] += 1
			stats["correction_total"] += error
			stats["correction_worst"] = maxf(stats["correction_worst"], error)
		before[entity_id] = entity.get_position_or_null()
		if entity.state.correct_state(tick, values, custom):
			corrected = true
	if corrected:
		_driver.rollback(tick)
	for entity_id: int in before:
		var entity: NetworkEntity = get_entity(entity_id)
		var was: Variant = before[entity_id]
		var now: Variant = entity.get_position_or_null() if entity else null
		if was != null and now != null:
			var jump: Variant = was - now
			stats["jump_total"] += jump.length()
			stats["jump_worst"] = maxf(stats["jump_worst"], jump.length())
			if correction_smoothing_enabled:
				entity.tell_corrected(jump)
	_reconcile_values.clear()


# --- Interpolation -----------------------------------------------------------------------------

## Client: moves the drawing clock on one tick, keeping it a fixed distance behind the newest snapshot, then places every
## remote entity. It runs slightly fast or slow to catch up rather than jumping, so motion stays smooth.
func _move_remote_entities() -> void:
	if _newest_snapshot_tick < 0:
		return
	var target: float = _newest_snapshot_tick - _interpolation_ticks()
	if not interpolation_enabled:
		render_tick = float(_newest_snapshot_tick)
	elif render_tick < 0.0 or absf(render_tick - target) > 30.0:
		render_tick = target
	else:
		render_tick += 1.0 + clampf((target - render_tick) * 0.1, -0.1, 0.1)
	if interpolation_enabled and render_tick > _newest_snapshot_tick:
		stats["interpolation_underruns"] += 1
	for entity: NetworkEntity in get_entities():
		if entity.follows_snapshots():
			entity.follow_server(render_tick, extrapolation_enabled)


## How far behind the newest snapshot to draw. With jitter, snapshots arrive unevenly, so it draws further back to keep having two
## to blend between.
func _interpolation_ticks() -> float:
	var rate: float = _driver.get_tick_rate()
	var base := interpolation_seconds * rate
	if not adaptive_interpolation_enabled:
		return base
	var jitter_ticks := _snapshot_jitter_usec / _tick_usec()
	return clampf(base + 2.0 * jitter_ticks, base, maxf(base, max_interpolation_seconds * rate))


## How unevenly snapshots are arriving, as a slow average of how far each is from when it was expected.
func _note_snapshot_timing(tick: int) -> void:
	var now := Time.get_ticks_usec()
	if _last_snapshot_usec > 0 and tick > _last_snapshot_tick:
		var expected := (tick - _last_snapshot_tick) * _tick_usec()
		_snapshot_jitter_usec = lerpf(_snapshot_jitter_usec, absf((now - _last_snapshot_usec) - expected), 0.05)
	_last_snapshot_usec = now
	_last_snapshot_tick = tick


# --- Time dilation -----------------------------------------------------------------------------

## Client: the server said how early our inputs arrived, at worst, over the last half second and the last 5. Too close over the short one:
## speed up, more the further out. Plenty to spare over the long one: slow down. Else normal speed; late costs inputs, early only a little.
func _update_dilation(margin: int, margin_long: int) -> void:
	_last_feedback_usec = Time.get_ticks_usec()
	if margin == NO_MARGIN:
		# Nothing known about our timing (we aren't sending inputs): normal speed, not the last correction held for ever.
		_input_margin = NO_MARGIN
		set_tick_factor(1.0)
		return
	_input_margin = margin
	stats["margin_total"] += margin
	stats["margin_reports"] += 1
	stats["margin_lowest"] = mini(stats["margin_lowest"], margin)
	if not time_dilation_enabled:
		return
	var error := 0
	if margin < dilation_margin_low_ticks:
		error = margin - dilation_margin_low_ticks
	elif margin_long != NO_MARGIN and margin_long > dilation_margin_high_ticks:
		error = margin_long - dilation_margin_high_ticks
	set_tick_factor(1.0 - clampf(error * dilation_gain, -dilation_max_speedup, dilation_max_slowdown))


## Client: sets how fast its ticks run compared to normal (time dilation), and notes the extremes in stats. NetDebugModule calls it
## too, to go back to normal speed. The server's own pace ([method NetClock.get_pace]) multiplies it, so a client keeps step with a
## server that can't keep real time instead of running ahead of it.
func set_tick_factor(factor: float) -> void:
	_dilation_factor = factor
	_driver.tick_factor = factor * _server_pace
	stats["speed_lowest"] = minf(stats["speed_lowest"], factor)
	stats["speed_highest"] = maxf(stats["speed_highest"], factor)
