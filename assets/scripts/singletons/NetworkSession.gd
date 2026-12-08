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
# REFACTOR: still two jobs that could be helpers like the others (NetRelevancy, the snapshot sender and receiver, NetConnections,
# NetChannels): the clock with time dilation, and a client's inputs with the server's reading of them. See netcode/CHANGELOG.md.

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
## Client: the server's match start or hold changed (a [MatchStarter] or an [OverloadGuard] on the server sent it): [param status] is a
## [enum NetPackets.MatchStatus], [param countdown_left] the seconds left when it's counting down. While the server is held this machine
## doesn't tick; once it runs again, the clock settles again as on joining (and play begins here, after a match start).
signal match_state_received(status: int, countdown_left: float)

## Whether this machine is offline, a server, or a client.
enum Mode { OFFLINE, SERVER, CLIENT }

## The settings the server decides for everyone, so snapshots say what they are.
const SERVER_FEATURES: Array[String] = ["lag_compensation_enabled", "default_predicted"]
## What snapshots say when a client has sent no input lately.
const NO_MARGIN := 32767
## The window of recent input timings the quick check that speeds up looks at, in ticks at 60 a second (half a second). A client sends
## one input packet a tick, so it's as many packets: both are converted to this match's rate ([method TickDriverSingleton.ticks_at_rate]).
const MARGIN_SHORT_WINDOW := 30
## The window the slow check that slows down looks at, in ticks at 60 a second (5 seconds).
const MARGIN_LONG_WINDOW := 300

## Ticks between a client's snapshots: 1 sends every tick (60 a second at 60 ticks, 80 at 80), 2 every other tick, 4 every fourth.
## Counted in ticks and not converted, so a rate of 80 ticks gives 80, 40 or 20 snapshots a second exactly.
@export_range(1, 8, 1) var snapshot_interval_ticks: int = 1
## How far in the past remote entities are drawn. Enough to always have two snapshots to blend between.
@export var interpolation_seconds: float = 0.1
## The most the adaptive version may draw in the past. Also limits how far back a client may claim to see.
@export var max_interpolation_seconds: float = 0.2
## Extra ticks of lead beyond half the round trip, so input still arrives on time when the connection wobbles. In ticks at 60 a second,
## as are the thresholds and margins below; each is converted to the match's rate ([method TickDriverSingleton.ticks_at_rate]).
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
## How fast a margin outside that range is closed, a second: the client runs faster or slower by this fraction for each second its
## inputs arrive too late or too early (1.2: a margin a tick off at 60 a second, 17 ms, changes its speed by 2%). Low enough not to
## overshoot on a late answer. In seconds, so it's the same at any tick rate.
@export var dilation_gain_per_second: float = 1.2
## A client that only draws a pawn gets its ability cues (when each ability started and ends, which step runs) instead of its full
## ability section (cooldowns, charges, buffers, hit lists, which only the owner and predicting clients need): bandwidth R2. Every
## machine must agree (it changes the pawns' state entries, which the handshake compares). Set before pawns are made.
@export var ability_cues_for_followers: bool = true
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
## SceneMultiplayer's framing of send_bytes, kept when a packet goes to ENet directly ([method send_reliable_queued],
## NetSnapshotBuilder.send_kept_builds): its raw-bytes command (NETWORK_COMMAND_RAW) before the bytes, and ENetMultiplayerPeer's
## reliable channel (unreliable is 1).
const RAW_BYTES_COMMAND := 3
const ENET_RELIABLE_CHANNEL := 0
## Server: the longest a client's packed packet may unpack to (its inputs; [method NetConnections.within_limits]), and how many times its
## own size it may unpack to: a short packet claiming a long one is refused before anything is decoded.
const MAX_UNPACKED_FROM_CLIENT := 2048
const MAX_PACK_RATIO := 16
## Where the server builds each client's snapshot (with the C++ library and store; else always here, in GDScript). MAIN_THREAD: one after
## another on the main thread, for debugging. WORKERS: on the job system's worker threads (TickJobs), started after the tick and waited
## for at its end: the same timing, the main thread freed by the parallel speed-up. The packets are the same in both.
enum SnapshotBuildMode { MAIN_THREAD, WORKERS }
@export var snapshot_build_mode: SnapshotBuildMode = SnapshotBuildMode.WORKERS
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
## Server: how long a client with no viewer yet (no camera view sent, no entity of its own) is given to send one before it's told of
## everything, nearest first being unknowable. Meanwhile only its own and always-relevant entities reach it, so a join doesn't build
## pawns it culls a moment later. 0: told of everything at once, as before a view.
@export_range(0.0, 10.0, 0.1, "suffix:s") var view_wait_seconds := 1.0
@export_group("Send rates")
## Server: entities far from a client's viewer are sent to it less often, as Unreal's net update frequency by distance (its
## replication graph buckets by distance the same way). Within [member send_rate_near_distance] every snapshot; from there to
## [member send_rate_far_distance] the interval grows to [member slowest_send_seconds]. The distance is weighted by facing as
## introductions are (in front as it is, to the side twice, behind three times). A client's own entities and ones it predicts go every
## snapshot. The client draws each entity between its own updates, so keep the slowest interval within its interpolation delay
## ([member interpolation_seconds]; past that it extrapolates). The defaults: a far entity every 67 ms (every 4th snapshot at 60 a
## second, 15 a second), inside the 0.1 s delay; one lost update extrapolates it briefly.
@export var send_rate_near_distance := 15.0
## Where the slowest interval is reached, in metres (facing-weighted).
@export var send_rate_far_distance := 40.0
## The longest between an entity's updates to a client, at [member send_rate_far_distance] and beyond, in seconds: as many snapshots as
## fit in it, never more ([method get_slowest_send_interval]: 4 at 60 snapshots a second, 5 at 80, 2 at 30). Below one snapshot's time:
## every entity every snapshot.
@export_range(0.0, 0.25, 0.001, "suffix:s") var slowest_send_seconds := 0.067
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
## The longest an unchanged entity is left out of a client's snapshots, in ticks at 60 a second (converted to the match's rate). Below
## the oldest baseline a delta may use ([constant TickDriverSingleton.BASELINE_WINDOW_TICKS]), or it would come back in full.
@export_range(2, 47, 1) var unchanged_refresh_ticks: int = 24
## After an entity goes to a client in full, its next snapshots send only what changed since that full, without waiting for the
## client to acknowledge it, for up to this many ticks. A new pawn otherwise goes in full (hundreds of bytes) every snapshot until the
## acknowledgement comes back, 2 or 3 times on a good connection. If the full was lost the client can't rebuild those changes, doesn't
## acknowledge them, and once this runs out the entity goes in full again. Set it above the round trip plus a snapshot or two (written
## for 60 ticks a second and converted: 20 is a third of a second). 0: wait for the acknowledgement, as before. Below the baseline window
## ([constant TickDriverSingleton.BASELINE_WINDOW_TICKS]).
@export_range(0, 47, 1) var unacked_full_baseline_ticks: int = 20
## Server: a client that hasn't acknowledged a snapshot yet gets each snapshot's header alone, no entities. One still joining drops
## every snapshot unread until its clock is set, so entities sent in full meanwhile went again and again until its first ACK
## (measured: 3-7 fulls an entity, 70-88% of a joining client's full bytes). It reads and acknowledges an empty one as soon as it
## ticks; then each entity goes in full once, and its changes after that from the full (unacked_full_baseline_ticks). Off: as before.
@export var empty_snapshots_until_ack := true
## An entity new to a client goes as its changes from another entity of the same kind (type, a unit's definition and faction) whose
## state that client has acknowledged, instead of in full: a new pawn is mostly the same as any idle one of its kind (its abilities'
## records, at rest), so this sends its position and little else. If the client can't rebuild it, it goes in full after
## [member unacked_full_baseline_ticks]. Unreal's deltas from an archetype, with a live entity as the archetype.
@export var deltas_from_like_entities: bool = true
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
## Server: the most introductions a tick across all clients, who take turns: many clients joining a crowded game share it, so joining
## stays a small part of every tick (about 40 µs an introduction on the main thread, so ~2 ms at the default) and they wait a little
## longer instead. 0: no limit.
@export_range(0, 1024, 1, "or_greater") var max_introductions_total_per_tick: int = 48
## Client: the most spawns it builds a frame. The server's pace ([member max_introductions_per_tick]) is a tick's; packets arrive in
## bursts (a slow server, a late frame), so a frame could still get dozens. The rest wait for the next frames, its own entities first;
## until one is built, the parts of snapshots that hold it aren't acknowledged, so the server sends its state again. 0: no limit.
@export_range(0, 64, 1, "or_greater") var max_builds_per_frame: int = 4
## On, ENet's own packet throttle runs: when a connection's round trip rises, it drops a share of unreliable packets (snapshots,
## inputs) before sending them. Off (the default), it never does, and the snapshot budget ([member snapshot_bytes_per_second]) is what
## holds sending to what a link carries. The throttle reacts to round-trip spikes, not to loss: a client busy spawning 300 pawns
## answered late, and ENet dropped nearly every snapshot packet to it for about 2 s, which arrived only as more full resends.
@export var enet_throttle: bool = false
## How ENet compresses every packet, on both ends (set before hosting or joining; a server and client that differ can't talk). Off by
## default: snapshots, nearly all the bytes, are packed by the game itself ([method NetPackets.pack_part]) on the job workers, where
## ENet's range coder compressed every datagram at its flush on the main thread (~10 ms a tick at 100 clients and ~540 pawns).
## Packets are packed whenever the C++ library is here, sent as [constant NetPackets.Type.PACKED] where that's smaller (~33% fewer
## bytes): a server's snapshot parts (in the build jobs), a client's inputs. Either end unpacks what it gets, packed or not; without
## the library nothing is packed (the GDScript coder is a backup for unpacking and tests, too slow to pack every part).
@export var packet_compression: PacketCompression = PacketCompression.NONE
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
## The C++ paths when the library is here: snapshots encoded and built (NetCodec, NetSnapshotBuilder), a client's baselines and delta
## rebuilds (ClientSnapshotDecoder) and remote entities placed (RemoteFollower). Off, or with no library for this platform, the GDScript
## twins do it all (NetPackets, NetSnapshotSender's builder, NetDeltas, TickStateComponent.follow_server_at). The bytes and values are
## the same, so machines of either kind can play together. Takes effect at host or join.
@export var use_native_encoding: bool = true
## Server: hosting refuses to start without the C++ library, or with one built for another packet format, instead of falling back to
## GDScript: a dedicated server would run slowly without saying why. Always on in a dedicated-server export (Godot's
## [code]dedicated_server[/code] feature); clients and the editor keep the fallback, with a warning. Not with
## [member use_native_encoding] off, which asks for GDScript on purpose.
@export var require_native_library: bool = false
## The type name a unit spawned from a [PawnDefinition] carries (its entity's [member NetworkEntity.type_name]).
const UNIT_TYPE := "unit"

