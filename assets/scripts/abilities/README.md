<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the abilities system's overview, beside its code. -->

# Abilities

Everything a pawn does, from walking to a three-hit combo: abilities started by named actions (the same for a player's keys and the AI), the rules for what cancels what, attacks built from steps, and the hits that land on a pawn.

**Status:** built, tier 0. Not yet: attacks that move while they swing (`moving_attack`), and a stats pass for the numbers.

| File | What it's for |
|---|---|
| [README.md](README.md) | This overview: what's here and how to use it |
| [REFERENCE.md](REFERENCE.md) | Every class, setting and function, generated from the code's doc comments (`python tools/docs/make_reference.py abilities`) |
| [CHANGELOG.md](CHANGELOG.md) | What changed and why, newest first, and the refactor candidates |
| [PAWN_SPEC.md](../../../docs/pawn/PAWN_SPEC.md) | The design: section 8 (abilities 8.3 to 8.6, attack requests 8.8, tags 8.10, parry 8.15, hits and death 8.16, steps 8.20), section 15 (tick rules) and 16.7 (the redesign's hits and reactions) |

## The pieces

```
 player keys / AI ─► ControllerManager (held actions, move, look)
                              │ read every tick
                              ▼
 AbilityManager ──► abilities (its children): Walk, Sprint, Jump, Dash, MeleeAttack, RangedAttack, Parry, Knockback, Death, ReceiveHit
                        │
                        └─► steps (children of an ability): Windup ─► TurnToFace, Sweep ─► OpenCombo, Recovery
                                                             or Windup ─► TurnToFace, Fire ─► Recovery

 a Sweep step's hit ─┐
 a Fire step ─► Projectile (a networked entity, flown by the server) ─┴─► HitInfo ─► target's AbilityManager.receive_hit
     ─► (after simulate) event.hit.taken ─► its ReceiveHit ability: ignored, blocked, or its StatusManager applies the effects (effects/)
```

- **`AbilityManager`** is a part on every pawn, with the abilities as its children. Each tick it runs one locomotion ability, then the actions: a press starts the ready ability on that action with the highest priority. It owns the cancelling rules, the combo counter, and the hit path (`receive_hit`), including death.
- **Definitions** (`definitions/`): an ability's settings live in an `AbilityDefinition` Resource (`MeleeAttackDefinition` and the like for each kind), shared by every pawn that uses it. The node holds the reference (`definition`) and its state, and reads each setting from it. Empty, it runs with its kind's defaults. A definition can be a variant of another (`based_on`): what it hasn't changed follows its base. `DefinitionRegistry` gives each definition file an id. The base `Definition`, the registry and `DefinitionSettings` (how a node works out its settings, shared with AI behaviours) are in `resources/`. Design: [ability spec](../../../docs/abilities/ABILITY_SPEC.md) 3.
- **`AbilityBase`** is one thing a pawn can do. LOCOMOTION moves the pawn every tick (Walk by default, Sprint while held and charged); ACTION starts on a press, at once (Jump) or for a while (Dash, a swing). Its timers roll back.
- **The t0 abilities:** `WalkAbility`, `SprintAbility`, `JumpAbility`, `DashAbility`, `MeleeAttackAbility`, `RangedAttackAbility`, `ParryAbility`, and three started by gameplay events (`trigger_event`) rather than keys: `ReceiveHitAbility` (the hit ability, `event.hit.taken`; the manager adds one to a pawn without), `KnockbackAbility` (`event.reaction.knockback`, with the push) and `DeathAbility` (`event.health.depleted`; runs while Health is 0).
- **Steps** (`steps/`): an ability can be built from `AbilityStep` children that start each other and run side by side. A swing is Windup (which starts TurnToFace), then Sweep (the hit window), then OpenCombo and Recovery. MeleeAttack makes these from its settings if it has none.
- **Projectiles** (`projectiles/`): one built-in `Projectile`, a networked entity per shot, fired by a `FireProjectileStep` with a `ProjectileDefinition`. Its state is a launch record, and its flight (speed curve, gravity scale) is worked out from it, so clients draw it themselves and nothing is sent in flight. The server sweeps each tick's stretch for hits, up to `max_hits`, with a whitelist and an intersect log; a hit goes the same way as a swing's (`HitInfo.make`, `deliver`). The shooter's client draws a `PredictedProjectile` at once. F5 traces them. Design: ability spec 9.
- **Ignored, blocked, landed** (pawn spec 16.7): the hit ability's start requirements decide whether a hit counts at all (a pawn owning `status.hit_immune` ignores it). One that counts arrives (`hit_arrived`, so the AI notes it), then is blocked (`hit_blocked`, with the reason) if the pawn is dead, owns `status.invulnerable`, or owns `status.parrying` with the attacker in the front of a parry that deflects this hit (its push within the parry's `max_interrupt_priority`, and the attack not tagged `ability.unparryable`); otherwise it lands, a guard facing it first (`status.guarding`, a `GuardModifier`) taking 70% off its damage and holding a push under 50. Parrying and invulnerability are effects that grant those tags: an ability's (or a step's) `running_effects` hold them while it runs, such as a dash's first 11 ticks or a parry's stance with its `ParryModifier` (front and reply).
- **Hits** (ability spec 13): one system for swings and projectiles. Each tick a hit volume is active, `HitQuery` finds the pawns it touches (as the attacker saw them, in a session), its `HitRun` meets each once, logs it, and checks the `HitDefinition` (who it may hit, its effects, the push, `max_hits` and `max_intersects`), and `AbilityBase.land_hit` applies the hit. A swing's run belongs to its ability's run; each projectile owns one. An ability's definition holds its hit definition (`hit`); a sweep step can name its own, and `use_hit_definition()` swaps it while playing. A sweep's path can go through `SweepKey`s, measured from the pawn or left in the world (`anchor`). A projectile can be `hitscan` (its whole line checked as it's fired, then a tracer). A pawn despawned while its projectiles fly lingers until they end; a hit definition with `lands_without_source` lands even when its source is gone outright.
- **`HitInfo`** is one hit: attacker, target, direction, and the effects it carries. What a hit does is the effects system's job ([effects/README.md](../effects/README.md)).
- Tags (`tags/TagRegistry`, `Tags` constants) name ability categories; `controllers/InputActions` turns action names into bits. `abilities/debug/AbilityDebugDraw` draws swing spheres and dash trails for samples and tests.

## How to use it

**Give an ability other numbers.** Settings are in its definition, not on the node. In the inspector, give the node's `definition` a new definition of its kind (`New MeleeAttackDefinition`) and change what you need, then save it as a file (`resources/abilities/`) so other pawns can share it. For a variant of an existing one ("Goblin Swing (fast)"), make a new definition, set its `based_on` first, then change only what differs: the rest follows the base, and the revert arrow on a changed value goes back to following it. A definition left inside a scene is a prototype tweak; the pawn panel (F1) lists those under "definitions to check". While playing a definition is shared and read-only: swap it with `use_definition()`, or give one pawn its own copy with `make_definition_unique()` (prototyping and tests). A quick ability's script can still set base settings in `_init()` (`self.duration_ticks = 30`): they become a definition of its own. Any setting reads and writes by name on the node (`ability.cooldown_ticks`), through one generic `_get` and `_set`; code inside an ability, and the manager, read `settings.<name>` (typed, and faster).

**Make a new attack from steps.** Add a `MeleeAttackAbility` (or any `AbilityBase`) under the pawn's AbilityManager, give it a definition with its `trigger_action`, and give it step children: a `WindupStep`, a `TurnToFaceStep`, one or more `MeleeSweepStep`s (start and end angle, height and reach), then a `WaitStep` for recovery. In its definition, give it a `step_timeline` saying when each runs: Windup and TurnToFace at tick 0, the sweep after the windup ends, the recovery after the sweep. With no timeline its steps run one after another. Several sweeps in a row make a zig-zag or a spin; one sweep node can run twice, with other `values` (a backswing). The ability ends when no step is left running and none is due. Give its definition a hit definition (`hit`) whose `target_effects` say what a hit does, such as `resources/hits/swing.tres`.

**Give an ability limited uses.** Set `max_charges` in its definition: each start spends one, and with none left it can't start. With `recharges` on, `charge_restore_ticks` brings `charges_restored` back on a tick deadline (or all of them, `restore_all_charges`: a full magazine); off, only a refill gives them back (revive refills). `has_charges_tag` names a tag the pawn owns while charges are left: the AI's Keep Distance asks for `status.has_ammo.ranged`, a ranged attack's default. Change the most while playing with `set_max_charges(n)` (for good) or `add_max_charges_change(&"quiver", 2, 600)` (for a while); all of it rolls back.

**Gate an ability on tags.** `start_requirements` in its definition is a tag query over the pawn's owned tags: all of / any of what it needs, none of what blocks it (`status.stunned`, say). Use tags clients own too (ability, effect, status), not the AI's (`ai.*`), or a client predicts wrong; the manager warns.

**Make a ranged attack.** Make a `ProjectileDefinition` (speed, speed curve, gravity scale, size, range, a `visual_scene` for its look, an `impact_scene`); who it may hit and how many it pierces are the ability's hit definition (`hit`), such as `resources/abilities/bolt.tres`. Add a `RangedAttackAbility` under the AbilityManager, give it a `RangedAttackDefinition` with its `trigger_action` and that `projectile_definition` (as `bolt_attack.tres` does), and a hit definition whose `target_effects` say what a bolt does, such as `resources/hits/bolt.tres` (a projectile's hit stops at the first pawn: `max_hits` 1, pushing along its flight). Call `Projectile.register()` on every machine at startup, before hosting or joining (the type list is part of the join check). Keep projectile definitions as files in `resources/abilities/`, so clients find them. For the AI, give its brain an `AIAttackBehaviour` with `presses_action` set to the same action; it shoots from within the ability's `attack_range`. A volley is several `FireProjectileStep`s in a row.

