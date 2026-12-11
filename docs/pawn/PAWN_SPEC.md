<!-- Written by Claude (claude-opus-5-5), 2026-11-07: the new pawn spec, from the owner's 2026-11-07 decisions on the pawn rebuild. A first shape to work from, not finished. Replaces docs/legacy/PAWN_ARCHITECTURE.md, which stays as a guide. -->

# Pawn Spec v0.40

**Revisions:**
- v0.1 (2026-11-07): first shape, from the owner's decisions that day.
- v0.2 (2026-11-07): Sprint is its own ability, with a cooldown and a maximum duration. Heavy load (4.1). A missing input repeats for a few ticks, then its move fades, while held actions keep repeating (5). `ControllerBase` trimmed to what step 2 builds (6.1).
- v0.3 (2026-11-07): step 2 built. After a review: `take_input_command` instead of `get_input_command`, because it uses up saved presses. The missing-input settings live on `NetworkSession` (5).
- v0.4 (2026-11-07): steps 3 and 4 built: `ControllerManager`, the `AIController` placeholder and `PawnInitializer` (6.3, 6.4, 11). `TickStateComponent` and `NetworkEntity` stay in the pawn's scene, because `NetworkSession` reads them before the pawn joins the tree.
- v0.5 (2026-11-07): steps 5 and 6 built: `StatManager` and `Stat` (9), `AbilityBase`, `AbilityManager`, Walk, Sprint and Jump (8.3 to 8.5). `GroundMovement` and `MovementModule` are gone. Ability state rolls back through `TickStateComponent.add_state_properties()`.
- v0.6 (2026-11-08): step 7, first half: `NavigationManager` built (7), with click-to-move and `AIController.move_to` on it (6.2, 6.3). Nav phase 3 (links) is split off as step 7b, still to agree (12).
- v0.7 (2026-11-08): step 7b built: links, placed and found automatically. `NavigationManager` crosses them and the controller presses the link's action (7).
- v0.8 (2026-11-09): the AI agreed, from the owner's decisions of 2026-11-08 and 2026-11-09 (10, rewritten). Sensing with awareness and fading memory for basic stealth; states Idle, Alert and Combat picked by priority; behaviours scored with ranges, seeded jitter and persistence; `AIContextComponent`; a `while_possessed` setting; GDScript first, with C++ candidates flagged. Step 8 split into 8a and 8b (12). Open questions 5 and 8 settled, new ones added (13).
- v0.9 (2026-11-09): the owner's review of v0.8. Approved, with these changes:
  - Every fade is a tunable `FadeProfile`, with rules for tunable thresholds and lightweight data (10.2).
  - Memory fades without a background loop (10.5).
  - Target selection by priority, with taunts (10.5).
  - Alert and Combat share one tunable `AIAwarenessState` (10.6).
  - Forced states carry a priority (open question 9 settled).
  - Interrupt thresholds and jitter per behaviour (10.7).
  - Why AI pawns are already rolled back for hit checks while their decisions aren't (10.2), and why the behaviour manager isn't planned for C++ (10.1).