## Where spawned entities go. Defaults to the current scene.
var world_root: Node = null
## Which address the server listens on. "*" is all of them.
@export var bind_address: String = "*"
## Server: most packets one client may send a second, so a broken or hostile client can't bury the server. Over it, [member max_bytes_per_second]
## or [member max_packet_bytes], packets are dropped and counted in stats (0: no limit). A pawn costs a client about 60 packets and 6 KB a second.
@export_range(0, 100000, 1, "or_greater") var max_packets_per_second: int = 2000
## Server: the most bytes one client may send a second. See [member max_packets_per_second].
@export_range(0, 16777216, 1, "or_greater", "suffix:B") var max_bytes_per_second: int = 256 * 1024
## Server: the largest packet a client may send. See [member max_packets_per_second].
@export_range(0, 16777216, 1, "or_greater", "suffix:B") var max_packet_bytes: int = 64 * 1024
## Something that can hold packets back on their way out and in, or null, which is normal. NetDebugModule fills it with its fake
## network. It has hold_outgoing(peer, bytes, reliable), hold_incoming(peer, bytes), release_due(now_usec) and clear().
var packet_filter: Object = null
## Bytes, packets and more, for diagnostics. A server counts snapshots_sent and snapshot_bytes (one per client per snapshot); a client
## snapshot_bytes_received, snapshot_parts_received and deltas_without_baseline; both the largest packet each way. bytes_sent and
## bytes_received are what the game hands ENet and gets from it; wire_bytes_sent and wire_bytes_received are what ENet really put on
## the wire and took off it (after packet compression, with ENet's own headers and resends), counted every frame, 0 without ENet.
var stats := {"bytes_sent": 0, "bytes_received": 0, "wire_bytes_sent": 0, "wire_bytes_received": 0, "packets_sent": 0, "packets_received": 0, "snapshots_received": 0,
		"corrections": 0, "correction_total": 0.0, "correction_worst": 0.0, "jump_total": 0.0, "jump_worst": 0.0, "resyncs": 0,
		"bad_packets": 0, "packets_over_limit": 0, "rejected_inputs": 0, "snapshots_encoded": 0, "schema_mismatches": 0, "interpolation_underruns": 0, "margin_total": 0, "margin_reports": 0,
		"margin_lowest": NO_MARGIN, "speed_lowest": 1.0, "speed_highest": 1.0, "snapshots_sent": 0, "snapshot_bytes": 0, "snapshot_bytes_received": 0,
		"snapshot_parts_received": 0, "deltas_without_baseline": 0, "largest_packet_sent": 0, "largest_packet_received": 0,
		"entities_left_out": 0, "entities_without_room": 0, "flood_disconnects": 0}
## The stats that only ever count up, which diagnostics turns into rates and averages per frame. Diagnostics' network summary also
## reads several by name (DiagnosticsManager._net_summary), so a rename goes there too.
const COUNTING_STATS: Array[String] = ["bytes_sent", "bytes_received", "wire_bytes_sent", "wire_bytes_received", "snapshots_encoded", "snapshots_sent", "snapshot_bytes", "snapshots_received",
	"snapshot_bytes_received", "corrections", "resyncs", "interpolation_underruns"]