**Give a step its own rules.** A step's `interrupt_threshold` makes a cancel window (low during recovery, say); `ends_when_released` ends it when the key is let go. An `ApplyEffectStep` applies effects to the pawn at a moment in the ability.

**Make a combo.** A combo window is a status: a timed effect the attack applies to its own pawn after its hit, granting a window tag. Give each attack a `combo_effect` (`resources/effects/combo_1.tres` grants `status.combo.1`; its duration is the window), give each follow-up `start_requirements` that need the window (any of `status.combo.1` for a second hit), and a higher `priority` than the opener on the same key. A melee attack's `consumes` (default `status.combo`) removes the windows when it starts. Narrower gates are tags under a hit's: `status.combo.2.stance_x` passes a requirement for `status.combo.2`. The windows are predicted: effects a pawn applies to itself run on the client too and roll back.

**Parry and guard (one button).** Pressed, Parry starts a perfect parry (4 ticks, deflects any push but an unparryable attack) and its parry window (21 ticks, pushes up to 60), both timed start effects; its running effect is the guard, held while the button is (up to `guard_max_ticks`). A push's strength is its `KnockbackEffector.interrupt_priority` (swings 30, finishers 35, heavy 40, the smash 55): it decides what the push interrupts, what breaks a guard (50) and what a parry window deflects. Tag an attack `ability.unparryable` (in `extra_categories`) and only a guard takes it.

