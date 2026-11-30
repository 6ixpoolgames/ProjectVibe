<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the controllers system's running changelog. History leaves the code comments and
lives here, next to the code. Newest first. -->

# Controllers changelog

Controllers are this folder: `ControllerBase`, `InputCommand`, `InputActions` (with `resources/input_actions.tres`), `ControllerManager` and `AIController`. The player's controller is in `player/`. Design: [docs/pawn/PAWN_SPEC.md](../../../docs/pawn/PAWN_SPEC.md) sections 5, 6 and 8.17. Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

None at the moment.

## 2026-11-30

- **Input checks without allocations** (code review, 2026-11-30), M26: `sanitize_network_input` finds each field's key with `_input_key` and keys made once per name, not a closure and a formatted string per field per packet.

## 2026-11-29

- **Input wakes a sleeping pawn** (9h, step 9 of docs/pawn/ENTITIES_PROPOSAL.md): `ControllerManager.move_input` and `held_actions` call `Pawn.wake()` when they change, and so do `AIController`'s writers (`move_to`, `move_in_direction`, `stop`, `look_at_point`, `stop_looking`, `press`, `hold`, `release_all`), whoever writes them.

## 2026-11-28

- **`InputActions.reset()` and `use_list()` moved to a test extension** (cleanup pass after the pawn checkpoint, docs/pawn/PAWN_CHECKPOINT.md), `controllers/tests/input_actions_for_tests.gd`, which tests preload; the shipping class has no test hooks.
- **The missing-input defaults are constants,** `ControllerManager.MISSING_INPUT_HOLD_TICKS` (3) and `MISSING_INPUT_FADE_TICKS` (6), which `NetworkSession`'s settings start from, so the two can't drift apart.
- **The input-block check keeps its answer** (per-pawn cost proposal, cut A2; measured with the profiling suite (size 25, 3 runs each, against a baseline taken just before)) until the owned tags' version, the query (or its new `version`) or the tag registry's generation changes: 4.7 to 1.5 us a pawn a tick, -0.29 ms a tick, the biggest of the five cuts.

## 2026-11-27

- **`pawn.input.blocked_check` and `pawn.input.behaviour_steps` are timed** while detailed timing is on (the profiling suite; [diagnostics changelog](../diagnostics/CHANGELOG.md)).
- **The AI controller is thin** (pawn spec 16.4, 16.10 step 7): it runs the running behaviour's step timeline each tick it's asked for input and hands over what the steps wrote, the follow logic included (now `FollowStep` and `KeepAwayFromStep`). The order API (`follow`, `keep_distance`, `look_at_node`, `look_at_node_quietly`, `get_followed_node`, `is_standing_by`, `is_following_order`), the waiting walk, its own `path_follower`, `look_from_height` and `order_listener` are gone, closing two refactor rows; the order stream's tap is `AIBehaviourManager.order_listener`. Scripts and tests keep a walk (`move_to`, a `MoveToStep` on its own `step_host`, as the player's click-to-move; `is_walking()`) and direct input (`move_in_direction`, `look_at_point`, `press`, `hold`, `stop`, `release_all`), used where no step writes; a dead pawn's controller takes none. Charge changing hands ends a script's walk and drops the behaviour's path, which its step finds again. `is_looking_at_point()` is `is_looking_at_something()`. Looks are aimed from the pawn's `eye_height`.

- **`ControllerStepHost` writes a `StepInput`**, cleared before its steps run.

## 2026-11-25

- **`AIController.path_settings`** and **`ControllerStepHost.step_input()`** (cleanup after step 5c): the AI's walks take a `PathFollowSettings` from the inspector again, and the step host hands its steps their input through the step contract.

- **Each controller follows its own path** (pawn spec 16.4, 16.10 step 5c). `ControllerStepHost` runs steps that write a controller's input: a node with its steps as children, on a timeline of manual entries, run once a tick by its controller, on its machine only. The player controller's click-to-move is a `MoveToStep` on one (`step_host`), so the duplicated path following in `PlayerController.take_input_command` is gone. `AIController` holds a `PathFollower` (`path_follower`) for `move_to`, `follow` and `keep_distance`. `ControllerBase` gained `get_path_follower()` and `drop_path()`: the ControllerManager gives the path of whoever is in charge (`get_path_follower()`, which CrowdMover asks about links) and has both controllers drop theirs when charge changes hands. Paths waiting for nav are no longer shared, so the AI's kept walk can't touch a player's path.

- **The AIController moved into the AI tree** (pawn spec 16.10 step 5b). It's a child of the pawn's `AIManager` now, not of the ControllerManager (`parts/AIController.tscn`, in `parts/AIManager.tscn`). `ControllerManager.ai_controller` reads it from `pawn.ai.controller`, so it's found whichever part enters the tree first; the controller reads its pawn from the AIManager and asks the pawn's ControllerManager whether it's in charge. Its order API stays until the behaviour steps write the input (step 7), tagged `REFACTOR:`.

- **Input blocked by tags; cleared with nobody in charge** (pawn spec 16.4, 16.10 step 5a). `ControllerManager.input_blocked_by` (a `TagQuery`, any of `status.dead` by default) clears the input while the pawn owns a matching tag, on every machine, whoever is in charge, as Unreal GAS's blocking tags do. It replaces the three death paths: the manager's `died` hook (`release_all`, which did nothing on a dead pawn), `ControllerManager.let_go_of_ai_orders` and the pawn clearing input on its dead ticks. The AIController lets go of its orders once, as its pawn dies. With nobody in charge (no controller here and no player elsewhere) the input is cleared each tick; before, the last input stayed. Test: `controller_manager_selftest`.