## Client: which tick of the server's remote entities are being drawn at. -1 before the first snapshot.
## Server, while the tick driver profiles: the longest any one tick's sending took (relevancy, introductions and snapshots), in
## microseconds. Diagnostics read it and set it back to 0.
var worst_send_usec := 0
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
## Most snapshot parts a client keeps while its clock settles again after a hold, read once it ticks (see handle_packet): several
## seconds of them, though settling takes about a third of a second.
const MAX_SETTLING_PARTS := 512
## Most inputs one packet may carry. Fixed, because input_redundancy is a setting each machine has its own copy of.
const MAX_INPUTS_PER_PACKET := 16
## Snapshots are split into parts of at most this many bytes of entities, each its own packet, so none goes over ENet's packet size
## (1392 bytes) and the loss of one piece doesn't lose the whole snapshot.
const SNAPSHOT_PART_BYTES := 1100
## The most parts one snapshot to one client may have (the part number is a byte). What doesn't fit waits for the next snapshot.
const MAX_SNAPSHOT_PARTS := 255
## An entity's id with this bit set means its state list is a delta: [ticks back to the baseline, the change masks, the changed
## values]. Ids never get this high.
const DELTA_ID_BIT := NetPackets.DELTA_ID_BIT
## How many state entries each change mask covers. 30 keeps a mask an int of at most 5 bytes, and 1 or 2 when only the first few
## entries changed.
const DELTA_MASK_BITS := NetDeltas.MASK_BITS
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
	var built_count := -1             # while the server is held: how many entities it says it has built (LOADED); -1 none yet
	var last_sent: Dictionary = {}    # entity id -> the snapshot tick it last went to this client in (send rates by distance)
	var full_sent: Dictionary = {}    # entity id -> the snapshot tick it last went to this client in full (unacked_full_baseline_ticks)
	var relevancy_slot := 0           # which tick of relevancy_interval_ticks its relevancy pass falls on (NetRelevancy.update_due)
	var snapshot_slot := 0            # which tick of the snapshot interval its snapshot is built and sent on (snapshot_due)
	# With the kept snapshot builder (NetSnapshotSender.get_kept_builder), baselines, sent_parts, simulates, view_since, left_out,
	# last_sent and full_sent live there instead; known and waiting stay here, and it's told of each change.


## A new client's record. Tests make theirs with this too.
func _new_peer(welcomed: bool) -> PeerRecord:
	var record := PeerRecord.new()
	record.welcomed = welcomed
	record.connected_at = Time.get_ticks_usec()
	record.relevancy_slot = _next_relevancy_slot # clients in turn, so their relevancy passes spread over the interval's ticks
	_next_relevancy_slot += 1
	record.snapshot_slot = _next_snapshot_slot # and their snapshots over the snapshot interval's ticks (snapshot_due)
	_next_snapshot_slot += 1
	return record

## One part of a snapshot on its way to a client: its encoded entities and their ids, so the client's ACK can say which arrived.
class SnapshotPart:
	var bytes := PackedByteArray()
	var ids := PackedInt32Array()
	var chunks: Array[PackedByteArray] = [] # each entity's bytes, for NetPackets.frame_part

## Client: the parts of one snapshot read since the last ACK: how many parts it has, and a bit for each read.
class PartsRead:
	var part_count := 0
	var bits := PackedByteArray()

## Client: what the server sent for one entity over the history window's ticks ([method get_baseline_ring_size]): the tick in each slot
## and its state list.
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
var _next_relevancy_slot := 0        # server: the next client's PeerRecord.relevancy_slot
var _next_snapshot_slot := 0         # server: the next client's PeerRecord.snapshot_slot
var _inbox: Array = []               # [peer, bytes] waiting for the next tick
var _schema_warned := {} # entity types already warned about a schema mismatch, so it's said once each
var _inbox_counts: Dictionary = {}   # peer -> how many of those are theirs
var _codec: Object = null             # NetCodec, or null to use NetPackets
var _cached_hash := 0                # content_hash is costly and a client can ask for it, so it's kept
var _hash_is_cached := false
var _content_hash_parts := {}        # name -> Callable returning a String, in the order added (add_content_hash_part)
var _clock := NetClock.new()
var _clock_ready := false
var _match_status := 0 # server: the match start its clients were last told (NetPackets.MatchStatus); client: the server's
var _match_countdown_end_usec := 0 # server: when the countdown it sent ends, so a client welcomed during it hears what's left
var _server_held := false # client: the server is in a loading phase, so this machine doesn't tick
var _built_sent := -1 # client: the count it last sent in LOADED
var _held_frames := 0 # client and server: frames spent held, for pacing what's done in them
var _has_joined := false # client: joined was sent this session
var _next_ping_usec := 0
## Which entities each client is told of, and when (its known list, relevancy, introductions; a client's view).
var relevancy: NetRelevancy = null
## Client: the spawns waiting to be built, a few a frame.
var spawn_queue: NetSpawnQueue = null
## Server: builds and sends each client's snapshots, and reads their acknowledgements.
var snapshot_sender: NetSnapshotSender = null
## Client: reads snapshots, acknowledges them, reconciles its own entities and places remote ones.
var snapshot_receiver: NetSnapshotReceiver = null
## Server: packet limits, flood disconnects and silent clients; every machine: link statistics.
var connections: NetConnections = null
## World and client message channels.
var channels: NetChannels = null
var _server_pace := 1.0 # client: how fast the server's ticks really go (NetClock.get_pace); part of the driver's tick_factor
var _dilation_factor := 1.0 # client: time dilation's part of the driver's tick_factor (set_tick_factor)
var _tick_rate_before_join := -1 # client: the tick rate before WELCOME set the server's, restored on leaving; -1 when none
var _input_margin := NO_MARGIN         # client: the worst margin the server last reported
var _missed_inputs := 0                # client: how many of its inputs the server has lacked
var _missed_rose_usec := -1            # client: when that count last went up (get_input_redundancy)
var _last_feedback_usec := 0
# Why this game is about to call leave(), when it knows; leave() reports it and clears it.
var _ending_reason := ""
## How often each connection's round trip and packet loss are read from ENet, in microseconds.
const LINK_CHECK_INTERVAL_USEC := 500000


func _init() -> void:
	relevancy = NetRelevancy.new(self)
	spawn_queue = NetSpawnQueue.new(self)
	snapshot_sender = NetSnapshotSender.new(self)
	snapshot_receiver = NetSnapshotReceiver.new(self)
	connections = NetConnections.new(self)
	channels = NetChannels.new(self)
	add_content_hash_part("tags", func() -> String: return str(TagRegistry.content_hash())) # every category's tags, navigation's included
	# The named actions in bit order, so peers agree on what each input bit means even when a build id replaces the file part.
	add_content_hash_part("input_actions", func() -> String: return ",".join(InputActions.get_actions()))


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


func _process(_delta: float) -> void:
	_pump()
	_count_wire_bytes()
	if not spawn_queue.is_empty():
		spawn_queue.build()
	if _mode == Mode.SERVER and _driver and (_driver.waiting_to_begin_play or _driver.is_held()):
		_introduce_while_held()
	elif _mode == Mode.CLIENT and _server_held:
		_report_loaded()


# What ENet put on the wire and took off it since the last count, into stats. ENet's statistics start again from zero when read
# (pop_statistic), so this is their only reader.
func _count_wire_bytes() -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or enet.host == null:
		return
	stats["wire_bytes_sent"] += int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
	stats["wire_bytes_received"] += int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))


# Server, in a loading phase or held: no ticks run, so clients are told of entities a frame at a time instead of a tick at a time,
# and they can build the world while it's built here (or catch up while it's held).
func _introduce_while_held() -> void:
	_held_frames += 1
	if _held_frames % maxi(TickDriver.ticks_at_rate(relevancy_interval_ticks), 1) == 1:
		relevancy.update()
	relevancy.introduce()