**Make a parry, a block or i-frames.** Give the ability's definition (or a step) a running effect that grants `status.invulnerable` or `status.parrying`: it holds while the ability (or step) runs. For i-frames at the start only, give the effect a duration (a dash's: 11 ticks); for the whole run, `lasts_until_removed`. A parry's effect holds a `ParryModifier` (`front_degrees`, and `reply_effects` for what the attacker gets, a tick later), such as `resources/effects/parry_stance.tres`, which `faction_parry.tres` runs. A Dash or a Parry with no running effects uses its default.

**Start an ability from an event.** Set its definition's `trigger_event` (`Tags.EVENT`, such as `event.damage.taken` for a flinch); it starts by the same rules as a press when the pawn receives the event, and reads the event in `start()` through `trigger_data` (override `prepare_from_event` for values its run length needs).

**Decide what cancels what.** Two abilities conflict when either one's `locks_out` covers the other's category. The starting one cancels the running one if its `interrupt_priority` is at least the running one's `interrupt_threshold`; `cancelled_by` lists exceptions. `pawn.ability_manager.get_interrupt_table_text()` prints the result for a pawn.

**Press an ability from the AI.** The AI presses actions like a player. To ask for a kind of ability rather than one by name:
```gdscript
var action := pawn.ability_manager.action_for_tag(Tags.ABILITY.MOVEMENT_ADVANCED) # a dash, a grappling hook...
if action != &"":
    pass # hold or press it through the AIController
```

