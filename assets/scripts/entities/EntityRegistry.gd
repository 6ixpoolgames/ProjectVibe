# Written by Claude (claude-opus-5-5), 2026-11-29. History: entities/CHANGELOG.md.
## One join point for every entity: a pawn, a projectile, anything that matters to gameplay joins here once as it enters the tree and
## leaves once as it exits, and the services that care hear about it in a fixed order.
##
## A static class with no autoload, like [EntityNumber]: every entity uses it, whichever game modules run. The entity table
## ([SharedEntityTable]) is told first; then each subscriber, by priority (lower first, then the order they subscribed), and on
## leaving in the reverse order. A subscriber is any object with [code]entity_joined(entity: Node)[/code] and
## [code]entity_left(entity: Node)[/code]; it may ask for pawns only, and to hear of an entity only once it's ready (its parts set up).
## One that subscribes late hears at once about every entity already joined, so a module starting mid-game catches up. The standard
## idea: Unreal's world registering actors, an ECS world's "entity created". Design: docs/pawn/ENTITIES_PROPOSAL.md, "The entity
## registry".
## [br][b]Begin play[/b] (Unreal's BeginPlay): an entity with a [code]_begin_play()[/code] function gets it once in its life, after its
## [code]_ready[/code], when the game starts: every entity joined during the loading phase when [method begin_play] runs (the
## [TickDriver] calls it as tick play begins), and one joining after that as soon as it's ready. With no loading phase, play has begun
## from the start, so every entity gets it right after its ready.
## [codeblock]
## func _enter_tree() -> void:
##     EntityRegistry.join(self)
## func _exit_tree() -> void:
##     EntityRegistry.leave(self)
## EntityRegistry.subscribe(self, EntityRegistry.Order.CROWD, true)   # a crowd mover: pawns only
## [/codeblock]
class_name EntityRegistry
extends RefCounted

## The built-in subscribers' places. A game's own subscriber picks any number; equal numbers keep the order they subscribed in.
enum Order {
	TICK_DRIVER = 10, ## registers pawns as tick participants
	CROWD = 20, ## the crowd mover's members
	SIGNIFICANCE = 30, ## who's frozen and how often each pawn runs (once ready)
	TEAMS = 40, ## the team counts
}

class Subscriber:
	var target: Object
	var order := 0
	var seq := 0
	var pawns_only := false
	var when_ready := false

static var _subscribers: Array[Subscriber] = []
static var _seq := 0
static var _joined: Array[Node] = [] # in the order they joined
static var _joined_ids := {} # instance id -> true
static var _waiting_ready := {} # "subscriber id:entity id" -> the callable waiting for the entity's ready
static var _has_begun_play := true
const _BEGUN_META := &"_entity_has_begun_play" # on an entity once it's had _begin_play, so it only ever gets it once
const _WAITING_META := &"_entity_begin_play_waits" # on an entity waiting for its ready before its _begin_play


## Joins an entity: the entity table, then every subscriber in order. Joining twice does nothing.
static func join(entity: Node) -> void:
	if entity == null or _joined_ids.has(entity.get_instance_id()):
		return
	_joined_ids[entity.get_instance_id()] = true
	_joined.append(entity)
	SharedEntityTable.join(entity)
	for subscriber in _subscribers:
		_tell_joined(subscriber, entity)
	if _has_begun_play:
		_begin_play_once_ready(entity)


## Leaves: every subscriber in the reverse order, then the entity table. Leaving when not joined does nothing.
static func leave(entity: Node) -> void:
	if entity == null or not _joined_ids.has(entity.get_instance_id()):
		return
	_joined_ids.erase(entity.get_instance_id())
	_joined.erase(entity)
	for i in range(_subscribers.size() - 1, -1, -1):
		_tell_left(_subscribers[i], entity)
	SharedEntityTable.leave(entity)


## True while the entity is joined.
static func is_joined(entity: Node) -> bool:
	return entity != null and _joined_ids.has(entity.get_instance_id())


## How many entities are joined.
static func count() -> int:
	return _joined.size()


## Every joined entity, in the order they joined: a copy.
static func get_entities() -> Array[Node]:
	return _joined.duplicate()


## True once play has begun: from the start, unless a loading phase called [method wait_for_begin_play] and [method begin_play] hasn't
## run yet.
static func has_begun_play() -> bool:
	return _has_begun_play