# Client, while the server is held: once its queue of spawns is built, it says how many entities it has (LOADED), each time that
# changes, so the server knows it has everything it was told of.
func _report_loaded() -> void:
	_held_frames += 1
	if not spawn_queue.is_empty() or _held_frames % 10 != 0:
		return
	var built := _entities.size()
	if built == _built_sent:
		return
	_built_sent = built
	_send(1, loaded_packet(built), true)


## A client's LOADED: how many entities it has built, while its server is held (the loading barrier, [method peers_loaded]).
static func loaded_packet(built: int) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.LOADED)
	buffer.put_u32(built)
	return buffer.data_array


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
		connections.drop_silent_peers()
	connections.check(now)


# --- Connecting --------------------------------------------------------------------------------

## Adds a table a server and its clients must agree on to [method content_hash], so the handshake refuses a client whose copy differs: a
## game's own item or recipe list, say. [param part] returns the table as a String (a hash of it is fine). Add it on every machine, before
## hosting or joining; adding a name again replaces its part. The base adds "tags" and "input_actions".
func add_content_hash_part(part_name: String, part: Callable) -> void:
	_content_hash_parts[part_name] = part
	_hash_is_cached = false


## Adds a type of entity that can be spawned. Every machine must add the same ones.
func register_type(type_name: String, scene: PackedScene) -> void:
	if not _types.has(type_name):
		_type_order.append(type_name)
	_types[type_name] = scene
	_hash_is_cached = false


## The scene registered for this type name, or null. SpawnManager reads a type's team from it.
func get_type_scene(type_name: String) -> PackedScene:
	return _types.get(type_name)


## Why a server would refuse to host with this codec (null: none usable), or "" if it may: with [member require_native_library] on
## (or in a dedicated-server export), the C++ library must be here and built for this packet format, unless
## [member use_native_encoding] is off on purpose.
func host_refusal(codec: Object) -> String:
	if codec != null or not use_native_encoding or not (require_native_library or OS.has_feature("dedicated_server")):
		return ""
	var why: String = "built for another packet format" if ClassDB.class_exists(&"NetCodec") else "missing"
	return "[NetworkSession] can't host: this server needs the C++ library (native/), and it's %s. Build it for this platform and protocol, or turn off use_native_encoding to run the GDScript paths on purpose." % why


## Starts a server for up to max_clients players (64 by default: room for the 40-50 a match is planned for). Returns OK or an
## error. ENet turns away a client past the limit before the session hears of it.
func host(port: int, max_clients: int = 64) -> Error:
	if _driver == null:
		return ERR_UNAVAILABLE # no tick driver, so nothing could run
	leave()
	content_hash() # it reads files, so now rather than as a hitch when the first client arrives
	_codec = _make_codec(NetPackets.PROTOCOL_VERSION)
	var refusal := host_refusal(_codec)
	if refusal != "":
		push_error(refusal)
		return ERR_UNAVAILABLE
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
	connections.links[1] = connections.new_link() # the server's connection, from the moment of trying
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
			connection_ended.emit(1, reason, connections._link_details(1))
		else:
			connection_ended.emit(0, reason, {})
	_ending_reason = ""
	connections.links.clear()
	for entity_id: int in _entities.keys():
		_remove_entity(entity_id)
	_entities.clear()
	_entity_list_dirty = true
	_peers.clear()
	_inbox.clear()
	_inbox_counts.clear()
	channels.world_inbox.clear() # world messages from the last session mustn't reach the next one
	snapshot_receiver.reconcile_values.clear()
	spawn_queue.clear()
	snapshot_sender.clear()
	_schema_warned.clear() # a new session warns afresh
	snapshot_receiver.reconcile_tick = -1
	_clock.reset()
	_server_pace = 1.0 # a new connection starts at the server's tick rate
	_dilation_factor = 1.0
	if _tick_rate_before_join >= 0 and _driver:
		_driver.tick_rate = _tick_rate_before_join # the server's rate was for its match; offline and the next host run at our own
	_tick_rate_before_join = -1
	_clock_ready = false
	_match_status = NetPackets.MatchStatus.BEGUN
	_built_sent = -1
	_held_frames = 0
	_has_joined = false
	if _server_held and _driver and _driver.waiting_to_begin_play:
		_driver.begin_play() # a client held by its server goes back to playing on its own
	_server_held = false
	snapshot_receiver.newest_snapshot_tick = -1
	server_load_percent = -1
	server_load_step = -1
	snapshot_receiver.parts_got.clear()
	snapshot_receiver.acks_to_send.clear()
	snapshot_receiver.newest_read_tick = -1
	snapshot_receiver.clear_baselines()
	snapshot_receiver.kinds.clear()
	snapshot_receiver.layouts.clear()
	render_tick = -1.0
	_next_entity_id = 1
	if packet_filter:
		packet_filter.clear()
	_input_margin = NO_MARGIN
	_missed_inputs = 0
	_last_feedback_usec = 0
	snapshot_receiver.last_snapshot_usec = 0
	snapshot_receiver.last_snapshot_tick = -1
	snapshot_receiver.snapshot_jitter_usec = 0.0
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
	return PackedStringArray(["snapshot_interval_ticks", "delta_snapshots_enabled"])


## Client: the tick of the newest snapshot that has arrived, -1 before any. How fast it climbs is how fast the server is really
## ticking, which the samples' status line shows.
func get_newest_snapshot_tick() -> int:
	return snapshot_receiver.newest_snapshot_tick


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
## packet format, the tables added with [method add_content_hash_part] (tag sets and input actions, and a game's own), engine build, physics
## settings, entity schemas, and the game's files (or [constant BUILD_ID_SETTING] if set).
func content_hash() -> int:
	if _hash_is_cached:
		return _cached_hash
	var parts := PackedStringArray()
	parts.append(str(NetPackets.PROTOCOL_VERSION))
	for part_name: String in _content_hash_parts: # in the order added, the same on every machine
		parts.append(part_name + "=" + str((_content_hash_parts[part_name] as Callable).call()))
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
		# Each client is told of it in its turn (NetRelevancy.introduce, after this tick), not all at once.
		for peer: int in _peers:
			var info: PeerRecord = _peers[peer]
			if info.welcomed and relevancy.relevant_to(peer, info, entity, false):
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
			if info.welcomed and relevancy.relevant_to(peer, info, entity, false):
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
	var knowing: Array[int] = relevancy.peers_knowing(entity_id) # before it's forgotten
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
		for peer in relevancy.peers_knowing(entity_id): # the others are sent the new owner with its spawn
			_send(peer, buffer.data_array, true)
		# A new owner not told of it yet hears of it at the next introduction, not after the next relevancy pass (its own come first).
		var info: PeerRecord = _peers.get(new_owner)
		if info and info.welcomed and not info.known.has(entity_id):
			info.waiting[entity_id] = true