- v0.10 (2026-11-09): step 8a built (12). See 10.10 for what differs from the text above.
- v0.11 (2026-11-09): step 8b built (12). See 10.11 for what differs from the text above. Two changes reach back into the earlier sections: a floor only counts when its behaviour is available (10.8, step 3), and uncertain entries stay at full awareness for 5 s before fading (10.5). Later the same day: `spotted` was renamed `certain` (the owner's call), and the fade delays became their own settings on `AIMemory`.
- v0.12 (2026-11-09): memory, sight checks, target scoring and the nearby-pawns query moved to C++, the owner's call, with every setting still on the GDScript nodes and a GDScript fallback (10.12). Behaviours tick every `tick_interval_ticks` (10.7).
- v0.13 (2026-11-09): step 9 built: Dash, MeleeAttack, Knockback, ability interrupt priorities, lag compensation for melee, and the AI's Attack behaviour (8.6).
- v0.14 (2026-11-09): step 10 built: Health as a stat that changes during play, damage, death as an ability, being hit as a state rule, threat from damage (8.7). The owner's call: no health manager.
- v0.15 (2026-11-09): step 11, saving terrain edits: `TerrainEditLog` saves to and loads from a file (12).
- v0.16 (2026-11-09): the t0 test level, `arena_sample.tscn` (12, step 12, pulled forward at the owner's request). Attack moved to the left mouse button. What a whole pawn costs per tick, `pawn_stress` (12.1), with open question 16.
- v0.19 (2026-11-09): tick foundations for tier 1 (15): the per-tick contract, gates and channels in abilities, resting pawns, hits delivered after simulate. The owner asked for the prep work.
- v0.18 (2026-11-09): rollback recording in C++ (`TickStateRecorder`) and saved only where it's read (`history_interval_ticks`), measured in 12.1. Open question 16 settled.
- v0.17 (2026-11-09): debug shapes for swings and dashes (`AbilityDebugDraw`), `MeleeAttackAbility.hit_window_started`, Chase's `dash_to_close`, and the arena readout's last ability (8.6, 10.7, 12).
- v0.20 (2026-11-23): units from ability sets, behaviour sets and factions, agreed with the owner (16).
- v0.21 (2026-11-24): units built through the pawn initializer from a pawn definition that hands each part its own; parts, abilities and behaviours may be scenes or definitions; ids from the DefinitionRegistry (16).
- v0.22 (2026-11-24): the AI becomes one part, a tree with `AIManager` at its root (16.0); the pawn goes from 13 default parts to 8.
- v0.23 (2026-11-24): the behaviour manager reviewed (16.8): generic behaviour modifiers, persistence replaced by start and end modifiers, behaviours swappable in play in tier 0.
- v0.24 (2026-11-24): the AI manager reviewed (16.8); one pawn number, one game-wide deterministic random service, pawns called through standard entry points.
- v0.25 (2026-11-24): the state manager reviewed (16.8): one priority hold, one request inbox on the AI manager, states use the behaviours' conditions.
- v0.26 (2026-11-24): the target selector reviewed (16.8): one copy of the target, ties by pawn number, a switch margin, scoring as data later.
- v0.27 (2026-11-24): memory and senses redesigned (16.8): a fact table fed by stimuli, awareness and certainty apart, interaction labels, per-sense weights, t0 hearing.
- v0.28 (2026-11-24): the AI's direction (16.8): a brain per pawn as the core, batching as a per-game extension, twins kept, hearing measured in t0.
- v0.29 (2026-11-24): a worked squad-shooter example (16.8): the decision module parted out, forcing replaced, roles as status effects, flexible memory sources, orders and steps named.
- v0.30 (2026-11-24): naming and consolidation pass (16.8): data and scripted scoring, version counters, order names, `AIInputs` parted into a `self` source and selectors, column types.
- v0.31 (2026-11-24): behaviour steps on a shared step timeline, run on every machine; the AI controller gives only input; one eye height; "component" for the pawn's pieces (16.8).
- v0.32 (2026-11-24): effects split into modifiers (held) and effectors (fire on application and each period), modifiers first (16.8).
- v0.33 (2026-11-24): input blocked by tags; the AI tree's root is the `AIController`; navigation split into `NavServer` and a path follower in movement steps; targets as memory query results (16.8).
- v0.34 (2026-11-24): the AI tree's root is the `AIManager` again, with a thin `AIController` inside; a `MoveStep` base holds the path follower; `StatManager` and `EffectManager` merge into a `StatusManager`; 6 pawn components (16.8).
- v0.35 (2026-11-24): hits blocked (received, payload stopped: parry, invulnerable, dead) versus ignored (`status.hit_immune`); reactions chosen by the hit (16.8).
- v0.36 (2026-11-24): the ability manager reviewed (16.8): a `StepTimeline` per owner, typed reads and generic writes, interrupts unchanged, hits resolved by a scheduled hit ability, reactions started by events, charges on abilities, ticks at 60 everywhere.
- v0.37 (2026-11-24): the status manager (16.8): base, max and current; deadlines only; one modifier rule with a designer-chosen order (multiply then add by default); thresholds fired from `change_current`; `EntityTable`; one column architecture with memory.
- v0.38 (2026-11-24): owned tags on any entity; the streaming source's features, its off switch included (16.8).
- v0.39 (2026-11-24): the pawn, player controller and spawning reviewed (16.8): sleeping until the next deadline, one join point, `facing` as a unit vector, general linger, a significance manager. The review is complete.
- v0.40 (2026-11-24): section 16 rewritten as the consolidated design of the pawn redesign, with a revised build order; the review's dated record moved to [REDESIGN_LOG.md](REDESIGN_LOG.md).
- v0.41 (2026-11-27): 16.10 step 7 built: the step library, behaviours acting only by starting steps, a thin AI controller, the order stream's hooks, one eye height (6.3, 10.7, 16.10).

**Status:** a first shape to work from, written 2026-11-07. Nothing in it is built yet, except what's marked **(built)**. Code sketches are GDScript outlines, not final signatures. Class names are working names. Each one differs from the legacy class names, so new systems sit beside the legacy ones.

**Scope:** everything on a pawn. That covers its parts, how a controller drives it, abilities, stats, navigation and the AI.

**Related docs:**
- `docs/legacy/PAWN_ARCHITECTURE.md`: the old spec, now a guide. Sections 7.1 to 7.5 (categories, lockouts, cooldowns, input buffer) are borrowed below.
- `docs/pawn/PLAYER_AND_CAMERA.md`: the player controller, cameras, possession and `GameMode` **(built)**.
- `docs/netcode/NETCODE_SPEC.md`: ticks, rollback and inputs. The pawn follows it.

How to read this:
- Sections 1 to 4 are the big picture: what's decided, the node tree, who may talk to whom, and one tick from start to end.
- Sections 5 to 11 go part by part.
- Sections 12 to 14 cover the build order, open questions and what's deferred.

---

## 1. Decided

| Decision | Date |
|---|---|
| No nexus layer. Parts attach directly to the pawn | 2026-11-07 |
| `PawnInitializer` is a `GameMode` module that fills in missing parts. For t0 it holds only the current defaults | 2026-11-07 |
| One node per part. Abilities, stats, states and behaviours are each a node | 2026-11-07 |
| No intent. Controllers send **inputs**. A missing input is replaced by the last one held, fading over a few ticks (v1). Fancier prediction is chosen per game | 2026-11-07 |
| Controllers share one base class | 2026-11-07 |
| The player controller lives outside the pawn. `GameMode.possession_coordinator` connects them **(built)** | 2026-11-07 |
| No pawn class hierarchy. Godot can't do Node3D → base pawn → CharacterBody3D, so other body types will be separate classes. `Pawn` is a CharacterBody3D because `move_and_slide` is built on it | 2026-11-07 |
| Abilities write velocity. The pawn adds gravity and calls `move_and_slide`. No separate motor layer | 2026-11-07 |
| t0 abilities, part 1: Walk and Jump | 2026-11-07 |
| Sprint is its own ability with a limit, so it can win over Walk without winning all the time, which gives something to test: first a duration and cooldown, a charge since 2026-11-21 | 2026-11-07 |
| The stat manager takes stat nodes | 2026-11-07 |
| Sensing, memory, the state manager and the behaviour manager live on the pawn, not on the AI controller | 2026-11-07 |
| An ability is pressed like a skill in an MMO or MOBA. It can be one action or a sequence | 2026-11-07 |
| Behaviours press the same named actions a player presses | 2026-11-07 |
| Each behaviour node holds its own checks, score and action. The behaviour manager only judges between them. It filters with cheap checks first and stops early using each behaviour's highest possible score | 2026-11-07 |
| Everything that changes game state runs on `TickDriver`. Visuals, camera, UI, audio and debug readouts stay on normal frames | 2026-11-07 |
| Order: finish the AI and add more abilities before fight testing | 2026-11-07 |
| Basic stealth in t0: awareness that fills from sight and drains over time, with a last known position (10.4, 10.5) | 2026-11-08 |
| `AIStateManager` picks the state by priority, from each state's prerequisites; the behaviour manager uses that state to filter behaviours. t0 states: Idle, Alert, Combat. Search is a behaviour, not a state (10.6) | 2026-11-09 |
| Behaviours are scored with seeded jitter per score (default 0), optional random ties, ranges for pruning, and persistence that holds then halves, all in ticks (10.7, 10.8) | 2026-11-09 |
| The AI treats players and NPCs the same. What it does while a player has the pawn is a setting, per game (10.2, 10.3) | 2026-11-09 |
| No hearing and no damage sense in t0. Being hit is a state prerequisite (10.4, 10.6) | 2026-11-09 |
| GDScript first; parts that probably want C++ later are flagged (10.1) | 2026-11-09 |
| Fades, rates and thresholds are tunable without code, and painless to recode: `FadeProfile` resources and settings-driven states (10.2, 10.6) | 2026-11-09 |
| Behaviours can lock out interrupts below a priority threshold, or entirely. Forced states carry a priority (10.6, 10.7) | 2026-11-09 |
| Target selection by priority, where taunts act (10.5). Jitter is set per behaviour and can change at runtime (10.7) | 2026-11-09 |

---

## 2. The node tree

*The tree as built through step 7 of the redesign (16.10). Section 16.2 is the design; this is what the code has today.*

```
Pawn (CharacterBody3D)                    the body, its tick order, general flags, references to its components
├─ CollisionShape3D, Visual               Visual follows the body smoothly; models hang from it
├─ TickStateComponent, NetworkEntity      rollback state and networking (in the scene)
├─ ControllerManager                      who's in charge and this tick's input; input blocked by tags
├─ StatusManager                          stats (Health, speeds) and the effects on them; thresholds send events
├─ OwnedTags                              the tags the pawn owns now
├─ AbilityManager                         starts, runs and cancels abilities, from input actions and events
│  └─ Walk, Jump, Sprint, ReceiveHit, Death, Knockback, ...
├─ AIManager (pawn.ai)                    the AI step, shared AI state, the request inbox
│  ├─ AIController                        hands over the input the running behaviour's steps write
│  ├─ AISensingManager └─ SightSense
│  ├─ AIMemory                            one entry per sensed pawn; awareness that fades (a fact table in step 8)
│  ├─ AITargetSelector                    picks the target (a query in step 8)
│  ├─ AIStateManager   └─ Idle, Alert, Combat
│  └─ AIBehaviourManager                  owns its AIDecider; scores and runs one behaviour
│     └─ behaviours, each with its own step timeline
└─ PawnStreamingSource                    keeps the world loaded around the pawn while a player has it

PlayerController (outside the pawn)       reads devices; joins a pawn through PossessionCoordinator
```

- `PawnInitializer` adds every default component the scene doesn't have (`resources/pawn_defaults.tres`); a component the scene already has under the same name wins, and inside the AIManager, each AI component the same way.
- The AI components exist on every peer but decide only on the server (or offline).

---

## 3. Who may talk to whom

1. **A part only talks to its own manager or to the pawn.** A Walk node talks to `AbilityManager` and the pawn, nothing else.
2. **Outside code only calls managers.** For example: `pawn.ability_manager.can_start(&"primary")`.
3. **Only the initializer assembles parts.** Nothing else adds or removes managers at runtime.
4. **Behaviours never touch abilities or the body directly.** They go through `AIController`, the same way a player goes through `PlayerController`. They may *ask* the ability manager questions, such as "could this action start?" or "is it busy?".
5. **Nothing holds intent.** Each tick the controller in charge produces one input command, and that's all the abilities see.

---

## 4. One tick, in order

The pawn registers with `TickDriver` once. Each tick it calls its managers in a fixed order. Parts never register on their own, so a pawn with 30 parts is still one tick entry, and the fixed order keeps replays exact.

| Step | Who | What | Where |
|---|---|---|---|
| 1 | AI parts | Sensing and memory on their turns. On decision ticks, the state is checked and the behaviour manager decides. Every tick, the running behaviour ticks and calls `AIController` (10.9) | Server only. While a player has the pawn, `while_possessed` says what runs (10.3) |
| 2 | `ControllerManager` | Asks the controller in charge for this tick's input command | Everywhere the pawn is simulated |
| 3 | `AbilityManager` | Turns presses into ability starts, ticks running abilities, and runs the locomotion ability, which writes horizontal velocity | Same |
| 4 | `Pawn` | Adds gravity and calls `move_and_slide` | Same |
| 5 | `TickStateComponent` | Saves state for rollback **(built)** | Same |

### 4.1 Heavy load

**What already protects a frame:**
- **Godot:** physics runs at a fixed rate. After a slow frame, Godot runs several physics steps to catch up, up to `max_physics_steps_per_frame` (8 by default). Past that, the game slows down rather than freezing.
- **`TickDriver` (built):** the same idea for ticks. It runs at most `max_ticks_per_frame` ticks per frame, drops the time beyond that, and counts the drops in `dropped_ticks`.

Both protect against the "spiral of death", where every slow frame makes the next one slower. Neither spreads work out. They slow the game down instead.

**Why abilities and `move_and_slide` stay on their own tick:** moving them to the next frame wouldn't lower the cost per tick. Every simulated pawn still has to move every tick, so the work only shifts by one frame. Meanwhile it adds a tick of delay between input and movement, and makes rollback harder.

**What does lower the load, in order:**
1. **Spread work that doesn't need every tick.** That means AI decisions, sensing and repathing, each with a cap per tick, the way `AIActivationManager` caps its checks **(built)**.
2. **Switch off AI where no player is** **(built)**.
3. **Later, if measurements say so:** move far-away AI pawns every second or fourth tick with a bigger step. The AI only runs on the server and is never rolled back, so this is safe for it.

The stress tests (`net_stress`, `chunk_stress`) measure this. We decide from their numbers, not guesses.

---

## 5. The input command

One small set of plain values per tick. Players and AI produce the same shape. It's what goes over the network. **(Built 2026-11-07, step 2:** `InputCommand` and `InputActions` in `assets/scripts/controllers/`, the list in `resources/input_actions.tres`, and `Pawn.apply_input()`, `is_action_held()` and `was_action_pressed()`. Test: `controllers/tests/input_actions_selftest`.**)**

| Field | Type | Meaning |
|---|---|---|
| `move` | Vector3, world space, length 0 to 1 | Which way to walk, and how hard |
| `look_yaw`, `look_pitch` | float | Where the controller is looking |
| `held_actions` | int (bits) | Which named actions are held this tick |

**Named actions:**
- Actions are names like `&"jump"`, `&"sprint"`, `&"primary"` and `&"ability_2"`.
- Like tags, they're declared up front in a list, so each name gets the same bit on every peer.
- A **press** is "held this tick, not held last tick". It's worked out where the input is used, so a press is never sent twice.
- Last tick's held actions (`Pawn.previous_held_actions`) are rollback state, sent in snapshots like position, so a server correction also fixes which presses the client's replay sees. *(Claude 2026-11-07, from the audit of 6df1464: reading it back from the client's own saved input went wrong when the server never received a press. It costs 2 bytes per pawn per snapshot, about 6% more in the stress test.)*
- The player controller maps keys to actions with Godot's input map. The AI controller sets them from behaviour calls.

**A missing input over the network (v1):**
- The server repeats the last command in full for `missing_input_hold_ticks` (3 by default), as it already did **(built)**. Most losses are only a tick or two, and a full repeat is the best guess for those.
- After that, `move` fades to zero over `missing_input_fade_ticks` (6 by default), so a pawn whose player lost connection doesn't keep walking forever.
- Both settings are on `NetworkSession`, set once per game. A pawn can use its own numbers. Its settings of the same names default to -1, meaning "use the session's".
- Held actions keep repeating. Clearing them would make a still-held key count as a new press when input comes back.
- Presses never repeat, because a repeated held action isn't "newly held".
- Smarter guessing is a per-game choice for later.

---

## 6. Controllers

### 6.1 `ControllerBase` (built 2026-11-07)
The shared base class for both controllers. `PlayerController` extends it, and maps keys to actions with its `action_keys` setting.

```gdscript
class_name ControllerBase extends Node
signal pawn_changed(pawn)
var pawn: Pawn
func take_input_command(tick: int) -> InputCommand   # this tick's command (section 5); idle by default
```
Step 3 didn't need hooks for gaining and losing a pawn: `ControllerManager.attach_player()` and `detach_player()` cover it.

### 6.2 `PlayerController` (built)
- Lives outside the pawn and survives with no pawn **(built)**.
- It doesn't tick on its own. When it takes a pawn it attaches to the pawn's `ControllerManager`, which asks it for input each tick **(built, step 3)**.
- Reads keys, mouse and stick, rotates movement by the camera's yaw, and maps keys to actions.
- **Click-to-move (built 2026-11-08, step 7a):**
  1. A click asks the world cursor for a point.
  2. It starts the `MoveToStep` on its step host (`ControllerStepHost`) with that point. A click with no way there does nothing.
  3. While the step runs, `move` comes from the step's `PathFollower`, which the step writes into the host's input.
  4. WASD cancels the path. *(2026-11-25, step 5c of 16.10: this was `pawn.navigation_manager`.)*

### 6.3 `AIController` (placeholder built 2026-11-07, step 3)
*(2026-11-27, step 7 of 16.10: the controller is thin. It runs the running behaviour's step timeline each tick it's asked for input and hands over what the steps write; behaviours act only by starting steps. The order API below was trimmed to direct input and a walk (`move_to`, a `MoveToStep` on its own step host) for scripts and tests, used where no step writes; `follow`, `keep_distance`, `look_at_node` and `is_following_order` are gone. Looks are aimed from `Pawn.eye_height`. Controllers README.)*
- A child of `ControllerManager`.
- It decides nothing. It's the AI's hands: behaviours call it, and it builds the input command.
- Everything it's told stays until changed, except `press()`, which lasts one tick.

```gdscript
func move_in_direction(direction: Vector3) -> void   # built: walks that way until told otherwise
func stop() -> void                                  # built
func look_at_point(point: Vector3) -> void           # built. Until called, it keeps the pawn's own look, so a handover doesn't snap it
func stop_looking() -> void                          # built: back to keeping the pawn's own look
func press(action: StringName) -> void               # built: held for one tick
func hold(action: StringName, held := true) -> void  # built
func release_all() -> void                           # built: back to idle
func move_to(point: Vector3) -> bool                 # built 2026-11-08: follows its own PathFollower (path_follower, 2026-11-25); false if there's no way there
```
- **From step 8a, while it isn't in charge** (a player has the pawn and `while_possessed` is `FULL`, 10.3): it keeps the last order it was given (a target point, held actions, a look target) without finding a path *(since 2026-11-25 each controller follows its own path, so the player's can't be touched)*. When it takes charge again, it carries out that order.

### 6.4 `ControllerManager` (built 2026-11-07, step 3)
- Picks whose input counts. The rule is fixed and simple:
  - This machine's player controller is attached: it's in charge.
  - A player on another machine has the pawn: nobody here is, because input arrives over the network.
  - Nobody has the pawn: the AI controller is in charge.
- The pawn asks `take_input_command()` once per tick, in its input phase. It only asks where its input is decided: offline, on its owner's machine, or on the server for a pawn nobody owns.
- `PlayerController` attaches and detaches itself when it takes or lets go of a pawn.
- When the player lets go, the AI controller takes over at once. *(Claude 2026-11-09: the AI needs nothing special for this. Its next state check works from memory as usual, 10.3.)*
- `controller_changed` is sent once at the end of the frame with the final answer, so listeners never see "nobody" halfway through a possession.
- Test: `controllers/tests/controller_manager_selftest`.

---

## 7. Navigation manager (built 2026-11-08, step 7a)

*(2026-11-25, step 5c of 16.10: the part is gone. Its logic is `navigation/PathFollower.gd`, which each controller holds: the player's in a `MoveToStep` on its step host, the AI controller's as `path_follower`. Timers are tick deadlines, and `link_timeout` became `link_timeout_ticks`. Test: `navigation/tests/path_follower_selftest`. What follows describes the logic, under its old name.)*

The pawn's only contact with navigation. Both controllers use it. `assets/scripts/navigation/NavigationManager.gd`, part scene `scenes/pawn/parts/NavigationManager.tscn`. Test: `navigation/tests/navigation_manager_selftest`.

```gdscript
signal arrived                           # once, at the end of a path
func move_to(point: Vector3) -> bool     # false if there's no way there
func stop() -> void
func get_move_direction() -> Vector3     # which way to walk now; zero when there's no path. Once per tick: it also moves on to the next corner
func is_following_path() -> bool
func has_arrived() -> bool               # true from reaching the end until the next move_to or stop()
func get_path_corners() -> PackedVector3Array   # the corners ahead, for debug drawing
func get_path_state() -> PathState      # (2026-11-16) NONE, FOLLOWING, PENDING, ARRIVED or UNREACHABLE
func is_under_way() -> bool              # (2026-11-16) following, or waiting for nav (PENDING); controllers ask for a direction while true
func is_partial() -> bool                # (2026-11-16) the path ends at the closest reachable place, not the point
```

- It asks `NavServer` for a path and follows the corners. The waypoints stay private.
- It never ticks on its own. The controller in charge asks it for a direction once per tick and puts it in the input command.
- Settings: `corner_reached_distance` (0.5 m), `arrival_distance` (0.3 m), `nav_tier` (0).
- With no nav at all, it walks in a straight line. That covers no navcore library, and no nav under the pawn (a level that feeds no nav). *(2026-11-16: a choice, `straight_line_without_nav`, on by default; off, it's UNREACHABLE.)*
- A point nowhere near nav: `move_to` returns false. A point on nav it can't reach, such as an island: the path goes as close as it can. *(2026-11-16: `is_partial()` says so, while following and after arriving; only for paths with `use_links` on until the C++ bundle.)*
- **Path states (2026-11-16, the navigation and terrain track):** while `NavServer` is still building and there's no nav yet under the pawn, the request waits (PENDING): `move_to` returns true, the pawn stands, it tries again every `pending_retry_ticks` (10) and gives up after `pending_give_up_ticks` (300, 5 s), both in ticks at 60. A link missed twice, or a point nowhere near nav, is UNREACHABLE, even while nav is building elsewhere: a streaming game nearly always is, and Go To Point's legs pick a nearer point when told no.
- `ControllerManager` drops the path whenever control changes hands, so the AI never walks the rest of a player's click.
- The path is found at once, on the main thread (`find_path_now`), as the stress test already does. Asking in the background is there (`NavServer.find_path`) if a crowd's paths ever cost too much.
- Not yet: noticing it's stuck, and finding a new path when nav changes.
- **Links (built 2026-11-08, step 7b):** with `use_links` on (the default), a path may cross links: jumps and drops nav finds by itself, and links placed with `NavLink` markers. Reaching a link's start, `take_link_action()` gives the action to press, such as `jump`, and the controller presses it for one tick; a drop has none. If the pawn hasn't reached the far end within `link_timeout` (3 s), it finds one new path to the same place, and after a second miss it stops, neither following nor arrived. `is_crossing_link()` says when it's mid-link. Turn `use_links` off for a pawn that can't jump. See nav spec section 19.1.
- **Over the network:** the client follows its own path and sends directions. The server never sees a path. The stress test already works this way **(built)**. This settles open question 15 in the netcode spec.
- Borrowed for later from the old guide, section 8: repathing when tiles change, size tiers, domains.
- Nav phase 3's links are step 7b, built. Agents in C++ aren't needed: the pawn follows its own path.

---

## 8. Abilities

### 8.1 What an ability is
- An ability is a skill you press, like in an MMO or MOBA.
- It can be one action, such as a jump, or a sequence over several ticks, such as a three-hit combo. A sequence lives inside one ability, which steps through it in `tick`.
- There are two kinds:

| Kind | Examples | Rule |
|---|---|---|
| **Locomotion** | Walk, later Sprint, Swim, Fly | Continuous. Exactly one runs. It reads `move` every tick and writes velocity. The manager has a default (Walk) |
| **Action** | Jump, later Dash, MeleeAttack, Heal | Starts on a press, then runs until it's done |

### 8.2 Binding actions to abilities
- Each ability node names the action that triggers it: `trigger_action = &"primary"`. The designer sets it on the node, so there's no separate table to keep in sync.
- **Several abilities on one action:** the manager starts the first that can start, by `priority`, then by tree order. *(Claude 2026-11-09, the owner's call: a press is a request, and the **highest** priority that can start wins, as with `interrupt_priority` and behaviour scores; it was the lowest. Each ability has a tunable `priority_jitter`, 0 by default, a random offset on its priority at each press, from the tick's own random numbers so a replay picks the same one; locomotion ignores it. See 8.8.)*
- **A held action can switch locomotion.** For example, Sprint is a locomotion ability with `trigger_action = &"sprint"`, used while that action is held.
- **The same path for player and AI.** The player's key presses `&"primary"`, and an AI behaviour presses `&"primary"`. Both reach the same ability through the same rules. That's why possession needs nothing extra.

### 8.3 `AbilityBase` (built 2026-11-07, step 6)
In `assets/scripts/abilities/`. Borrowed from the old guide, section 7.2, and simplified. The changes are listed below the code.

```gdscript
class_name AbilityBase extends Node
enum Kind { LOCOMOTION, ACTION }

@export var kind := Kind.ACTION
@export var trigger_action: StringName = &""     # empty = only the manager starts it, as the default locomotion
@export var category: StringName = &""           # a tag, e.g. movement.jump, for lockouts (tag registry, built)
@export var priority := 0                        # higher wins when several abilities share an action (Claude 2026-11-09: was lower)
@export var duration := 0.0                      # seconds. Action: 0 = at once. Locomotion: 0 = as long as wanted
@export var cooldown := 0.0                      # seconds after it stops
@export var locks_out: Array[StringName] = []    # categories that can't start or steer while this runs
@export var buffer_window := 0.0                 # seconds a press waits if it can't start yet

# Its settings (ability spec 3, built 2026-11-21): a shared AbilityDefinition, read by the old names through read-only properties
@export var definition: AbilityDefinition
var settings: AbilityDefinition                  # the definition worked out, or the kind's defaults
func use_definition(definition) / make_definition_unique()

# Rolls back, pushed to the state store when it changes: tick deadlines, not countdowns (ability spec 4, built 2026-11-21)
var started_at / ends_at / ready_at / buffer_until

func get_pushed_properties() -> Array[String]    # what to register with the pawn's TickState (setters call push_state)
func get_rollback_properties() -> Array[String]  # the same, read at every commit instead
func can_start() -> bool                         # extra conditions; cooldowns and lockouts are checked already
func start() / tick(dt) / stop() / every_tick(dt)
func read_stat(stat_name, fallback) -> float
```

What changed from the old guide:
- Abilities are started by a **named action**, not by a category request.
- Categories stay, but only for lockouts and, later, for telling nav which links a pawn can use.
- No context object. An ability reaches its pawn and manager directly.
- No separate "bufferable" switch: a buffer window of 0 means a press is tried once.
- **Rollback:** each ability names the properties it keeps between ticks, and the manager registers them with the pawn's `TickStateComponent` (`add_state_properties()`, added for this) before the first tick. A designer adding an ability doesn't edit any list. Timers count *down* to 0 rather than storing "ready at" ticks, so they stay small numbers on the network.

### 8.4 `AbilityManager` (built 2026-11-07, step 6)

```gdscript
func tick_abilities(dt)                      # the pawn calls this each tick, before gravity and move_and_slide
func can_start(action: StringName) -> bool   # behaviours ask this before choosing to press
func is_busy() -> bool                       # a timed action is running
func has_action(action: StringName) -> bool
func cancel(action: StringName) -> void
func is_locked(ability) -> bool
signal ability_started(ability) / ability_finished(ability)
```

**Each tick, in order:**
1. Cooldowns and waiting presses count down, and every ability's `every_tick()` runs.
2. Exactly one locomotion runs: one whose action is held and which can run, otherwise the default (no action, which is Walk).
3. Running timed actions tick. A press starts the first ability bound to that action that can start; one that can't keeps the press for its buffer window. One press starts one ability.

**Lockouts as bit masks:**
- One AND per check, worked out each tick from the running actions.
- A locked-out locomotion stops steering, so the pawn slows to a stop.

**Not built yet** from the old guide: the "stack" buffer mode, costs, and leaving AI presses unbuffered.

Test: `abilities/tests/ability_selftest`.

### 8.5 t0 abilities (built 2026-11-07, step 6)
- **Walk** replaced `GroundMovement`, which is gone along with `MovementModule`.
  - It reads speed, acceleration, deceleration, air control and turn rate from the stat manager, with the old values as fallbacks.
  - The pawn adds gravity and makes the one `move_and_slide` call.
- **Jump** happens at once.
  - It starts from the ground, or within `coyote_time` (0.1 s) of walking off an edge.
  - A press up to 0.15 s before landing waits and jumps on landing.
  - The height comes from the JumpVelocity stat.
- **Sprint** is its own locomotion ability, bound to `&"sprint"`.
  - It has faster numbers and a **charge**: 3 seconds of sprint when full, draining a tick per tick; 1 second after it stops, it refills at half rate. It starts only with at least 0.5 seconds of charge, so a key held on an empty charge doesn't flicker it on a tick at a time.
  - While `&"sprint"` is held and it can start, it runs instead of Walk. When the charge runs out it ends, and Walk takes over even if the key is still held.
  - The AI uses it the same way: a behaviour such as Chase holds `&"sprint"`, and asks `can_start(&"sprint")` if it cares.
- After the AI is built, more abilities come before fights: Dash, then MeleeAttack.

### 8.6 Step 9: Dash, MeleeAttack, knockback and cancelling (built 2026-11-09)

Agreed with the owner before building; the decisions are in the step 9 notes below.

**Cancelling: interrupt priorities for abilities.** It's the same scheme as behaviours (10.7).
- **Conflict:** two abilities conflict when either one's `locks_out` covers the other's category.
- **The rule:** a conflicting ability can start only if its `interrupt_priority` is at least the `interrupt_threshold` of every conflicting ability running. Those are cancelled (they stop and start their cooldowns, and `ability_cancelled(ability, by)` goes out), and it starts. Otherwise it's locked out, as before.
- **Defaults:**

  | Ability | `interrupt_priority` | `interrupt_threshold` |
  |---|---|---|
  | Walk | 0 | 0 |
  | Jump | 5 | — |
  | Sprint | 10 | 0 |
  | MeleeAttack | 15 | 15 |
  | Dash | 20 | 25 |
  | Knockback | 30 | 100 |

  100, the base default, means nothing in t0 can cancel it.
  *(Claude 2026-11-10, the owner's call: Dash 40 and 40, Knockback 30 and 35. Dash is the one thing stronger than knockback: it cancels one, and a knockback can't cancel it. See 8.9.)*
- **What that gives:**
  - Dash cancels a swing: the player's animation cancel.
  - Sprint and Jump don't cancel a swing.
  - Knockback staggers a swing or a dash. *(Claude 2026-11-10: a swing only now; a dash cancels a knockback instead, 8.9.)*
  - An action with threshold 10 or less (a reload, say) is cancelled by sprinting, like CoD's sprint cancel.
  - An action with threshold 0 (an emote) is cancelled by just moving.
- **Where the rules live:** in the abilities, checked by `AbilityManager`. Controllers only send the inputs, so a player and the AI cancel the same way, and a rollback replay gets the same cancels.
- **`start_ability(ability)`** starts an ability with no trigger action, such as Knockback, by the same rules.
- **Cancel windows** (cancellable only during some phases, such as recovery) are deferred (section 14).

**`DashAbility`** (`&"dash"`, a new action, Left Alt for players):
- **Speed and length:** the `DashSpeed` stat (18 m/s, a new stat) for 0.15 s, 9 ticks, about 2.7 m.
- **Direction:** the way the pawn is moved, or the way it faces when standing still.
- **Ground only:** no air dash. *(Claude 2026-11-10: in the air too now, and it speeds up then slows down instead, 8.9.)*
- **Locks out** walking, sprinting and jumping. Cooldown 1 s. *(Claude 2026-11-10: 2 s, and invulnerable while it runs, 8.9.)*
- **Ending:** it cuts horizontal speed to `MoveSpeed` (`exit_speed_stat`), so it stops crisply. Without this, Walk eased 18 m/s down over several metres; it was measured at 10.6 m in all.
- **Rollback:** its direction rolls back.

**`MeleeAttackAbility`** (`&"primary"`, the left mouse button for players; it was F until the pawn sample's F for raising ground clashed):
- **Phases, in ticks:** `windup_ticks` 8, `hit_ticks` 4, `recovery_ticks` 12. `duration_ticks()`, new on `AbilityBase`, lets an ability count its own ticks.
- **Facing:** it faces the look direction at the start (open question 4), then holds still. Movement and other combat are locked out.
- **`attack_range`** (1.8 m) is the real reach: the hit sphere (`hit_radius` 0.8, at `hit_height` 1.0) sits so its far edge is at that range. (The owner said "range, not reach"; a bare `range` clashes with GDScript's `range()`.)
- **Hits are decided on the server only,** during the hit ticks, never during a rollback replay:
  - each pawn at most once per swing
  - its own team skipped unless `hits_own_team` is on
  - in a network session, through `LagCompensation.melee`; offline, a plain sphere, since there's nobody to rewind
- **Each hit:**
  - The target's `Pawn.receive_hit(HitInfo)` is called directly. No handshake: the server alone decides.
  - That starts the target's knockback, and `Pawn.hit_received` goes out.
  - Then `hit_landed(hit)` goes out on the ability, for local cosmetics.
- **Multi-hit** *(Claude 2026-11-09, the owner asked)*: one swing hits every pawn inside its sphere during its hit ticks, each at most once, and each gets its own damage and its own knockback. The attacker's team is skipped unless `hits_own_team` is on. Checked in `combat_selftest`. Damage and knockback are the only effects a hit carries; there's no general status effect system yet.
- **`hit_window_started(centre, radius)`** *(Claude 2026-11-09)* goes out once per swing, on its first hit tick, on every machine that runs the swing (the server, offline, and a client predicting its own pawn), never in a replay. It says where the swing can hit, not whether it hit. For effects, sounds and debug drawing.
- **The basic attack has no cooldown** (`cooldown` 0). The swing itself, 24 ticks (0.4 s), keeps another from starting until it ends; a press near the end waits for it (`buffer_window` 0.15 s). Dash's cooldown is 1 s. *(Claude 2026-11-09, the owner asked.)*
- **Debug shapes,** `abilities/debug/AbilityDebugDraw.gd` *(Claude 2026-11-09, the owner's request)*. Not part of the base: a sample or test adds one and calls `watch(pawn)`. See-through shapes that fade out in a straight line:
  - each swing's hit sphere, for `attack_seconds` (2 s). A swing that hits labels its sphere with each pawn it hit and the damage, one per line ("pawn_3 -20"), from `hit_landed`. Only where hits are decided: offline and on the server.
  - each dash's trail, a copy of the pawn's capsule every physics frame, each for `dash_seconds` (1 s)
  - Shown where the abilities run: every pawn offline and on the server, and a client's own pawn.
- **`HitInfo`** holds the attacker, target, ability, tick, direction, knockback speed and knockback ticks. Step 10 adds damage.

**`KnockbackAbility`**, on the pawn being hit (the owner's call):
- **Started by** its `receive_hit()`.
- **Movement:** it moves the pawn through the pawn's own movement, setting horizontal velocity to the push, fading in a straight line over the push's ticks, while movement and combat are locked out.
- **Rollback:** the push rolls back, so a client whose pawn is knocked back is corrected and replays it.

**Lag compensation (the owner asked for it from the start):**
- **The input:** `view_ticks_behind` is in the pawn's input list (`pawn.tscn`). `PlayerController` fills it from `NetworkSession.get_view_ticks_behind()`, and the AI sends 0.
- **On the server:** `sanitize_network_input` clamps it to 0 or more and finite, and `LagCompensation` limits how far back it really goes.

**`AIAttackBehaviour`** (Combat):
- **When:** it's available when the current target's last known position is within MeleeAttack's `attack_range` minus `approach_margin` (0.3 m). The AI steps a little closer than the real reach, and changing the range changes both.
- **What it does:** it faces the target, presses `&"primary"`, and finishes when the swing is over.
- **Score and interrupts:** score 0.9, above Chase's 0.8; interrupt threshold 15.
- **Chase:** its `stop_distance` is now 1.2 m, inside 1.8 − 0.3.

**Defaults:**
- The default `AbilityManager.tscn` now holds Dash, MeleeAttack and Knockback, after Walk, Sprint and Jump.
- `StatManager.tscn` has `DashSpeed`. *(Claude 2026-11-10: `DashAcceleration` now, 100, 8.9.)*
- New entries go at the end of their lists, so earlier bits don't change: the `combat.knockback` tag and the `dash` action.
- New input-map keys `move_dash` and `attack_primary`, both in `project.godot`.

**Tests:** `abilities/tests/combat_selftest` (35 checks):
- dash: speed, length, direction, ground only, cooldown, jump locked out
- the cancel rules: sprint doesn't cancel a swing, dash does, knockback cancels a dash, walking cancels an emote, sprinting cancels a reload
- hits: only in the hit ticks, once per target, not beyond range, not own team
- knockback direction
- what rolls back
- no hits on a client, and none again in a replay
- `view_ticks_behind` sanitizing
- a goblin chasing, switching to Attack and landing the swing

**Not built:**
- damage, death, and being hit as a state rule (step 10) *(built, 8.7)*
- invulnerability during a dash *(built 2026-11-10, 8.9)*
- cancel windows
- combos
- hit effects on clients

### 8.8 Attack requests, follow-ups and special attacks *(Claude 2026-11-09, the owner's request)*

The owner wanted to test the behaviour system with more attacks: "another attack on a longer cooldown with higher priority, and a follow up attack that has a lower priority than normal", with the input passing through "as a request for an attack (the normal and followup) and a special attack (the heavy attack)", and priority meaning "which ability is chosen when a request is sent".

- **Priority is higher-wins now** (8.4), with `priority_jitter` per ability, 0 by default.
- ~~**`FollowUpAttackAbility`** (`abilities/FollowUpAttackAbility.gd`): a `MeleeAttackAbility` that can start only within `follow_window` seconds (0.6) after the ability it `follows` (MeleeAttack) finishes, once per swing. Its priority is -10, below the normal swing's 0, so the attack request starts the normal swing when it's ready and the follow-up while that cools down. Quicker and lighter (5, 4 and 10 ticks, 12 damage). The tick its leader last finished rolls back.~~ *(Claude 2026-11-10: removed. Its window was a gate; the faction arena's combo is made of boosts now, 8.11.)*
- **The special request** (`secondary`) starts a heavy `MeleeAttackAbility` (`HeavyAttack` in `faction_abilities.tscn`: 18, 5 and 18 ticks, 35 damage, reach 2.4 m, a 6 s cooldown).
- **The AI uses the same requests:** `AIAttackBehaviour` presses its action and waits for whichever ability on it runs (it used to wait for the first one only). A second Attack behaviour on `secondary` with a higher score (0.95 against 0.9) uses the heavy attack whenever it's ready and in range.
- **Where to try it:** `faction_arena_sample.tscn`, red goblins (team 1) against blue goblins (team 2) against the players (team 0), with the left mouse button for the attack request and the right for the special. Its debug keys (from the arena): P pauses (offline only), → steps one tick, ← steps back through the last 10 s, view only (`AIDebugTimeline`, in `ai/debug/`): ghosts and readouts where the goblins were, and a list of their state, behaviour, target and ability events and hits. Tests: `abilities/tests/attack_request_selftest`, `samples/tests/faction_arena_sample_selftest`.

### 8.9 Game feel, dash and knockback, and spawning *(Claude 2026-11-10, the owner's requests)*

**The swing** (`MeleeAttackAbility`, so the follow-up and the heavy attack too):
- **The hit area moves:** during the hit ticks the sphere sweeps across `sweep_degrees` (100) in front of the pawn, right to left (`sweep_from_left` turns it round), always at the same reach, so `attack_range` still means what it did.
  - Each tick checks every spot the sphere passes through in that tick, no more than half its radius apart, so a quick sweep or a 30 Hz match leaves no gaps.
  - In a session they're checked in one lag compensation rewind, `LagCompensation.melee_spheres` (rewinding costs far more than the checks). `melee` is now a list of one.
  - `sweep_degrees` 0 is the old sphere that holds still.
  - `hit_area_moved(from, to, radius)` goes out every hit tick, and `AbilityDebugDraw` draws the sweep with it. `hit_window_started` now gives where the sweep starts.
- **It turns during the windup:** toward where the pawn looks, at up to `windup_turn_degrees_per_second` (720), then holds still from the first hit tick. 0 is the old behaviour.
- **The follow-up** sweeps back the other way (left to right), with a smaller hop. **The heavy attack** sweeps 160 degrees, with a bigger hop.
- **The arena's normal swing cooldown** is 0.8 s (it was 1.5).

**Knockback:**
- **A small hop back:** `MeleeAttackAbility.knockback_hop_speed` (2.0 m/s up; 1.5 on the follow-up, 3.5 on the heavy) goes in `HitInfo.knockback_hop` *(Claude 2026-11-10: now `KnockbackPart.hop_speed` in the swing's on-hit effect, 8.11)*, and `KnockbackAbility.push(velocity, ticks, hop)` lifts the pawn on its first tick, as a jump does, if it's on the ground. A pawn already in the air isn't lifted again, so hits in a row can't keep it up. The hop is the y of `push_velocity`, which already rolled back.
- **It locks out all movement and every attack,** as before: walking, sprinting, jumping and attacking can't start while it runs.
- **Dash is the one way out:** Knockback's threshold is 35 (it was 100), and Dash's priority is 40.

**Dash:**
- **Priority 40, threshold 40:** it cancels a swing or a knockback, and a knockback can't cancel it. *(Later: threshold 25, see "Dash, reworked" below.)*
- **Invulnerable while it runs,** through the new `AbilityBase.invulnerable_while_running`:
  - `Pawn.is_invulnerable()` and `AbilityManager.is_invulnerable()` read it.
  - A hit on an invulnerable pawn does nothing at all: no damage, no knockback, no `hit_received`, and the AI doesn't note it.
  - A swing doesn't mark it as hit either, so the rest of the sweep can catch it once the dash ends.
  - It's read from the running timer, which rolls back. Hits are judged on the server at its own present, so a dash counts if it's running there when the hit lands.
- **Cooldown 2 s** (it was 1); 6 s in the arenas (it was 3).
- ~~**Still ground only.** So a knockback with a hop, which leaves the ground, can't be dashed out of until the pawn lands, and by then the push is usually over.~~
- **In the air too** *(the owner's call, later the same day)*: `usable_in_air` (on by default; off is ground only, as before), so a dash breaks a knockback mid-hop. Gravity still pulls during an air dash; the cooldown is what stops chains of them.
- ~~**Shorter:** `DashSpeed` is 13.5 m/s (it was 18), so 9 ticks cover about 2 m (it was 2.7).~~ The owner meant shorter in time; replaced below.
- **Direction:** the way the movement input points, as it always was, not the way the pawn faces; only with no input does it use the facing. The pawn then turns to face the dash.

**Dash, reworked** *(Claude 2026-11-10, the owner's design)*. It now works by acceleration instead of setting a flat speed:
- **Speed-up:** for `speed_up_seconds` (0.1 s, 6 ticks) it adds the `DashAcceleration` stat (100 m/s², a new stat that replaces `DashSpeed`) along the dash direction: +10 m/s.
- **Slow-down:** for `slow_down_seconds` (0.2 s, 12 ticks) it takes `slow_down_deceleration` (50 m/s²) off the speed along the dash direction: −10 m/s, never below 0 along it, so never backwards.
- **So it ends at the speed it started with.** Standing: a peak of 10 m/s and about 1.5 m. Walking (5 m/s): 15 m/s and about 3 m. Sprinting (9 m/s): 19 m/s and about 4.2 m. 0.3 s in all (it was 0.15). Speed across the dash direction is left alone.
- **Room for movement tech:** it adds and takes away speed instead of setting it, and the slow-down lasts a fixed time instead of aiming at a speed, so speed gained some other way during a dash is still there when it ends. The old cut to walking speed at the end is gone; Walk brings the pawn back to walking speed afterwards, at its own rate.
- **Walk doesn't fight it:** the new `AbilityBase.pauses_locomotion` (Dash has it) stops the locomotion running at all while it runs. A locked-out Walk would otherwise slow the pawn as well, which is still what an attack that roots the pawn gets.
- **Invulnerable for its first 0.18 s** (11 ticks), through the new `AbilityBase.invulnerable_seconds` (0, the default, means the whole run). Read from the timer (`ticks_running()`), which rolls back.
- **Threshold 25 again:** once the invulnerability is over, a hit lands and its knockback (30) cancels the rest of the dash. Dash (40) still cancels a knockback (35), and a jump can't cancel a dash. Hits are the only way a knockback starts in t0, and an invulnerable pawn drops them; code calling `KnockbackAbility.push()` directly would skip that check.
- **`cancelled_by`** (new on `AbilityBase`): categories that can always cancel an ability while it runs, whatever the numbers say, for the exceptions one ladder of numbers can't express. Stored as bits once (`cancelled_by_mask`), so it costs one bit test in `_conflicts_allow`, only when something tries to start. Nothing uses it yet; `combat_selftest` checks it.
- **The goblins' closing dash:** `AIChaseBehaviour` now dashes from 5.5 to 7.5 m away (it was 4 to 6), as a dash from a sprint covers about 4.2 m.

**The facing marker:** a yellow visor on `pawn.tscn` (`Visual/Model/FacingMarker`) turns with the pawn's facing, so every pawn shows which way it faces. The rewind's ghosts have one too.

**Spawning** (the owner agreed the proposal):
- **`SpawnPoint`** (`spawning/SpawnPoint.gd`): a placeable spot, like Unreal's PlayerStart. Settings: `team` (−1 for anyone), `group`, `scatter_radius`, `enabled`. A pawn appearing there faces the point's way. It spawns nothing itself.
- **`SpawnManager`** (`game_mode/SpawnManager.gd`), a default GameMode module, `GameMode.spawn_manager`:
  - `spawn(type, group)`, `spawn_near(type, node, radius)` and `spawn_player(peer, type)`, on the server or offline.
  - It picks a point for the pawn's team (read once from its scene), in a shuffled order from the tick's own random numbers, and the first free spot: no pawn body within `clearance_radius`. If every spot is taken it uses one anyway; with no point, it warns and spawns nothing.
  - On terrain the pawn goes on the ground under the spot, building that chunk first if needed.
  - Players: a pawn from `spawn_player` is possessed for its player, and after dying comes back after `player_respawn_seconds` (3) at a point for its team, the same pawn, revived. With no point, it comes back where it fell.
  - `after_seconds(seconds, callable)` runs something after that many seconds of ticks, between ticks. Every delay in spawning uses it, so pausing the tick driver pauses them.
- **`PawnSpawner`** (`spawning/PawnSpawner.gd`): a placeable node that keeps `keep_alive` pawns of one type alive.
  - A dead pawn's body is removed after `body_seconds` (3), and a fresh pawn replaces it `respawn_seconds` (5) after the death, so its AI starts clean.
  - A pawn removed some other way counts as a death.
  - `total_limit` stops it after that many in all.
  - It waits while the ground around it isn't loaded (`only_where_loaded`, the rule `AIActivationManager` uses).
  - With `spawn_group` it uses spawn points in that group; without one, the circle around itself.
  - `active`, `refill_now()`, `get_alive()`.
- **The arenas use them:** a PlayerStart and goblin spawners in each scene's `Spawning` folder, off in the scene and switched on when a game starts. R now refills the spawners. The scene timers the arena used for removing bodies kept running while paused; the spawners' delays don't.
- `NetworkSession.get_type_scene(type)` is new, for reading a type's team.

**Tests:** `abilities/tests/attack_feel_selftest` (the sweep both ways, no sweep, the windup turn, the hop, invulnerability), `game_mode/tests/spawn_manager_selftest` (points, delays, the player's respawn, the spawner), and `combat_selftest`'s dash and knockback checks, changed to the new rules.

### 8.10 Tag typo protection *(Claude 2026-11-10, the owner's request)*

Ability tags (`category`, `extra_categories`, `locks_out`, `cancelled_by`) were typed by hand, and a misspelt one only gave a warning while playing (`TagRegistry` adds an undeclared tag on the spot). Now:
- **Designers pick, not type:** the Tag Picker editor plugin (`addons/tag_picker/`, turned on in Project > Project Settings > Plugins) shows those properties as dropdowns of the declared tags, with their parent levels: one dropdown for `category` (with "(none)"), and a dropdown per entry for the lists, with a remove button and "Add tag". A value that isn't declared still shows, marked "(not declared)". New tags go in `resources/tag_declarations.tres`, and the dropdowns list them at once. Editor only: nothing in it runs in the game.
- **Code uses constants:** `tags/Tags.gd` has a constant per declared tag and parent level (`Tags.MOVEMENT_DASH` for `movement.dash`), so a misspelling is an error when the script is checked. The built-in abilities use them. `tag_registry_selftest` checks every constant is declared and named after its tag.
- `TagRegistry.read_declared_tags()` (new) gives the dropdown's list: it only reads the file, so it's safe in the editor and changes no bits.
- Tests: `addons/tag_picker/tests/tag_picker_selftest` checks what the dropdown is built on. The dropdown itself only exists inside the editor, so it's checked by using it there.

The limit is 64 tag levels in all (every level of a tag is one bit). The declarations use 17.

**Several tags per ability** *(Claude 2026-11-10, agreed with the owner)*. Tags are for groups, which have no order; how strong an ability is stays in the interrupt numbers, which do. So:
- **`AbilityBase.extra_categories`** (new): more groups an ability belongs to besides `category`. All of them go into its one `category_mask`, with their parents, so lockouts, cancels and searches see every group. Separate groups add up where nesting multiplies: a school (physical, magic, special), a range (melee, ranged) and a movement type take about a dozen bits, where `combat.attack.physicalMelee.heavy`-style nesting took 31 for attacks alone.
- **Movement groups** (new tags): walk, sprint and jump are `movement.basic`; dash is `movement.advanced`, as a grappling hook would be. Dash's `locks_out` is now `[movement.basic]`, the same three abilities it named before.
- **The AI asks for a group, not an ability:** `AbilityManager.action_for_tag(tag)` (new) gives the action that would start the highest-priority ability in that group that can start now, or nothing. It answers with an action because everything a pawn does goes through its input, which rolls back. Only pressed actions are offered, not held locomotion (walk, sprint). `AIChaseBehaviour` uses it with `close_in_tag` (`movement.advanced` by default) where it pressed `dash` by name, so a pawn with a grappling hook in that group closes in the same way.
- **Room:** this is one table of 64 for ability rules. Other kinds of tag (damage types, statuses, items) get tables of their own when they're built, as navigation's `NavTags` already has. Masks can grow to two integers (128 bits) if this table ever fills; that changes a few lines in `AbilityManager`, not how designers use tags.
  *(Claude 2026-11-22: ability, effect and nav tags are merged into one tag registry with categories; see [tag spec](../tags/TAG_SPEC.md).)* Ability tags now carry their category: `ability.combat.melee`.
- Still to come, when needed: tags the pawn wears while an ability runs (`state.dashing`), and tags an ability needs or can't have to start (`state.stunned`).

**The interrupt table** *(Claude 2026-11-10, the owner's request)*. "What cancels what" for one pawn, worked out from its abilities' numbers and tags as they are now, so a change made while playing shows at once:
- `AbilityManager.interrupt_rule(starting, running)`: alongside (they don't conflict), cancels (priority at least the threshold, or `cancelled_by`) or blocked, with the reason. The cancelling code and the table share one rule (`_lets_through`), so the table can't disagree with what happens.
- `get_interrupt_table()`: a row per ability that can be running (timed ones and locomotion; an instant action such as Jump has no row, only entries), an entry per other ability. `get_interrupt_table_text()`: one line per row, for a print or a readout.
- It doesn't look at cooldowns or `can_start()`, only at whether the two can overlap.
- Not built yet: an editor panel showing it, and a place to set every ability's numbers at once; the owner and Claude are agreeing how, including changes while playing (a berserk state).

### 8.11 Effects *(Claude 2026-11-10, the owner's design)*

What abilities do to pawns is now **effects**, shaped like Unreal's gameplay effects. The owner's design: ability modifiers are modular and split into instantaneous effects (damage of every type, knockback, lifesteal) and over-time effects (buffs, debuffs, damage over time). On a hit, the effects land on the target pawn, which applies them to itself, so a knockback interrupts through the target's own interrupt system. Effect types are tags, and resistances go by them. Combos come from priority boosts and tags alone, with no gates.

**How it fits together:**
- An **`Effect`** is a Resource (a `.tres` file), so one file tunes every ability that uses it. Its **parts** say what it does, picked from a dropdown in the inspector.
- An ability's **`EffectApplier`** children say which effects it applies, when (on start, on hit) and to whom (the target, itself). The ability itself carries no damage or knockback numbers.
- Each pawn's **`EffectManager`** (a default part) applies effects to its own pawn, with its own resistances, and keeps the over-time ones in a rolled-back list.
- **Who decides:** do-once parts change things only on the authority (the server, or offline), as hits always have; clients get the results in snapshots. Held parts work on every machine from the rolled-back list, so a client predicting its own pawn agrees with the server.

**Classes** (in `assets/scripts/effects/`):
- **`Effect`** (Resource):
  - `effect_name`; `tags` (effect tags); `is_harmful` (on: resistances apply and invulnerability stops it; off: it gets through both).
  - `duration_seconds`: 0 is instant (parts once, then gone); above 0 is over time.
  - `period_seconds`: an over-time effect's do-once parts run when first applied, then every period while it lasts. A 3 s poison with a 1 s period runs at 0, 1 and 2 s.
  - `stacking`: `REFRESH` (time starts again), `ADD_STACK` (one more stack up to `max_stacks`, and time starts again; parts count once per stack), `IGNORE` (the second does nothing).
  - `parts`: the list, run in order.
  - `get_id()`: what the active list stores, the same on every machine: from the file path, or else `effect_name`. `register()` makes it findable on this machine; two different effects with one id is an error. The AbilityManager registers every effect its abilities can apply, which covers every pawn on every machine.
  - `make_damage(amount, tags)` and `make_knockback(speed, ticks, hop)`: instant effects for hits made in code (a trap, a test).
  - `planned_change(stat)`, `has_tag(tag)`, `has_held_parts()`, `describe()`.
- **`EffectPart`** (Resource): the base for parts. A **do-once** part overrides `apply_once(application)`; a **held** part returns true from `is_held()`. Parts keep no state while playing, because one part is shared by every pawn its effect lands on.
  - **`StatChangePart`** (do once): `stat`, `amount`. Health −20 is damage, +15 a heal. On a harmful effect a negative amount is reduced by the resistance (a weakness adds to it); a heal is never changed. Health taken adds to the application's `damage_dealt`.
  - **`KnockbackPart`** (do once): `speed`, `ticks` (written for 60 a second), `hop_speed`. Starts the target's own `KnockbackAbility`, so its interrupt rules decide: a swing is cancelled, a dash isn't. Along the hit's direction, or straight back with no hit.
  - **`LifestealPart`** (do once): `fraction`, `stat`. Gives the source that share of the damage this application has dealt so far, so it goes after the damage part.
  - **`StatModifierPart`** (held): `stat`, `add`, `multiply`. The stat's value is (base + every add) × every multiply while they last, and goes back to its base when they end. Stacks count again (×0.7 twice is ×0.49). Lowering Health's most below what the pawn has brings what it has down too.
  - **`AbilityPriorityPart`** (held): `ability_tag` (an ability tag), `number`, `amount`. The three numbers are kept apart (the owner's call): `PRESS_PRIORITY` (which ability a press picks), `INTERRUPT_PRIORITY` (how hard it cancels), `INTERRUPT_THRESHOLD` (how hard it is to cancel; below 0 makes it easier, such as a mage who's easy to interrupt). It reaches every ability on the pawn in that tag group.
  - **`ResistancePart`** (held): `tag` (an effect tag), `amount`. Adds to the pawn's resistances while it lasts.
- **`EffectApplication`** (plain data): one effect being applied once: `effect`, `target`, `source`, `source_ability`, `hit`, `stacks`, `resistance`, and the result `damage_dealt`. Made by the EffectManager and handed to each do-once part.
- **`EffectApplier`** (node, a child of an ability): `trigger` (`ON_START` to its own pawn, on every machine including replays, so an over-time effect from it is predicted; `ON_HIT` on the server), `applies_to` (`TARGET` or `SELF`, for on hit), `effects`. Collected once by the AbilityManager into the ability's `on_start_effects`, `on_hit_effects` and `on_hit_self_effects`.
- **`EffectManager`** (a pawn part, `pawn.effect_manager`, in `assets/scenes/pawn/parts/EffectManager.tscn`):
  - `apply_effect(effect, source, source_ability, hit)`: a dead pawn takes nothing. A harmful effect does nothing while the pawn is invulnerable, or if its resistance is 1 or more (immune). Instant: its do-once parts run now. Over time: it goes in the active list, or its stacking rule decides; the first time, its do-once parts run now. Do-once parts run in order; when Health reaches 0 the pawn dies (`Pawn.health_ran_out`) and the rest are skipped. Health taken from a source adds threat in this pawn's AI memory, as hits did.
  - `apply_effects(list, ...)`, `take_hit(hit)` (fills in `hit.damage_dealt`).
  - `tick_effects()`: called by the pawn each tick before its abilities. Times count down, ended effects stop holding at once, periods come round.
  - `has_effect`, `get_stacks`, `get_ticks_left`, `get_active_effects()` (for readouts: effect, ticks left, stacks, source), `remove_effect`, `remove_with_tag(tag)` (a cleanse), `remove_all()` (the pawn does this when it dies).
  - `resistances` (inspector): effect tag → amount. An effect's resistance is every resistance whose tag is one of its tags or a level above one, added up: 0.2 against `damage.elemental` and 0.3 against `damage.elemental.fire` make 0.5 against fire. Negative is a weakness. `resistance_to(effect)`.
  - `ability_bonus(ability, number)` and `has_ability_bonuses()`, which the AbilityManager asks.
  - `max_active_effects` (16): a new over-time effect past it is refused, with a warning once.
  - Signals `effect_applied(effect, application)` and `effect_ended(effect)`.
  - **Rollback:** the active list is one `PackedInt64Array`, `active_effects`, five numbers per effect: id, ticks left, ticks to the next period, stacks, source (an entity id online, else an instance id). Empty, which most pawns are, it costs almost nothing in snapshots. What the held parts add up to (stat values, ability numbers, resistances) is worked out from the list whenever it changes, at once when this script changes it and on the next tick after a rollback loads it, so it needn't roll back. A pawn with effects on it doesn't rest.
- **`EffectTags`**: effect type tags, such as `damage.elemental.fire`, with the same rules as `TagRegistry` and `NavTags` and their own 64 bits, declared in `resources/effect_tag_declarations.tres` (`damage.physical`, `damage.elemental.fire`, `damage.elemental.frost`, `damage.poison`, `heal`, `buff.combo`, `debuff.slow`). Constants for code (`EffectTags.DAMAGE_PHYSICAL`), and the tag picker offers them as dropdowns on an Effect's `tags` and a ResistancePart's `tag`.
  *(Claude 2026-11-22: `EffectTags` is gone: effect tags are the `effect` category (`effect.damage.elemental.fire`), merged into one tag registry with categories; see [tag spec](../tags/TAG_SPEC.md).)*

**What changed elsewhere:**
- **`HitInfo`** carries `effects` (for the target) and `attacker_effects` (for the attacker, once the hit lands) instead of `damage`, `knockback_speed`, `knockback_ticks` and `knockback_hop`. `damage_dealt` is filled in when it lands; `planned_damage()` reads the effects before (the swing's debug label uses it).
- **`MeleeAttackAbility`** lost `damage`, `knockback_speed`, `knockback_ticks` and `knockback_hop_speed`; a hit hands over its on-hit effects. A swing with none warns once. The default swing's are `resources/effects/swing_hit.tres`, with the old numbers (20 damage, 6 m/s for 10 ticks, a 2 m/s hop), in an `OnHit` child of `MeleeAttack` in `AbilityManager.tscn`.
- **`Pawn._take_hit`**: the AI notes the hit, the EffectManager applies its effects, `hit_received` goes out, then the attacker gets the attacker effects. Damage, threat and knockback moved into the effects. `Pawn.health_ran_out(hit)` (new) starts death. A pawn with no EffectManager isn't affected by hits.
- **`AbilityManager`** adds what effects hold when it compares numbers: `press_priority_now`, `interrupt_priority_now` and `interrupt_threshold_now` (new, public). `_lets_through`, the interrupt table and `action_for_tag` use them. On-start effects are applied when an ability starts. A press waiting in a buffer counts as a press of its action, so when the wait ends every ready ability on that action competes, including the one that just finished; with no jitter and no boost the choice is the same as before. `_any_jitter` is gone: a press always compares.
- **Tags:** `combo.second` and `combo.finisher` ability tags (`Tags.COMBO_SECOND`, `Tags.COMBO_FINISHER`).

**The combo** (`faction_abilities.tscn`), the owner's design: the basic attack's cooldown and its priority boosts together make the input timings.

| Ability | Tag | Priority | Interrupt priority / threshold | On start | On hit |
|---|---|---|---|---|---|
| MeleeAttack | | 10 | 15 / 15 | boost `combo.second` +20 for 0.6 s | 20 damage, 6 m/s push |
| SecondSwing | `combo.second` | 0 | 10 / 15 | boost `combo.finisher` +40 for 0.6 s | 12 damage, 4 m/s push |
| FinisherSwing | `combo.finisher` | −10 | 10 / 20 | | 30 damage, 9 m/s push |
| HeavyAttack (right mouse) | | 0 | 15 / 15 | | 35 damage, 11 m/s push |

- Clicking again quickly gives swing, second, finisher; slowly, swing, swing.
- A click during a swing can't cancel it (10 against 15), so it waits in the buffer (0.15 s) and the next swing starts when this one ends.
- MeleeAttack has no cooldown in the faction arena (`FactionArenaSample._debug_cooldowns`), so the boosts alone decide.
- An alternate-button attack tagged `combo.second` would be boosted by the swing too, so chains can cross buttons.
- An ability without a boost can still start when it's the only one ready. That's by design: no gates except an explicitly designed combo.

**Tests:**
- `effects/tests/effect_selftest`: tags, damage, resistances adding up across levels, weaknesses, immunity, heals, lifesteal, a hit's `damage_dealt` and attacker effects, invulnerability, death mid-effect; slows that hold and end, max Health, poisons that tick and kill, stacking, cleanses, a full list; the three ability numbers and the interrupt table; a rollback loading the list.
- `attack_request_selftest`'s combo test replaces the follow-up test.
- `rollback_coverage_selftest` now watches the EffectManager and puts an over-time slow and a self boost in its fight. It also keeps each pawn's values apart: both pawns shared one key before, which hid changes on the first. That found `MeleeAttackAbility._hit_this_swing`, which is server-only and listed with why.
- The tests that built hits by hand use `Effect.make_damage` and `Effect.make_knockback`.

**Not built yet:**
- statuses changing what blocks what (lockout bitmasks)
- effects that last until removed
- on-kill and on-end triggers
- effects changing hit shapes
- the tuning panel

### 8.12 Toy visuals: models, waddling and a floating sword *(Claude 2026-11-12, the owner's request)*

The owner's aesthetic: "playing with my toys". Figures hop and rock instead of walking with legs, and the weapon is a separate toy floating beside them, swooping through each swing. Visual only: nothing here is simulated or rolled back.

**Models** (Kenney packs, CC0), one per faction in the faction arena, each on a round base in its team's colour like a figurine's stand, so the factions read apart (the orc and zombie are both green):

| Faction | Model | Base |
|---|---|---|
| Players (team 0) | `character-knight`, copied into `assets/3d/miniCharacters/` | gold |
| Red goblins (team 1) | `character-orc`, from `assets/3d/miniDungeon/` | red |
| Blue goblins (team 2) | `character-zombie`, copied into `assets/3d/miniCharacters/` | blue |

Every Kenney character is rigged, with about 20 animations (idle, walk, sprint, jump, die, `attack-melee-right` and more), unused for now: the waddle fits the look better. The pawn's capsule collision is unchanged; the faction scenes hide the capsule mesh and the facing marker.

**Classes** (in `assets/scripts/visuals/`):
- **`ToyWaddle`** (Node3D, under the pawn's `Visual/Model`): makes the model from `toy_scene` at `toy_scale` (2.2), turned round to face the pawn's forward (`turn_model_round`: Kenney's characters face +Z), holds the first frame of `pose_animation` (`idle`, arms down), and adds the base (`stand_color`, `stand_radius`). Each rendered frame it reads the pawn and moves only itself, pivoting at the feet:
  - walking: rocks side to side (`rock_degrees`, 10) and hops (`hop_height`, 0.09 m) once per step, `steps_per_metre` (1.6) steps per metre, so a step always covers the same ground; leans forward (`lean_degrees`); up to one and a half times as much when sprinting (`walk_speed` is full walking speed, 5)
  - standing: a slow breathing bob (`breathe_height`, `breathe_rate`)
  - dashing: leans hard forward; knocked back: tips back; in the air: tilts back a little (`dash_lean_degrees`, `knockback_tilt_degrees`, `air_tilt_degrees`)
  - dead: falls over onto its side (`death_fall_degrees`, 90), and stands back up when revived
  - its speed comes from how fast the drawn model moves, not the pawn's velocity, so pawns drawn from snapshots on a client waddle too.
- **`FloatingSword`** (Node3D, under the pawn's `Visual`, placed in world space each frame): makes the sword from `sword_scene` at `sword_scale` (2.2, about 1 m). It hovers at the pawn's right, chest high, bobbing (`hover_side`, `hover_height`, `bob_height`, `bob_rate`, `hover_lean_degrees`). During any running `MeleeAttackAbility`:
  - windup: it swings back to a little before where the hit starts (`windup_pull_back`)
  - hit ticks: its blade points from a pivot at the chest (`swing_pivot_height`) through each spot the hit checks, edge first, its grip `grip_distance` (0.5 m) out from the pivot. It uses the swing's own `hit_offset_at()`, so what you see is what hits.
  - recovery: it drifts back to hovering
  - dead: it drops to the ground beside the pawn
  - after a swing it rests on the side the sweep ended on, so the combo's swings alternate: the first swing ends at the pawn's left and the sword hovers there, the second sweeps from there to the right. A chop ending straight ahead leaves it where it was. After `return_seconds` (0.8) with no swing it goes back to the right, round the front of the pawn over `side_change_seconds` (0.35) *(Claude 2026-11-12, the owner's request)*
  - it follows the swing exactly, with no lag, and glides only when what it shows changes at once (a swing cancelled, a new one starting, dying), over `settle_seconds` (0.12). Its progress comes from the swing's rolled-back timer plus the tick driver's interpolation fraction, so it's smooth between ticks and other pawns' swings show on clients.

**Swings that rise and fall:** `MeleeAttackAbility` has two new settings, `height_at_sweep_start` and `height_at_sweep_end`: how far above or below `hit_height` the hit area is at the start and end of the sweep, moving in a straight line between. Both 0 by default, so swings stay level as before. The hit checks' spacing counts the drop too, so a fast chop leaves no gaps. New: `hit_offset_at(progress, facing)`, `windup_length()`, `hit_length()`. In the faction arena:

| Swing | Sweep | Heights (start → end, from hit_height 1.0) |
|---|---|---|
| MeleeAttack | right to left, 100° | +0.6 → −0.3: a diagonal slash down |
| SecondSwing | left to right, 100° | −0.4 → +0.6: a rising backhand |
| FinisherSwing | 12° | +1.3 → −0.8: an overhead chop |
| HeavyAttack | 160° | level: a spin |

The finisher's narrower sweep (it was 140°) means it hits a strip in front instead of a wide arc: the owner's request for vertical attacks.

**A turn speed for attacks** *(Claude 2026-11-12, the owner's request)*: a swing no longer snaps to where the pawn looks when it starts. It turns there during its windup at `windup_turn_degrees_per_second` (720 by default: about 96° over an 8-tick windup), then holds still while it can hit, as before. So a target behind the pawn needs a turn first; the AI faces its target while chasing, so it rarely matters for goblins. `attack_feel_selftest` checks it.

**Ten times the Health in the faction arena** *(Claude 2026-11-12, the owner's request)*: 1000 instead of 100, so fights last long enough to watch how the AI groups up. A sample setting (`ArenaSample._health_multiplier()`, 10 in `FactionArenaSample`), applied to every pawn as it spawns on every machine; the base and the plain arena keep 100.

**Fixed the same day:** the AI's sight refresh (`SightSense.refresh`) and the arena's readout cast the current target to a Pawn without checking it still existed. A goblin whose target's body a spawner had just removed hit a script error, which stopped the game in the editor. Both check `AIContextComponent.has_target()` first now, and `ai_perception_selftest` frees a target and refreshes to prove it.

**Tests:** `visuals/tests/visuals_selftest`: each faction scene makes its model, base and sword with the capsule hidden; no waddle standing, a waddle walking; falling over and the sword dropping when dead; the sword at the pawn's right when hovering, pointing through the hit's spots during a chop (within 25°; about 8° measured), and back afterwards; the heights moving the hit area, level by default, and the spacing of a fast chop's spots.

**Not built:** the built-in animations, hit flashes, sounds, shadows and lighting work, models for the base `pawn.tscn` (it keeps its capsule), a shield or other weapons.

### 8.13 Getting unstuck: kill yourself, and a kill floor *(Claude 2026-11-12, the owner's request)*

Both kill through the effect system, so the usual death follows: the Death ability runs, a player comes back at a spawn point after `SpawnManager.player_respawn_seconds`, and a spawner's pawn is replaced.

- **`kill_self.tres`** (`resources/effects/`): an instant effect, not harmful, with one `StatChangePart` taking 1,000,000,000 Health, so all of it. Not harmful means invulnerability and resistances don't stop it.
- **`KillSelf`** (in the default `AbilityManager.tscn`, so every pawn has it): a plain `AbilityBase` on the new `kill_self` action, instant, with an on-start `EffectApplier` applying `kill_self.tres` to itself. It has no category, so nothing locks it out, and it works mid-dash. The AI never presses it. Like every do-once effect, it only takes Health on the authority, so a client's press reaches the server through its input and the death comes back in a snapshot.
- **`kill_self`** is a new action, at the end of `resources/input_actions.tres`, so the other actions' bits don't change. The arena samples bind it to **K** (`ArenaSample.KILL_SELF_KEY_ACTION`, added to the InputMap at runtime because the project's input map is in `project.godot`).
- **`KillFloor`** (`world/KillFloor.gd`), like Unreal's "kill Z": a Node3D whose height is the floor. On the authority, every `check_every_ticks` (10), after every pawn has simulated, any living pawn below it gets `kill_effect` (`kill_self.tres` by default). A pawn with no Health or no EffectManager can't die there and is warned about once. Both arenas have one at −40 m (their hills reach about ±12).
- **Tests:** `world/tests/kill_floor_selftest`; `fight_selftest`'s kill-self check.
- **Why a pawn fell through the world while its player was away isn't known yet.** The kill floor makes it harmless, but the cause is worth finding. *(Claude 2026-11-12: looked for and not reproduced. A probe left the player idle, headless: 50 game minutes of the faction arena offline (453 deaths, 51 of them the player's), 15 minutes as Host, 15 of the plain arena, and about 3 minutes in real time with random 0.1 to 1.5 s freezes. No pawn fell, or even sank 12 cm into the ground. Not covered: a real window (meshes, the mouse, the editor's debugger), and joining as a client.)* *(Claude 2026-11-13: the owner remembers it happening in a networked game, not offline, so a host and a joined client were run as two processes, both players idle and the check running on both machines: 8 minutes at no ping (13 player deaths), 8 at a fake 150 ms ping (17), and 3 with the client's chunk building slowed right down (3). No falls on either machine. Knockback only sets velocity, which the pawn's one `move_and_slide` uses, so it never places a pawn directly; only respawns, `TerrainBodyLifter` and a client's rollback do. Still not covered: real windows.)* *(Claude 2026-11-13, later: and in real windows, a host and a client side by side for 9 minutes with the players' Health at 100, the owner's idea, so they respawned often: 60 player deaths and respawns, no falls on either machine. Found on the way, by the owner: started with `--host` on the command line, the faction arena gave the host's player the plain `pawn.tscn` (a capsule), because `ArenaSample._ready` read the command line before `FactionArenaSample` registered its scenes. It reads it deferred now. The Host button was never affected.)*
- **Fall reports** *(Claude 2026-11-12)*: so the next fall says what happened, `KillFloor.report_falls` (on by default) puts a warning in the Debugger for each pawn it kills: where it fell, where it was last standing and how long before, how fast it was moving then, and whether ground is built where it fell. Built ground means it went through solid ground, a physics problem; no ground means it went off the edge of the loaded world, a streaming problem. Each check remembers where every pawn was last standing (`_last_on_ground`, rebuilt every check, so pawns that are gone drop out). `kill()` now returns whether the pawn got the effect, and only those are reported, so a pawn that can't die isn't reported on every check. `fall_report()` makes the text, and the test reads it.

**Editor warnings cleared the same day:** everything the owner's Debugger listed from game code: integer divisions marked as intended (`@warning_ignore("integer_division")`), names that clashed with functions or signals renamed (`tick`, `start`, `on`, `ready`, `ease`), and "this if that else the other" with two different types made the same. 29 remain in test scripts, shown only when those tests run, and 22 in legacy files, which aren't changed.

### 8.14 Faction arena: teams of 8, and soldiers on the players' team *(Claude 2026-11-13, the owner's request)*

- **`team_size`** on `FactionArenaSample` (8; the goblin spawners kept 4) is how many each team has. The red and blue spawners are set to it when the spawners start.
- **Soldiers:** a new `AllySpawner`, 12 m east of the middle and facing it, keeps `team_size` minus the number of players alive. With 1 player that's 7, with 3 players 5, and with `team_size` players or more, none. `faction_ally.tscn` is the red goblin's scene on team 0: the same AI and abilities, with Kenney's soldier on a pale gold base (`assets/3d/miniCharacters/.../character-soldier.glb`, CC0, copied from the owner's Kenney folder). The count is worked out again when a player joins or leaves (`_players`, `_update_team_sizes()`). A joining player doesn't remove a soldier: the next soldier to die isn't replaced.
- **NPC or player:** the arena used to treat every team-0 pawn as a player's. `ArenaSample._is_npc(pawn)` decides now: by team in the plain arena, by scene in the faction arena (only `faction_player.tscn` is a player's). It picks the readout (an NPC's, or the smaller player one) and what Tab treats as an NPC to possess. Kills and deaths in the status line still go by team.
- **Health:** back to the usual 100 for everyone; the faction arena's `_health_multiplier()` (10) is gone.
- **Found on the way:** started with `--host` on the command line, the faction arena gave the host's player the plain `pawn.tscn`, a capsule. `ArenaSample._ready` read the command line before `FactionArenaSample` registered its scenes, so it reads it deferred now. The Host button was never affected.
- **Test:** `faction_arena_sample_selftest`: 8 red, 8 blue and 7 soldiers, soldiers' readouts, one soldier fewer for a second player.
- **Pawns respawned on top of each other** *(found the same day: the owner saw pawns "perma dashing", and the windowed probe caught two players 0.00 m apart, moving 0.6 m a tick with no velocity)*. Players brought back in the same tick got the same spot. A respawn moves the pawn by setting its position, and physics only sees that after its next step, so the second respawn's free-spot check didn't see the first. Respawns also rolled the same random numbers, because rolls went by `_spawn_count`, which only new spawns add to. Two pawns inside each other are then pushed apart by physics every tick, which isn't velocity: it looked like dashing that never stops, and pushed them into the ground. That's the likeliest cause of the owner's falls through the world in networked games, where two players can die together. With bigger teams at 100 Health it happened all the time. Fixed in `SpawnManager`: every spot it puts a pawn on is claimed for `claim_ticks` (2) ticks and counts as taken within twice `clearance_radius`, and every roll has its own random numbers (`_roll_count`). Test: `spawn_manager_selftest`, "two players brought back in the same tick", which fails without the fix (0.53 m apart). Two pawns spawned fresh in the same tick were already fine: physics sees a new body at once.


### 8.15 Parry, heroes and the mass battle *(Claude 2026-11-15, the owner's request)*

**Parry (`ParryAbility`)**
- **Starting it:** the new `parry` action (F in the faction arena and the mass battle, added at the end of `input_actions.tres`) starts it. It's tagged `combat.parry`, added at the end of the tag declarations.
- **Timing:** it runs 0.35 s, then cools down 1.5 s.
- **While it runs:** it turns the pawn toward its look direction at up to 900°/s, and locks out movement and combat.
- **Interrupts:** it can't cancel the pawn's own swing (priority 10 against a swing's 15). A knockback or a dash cancels it (threshold 20).
- **What it blocks:** while it runs, a hit whose attacker is within `front_degrees` (120, so 60° either side) of where the pawn faces is turned away. `Pawn._take_hit` asks `AbilityManager.parry_hit()` before any effects land; the AI still notes the hit. Hits from the sides and back land as usual.
- **What it does to the attacker:** it gets a hit of its own, from the parrying pawn, carrying the parry's ON_PARRY effects. This is a new third `EffectApplier` trigger, added at the end so saved scenes keep their numbers. TARGET goes on the attacker, SELF on the parrying pawn. In the samples it's `parry_knockback.tres`: speed 12, 18 ticks and a 4 m/s hop, about twice a swing's. It goes through the attacker's usual hit path, so its AI notices and the knockback cancels its swing.
- **No ping-pong:** a parry's own hit can't be parried, so two pawns parrying each other don't bounce hits forever.
- **The `parried(hit)` signal** goes out on the server for each hit turned away.
- **Debug visual** (`AbilityDebugDraw`): a see-through curved shield as wide as the front, on the pawn's model so it turns with it, fading over the run. A parried attacker gets a bright flash labelled PARRIED. The `FloatingSword` guards in front of the chest while a parry runs.
- **The AI's parry (`AIParryBehaviour`, score 0.97, presses parry):**
  - **The problem:** ordinary decisions come every 15 ticks, longer than a swing's 8-tick windup, so a parry chosen at the next decision would usually be late.
  - **The warning:** when a swing starts on the server, `MeleeAttackAbility` (`warns_targets`, on by default) does one sphere query for enemies within its reach. It tells those within the sweep's width plus 30° of where it will face when its hit starts (`Pawn.notice_incoming_attack`).
  - **Facing at the hit:** that's its facing turned toward its look direction as far as the windup's turn speed allows. A knockback can leave an attacker turned away, and a warning using the starting facing missed half the swings in the test.
  - **The decision:** the pawn's AI notes the swing (`AIContextComponent.note_incoming_attack`) and asks for a decision at once.
  - **The roll:** the behaviour rolls `parry_chance` (0.3) once per swing, from the swing's start tick and the attacker. It looks at the attacker, presses parry, and finishes two ticks later.
  - **In the samples:** every faction NPC has it (`faction_goblin.tscn`, so blue goblins, soldiers and heroes too).
- **Tests:** `abilities/tests/parry_selftest` (14 checks, including the AI parrying 4 of 4 swings at chance 1 and none at chance 0).

**Going to a point (`AIGoToPointBehaviour`)**
- **What it does:** walks to the nearest node in a Godot group (`point_group`, `rally_point` by default), like Unreal's target points, so pawns spawned at any time find it.
- **When:** allowed in Idle, scoring 0.15 against Wander's 0.1. So an idle pawn marches, fights what it meets, and once within `arrive_radius` (15 m) it isn't available any more and Wander takes over.
- **How it walks:** in legs of at most `leg_metres` (30), since nav is only built near streaming sources and a short path exists where a long one might not yet. A leg that can't be walked is tried 5 m shorter. Each pawn keeps to its own side of the straight line, up to `spread_metres` (6), so a crowd marches as a band.
- **In the samples:** every faction NPC has it. Levels without a rally point, such as the faction arena, aren't affected.
- **Test:** `ai/tests/ai_go_to_point_selftest`.

**Heroes** (`hero_red.tscn`, and `hero_blue.tscn` and `hero_ally.tscn`, which inherit it, changing only team and model, as the blue goblin does)
- **Body:** the model 1.8 times the size (`toy_scale` 3.96) and the sword 1.5 times. The collision capsule is 1.5 times too (radius 0.6, height 2.7), the owner's call, to see how a bigger body behaves; nav is still built for the normal pawn size.
- **Stats:** their own `StatManager` in the scene (PawnInitializer skips a part the pawn already has): 1000 Health, MoveSpeed 4.25 and SprintSpeed 7.65 (15% slower).
- **Swings:** 0.3 m more reach, with `hero_*_hit.tres` effects doing 1.5 times the damage and knockback.
- **Chunk source:** `ai_loads_chunks` is on, with `streaming_load_distance` 160. *(2026-11-16, pawn M2: now `keeps_world_loaded`, a flag; the 160 m is the level's game-wide setting, `PawnDefaultsRes.world_load_distance`.)*

**The mass battle (`mass_battle_sample.tscn`, `MassBattleSample.gd`, extending the faction arena)**
- **Teams:** `team_size` 50 a faction, changed while playing with = and - (by 10).
- **Ground:** 64 m chunks and 160 m load distances, against 128 m and 320 m elsewhere, so a spread-out level fits.
- **Spawners** *(Claude 2026-11-23: now four factions 90° apart, spawning 40 m out by default, a quarter of each faction archers; see `MassBattleSample.gd`)*: three faction spawners 300 m from the middle, 120° apart, each with a `StreamingSource` child, so its ground stays loaded wherever the players are. Each has a hero spawner beside it that brings its hero back 30 s after it dies.
- **The middle:** a `RallyPoint`, and a `CentreSource` that C switches on and off. With it on, the spawners' ground and the middle's meet. With it off, the AI in the middle freezes once its ground unloads, unless a hero or player is near.
- **Switches:** H switches the heroes' sources, V shows the middle from above (the camera only), and F4 the `PerformanceOverlay` (`assets/scripts/debug/`). *(Claude 2026-11-16: the overlay is gone; F4 is now diagnostics v0's timings panel, docs/diagnostics/DIAGNOSTICS_SPEC.md.)*
- **What the overlay shows:** frame times, a tick by phase against its budget, time in the physics frame outside the ticks, dropped ticks, pawns (frozen, dead), chunks, and each team's living pawns and the switches.
- **Off by default:** readouts and debug shapes (F3). The AI debug timeline isn't recorded here, through a new `ArenaSample._records_timeline()`, since it writes every NPC's text each tick.
- **Where the player starts:** at the players' spawner, 285 m out.
- **Tests:** `samples/tests/mass_battle_sample_selftest` covers the layout, the teams filling with heroes, the march, H, C freezing and unfreezing a goblin in the middle, and a pawn sprinting and dashing for 20 s into unloaded land without once running off built ground (133 m, about 6.6 m/s).
- **Measuring:** `samples/tests/mass_battle_measure.tscn` (`-- --size=N --seconds=S`, add `--tick-rate=30`) prints a row every 10 s of game time.
- **Found on the way:**
  - **Faction arena soldiers' facing:** the faction arena's AllySpawner faced away from the middle (a `.tscn` turn is written row by row); fixed.
  - **Nav is the biggest cost outside the ticks:** with 33 pawns a tick was about 2 ms, but the physics frame 8. Switching nav ticking off took it to 4.
  - **Heroes fell through the world when their source was switched off** *(the owner saw pawns fall through when chunks unloaded)*. The AI switch-off only watches pawns without a source of their own, since one with a source always has ground. Switching `Pawn.ai_loads_chunks` (the H key) added or removed the source but never told the switch-off, as possession and spawning do. So a hero with its source off was never frozen: it walked on where its ground unloaded and fell. The setter now calls `_refresh_ai_activity()` too. `mass_battle_sample_selftest` checks a hero with its source off freezes in the middle when the ground goes, and fails without the fix. The kill floor's report named it correctly: "No ground is built where it fell, so it went off the edge of the loaded world."

**Measured, 2026-11-15** (`mass_battle_measure`, the owner's PC, headless so nothing drawn, offline, 150 s of game time each: the march, then the fight from about 65 s). Each row gives the range over its 10 s rows. "Tick" is TickDriver's phases; "physics frame" adds the physics engine, nav and other nodes' physics work, and is what has to fit in the budget.

| A faction | Pawns | Tick rate | Tick, marching | Tick, fighting (worst 10 s) | Physics frame, fighting (worst single frame) | Outside the ticks | Budget |
|---|---|---|---|---|---|---|---|
| 50 | 153 | 60 | 10–11 ms (59–66%) | 11–12 ms (71%) | 14–19 ms (24) | 3–7 ms | 16.7 ms |
| 75 | 228 | 60 | 15–17 ms (91–101%) | 13–19 ms (114%) | 16–26 ms (30) | 3–9 ms | 16.7 ms |
| 100 | 303 | 60 | 19–20 ms (111–122%) | 19–24 ms (142%) | 23–31 ms (35) | 3–10 ms | 16.7 ms |
| 100 | 303 | 30 | 21–22 ms (61–67%) | 21–28 ms (84%) | 24–36 ms (42) | 3–12 ms | 33.3 ms |

- **The edge at 60 ticks a second is about 50 a faction** (150 pawns): the whole physics frame is then at the budget when fights start. 75 a faction is over it at the first clash, and 100 is over it all the time, by up to about 1.9 times. That matches pawn spec 12.1's estimate of about 150 to 210.
- **At 30 ticks a second, 100 a faction fits,** with the tick at about two thirds of its 33 ms and the worst frames at the first clash just over.
- **A tick costs about the same at 30 as at 60**, a little more in input and AI, since AI timings are in time, not ticks. So a second costs about half as much.
- **Where it goes:** simulate (abilities and `move_and_slide`) about half, input and AI about a quarter to a third, recording 2–3 ms. The busiest moment is the first clash, when every faction arrives at once: about 15–25% above marching.
- **Outside the ticks** is 3–12 ms, mostly nav: tile building around moving sources (heroes, the player) and the AI's path searches. It rises during fights, when every pawn asks for paths.
- **Chunks** settle at about 116–120 built (64 m) with nothing waiting, and chunk building costs nothing once the level is loaded. Nothing froze, because the centre's source was on. Freezing is checked in the self-test and by hand (C and H).
- **Not measured yet:** a windowed game (rendering 300 toy figures and their swords), and over a network (snapshots of 300 pawns with no delta compression yet).

### 8.7 Step 10: Health, damage and death (built 2026-11-09)

The owner's call: there's no health manager. Health is a stat, and death is an ability.

**Health:**
- It's a `Stat` with the new `changes_during_play` setting. Its `value` (100) is its most, and its `current` goes from 0 up to that.
- `current` starts full, is rollback state listed by `StatManager`, and reaches clients in snapshots.
- Only the server changes it, with `StatManager.change_current(&"Health", amount)`. `Pawn.get_health()` reads it.

**Damage:**
- `HitInfo.damage`; MeleeAttack's `damage` is 20. *(Claude 2026-11-10: replaced by effects, 8.11: the swing's on-hit effect `swing_hit.tres` takes 20, and the steps below are its parts, applied by the target's `EffectManager`. `HitInfo.damage_dealt` says what a hit took.)*
- `Pawn.receive_hit()`, on the server, in this order:
  1. The AI notes the hit (`AIContextComponent.note_hit`), which wakes a decision.
  2. Memory adds threat to the attacker's entry: damage × `AIMemory.threat_per_damage` (0.01).
  3. Health goes down. At 0 the pawn dies, and the rest is skipped.
  4. Knockback starts.
  5. `hit_received` goes out.
- A dead pawn, and a client, ignore hits.

**`DeathAbility`** (in the default `AbilityManager`):
- **Started when Health reaches 0.**
- **Locks out** movement, combat and utility, so Walk stops steering and the body slows to a stop.
- **Interrupts:** priority 1000 cancels whatever was running, and threshold 1000 means nothing cancels it.
- **It keeps itself running while Health is 0.** `Pawn.revive()` refills Health, and it ends on its next tick.
- **While it runs, `Pawn.is_dead()` is true:** *(Claude 2026-11-09, scaling spec 6.1: and `Pawn.dead`, a plain value the ability keeps current through its timer, so rollback updates it too; C++ reads it instead of calling `is_dead()`.)*
  - the pawn ignores its input and its AI, whose running behaviour stopped with the reason "died"
  - other pawns' sight skips it, in both memory stores
  - memories forget it on their next pass
- **`Pawn.died(pawn, hit)`** goes out once.
- **What the base doesn't decide:** the body stays where it falls. Removing it, a death animation or respawning are game rules. *(Claude 2026-11-10: the optional spawning pieces do the usual ones: `PawnSpawner` removes its own pawns' bodies and replaces them, and `SpawnManager` brings players back. See 8.9.)*

**Being hit, as a state rule** (10.6):
- `AIAwarenessState` gained `hit_within_ticks` and `attacker` (`ANY`, `KNOWN`, `UNKNOWN`).
  - Combat: hit within 120 ticks by an attacker in memory.
  - Alert: hit within 300 ticks by one that isn't.
- There's no damage sense and no memory entry for an unknown attacker: the context keeps `last_hit_from`. Look Toward and Investigate head there within `hit_memory_ticks` (300) when nothing in memory is half-noticed. Once the pawn looks, sight usually finds the attacker.

**New:** the `status.dead` tag, added at the end of the list.

**Tests:** `abilities/tests/fight_selftest` (22 checks):
- Health and what rolls back
- five hits kill, `died` goes out once, a hit on a dead pawn does nothing
- a dead pawn ignores input and abilities
- revive
- a client ignores hits
- an unknown attacker gives Alert, and Look Toward turns to see it
- a known attacker gives Combat, and threat is added
- a dead pawn is forgotten
- a goblin fights an intruder to the death, then leaves Combat

**Not built:**
- other ways to take damage (a ranged attack, a hazard)
- healing abilities
- the base removing bodies
- shields and resistances *(Claude 2026-11-10: resistances are built, 8.11)*

---

### 8.16 Hits and death on the AbilityManager *(Claude 2026-11-16, pawn M3, the owner's call: gameplay signals on the manager that processes the action)*

- **Moved from `Pawn` to `AbilityManager`:**
  - `receive_hit`, the hit queue and its delivery after simulate (15.4)
  - `health_ran_out`, `revive`, and starting the Death ability
  - the signals `hit_received` and `died`
- **New: `hit_arrived`.** It's sent when a hit reaches a pawn that isn't dead or invulnerable, before a parry can turn it away. `AIContextComponent` listens and notes the hit, as `Pawn._take_hit` used to do for it.
- **Death clean-up is each part's own.** On `died`:
  - the `EffectManager` ends every effect
  - the `AIBehaviourManager` stops the running behaviour
  - the `ControllerManager` makes its AI controller let go
  
  `Pawn._die` used to do all three. Each part finds the AbilityManager among its siblings when it's ready.
- **A swing's warning** goes straight to the target's `ai_context.note_incoming_attack` (was `Pawn.notice_incoming_attack`).
- **What stays on the pawn:** the `dead` flag, `is_dead()` and `get_health()`, which only read data.
- **Callers:** `pawn.ability_manager.receive_hit(hit)`, `pawn.ability_manager.died.connect(...)`, and so on. A pawn with no AbilityManager can't be hit.

### 8.17 Input and possession on the ControllerManager *(Claude 2026-11-16, pawn M4, the owner's call)*

- **Moved from `Pawn` to `ControllerManager`:**
  - the input: `move_input`, `held_actions`, `look_yaw`, `look_pitch`, `view_ticks_behind` and `previous_held_actions`
  - `apply_input`, `is_action_held`, `was_action_pressed` and `clear_input`
  - the end-of-tick bookkeeping (`finish_tick`)
  - whose input is decided here (`decides_own_input`)
  - whether a player has the pawn: `has_player`, `set_has_player` and the `possession_changed` signal
  - the server's checks on a client's input: `sanitize_network_input`, `_network_input_missing`, and the `missing_input_*` settings
- **The ControllerManager stays optional,** and PawnInitializer adds it by default. A pawn without one has no input and no player: it stands still and can't be possessed.
- **Rollback:** `pawn.tscn`'s TickStateComponent lists `ControllerManager:move_input` and the rest. Input sent by clients is keyed the same way, and `sanitize_network_input` takes either the full keys or the plain names.
- **`NetworkEntity.input_owner`:** the node its two input hooks go to. The ControllerManager sets itself when it's ready; other entities keep the parent, as before.
- **Abilities read input through helpers on `AbilityBase`:** `move_input()`, `look_yaw()`, `view_ticks_behind()`, `held_actions()` and `previous_held_actions()`. These give "nothing pressed" without a ControllerManager.
- **Other code reads `pawn.controller_manager` directly.** The pawn keeps no copies or shortcuts.
- **`Pawn.is_simulated_here()`** is public now; it was `_is_simulated_here`.

### 8.18 One camera per player *(Claude 2026-11-16, pawn M5, the owner's call)*

- **The PlayerController owns one `CameraArm`** and moves it to each pawn it takes. It applies that pawn's settings, then brings the arm back, idle, when it lets go. Nothing is created on possession, so `always_has_camera_arm` is gone.
- **The pawn holds only data.**
  - A `CameraMount` node (`camera/CameraMount.gd`) its scene can place under Visual says where the arm attaches, and with which `CameraPreset`. It replaces `Pawn.camera_preset`.
  - Without a mount, the arm attaches to Visual with the default settings.
  - `Pawn.get_camera_mount()` and `get_camera_preset()` read it.
- **A pawn's scene can still place its own `CameraArm`, or a `VirtualCamera` at the eyes.** Those are used as they are, and stay on the pawn.
- **`CameraArm.apply_preset()` and `clear_ignored()`** let the arm take a new pawn's settings and body.

### 8.19 Movement experiments *(Claude 2026-11-16, measured in the mass battle, 50 a faction)*

- **`max_slides` 4 or 3:** no change. Most moves resolve in one or two iterations, and each call costs a fixed ~22 µs.
- **`skip_move_when_still`, now on by default:**
  - **What it does:** an awake pawn standing still skips `move_and_slide`, and still moves on its check ticks so it notices ground going away.
  - **Measured:** 24 to 31 skips a frame at the first clash (about 0.2 ms); none while marching. Skips are counted as `pawn.move_skipped`.
- **Pawn-pawn collision off:** `move_and_slide` −27% and the tick −1.5 ms at the clash, almost nothing while marching. Kept on for now. Off for distant pawns is a rung of the tick driver update's load ladder (the owner's idea).
- **`rebuild_floor_on_rollback`:** gates the zero-length `move_and_slide` a rollback restore does to rebuild Godot's floor flag. It stays on; only clients roll back, and by default only their own pawn.
- **The lever:** fewer calls. That means per-pawn tick steps for distant pawns (the tick driver update), since each call has a fixed cost.

### 8.20 Ability steps: the plan *(Claude 2026-11-16, agreed with the owner over several rounds; being built)*

Defaults here are for testing that things work and feel right. Game balance isn't the aim yet: every number is a setting, for designers to dial in later.

**1. What an ability is now**
- An ability stays the unit that owns the rules: starting on a named action, priority, cooldown, the interrupt table, tags and effects.
- It can be built from **optional `AbilityStep` child nodes**. An ability with none works exactly as before, so Walk, Sprint, Jump and Dash don't change until they need to.
- **When steps start is the ability's step timeline** (ability spec 6, since 2026-11-22; before, steps started each other through `starts_first` and `starts_when_finished`): entries at a tick, after another entry, or on a condition. Several steps can run at once, so running side by side needs no container. Code can still start or stop a step (`ability.start_step()`, `ability.stop_step()`).
- **The ability ends when no step is running**, with a `max_steps_ticks` safety (600, 10 s at 60). A step failing ends the ability, and the steps still running get `exit("failed")`.
- **One action ability at a time per pawn** (the owner's direction): locomotion (walking, sprinting) is the background layer that runs when no action pauses it; reactions (knockback, death) are actions that take over through interrupts; an instant action (jump) holds nothing. Combining movement with an action is one ability with steps running side by side, `moving_attack`, planned but not built yet. This keeps the AI simple: it picks one ability, and the ability holds the detail.

**2. `AbilityStep`, the base class** (`abilities/steps/AbilityStep.gd`, a Node, a child of an ability)
- **Lifecycle:** `enter()`, `tick(dt) -> Status` (RUNNING, DONE or FAILED, the AI behaviours' Status idea), `exit(reason)` with "done", "failed" or "cancelled".
- **Settings:** `length_ticks` (at 60 a second, converted for the match's rate; 0 means until `tick()` says DONE), `interrupt_threshold` (-1 uses the ability's), `invulnerable`.
- **Counting:** a step's length counts only the ticks `counts_this_tick()` allows (always, by default). The windup uses it to wait for the turn.
- **Rollback:** whether each step runs and its count roll back, as its ability's `timeline_state` (ability spec 6.5). A step keeps nothing else between ticks unless it names it in `get_rollback_properties()`.
- **Timing:** a step started during a tick enters at once and gets its first tick on the next, so a step finishing hands over with no gap and the order never depends on where steps sit in the tree.
- **Reaches:** `ability`, `pawn`, and the ability's helpers (`move_input()`, `look_yaw()`, `held_actions()`, `read_stat()`).

**3. The AbilityManager**
- Runs an ability's steps right after its `tick()`, for actions and locomotion alike.
- Cancelling uses the **strictest threshold of the running steps**, falling back to the ability's (cancel windows). Effects still add to it.
- A running step with `invulnerable` on makes the pawn invulnerable.
- Signals `step_started(ability, step)` and `step_finished(ability, step, reason)`. The **replay's gameplay channel records them** as ability.step, and the arena readouts and the diagnostics pawn inspector show the running steps ("MeleeAttack: Windup + TurnToFace").

**4. The melee steps** (`abilities/steps/`)
- **`WindupStep`:** started first. If the pawn is more than `start_within_degrees` (90) from where it looks, it starts the ability's TurnToFace. Its timer only counts while within that angle, or once the turn has stopped (the button let go). Done when its timer is, which starts the sweep.
- **`TurnToFaceStep`:** turns toward where the pawn looks, following it as it moves, at the TurnSpeed stat (fallback 720 degrees a second). *(The owner, 2026-11-16.)* It runs only while the ability's action is held: let go, and it stops; held, it keeps turning through the swing until the ability ends. The AI holds its attack action through its swings for the same reason.
- **`MeleeSweepStep`:** the hit window, from a `start` to an `end` point, each an `angle` (degrees, positive to the left), a `height` (metres above the feet) and a `reach` (metres to the hit sphere's far edge), relative to the pawn's facing at each tick. Each of the three goes straight from start to end, so a slash changes angle, a thrust reach, a chop height. Longer patterns are several sweeps. With `hit_radius`, `hits_own_team`, `warns_targets` and the lag-compensated hit checks, as the swing has today; each pawn is hit at most once per ability. The signals stay on the ability (`hit_landed`, `hit_window_started`, `hit_area_moved`).
- **`WaitStep`:** a timed pause (recovery).
- **`ApplyEffectStep`:** applies effects to its own pawn at that point.
- **`OpenComboStep`:** opens the combo window (section 6).
- **Where the weapon is:** each step can answer `weapon_point()`, and the ability answers with its running steps': a sweep moves along its line, a windup holds at the sweep's start, a recovery at the last sweep's end. `FloatingSword`, and the animation module after it, draws exactly that, so a new slash pattern needs no visual work.
- The basic swing: Windup (starts TurnToFace if needed; then Sweep), Sweep (then OpenCombo and Recovery), Recovery.

**5. Hits, guard and parry**
- **Interrupts happen only through the hit's knockback** *(the owner, 2026-11-16)*: an attack's hit applies a knockback effect carrying the attack's interrupt priority (`KnockbackPart.interrupt_priority`, default 30), and that knockback starts the target's Knockback ability by the usual interrupt rule. A hit with no knockback interrupts nothing.
- **Intercepting:** after `hit_arrived`, running steps that intercept are asked about the hit, before its effects land. They act only when the hit's knockback wouldn't break them (its priority below their threshold); otherwise the hit lands in full and its knockback interrupts.
- **`GuardStep`:** reduces damage by `damage_reduction` (0.7) and stops the knockback of hits below its threshold. A hit that breaks the guard still has its damage reduced by `broken_damage_reduction` (0.35, half the normal strength). Both are settings.
- **Guard**, a new ability: press and hold, up to `max_hold_ticks`; one GuardStep with threshold 50. Dash cancels it through `cancelled_by`, whatever the numbers.
- **`PerfectParryStep`:** stops a hit below its threshold (70) completely and pushes the attacker back with a hit of its own (the parry's reply effects). **Parry** becomes PerfectParry for its first 6 ticks, then a GuardStep: a late parry guards. This replaces ParryAbility's special case (the parry list, the ON_PARRY trigger and parry effect lists on every ability).
- **Dash's invulnerable start** becomes a step with `invulnerable` on.

| | interrupt priority (hit) or threshold |
|---|---|
| Swing, SecondSwing | 30 |
| FinisherSwing | 35 |
| HeavyAttack | 40 |
| Guard, and a late parry | 50 |
| HeavySmash | 55: breaks a guard, not a perfect parry |
| Perfect parry | 70 |

**6. Combos and cooldowns**
- *Changed 2026-11-30 (the owner: combos on the status system, docs/pawn/UNITS_PROPOSAL.md decision 7):* no counter. A hit applies a timed effect to its own pawn granting a window tag (`status.combo.1`, `.2`); a follow-up requires it in `start_requirements` and uses it up on start (`AbilityDefinition.consumes`). `combo_positions`, `combo_position`, `combo_open_until` and `OpenComboStep` are gone. The chains below still play the same; the smash now always opens window 2. The rest of this section is the 2026-11-16 design.
- A combo is counted by position, the usual combo counter, and positions are shared between light and heavy attacks *(the owner, 2026-11-16)*. Each attack lists `combo_positions`: [1] for an opener (the default), [2] SecondSwing, [3] FinisherSwing, [2, 3] HeavySmash.
- The AbilityManager keeps `combo_position` (the last filled, 0 for none) and the window's deadline (`combo_open_until`, a countdown until 2026-11-21), both rolled back. An OpenComboStep opens the window (30 ticks) after a hit. A follow-up can start only while the window is open and its positions include the next one; openers always can; follow-ups have a higher `priority` than the opener on their key. Outside a window, any attack starts a new combo.
- So Swing, Second, Finisher; Swing, Smash, Finisher; HeavyAttack, Second, Smash; and so on. This replaces the combo boosts (`ComboBoost` and its two effects); boosts stay in the base for other uses.
- Cooldowns: the basic swing 1.2 s, the heavy attack 1.9 s.
- HeavyAttack: reach 2.7 m (was 2.4), windup 22 ticks (was 18). HeavySmash, new, on the same key: a downward smash, angle 0, height 2.2 m down to 0.2 m, reach 3.0 m, windup 20, 5 hit ticks, recovery 22.

**Build order**
1. `AbilityStep` and the runner: starting and finishing, steps side by side, failing, the safety limit, cancel thresholds from steps, invulnerable steps, rollback of step state, the step signals, recording and display. Tested with test steps. **Built 2026-11-16** (`abilities/steps/AbilityStep.gd`, the runner in `AbilityBase`, hooks in `AbilityManager`, `step_started` and `step_finished` in the replay's gameplay channel, running steps in the arena readouts and the F7 inspector; `ability_steps_selftest`).
2. The melee steps, `weapon_point()`, the swings moved onto them in the scenes, the heavy changes and HeavySmash, the AI holding its attack action. **Built 2026-11-16:** `WindupStep`, `TurnToFaceStep`, `MeleeSweepStep`, `WaitStep`, `ApplyEffectStep` and `weapon_point()`. A MeleeAttack with no step children makes the four default steps from its settings, so every swing in every scene moved onto steps with its numbers unchanged and no scene edits. `FloatingSword` follows `swing_phase()`, read from the steps. The AI holds its attack action through a swing. The heavy attack's reach is now 2.7 m and its windup 22 ticks. Two things changed from the plan:
   - The windup starts the turn on every swing, not only beyond 90 degrees, so a swing 60 degrees off still turns to the crosshair while held. The 90 degrees only decide when the windup's timer counts.
   - A step can be marked as only going along with the others (`keeps_ability_running` off, as TurnToFace is), so a turn held past the recovery doesn't keep the attack running.
   - HeavySmash and `OpenComboStep` moved to step 3, since they need combo positions.
   - A safeguard was added: at most 32 step starts per ability per tick (`MAX_STEP_STARTS_PER_TICK`), so steps whose own code starts and stops each other can't loop forever within a tick. Every step runs at most once at a time, and loops across ticks end at `max_steps_ticks`.
3. Combo positions and the cooldowns. **Built 2026-11-16:**
   - Code: `AbilityBase.combo_positions`, `AbilityManager.combo_position`, `combo_open_until` and `open_combo_window()` (both values roll back), and `OpenComboStep`. A MeleeAttack's default steps include an OpenCombo after the sweep (`combo_window_ticks`, 30).
   - The faction arena's attacks: MeleeAttack [1] (cooldown 1.2 s), SecondSwing [2], FinisherSwing [3], HeavyAttack [1] (cooldown 1.9 s), and the new HeavySmash [2, 3] (right mouse; reach 3.0 m; from 2.2 m down to 0.2 m; windup 20, hit 5, recovery 22, the heavy hit's effects for now). The follow-ups have priority 20.
   - The combo boosts are gone from the scene. Their two effect files remain, unused.
   - **Later the same day (the owner's calls):**
     - Holding is the base class's job, because it's important to track. Any step can set `ends_when_released` (with `while_held`, or its ability's action). On the first tick that action isn't held, the step ends with its own reason, **"released"**, which the replay and readouts record, and its next steps start.
     - `TurnToFaceStep` uses that. It always turns at least `min_turn_degrees` (45) before a release can stop it, unless it faces the look sooner.
     - TurnToFace reads the pawn's existing `TurnRate` stat (which Walk and Sprint turn with), rather than a new TurnSpeed. `TurnRate` went from 720 to **540** degrees a second (9 a tick), so the turn can be tested more. A swing's `windup_turn_degrees_per_second` is now -1 by default, meaning the pawn's TurnRate.
     - The AI's Attack behaviour lets go for one tick before holding again, when its last input still held the attack. Two ticks held in a row are no press.
     - **Measured** (the owner's 6 fps playtest; `mass_battle_measure` at 50 a faction against a worktree of the last commit). Two values recorded per step added 2.4 ms a tick, so the steps' state is now one `step_state` array per ability (0 = not running, else step_ticks + 1), and the steps read it through `running` and `step_ticks`. The tick is now 11.5 ms marching and 13.4 ms at the clash, against the last commit's 13.4 and 13.1.
4. Knockback priority from hits, interception, GuardStep and PerfectParryStep, the Guard ability, Parry rebuilt, dash's invulnerability as a step, the parry special case removed. **Revised and built 2026-11-30** (the owner: one button, as much existing machinery as possible). The parry special case and the dash's invulnerability had already gone to running effects (pawn redesign); what was left became:
   - **One button, three phases** (the Parry ability): a **perfect parry**, a timed effect for 4 ticks that deflects any push from the front but an attack tagged `ability.unparryable`; the **parry window**, a timed effect for the parry's duration (21 ticks) that deflects pushes up to 60 (everything today); the **guard**, the running effect, while the button is held (up to 300 ticks). No `GuardStep` or `PerfectParryStep`: the windows are effects, the hold a step that ends when released.
   - **A push's strength:** `KnockbackEffector.interrupt_priority`, which the Knockback ability interrupts with; a parry window deflects up to its `max_interrupt_priority`, a guard (`GuardModifier`, the parry's front with a threshold) holds a push under 50 and takes 70% off damage from the front either way. A push at or past 50 breaks the guard: it lands and interrupts. Hits from the sides and back land in full.
   - **Dropped from the plan:** a broken guard's half reduction (35%): a breaking hit takes the guard's full 70% off, then staggers.
   - The table above holds, with the parry window at 60 and the perfect parry deflecting all.
5. Later: one action at a time enforced by the manager, and `moving_attack`.

**Testing:** `ability_selftest` for the runner; `combat_selftest`, `attack_feel_selftest`, `attack_request_selftest`, `fight_selftest`, `parry_selftest` and `visuals_selftest` for the swings, guard and parry; `net_pawn_selftest`, since rolled-back state changes; the arena smokes; the full suite before a commit.

### 8.21 Pawns that run every 2nd or 4th tick, and the load ladder *(Claude 2026-11-16, the owner's call: "the full pass"; built)*

The tick-driver update's dynamic tick rate (roadmap item 3), built on scaling spec 7.1. Tick numbers don't change: everything still counts in 60-a-second ticks, so nothing in the netcode changes. What changes is how often each AI pawn runs.

**A pawn's step** (`Pawn.tick_step`: 1, 2 or 4, rolled back):
- A pawn at step N runs every Nth tick. Its runs are spread over the ticks by its own number, so a crowd doesn't all run on one tick, and it runs at once when a whole step has passed since its last run (after its step changed).
- **On the ticks it runs, it does N ticks' worth** (`Pawn.ticks_elapsed`): its simulate step is N ticks long (move_and_slide moves N ticks' worth), and every timer advances by N:
  - the abilities' run, cooldown, waiting-press and combo-window timers; ability steps' counts, and a sweep covers all N ticks of its path, so it still hits
  - Jump's time off the ground, Death's hold
  - effects' durations and periods: a period that came round more than once is due that many times, so damage over time totals the same
  - navigation's pending and link counters
- **The rules that fire on "tick number modulo interval"** (the AI's decision, sensing, refresh and behaviour ticks; the pawn's sleep check) use `Pawn.fired_since_last_run`, true if the rule fired on this tick or one skipped since the last run. With `ticks_elapsed` 1 it's the old rule exactly, so pawns at step 1 behave as before.
- Sight's awareness already fills by the real ticks since its last check. The sensing job's answers are for the next tick. *(Claude 2026-11-16: a stepping pawn used to sense on the main thread, so the load ladder took every pawn's sensing off the workers. Now, when a stepping pawn runs, it works out its next run (`Pawn.next_run_tick`), and if that run does a full pass it asks the job at the end of the tick before, as a pawn at step 1 does. If its step changes in between, the answer goes unused and that pass is done the old way.)*
- On the ticks it skips, it does nothing: no AI, no input, no simulate. Visual glides across the whole run, so it doesn't judder.
- A pawn a player has always runs every tick, whatever its step says, so input stays responsive and a client's prediction never steps.
- Rollback: `tick_step` and `_last_run_tick` are rolled-back state, so a replay runs the pawn on the same ticks (`tick_step_selftest`). They're also in snapshots, which costs a few bytes a pawn.

**Who sets it: the AIActivationManager**, which already froze AI pawns where no ground is loaded, now picks their step too, with the rest of its checks:
- by distance from the nearest viewer, measured flat, in chunks: every tick within `full_rate_within_chunks` (2), every 2nd tick up to `every_4th_tick_beyond_chunks` (4), every 4th beyond. Viewers are pawns a player has, and this machine's player's camera (spectating, or the overview). With no viewer at all, distance changes nothing. `steps_by_distance` off turns it off.
- at least TickDriver's `load_step` (below).
- a pawn a player takes goes to every tick at once.
- `get_step_counts()` says how many run at each step. F4 and the session log show it, with the load step.
- Only the server or offline sets steps; a client gets them in snapshots.

**The load ladder** (TickDriver, for "the whole game dropping to 30 under load"):
- Each tick's cost is measured against its budget and averaged over about ten ticks (`load_average`).
- Over `raise_above` (85%) for `raise_after_ticks` (30), `load_step` doubles: 1, 2, 4 (up to `max_load_step`). Under `lower_below` (40%) for `lower_after_ticks` (180, three seconds), it halves. The low threshold is because stepping down roughly doubles what the AI pawns cost. *(Claude 2026-11-16, the owner's question "why doesn't it step back down?": in the owner's editor run it stepped up to 4 and stayed there, because much of a tick doesn't shrink with the AI's step (recording every pawn, the player's pawn, the replay, the AI's schedules), so the tick sat at about half its budget: under 85%, never under 40%. Now it also steps down when it predicts the lower step fits: when it steps up it notes the load before and, once settled, after, which is what that step saved; it steps down while the load now plus that saving is under `raise_above` less `step_down_headroom` (15%) for `lower_after_ticks`. With nothing measured it assumes the load doubles. `tick_step_selftest` checks both ways.)*
- Every AI pawn then runs at least every `load_step`-th tick: the whole game's AI at 30, or 15, ticks a second, with everything lasting as long. Players' pawns still run every tick.
- `load_step_override` forces a step (testing a level, or a game that wants one); `load_ladder_enabled` off keeps it at 1. `load_step_changed` is sent on each change.
- It needs no announcement to clients: only the server runs AI pawns, and the steps reach clients as state.

**Also today:** catch-up is capped at 3 ticks a frame, with Godot's own physics-step limit following TickDriver's (it was 8, and was the real cap); dropped time is counted, so a slowed-down game shows in diagnostics.

**Measured** (`mass_battle_measure -- --size=50`, headless, `--fixed-fps 60`; `--no-steps` runs every AI pawn every tick, for comparing): the tick went from 11.5 ms marching and 13.4 at the clash to **6.6–8.3 ms** and **7.0 ms**, about 40 to 49% of the budget. The 51 pawns near the player run every tick and the far armies every 4th. The fight is unchanged (30 dead at 70 s). The load ladder stayed at 1: it wasn't needed.

**Left for later:**
- **The 120-unit fine clock and changing the base rate mid-match.** Only needed to run above 60 or change the tick length itself; dropping the AI to 30 works without it. With networking T1.1.
- **A stepping pawn's motion on clients and in replays.** It moves every Nth tick, so far-away pawns show as small hops between snapshots on a client and in the replay viewer. Fine at distance; smoothing them on clients goes with T1.1's per-entity state time.
- **The batched mover** (one central move step): *(Claude 2026-11-16: built the same day for AI pawns as the CrowdMover, section 8.22, in GDScript; its C++ batch is on the C++ bundle list.)*
- **The scheduler's main-thread budget** (scaling rule 5) beyond this: other main-thread work moving to workers stays with scaling step 5.

### 8.22 The crowd mover *(Claude 2026-11-16, the owner's call: "agree with roadmap ... go with all"; built in GDScript; Claude 2026-11-17: and in C++, below)*

Measured first (`mass_battle_measure -- --size=50 --spawn-distance=40 --scopes`, offline, headless): simulate was 5.4 to 5.7 ms of an 11.5 to 12.3 ms tick, of which `move_and_slide` was 3.0 to 3.4 ms (about 22.5 microseconds for each of 135 to 145 moving pawns) and abilities 1.4 to 1.9. Fewer slides (`--max-slides=2`) saved nothing; no collisions between pawns made each move about a quarter cheaper. So the cost is Godot's character solve itself.

**What's built:** the standard way crowds are moved (Unreal's "NavWalking" is one): AI pawns walking on the ground skip `move_and_slide` and are moved together.
- **`CrowdMover`** (`assets/scripts/movement/`), a GameMode module (in the project setting's lists, and `GameMode.crowd_mover`). It's a TickDriver participant that runs last in the simulate phase. A pawn hands it its move (`queue_move`) after its abilities and gravity, and the mover moves them all:
  1. each by its velocity, flat
  2. separation: pushed apart where it overlaps any pawn, from a grid built once a tick; two crowd pawns each take half, a pawn moving by physics none. With `separation_strength` 1 (the default) an overlap is removed in one tick, so two pawns walking straight at each other stop as if they'd collided
  3. walls and ground *(Claude 2026-11-16, the owner's call: collision rather than a wall ray)*: the pawn's own collision shape swept along the move against the level (not pawns), lifted by `max_step` plus what the pawn's `floor_max_angle` allows over the distance, then one ray down for the ground within that same step. Taller than the step is a wall; lower is a step. A wall, no ground, or ground too steep: that pawn moves by physics instead, at once (`Pawn.move_by_physics_now`). (It was a ray at knee height, which missed low and thin things.)

  Then each pawn finishes its tick (`Pawn.finish_move`): it stands there, its velocity is what it really moved, and it's grounded. Its position is rounded as its rollback recording rounds it (`TickStateComponent.round_position`, millimetres for a pawn), so the recording changes nothing afterwards and a still pawn is exactly still and sleeps. *(Claude 2026-11-16, the owner's call: this replaced a millimetre tolerance in the mover. Without either, no still pawn slept: a ray finds the floor 3e-8 m off, and the recording rounded that back every tick, so it always looked moved. A capsule sweep down for the floor would be worse: 1.6 mm high on flat ground, 15 mm on a slope.)*
- **Who uses it** (`CrowdMover.take_move`; *Claude 2026-11-16, the audit: the rule was on the pawn, which now only asks*): a pawn with `crowd_movement` on (the default), driven by its AI (no player), where its state is decided (offline or the server), on the ground and not heading up, with no running ability that `needs_full_movement` (a new ability setting, on for Dash and Knockback), and only in a live tick's simulate phase of the tick driver the mover runs on. Everything else moves by physics as before: a player's pawn, anything on a client, a jump or a fall, a dash, a knockback, a rollback replay, a test calling `_tick_simulate` itself. So client prediction and rollback never meet it.
- **AI pawns no longer collide with each other physically** while it moves them; separation keeps them apart. A player's pawn still collides with them, and they keep clear of it.
- **Settings:** `enabled` and `separation_strength` (also in the start menu's match options), `separation_margin`, `max_push_speed`, `max_step`, `ground_layers`, `cell_size`. Diagnostics: `movement.crowd`, `movement.crowd_queries` (the sweeps and rays), `movement.crowd_fallbacks` (moves handed back to physics; was `crowd_blocked`).
- **Written to be replaced by C++:** the batch (`_move_batch`) takes plain lists (positions, motions, radii, seconds, slopes, shapes, the other pawns) and gives back positions and ok flags, asking the physics world only for one sweep and one ray a pawn. The C++ version should find neighbours with the existing `AIPawnGrid` rather than port the GDScript grid, and keep walls to the navmesh (Detour's `moveAlongSurface`, the owner's call: walls belong in navigation). A pawn with no collision shape moves by physics until then.
- Test: `movement/tests/crowd_mover_selftest` (the same distance as physics, up a ramp, two pawns walking at each other, a wall, an edge, a jump, a dash, a player's pawn, switched off).

**Measured** (the same run): `movement.crowd` 1.3 to 1.4 ms for about 130 pawns, of which the rays (two then) are about 0.45 ms (about 1.8 microseconds each) and the rest GDScript; `move_and_slide` down to 0.2 ms (the moves still by physics). Simulate went from 5.4 to 5.7 ms to 3.9 to 4.4 ms, the tick from 11.5 to 12.3 ms to 10.0 to 10.8 ms.

**The queries in a worst case** *(Claude 2026-11-16, the owner's request; `movement/tests/crowd_query_measure`, microseconds a call, the middle pawn of 12 touching it and 24 just outside)*:

| | alone, flat | crowd of 36, flat | crowd of 36, 25 degree slope |
|---|---|---|---|
| wall sweep (the level only, as used) | 0.5 | 0.5 | 0.8 |
| the same sweep with pawns included (not used) | 0.6 | 0.7 | 1.5 |
| ground ray | 1.7 | 1.8 | 1.7 |
| `move_and_slide` colliding with pawns (as before) | 9.1 | 9.9 | 29.8 |
| `move_and_slide`, the level only | 9.0 | 9.5 | 17.8 |
| the whole CrowdMover batch, per pawn | 19.8 (one pawn) | 12.5 | 12.1 |

The sweep and ray together are about 2.5 microseconds in any of these; the rest of the batch's 12 is GDScript. So in GDScript the batch only pays where `move_and_slide` is dear (slopes in a crowd, and the mass battle's terrain at 22 to 26), not on a plain box floor (9 to 10). Still pawns sleep as before, alone and in a crowd placed overlapping (`crowd_mover_selftest`).

**Next, with the C++ bundle:** the batch in C++, rays against `SightGeometry`'s copy of the ground, on the worker threads: the GDScript part (about 0.9 ms) should mostly go. Also there: swing hit checks through the pawn grid instead of physics shape queries.

**C++ batch** *(Claude 2026-11-17, the C++ bundle; the owner: "begin and continue through all stages")*. The batch runs in C++ (`CrowdBatch`, `native/src/crowd_batch.h`) on the job scheduler's workers when the library is there (`CrowdMover.use_cpp_batch`), with the same separation. Walls come from the nav mesh, the owner's call in the code audit ("walls belong in navigation"): a pawn on the nav mesh walks along it with Detour's moveAlongSurface for its nav tier (Unreal's NavWalking), sliding along the mesh's edge instead of being handed to physics at a wall, and the ground under it comes from `SightGeometry.ground_at`, the same triangles and shapes physics has. That needs the nav tier's radius to cover the pawn's body; a pawn wider than its tier, or with no nav mesh under it, gets the physics sweep and ray as before (a warning says to set the tiers' radii). Things the nav mesh doesn't know (a prop on the collision layer that nav wasn't fed) don't stop a nav-walking pawn: that's NavWalking's trade. Test: `crowd_mover_selftest`'s `_test_walks_along_nav_mesh`.

### 8.23 Hit interceptors *(Claude 2026-11-17, the owner's call: "leave space for stats and proceed as proposed"; built)*

**Why.** The parry and the dash's invulnerability were built as special cases (section 14, "Shortcuts to redo"): the AbilityManager kept a list of `ParryAbility` nodes and asked them by type, every ability carried parry-only effect lists and invulnerability settings, and `EffectApplier` had a parry-only trigger. A shield block or armour would have needed the same again.

**What it is.** A `HitInterceptor` (`abilities/interceptors/`) is a node a designer adds under an ability (on while it runs) or under one of its steps (on while the step runs), optionally only for its first `active_seconds`. It's the same idea as an active ability in Unreal's Ability System examining incoming damage, built the way `EffectApplier` is.

| Stage | When it acts | Used for |
|---|---|---|
| `MISS` | the hit never reaches the pawn: no `hit_arrived` (the AI doesn't notice), a swing's sweep can catch the pawn later, and harmful effects are refused too. `AbilityManager.is_invulnerable()` asks these | invulnerability frames (`InvulnerabilityInterceptor`) |
| `TURN_AWAY` | the hit arrives (`hit_arrived`, so the AI notices), then `intercept(hit)` returns `PASS` or `STOP` | a parry (`ParryInterceptor`, hits from within `front_degrees`), a block |

**The hit path** (`AbilityManager._take_hit`, on the server): dead → nothing; an active MISS interceptor → nothing; `hit_arrived`; the active TURN_AWAY interceptors from the highest `priority` down (tree order between equals), the first to stop it ending it (`intercept_hit`); otherwise the hit's effects, `hit_received`, then the attacker's effects.

**When one stops a hit:** its `respond()` sends the attacker a hit of its own carrying the interceptor's `ON_INTERCEPT` TARGET effects (the parry's push-back), and puts its SELF effects on its own pawn; then `hit_intercepted(hit, interceptor)` goes out on the manager (the debug drawing and the replay follow it). A reply (`HitInfo.from_interception`) can't be turned away, so two parrying pawns don't bounce hits.

**Defaults, for designers:** a Dash with no interceptor of its own makes an `InvulnerabilityInterceptor` for its first 0.18 s; a Parry makes a `ParryInterceptor` with a 120-degree front (`make_default_interceptors`, as MeleeAttack makes its default steps). The faction samples' Parry has its own, with the push-back under it.

**Removed:** `AbilityBase.invulnerable_while_running`, `invulnerable_seconds`, `on_parry_effects`, `on_parry_self_effects`, `has_invulnerable_step()`; `AbilityStep.invulnerable`; `AbilityManager.parry_hit()`; `ParryAbility.try_parry()`, `faces()` and `parried` (now `hit_intercepted`). `EffectApplier.ON_PARRY` is `ON_INTERCEPT`, with the same saved number.

**Room for stats (the owner's call).** Every number an interceptor uses is read through one function (`window_ticks()`, `ParryInterceptor.front_degrees_now()`), so it can come from a stat in the stats pass. `intercept()` returns a `Result`, so a `REDUCE` result (part of the damage, for a block scaled by a stat) can join `PASS` and `STOP`.

**Not yet:** state tags switching an interceptor on with no ability running (a shield buff, say) need a tag container on the pawn, which comes with the stats and mechanics pass; `is_active()` is the one place they'd go. Interceptors keep no state, so nothing new rolls back.

**Test:** `abilities/tests/hit_interceptor_selftest`, with the parry, dash and invulnerable-step checks in `parry_selftest`, `attack_feel_selftest`, `ability_steps_selftest` and `effect_selftest` unchanged.

### 8.24 Projectiles and the ranged attack *(Claude 2026-11-18, the owner's call: "a projectile ... an entity that will test the netcode"; v0 built)*

**Why.** A projectile is the first thing besides a pawn that's spawned and despawned mid-match, flies on its own and lands a hit later than the action that made it, so it exercises entity spawning, snapshots and hit rollback in ways a swing doesn't.

**What it is (v0).**

| Part | What it does |
|---|---|
| `Projectile` (`abilities/projectiles/`) | A networked entity, one per projectile: a scene with a `TickStateComponent` (position, velocity) and a `NetworkEntity`. On the server, or offline, it moves each tick (velocity, optional `gravity`) after the pawns (TickDriver order 10), sweeps its path against pawns (`SharedPawnTable.get_grid().find_touching`, spheres every half radius, or physics without the C++ grid) and the world (a ray on `world_mask`), and hits the first one. Clients draw it from snapshots. It despawns on a hit, on the world, or past `max_range` or `max_lifetime`. |
| `FireProjectileStep` (`abilities/steps/`) | Spawns one on its first tick, server or offline only and never in a replay, from a muzzle point (`muzzle_height`, `muzzle_forward`) along the pawn's look (yaw and pitch). It can warn the first enemy on the straight path (`note_incoming_attack`), as a swing does, so the AI can parry. |
| `RangedAttackAbility` | Windup (with TurnToFace) → Fire → Recovery, made from its settings when it has no steps of its own, as MeleeAttack does. `attack_range` is the AI's reach. A hit carries its EffectApplier children's on-hit effects, copied at launch, so a hit still lands after the shooter is gone. |
| `AbilityBase.attack_reach()` | How far away a target may be for the AI to use an ability as an attack; 0 for anything that isn't one. MeleeAttack and RangedAttack return their `attack_range`. `AIAttackBehaviour` reads it from whatever ability is on its `presses_action`, so one behaviour drives any attack. |

**Decisions (agreed with the owner):**

- An entity per projectile, through `NetworkSession.spawn` and `despawn`; the interface stays open for a data-only path (many projectiles in one C++ batch) later.
- No client prediction of shots in v0: a client sees the server's projectile arrive. Predicted shots are the follow-up.
- Hits are decided on the server against where pawns are now, with no rewind: a projectile is slow enough for this to be fair.
- Straight bolts first, with a `gravity` setting for arcs.
- Friendly fire off (`hits_own_team`); an invulnerable pawn (a dash) is flown through; a parry from the front turns a bolt away like a swing.
- Every machine registers the projectile scene as a network type at startup (`Projectile.register_scene`): the list of types is part of the join check, so registering one mid-match would stop new players joining.
- The AI's look pitch is measured from `AIController.look_from_height` (1.3 m, the muzzle's default) rather than the feet, so a shot fired along the look meets what the AI looks at. *(2026-11-27, step 7 of 16.10: one `Pawn.eye_height`, 1.6; looks are aimed from it, the muzzle sits 0.3 below, and the shot is aimed at the point the look meets.)*

**In the samples (the owner's call: no new pawn for now).** The faction ability set (`faction_abilities.tscn`, so the faction goblins, soldiers, players and mass-battle heroes) has a `RangedAttack` on `ability_3` firing the bolt (`bolt.tres` since 2026-11-22, ability spec 9.1; `bolt_hit.tres`: 15 damage, a small push). Their brains have a `Shoot` behaviour (an `AIAttackBehaviour` on `ability_3`, score 0.97, above the heavy attack's 0.95), so they shoot whenever a target is within 14 m (and at least 4 m away) and the shot is ready. Between shots they hang back with a `KeepDistance` behaviour (below). G shoots in the faction samples. The plain arena goblins are unchanged.

**Measured.** See the abilities changelog (2026-11-18): bolts fired, in flight and their flight cost in the mass battle at 25, 50 and 100 a faction (`mass_battle_measure`, which has `--no-ranged` and `--melee-off` to compare).

**Keep Distance** *(the owner's call: the default way a pawn with a ranged attack moves in a fight, unless it's in melee)*. `AIKeepDistanceBehaviour` (Combat, 0.85, above Chase's 0.8) is available to a pawn with an ability in the `combat.ranged` tag group that has a reach, while the target is at least `melee_distance` (4 m) away. It walks to 0.7 of the ranged attack's reach from the target (closing in or backing off) and stands there facing it; Shoot fires whenever the shot is ready. Once the target is within 4 m, Keep Distance and Shoot (`AIAttackDefinition.min_distance` 4) aren't available, so Chase and the melee attacks take over. Melee and ranged attacks are told apart by their category tags, `combat.melee` and `combat.ranged`. Walking faces the way it walks, so the pawn backs off with its back turned and turns to shoot; facing the target while backing off needs a strafing walk.

**Not yet:** predicted shots (the client spawns its own at once and the server's replaces it); lag-compensated hits for fast projectiles; many projectiles as data in one C++ batch; a dedicated archer pawn (agreed, set aside for this batch of testing); a projectile that pierces or bounces.

**Tests:** `abilities/tests/projectile_selftest` (offline: a hit lands once, a miss flies its range, a wall stops it, own team flown through, a parry turns it away, a dash flies through, gravity, a bolt outliving its shooter, an AI goblin with its melee behaviours removed shooting its target, and a whole AI goblin keeping its distance, backing off and switching to melee within 4 m), and `abilities/tests/net_projectile_selftest` (a server, two clients and three shooters, clean, with 80 ms lag and jitter, and with 5% loss: bolts arrive and despawn on every machine, hits land once and only on the server, Health agrees, and a hit's knockback, a surprise to the client's prediction, is rolled back so the client's pawn is where the server has it again within 40 ticks).

## 9. Stats (built 2026-11-07, step 5)

- `StatManager` holds `Stat` nodes, in `assets/scripts/stats/`. One node per stat, named after it: MoveSpeed, JumpVelocity and so on.
- Abilities and behaviours read stats through the manager by name (`get_value(&"MoveSpeed", 5.0)`), and each read has a fallback, so a missing stat is never a crash.
- The default part `scenes/pawn/parts/StatManager.tscn` holds the movement stats `GroundMovement` used to hold, at the same values: MoveSpeed 5, SprintSpeed 9, Acceleration 30, Deceleration 40, AirControl 0.3, TurnRate 720 and JumpVelocity 5.
- **Later:**
  - Stats that change during play (Health, Stamina) will be rollback state. The movement stats don't change yet, so none roll back today. *(Claude 2026-11-09: built for Health, step 10: `changes_during_play`, 8.7.)*
  - Modifiers (buffs, debuffs).
- Test: `stats/tests/stat_selftest`.

---

## 10. AI (agreed 2026-11-09, build step 8)

*Claude 2026-11-09: rewritten from the owner's decisions of 2026-11-08 and 2026-11-09. The earlier sketch had a "mood" layer, a damage sense and sensing that paused with decisions; all three changed.*

**The idea in one paragraph.** The AI is a brain and a pair of hands. The brain is the parts below: it notices things (sensing), remembers them (memory), works out the situation (states) and picks what to do about it (behaviours). The hands are `AIController` (6.3, built), which turns the brain's calls into the same input command a player's keys make. Abilities can't tell the two apart, so the AI can't cheat past cooldowns, and possession needs nothing extra.

### 10.1 The parts

| Part | Job | C++ later? |
|---|---|---|
| `AISensingManager` | Runs its senses on their turn, gives them one shared list of nearby pawns, and writes what they find into memory. Each sense is a child node; t0 has only `SightSense` | **Yes, the first candidate** (10.4) |
| `AIMemory` | One entry per sensed entity: where it was last seen, when, how aware of it the pawn is, whether it ever became certain (reached full awareness), and its threat. Entries fade and are forgotten | Maybe, with sensing. Fading costs nothing in the background (10.5) |
| `AITargetSelector` | Picks the current target from memory by priority: awareness, distance, threat, and a bonus for keeping the current one. Taunts force it (10.5) | No |
| `AIStateManager` + state nodes | Checks each state's prerequisites in priority order and moves the pawn to the first one that fits. t0 states: Idle, Alert, Combat | No |
| `AIBehaviourManager` + behaviour nodes | Keeps the behaviours the current state allows, scores them, and runs the winner | Not planned (below) |
| `AIManager` (was `AIContextComponent`) | Shared data and settings for this pawn's AI, with the other parts as its children: references to them, the current state, the shared inputs (10.8), the random seed, and `while_possessed` (10.3). It makes no decisions | No |
| `AIController` | The hands (6.3) **(built)** | No |

**GDScript first.** Everything is written in GDScript. Parts marked "C++ later" are laid out so a port is mechanical: plain data in packed arrays, one array per field, rather than an object per fact. They move to C++ if the stress tests say so, behind the same functions, the way `NetCodec` was done with `NetPackets` kept as the fallback.

**Why the behaviour manager isn't planned for C++.** *(Claude 2026-11-09, from the owner's review.)* Its cost is mostly the designers' `score()` and `is_available()` functions, which are GDScript, and a C++ manager would still have to call them. Its own work is small: a few behaviours per pawn, a few times a second, gates and ranges that are just comparisons, and one hash per score. If a stress test ever shows it matters, that loop (gates, ranges, jitter, ties) can move to C++ while `score()` stays in GDScript. Until then, the cheap ways to keep it fast are the lightweight-data rules in 10.2, especially creating nothing per decision.

**Class names.** Legacy files still declare global class names such as `InvestigateBehaviour`, `AlertedState` and `AIContext`, and two scripts can't share one. So the new classes are `FadeProfile`, `AITargetSelector`, `AIStateBase`, `AIBehaviourBase`, `AISenseBase`, `SightSense`, `AIIdleState`, `AIAwarenessState`, `AIWanderBehaviour`, `AILookTowardBehaviour`, `AIInvestigateBehaviour`, `AISearchBehaviour` and `AIChaseBehaviour`, none of which exist in legacy. Their nodes keep plain names (Idle, Wander), which are what `allowed_states`, the fixed order and the jitter hash read.

**From the legacy AI.** The ideas come from the legacy `AISensingComponent`, `AIMemoryComponent`, `AIStateManagerComponent`, `AIBehaviourManagerComponent` and `AIContext`, but the code is new, with new names, typed to the new `Pawn`. Tier 0 uses no legacy code (open question 8). What changes:
- **No AI core node.** The initializer assembles the parts.
- **No `GlobalAICoordinator` autoload.** Work is spread across ticks inside the parts (10.9).
- **No timers or `_physics_process`.** Everything runs on the pawn's tick, server only.
- **No intent.** Behaviours call the hands, which make inputs.

### 10.2 Rules that hold everywhere

- **Server only.** Clients never run the AI. They see the movement it makes, like any pawn's.
- **The brain isn't rolled back; the pawn it drives is.** *(Claude 2026-11-09, from the owner's review.)* An AI pawn is a normal pawn: its position, velocity and ability timers are rollback state (`TickStateComponent`), and `LagCompensation.hitscan` and `melee` rewind it for hit checks like any other networked entity **(built)**. So hit detection against AI is already fair. What isn't rolled back is the decision-making: memory, states, behaviours. The server is the only one deciding, so there's nothing to correct. A game would only need the brain rolled back if clients predicted the AI's decisions, or for lockstep networking, as some RTS games use. Neither is t0 (section 14).
- **Players and NPCs are treated the same.** Nothing in sensing, memory, states or behaviours asks who controls a pawn, only its team and what it's doing. A player possessing a goblin is on the goblins' team, so other goblins treat them as a friend.
- **Ticks, not seconds.** Every AI duration is a number of ticks. Seconds in brackets below assume the project's 60 ticks a second.
- **A fixed order.** States are sorted by priority, then name, and behaviours by name, when they register. Never by the order they were added, so the same scene always gives the same choices. A state or behaviour whose name starts with `@` (an automatic name from adding a node in code without naming it, which can differ between runs) gets a warning, because names also feed the random numbers (10.8).
- **Tunable without code.** *(Claude 2026-11-09, from the owner's review.)* Every number in this section is an inspector setting: rates, ranges, angles, thresholds, intervals, weights. Prerequisites and scores read their thresholds from settings, never from numbers in code. When something does need code, it's one small function to override (below).
- **Every fade is a `FadeProfile`.** A small `Resource` that says how a value fades over ticks, edited in the inspector and shareable as a `.tres` file, so one change tunes every behaviour that uses it. One profile, one curve, so designers never have to combine two kinds of fade in their heads:

  | `mode` | Settings | The value, starting from full |
  |---|---|---|
  | `LINEAR` | `hold_ticks`, `fade_ticks` | full for `hold_ticks`, then falls in a straight line to nothing over `fade_ticks` |
  | `HALF_LIFE` | `hold_ticks`, `half_life_ticks` | full for `hold_ticks`, then halves every `half_life_ticks`. Counts as nothing below 1%, which is after 7 halvings |
  | `CURVE` | `hold_ticks`, `fade_ticks`, `curve` (a Godot `Curve`) | full for `hold_ticks`, then follows the drawn curve over `fade_ticks` |

  ```gdscript
  class_name FadeProfile extends Resource
  func value_at(ticks: float) -> float   # 1.0 at the start, falling to 0.0. A float, so a fade can run at another speed
  func ends_after() -> int               # ticks until it's nothing, so ranges and memory know when it's gone
  ```
  A fade no mode covers is a script that extends `FadeProfile` and overrides those two functions. Every user picks it up with no other change. Used by memory and target selection (10.5) and by persistence (10.7).
- **Lightweight data.** *(Claude 2026-11-09.)* In GDScript, every plain variable takes the same space however small the number, so small types don't save anything. What does is not creating objects while running. So:
  - Anything there are many of (memory entries, candidates) is a packed array, one per field.
  - Ticks are whole numbers.
  - A decision creates no arrays or dictionaries; it reuses ones it keeps.
  - A C++ port can then use small types (16-bit awareness, for example) behind the same functions.
- **Mistakes are made obvious.** In debug builds, a warning names the node when:
  - a state has no behaviour that could run in it;
  - no state's prerequisites hold (Idle always should);
  - `force_state` is called on a client.

### 10.3 While a player has the pawn

`AIManager.while_possessed` says what the AI does while a player has the pawn. Which is right depends on the game:

| Setting | What runs | For |
|---|---|---|
| `OFF` | Nothing | Games where possessed pawns don't need to know what happened |
| `MEMORY_ONLY` (default) | Sensing and memory. States and behaviours pause | An "Agent Smith" mechanic: when the player lets go, the AI already knows what's around |
| `FULL` | Everything | The AI keeps deciding. Its hands keep the last order without acting on it (6.3) |

- **Letting go needs no special code.** The next state check works from memory, as it always does.
- When `AIActivationManager` switches the pawn off, all of the AI stops with it **(built)**.

### 10.4 Sensing

- `AISensingManager` makes a **full pass** every `sense_interval_ticks` (10, a sixth of a second), on its turn (10.9).
  - One shared query finds the pawns of other teams within the longest sense range, and each sense gets that list.
  - Senses are child nodes that extend `AISenseBase`. t0 has only `SightSense`.
- **Cheap refresh between passes.** Every `refresh_interval_ticks` (5), `SightSense` checks the current target with one line-of-sight ray, and a hit counts as seeing it. This keeps a tracked target fresh without a full pass. *(Claude 2026-11-09, as built: this said "each entity already in memory". In a crowd, that cost more than the full passes, ai_stress in 10.11.)*
- **Teams.** Each pawn has a `team` number (open question 5). Sensing only puts pawns of other teams into memory. Neutral pawns and factions come later.
- **No hearing in t0** (section 14). **No damage sense:** being hit is a state prerequisite instead (10.6), because the attacker is known.
- **C++ later:** the pass grows with pawns × candidates (queries, angle and distance checks, rays, gain maths). It's the same kind of batch over plain data as `NavServer`, and the natural place for background threads later (14).

**How sight fills awareness.** For each other-team pawn in the list, on each pass or refresh:

```
if there's no line of sight: no gain
gain = fill_rate × ticks_since_last_check × distance_factor × angle_factor × target.detectability
```

| Factor | Rule | Starting value |
|---|---|---|
| `fill_rate` | Awareness a fully visible target adds per tick | 1/30 (full in 30 ticks, half a second) |
| `ticks_since_last_check` | Ticks since this target was last checked. It makes the checking rate not matter: a target checked every 10 ticks gets 10 ticks' worth | |
| `distance_factor` | 1 inside `near_range`, falling in a straight line to 0 at `sight_range`. Measured at the check | 8 m and 25 m |
| `angle_factor` | 1 inside the central cone, `periphery_multiplier` in the periphery, nothing outside it | central cone 90° wide, periphery out to 160°, multiplier 0.3 |
| `target.detectability` | One number the target exposes. 1 is normal, lower is harder to detect, 0 is invisible | 1.0 |

So someone close and in front becomes certain in half a second, which is basically instant. Someone 20 m away at the edge of the periphery takes several seconds.

**Detectability belongs to each game.** The pawn exposes `detectability`, defaulting to 1.0, and nothing in the base changes it. How it's worked out is a game rule, so it goes in an optional `GameMode` module that sets it every so often. A cloak giving +10 stealth might be a fixed percentage in one game and a DC roll in another. Light level and similar modifiers fold into the same number, so sensing never calls game code for each pair of pawns. t0 has no such module, so every pawn is at 1.0.

### 10.5 Memory

Each entry holds:
- the entity (its id)
- `last_known_position`, updated whenever it's seen
- `last_seen_tick`
- `awareness_when_seen`: awareness at the last sighting, from 0 to 1
- `certain`: set the first time awareness reaches 1, cleared when the entry is forgotten. *(Claude 2026-11-09: was `spotted`; renamed by the owner, with uncertain for the opposite.)*
- `threat`: added to by game mechanics, 0 in t0 (target selection, below)

Kept as packed arrays, one per field, so a port to C++ is mechanical (10.1).

**How awareness moves:**
- Sight adds gain (10.4), up to 1.
- Seeing an entity it's already certain of refills it to 1 at once. A guard who knows you're there doesn't need to notice you again.
- **While it isn't seen, it fades by a `FadeProfile`** (10.2): awareness now = `awareness_when_seen × profile.value_at(ticks since seen)`. There are two settings on `AIMemory`:
  - `uncertain_fade` for uncertain entries: default `LINEAR`, `fade_ticks` 300 (5 s), after `uncertain_fade_delay_ticks` (300, 5 s) at full awareness. *(Claude 2026-11-09, as built: with no hold, a glimpse that just reached Alert's 0.3 dropped back below it within a few ticks, so the goblin turned and forgot at once.)*
  - `certain_fade` for certain entries: default `LINEAR`, `fade_ticks` 1200 (20 s), after `certain_fade_delay_ticks` (0).
  - *(Claude 2026-11-09: the delays are separate settings on `AIMemory`, the owner's request, so designers tune them without opening a `FadeProfile`.)*

  With the default straight line, an entry is forgotten that many ticks after it was last seen, whatever its awareness was. That's easy to predict. A designer wanting a slow start and a quick end draws a `CURVE` instead, with no code.
- **Nothing drains in the background.** Awareness is worked out when something asks, from two stored numbers and the current tick, the same trick as persistence. An entry is forgotten once its profile's `ends_after()` has passed. So there's no loop over every entry each tick, which also takes memory draining off the C++ list.

**What memory answers:** for any entry, its awareness now, whether it's certain, ticks since seen, and last known position. Behaviours read these through the context's shared inputs (10.8).

#### Target selection

*(Claude 2026-11-09, from the owner's review: target selection needs priorities, and that's where mechanics like taunts act.)*

`AITargetSelector`, a part beside memory, picks the pawn's **current target** from memory, and puts it on the context for behaviours (`needs_target`) and state prerequisites. It's the standard threat or aggro table from MMOs, kept small.

- **Each candidate gets a target priority**, worked out at each decision:
  ```
  priority = awareness_weight × awareness
           + distance_weight × (1 − distance / sight_range)
           + threat_weight × threat
           + current_target_bonus × current_target_fade   (only for the current target)
  ```
  - Every weight is a setting. The defaults are awareness 1.0, distance 0.5 and threat 1.0.
  - Only entries at awareness 0.3 or more are candidates, also a setting, so a barely noticed shape isn't a target.
- **The current target bonus** stops the pawn flicking between two close targets. It's a `FadeProfile` (10.2) counted from when the target was picked. The default is +0.3, held for 60 ticks, then fading over 60.
- **Threat** is a number per entry that game mechanics add to, such as damage dealt to this pawn (step 10) or healing done near it. It's 0 in t0, and the hook is there.
- **Forcing a target (taunts):** `target_selector.force_target(entity, hold_ticks, priority, reason)`. It overrides the choice for `hold_ticks`. A new force replaces the current one only if its priority is equal or higher, the same rule as forced states (10.6). On a client it does nothing and warns.
- **Ties** go to the nearer entity, then the lower id.
- `target_changed(old_target, new_target, reason)` is sent once, for the debug readout and animation.
- **Recoding:** a game with its own targeting rules extends `AITargetSelector` and overrides `target_priority(entry)`. Everything else stays.

**Memory wakes a decision early** (10.9) when a new entity is added or an entry becomes certain, so a pawn reacts the moment it's sure of someone rather than at its next decision tick.

### 10.6 States

**How a state is picked.** At each decision (10.9), the state manager checks each state's prerequisites in priority order and moves the pawn to the first state whose prerequisites hold. That's all: no separate rules for staying, and no minimum time in a state. It works the same way `AbilityManager` picks a locomotion ability. Smoothness comes from memory, which rises and fades steadily. If testing shows a pawn flickering between states, the fix goes in that state's prerequisites, not in a new mechanism.

```gdscript
class_name AIStateBase extends Node
@export var priority := 0                         # higher is checked first
func prerequisites_met(context) -> bool          # the state's own rule
func enter(context) -> void
func exit(context) -> void
```

**One tunable state script for awareness.** *(Claude 2026-11-09, from the owner's review: thresholds must be tunable.)* Alert and Combat aren't two scripts. They're two nodes running the same `AIAwarenessState`, with different settings. A designer makes a new awareness state, say a jumpy "Startled" one, by adding a node and filling in the settings, with no code:

| Setting | Meaning |
|---|---|
| `looks_at` | `CURRENT_TARGET` (10.5) or `ANY_ENTRY` in memory |
| `min_awareness` | awareness it needs, 0 to 1 |
| `requires_certain` | needs the certain flag |
| `max_ticks_since_seen` | seen within this many ticks; -1 = any |
| *step 10:* `hit_within_ticks` | or was hit within this many ticks; -1 = off |
| *step 10:* `attacker` | for the hit: `KNOWN` (in memory), `UNKNOWN` or `ANY` |

A state with rules no settings cover is a script that extends `AIStateBase` and overrides `prerequisites_met`.

**The t0 states**, highest priority first:

| State | Script | Priority | Settings | Behaviours |
|---|---|---|---|---|
| **Combat** | `AIAwarenessState` | 20 | current target, certain, seen within 120 ticks (2 s). *Step 10:* or hit within N ticks by a known attacker | Chase (Attack comes with MeleeAttack, step 9) |
| **Alert** | `AIAwarenessState` | 10 | any entry at awareness 0.3 or more. *Step 10:* or hit within N ticks by an unknown attacker | Look Toward, Investigate, Search |
| **Idle** | `AIIdleState` | 0 | none: always fits | Wander |

**How it plays:**
1. A goblin glimpses the player at the edge of its vision. Awareness creeps to 0.3: **Alert**. Look Toward and Investigate score highest, so it turns and walks over.
2. The player stays visible. Awareness reaches 1 and the entry is certain: **Combat**. It chases.
3. The player ducks behind a rock. After 2 s unseen, Combat's prerequisites fail: back to **Alert**. The certain entry fades slowly, so the goblin stays Alert for a while, and Search scores highest because the entry is certain but stale. It runs to the last known position and searches.
4. If the player peeks out, awareness refills to 1 at once: **Combat**.
5. If the player stays hidden for about 20 s, the entry is forgotten: **Idle**. It wanders off.

**Changing state:**
- `state_changed(old_state, new_state, reason)` is sent once, for the debug readout and later for animation.
- The running behaviour stops if the new state doesn't allow it, unless its interrupt threshold holds it (10.7). Its `exit` gets the reason "state changed", and the behaviour manager decides at once.

**Forcing a state:**
1. **One way in:** `state_manager.force_state(&"Combat", hold_ticks, priority, reason)`. The normal check is skipped for `hold_ticks`, or until `release_forced_state()`, and then it takes over again.
2. **Forces carry a priority** *(Claude 2026-11-09: settles open question 9, because behaviour interrupts need one too, 10.7)*. A new force replaces the current one only if its priority is equal or higher. A weaker one is refused, and a debug build logs both, so a designer sees when two scripts are fighting.
3. **At once.** A forced state takes effect on the same tick, without waiting for a decision tick.
4. **Server only.** On a client, `force_state` does nothing and warns.

**Later:** a state's priority fading down to a minimum while it's active (section 14). It would reuse the persistence countdown (10.7).

### 10.7 Behaviours

*(Rewritten 2026-11-27 for one scoring model, the owner's intent: docs/pawn/AI_SCORING_PROPOSAL.md. Persistence went in 16.10 step 6a; its easing came back as modifier curves.)*

A behaviour's settings are in its definition (16.3); the node keeps its state.

```gdscript
class_name AIBehaviourDefinition extends Definition
@export var tag_requirements: TagQuery   # when it may run (owned tags; the state is ai.state.*)
@export var base_score := 50.0           # how much it wants to run: an open number, like an ability's priority
@export var needs_target := false
@export var presses_action: StringName = &""   # if set, skipped while that action can't start
@export var cooldown_ticks := 0          # hard gate: can't be chosen this long after it ends
@export var min_run_ticks := 0           # once chosen, normal decisions can't replace it for this long
@export var interrupt_threshold := 0     # while it runs, only events of this priority or higher can replace it (below)
@export var cannot_be_interrupted := false   # runs until it finishes, whatever happens
@export var score_jitter := -1.0         # ± random offset on its score, in score units; -1 = the manager's default_score_jitter
@export var tick_interval_ticks := 1     # while running, tick() is called every this many ticks
@export var modifier_always: AIBehaviourModifier    # behaviour modifiers it gives itself (10.13): always,
@export var modifier_on_start: AIBehaviourModifier  # as it starts,
@export var modifier_on_end: AIBehaviourModifier    # and as it ends

class_name AIBehaviourBase extends Node
func is_available(context) -> bool    # its conditions; override for code of its own
func score(context) -> float          # base_score; override to work it out in code (modifiers and jitter still apply)
func enter(context) -> void
func tick(context) -> Status          # starts steps with values: start_step(&"MoveTo", {"goal": point}) (2026-11-27, step 7 of 16.10)
func exit(context, reason) -> void
```

**The score.** One open number. A behaviour's result at a decision is its score with behaviour modifiers (multiplied, then added to, or overridden: 10.13), plus its jitter. "Highest" and "lowest" are only the result plus and minus the jitter, not settings.

**Easing.** A modifier can follow a drawn curve (10.13): a Chase given threshold +40 as it starts, easing to 0 over 2 s, is hard to interrupt at first and then gives way; a score ×1.3 easing to ×0.8 by 10 s lets other behaviours have a turn after a long chase. That's what persistence was for.

**Interrupts.** *(Claude 2026-11-09, from the owner's review: a behaviour must be able to lock out others, except high-priority forces, or everything.)* Each event that could replace the running behaviour has a priority:

| Event | Priority |
|---|---|
| A normal decision | 0 |
| A state change | the new state's priority |

While a behaviour runs, an event replaces it only if all three hold:
- it isn't `cannot_be_interrupted`;
- the event's priority is its interrupt threshold or higher (with modifiers);
- for a normal decision, its minimum run (with modifiers) has passed.

So, with the t0 states:
- The default (threshold 0, no minimum run time) can be replaced by anything.
- **Threshold 15** ignores normal decisions and a drop back to Alert (10), but gives way to Combat (20). Good for a heavy attack that shouldn't be cancelled by a passing thought.
- **`cannot_be_interrupted`** runs until it returns SUCCEEDED or FAILED, even if its state no longer allows it. Use it sparingly. Only the pawn being removed still ends it, and `exit` gets the reason "removed". While the AI is paused (10.3), it pauses with it and carries on afterwards.

A berserk effect raises a threshold with a modifier.

**Hard gates stay separate.** `cooldown_ticks` and `min_run_ticks` are promises a designer can rely on, not tendencies. They're checked before any scoring. The minimum run time also stops a behaviour that steps itself aside from swapping back and forth every decision.

**Jitter.** Each behaviour has its own `score_jitter`; -1, the default, uses the manager's `default_score_jitter` (0). A game sets the default on the AI brain it gives every pawn. The manager's `jitter_draw` draws it at every decision, or once per pawn and behaviour for its life (a fixed personality). Modifiers change it in play (a confused or drunk effect).

**t0 behaviours:**

| Behaviour | States | What it does | Step |
|---|---|---|---|
| Wander | Idle | Walks to a random reachable point nearby with `move_to`, pauses, and picks another | 8a |
| Look Toward | Alert | Stops and faces the last known position of the most aware entry | 8b |
| Investigate | Alert | Walks, without sprinting, to the last known position. Scores highest for an uncertain entry | 8b |
| Search | Alert | Runs to the last known position, then walks to a few random points around it. Scores highest for a certain entry that's stale | 8b |
| Chase | Combat | Follows the current target (10.5), holding `&"sprint"`, finding a new path every so often rather than every tick . Stops within 1.2 m (2026-11-09). *Claude 2026-11-09:* with `dash_to_close` on (off by default), it presses `&"dash"` when the target is 4 to 6 m away (`dash_to_distance`, `dash_from_distance`) and Dash can start. *Claude 2026-11-10:* 5.5 to 7.5 m, for the reworked dash (8.9) | 8b |
| Attack | Combat | Within MeleeAttack's `attack_range` minus `approach_margin`, faces the target and presses `&"primary"` (8.6) | 9 |

Because they all move with `move_to`, they cross nav links (jumps and drops) for free (section 7).

### 10.8 How the behaviour manager picks

*(Rewritten 2026-11-27: one open score, so ranges, floors and ceilings are gone; AI_SCORING_PROPOSAL.md.)* At each decision:
0. **Interrupts:** if the running behaviour can't be replaced by this decision's event (10.7: its interrupt threshold, `cannot_be_interrupted`, or its minimum run time), it keeps running and the decision stops here.
1. **Valid behaviours:** the ones whose tag requirements pass (the state is one of the owned tags) and that are switched on.
2. **Hard gates that cost nothing,** with no behaviour code run: drop any a modifier blocks, on cooldown, or needing a target when there's none.
3. **Results.** Each remaining behaviour's result is known before any of its code runs: its `base_score` with modifiers, plus its jitter. A behaviour with a `score()` of its own is known only once asked, so it goes first.
4. **The walk,** highest result first. For each: is it available (its conditions, or its own code), and could its action start, asked only on the way, availability first since it's usually judged from data and usually fails. As soon as the best so far is ahead of the next by more than the tie margin, the rest are skipped. Exact: nothing skipped could have won. A scripted score is asked once the behaviour is available, and its modifiers and jitter added.
5. **Jitter:** each behaviour's offset is within ± its jitter (10.7), a hash of (seed, pawn id, tick, behaviour name), or with the tick left out when drawn once per pawn. It doesn't depend on order or on which behaviours were skipped. The seed comes from the world seed, so a replay makes the same choices.
6. **Ties:** results within a small margin are a tie. With `randomize_ties` (default off) one is picked by the same hash. Otherwise the fixed order decides.
7. **Switching:** if the winner isn't the running behaviour, the old one's `exit` and its end modifier, then the new one's start modifier and `enter`.

Between decisions, only the running behaviour's `tick` runs, once per tick. When it returns SUCCEEDED or FAILED, the manager decides at once.

**Shared inputs** on the context: values many behaviours read, such as the current target, its distance, whether it's certain and how stale it is, and the most aware entry. Later, own health fraction and the last hit. They're worked out the first time something asks during a decision and kept until the next one, so if nothing asks, they cost nothing.

### 10.9 Timing and load

- **Decisions:** every `decision_interval_ticks` (15, four a second). In t0, each pawn is offset by its id, so a crowd doesn't all decide on the same tick. Whether a central queue with a budget replaces this is open question 11.
- **Woken early,** on the same tick: a new entity in memory, an entry becoming certain, a state change, a forced state, or the running behaviour finishing.
- **Sensing:** a full pass every 10 ticks and the cheap refresh every 5 (10.4), offset by pawn id the same way.
- **The running behaviour** ticks every tick. It should stay cheap: Chase finds a new path every so often, not every tick.
- **Later:** background threads for sensing and pathfinding (section 14). The main thread copies plain data, a worker does the work, and the result is used the next tick. The AI runs only on the server and is never rolled back, so a tick of delay costs nothing.

### 10.10 Step 8a, as built (Claude 2026-11-09)

**Where things are:**
- **Scripts:** `assets/scripts/ai/`:
  - `FadeProfile.gd`, `AIContextComponent.gd`
  - `AIStateManager.gd`, `AIStateBase.gd`, `states/AIIdleState.gd`
  - `AIBehaviourManager.gd`, `AIBehaviourBase.gd`, `behaviours/AIWanderBehaviour.gd`
- **Part scenes:** `assets/scenes/pawn/parts/AIContextComponent.tscn`, `AIStateManager.tscn` (with an Idle state) and `AIBehaviourManager.tscn` (empty), all three listed in `resources/pawn_defaults.tres`.
- **The pawn's AI step:** `Pawn._tick_ai` *(2026-11-16, pawn M1: now `AIContextComponent.run_ai`)*, called at the start of the pawn's input phase. Also on `Pawn`:
  - `runs_ai_here()`: offline, or on the server
  - `get_network_entity()`
  - `ai_context`, `ai_state_manager` and `ai_behaviour_manager`

**What differs from, or adds to, the text above:**
- **The default behaviour list is empty.** Every pawn gets the three AI parts, but no behaviours, so it stands still. That keeps everything that drives `AIController` directly working: samples, tests, and a game's own scripts. A pawn that should wander gets a Wander node, with the class `AIWanderBehaviour`, under its `AIBehaviourManager`.
  - An empty behaviour manager does nothing at all.
  - With behaviours but none able to run, the pawn stands still (`release_all`).
- **Decisions are asked for through the context.** `AIContextComponent.request_decision(priority, normal)` combines every reason for a decision in one tick into one decision, using the strongest reason: a decision tick, a state change, a force, or a force ending. The behaviour manager uses it up.
- **Random numbers:** `AIContextComponent.random_unit(salt)` is a small integer hash of (seed, pawn number, tick, salt), so nothing is stored between calls.
  - The pawn number is its network `entity_id`, or a hash of its name offline.
  - `random_seed` is a setting on the context, 0 by default, which a game can set from its world seed.
- **A forced state that runs out** hands back to the normal check on that tick (`check_force_expiry`), not at the next decision.
- **The AI controller:** *(2026-11-27, step 7 of 16.10: behaviours walk with their own MoveTo steps, which wait while the AI isn't in charge and find their path again once it is; the points below describe the order API that went.)*
  - While it isn't in charge, `move_to` remembers the point and returns true. `stop`, `move_in_direction` and `release_all` forget it, and none of them touch the player's path.
  - `is_following_order()` says whether its own walk is still under way. Behaviours use it rather than reading the path follower, so they work the same whether or not the AI is in charge.
- **`min_run_ticks` 0 means no minimum at all,** even for a decision at an earlier tick than the behaviour started.

**Tests:** `ai/tests/`, 106 checks between them:
- `fade_profile_selftest` (18)
- `ai_state_manager_selftest` (24)
- `ai_behaviour_manager_selftest` (64): every decision step, persistence, interrupts, Wander, the three `while_possessed` settings, clients, and rollback

`game_mode/tests/pawn_initializer_selftest` lists the three new default parts.

**Not built yet:** step 8b (10.4, 10.5, Alert and Combat, and the other behaviours), and the debug readout (open question 10). *(Claude 2026-11-09: 8b is built now, see 10.11.)*

### 10.11 Step 8b, as built (Claude 2026-11-09)

**Where things are:**
- **Scripts:** `assets/scripts/ai/`:
  - `AISensingManager.gd`, `AISenseBase.gd`, `senses/SightSense.gd`
  - `AIMemory.gd`, `AITargetSelector.gd`, `states/AIAwarenessState.gd`
  - `behaviours/AILookTowardBehaviour.gd`, `AIInvestigateBehaviour.gd`, `AISearchBehaviour.gd`, `AIChaseBehaviour.gd`
- **Part scenes:** `AISensingManager.tscn` (with a Sight node), `AIMemory.tscn` and `AITargetSelector.tscn`, added to `resources/pawn_defaults.tres`. `AIStateManager.tscn` now holds Idle, Alert and Combat, with the settings in 10.6.
- **On `Pawn`:**
  - `team` and `detectability` settings
  - `count_pawns_not_on_team()`, which counts the pawns in the tree on other teams *(2026-11-16, pawn M1: now the `TeamRegistry` module's `count_not_on_team()`, `GameMode.team_registry`)*
  - `ai_sensing_manager`, `ai_memory` and `ai_target_selector`
- **The AI step order:** sensing every tick it's due; then, on decisions, target, then state, then behaviour (`AIContextComponent.run_ai`, `Pawn._tick_ai` until pawn M1).

**What differs from, or adds to, the text above:**
- **Which way the eyes face:**
  - with a look target (`look_at_point`): where the AI looks
  - otherwise: the way the body faces
  - while a player has the pawn: where the player looks

  `AIController.is_looking_at_point()` is new for this *(2026-11-27: `is_looking_at_something()`, true while a running look step or a script's look aims it)*. Look Toward turns the eyes, not the body, so the model doesn't turn yet. Turning on the spot is open question 4 (facing).
- **The sight ray:** from 1.6 m above the feet to 1.0 m above the target's feet. Only `sight_blocking_mask` blocks it: layer 1, the world, by default. Pawns don't hide each other.
- **The time factor is capped at `max_gain_ticks` (30)**, so a long gap without checks doesn't give a huge gain at once.
- **Memory fades only while unseen.** Sightings at most `continuous_sighting_ticks` (30) apart, with no unseen check between them, count as one continuous look, so awareness doesn't fade between them. Without this, a target in plain view filled about 3% slower. *(Claude 2026-11-09: reading awareness between checks follows the same rule: while the last check saw the entity, at most `continuous_sighting_ticks` ago, it's held, and an entry held that way isn't forgotten. It starts to fade, counted from when it was last seen, once a check misses it or once that long passes with no check. Before, a certain target in plain view drifted down a little between checks, which the arena's readout showed as 99% and 100% flickering; the owner asked for the fix.)*
- **Uncertain entries stay at full awareness for 5 s before fading** (10.5, `uncertain_fade_delay_ticks`).
- **The sensing query** is a physics sphere on layer 2, returning at most `max_candidates` (32). It's skipped entirely when no pawn of another team is in the tree. This goes part of the way on open question 12.
- **Look Toward, Investigate and Search apply through `is_available()`, with fixed scores (min = max).**
  - Look Toward and Investigate apply while the most aware entry is uncertain.
  - Search applies while it is.
  - In Alert, with Look Toward and Investigate both on cooldown, nothing applies, and the pawn stands still until one does.
- **Behaviour defaults:**

  | Behaviour | Score | Cooldown | Other defaults |
  |---|---|---|---|
  | Look Toward | 0.6 | 180 ticks | looks for 60 ticks |
  | Investigate | 0.5 | 120 ticks | repaths when the last known position moves 2 m; arrived within 1 m |
  | Search | 0.7 | none | 3 points within 5 m, 30-tick pauses, sprints to the centre |
  | Chase | 0.8 | none | new path every 20 ticks or when the target moves 1.5 m; stops within 1.5 m; sprints |
- **Every t0 behaviour ticks every 5 ticks** (`tick_interval_ticks`, new in the base class, default 1). The AI controller follows paths every tick on its own, so a behaviour only re-aims. Timers inside behaviours count ticks with `context.current_tick`, not `tick()` calls, so they last the same at any interval.
- **Context shared inputs:** `current_target_index()` and `most_aware_index()`, worked out once per tick. Also `memory` and `target_selector`.

**Tests:** `ai/tests/`:
- `ai_perception_selftest` (53): memory, each part of sight's gain, eyes, teams, sensing on schedule and while possessed, and target selection.
- `ai_stealth_selftest` (18): the walkthrough in 10.6 with a real goblin and intruder, plus "never noticed" for a friend and an invisible pawn.
- `ai_stress` isn't pass/fail. It prints the AI's cost per tick for 50 to 400 pawns (numbers below). Switches: `--breakdown` (each part timed), `--no-sensing`, `--no-behaviours`, `--no-refresh`.

**Stress numbers** (Windows, the owner's PC, 2026-11-09). This is the worst case: two teams mixed on a grid 4 m apart, so every pawn has the 32-candidate maximum in sight and is fighting. The AI's cost is measured in TickDriver's input phase, with and without the AI parts.

| Pawns | AI per tick | Per pawn |
|---|---|---|
| 50 | 1.3 ms | 0.026 ms |
| 100 | 2.7 ms | 0.027 ms |
| 200 | 6.5 ms | 0.033 ms |
| 400 | 12.5 ms | 0.031 ms |

It grows in a straight line with the number of pawns. `ai_stress -- --breakdown` times each part through test-only subclasses. At 200 pawns, per tick:

| Part | ms | Notes |
|---|---|---|
| Sensing | 4.5 | the nearby-pawns query, 1.5 (about 61 µs each: Godot's shape query builds a dictionary per result); rays, 0.6 (about 2.7 µs each, about 220 a tick); the rest is GDScript per check: angle and distance maths and memory updates |
| Target selection | 1.1 | about 47 µs a call, scoring 32 entries |
| Asking the AI controller for input (path following) | 0.6 | |
| Running behaviours | 0.6 | Chase 0.6; path requests only 0.05 |
| Decisions | 0.4 | |
| State checks | 0.2 | |

Five fixes found with these measurements brought it down from 0.067 ms per pawn:
- The refresh checks only the current target, and sight works out its eyes once per pass.
- The two shared inputs are worked out separately.
- `tick_interval_ticks` on every behaviour (10.7); the t0 behaviours tick every 5. Chase went from 1.8 ms to 0.6 ms, because it had been repeating about a dozen small GDScript calls every tick, each costing 0.3 to 1.5 µs.
- Chase only calls `stop()` when it isn't already standing, and looks up its hands and memory once, in `enter()`.
- `AIMemory` looks entries up by id, not by searching. That barely changed these numbers, but it keeps lookups cheap for larger memories.

What was left was mostly sensing and target selection, both loops over plain data, so they moved to C++ (10.12). Fewer enemies in sight costs less, because sensing, target scoring and Alert's check all loop over what's in memory.

### 10.12 The C++ port (Claude 2026-11-09)

The owner's rule: port code that isn't hard coded and stays tunable from GDScript. Settings stay exported on the GDScript nodes and are handed to C++, and C++ runs the loops. It follows the same pattern as `NetCodec`: C++ when the navcore library loads, and the same thing in GDScript otherwise.

**What moved, in `native/src/`:**
- **`AIMemoryStore`** (`ai_memory_store.h/.cpp`), one per pawn. It holds memory's entries and does:
  - the awareness maths and fades. It reads each `FadeProfile`'s settings: mode, hold, fade, half-life and curve, sampled from the `Curve` itself. A profile whose script overrides `value_at()` is called instead, so a designer's own fade still works.
  - forgetting
  - the most aware entry
  - target scoring, with `AITargetSelector`'s formula
  - the sight check loop: angle, distance, detectability, rays and memory updates
- **`AIPawnGrid`** (`ai_pawn_grid.h/.cpp`), one shared by every pawn. It's a grid of every pawn, rebuilt at most once a tick on the first query, and returns the nearest pawns of other teams first. That answers open question 12: the `max_candidates` cap keeps the nearest. It replaces the physics shape query.

**The GDScript side:**
- **`AIMemory`** keeps every setting, both signals and the functions it had, and passes calls to its store. It picks `AIMemoryStore` (C++) when the class exists, or **`AIMemoryStoreGD`**, the old code moved into the same functions.
  - `AIMemory.use_native = false` forces GDScript for every memory made after it.
  - Fade settings are handed over whenever one changes, and again on every full pass, so edits inside a profile while the game runs apply within a pass.
- **`SightSense`** hands each pass to the store with its settings. `visibility_of()` and `has_line_of_sight()` stay in GDScript, for tests and debug readouts.
- **`AISensingManager`** uses the grid when the C++ library is there (`track_pawn` and `untrack_pawn`, called from `Pawn`), or the physics query otherwise.
- **`AITargetSelector`** has the store score every entry, unless its script overrides `target_priority()`. It notices that when ready, and then scores each entry in GDScript with the override, so a game's own rules always win.

**Kept the same both ways:** `ai_perception_selftest` runs the C++ store by default, and with `-- --gdscript-store` the GDScript one. A new check gives both stores the same calls and compares every answer: awareness for curve, half-life and script-made fades; the most aware entry; the target; and what's forgotten. They match exactly. `ai_stealth_selftest` also passes on both.

**Measured** (the same worst case, 200 pawns, 32 enemies each in sight):

| | GDScript store | C++ store |
|---|---|---|
| AI per tick, 200 pawns | 6.0 ms | 3.2 ms |
| Per pawn per tick | 0.030 ms | 0.016 ms |
| 400 pawns | 12.0 ms | 7.1 ms |

The C++ breakdown at 200 pawns, per tick:

| Part | ms |
|---|---|
| Sensing | 2.2 |
| …of which sight checks and rays | 1.0 |
| …of which the grid query | 0.4 |
| Chase | 0.7 |
| Asking the AI controller for input | 0.6 |
| Decisions | 0.4 |
| States | 0.2 |
| Target selection | 0.2, from 1.1 |

What's left is spread thin: the GDScript calls into C++ each pass, behaviours, and decisions.

**Not done:**
- ~~The Linux library hasn't been rebuilt.~~ *(Claude 2026-11-09: rebuilt, and every suite passed on Linux, the long network tests included.)*
- Background threads (section 14) are still later.

**Not built yet:**
- ~~being hit as a prerequisite (step 10)~~ *(built 2026-11-09)*
- ~~Attack (step 9)~~ *(built 2026-11-09)*
- the debug readout (open question 10)
- turning on the spot (open question 4)

---

### 10.13 Changing behaviour priority while playing *(Claude 2026-11-22: agreed with the owner the same day, after two drafts; built 2026-11-23, as built below)*

**Why.** Today a behaviour's priority (its score, 10.7) is fixed: its `max_score` and curves, plus per-pawn persistence, jitter and interrupt overrides. Behaviour priorities should change with game circumstances (a "Charge!" shout, fear, an enraged boss, a squad order), and that's how AI behaviour will be modulated from now on. Abilities already have a way (`AbilityPriorityPart`, 8.11); behaviours have none. The first user is the mass battle test, switching the whole fight between melee and ranged.

**It's part of the behaviour manager.** Changing how behaviours compare is the manager's job, so the machinery lives there, not in a separate piece. Whatever does the changing (an effect, an ability, a squad leader's script, a test) calls it from where it lives:

```
behaviour_manager.add_score_modifier(modifier: AIScoreModifier, source: Object)
behaviour_manager.remove_score_modifier(source: Object)
```

**`AIScoreModifier`**, a definition (variants as for every definition), designer-made:
- `applies_to`: which behaviours, as a tag query over the behaviours' own tags ([tag spec 4](../tags/TAG_SPEC.md))
- `amount`: added to their scores; negative lowers
- `duration_ticks`: how long it lasts; the manager turns it into a tick deadline when it's added and drops it then. 0: until removed.
- `ongoing_requirements`: a tag query over the pawn's owned tags (tag spec 3); it counts only while that passes. Empty: always.
- `conditions`: optional conditions over AI inputs, for numbers (the target within 10 m)
- `blocks`: on, it makes the behaviours it applies to unavailable while it counts, instead of adding to their scores ("no keeping distance during Charge!")
- `granted_tags`: tags the pawn owns while it's active, so other queries can see it
- `wakes_decision`: on, adding it asks for a decision at once, as a state change does. Off by default: 300 pawns deciding on one tick is a spike.

**Keyed by source.** Each source's modifiers are kept apart: two sources stack, and each removes only its own.

**In the pick (10.8).** *(Claude 2026-11-27: superseded by one scoring model. Modifiers multiply, then add to the score itself, and can follow a curve; see the modifier below and 10.8.)* Before each decision the manager drops modifiers past their deadline and works out, for each behaviour, the sum of the modifiers that apply to it and count now, and whether a blocking modifier closes it. The sum is added wherever persistence is added (the ceiling in step 3, the floor, the result in step 4), so pruning stays exact and it reads in the same units as `max_score` (Chase 0.8 + 0.1 beats KeepDistance 0.85). A blocked behaviour is dropped with the hard gates in step 2. The C++ decider (`AIBatchDecider`) gets the sum and the block per behaviour slot when they change, and the GDScript twin does the same; the parity test covers both (rule 8).

**Behaviour tags and tag requirements.** Behaviours get `tags`, from the one tag registry (tag spec 2). Built-in defaults: Chase `ai.stance.melee`, KeepDistance `ai.stance.ranged`; others as they're needed. A behaviour may also carry `tag_requirements`, a tag query over the pawn's owned tags; while it fails, the behaviour is unavailable (step 2).

**Determinism and replay.** The AI runs only on the server and isn't rolled back (10.2); modifiers come from server-side code and effects, so replaying those replays the decisions. The decision recorder logs each behaviour's modifier sum and blocks beside its score, so the readout shows why a behaviour won.

**Curves** *(2026-11-27, AI_SCORING_PROPOSAL.md)*. An `AIBehaviourModifier` can follow a drawn `curve`: how strongly it applies, from -1 to 1, over `curve_input` or over the ticks since it was added (60 a second). At strength s a multiply m becomes `1 + (m - 1) × s`, stopping at ×0 when reversed, and an add a becomes `a × s`; overrides and blocks ignore curves. Both deciders read the same baked table (`AIBehaviourModifier.CURVE_POINTS` strengths over the curve's domain), so they agree to the bit. A time curve settles into the fixed numbers once past its domain (a tick deadline), then costs nothing.

**Charges (limited uses), and the stances.**
- `AbilityDefinition.max_charges` (0: no limit) and `AbilityBase.charges_spent`, pushed so it rolls back. A start spends one; an ability with none left isn't ready.
- `charge_restore_ticks`: while any are spent, `charges_restored` come back every so many ticks (0: never, the original design). The restore is a tick deadline. All are refilled on revive. A manual reload can come later, as an ability that refills another's charges. *(Revised 2026-11-23, the owner: a designer setting for how many come back each time; the test uses a long restore that gives back a full magazine.)*
- `max_charges` is the ability's own value, with hooks to change it permanently (its base) and temporarily (modifiers that end at a tick deadline, keyed by source) *(the owner, 2026-11-23)*.
- `has_charges_tag`: a tag the pawn owns while the ability has charges left. Owned tags are counted, so with two ranged abilities the tag stays while either has charges.
- KeepDistance gets `tag_requirements: all_of [status.has_ammo.ranged]`. Out of bolts, Chase (close in and melee) wins. With bolts, modifiers decide which stance wins. No new behaviours: KeepDistance is the ranged stance and Chase the melee one.
- The bolt attack gets `max_charges = 3` and `has_charges_tag = status.has_ammo.ranged`.

**The mass battle test** *(scrapped 2026-11-23, the owner: the four-faction archers shoot until they're out of bolts, then melee, which tests the switch with every other system at once)*. Was: `--alternate=N` switches every N seconds: melee mode adds a "Charge!" modifier (`applies_to any_of [ai.stance.melee]`, +0.1) to every pawn's behaviour manager, ranged mode removes it. The test loops over the pawns itself; a helper for a team or everyone waits until squad orders or game modes need one. Each row says its mode, with a swings line beside the bolts line. Test-bed code only (rule 6).

**Tests.** Decider parity with modifiers and blocks; the behaviour manager (raise, lower, block, deadline expiry, ongoing requirements, tag requirements, wakes_decision, two sources stacking and removed apart); charges (spent, not ready at 0, restored over time, refilled on revive, rolled back, the tag); the stance switch (out of bolts → Chase).

**Depends on** the tag spec's merged registry, owned tags and tag queries (its build steps 1 and 2).

**Decided (the owner, 2026-11-22, agreeing the recommendations):** `wakes_decision` opt-in, off by default; a has-charges tag rather than an out-of-charges one; a timed charge restore on the definition, manual reload later; no many-pawns helper in the base yet. "Priority" stays the word for a behaviour's standing: close-enough terms are fine, this isn't a copy of another system.

**As built (Claude, 2026-11-23):**
- **Behaviours:** `tags`, `tag_requirements` (a `TagQuery`; `allowed_states` is gone, the built-ins ask for their `ai.state.*` tag), and `enabled` (off: never chosen, the way an inherited scene switches one off). A running behaviour that fails its requirements, is blocked or switched off isn't held by `min_run_ticks`; its `interrupt_threshold` and `cannot_be_interrupted` still hold it, as through a state change. `AIBehaviourManager.check_running` asks for that decision at the next AI step when the owned tags or modifiers change.
- **Modifiers:** `AIScoreModifier` (a `Definition`) with `applies_to`, `amount`, `blocks`, `duration_ticks`, `ongoing_requirements`, `granted_tags`, `wakes_decision`. `conditions` (numbers from AI inputs) isn't built: inputs are worked out in C++ at each decision, so it needs the decider to read conditions per modifier; added when something needs it. The sum is added to persistence before the ceiling, floor and result (as one boost, so both deciders agree to the bit). C++ gets the owned tags as words, the sums and the blocked mask when they change (`set_owned_tags`, `set_modifiers`); the brain gets each behaviour's requirements as masks and `enabled`.
- **Records:** owned tags, and each behaviour's modifier sum and rule (`tags`, `blocked`, `off`).
- **Charges:** `AbilityDefinition.max_charges`, `recharges` (off by default: the original design, no refill), `charge_restore_ticks`, `charges_restored`, `restore_all_charges`, `has_charges_tag`; on the ability `charges_spent`, `next_restore_tick` (a deadline), `max_charges_base` (`set_max_charges`), `max_charges_changes` (`add_max_charges_change` by name, with a deadline), all pushed and rolled back. A ranged attack's `has_charges_tag` is `status.has_ammo.ranged`, and Keep Distance requires it.
- **Ability start gates:** `AbilityDefinition.start_requirements`, checked with readiness; owned-tag changes move `readiness_version`. A query naming `ai.*` warns.
- **The test:** the four-faction archers (`archer_bolt_attack.tres`, 6 bolts, all back after 10 s) shoot until empty, then melee. `archer_switch_selftest`.

**Decided (the owner, 2026-11-23):** `allowed_states` becomes a tag gate (AI states are `ai.state.*` tags); abilities get start gates (tags required or blocking, only tags clients also have); behaviours give persistent orders (19.10 in the netcode spec), built before charges; every timer is a tick deadline unless there's a good reason; the workarounds these replace are removed as they land.

## 11. `PawnInitializer` (built 2026-11-07, step 4)

- A `GameMode` module. The pawn calls `GameMode.pawn_initializer.initialize(self)` from its own `_enter_tree`.
- It adds each default part the pawn doesn't already have. A part placed in the pawn's scene is kept as it is, so a designer can override any default by adding their own with the same name.
- **The defaults file:**
  - `resources/pawn_defaults.tres`, a `PawnDefaultsRes` listing part scenes. The project setting `project_base/game_mode/pawn_defaults` can name another.
  - For t0 it lists today's parts: `scenes/pawn/parts/ControllerManager.tscn` (with its `AIController`), `NavigationManager.tscn`, `StatManager.tscn`, `AbilityManager.tscn`, and, from step 8, `AIContextComponent.tscn`, `AISensingManager.tscn` (with Sight), `AIMemory.tscn`, `AITargetSelector.tscn`, `AIStateManager.tscn` (with Idle, Alert and Combat) and `AIBehaviourManager.tscn` (with no behaviours). *(Claude 2026-11-08: this line still named `GroundMovement`.)*
  - Each part is a small scene, so its settings can be changed in the editor.
- A part's name is its scene's root node name. Parts are added in the list's order, the same on every machine.
- **The game's default AI brain** *(Claude 2026-11-16, the owner's call: "give it the default AI brain for this game mode ... behaviour we can set via the game mode")*: `PawnDefaultsRes.ai_brain`, an `AIBehaviourManager` scene with behaviours as children. "Brain" is the everyday name; formally it's a **behaviour set**, the utility-AI term (Dave Mark's IAUS, Apex) for the behaviours a scoring manager picks between, since ours isn't a behaviour tree. The owner kept the name. A shared-resource version (one `.tres` for every pawn, per-pawn state in the manager) was discussed and set aside: its gains are spawning and memory, which have cheaper fixes first. A pawn whose scene has no `AIBehaviourManager` gets it instead of the plain one. That's the players' pawns: the ControllerManager runs the player's controller while they have the pawn, its AI only senses and remembers (`while_possessed`), and when they let go (U, V) the AI takes over with this brain. Before, their behaviour list was empty, so a pawn let go of stood still. The arena samples set it on their copy of the game's defaults while they run (`ArenaSample._use_level_defaults`, `_ai_brain()`): `samples/arena_brain.tscn` (the goblins' six behaviours) in the arena, and `samples/faction_brain.tscn` (those plus heavy attack, parry and going to the rally point, the soldiers' set) in the faction arena and mass battle. No orders or RTS commands: that's a separate design.
- **Ways out:**
  - One pawn, every default: `Pawn.fill_in_default_parts` off.
  - One pawn, some defaults: `Pawn.skip_default_parts`.
  - The whole game: leave the module out of `GameMode`'s list.
- **Never added by it:** `TickStateComponent` and `NetworkEntity`. `NetworkSession` reads them as soon as it creates a pawn, before the pawn joins the tree, so they stay in the pawn's scene, along with the network input and state lists. Everything else that was a default in `pawn.tscn` moved to the defaults file.
- Test: `game_mode/tests/pawn_initializer_selftest`.

---

## 12. t0 build order

*The first tier 0 build, before the redesign; kept as the record of how it was built. The current build order is 16.10.*

1. **This spec agreed.**
2. **Inputs and controllers:** `ControllerBase`, `PlayerController` moved onto it, the input command with named actions, and the fading missing input. **(Built 2026-11-07.)**
3. **`ControllerManager`.** **(Built 2026-11-07, with an `AIController` placeholder.)**
4. **`PawnInitializer`** and the defaults file. **(Built 2026-11-07.)**
5. **`StatManager`** and stat nodes for movement. **(Built 2026-11-07.)**
6. **`AbilityManager`, `AbilityBase`, Walk, Jump and Sprint**, replacing `GroundMovement`. The existing pawn, possession and network tests must still pass. **(Built 2026-11-07.)**
7. **`NavigationManager`**, with click-to-move moved onto it. **(Built 2026-11-08 as 7a.)**
   - **7b, nav phase 3 (links):** **(Built 2026-11-08.)** Both kinds, the owner's choice: placed (`NavLink` markers through `NavLinkModule`) and found automatically at ledges and gaps. `NavigationManager` presses each link's action. Nav spec section 19.1.
8. **AI** (section 10, agreed 2026-11-09), in two parts:
   - **8a, deciding:** **(Built 2026-11-09, see 10.10.)**
     - `FadeProfile`
     - `AIContextComponent` with `while_possessed`
     - `AIStateManager` with priority picking and forced states with priorities
     - `AIBehaviourManager` with interrupts, gates, ranges, jitter per behaviour, ties, the fixed order and persistence
     - `AIController` keeping its last order while not in charge

     An Idle state and Wander prove it, with no senses. Decisions offset by pawn id.
   - **8b, noticing:** **(Built 2026-11-09, see 10.11.)**
     - the `team` number and `detectability` on the pawn
     - `AISensingManager` with `SightSense` and the cheap refresh
     - `AIMemory` with awareness that fades by profile
     - `AITargetSelector` with `force_target`
     - Alert and Combat as `AIAwarenessState` nodes
     - Look Toward, Investigate, Search and Chase

     Then a stress-test run with a few hundred AI pawns, to decide whether sensing and memory move to C++.
9. **More abilities:** Dash, then MeleeAttack. **(Built 2026-11-09, see 8.6.)** Also Knockback, ability interrupt priorities, lag compensation for melee, and the AI's Attack behaviour.
10. **Teams and the fight loop:** damage, death. Being hit becomes an Alert and Combat prerequisite (10.6), and damage adds threat for target selection (10.5). **(Built 2026-11-09, see 8.7.)**
11. **Leftovers from t0:** pawns not stacking, saving terrain edits.
   - **Saving terrain edits:** **(built 2026-11-09)**
     - `TerrainEditLog.save_to_file()` and `load_from_file()` store the log as a "PBTE" header followed by its `to_bytes()`.
     - A save writes a temporary file and renames it over the old one, so a crash mid-save never leaves a broken save; loading falls back to the temporary file.
     - Designer settings: `save_path`, `load_on_start`, and `save_every_seconds` (0: only when the log leaves the tree).
     - Only the server or an offline game saves and loads.
     - Missing, broken, or different-ground files are refused, and nothing changes.
     - Tests: in `terrain/tests/terrain_edit_selftest`.
   - **Not built:** merging old edits, so a chunk edited many times builds more slowly. Pawns not stacking.
12. **Playing by hand,** with real Host and Join windows. *(Claude 2026-11-09: the test level is built, pulled forward at the owner's request; the playing by hand itself is the owner's.)*
   - **`assets/scenes/samples/arena_sample.tscn`**, with `samples/ArenaSample.gd`: you against waves of goblins, offline or with Host and Join.
   - **The world** is the pawn sample's: terrain, streaming and nav.
   - **Goblins** (`arena_goblin.tscn`, an inherited pawn scene) are red, on team 1, with all six t0 behaviours.
   - **Keys:** WASD, Shift to sprint, Space to jump, Left Alt to dash, the left mouse button to swing; R for a new wave; Tab to possess a goblin and back; F3 for the readouts.
   - **The readout** over each goblin shows its state, its running behaviour, its awareness of your pawn and its Health. It's sample code; open question 10 is still the base's version.
   - **Deaths are this sample's rules:** bodies are removed after 3 s, and a dead player is revived where they fell after 3 s.
   - **Test:** `samples/tests/arena_sample_selftest`, a headless smoke test: a wave, noticing, a fight, the readouts, a kill, removal, another wave.
   - *(Claude 2026-11-09, the owner's requests:)* debug shapes (`AbilityDebugDraw`, 8.6): swing spheres for 2 s and dash trails for 1 s, hidden with F3. Goblins have Chase's `dash_to_close` on, so a chase switches between Walk, Sprint, Dash and the swing. Each readout shows the goblin's last ability, marked "(running)" while it runs. The test checks the shapes appear and fade, and that chasing goblins sprint, dash and swing.
   - *(Claude 2026-11-09, the owner's request:)* longer cooldowns in this level only (`ArenaSample.DEBUG_COOLDOWNS`), so the switching is easy to see: MeleeAttack 1.5 s, Jump 1 s, Dash 3 s, Sprint 8 s. *(Claude 2026-11-10: MeleeAttack 0.8 s and Dash 6 s now, 8.9.)* Knockback and Death keep none: a cooldown on Death would make a revived pawn unkillable for a while. A timer that had no cooldown is registered for rollback when the pawn spawns (`TickStateComponent.add_state_properties`), the same on every machine.
13. **t0 docs:** an overview, plus a reference for every class and function.

### 12.1 What a whole pawn costs (Claude 2026-11-09)

The owner asked for pawn physics diagnostics, to find the next bottleneck after the AI. `pawn/tests/pawn_stress` isn't pass/fail; it prints tables. It puts 100 to 800 pawns on flat ground, one tick per physics frame, in three scenes:
- **standing:** the default parts without the AI, nobody moving. The floor cost of a pawn existing.
- **wandering:** one team, every pawn wandering. Movement and collisions; sensing finds nobody.
- **fighting:** two teams mixed together, with all six t0 behaviours: chasing, swinging, knockback, deaths.

It prints `TickDriver`'s phases (input, which includes the AI; simulate, which is the abilities, gravity and `move_and_slide`; record, which saves rollback state) and Godot's physics frame (the phases plus the physics engine's own step). The physics frame column is a median, because Godot's monitor adds up every step taken in a late frame.

Measured on the owner's PC, Windows, C++ memory store, ms per tick. The budget at 60 ticks a second is 16.7 ms.

| Scene | Pawns | Input + AI | Simulate | Record | All phases | Physics frame |
|---|---|---|---|---|---|---|
| standing | 100 | 0.35 | 1.96 | 4.63 | 8.23 | 10.4 |
| standing | 200 | 0.78 | 4.11 | 8.68 | 16.17 | 21.0 |
| standing | 400 | 1.50 | 7.59 | 17.72 | 32.25 | 35.3 |
| wandering | 100 | 1.12 | 2.63 | 4.52 | 9.60 | 11.0 |
| wandering | 200 | 2.38 | 5.13 | 8.88 | 19.08 | 21.3 |
| wandering | 400 | 4.71 | 9.84 | 18.46 | 38.53 | 42.3 |
| fighting | 100 | 2.21 | 3.20 | 4.47 | 11.37 | 14.3 |
| fighting | 200 | 4.40 | 5.49 | 8.86 | 21.75 | 24.2 |
| fighting | 400 | 9.52 | 11.94 | 19.12 | 46.36 | 50.0 |

800 pawns cost 71, 83 and 97 ms, the same per pawn. Everything grows in a straight line.

**What it shows:**
- **A pawn costs about 0.1 ms per tick,** so about 150 fit in a 60 Hz tick on this PC, on one thread, with nothing else running. Fighting adds about a third.
- **The physics engine itself is cheap:** Jolt's own step is the gap between the last two columns, 2 to 5 ms even at 400 pawns.
- **Recording rollback state is the biggest single cost,** about 45 µs per pawn per tick, more than the abilities and `move_and_slide` together, and more than the AI even in a fight. Every pawn's `TickStateComponent` copies all its listed properties into the history each tick: position, velocity, every ability's timers and Health. It does this offline and on the server too, where nothing ever rolls back. *(Claude 2026-11-09, corrected: the server does read the history, but only the newest tick, and only on snapshot ticks, every 2nd tick at 30 snapshots a second. Recording also rounds the live values each tick, which the server needs so its simulation matches clients' predictions.)* Open question 16.
- **Simulate** is about 20 µs per pawn standing and 30 µs fighting: the abilities in GDScript, and `move_and_slide`.
- **The rest of the phases** (before the tick, capturing input, after the tick) is about 13 µs per pawn.

**After: recording in C++, and saving only what's read** *(Claude 2026-11-09, the owner's call: open question 16, then C++)*. Two changes:
- **`TickStateRecorder`** (`native/src/tick_state_recorder.*`) runs the recording loop: read each property, round it, write it back if rounding changed it, copy it into the history slot. It takes over once every entry is matched to a node and its encoding settled; `TickStateComponent.gd` keeps everything else (matching entries, picking encodings, warnings) and is the fallback where the library is missing. Rounding calls the engine's own `snapped`, `snappedf` and `wrapf`, the functions `StateEncoding.quantize` calls, so the two give the same values by construction. `tick_state_selftest` checks it: 86,884 values and encodings compared, and whole recordings of an entity with every kind of entry, tick by tick, all exactly equal. `TickStateComponent.use_native = false`, or `-- --gdscript-record` in that test, uses GDScript.
- **`TickStateComponent.history_interval_ticks`** says which ticks are saved; the rest are only rounded, so the simulation is the same. `NetworkEntity` sets it: every tick on a client, only snapshot ticks on a server (`NetworkSession.get_snapshot_interval()`), and none offline, where no inputs are saved either. `NetworkEntity.keep_history_offline` turns offline saving back on, for a single-player game that rolls back. Entities `NetworkSession` never configured, as in most tests, save every tick as before.

Measured with `pawn_stress -- --sizes=100,400` and its new `--history=` and `--gdscript-record` switches, ms per tick:

| Scene, pawns | Record: GDScript, every tick (before) | Record: C++, every tick (a client) | C++, every 2nd tick (a server) | C++, never (offline) | All phases: before | All phases: C++, every tick |
|---|---|---|---|---|---|---|
| standing, 100 | 4.75 | 0.44 | 0.41 | 0.38 | 8.41 | 3.93 |
| standing, 400 | 18.89 | 1.91 | 1.62 | 1.52 | 34.33 | 16.31 |
| fighting, 100 | 4.49 | 0.52 | 0.47 | 0.44 | 11.31 | 7.40 |
| fighting, 400 | 19.54 | 1.96 | 1.91 | 1.68 | 47.27 | 28.24 |

- **Recording went from about 47 to about 4.5 µs per pawn per tick,** about 10 times faster. A whole tick at 100 standing pawns went from 8.4 to 3.9 ms; a fighting one from 11.3 to 7.4 ms.
- **Saving less barely matters now:** what's left is reading and rounding each value, which every tick needs; copying it was the cheap part. The history setting is still worth having, since it's free.
- **About 210 fighting pawns fit in a 60 Hz tick on this PC now,** against about 130 before, going by the whole physics frame at 400 (one thread, nothing else running). Standing pawns: about 360, against about 180.
- **The biggest cost now is simulate,** about 19 µs per pawn standing and 29 fighting: the abilities in GDScript and `move_and_slide`.

**Inside simulate** *(Claude 2026-11-09, the owner asked; `pawn_stress -- --breakdown`, through the test-only `TimedAbilityManager`)*. Microseconds per pawn per tick, at 400 pawns (100 was within about 10%):

| Scene | Simulate | Abilities | …locomotion (Walk, Sprint) | …actions (checking presses, running ones) | …counters and locks | The rest: `move_and_slide`, gravity, bookkeeping |
|---|---|---|---|---|---|---|
| standing | 19.2 | 13.7 | 5.9 | 4.2 | 3.6 | 5.5 |
| wandering | 24.3 | 14.1 | 6.2 | 4.2 | 3.7 | 10.1 |
| fighting | 29.9 | 17.1 | 7.2 | 5.7 | 4.1 | 12.8 |

- **The abilities' GDScript is most of simulate: 55 to 70%.** It costs about 14 µs even for a pawn standing still with nothing pressed, because every tick walks every ability: counting cooldowns and buffers down, calling `every_tick()`, rebuilding the locks, checking each action for a press, and Walk reading its stats.
- **`move_and_slide` is the smaller part:** about 5 µs standing and 10 to 13 moving, and it's already engine C++.
- The timing itself adds well under 1 µs per pawn.
- **So the next gain is cheap GDScript work, not threads or C++:** skip what an idle ability doesn't need (counters only for abilities with a cooldown or buffer running, `every_tick()` only where an ability overrides it, the action loop only when something is pressed, buffered or running) and cache stat reads. A guess: abilities from about 14 to about 6 µs standing. Not built; it waits for the owner. Then the AI in a fight (about 22 µs), then the other phases (about 12 µs, mostly saving inputs, still GDScript, which `pawn_stress` pawns do because no session configures them; offline and on a server it's skipped).

---

## 13. Open questions

| # | Question | Current thinking |
|---|---|---|
| 1 | How many ticks a missing input takes to fade | A few ticks; to tune by playing |
| 2 | Where the action list is declared | A resource, like the tag declarations |
| 3 | Combos: one ability with steps, or several abilities chained | One ability for now |
| 4 | Facing: who turns the pawn | Walk faces the move direction; abilities may take over (aiming, attacks). *(2026-11-09: Dash faces its direction and MeleeAttack faces the look direction when they start, 8.6. Turning on the spot without an ability is still open.)* |
| 5 | Teams | **Settled 2026-11-09:** a `team` number on the pawn, enough for sensing to tell friend from foe (10.4). Neutral pawns and factions later |
| 6 | Death | **Settled 2026-11-09:** an ability, `DeathAbility`, started when the Health stat reaches 0 (8.7). The owner's call |
| 7 | Animation: which part plays the Kenney Mini Characters' built-in animations (walk, sprint, jump, die, melee) | Probably a part that listens to the ability manager and `state_changed`. Not decided |
| 8 | Whether `AIMemoryFact` is reused as is, or copied | **Settled 2026-11-09:** neither. Tier 0 uses no legacy code, and memory is packed arrays rather than an object per fact (10.5) |
| 9 | Forced states: does a new force always replace the old one, or does each force carry a priority, so a weaker one can't override a stronger one? | **Settled 2026-11-09:** forces carry a priority, because behaviour interrupts need one (10.6, 10.7). Forced targets use the same rule (10.5). *Since 16.10 step 6b there's no forcing: a taunt is threat in memory, a scripted state a tag a state's conditions accept (16.5).* |
| 10 | A debug readout above each AI pawn: state, awareness bars, the top three scores | **Built 2026-11-28 (step 8a):** `AIReadoutView` on F11, a diagnostics view, debug builds only (diagnostics README) |
| 11 | Spreading AI work: each pawn offset by its id, or a central queue that runs at most N decisions and sensing passes per tick (an `AIUpdateScheduler` `GameMode` module), so a struggling host reacts later instead of dropping frames | t0 starts with offsets. Claude suggests the queue, with a count budget rather than milliseconds, so results match across machines. Not agreed yet |
| 12 | A cap on sensing: at most N rays per pass, nearest first | Claude suggests it with the 8b stress test. Not agreed yet |
| 13 | A switch that turns stealth off for a game (awareness fills at once), so autobattler fights start straight away | The default numbers already make close sight nearly instant. Not agreed yet |
| 14 | `personality_jitter`: a fixed score offset per pawn and behaviour, so one goblin is a bit more aggressive than another | Claude's suggestion; could wait. Not agreed yet |
| 15 | The target's value is called `detectability` (1 = normal, lower = harder to detect) rather than "stealth factor" | Claude's suggestion, so the name says what it does. Easy to rename |
| 16 | **Settled and built 2026-11-09** (12.1): recording runs in C++, and is saved only where it's read. The owner's call. Was: recording rollback state only where it's read: a client's predicted entities every tick, the server on snapshot ticks, and offline never. Recording is the biggest cost per pawn (12.1). *(Claude 2026-11-09: this said nothing on the server reads it; snapshots do, see 12.1.)* | Claude suggests it as the first thing to try, before moving recording to C++. Lag compensation keeps its own position history in `NetworkEntity`, so it wouldn't be affected. It changes the netcode core, so it waits for the owner. Not agreed yet |

---

## 14. Deferred, not t0

- Other pawn body types, such as rigid bodies, as separate classes.
- Response-curve scoring for behaviours. *(Built: AI scoring, [AI_SCORING_PROPOSAL.md](AI_SCORING_PROPOSAL.md).)*
- Deciding less often for AI far from players.
- Stat modifiers. *(Built: 16.10 step 3b.)*
- Anti-cheat.
- `TerrainBodyLifter` folding into the terrain edit manager (t1).
- **AI, from the 2026-11-09 decisions:**
  - Hearing and sounds. Sounds with unknown sources would set AIs investigating friendly or neutral AIs once factions exist, and need too many safeguards for t0. Noted for deeper simulation later. *(Superseded 2026-11-24: hearing with footsteps is in tier 0, 16.6, built in 16.10 step 8.)*
  - Persistence flags (such as counting from when a behaviour ends, clearing on a state change, flipping on failure). *(Moot: persistence went in 16.10 step 6a; behaviours give themselves modifiers instead.)*
  - A state's priority fading down to a minimum while it's active.
  - Running sensing, pathfinding and other heavy work on background cores.
  - Partial cover (several rays per target) and a ramp that speeds up awareness under a steady gaze.
  - The AI behaving differently because a player has the pawn, built only if a game needs it.
  - Rolling back the AI's decisions, for games where clients predict the AI or use lockstep networking (10.2). The pawns it drives already roll back.
- **Abilities, from step 9 (2026-11-09):**
  - Cancel windows: an action cancellable only during some of its phases, such as recovery. Noted by the owner. *(Built: per-step interrupt thresholds, 16.7.)*
  - Invulnerability during a dash, combos, and hit effects shown on clients. *(Dash invulnerability and combos built: 16.10 step 4 and abilities. Hit effects on clients still open.)*
- **Shortcuts to redo** *(Claude 2026-11-15)*. These work and are tested, but were built as special cases, and need a proper implementation pass later:
  - **Parry** *(flagged by the owner 2026-11-15: hacky; Claude 2026-11-17: redone as hit interceptors, section 8.23; redone again in 16.10 step 4b as a running effect granting `status.parrying`, and interceptors are gone)*. `AbilityManager` keeps a list of `ParryAbility` nodes by type and asks them in `parry_hit()`; `AbilityBase` carries `on_parry_effects` and `on_parry_self_effects`, which every ability has; `EffectApplier` has an `ON_PARRY` trigger; `Pawn._take_hit` asks for parries by name. The proper version: hit interceptors, abilities that can inspect an incoming hit and change or stop it, switched on by state tags.

---

## 15. Tick foundations: t0 prep for tier 1 *(Claude 2026-11-09)*

**Why.** Tier 1 moves server-side work to plain data on worker threads: AI sensing and thinking, then crowd movement (section 12.1, and the owner's scheduler: work that doesn't fit on the main thread overflows to workers, with results due on a fixed tick). That only goes smoothly if the tick already has clear rules about what runs when and who writes what. The owner's words: "solidify the foundations so later work like this we build on it is rock steady". The owner asked for this prep and left the spec to Claude's judgement; it isn't separately agreed.

**Not in t0:** the scheduler, worker threads, the shared table of pawn data, crowd movement and flowfields.

### 15.1 The per-tick contract

One tick runs these phases, for every pawn, in a fixed order (`TickDriver`):

| Phase | What runs | A pawn may write | It may read |
|---|---|---|---|
| before tick | snapshots applied, corrections (clients) | — | — |
| input | AI (server and offline), then the controller in charge | its own input, its own AI parts | other pawns' positions and teams, its own memory |
| capture | inputs saved for replays and snapshots | — | — |
| simulate | abilities, gravity, `move_and_slide` | **only itself**. Effects on another pawn, such as a hit, are queued (15.4) | other pawns' positions, through physics |
| after simulate | queued hits delivered, in a fixed order | the pawn being hit | the hit |
| record | rollback state rounded and saved (`TickStateRecorder`) | its own listed properties (rounding) | — |
| after tick | snapshots sent (server) | — | — |

**The rules:**
1. **Pawns are processed in a fixed order** in every phase: the order they joined the tick driver, which on a server is the order of their entity ids. A result must never depend on another pawn having gone first in the same phase, which is what will let tier 1 run one phase's pawns in parallel.
2. **In simulate, a pawn writes only itself.** Anything aimed at another pawn is queued and delivered after simulate (15.4).
3. **Reads of other pawns in the input phase see last tick's results,** because nothing has moved yet this tick. Tier 1's shared table works the same way: jobs read a frozen copy of tick T-1 and write only their own slots.
4. **Every piece of per-tick logic needs a reason to run** (15.2, 15.3). Idle logic costs nothing.

**Known exceptions, for tier 1 to tidy:**
- Sensing reads other pawns through the shared `AIPawnGrid`, built on the first query of a tick. It's read-only and rebuilt once a tick, so it already fits rule 3.
- `AITargetSelector.force_target` (a taunt) writes into another pawn's AI immediately. It's rare and comes from game code, not from a phase.

*Claude 2026-11-09 (scaling spec step 3, 5.1): both tidied. Sensing's search and visibility read the shared pawn table, on worker threads; what's left on nodes is read-only. A force or taunt asked for during a tick (`force_target`, `force_state` and their releases) is queued and applied at the start of that pawn's next AI step, in the order asked; between ticks it applies at once, as before.*

### 15.2 Gates and channels in abilities

Before, the `AbilityManager` touched every ability every tick: counting every cooldown and buffer down, calling every `every_tick()`, rebuilding the locks, checking every action for a press, and Walk reading five stats. About 14 µs per pawn even when idle (12.1).

Now each piece runs only when something gives it a reason:
- **Counting down** only for abilities with a timer running (a run, a cooldown or a buffered press). The manager keeps that list and rebuilds it only when a timer starts or reaches 0: the timers' setters tell it, so a rollback that loads new values is noticed too.
- **`every_tick()`** only on abilities whose script overrides it, found once from the script (Jump, in t0).
- **The input channel:** this tick's presses are one bit calculation (`held_actions & ~previous_held_actions`, limited to the actions any ability answers to). With no press, nothing buffered and no action running, the action step is skipped.
- **Locks** are rebuilt only when an action starts or stops.
- **Stats:** Walk (and Sprint) keep their five stat values and read them again only when a stat changes. `StatManager.version` goes up whenever a stat's value changes, or a stat is added or removed.

Timers stay counters, not "ready at tick N" deadlines. With the list above, an idle ability is never touched anyway, and counters stay one byte on the network; deadlines would be absolute tick numbers, several bytes each, in every snapshot.

### 15.3 Resting pawns

A pawn **rests** on a tick when all of these hold:
- `sleep_when_idle` is on (the default; a designer can turn it off per pawn)
- it's grounded, its velocity is exactly zero, and it has no move input and no held actions
- nothing has moved it since its last tick (a teleport, or `TerrainBodyLifter` raising it)
- its `AbilityManager` has no timer running, and every ability with `every_tick()` agrees (`AbilityBase.can_sleep()`; Jump does once its time off the ground is 0)
- it isn't one of its check ticks: every `sleep_check_ticks` (15) it runs a full tick anyway, staggered by entity id, so ground that went away under it is noticed within a quarter of a second

A resting pawn skips its abilities, gravity and `move_and_slide`, and only does its bookkeeping. **What wakes it:** any input or press, any ability starting (a hit's knockback, Death), any velocity, being moved, or a check tick.

**It's a pure rule of the pawn's state and the tick number,** with nothing remembered, so there's nothing extra to roll back, and a server and a client predicting the same pawn rest on exactly the same ticks.

Things to know:
- A standing pawn used to be nudged out of the way by `move_and_slide`'s depenetration when another walked into it. A resting one is nudged only on its check ticks, so crowds can press together a little more between checks.
- The AI still runs on a resting pawn (the input phase), so a goblin that decides to move wakes on its next tick.

**Three flags that sound alike** *(Claude 2026-11-15, the owner's request: "document each meaning well because this is ripe for confusion")*. They're different things, set by different code, for different reasons:

| Flag | What it means | Still ticks? | Who sets it | Wakes when | How to read it |
|---|---|---|---|---|---|
| **Sleeping** (the standard physics name; called resting until pawn M1, 2026-11-16) | Idle: this tick it skipped its abilities, gravity and `move_and_slide`. A cost saving that changes nothing anyone can see | Yes: input and AI every tick, and a full tick every `sleep_check_ticks` | The pawn itself, worked out fresh every tick (above) | At once: any input, ability, velocity or being moved | `Pawn.is_sleeping`; `S` in replay labels |
| **Frozen** | Switched off completely: no ticks at all, no AI, no physics, left out of snapshots, but all its state kept as it was | No | `AIActivationManager`, for an AI pawn with no chunk source of its own where the ground around it isn't loaded (`set_frozen(true)`) | When the ground around it is loaded again | `Pawn.is_frozen()`; `F` in replay labels |
| **Paused** | The whole game stopped, every pawn at once. Not a pawn flag | No | The game (the arena's P key, offline only) | When the game unpauses | `get_tree().paused` |

A pawn can be sleeping and later frozen, but never both on the same tick: a frozen pawn doesn't tick, so it doesn't decide whether to sleep.

**Keeping the world loaded** *(Claude 2026-11-16, pawn M2, the owner's call: a flag on the pawn, with the streaming code in the streamer)*:
- *(2026-11-19, state store step 3: superseded. The source is a part again, `PawnStreamingSource`, a default part that counts while a player has the pawn or with its `keeps_world_loaded` on, with the game's distances; the pawn keeps `is_keeping_world_loaded()`. State store spec 12.8.)*
- **What a pawn holds:** `keeps_world_loaded`, a flag that replaced `ai_loads_chunks`. A player's pawn always keeps the world loaded; this flag is for AI pawns that should too, such as heroes.
- **The source contract:** a pawn is a chunk source itself, in `StreamingSource.GROUP`, and makes no `StreamingSource` node. The chunk streamer, the nav feeder and the replay read any member of the group through five things: `global_position`, `load_distance`, `nav_distance`, `counts_on_this_machine()` and `distance_moved_since_last_check()`. That's what a `StreamingSource` node has too.
- **The distances** are the game's setting, `PawnDefaultsRes.world_load_distance` (320 m) and `world_nav_distance` (128 m), not each pawn's.
- **The AI switch-off** watches every pawn and leaves running any that counts on this machine, checking each time it looks. A possession is checked at once. Nothing has to be told when the flag changes, so the bug of 2026-11-15, a hero left unwatched, can't come back.

### 15.4 Hits are delivered after simulate

`Pawn.receive_hit()` called **during simulate** (an ability hitting) queues the hit. After every pawn has simulated, the queue is delivered in a fixed order (by the attacker's entity id, then the target's, then the order they were queued), through the new `TickDriver.after_simulate` signal. Called at any other time (game code, tests) it takes effect at once, as before.

- So a hit's result never depends on whether the target simulated before or after the attacker. Before, a target that had already simulated started its knockback a tick later than one that hadn't.
- Hits still land in the same tick: the damage, death and knockback start are in that tick's recorded state and snapshot.
- `MeleeAttackAbility.hit_landed` still goes out when the swing finds the target; the target's own `hit_received` goes out when it takes the hit.

### 15.5 Ready for the shared table (design only)

The recorder already reads every pawn's hot values once a tick, in C++. In tier 1, the same read can fill the shared table that AI jobs and the pawn grid use instead of each asking nodes: dense slots, one array per field, entity id to slot, slots kept in entity-id order. Nothing in 15.1 to 15.4 gets in the way of that; nothing of it is built in t0.

### 15.6 As built, and measured *(Claude 2026-11-09)*

**Where it lives:**
- Gates: `AbilityManager` (`timers_changed()`, `can_sleep()`, `_timed`, `_every_tick_abilities`, `_action_bits`), the timer setters in `AbilityBase`, `AbilityBase.can_rest()` (Jump overrides it), Walk's `_refresh_stats()`, `StatManager.version`.
- Sleeping (resting until pawn M1): `Pawn.sleep_when_idle`, `sleep_check_ticks`, `is_sleeping` (for readouts and tests) and `_can_sleep()`.
- Hits: `Pawn.receive_hit()` queues during simulate; `TickDriver.after_simulate` and `TickDriver.is_in_simulate()`.

**Tests:**
- `ability_selftest`: `every_tick()` runs only where overridden (found in an inner-class script too), a timer written from outside counts down at once, Walk picks up a changed stat.
- `pawn_selftest`: a standing pawn rests 28 of 30 ticks; it wakes for input, a teleport, a hit's knockback, and ground taken away (on its next check tick); and the same walk, stop, jump and stand script ends **exactly** where a never-resting pawn does (0.0000 m apart).
- `combat_selftest`: the same swing with the two pawns joining the tick driver in both orders gives the same tick, damage and knockback path; the target takes the hit after simulate, in the same tick it lands.
- Every other suite passes unchanged.

**Measured** with `pawn_stress -- --sizes=100,400 --breakdown`, microseconds per pawn per tick at 400 pawns, against the morning's numbers (12.1):

| Scene | Simulate: before | now | Abilities: before | now | Physics frame at 400: before | now |
|---|---|---|---|---|---|---|
| standing | 19.2 | 2.7 | 13.7 | 0.4 | 20.1 ms | 11.0 ms |
| wandering | 24.3 | 11.5 | 14.1 | 2.9 | 24.2 ms | 19.7 ms |
| fighting | 29.9 | 23.8 | 17.1 | 10.0 | 32.4 ms | 28.1 ms |

- **Standing pawns are about seven times cheaper to simulate,** and a whole tick for 400 of them nearly halves. Wanderers rest between wanders, so they halve too.
- **Fighting gains less** (about 20%), because fighting pawns are moving and pressing: they really do need their abilities and `move_and_slide` most ticks. About 235 fighting pawns now fit in a 60 Hz tick by the whole physics frame, against about 210 this morning. Fights are where tier 1's AI-on-workers and crowd movement come in.
- **What a standing pawn still costs** is mostly outside simulate: about 13 µs of the other phases, mostly saving its inputs, which `pawn_stress` pawns do because no network session configures them. A real server or offline game skips that (12.1).

**Finer gates** *(Claude 2026-11-09, the owner asked whether simulate's logic could be gated further)*:
- Built: the ability loops test precomputed input bits (`AbilityBase.trigger_bit`) instead of looking each trigger's name up every tick, and the action step keeps what started as bits instead of building a Dictionary every tick. At 400 fighting pawns, abilities went from 10.0 to 8.3 µs per pawn, and simulate from 23.8 to 22.1.
- Tried on paper and left out: skipping Walk on ticks where it would change nothing. A moving pawn's velocity is rounded to 1 mm/s after every tick, and Walk sets it back to the exact target speed, so a moving Walk always has real work and would almost never skip. Making it skip would mean Walk aiming at already-rounded speeds, a behaviour change for about 2 µs.
- What's left in a fighting pawn's simulate (about 22 µs) is mostly `move_and_slide` (about 14), which can't be skipped for a moving pawn at full detail. Tier 1 takes it on: `docs/scaling/SCALING_SPEC.md`, sections 7 and 8.

---

## 16. The pawn redesign *(agreed with the owner 2026-11-23 and 2026-11-24, component by component; the decisions and how they were reached are in [REDESIGN_LOG.md](REDESIGN_LOG.md). Steps 1 to 8 of 16.10 built; 9 to 11 to come)*

The pawn, its components and the AI, abilities and effects that run on them, rebuilt around data definitions, one shared step system, one modifier rule and a handful of shared services. This section is the design as decided; where it says **Today**, that's the code as it stood before the refactor. What's built is noted step by step in 16.10; [PAWN_CHECKPOINT.md](PAWN_CHECKPOINT.md) is a short refresher.

### 16.1 Principles

- **The base is a toolkit:** a stable scaffold for the owner's games, so features stay general. It builds the machinery and its dials; how a game feels is tuned when there's a game. A working mechanism stays unless it blocks the design.
- **A brain per pawn is the core,** plug and play, with as little infrastructure as possible. Optimizations that bypass it (batching many pawns' AI in C++) are opt-in extensions the base provides and builds well, never required.
- **Designer-first:** settings in definitions, edited in the inspector, with variants (`based_on`); code where it's needed, data where it's cheap.
- **Every timer is a tick deadline** (the tick it ends); remaining time is the deadline minus the current tick. **Version counters** say what changed (a number raised at each change; a reader copies again only when it differs; they only go up, so higher is newer, and a rollback can't confuse them). Deadlines say when; counters say whether.
- **Settings are ticks at 60 a second** everywhere (AI, abilities, effects), converted once to the match's rate; a designer helper converts to and from seconds, and the inspector shows the seconds beside each value.
- **Standard entry points:** no system reaches into another entity's components; it calls the entity's public entry points or sends an event, whether the caller is the entity itself or another.
- **C++ and GDScript twins stay** as long as they don't misbehave or cost too much of the development cycle (the aim: the base's tier 1 or 2 with them intact).
- **Names:** Unreal's terms first where one fits; "component", never "part"; short class names where clear.

### 16.2 The pawn and its components

**The body** (`Pawn`, a `CharacterBody3D`): the body never rotates (rotating it caused local-versus-global mistakes); **`facing`** is a normalized Vector3 (replacing `yaw`), used for looking and everything else, a flyer's full 3D direction included, and sent compactly (yaw and pitch, or an octahedral encoding). Only the visual turns. It keeps its tick order, its general flags and references to its components:
- **Input phase:** the AI step, then the controller manager's input. **Simulate phase:** the status manager's due deadlines, abilities, gravity, one move (the crowd mover's, or `move_and_slide`). Hits are delivered after every pawn has simulated (16.7).
- **Load step** (`tick_step` 1, 2 or 4, staggered by entity number, `ticks_elapsed`, `due_tick`): as today.
- **Sleeping until the next deadline:** components report their next deadline and the pawn sets `due_tick` to the earliest, so cooldowns and buffs no longer keep a pawn awake every tick (today any running timer does).
- **Freezing** (`set_frozen`), **teleporting** (`teleport`), the **rollback floor rebuild** (`rebuild_floor_on_rollback`): as today.
- **Linger is general:** a despawned entity lingers, hidden, not ticking and not colliding, until everything that still needs it ends (projectiles, effects it applied, sounds, scheduled actions it booked); `linger_until(tick)` keeps the latest.
- **One join point:** the pawn registers once with an **entity registry**, which tells the services subscribed to it (entity table, crowd mover, tick driver, significance manager), instead of reaching five services itself.

**Its components (6):**

| Component | What it does |
|---|---|
| `ControllerManager` | Who's in charge (this machine's player, a remote player, the AI, or nobody) and this tick's input, which rolls back (16.4) |
| `AbilityManager` | Starts, runs and cancels abilities, from input actions and gameplay events (16.7) |
| `StatusManager` | Stats and the effects acting on them, resistances, stat thresholds (16.8); today's `StatManager` and `EffectManager` merged |
| `OwnedTags` | The tags the entity owns now, counted; on any entity, not only pawns |
| The AI tree | `AIManager` with the thin `AIController` and the AI's sub-managers (16.5) |
| `PawnStreamingSource` | Keeps the world loaded around the pawn while a player has it, or always with `keeps_world_loaded` (a hero); an off switch, `active`; joins the streaming group only while it might count; its load and nav distances handed to it from the pawn definition |

Also in the scene, as today: `TickStateComponent`, `NetworkEntity`, `Visual`, the collision shape.

**Gone:** `NavigationManager` (16.6), `AITargetSelector` (16.6), `AIDecisionModule` and `AIInputs` (16.5), the "hands" `AIController` that held orders, `HitInterceptor` and `EffectApplier` nodes, behaviour persistence, forcing.

### 16.3 Building pawns: definitions, sets and spawning

**The pawn initializer builds each component** in a fixed order, from the game's defaults plus a **`PawnDefinition`** per pawn kind. For each component it may give:

| It gives | How the component is made | When |
|---|---|---|
| a premade scene | instantiated | a component a designer built and tuned in the editor |
| a definition | the component's script made in code and handed the definition (`apply_definition`) | a component fully described by data |
| nothing | the game's default, or the pawn scene's own | the component doesn't vary for this kind |

- **Precedence:** the pawn scene's own node, then the pawn definition's, then the game's default, so a pawn built by hand in the editor still works. `fill_in_default_components` and `skip_default_components` as today (renamed); the `ai_brain` special case goes.
- The same choice holds inside components: an ability or behaviour in a set is a scene or a definition. A definition names the script it makes; names come from the scene's root or the definition, never build order (names set the decider's order, random numbers and rollback paths). If spawning in code is slow, each pawn definition is built once and kept as a packed scene in memory.
- **Settings: typed reads, generic writes.** Code reads `settings.<name>` directly; writes from outside (`ability.cooldown = x`) go through one generic `_set` (and `_get`) routed to the node's own variant, with the "no writes to a shared definition in play" error; `_get_property_list` can show a node's settings as overrides. No hand-written forwarders.
- **Ids** come from the `DefinitionRegistry` (Godot resource UIDs, a small index on the wire), extended to every definition folder; premade scenes have UIDs too.

**Resources:**

| Resource | Holds | Examples |
|---|---|---|
| `PawnDefinition` (an archetype) | the body scene; per component a scene, a definition or nothing; tags given at spawn; the eye height | swordsman, archer |
| `AbilitySet` | abilities, each a scene or a definition | movement, sword, bow |
| `AIBehaviourDefinition` | a behaviour's settings, with variants; a subclass per kind with settings of its own | Chase, Attack |
| `BehaviourSet` | behaviours, each a scene or a definition | melee fighter, ranged |
| `Faction` | name, team, colours or looks, its spawn list | red goblins, the players' soldiers |
| `SpawnList` | pawn definitions with weights or shares | three quarters swordsmen, a quarter archers |

- **Combining sets:** behaviours are kept sorted by name, so set order doesn't change decisions; two entries with the same name: the later replaces the earlier (set order, then entry order).
- **Granting and revoking, keyed by source:** `grant_set(set, source)` and `revoke_set(source)` on the ability manager and the behaviour manager; a unit's own sets come from its pawn definition, a pickup's from the pickup. **Behaviours can be swapped in play in tier 0** (the AI is server-only and never rolls back): changes wait for the pawn's next AI step, the name order is kept, C++ gets the new brain. **Ability grants in play are tier 1:** rolled-back granted lists, a scheduled tick, and the AI gaining a behaviour for the ability (named by the ability definition's `ai_behaviour`) if none of its behaviours carries the ability's tag.
- **Spawning** takes a pawn definition or a spawn list, and a faction (one spawner makes a mixed squad); a spawn message says "pawn definition, faction, sets" by id. The faction sets team and look. Delays (respawn, body removal, `after_seconds`) are actions booked with the tick scheduler.

### 16.4 Input and controllers

- **The controller manager** holds this tick's input (move direction, look direction, held buttons, view lag; rolled back), checks a client's input on the server, and covers missing input. **Input is controller-agnostic and blocked by tags:** while the entity owns a tag matching `input_blocked_by` (`status.dead`, `status.stunned`, a cutscene's tag) it forwards none (Unreal GAS's blocking tags). With **no controller registered, input is cleared** (today the last input stays). UI input (menus, inventory, diagnostics, save and load) never goes through the pawn. `possessable` stays a flag.
- **Controllers only give input,** through `take_input_command`, exactly alike: the `PlayerController` (devices, look modes, spectating; a small **step host** runs click-to-move as a `MoveTo` step on the owner's machine and sends the result as input) and the thin **`AIController`** (a child of the AI manager; registers with the controller manager; hands over the input command the running behaviour's steps write). A pawn without AI has no AI controller. Other drivers (cutscenes, scripted sequences, replay playback) register controllers of their own.
- **Later:** camera handling moves out of the player controller into a player camera component (Unreal's `PlayerCameraManager`); input mapping contexts (switchable binding sets, Unreal's Enhanced Input) when a game needs them.

### 16.5 The AI

```
AIManager                    the AI step, this AI's working state, the request inbox; pawn.ai
├─ AIController              hands over the input the steps write
├─ AISensingManager
│  └─ SightSense, HearingSense, DamageSense, ...
├─ AIMemory                  this AI's fact table, plus the sources it may read
├─ AIStateManager
│  └─ Idle, Alert, Combat, ...
└─ AIBehaviourManager        owns its AIDecider
   └─ Chase, Attack, KeepDistance, ...   (each with its steps)
```

- **The AI step, in separable phases** (so a batch runner can drive them for many pawns): apply the request inbox; senses send stimuli and memory applies them and forgets; a decision when due or woken; selectors and queries (the target among them); the state; the behaviour decision; the running behaviour's steps. The decision runs on the server only; on a client the AI manager runs the steps only. `while_possessed` decides how far it runs while a player has the pawn.
- **The request inbox:** every request from outside the AI (add or remove a behaviour or modifier, a game's writes) is queued and applied at the start of the pawn's AI step, in the order asked. One that another pawn's AI makes during its own AI step applies at the start of the next tick's (built 2026-12-08, the AI batcher's rule: no result depends on which pawn ran first). Waking a decision is `request_decision(priority, normal)`; stimuli carry an urgency that calls it (a grenade breaks `min_run_ticks`). **No forcing:** a taunt is an interaction label and threat in memory; a scripted state is a tag a state's conditions accept.
- **Behaviours** (data on `AIBehaviourDefinition`s): tag gates (`tags`, `tag_requirements`, `enabled`), conditions and score curves over selectors (data, scored in C++), or **scripted** (their own `is_available()` or `score()` code; GDScript answers for that behaviour only, C++ scores the rest). `cooldown_ticks`, `min_run_ticks`, `interrupt_threshold`, `cannot_be_interrupted`, jitter as today. **No persistence:** a behaviour applies modifiers to itself (`modifier_on_start`, `modifier_on_end`); if flip-flopping shows up, a `switch_margin` on the AI manager (hysteresis). Behaviours run queries over memory and expose results as the fewest values and tags a decision needs (cached with deadlines when expensive), and choose which action to press (melee within reach, fire otherwise). Branching is decisions, not steps (Chase seen, and walking to the last known position, are two behaviours).
- **Behaviour modifiers** (`AIBehaviourModifier`): the generic modifier (16.9) targeting behaviours by tag, plus `blocks`, `ongoing_requirements`, `granted_tags`, `wakes_decision`, a deadline, keyed by source. Statuses like confusion (jitter ×10) or berserk (threshold overridden) need no code of their own.
- **States** pick one mutually exclusive tag (`ai.state.*`) by priority: each state is a priority, a tag and conditions over selectors (the same condition system as behaviours); Idle has none. A state may still use code.
- **Deciding in C++:** each behaviour manager owns an **`AIDecider`** (was `AIBatchDecider`) with one row, through an `AIDeciderBridge`; compiled brains are shared through a static store keyed by what they're compiled from (the description: not the definition ids alone, since a behaviour's own conditions can come from the pawn's abilities, such as Attack's reach); facts reach it through version counters read before deciding; C++ or GDScript is the pawn's `decides_in` (on the AI definition once there is one) and a project setting (`project_base/ai/all_decisions_in_gdscript`); shadow mode, the stale-fact check and the all-GDScript switch (F10) live in diagnostics (`AIDecisionChecks`) and tests. The **opt-in batch runner** holds many rows when a game turns it on.
- **Roles and squad assignments are status effects** (16.8): tags plus an `AIBehaviourModifier`; a squad coordinator is game code using the inbox, tags, modifiers and memory sources.

### 16.6 Memory, senses, selectors and queries

- **Memory is a fact table** (a knowledge base): a row per entity the AI knows, keyed by entity number (pawns, structures, hazards, objectives, pickups); a column per property, as parallel arrays. Columns have a type (number, ticks, position, true or false, tags, entity), a default, an optional fade (worked out when read), and a **write rule** (add up to a cap, keep the larger, overwrite, add tags). Default columns come from the AI definition on the same machinery as a game's own; forgetting is a rule as data.
- **Sources are flexible:** each AI's own table, plus the sources it's given (a squad's, the world's, a game's own), registered by name; map knowledge every AI has (cover markers, fixed stations, objectives) lives in a shared source, not copied. The AI's own facts (game-written values, `action_ready`, query results) live in its **`self` source**, a one-row table: the blackboard.
- **Awareness and certainty are two numbers,** each 0 to 1 and fading: awareness (does it know the entity is around; drives states) and certainty (how sure of the details: true position, what it's doing; drives targeting and responses). **Observed tags** (the entity's tags as last sensed, such as `status.powered_up`) count above a certainty threshold. **Interaction labels** (`interaction.attacked_me`, `interaction.taunted_me`) with optional lifetimes.
- **Senses send stimuli; memory applies them** (Unreal's AI perception split). A stimulus: the entity, awareness and certainty gains, a position and its precision, observed tags, interaction labels, an urgency. Strength = the source's strength × a distance falloff × the sense's multiplier. Senses are nodes, any number per pawn, each with a definition (range, cone, interval, weights, distance curves), adjusted by modifiers ("blinded": sight's certainty gain ×0); how a sense detects is code. **Polled** (sight, batched in C++ beside `AISensingJob`) or **event-driven** (hearing, damage). Humanoid defaults: sight gives high awareness and certainty; sound moderate awareness, low certainty.
- **Tier 0: sight, hearing and a damage sense.** Moving pawns make footstep sounds at set tick intervals, louder and more often with move speed, heard by pawns in range (measured at crowd scale: the reason hearing is in tier 0). The damage sense turns hits into stimuli (the attacker, where it came from), replacing the AI manager's last-hit facts.
- **What can be sensed:** an `AIStimulusSource` component on any entity, with its kind as tags and the senses that can detect it; pawns get one by default.
- **Selectors** name what conditions, steps and queries read: `<source>:<what>/<column>` (`target/certainty`, `max/awareness`, `count/hazard.grenade`, `nearest/cover/distance`, `squad:target/threat`, `self/action_ready/primary`), backed by a few operators (a row, max, count, nearest with a tag, a computed distance), each written once in C++ and once in GDScript. Each brain lists the selectors it reads; they're worked out once per decision. Replaces `AIInputs`.
- **Queries** score memory rows with weighted terms and write their result to a `self` key: an entity, entities, a location or locations (Unreal's blackboard keys set by EQS queries). **The current target is a query** (awareness, nearness, threat, game terms, ties by entity number, a switch margin for the current target), replacing `AITargetSelector`. Attack slots and attack tokens are examples of what a game might keep in a shared source.
- **Cost:** costs follow the columns touched, not how many exist; 100 number columns are about 800 bytes a row. Packed arrays grouped by type, never a dictionary per row. Memory isn't in the state store.

### 16.7 Steps, abilities and hits

**One step system, two users.** A `Step` base and a `StepTimeline` (today's ability timeline, lifted out of `AbilityBase`): entries start at a tick, after another entry starts or ends (with a delay), or on a condition; steps end on a duration or when they say done; several run at once; the timeline's state rolls back. **Each ability and each behaviour owns its own timeline;** there's no shared per-pawn timeline. `AbilityStep` extends `Step` with its interrupt threshold (cancel windows) and ending when its action is released.
- **Behaviour steps** are child nodes of behaviours; a running behaviour's timeline runs until the behaviour is overruled or completes, and its steps write the AI controller's input (one writer per channel: move, look, buttons; the later step on the timeline wins an overlap). **They run on every machine,** like ability steps: which behaviour runs and its timeline's state are shared, rolled-back state, so the **order stream** sends behaviour and step starts with their values (positions, entity numbers, tags; never references into memory), and its keyframe is the timeline state.
- **The step library:** `MoveTo`, `Follow`, `KeepAwayFrom`, `StopMoving`; `LookAt`, `LookInDirection`, `StopLooking`; `Press`, `Hold`, `Release`; `Wait`, `WaitUntil`, `Repeat`, `RunQuery`, `GrantTag`; background steps (Unreal's behaviour-tree services) that run alongside ("press dash when the target is 4 to 8 m away"). Values are selectors. Bespoke steps are code nodes. Today's behaviours become definitions built from library steps where they can.
- **Movement:** `NavServer` (C++) finds paths, with its queue and per-tick budget. A **path follower** class, held by a `MoveStep` base that `MoveTo`, `Follow` and `KeepAwayFrom` extend, keeps the waypoints, gives the direction to the next, presses a link's action, holds its deadlines, and rolls back with its step. Paths are refreshed from `NavServer` on a deadline, and at once when the pawn is off its path past a threshold (knockback, push, teleport), the goal moved past a threshold, or a link timed out. `LookAt` aims from the body's single **eye height** (sight looks from it; a ranged muzzle is an offset from it). Later: multimodal movement (walking and flying) needs more than one path domain.

**Abilities** (`AbilityManager`, `AbilityBase`):
- Starting, cancelling, press priority, combos and rollback as today. **Interrupts as today** (the dials exist; feel is tuned in a game): `category` and `extra_categories`, `locks_out`, `interrupt_priority` against `interrupt_threshold`, `cancelled_by`, per-step thresholds, and modifiers adding to priority and threshold. Hyper armour is a higher threshold; Death (1000) cancels everything.
- **Abilities start from input actions or gameplay events** (`event.hit.taken`, `event.health.depleted`), through the same start rules; an event carries a payload (the hit, the reaction's start values).
- **Charges belong to each ability** (spending, restore deadlines, refilling on a revive event), exposed as a tag (`status.has_ammo.ranged`) and an observable count with a version counter.
- Which effects apply when lives in definitions: `HitDefinition.effects` (to the target on a hit), `AbilityDefinition.start_effects` (to the pawn itself on start).
- The interrupt table's text dump lives in diagnostics.

**Hits:**
1. The attacker's step books the hit with the **tick scheduler**: delivered after simulate, ordered by attacker, target and queue order.
2. On delivery the target's **hit ability** runs, instantly, in the hit ability's own category, which no ability locks out. Its start requirements decide whether the hit counts at all: **ignored** with `status.hit_immune` (set pieces, environments, entities that react only to particular abilities).
3. **Blocked** hits are received (the AI notes the attack, records see it) but their payload stops: parrying (a status effect granting `status.parrying`; the parry's cone and reply come from that effect; it reflects the hit to the attacker, and a reply can itself be parried), `status.invulnerable`, `status.dead`.
4. Otherwise the status manager applies the hit's effects, and events go out: the reaction named by the hit's definition, with its start values (a strong blow's long knockback, a quick strike's flinch), and Death when Health crosses 0. Resolution runs on the server; reactions are ordinary abilities on every machine.

### 16.8 Status: stats and effects

- **Stats** (nodes for now): **base** (the designer's number), **max** (base with modifiers; `value` on a stat that doesn't run down), **current** (for stats that run down, such as Health: rolled back, changed only on the server). A version counter. With the entity table in use, a stat with no column asks for one when it initializes.
- **Every change to a current value goes through `change_current(stat, amount, source)`,** which checks the stat's thresholds (data: Health at or below 0 sends `event.health.depleted`, at or below 25% `event.health.low`) and sends an event at once when a change crosses one, carrying its source. A value restored by a snapshot or rollback fires nothing.
- **Effects** (resources) hold two lists, by timing: **modifiers**, held while the effect lasts (`StatModifier`, `ResistanceModifier`, `AbilityModifier`, `AIBehaviourModifier`), and **effectors**, fired on application and at each period, on the server (`StatChangeEffector` for damage and heals, `KnockbackEffector`, `LifestealEffector`). On application the modifiers take hold first, then the effectors fire.
- **Active effects:** a compact rolled-back list, each entry the effect's id, the tick it ends, the tick of its next period, stacks and its source's entity number; **no countdowns**, nothing done between deadlines; a "lasts until removed" duration. A harmful effect's periodic tick is blocked by the same tags as a hit. Stacking and removal by tag as today.
- **Resistances:** base values from the status manager's definition, resistance modifiers on top.
- **Damage taken** goes out as an event with its source (how the AI notes threat).

### 16.9 Shared machinery

- **One entity number** for every entity (the network id, or a hash of the path in the scene tree): AI, hits, effect sources, ties, staggers. Replaces `number_of`, `HitInfo.key_of` and instance-id fallbacks.
- **The entity registry and the entity table:** entities join once; `PawnTable` becomes **`EntityTable`** (`SharedEntityTable`), keyed by entity number, holding any entity, with columns added, switched on and off at any time; `team` and `dead` become columns. **One column architecture** for the entity table and memory's fact tables, and the same column types and registration for the state store (which fixes an entity's columns at creation: a column granted in play is a tier 1 gap).
- **One modifier shape and rule** for stats, abilities and behaviours: a target (a stat by name, abilities by tag, behaviours by tag), a number (any number setting), multiply, add and an optional override (the last added wins). **The order is fixed for now: multiply, then add** (`base × multiplies + adds`), which curbs stat inflation; multiplies combine (the owner's call, 2026-11-24). A designer-chosen order (a game-wide default in the game mode, overridable per stat or target) may be a feature later.
- **The tick scheduler** (netcode spec 19.4): actions booked for a tick and a point in it, in a fixed order: hit delivery, spawns and despawns, respawn and body-removal delays, possession hand-offs, terrain edits.
- **One deterministic random service:** a stateless, counter-based generator (a hash of seed, key, tick and salt), a static class with no autoload (`unit`, `signed`, `range`, `int_range`, `pick`), the match seed from the game mode, twinned in C++. Debug tools meant to be random and terrain noise stay apart.
- **Tags on any entity;** events are tags with payloads.
- **The significance manager** (Unreal's idea): AI activation (freezing where the ground isn't loaded, stepping by distance) and the load ladder's overload rule in one game mode module, out of the tick driver. The ladder tries a lower step after comfortable load and counts overrunning frames (built 2026-11-24, singletons changelog).

### 16.10 Build order (tier 0)

Each step keeps behaviour the same where it isn't meant to change, passes the affected suites plus the arena smoke tests, and is measured at a size that stays on load step 1 (`--size=25` on the owner's machine) headless and windowed, reporting the ladder step.

1. **Foundations:** one entity number; the deterministic random service; ticks at 60 everywhere with the seconds helper; the tick scheduler (v0: hit delivery and delays). *Built 2026-11-24: `EntityNumber` and `Pawn.entity_number()`, `DeterministicRandom` (C++ twin), ability, effect and spawning settings in ticks at 60 with the Tick Seconds inspector plugin, `TickScheduler` carrying hits and spawning delays. Left for later steps: `HitInterceptor.active_seconds` (interceptors go in step 4), offline effect sources by number (the registry, step 9), sending the match seed to clients.*
2. **The step core:** `Step` and `StepTimeline` lifted out of `AbilityBase` (ability tests unchanged); generic `_set` and `_get` settings for abilities. *Built 2026-11-24: the step core (`steps/`), and generic settings (no forwarders; outside reads and writes by name, inside reads typed through `settings`). Left: showing a node's settings as overrides in the inspector.*
3. **The status manager:** the merge; deadlines; modifiers and effectors; one modifier rule (multiply, then add, for everything: the owner's call on 2026-11-24; a designer-chosen order may be a feature later); `change_current` thresholds and events; effects lists into definitions. *Built 2026-11-24: 3a the merge (`status/StatusManager`), deadlines, thresholds and events through `Pawn.send_event` (Death and AI threat started by events); 3b modifiers and effectors (`effects/modifiers/`, `effects/effectors/`), multiply then add with overrides. Moved to step 4: effect lists into definitions, with `EffectApplier`.*
4. **Hits and reactions:** the hit ability through the scheduler; blocked versus ignored; parry and invulnerability as tag-granting effects; abilities started by events with payloads; charges on abilities. `HitInterceptor`, `EffectApplier` and the static hit queue go. *Built 2026-11-24: 4a effect lists into definitions (`AbilityDefinition.start_effects`, the hit definition's `target_effects` and `attacker_effects`; the samples' hits in `resources/hits/`); 4b the hit ability (`ReceiveHitAbility` on `event.hit.taken`: ignored, blocked, landed), abilities started by events (`trigger_event`, Death and Knockback included), parry and invulnerability as running effects granting tags (`ParryModifier`; a reply lands a tick later and can be parried), charges refilled on `event.revived` with a version counter. Interceptors and `EffectApplier` are gone.*
5. **Input and controllers:** `input_blocked_by`; input cleared with no controller; the AI tree (`AIManager` root, thin `AIController`); the player controller's step host; `NavServer` plus the path follower in `MoveStep`; `NavigationManager` goes. *5a built 2026-11-25: `input_blocked_by` (any of `status.dead` by default) replaces the three death paths; input cleared with nobody in charge. 5b built 2026-11-25: the AI tree, `AIManager` (`pawn.ai`) holding the `AIController` and the five AI components, which PawnInitializer fills in like parts (a pawn's own AIManager keeps what it has); the ControllerManager reads the AI controller from `pawn.ai.controller` rather than taking a registration; `ai_brain` stays, in place of the AIManager's behaviour manager; the controller's order API stays until step 7. 5c built 2026-11-25: `NavigationManager` became `PathFollower`, held by whatever walks the pawn: a `MoveStep` (`MoveToStep` so far, `steps/movement/`) and the AI controller until step 7; the player controller's step host (`ControllerStepHost`) runs click-to-move as a `MoveToStep`; each controller follows its own path, dropped when charge changes hands; waits are tick deadlines. Left: repathing on a deadline and when off the path, the goal moving or a link timing out is as before (a link timeout only); the follower's state isn't rolled back yet. Cleanup after 5c, 2026-11-25: one `PathFollowSettings` resource (the AI controller's `path_settings` puts its walks' settings back in the inspector), `MoveStep` takes its input through the host's `step_input()`, and the follower says why a path ended (`get_end_reason()`).*
6. **AI decisions:** the decision module parted out (`AIDecider` per behaviour manager, the brain cache, version counters, scripted behaviours mixed with data ones); behaviour definitions; generic behaviour modifiers with on start and on end; persistence and forcing go; states as conditions; the request inbox. *Split in four: 6a persistence goes and behaviour modifiers become generic; 6b forcing goes, the request inbox, states as conditions; 6c behaviour definitions; 6d the decision module parted out. 6a built 2026-11-25: `AIBehaviourModifier` (was `AIScoreModifier`) changes a behaviour's score bonus, jitter, interrupt threshold, cooldown or minimum run by multiply, add or override, and C++ gets the numbers; `modifier_on_start` and `modifier_on_end` on behaviours (on the behaviour until 6c moves them to definitions); persistence, its masks and the jitter and threshold setters are gone; Look Toward steps aside with a start modifier. 6b, first part, built 2026-11-25: forcing goes (states and targets); the AIManager's request inbox (`add_modifier`, `remove_modifiers`, `set_input`), applied at the start of the pawn's AI step in the order asked. States as conditions moved to step 8 (the owner's call, 2026-11-25): they need inputs that step 8 rewrites as selectors, so they're built once, there; `AIAwarenessState` stands in meanwhile. 6c built 2026-11-25: `AIBehaviourDefinition` and a class per kind hold every behaviour setting (`modifier_on_start` and `modifier_on_end` among them); the node keeps its state and `enabled` (a per-pawn switch); the ability machinery is shared (`resources/DefinitionSettings`), so settings read and write by name, are locked while playing, and swap with `use_definition()` (in play, C++ gets the new brain); the samples' values are files in `resources/ai_behaviours/`, numbered by the registry. 6d, first part, built 2026-11-26: `AIDecider` per behaviour manager through `AIDeciderBridge`, brains in a shared C++ store keyed by their description (keying by definition ids alone would be wrong: Attack's reach and Keep Distance's minimum come from the pawn's abilities), facts through version counters (`AIManager.facts_version`, `AIInputs.kept_version`), the `AIDecisionModule` gone (its switches and checks to `diagnostics/AIDecisionChecks`, a project setting for every pawn). Second part, built 2026-11-26: scripted behaviours mixed with data ones (`judged_in_gdscript()`: own code, or a condition C++ doesn't read); GDScript answers for those behaviours before each C++ decision (`AIDecider.set_given`), asked up front rather than lazily, and C++ judges the rest; "special minds" are gone. AI scoring, built 2026-11-27 (AI_SCORING_PROPOSAL.md): one open `base_score`, modifiers multiply then add to it and can follow curves, a walk highest result first in both deciders, C++ asking GDScript through one callback as it reaches a behaviour (the up-front answers and the readiness copy go), lazy inputs in C++, `enabled` as a per-pawn mask, jitter drawn once per pawn as an option, `manager.cpp` renamed `cpp_decider`.*
7. **Behaviour steps:** the step library; today's behaviours rebuilt from steps; the order stream's hooks on the behaviour timeline. *Built 2026-11-27 in three parts. 7a: the step library (`steps/`: MoveTo, Follow, KeepAwayFrom, StopMoving; LookAt, LookInDirection, StopLooking; Press, Hold, Release; Delay (the proposal's Wait), WaitUntil, Repeat), writing a `StepInput` (one writer per input, buttons ORed); `TimelineEntry` and `StepCondition` (was `AbilityCondition`, with a target distance band) moved to `steps/`; each behaviour owns a step timeline; the AI controller runs the running behaviour's timeline and hands over what it wrote; `MoveStep` repaths when dropped, after a rollback, on a deadline and when knocked off its path. 7b: the nine behaviours act only by starting steps with values; Chase split into Chase and Go To Last Known (a new input, `ticks_since_target_seen`, in both deciders), with Keep Distance's out-of-sight walk folded in; Sprint a Hold step; the order API and `AIController.order_listener` gone. 7c: `AIBehaviourManager.order_listener` hears behaviour and step orders, which the determinism check records and replays with the AI off; paths found afresh after a rollback (`TickDriver.rollbacks_loaded`); one `Pawn.eye_height` (1.6), the ranged muzzle 0.3 below it and aimed at the point the look meets. Left for step 8: steps that run queries and grant tags, and step values from selectors. Storing the behaviour timeline in the state store waits for the order stream itself (tier 1, 16.11).*
8. **Memory and senses:** fact tables and sources; selectors (`AIInputs` goes); states as conditions, on the selectors (from step 6b); stimuli; the sight sense out of memory; the damage sense; hearing with footsteps; `AIStimulusSource`; the target as a query (`AITargetSelector` goes).
9. **Entities** *(built 2026-11-29: [ENTITIES_PROPOSAL.md](ENTITIES_PROPOSAL.md))*: `EntityTable` and the shared column architecture; the entity registry; owned tags on any entity; `team` and `dead` columns; `facing`; general linger; sleeping until the next deadline; the significance manager.
10. **Units** *(built 2026-11-30: [UNITS_PROPOSAL.md](UNITS_PROPOSAL.md))*: `PawnDefinition` in the pawn initializer; sets with grant and revoke; behaviours swapped in play; factions and spawn lists; spawning by definition with delays on the scheduler.
11. **Content and tests** *(built 2026-11-30: units changelog)*: swordsman and archer, four factions, the four-faction battle on one body scene; the eight role scenes go. Tests: pawns from definitions match the scenes they replace; precedence; grant and revoke by source; the archer switch, determinism and order-only replay checks; spawn cost.

### 16.11 Later

- **Tier 1:** ability sets granted in play; a column granted to a live entity in the state store. The order stream itself is netcode work (netcode spec 19.3), its keyframe the behaviour timeline state.
- **The stats pass:** stats as state store columns instead of nodes; whether max becomes its own stat.
- **Scoring:** more curve shapes (quadratic, logistic, step), score terms that add or subtract from an input, target scoring with game terms, a place for a game to plug in its own inputs.
- Multimodal movement; input mapping contexts; the player camera component and controller tuning; a squad layer; attack slots and tokens; tuning the batch runner for 1000 pawns; relevancy (netcode spec 19.5).
