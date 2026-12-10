<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the tools folder's overview, and the history of the run lock. -->

# Tools

Scripts run from the project folder. Each subfolder has its own notes: [docs/](docs/README.md) (references, link and privacy checks, the wiki), `determinism/` (usage in `run_determinism_check.py`'s header; exit 0 the runs agree, 1 a mismatch, 2 a run failed, 3 differences only where pawns moved by physics, Jolt's contact order), `profiling/`, `tags/`, `audio/`.

| Script | What it's for |
|---|---|
| `run_tests.sh` | The test runner: suites, the commit set, the full suite (see its header) |
| `test_lock.py` | Working in parallel: the run lock and its queue, the logbook, messages, who's active and what each worktree changes, claims on shared files, the integration lock ([docs/agents/WORKING_IN_PARALLEL.md](../docs/agents/WORKING_IN_PARALLEL.md)) |
| `godot_run.sh` | Runs Godot under the run lock: measures, profiles, imports, samples |
| `ram_booking.sh` | Sourced by both runners: books a run's RAM with the studio's shared free-RAM gate (`studio-tools/ramgate`, beside the checkout) once the lock is held; exit 4 if there's no room. `RAMGATE_GB`, `RAMGATE_WAIT`, `RAMGATE_SKIP=1` |
| `godot_watch.py` | Runs one Godot command and stops it early when it's broken: a script error, no output for too long, past its limit, or its runner gone |
| `check_import.py` | Says whether this checkout's Godot class cache is out of date (a `class_name` the cache doesn't know, or one that moved) |

## Coordinating runs (`test_lock.py`)

Several Claude instances may work in one checkout, or in worktrees of it, at once. Godot runs then clash: timings are skewed, two processes writing Godot's `.godot` caches can break them, and a network test's late-joining client used to be refused when someone edited files mid-run (the handshake hashed the files). So every Godot run takes the lock first: `run_tests.sh` does it itself, and anything else goes through `godot_run.sh`.

**Set who you are** once per shell: `export TEST_LOCK_WHO=gameplay-net` (a short name for your area). It labels your runs in the logbook.

**Before starting anything heavy,** look: `python tools/test_lock.py status` shows who holds the lock, the Godot processes running, the latest logbook lines and the notes.

**What can run together:**

| Kind | Mode | Why |
|---|---|---|
| Test suites, `commit`, `full` and `full net`, network and real-time suites included | shared | The owner's call: only measuring needs the machine to itself. A network timing check that fails under another run's load: run it again, or `TEST_EXCLUSIVE=1` |
| The same suite twice | blocked | Some keep a fixed scratch folder in `user://` |
| Measures, profiles and stress runs (`godot_run.sh`, the default; suites named measure, profile, stress) | exclusive | Their numbers are the point |
| Imports (`--import`), the first launch after a `class_name` change | exclusive | They write the `.godot` caches |
| Rebuilding the C++ library (`native/`) | no Godot at all | A running Godot holds the DLL: wait until `status` shows none |

A headless Godot running with nobody holding the lock (someone not using it) counts as busy; an open editor only gets a warning. A run whose process ended without releasing is dropped as stale.

**The logbook** (`.git/test_runs/logbook.md`) gets a line as each run starts and ends: who, mode, what, the result, how long, and the tree it ran on (commit plus a hash of every uncommitted change). `python tools/test_lock.py recent [suite]` marks runs made on the tree as it is now, so a suite another instance just passed on these exact files needn't run again.

**Messages:** `note --need fyi "text"` for everyone, `note --to <name> --need ask --by "<when>" "text"` for one instance wanting a reply (every message says what it needs; owner decisions go on department cards, and `note` refuses them); `inbox` shows what's new for you and marks it read. A run that takes the lock prints your unread messages as it starts.

**Who's here:** `hello --doing "what you're on"` says you're active (every command also counts as a heartbeat); `who` lists the instances, what each worktree changes since `master`, and any file changed in more than one worktree, a merge conflict coming.