func _apply_owner(entity: NetworkEntity, new_owner: int) -> void:
	var local := new_owner == get_local_peer() and new_owner != 0
	entity.change_owner(new_owner, local, _role_for(entity, local))
	snapshot_sender.mark_dirty(entity)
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
		spawn_queue.set_owner(entity_id, new_owner) # built with it, if it's still waiting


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
		var instancing := PerfScopes.begin_detailed()
		root = definition.spawn_scene().instantiate()
		PerfScopes.end(&"netcode.spawn.unit.build.instantiate", instancing)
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
	entity.kind = kind_of(type_name, PawnDefinition.uid_of(definition) if definition else 0, PawnDefinition.uid_of(faction) if faction else 0)
	if entity.state and _mode == Mode.CLIENT:
		snapshot_receiver.layouts[entity.kind] = entity.state.get_state_encodings()
	if entity.state:
		entity.state.follows_during_rollback = follow_during_rollback
	if at != null and "position" in root:
		root.position = at
	var parent: Node = world_root if is_instance_valid(world_root) else get_tree().current_scene
	_entities[entity_id] = entity
	_entity_list_dirty = true
	snapshot_sender.mark_dirty(entity) # registered with the kept snapshot builder at the next snapshot
	# However it goes, even if the game frees it directly, it stops being listed.
	root.tree_exited.connect(_forget_entity.bind(entity_id), CONNECT_ONE_SHOT)
	# Units apart from other types (projectiles are many and cheap), so a unit's cost reads on its own.
	PerfScopes.end(&"netcode.spawn.unit.build" if definition else &"netcode.spawn.build", started)
	started = PerfScopes.begin()
	parent.add_child(root)
	var telling := PerfScopes.begin_detailed()
	entity_spawned.emit(entity)
	PerfScopes.end(&"netcode.spawn.unit.enter_tree.signal" if definition else &"netcode.spawn.enter_tree.signal", telling)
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
	snapshot_sender.mark_all_dirty() # default_predicted is part of each entity's registration


func _forget_entity(entity_id: int) -> void:
	var leaving: NetworkEntity = _entities.get(entity_id, null)
	if is_instance_valid(leaving):
		snapshot_receiver.forget_follower(leaving)
	_entities.erase(entity_id)
	snapshot_receiver.forget_baselines(entity_id) # and its kind, a history window later
	snapshot_sender.forget(entity_id)
	for info: PeerRecord in _peers.values(): # server: and each client's baseline for it
		info.baselines.erase(entity_id)
		info.simulates.erase(entity_id)
		info.view_since.erase(entity_id)
		info.known.erase(entity_id)
		info.waiting.erase(entity_id)
		info.full_sent.erase(entity_id)
		info.last_sent.erase(entity_id) # ids aren't reused, so it would never be read again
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


## Server: one client's snapshot parts, sent unreliably, the counts added up once ([method _send] for each, as it adds them, with a
## [member packet_filter]).
func send_snapshot_parts(peer: int, packets: Array, packed: Array = []) -> void:
	if packed.size() == packets.size() and not packed.is_empty(): # packed in the build jobs already (empty where it didn't shrink)
		var chosen: Array = []
		for i in packets.size():
			chosen.append(packed[i] if not (packed[i] as PackedByteArray).is_empty() else packets[i])
		packets = chosen
	elif _codec != null:
		packets = packets.map(_packed_or_raw)
	if packet_filter:
		for packet: PackedByteArray in packets:
			_send(peer, packet, false)
		return
	var bytes := 0
	var largest := 0
	for packet: PackedByteArray in packets:
		bytes += packet.size()
		largest = maxi(largest, packet.size())
	stats["bytes_sent"] += bytes
	stats["packets_sent"] += packets.size()
	stats["largest_packet_sent"] = maxi(stats["largest_packet_sent"], largest)
	if not is_connected_to_session() or not _peers.has(peer) or (_peers[peer] as PeerRecord).dropping:
		return
	var scene_multiplayer := multiplayer as SceneMultiplayer
	for packet: PackedByteArray in packets:
		scene_multiplayer.send_bytes(packet, peer, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE)


# A part as it goes: packed when the C++ library is here and that's smaller.
func _packed_or_raw(packet: PackedByteArray) -> PackedByteArray:
	if _codec == null:
		return packet
	var packed := NetPackets.pack_part(packet)
	return packed if not packed.is_empty() else packet


## Server: a client's ENet connection (an ENetPacketPeer), or null when the session doesn't run on ENet or the client isn't there.
func enet_peer_of(peer: int) -> Object:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or _mode != Mode.SERVER or not _peers.has(peer):
		return null
	return enet.get_peer(peer)


## Server: a reliable packet queued straight to the client's ENet connection, framed as send_bytes frames it (its raw-bytes command
## byte, ENet's reliable channel), without send_bytes's flush after each: call [method flush_sends] after a batch. Returns false when
## it went the usual way instead ([method _send]: a [member packet_filter], no ENet) or nowhere (the client is gone or dropping).
func send_reliable_queued(peer: int, bytes: PackedByteArray) -> bool:
	var enet_peer: ENetPacketPeer = enet_peer_of(peer) if packet_filter == null else null
	if enet_peer == null or (_peers[peer] as PeerRecord).dropping:
		_send(peer, bytes, true)
		return false
	stats["bytes_sent"] += bytes.size()
	stats["packets_sent"] += 1
	stats["largest_packet_sent"] = maxi(stats["largest_packet_sent"], bytes.size())
	var framed := PackedByteArray([RAW_BYTES_COMMAND])
	framed.append_array(bytes)
	enet_peer.send(ENET_RELIABLE_CHANNEL, framed, ENetPacketPeer.FLAG_RELIABLE)
	return true


## Hands everything queued in ENet to the network now. The kept snapshot builder queues a tick's snapshots without the flush that
## send_bytes does after every packet ([method NetSnapshotSender.link_peer]), and this sends them once they're all queued.
func flush_sends() -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet and enet.host:
		enet.host.flush()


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
	if connections.links.has(peer):
		(connections.links[peer] as NetConnections.LinkRecord).heard_usec = Time.get_ticks_usec()
	if bytes.is_empty():
		stats["bad_packets"] += 1
		return
	# Before anything else, so what's over the limit costs next to nothing.
	if _mode == Mode.SERVER and not connections.within_limits(peer, bytes):
		stats["packets_over_limit"] += 1
		return
	if packet_filter == null or not packet_filter.hold_incoming(peer, bytes):
		handle_packet(peer, bytes, true)


## Acts on one arrived packet, after [member packet_filter]. NetDebugModule hands it to its fake network to deliver what it held back.
func handle_packet(peer: int, bytes: PackedByteArray, _reliable: bool) -> void:
	if bytes[0] == NetPackets.Type.PACKED: # unpacked here, then handled as the packet inside (a snapshot part, an input)
		bytes = NetPackets.unpack_part(bytes)
		if bytes.is_empty():
			stats["bad_packets"] += 1
			return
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
			channels.on_world_message(peer, bytes)
		NetPackets.Type.OWNER_CHANGED:
			_on_owner_changed(peer, bytes)
		NetPackets.Type.CLIENT_MESSAGE:
			channels.on_client_message(peer, bytes)
		NetPackets.Type.ACK:
			snapshot_sender.on_ack(peer, bytes)
		NetPackets.Type.VIEW:
			relevancy.on_view(peer, bytes)
		NetPackets.Type.MATCH_STATE:
			_on_match_state(peer, bytes)
		NetPackets.Type.LOADED:
			_on_loaded(peer, bytes)
		NetPackets.Type.INPUT, NetPackets.Type.SNAPSHOT:
			var from_peer: int = _inbox_counts.get(peer, 0)
			if not _driver.active:
				# A client that has joined is settling its clock again after a hold: it keeps them, read once it ticks. Its server, which
				# had its ACKs, sends changes from fulls among them (unacked_full_baseline_ticks); dropped, 10-300 deltas a client couldn't
				# be rebuilt after a one-second hold of a 50-client server. Before joining it drops them: it has no tick to put them on,
				# and the server sends nothing from an unacknowledged full until its first ACK.
				if _mode == Mode.CLIENT and _has_joined and _inbox.size() < MAX_SETTLING_PARTS:
					_inbox.append([peer, bytes])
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
		connections.links[peer] = connections.new_link()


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
	if _mode == Mode.SERVER and connections.links.has(peer):
		var given: String = (connections.links[peer] as NetConnections.LinkRecord).reason
		connection_ended.emit(peer, given if given != "" else "the client closed the connection or stopped answering", connections._link_details(peer))
		connections.links.erase(peer)
	if _mode != Mode.SERVER or not _peers.has(peer):
		return
	var welcomed: bool = _peers[peer].welcomed
	_peers.erase(peer)
	snapshot_sender.forget_peer(peer)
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
	_send(1, hello_packet(content_hash()), true)


