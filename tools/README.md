<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the tools folder's overview, and the history of the run lock. -->

# Tools

Scripts run from the project folder. Each subfolder has its own notes: [docs/](docs/README.md) (references, link and privacy checks, the wiki), `determinism/`, `profiling/`, `tags/`, `audio/`.

| Script | What it's for |
|---|---|
| `run_tests.sh` | The test runner: suites, the commit set, the full suite (see its header) |
| `test_lock.py` | The run lock, the logbook and the notes board, for several people or Claude instances on one machine |
| `godot_run.sh` | Runs Godot under the run lock: measures, profiles, imports, samples |

## Coordinating runs (`test_lock.py`)

Several Claude instances may work in one checkout, or in worktrees of it, at once. Godot runs then clash: timings are skewed, two processes writing Godot's `.godot` caches can break them, and a network test's late-joining client used to be refused when someone edited files mid-run (the handshake hashed the files). So every Godot run takes the lock first: `run_tests.sh` does it itself, and anything else goes through `godot_run.sh`.

**Set who you are** once per shell: `export TEST_LOCK_WHO=gameplay-net` (a short name for your area). It labels your runs in the logbook.

**Before starting anything heavy,** look: `python tools/test_lock.py status` shows who holds the lock, the Godot processes running, the latest logbook lines and the notes.

**What can run together:**

| Kind | Mode | Why |
|---|---|---|
| Single-process suites at a fixed frame rate (most of them, `commit` and `full` included) | shared | They don't measure time; two may run at once |
| The same suite twice | blocked | Some keep a fixed scratch folder in `user://` |
| Network suites (`net_*`, `full net`), real-time suites, stress runs | exclusive | Their timing checks fail under load |
| Measures and profiles (`godot_run.sh`, the default) | exclusive | Their numbers are the point |
| Imports (`--import`), the first launch after a `class_name` change | exclusive | They write the `.godot` caches |
| Rebuilding the C++ library (`native/`) | no Godot at all | A running Godot holds the DLL: wait until `status` shows none |

A headless Godot running with nobody holding the lock (someone not using it) counts as busy; an open editor only gets a warning. A run whose process ended without releasing is dropped as stale.

**The logbook** (`.git/test_runs/logbook.md`) gets a line as each run starts and ends: who, mode, what, the result, how long, and the tree it ran on (commit plus a hash of every uncommitted change). `python tools/test_lock.py recent [suite]` marks runs made on the tree as it is now, so a suite another instance just passed on these exact files needn't run again.

**The notes board:** `python tools/test_lock.py note "editing dialogue/; no Godot from me for 10 min"` for anything the others should know (a protocol bump, a long run coming, files about to change).

**Network test runs no longer mind edits mid-run:** `NetRun` and `mass_battle_net_measure` give every machine of one run the same build id, so the handshake compares that instead of the project's files.

## History

- **2026-11-30:** the run lock, logbook and notes (`test_lock.py`, `godot_run.sh`, the lock in `run_tests.sh`), after two instances' runs overlapped in one checkout and a network test's late joiner was refused for a content mismatch caused by the other instance's file edits. The owner's rule on what may overlap: only timing-sensitive runs need to be alone (plus imports, the same suite twice, and the C++ build).