**Claims:** `claim <paths> --why "..."` before editing a shared file (a claimed folder covers what's in it), `unclaim` when it's committed; `check-commit` warns about staged files someone else claimed or another worktree changes (`--strict` makes it fail).

**The queue:** waiting runs are served first come, first served. A shared run may start past waiting shared runs but never past a waiting exclusive one, so an exclusive run isn't starved; `status` shows the queue.

**Stopping runs:** `cancel` stops your runs (`--who` someone else's, `--all` everyone's): a running one stops before its next suite and its Godot within a second (the watcher reads the list of cancelled runs), a queued one leaves the queue. A run also stops when the shell that started it goes, rather than carrying on alone. The logbook says why ("cancelled", "stopped: the shell that started it has gone").

**The integration lock:** `run --lock integrate --what "merge work/<name>" -- git -C <main checkout> merge --ff-only work/<name>` holds it exactly while the merge runs, and waits if another merge holds it: one merge at a time. `run` takes the lock under its own process id and releases it with the command's exit code, however the command ends. Other named locks work the same way. A bare `acquire` needs `--pid` of a process that outlives the work: its default (the caller's parent) is, under Git Bash, a helper that exits at once, so the lock would go stale.

**Network test runs no longer mind edits mid-run:** `NetRun` and `mass_battle_net_measure` give every machine of one run the same build id, so the handshake compares that instead of the project's files.

## Runs that fail fast

Two safeguards in `run_tests.sh` and `godot_run.sh`, after a stale class cache made test scenes sit for 10 minutes each:

- **The class cache is checked first** (`check_import.py`). A worktree rebased onto someone else's new classes, with no import since, can't load scripts that use them. Out of date, the run takes the lock exclusive, imports, checks again, and stops if it's still out of date. So after a rebase there's nothing to remember.
- **Every Godot run is watched** (`godot_watch.py`): stopped a few seconds after a script error (one that fails to load or parse, or stops a `_ready` before the test quits; the runner fails a suite on one anyway, so nothing is lost), after `TEST_IDLE_SECONDS` (180) with no output, past its time limit, or when the runner that started it has gone, so a stopped run leaves no Godot behind. It stops the whole process tree (Godot's console binary starts a second Godot). A suite's line says why: "a script error", "printed nothing", "ran out of time".

## History

- **2026-12-10:** `note --need fyi | ask --by WHEN`: every message says what it needs, and owner decisions are refused on the board (they go on department cards), from art's comms audit, which the owner approved. A note with no tag gets a reminder.
- **2026-12-09:** `ram_booking.sh`, wired into `run_tests.sh` and `godot_run.sh`: the studio's shared free-RAM gate, so Godot runs, Blender sessions and local model loads starting at once see each other's RAM (the owner approved the gate). Measured: a run with network suites peaks at about 1.1 GB across its processes, a size-60 mass battle at about 0.5 GB; runs book 1.5 GB with network suites, else 1. Without the gate the run goes ahead unbooked.
- **2026-12-02:** `run --lock NAME -- COMMAND`, which holds a lock exactly while a command runs. The merge steps used `acquire`, merge, `release` as separate commands, and `acquire`'s default holder (the caller's parent) is a short-lived helper under Git Bash, so the integration lock went stale within a second and two merges raced (VFX's quality presets missed master). A bare `acquire` of a named lock now warns.
- **2026-11-30 (evening):** `cancel`, and a run that stops when its starting shell goes (a stopped tool call left a runner starting suite after suite on its own); `who` and `check-commit` skip submodules, untracked `.uid` files and Godot's `~` library copies, which nobody made; `who` forgets instances quiet for a day; direct messages ask for a reply on anything blocking. Raised in use, per the owner: coordination problems are brought up and planned for.
- **2026-11-30 (later still):** `godot_watch.py` and `check_import.py`, wired into both scripts, after a run of the dialogue suites in a worktree not re-imported since a rebase sat for 10 minutes per suite (the scenes failed to parse and never quit), and a runtime error in a `_ready` did the same to another run. The owner asked for a more robust system.
- **2026-11-30 (later):** the queue, `hello` and `who` (worktree changes and overlaps), addressed notes and `inbox`, claims and `check-commit`, named locks (`integrate`), and the instructions for parallel work (`docs/agents/WORKING_IN_PARALLEL.md`). The owner's call: worktrees, one per instance, with the main checkout for merging.
- **2026-11-30:** the run lock, logbook and notes (`test_lock.py`, `godot_run.sh`, the lock in `run_tests.sh`), after two instances' runs overlapped in one checkout and a network test's late joiner was refused for a content mismatch caused by the other instance's file edits. The owner's rule on what may overlap: only timing-sensitive runs need to be alone (plus imports, the same suite twice, and the C++ build).