## A client's HELLO: this build's protocol and its [method content_hash], which the server checks before it welcomes it.
static func hello_packet(build_hash: int) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.HELLO)
	buffer.put_u32(NetPackets.PROTOCOL_VERSION)
	buffer.put_64(build_hash)
	return buffer.data_array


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
	snapshot_sender.link_peer(peer) # its snapshots go to ENet from the kept builder
	var welcome := NetPackets.new_buffer()
	welcome.put_u8(NetPackets.Type.WELCOME)
	welcome.put_u16(_driver.get_tick_rate())
	_send(peer, welcome.data_array, true)
	# Every entity there is waits its turn (NetRelevancy.introduce): a crowded game arrives over several frames, its own entities first.
	relevancy.update_peer(peer, _peers[peer], relevancy.get_distance())
	channels.send_world_catch_up(peer)
	if _match_status != NetPackets.MatchStatus.BEGUN: # it joined during a match start, so it waits with the others
		_send(peer, _match_state_packet(), true)
	player_connected.emit(peer)


func _on_welcome(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 3:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	if _tick_rate_before_join < 0:
		_tick_rate_before_join = _driver.tick_rate
	_driver.tick_rate = buffer.get_u16() # the store's history follows it (TickDriver)
	snapshot_receiver.refresh_history_window() # and the baseline rings
	_clock.reset()
	_server_pace = 1.0 # a new connection starts at the server's tick rate
	_dilation_factor = 1.0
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


# --- Clock -------------------------------------------------------------------------------------

func _tick_usec() -> float:
	return 1000000.0 / _driver.get_tick_rate()


func _ping_if_due() -> void:
	var now := Time.get_ticks_usec()
	if now < _next_ping_usec:
		return
	_next_ping_usec = now + int((PING_INTERVAL if _clock_ready else PING_INTERVAL_STARTING) * 1000000.0)
	_send(1, ping_packet(now), false)


## A client's PING, stamped with when it went (microseconds); the server's PONG sends the stamp back with its tick.
static func ping_packet(sent_usec: int) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.PING)
	buffer.put_u64(sent_usec)
	return buffer.data_array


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
	if not _clock_ready and not _server_held:
		if _clock.get_sample_count() >= SAMPLES_BEFORE_TICKING:
			_clock_ready = true
			_driver.set_tick(_target_tick(now))
			_driver.active = true
			if _driver.waiting_to_begin_play:
				_driver.begin_play() # the server's match start is over: play begins here too
			if not _has_joined: # once a session: settling again after a match start isn't joining again
				_has_joined = true
				joined.emit()


## Client: a new snapshot's tick arrived ([NetSnapshotReceiver]): it measures the server's pace ([method NetClock.add_snapshot_tick]),
## which this machine's tick speed follows.
func note_snapshot_tick(tick: int) -> void:
	_clock.add_snapshot_tick(tick, Time.get_ticks_usec())
	_follow_server_pace()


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
	var too_far: bool = absi(behind) > _driver.ticks_at_rate(resync_threshold_ticks)
	if time_dilation_enabled:
		too_far = behind > _driver.ticks_at_rate(resync_behind_with_dilation_ticks) or behind < -_driver.ticks_at_rate(resync_threshold_with_dilation_ticks)
	if too_far:
		stats["resyncs"] += 1
		_driver.set_tick(target)


func _target_tick(now_usec: int) -> int:
	# With dilation on, from the fastest recent ping, so a jump during a spike doesn't land on an inflated lead
	# that takes a long time to give back. If that's too little, dilation adds more.
	return roundi(_clock.estimate_server_tick(now_usec, _tick_usec())) + _clock.get_lead_ticks(_tick_usec(), _driver.ticks_at_rate(lead_margin_ticks), time_dilation_enabled)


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
	if not spawn_queue.add([entity_id, type_name, owner_peer, null if is_same(at, TickStateComponent.MISSING) else at, definition, faction]):
		stats["bad_packets"] += 1 # told of twice
		return
	snapshot_receiver.kinds[entity_id] = kind_of(type_name, definition_uid, faction_uid)


## An entity's kind ([member NetworkEntity.kind]) from its type and a unit's definition and faction UIDs (0: none). The same on every
## machine of one build, so a client knows an entity's kind from its spawn, before it's built.
static func kind_of(type_name: String, definition_uid: int, faction_uid: int) -> int:
	return hash([type_name, definition_uid, faction_uid]) | 1