## Starts a loading phase: entities joining from now on wait for [method begin_play]. The [TickDriver] calls it
## ([method TickDriverSingleton.wait_to_begin_play]); entities that have begun play already aren't affected.
static func wait_for_begin_play() -> void:
	_has_begun_play = false


## Play begins: every joined entity that hasn't had it gets [code]_begin_play()[/code], in the order they joined (one not ready yet, once
## it is), and so does every entity joining later. The [TickDriver] calls it ([method TickDriverSingleton.begin_play]).
static func begin_play() -> void:
	_has_begun_play = true
	for entity in _joined.duplicate():
		if is_instance_valid(entity):
			_begin_play_once_ready(entity)


## Starts telling a subscriber about entities, at this place in the order; it hears about every entity already joined at once.
## pawns_only: only [Pawn]s. when_ready: an entity not ready yet is told about once it is. Subscribing twice does nothing.
static func subscribe(target: Object, order: int, pawns_only := false, when_ready := false) -> void:
	if target == null or _find(target) != null:
		return
	var subscriber := Subscriber.new()
	subscriber.target = target
	subscriber.order = order
	subscriber.seq = _seq
	subscriber.pawns_only = pawns_only
	subscriber.when_ready = when_ready
	_seq += 1
	var at := _subscribers.size()
	while at > 0 and _subscribers[at - 1].order > order:
		at -= 1
	_subscribers.insert(at, subscriber)
	for entity in _joined.duplicate():
		if is_instance_valid(entity):
			_tell_joined(subscriber, entity)


## Stops telling a subscriber. It isn't told that the joined entities left: it's the one going.
static func unsubscribe(target: Object) -> void:
	var subscriber := _find(target)
	if subscriber:
		_subscribers.erase(subscriber)


# --- Internals ---


static func _tell_joined(subscriber: Subscriber, entity: Node) -> void:
	if subscriber.pawns_only and not entity is Pawn:
		return
	if subscriber.when_ready and not entity.is_node_ready():
		var key := _waiting_key(subscriber.target, entity)
		if not _waiting_ready.has(key):
			var target := subscriber.target
			var later := func() -> void:
				_waiting_ready.erase(key)
				_joined_when_ready(target, entity)
			_waiting_ready[key] = later
			entity.ready.connect(later, CONNECT_ONE_SHOT)
		return
	subscriber.target.entity_joined(entity)


static func _tell_left(subscriber: Subscriber, entity: Node) -> void:
	if subscriber.pawns_only and not entity is Pawn:
		return
	if subscriber.when_ready and not entity.is_node_ready():
		var later: Variant = _waiting_ready.get(_waiting_key(subscriber.target, entity))
		if later != null:
			_waiting_ready.erase(_waiting_key(subscriber.target, entity))
			if entity.ready.is_connected(later):
				entity.ready.disconnect(later) # it left before it was ready: never told it joined
		return
	subscriber.target.entity_left(entity)


# _begin_play once in an entity's life, after its _ready: now if it's ready, else when it is (if it's still joined then).
static func _begin_play_once_ready(entity: Node) -> void:
	if entity.has_meta(_BEGUN_META) or not entity.has_method(&"_begin_play"):
		return
	if not entity.is_node_ready():
		if not entity.has_meta(_WAITING_META): # one wait, however often it's asked
			entity.set_meta(_WAITING_META, true)
			entity.ready.connect(_begin_play_when_ready.bind(entity), CONNECT_ONE_SHOT)
		return
	entity.set_meta(_BEGUN_META, true)
	entity._begin_play()


static func _begin_play_when_ready(entity: Node) -> void:
	if not is_instance_valid(entity):
		return
	entity.remove_meta(_WAITING_META)
	if is_joined(entity) and _has_begun_play:
		_begin_play_once_ready(entity)


# A when_ready subscriber hears of an entity once it's ready, if both are still there.
static func _joined_when_ready(target: Object, entity: Node) -> void:
	if is_instance_valid(target) and is_instance_valid(entity) and is_joined(entity) and _find(target) != null:
		target.entity_joined(entity)


static func _waiting_key(target: Object, entity: Node) -> String:
	return "%d:%d" % [target.get_instance_id(), entity.get_instance_id()]


static func _find(target: Object) -> Subscriber:
	for subscriber in _subscribers:
		if subscriber.target == target:
			return subscriber
	return null
