<!-- Written by Claude (claude-opus-5-5), 2026-11-24: the steps system's running changelog. Newest first. Add an entry with every
change; code comments say what the code does now, this says how it got here and why. -->

# Steps changelog

This folder holds the step core (pawn spec 16.7). Overview: [README.md](README.md).

## Refactor candidates

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-10

- **A timeline built from a plan** (perf round S2): `StepTimeline.make_plan()` keeps what `build()` worked out from the entries and the steps' names (entries, after, at, delays, each step's entries and changed values, by the step's place), and `build_from_plan()` builds another timeline of the same kind from it, skipping the checks and lookups; abilities keep one per kind (`AbilityBase.KindLayout`). `build()` now makes new lists rather than clearing them, since a timeline built from a plan shares the plan's.


## 2026-12-08

- **`HoldStep` looks its action's bit up when the action is set**, not every tick, and ORs it into its input itself (simulation round 8): `step.HoldStep` 2.2 -> 1.2 us a call, about 0.02 ms a tick at size 45.
- **Behaviour steps in C++: tried, measured, not kept** (simulation round 8). The brief was to move Follow, LookAt, MoveTo, Hold and KeepAwayFrom to C++ with GDScript twins. Measured first (size 45, load step 4, ~0.67 ms a tick in `pawn.input.behaviour_steps`): about 0.25 ms of it is the timelines' own work, and of the steps, Follow ~0.23 (of which nav's path search, already C++, ~0.08, and its `PathFollower` ~0.06), LookAt ~0.08, MoveTo ~0.05 (its PathFollower and the search), Hold ~0.05, KeepAwayFrom ~0.01. A C++ `BehaviourStepMath.follow` (Follow's and KeepAwayFrom's sums, bit-identical to GDScript over 2000 random cases) measured 15.0 against 15.3 us a call on the GDScript path: handing it eight values costs what the sums did, so it went. LookAt's look is two `atan2` calls, and the library's `atan2` differed from the engine's in the last bit in 5 of 2000 cases, so a C++ twin couldn't match it exactly, for about 1 us a pawn. MoveTo and Hold have no sums of their own to move.

## 2026-12-06