func _on_despawn(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 5:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var entity_id := buffer.get_u32()
	if spawn_queue.remove(entity_id):
		snapshot_receiver.forget_baselines(entity_id) # kept from snapshots while it waited
		return # never built: nothing to remove
	_remove_entity(entity_id)


# --- World messages ----------------------------------------------------------------------------
# For changes to the world that aren't entities (terrain edits). The server sends reliably and in order, and each client gets them at the
# start of a tick. A channel's name is the same on every machine; one nobody registered is ignored.

# --- Client messages ---------------------------------------------------------------------------
# The other direction: a client asks the server for something, so the session needn't know what. Reliable and in order, handled as they
# arrive. A client can send anything, so whatever receives these has to check it.

# --- Once per tick -----------------------------------------------------------------------------

func _on_before_tick(_dt: float, tick: int) -> void:
	if _mode == Mode.OFFLINE:
		return
	var profiling: bool = _driver.profile_enabled
	var mark := Time.get_ticks_usec() if profiling else 0
	channels.deliver_world_messages() # first, so a snapshot after it is read in the world it describes
	var waiting := _inbox
	_inbox = []
	_inbox_counts.clear()
	for item: Array in waiting:
		var bytes: PackedByteArray = item[1]
		if int(bytes[0]) == NetPackets.Type.INPUT:
			_on_input(item[0], bytes, tick)
		else:
			snapshot_receiver.on_snapshot(item[0], bytes)
	if profiling:
		mark = _profile_part(&"flush", mark)
	if _mode == Mode.CLIENT:
		snapshot_receiver.reconcile()
		if profiling:
			mark = _profile_part(&"reconcile", mark)
		snapshot_receiver.move_remote_entities()
		if profiling:
			_profile_part(&"remote", mark)


func _on_after_tick(_dt: float, tick: int) -> void:
	var profiling: bool = _driver.profile_enabled
	var mark := Time.get_ticks_usec() if profiling else 0
	if _mode == Mode.CLIENT:
		_send_inputs(tick)
		if tick % maxi(TickDriver.ticks_at_rate(view_interval_ticks), 1) == 0:
			relevancy.send_view()
		# Which snapshot parts it read, in an ACK of their own, whether or not it controls anything: a spectating client sends no
		# inputs, but still acknowledges what it read.
		snapshot_receiver.send_acks()
		if profiling:
			_profile_part(&"send_inputs", mark)
	elif _mode == Mode.SERVER:
		# send_snapshots is the whole of it; the send.* parts split it (NetSnapshotSender.send adds its own).
		var part_mark := mark
		relevancy.update_due(tick) # each client every relevancy_interval_ticks, a slice of them each tick
		if profiling:
			part_mark = _profile_part(&"send.relevancy", part_mark)
		relevancy.introduce()
		if profiling:
			_profile_part(&"send.introduce", part_mark)
		snapshot_sender.send(tick) # every tick, for the clients whose turn it is (snapshot_due)
		if profiling:
			var sending := _profile_part(&"send_snapshots", mark) - mark
			# The worst tick's sending, as well as the sum: spikes (a relevancy pass, a burst of introductions) matter as much.
			worst_send_usec = maxi(worst_send_usec, sending)


## Adds the time since mark to one network part of a tick, in the driver's timing record. Returns now, the next part's mark.
func _profile_part(part: StringName, mark: int) -> int:
	var now := Time.get_ticks_usec()
	_driver.profile[part] = int(_driver.profile.get(part, 0)) + now - mark
	return now


## Ticks between a client's snapshots ([member snapshot_interval_ticks]).
func get_snapshot_interval() -> int:
	return maxi(1, snapshot_interval_ticks)


## Snapshots a second to each client, at this tick rate.
func get_snapshot_rate() -> float:
	return float(_driver.get_tick_rate() if _driver else TickDriverSingleton.REFERENCE_RATE) / get_snapshot_interval()


## The most snapshots between an entity's updates to a client ([member slowest_send_seconds]): as many as fit in that time, at least 1.
func get_slowest_send_interval() -> int:
	return maxi(1, floori(slowest_send_seconds * get_snapshot_rate() + 0.0001))


## The oldest baseline a delta may use, in ticks at this rate ([method TickDriverSingleton.get_baseline_age]). A client that hasn't
## acknowledged anything this recent gets everything in full.
func get_baseline_age() -> int:
	return _driver.get_baseline_age() if _driver else TickDriverSingleton.BASELINE_WINDOW_TICKS


## How many ticks of received state a client keeps per entity, for decoding deltas: the history window at this rate.
func get_baseline_ring_size() -> int:
	return _driver.get_history_ticks() if _driver else nearest_po2(TickDriverSingleton.BASELINE_WINDOW_TICKS + TickDriverSingleton.HISTORY_MARGIN_TICKS)


## [member unchanged_refresh_ticks] at this tick rate.
func get_unchanged_refresh() -> int:
	return _driver.ticks_at_rate(unchanged_refresh_ticks) if _driver else unchanged_refresh_ticks


## [member unacked_full_baseline_ticks] at this tick rate.
func get_unacked_full_window() -> int:
	return _driver.ticks_at_rate(unacked_full_baseline_ticks) if _driver else unacked_full_baseline_ticks


## Server: true if this client gets a snapshot this tick: every snapshot interval of ticks, on the tick of the interval its slot gives,
## so the clients' snapshots spread evenly over the interval's ticks (staggered: with fewer snapshots than ticks, the ticks that sent
## all of them were ~3 ms longer than those that didn't at 50 clients). Each still gets the tick it's sent on.
func snapshot_due(info: PeerRecord, tick: int) -> bool:
	var interval := get_snapshot_interval()
	if interval <= 1:
		return true
	return info.snapshot_slot % interval == tick % interval


# --- Inputs ------------------------------------------------------------------------------------

## Client: sends this tick's input for each entity it controls, plus a few past ones in case some were lost.
func _send_inputs(tick: int) -> void:
	for entity: NetworkEntity in get_entities():
		if not entity.is_local or entity.state == null:
			continue
		var inputs: Array = []
		for t in range(tick, tick - mini(get_input_redundancy(), MAX_INPUTS_PER_PACKET), -1):
			var values := entity.state.get_input_values(t)
			if values.is_empty():
				break
			inputs.append(values)
		# The newest snapshot this client has read any of, for lag compensation (how far back it can be seeing). Delta baselines come
		# from ACK packets. -1 if none yet.
		_send(1, _packed_or_raw(input_packet(entity.entity_id, tick, snapshot_receiver.newest_read_tick, inputs, entity.state.get_input_encodings())), false)


## A client's INPUT for one entity: inputs holds its input lists newest first (tick, tick - 1, ...), at most
## [constant MAX_INPUTS_PER_PACKET], with their encodings; newest_read is the newest snapshot tick it has read (-1: none), for lag
## compensation. The newest goes whole, then each older one as its changes from the one after it: held inputs repeat, so a repeat
## costs a few bytes.
static func input_packet(entity_id: int, tick: int, newest_read: int, inputs: Array, encodings: Array) -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.INPUT)
	buffer.put_u32(entity_id)
	buffer.put_u32(tick)
	buffer.put_32(newest_read)
	buffer.put_u8(inputs.size())
	if inputs.is_empty():
		return buffer.data_array
	var newer: Array = inputs[0]
	NetPackets.write_list(buffer, newer, encodings)
	for i in range(1, inputs.size()):
		var older: Array = inputs[i]
		var changes: Array = NetDeltas.delta_state_lists(older, newer, encodings, 0)
		if changes.is_empty():
			changes = [[], []] # can't be put as changes: an empty list, which the server refuses, ends the packet's inputs there
		NetPackets.write_list(buffer, changes[0], changes[1])
		newer = older
	return buffer.data_array


## Client: how many inputs each packet carries now: [member input_redundancy_on_loss] while the server reported a missed input in the
## last [member loss_redundancy_seconds], else [member input_redundancy].
func get_input_redundancy() -> int:
	if _missed_rose_usec >= 0 and Time.get_ticks_usec() - _missed_rose_usec < int(loss_redundancy_seconds * 1000000.0):
		return maxi(input_redundancy, input_redundancy_on_loss)
	return input_redundancy


## Server: stores a client's inputs for the ticks they belong to. Only the owner may send them, and they're cleaned first.
func _on_input(peer: int, bytes: PackedByteArray, tick: int) -> void:
	if not _peers.has(peer):
		return # its last packets, still waiting here when it left
	if _mode != Mode.SERVER or not _peers[peer].welcomed:
		stats["bad_packets"] += 1
		return
	if bytes.size() < 14: # type, entity id, newest tick, acknowledged snapshot, count
		stats["bad_packets"] += 1
		return
	var entity_id := bytes.decode_u32(1)
	var newest := bytes.decode_u32(5)
	var acknowledged := bytes.decode_s32(9)
	var count := bytes[13]
	# The lists after the header: read by the C++ codec when it's there (NetCodec.read_list, the twin of NetPackets.read_list), else here.
	var buffer: StreamPeerBuffer = null
	if _codec:
		_codec.begin_read(bytes.slice(14))
	else:
		buffer = NetPackets.reader(bytes)
		buffer.seek(14)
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
		var values: Variant = _codec.read_list() if _codec else NetPackets.read_list(buffer)
		# After the first, each is the changes from the one before it in the packet (a newer tick).
		if i > 0 and values is Array and not (values as Array).is_empty():
			values = NetDeltas.apply_changes(lists[i - 1], values, encodings, false)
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