**Write a new ability in code.** Extend `AbilityBase`, set `kind` and, for a quick one, `self.trigger_action`, `self.category` and the numbers in `_init()` (they become a definition of its own; the `self.` is needed, as the settings aren't declared on the node). For a kind others will tweak, give it a definition class extending `AbilityDefinition` with its settings (each setter calls `_changed`), return one from `make_default_definition()`, and keep a typed reference to it from `_settings_changed()` (`_melee = settings as MeleeAttackDefinition`) to read them; nothing else is needed for them to read and write by name on the node. Override `can_start()`, `start()`, `tick(dt)` or `stop()`. Anything it keeps between ticks goes in `get_pushed_properties()`, with a setter that calls `push_state` (the cheap way), or in `get_rollback_properties()` (read at every commit, no setter needed). Timers are tick deadlines: store the tick something happens, and compare with `TickDriver.tick`.

**Hit a pawn from game code** (a trap, say), on the server:
```gdscript
var hit := HitInfo.new()
hit.target = pawn
hit.effects = [Effect.make_damage(20)]
pawn.ability_manager.receive_hit(hit)
```

## How it works

**A tick.** The pawn calls `AbilityManager.tick_abilities` after its input arrives and before `move_and_slide`. In order: (1) deadlines: if a cooldown, a waiting press or a charge came due since the last look, `readiness_version` moves on, and `every_tick()` runs on abilities that override it; (2) locomotion: exactly one runs, a held-action one that can run (Sprint) by priority, else the default (Walk); (3) actions: running timed ones tick and run their steps, then a pressed action starts the ready ability on it with the highest priority (plus `priority_jitter` and what effects add), else the first in the tree. A press that can't start yet waits for its `buffer_window`, and when the wait ends every ready ability on that action competes. Each step only does work that has a reason to run (pawn spec 15.2), and only one ability starts per press. A pawn without a `TickStateComponent` works, but nothing rolls back.

**Lockouts and cancelling** (pawn spec 8.6). While an ability runs, the categories in its `locks_out` can't start, and a locked-out locomotion stops steering. Categories are tags, so locking `&"ability.movement"` also locks `&"ability.movement.jump"`. Two abilities conflict when either one's `locks_out` covers the other's category; a conflicting ability starts only if its `interrupt_priority` is at least the `interrupt_threshold` of every conflicting ability running, and those are cancelled (their cooldowns start and `ability_cancelled` goes out). `cancelled_by` lists exceptions. `pauses_locomotion` (Dash) stops Walk running at all, so the two don't fight. The rules live in the manager, not the controllers, so a player and the AI cancel the same way and a rollback replays the same cancels. Effects on the pawn add to priority, interrupt priority and threshold while they last (`AbilityPriorityPart`, pawn spec 8.11).

**Steps and their timeline** (ability spec 6). The ability's step timeline (`TimelineEntry` list: in its definition, else the kind's default, else its steps in tree order one after another) says when each step runs. An entry starts on the first of its rules: a tick after the ability starts (`at_tick`), another entry's start or end (`after`, with the `end_reasons` that count: done and released, so a cancelled windup doesn't swing) plus a `delay_ticks`, or an `AbilityCondition`. Each entry runs once per run; `values` give its step other settings for that entry. Several run at once. The ability ends when no step with `keeps_ability_running` runs and no entry is due; a step that fails ends it, and the rest get `exit("failed")`. A step started during a tick enters at once and ticks from the next one. Code can start or stop a step (`start_step`, `stop_step`): a step no entry names gets a manual entry for that. At most 32 steps start per tick (a guard against code that starts and stops steps in a loop). The timeline is checked once: entries naming missing steps, an `after` naming no entry, entries that follow each other round. With `ends_when_released` a step ends on the first tick its action isn't held, with the reason `"released"`; held input is rolled-back input, so server, prediction and replay agree. A new step overrides `enter()`, `tick()` (RUNNING, DONE, FAILED) and `exit(reason)`; `counts_this_tick()`, `setup()`, `can_end_on_release()` and `weapon_point()` are optional.

**Rollback.** What an ability keeps between ticks is registered by the manager with the pawn's `TickStateComponent`: pushed (`get_pushed_properties()`, recorded in the state store when the setter calls `push_state`, never read at the commit) or read at every commit (`get_rollback_properties()`). The base pushes its own timers and, with steps, one `timeline_state` array: each entry's start, end, end reason and where its count starts, so a step that only waits out its length writes nothing while it runs. The combo counter rolls back too, and so does the list of pawns a run has hit (`pawns_hit_this_run`, entity ids). A rollback restores values without calling `enter()` or `exit()` again.