## 2026-11-23

- **Persistent orders and dead pawns** (netcode spec 19.10): `AIController.follow` and `keep_distance` are given once and carried out at every input from the followed node's real position (standing within a band, repathing on age or distance); a move order ends them, a freed node too. A dead pawn's controller takes no orders (`_note` refuses them, so the order listener never hears them) and lets go of everything on its pawn's dead ticks (`AIController.let_go`, from `Pawn._tick_input` through `ControllerManager.let_go_of_ai_orders`), so a revived pawn has no orders left from before. Test: `controller_manager_selftest`.
- **Documentation pass:** `ControllerManager` reaches the ability manager as `pawn.ability_manager`; `look_pitch` documented on `InputCommand` and `ControllerManager`; a comment in `ControllerBase.take_input_command` moved into the function it explains.
- **The order stream's tap** (netcode spec 19.3 and 19.10, the owner's request: test determinism with orders only): `AIController.order_listener`, a static callable that sees every order given to any AI controller (the method and its arguments), in the order given. `look_at_point` is split into the order and the aiming itself (`_aim_at`), so following a node and building input don't count as orders. Recording these orders and playing them back with the AI off rebuilds a 1000-pawn battle exactly.

## 2026-11-21

- **`finish_tick`** is called in the pawn's simulate step, after its abilities and before it moves, instead of at the end of its run (state store spec 13.9). Same result.

## 2026-11-19

- **Tells its pawn it's there** (state store step 3): its `_enter_tree` sets the pawn's reference to it, if the pawn has none yet, instead of the pawn looking through its children in `_ready`. The reference is there before any part's `_ready`.
- **Drops the last owner's input on a role change itself** (`_on_network_role_changed`, from `NetworkEntity.role_changed`): the server running the pawn with no player owning it clears its input. The pawn did this before.

## 2026-11-18

- **`AIController.look_from_height`** (1.3 m; pawn spec 8.24): the AI's look pitch is measured from this height above the feet, not from the feet, so a shot fired along the look (a ranged attack's muzzle is 1.3 m up by default) meets the point looked at. Nothing read the pitch before the ranged attack. `controller_manager_selftest` measures its two pitch checks from it.

- **Comments rewritten to the reference style** (the documentation pass): the class comments of `ControllerManager`, `AIController` and `InputActions` shortened (the AI-not-in-charge rule, the rollback note and the odd cases moved to the README's "How it works"). Stale comment fixed: the `look_at_node` doc sat on `stop_looking`, and `stop_looking` had none. `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **`AIController.look_at_node(node, offset)`** (scaling spec 6.2's wake-ups): keeps looking at a node, worked out again at every input until `stop_looking()` or another look, so a behaviour sleeping through a swing (Attack) still aims every tick. A freed node ends it and keeps the last aim.
- **`possessable` moved here** from Pawn, with the rest of possession (the owner's call). A pawn scene whose ControllerManager comes from the defaults adds `parts/ControllerManager.tscn` itself to untick it.
- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup. Stale comments fixed: `ControllerBase` said only PlayerController extended it; `AIController` said a script or test drives it until step 8 (the AI's behaviours do); `InputCommand` and `AIController` said the pawn copies the command (the ControllerManager does); `ControllerManager` said the pawn calls `take_input_command()` (it calls `tick_input()`).

## 2026-11-16

- **Input and possession on the ControllerManager** (pawn M4, pawn spec 8.17, the owner's call). This tick's input (`move_input`, `held_actions`, `look_yaw`, `look_pitch`, `view_ticks_behind`), `previous_held_actions`, `is_action_held`, `was_action_pressed`, `has_player`, `set_has_player`, `possession_changed`, and the server's checks on a client's input (`sanitize_network_input`, `_network_input_missing`, as the NetworkEntity's `input_owner`) moved here from Pawn. `tick_input()` asks the controller in charge where the input is decided here.
- **The AI's hands let go on death** (pawn M3): the ControllerManager listens to the AbilityManager's `died`, where Pawn used to do it.
- **Waiting paths.** `AIController` asks for a direction while the path is under way (`is_under_way`), so a path waiting for nav (PENDING) tries again; `is_following_order` counts that wait.

## 2026-11-12

- A warning's pawn name goes through `String()`, so both sides are text; `ControllerBase.pawn_changed` is marked as sent by subclasses, so the editor doesn't warn.

## 2026-11-09

- **The AI while not in charge** (pawn spec 6.3 and 10.3): with `while_possessed` FULL, `AIController.move_to` only remembers the point and starts it when in charge again; it never touches the player's path. `is_following_order()`, `is_looking_at_point()`.
- **`InputCommand.view_ticks_behind`** for melee lag compensation (pawn step 9).

## 2026-11-08

- **`AIController.move_to`** walks a nav path through the pawn's NavigationManager, and presses a link's action (pawn step 7). The ControllerManager drops a path the moment control changes hands, so the AI never walks the rest of a player's click.

## 2026-11-07

- **Inputs instead of intent** (pawn spec section 5): `InputCommand`, one tick's input as plain values; `InputActions`, named actions as bits from a declared list; `ControllerBase`, with `take_input_command()` ("take", since it may use up presses).
- **`ControllerManager` and `AIController`** (pawn spec steps 3 and 4): the fixed rule for who's in charge, and the AI's hands. `possessable` is on by default (the owner's choice). The AI keeps the pawn's own look until told where to look.
- **`InputActions` audit fixes**: the copy of the list in code is gone, so the file is the only list; an unlisted action used online gets no bit, since machines could disagree.