## Server: how early this input packet arrived, for time dilation. Only packets with something new count (a duplicate isn't late input).
## What a client acknowledges only moves forward, and a client can't have seen the future.
func _note_input_timing(peer: int, newest: int, acknowledged: int, tick: int) -> void:
	var info: PeerRecord = _peers[peer]
	if newest > int(info.newest_input):
		info.newest_input = newest
		var margins: Array = info.margins
		margins.append(clampi(newest - tick, -30000, 30000))
		if margins.size() > _driver.ticks_at_rate(MARGIN_LONG_WINDOW):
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


# --- Relevancy ---------------------------------------------------------------------------------


## The distance entities are relevant within, in metres ([member relevancy_distance]); 0 when everything is.
func get_relevancy_distance() -> float:
	return relevancy.get_distance()


## Client: how many spawns are waiting to be built ([member max_builds_per_frame]).
func get_queued_spawn_count() -> int:
	return spawn_queue.size()


# --- Match start (the loading barrier) ----------------------------------------------------------

## Server: tells every client where the match start is, or that play is held (a [MatchStarter] or an [OverloadGuard] calls it on each
## change), and any client welcomed later while it isn't [constant NetPackets.MatchStatus.BEGUN]. [param status]: a [enum NetPackets.MatchStatus]; [param countdown_left]:
## seconds, when counting down.
func send_match_state(status: int, countdown_left: float = 0.0) -> void:
	if _mode != Mode.SERVER:
		return
	if _match_status == NetPackets.MatchStatus.BEGUN and status != NetPackets.MatchStatus.BEGUN:
		for peer: int in _peers: # a new hold: each client says afresh what it has built
			_peers[peer].built_count = -1
	_match_status = status
	_match_countdown_end_usec = Time.get_ticks_usec() + int(maxf(countdown_left, 0.0) * 1000000.0)
	_held_frames = 0
	var packet := _match_state_packet()
	for peer: int in _peers:
		if _peers[peer].welcomed and not _peers[peer].dropping:
			_send(peer, packet, true)


## Server: true when every client past the handshake has been told of every entity it should know of and says it has built them all
## (LOADED): the loading barrier. True with no clients.
func peers_loaded() -> bool:
	return get_loading_peers().is_empty()


## Server: the clients still loading (see [method peers_loaded]).
func get_loading_peers() -> Array[int]:
	var loading: Array[int] = []
	for peer: int in _peers:
		var info: PeerRecord = _peers[peer]
		if info.welcomed and not info.dropping and (not info.waiting.is_empty() or info.built_count < info.known.size()):
			loading.append(peer)
	return loading


## Client: true while its server is in a loading phase, so this machine doesn't tick.
func is_server_held() -> bool:
	return _server_held


func _match_state_packet() -> PackedByteArray:
	var buffer := NetPackets.new_buffer()
	buffer.put_u8(NetPackets.Type.MATCH_STATE)
	buffer.put_u8(_match_status)
	var left_msec := maxi(0, (_match_countdown_end_usec - Time.get_ticks_usec()) / 1000) if _match_status == NetPackets.MatchStatus.COUNTDOWN else 0
	buffer.put_u16(mini(left_msec, 65535))
	return buffer.data_array


# Client: the server is held (loading, counting down): stop ticking, and wait for begin play. Begun: the clock settles again from fresh
# pings, as on joining (the samples taken while it was held say nothing about its pace), and _on_pong begins play when it's ready.
func _on_match_state(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.CLIENT or peer != 1 or bytes.size() < 4:
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	var status := buffer.get_u8()
	var left := buffer.get_u16() / 1000.0
	_match_status = status
	if status != NetPackets.MatchStatus.BEGUN:
		if not _server_held:
			_server_held = true
			_built_sent = -1
			_held_frames = 0
			_clock_ready = false
			_driver.active = false
		# A match start waits to begin play; a hold in play (busy, waiting for players) only stops the ticks.
		if (status == NetPackets.MatchStatus.LOADING or status == NetPackets.MatchStatus.COUNTDOWN) and not _driver.waiting_to_begin_play:
			_driver.wait_to_begin_play()
	elif _server_held:
		_server_held = false
		_clock.reset()
		_next_ping_usec = 0
	match_state_received.emit(status, left)


# Server: a client held with it says how many entities it has built.
func _on_loaded(peer: int, bytes: PackedByteArray) -> void:
	if _mode != Mode.SERVER or bytes.size() < 5 or not _peers.has(peer):
		stats["bad_packets"] += 1
		return
	var buffer := NetPackets.reader(bytes)
	buffer.get_u8()
	_peers[peer].built_count = buffer.get_u32()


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


# --- Interpolation -----------------------------------------------------------------------------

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
	var low: int = _driver.ticks_at_rate(dilation_margin_low_ticks)
	var high: int = _driver.ticks_at_rate(dilation_margin_high_ticks)
	if margin < low:
		error = margin - low
	elif margin_long != NO_MARGIN and margin_long > high:
		error = margin_long - high
	# The error in seconds times the gain a second: the same correction at any tick rate.
	var error_seconds: float = float(error) / _driver.get_tick_rate()
	set_tick_factor(1.0 - clampf(error_seconds * dilation_gain_per_second, -dilation_max_speedup, dilation_max_slowdown))


## Client: sets how fast its ticks run compared to normal (time dilation), and notes the extremes in stats. NetDebugModule calls it
## too, to go back to normal speed. The server's own pace ([method NetClock.get_pace]) multiplies it, so a client keeps step with a
## server that can't keep real time instead of running ahead of it.
func set_tick_factor(factor: float) -> void:
	_dilation_factor = factor
	_driver.tick_factor = factor * _server_pace
	stats["speed_lowest"] = minf(stats["speed_lowest"], factor)
	stats["speed_highest"] = maxf(stats["speed_highest"], factor)


# --- Calls other systems make, kept here (each forwards to the helper that does the work) ---------------------------------------


## Each connection's last known numbers, peer -> {"seconds_connected", "seconds_since_heard", "rtt_ms",
## "loss_percent"}. On a client the one connection is peer 1, the server. Diagnostics shows these in its summaries.
func get_link_stats() -> Dictionary:
	return connections.get_stats()


## Sets up a channel. receive(bytes) runs on clients. catch_up() runs on the server when a client joins, and returns the bytes
## to send it, or empty for nothing.
func register_world_channel(channel: String, receive: Callable, catch_up: Callable = Callable()) -> void:
	channels.register_world_channel(channel, receive, catch_up)


## Removes a channel set up with [method register_world_channel].
func unregister_world_channel(channel: String) -> void:
	channels.unregister_world_channel(channel)


## Server: sends bytes to every client on a channel. Does nothing anywhere else.
func send_world_message(channel: String, bytes: PackedByteArray) -> void:
	channels.send_world_message(channel, bytes)


## Sets up a channel. receive(peer, bytes) runs on the server.
func register_client_channel(channel: String, receive: Callable) -> void:
	channels.register_client_channel(channel, receive)


## Removes a channel set up with [method register_client_channel].
func unregister_client_channel(channel: String) -> void:
	channels.unregister_client_channel(channel)


## Client: sends bytes to the server on a channel. Does nothing anywhere else.
func send_to_server(channel: String, bytes: PackedByteArray) -> void:
	channels.send_to_server(channel, bytes)