- **Step time on a drawn pawn counts from its drawn tick (R2 review).** `StepTimeline.step_ticks_of`, and `Step.progress` through the new `Step.drawn_ticks`, count from `Pawn.drawn_tick` on a pawn this machine only draws (whose steps don't run here), as whole-ability clips did. Counting from the driver's own tick ran step clips, marker cues and a sword's swing ahead by the client's lead plus the interpolation delay.

- **`RunQueryStep` runs its query with `AIQuery.run_and_write`** (simulation round 5): one C++ call on a C++ memory and blackboard, the same row and writes as before.

## 2026-11-30

- **Code review fixes** (code review, 2026-11-30): `StepTimeline.run` notices a step's tick that stopped its own entry (it isn't written again, which started it again) or ended the whole timeline (nothing more runs, and it answers RUNNING so its owner doesn't end the run twice) (H8). New `drop_run()` (a rollback's quiet end) and `ticks_this_run()`. `WaitUntilStep` times out counting every tick the run covers, so a pawn on a load step fails it rather than finishing it as done (H10). `build` breaks a round of `after` rules where it warns, so asking whether an entry is due never recurses for ever (M21). `RepeatStep._runs` rolls back (M22). `loaded()` puts the steps' own values back first, so a value from an entry not running in the loaded state goes. `Step.read_selected_values` leaves out a value an object setting can't take (an entity memory doesn't know, as a number) (M19).
## 2026-11-29

- **Steps that use memory** (step 8i of docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md). `Step.selected_values` (setting name -> selector), read by `read_selected_values()`: the timeline calls it as a step starts, after its entry's values, and `MoveStep` again before each new path, so a goal from `target/last_known` follows a moving target. A selector with nothing to read leaves the setting. **`RunQueryStep`** (`memory/`): runs an `AIQuery` as it starts, writes the winner and its position to the blackboard (the last answer counts as the current one, for the switch margin), done on its first tick or, with `fails_when_none`, failed on none. **`GrantTagStep`** (`tags/`): the pawn owns its tags (an `OwnedTags` source) while it runs; it only goes along by default. Test: `memory_steps_selftest` (new).

## 2026-11-28

- **The timeline keeps a list of its running entries** (per-pawn cost proposal, cut A1; measured with the profiling suite (size 25, 3 runs each, against a baseline taken just before)). `_write_entry`, the one place entries start and stop, keeps it; `begin`, `build`, `loaded` and the new `set_state` (which `AbilityBase.timeline_state` uses for a rollback's state) work it out again. `run()` ticks a copy of it instead of scanning every entry twice: an AI behaviour's steps went from 16.8 to 14.4 us a tick (-0.15 ms a tick in all). Found on the way: packed arrays are shared by reference when assigned, so the copy is `duplicate()`; a plain assignment let a step started during a tick be ticked in the same one (ability_steps_selftest caught it).

## 2026-11-27

- **Each step's tick is timed** as `step.<its class>` while detailed timing is on (the profiling suite; [diagnostics changelog](../diagnostics/CHANGELOG.md)). `StepTimeline` names each entry's scope once when it's built, and checks `PerfScopes.detailed` itself, so with timing off a step's tick costs about 0.07 µs more.
- **The step library, and timelines for any owner** (pawn spec 16.7, 16.10 step 7a). Steps that write a pawn's input extend `InputStep` and write into their host's `StepInput` (an `InputCommand` that knows which parts were written: one writer per input, held actions ORed): moving (`FollowStep`, `KeepAwayFromStep`, `StopMovingStep` beside `MoveToStep`), looking (`LookAtStep`, `LookInDirectionStep`, `StopLookingStep`), buttons (`PressStep`, `HoldStep` with `fresh_press`, `ReleaseStep`) and flow (`DelayStep`, `WaitUntilStep`, `RepeatStep`). The proposal's Wait is `DelayStep`, Unreal's name, because abilities already have a `WaitStep`. `RunQuery` and `GrantTag` wait for step 8. Test: `steps/tests/step_library_selftest`.

- **`TimelineEntry` and `StepCondition` moved here** from `abilities/steps/`, named for any owner (closes the refactor row): `starts_with_ability()` is `starts_with_run()`, and `AbilityCondition` is `StepCondition`, which reads the pawn of the timeline's host (`holds(timeline)`), takes "its action" from the host's `default_action()`, and gains `TARGET_DISTANCE` (the AI target's real position) and a `BETWEEN` comparison, so "dash when 4 to 8 m away" is one condition.

- **What it costs** (size 25, about 95 pawns at load step 1, this machine, the last commit measured beside it): the input phase is 4.8 to 5.4 ms a tick against 3.6 to 4.4, almost all in `pawn.input`, where the running behaviour's timeline now runs (0.97 to 1.12 ms a frame against 0.52 to 0.56), about 10 us a pawn a tick; the whole tick 10.1 to 11.2 ms against 9.3 to 9.7. Timelines whose entries are all started by code skip the rule checks each tick (`StepTimeline` notes whether any entry has a rule), a small saving. The rest goes with the per-pawn GDScript costs (the next measurement and proposal).

- **`MoveStep` repath rules** (left over from 5c): a new path when its walk was dropped, after a rollback loaded old state (`TickDriver.rollbacks_loaded`; a path isn't state), every `repath_ticks` if set, and once more than `off_path_metres` from the path if set (`PathFollower.distance_off_path()`). Settings fall back to the AI controller's `path_settings`. A finished step keeps its follower's arrival or give-up (it stops only a walk still under way).

## 2026-11-25

- **`MoveStep` finds its input through a checked contract** (cleanup after step 5c). A host whose steps write a pawn's input has `step_input()`; `MoveStep` reads it once when the timeline is built into a typed `input`, and warns once if the host gives none (it read the host's `input` property by name each tick before). Its 8 path settings are one `PathFollowSettings` resource (`settings`) instead of copies.

- **Movement steps** (pawn spec 16.7, 16.10 step 5c): `MoveStep` (`movement/`), the base of steps that walk the pawn along a nav path, holds a `PathFollower`, shows its settings in the inspector, and writes its direction and a link's action into its host's `input` (`steer()`). `MoveToStep` walks to `goal`: done on arriving, failed with no way there. The player's click-to-move runs one; the AI's behaviours will from step 7. Test: `navigation/tests/path_follower_selftest`.


## 2026-11-24

- **The step core** (the pawn redesign's build step 2, pawn spec 16.10): `Step` and `StepTimeline`, lifted out of `AbilityBase` and `AbilityStep` with their behaviour unchanged (the ability suites pass as they were, apart from names). The timeline reports to its owner through four host methods. `keeps_ability_running` is now `Step.keeps_owner_running`; release-ending became `Step.released_now()`, which `AbilityStep` overrides. `MAX_STEP_STARTS_PER_TICK` is now `StepTimeline.MAX_STARTS_PER_TICK`.