**Timers are tick deadlines** (ability spec 4): a run's `started_at` and `ends_at`, `ready_at` for the cooldown, `buffer_until` for a waiting press, the manager's `combo_open_until`. They don't change while they run, so nothing counts down or is sent, and a pawn running every Nth tick just compares with the tick on its next run. `ticks_left()`, `cooldown_ticks_left()`, `buffer_ticks_left()` and `combo_window_ticks_left()` work out what's left, for readouts. Times are set in seconds and kept in ticks (`ticks_for`, at the match's tick rate).

**Swing hits.** A `MeleeSweepStep` checks every spot its sphere passes through each tick, no more than half the radius apart, so a fast sweep or a 30 Hz match leaves no gaps. In a session it checks through lag compensation (against where the player saw others); when nothing would be rewound (AI swings, offline play) through the C++ pawn grid; without the C++ library, through physics. Each pawn is hit once per ability run, an invulnerable pawn isn't hit or marked (a later tick can catch it), and nothing is decided in a rollback replay. `TurnToFaceStep` turns toward the look only while the attack's action is held and at least `min_turn_degrees` first; the windup's timer waits until the pawn is within 90 degrees of the look.

**Hits.** `receive_hit` runs on the server. During simulate a hit is booked with the tick scheduler and delivered after every pawn has simulated, sorted by the attacker's entity number, then the target's, then booking order, so the result never depends on who simulated first (pawn spec 15.4). Delivery sends `event.hit.taken`, which starts the target's hit ability (`ReceiveHitAbility`) with the hit: a pawn owning `status.hit_immune` ignores it; otherwise `hit_arrived` goes out (the AI notes it), and a dead, invulnerable or parrying pawn blocks it (`hit_blocked`; a parry's reply is booked for the next tick, and can be parried in turn); otherwise the `StatusManager` applies the hit's effects (damage; a push sends `event.reaction.knockback`, which starts Knockback), `hit_received` goes out and the attacker gets its `attacker_effects`. At 0 Health `event.health.depleted` starts Death and `died` goes out. `revive()` sends `event.revived`, which refills charges.

**Dash numbers.** It adds 100 m/s^2 for 0.1 s (+10 m/s), then takes 50 m/s^2 off for 0.2 s, never below 0 along the dash. Left alone the pawn ends at its starting speed: standing it peaks at 10 m/s over about 1.5 m, walking about 15 m/s and 3 m, sprinting about 19 m/s and 4.2 m.

**What the manager does in odd cases** (checked in `tests/ability_selftest.gd`): a parent that isn't a `Pawn` warns and does nothing; with no default locomotion nothing steers and the pawn keeps its velocity; two abilities on one action start one per press and drop the others' waiting presses.

## Settings worth knowing

