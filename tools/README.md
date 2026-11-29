<!-- Written by Claude (claude-opus-5-5), 2026-11-30: the tools folder's overview, and the history of the run lock. -->

# Tools

Scripts run from the project folder. Each subfolder has its own notes: [docs/](docs/README.md) (references, link and privacy checks, the wiki), `determinism/`, `profiling/`, `tags/`, `audio/`.

| Script | What it's for |
|---|---|
| `run_tests.sh` | The test runner: suites, the commit set, the full suite (see its header) |
| `test_lock.py` | Working in parallel: the run lock and its queue, the logbook, messages, who's active and what each worktree changes, claims on shared files, the integration lock ([docs/agents/WORKING_IN_PARALLEL.md](../docs/agents/WORKING_IN_PARALLEL.md)) |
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

**Messages:** `note "text"` for everyone, `note --to <name> "text"` for one instance; `inbox` shows what's new for you and marks it read. A run that takes the lock prints your unread messages as it starts.

**Who's here:** `hello --doing "what you're on"` says you're active (every command also counts as a heartbeat); `who` lists the instances, what each worktree changes since `master`, and any file changed in more than one worktree, a merge conflict coming.

**Claims:** `claim <paths> --why "..."` before editing a shared file (a claimed folder covers what's in it), `unclaim` when it's committed; `check-commit` warns about staged files someone else claimed or another worktree changes (`--strict` makes it fail).

**The queue:** waiting runs are served first come, first served. A shared run may start past waiting shared runs but never past a waiting exclusive one, so an exclusive run isn't starved; `status` shows the queue.

**The integration lock:** `acquire --lock integrate --what "merge work/<name>"` before merging into `master`, `release --lock integrate` after: one merge at a time. Other named locks work the same way.

**Network test runs no longer mind edits mid-run:** `NetRun` and `mass_battle_net_measure` give every machine of one run the same build id, so the handshake compares that instead of the project's files.

## History

- **2026-11-30 (later):** the queue, `hello` and `who` (worktree changes and overlaps), addressed notes and `inbox`, claims and `check-commit`, named locks (`integrate`), and the instructions for parallel work (`docs/agents/WORKING_IN_PARALLEL.md`). The owner's call: worktrees, one per instance, with the main checkout for merging.
- **2026-11-30:** the run lock, logbook and notes (`test_lock.py`, `godot_run.sh`, the lock in `run_tests.sh`), after two instances' runs overlapped in one checkout and a network test's late joiner was refused for a content mismatch caused by the other instance's file edits. The owner's rule on what may overlap: only timing-sensitive runs need to be alone (plus imports, the same suite twice, and the C++ build).