Ability settings are in its definition (`AbilityDefinition` and each kind's own class); the node reads them by the same names.

| Setting | Where | Default | What it does |
|---|---|---|---|
| `definition` | `AbilityBase` (the node) | empty: the kind's defaults | The settings it runs with |
| `based_on` | `AbilityDefinition` | empty | The definition this one is a variant of |
| `trigger_action` | `AbilityDefinition` | per ability | The named action that starts it; empty for Walk, Knockback, Death |
| `priority` | `AbilityDefinition` | 0 | Which ability a press picks among those on one action (higher wins) |
| `interrupt_priority` / `interrupt_threshold` | `AbilityDefinition` | 0 / 100 | How hard it cancels others; how hard it is to cancel. Walk 0, Jump 5, Sprint 10, swing 15, Knockback 30 (35), Dash 40 (25) |
| `locks_out`, `cancelled_by` | `AbilityDefinition` | empty | Categories it stops while running; categories that can always cancel it |
| `duration_ticks`, `cooldown_ticks`, `buffer_window_ticks` | `AbilityDefinition` | 0 | Ticks at 60 a second: how long it runs; before it can start again; how long an early press waits |
| `consumes` | `AbilityDefinition` | empty (a melee attack: `status.combo`) | Statuses it uses up when it starts: effects granting these tags are removed |
| `combo_effect` | `MeleeAttackDefinition` | none | The combo window its hit opens: an effect on its own pawn granting a window tag |
| `max_charges`, `recharges`, `charge_restore_ticks`, `charges_restored`, `restore_all_charges` | `AbilityDefinition` | 0 (no limit), off, 600, 1, off | Limited uses, whether they come back on their own, and how |
| `has_charges_tag` | `AbilityDefinition` | empty (a ranged attack: `status.has_ammo.ranged`) | A tag owned while charges are left |
| `start_requirements` | `AbilityDefinition` | empty (the hit ability: none of `status.hit_immune`) | Owned tags it needs, or that block it, to start |
| `trigger_event` | `AbilityDefinition` | empty (Death, Knockback and the hit ability have theirs) | The gameplay event that starts it |
| `running_effects` | `AbilityDefinition`, `AbilityStep` | empty (Dash: invulnerable 11 ticks; Parry: the guard) | Effects on its pawn while it (or the step) runs |
| `guard_max_ticks` | `ParryDefinition` | 300 | How long the button may be held as a guard after the parry window |
| `max_charge_ticks`, `recharge_rate`, `recharge_delay_ticks`, `min_start_charge_ticks` | `SprintDefinition` | 180 (3 s), 0.5, 60, 30 | Sprint's charge: how long, how fast it refills, after how long, and what it needs to start |
| `speed`, `speed_curve`, `gravity_scale` | `ProjectileDefinition` | 30 m/s, steady, 0 | A projectile's flight |
| `hits_self`, `hits_allies`, `hits_enemies` | `HitDefinition` | off, off, on | Who a swing or projectile may hit |
| `max_hits`, `max_intersects` | `HitDefinition` | no limit (a ranged attack's: 1 hit) | How many pawns it hits, or things it meets, before it stops |
| `anchor`, `keys` | `MeleeSweepStep` | the pawn, none | What its path is measured from, and the points it goes through |
| `windup_ticks`, `hit_ticks`, `recovery_ticks` | `MeleeAttackDefinition` | 8, 4, 12 | The default swing's timing, at 60 ticks a second |
| `attack_range`, `hit_radius`, `sweep_degrees` | `MeleeAttackDefinition` | 1.8 m, 0.8 m, 100° | The default swing's reach and arc; attack_range is also the AI's reach |
| `front_degrees`, `reply_effects`, `max_interrupt_priority` | `ParryModifier` | 120°, none, -1 (any) | How wide the parried front is; what the attacker gets; the strongest push it deflects |
| `threshold`, `damage_reduction` | `GuardModifier` | 50, 0.7 | The push that breaks the guard; what it takes off damage from the front |
| `interrupt_priority` | `KnockbackEffector` | -1 (the Knockback ability's 30) | How hard the push interrupts, breaks guards, gets past parries |

## Tests

`abilities/tests/`: `ability_selftest` (the manager's rules, Walk, Sprint, Jump, rollback), `ability_charges_selftest` (charges spent, restored on deadlines, refilled, changes to the most, the tag, rollback; start requirements), `ability_definition_selftest` (kind defaults, variants and their files, fallback, settings written on a node, the sample definitions, the registry), `hit_system_selftest` (the hit definition's whitelist and log, swapping, a cap, a step's own, swing keys, the world anchor, a projectile's end worked out at launch), `ability_steps_selftest` (steps in order and side by side, failing, the safety limit, cancel windows, step rollback), `combat_selftest` (Dash, MeleeAttack, Knockback, the interrupt rules, hits on the server), `fight_selftest` (Health, damage, Death, revive), `attack_request_selftest` (presses as requests, jitter, combos), `attack_feel_selftest` (sweeps, turning, the hop, invulnerability), `hit_ability_selftest` (the hit ability: ignored, blocked, parried and replies; abilities started by events; charges refilled by a revive), `parry_selftest` (the parry and the AI's parry), `projectile_selftest` (bolts offline: hits, misses, walls, teams, parry, dash, gravity, piercing, the whitelist and intersect log, a speed curve, the hooks, impact and F5 trace, the predicted copy, an AI shooting, an AI keeping its distance and switching to melee up close), and `net_projectile_selftest` (bolts between processes at several network conditions, hits once on the server, hit rollback; about a minute, run by name or with `full net`). Run them with `bash tools/run_tests.sh <name>`.
