<!-- Written by Claude (claude-opus-5-5), 2026-12-04: onboarding for the coding instance that builds what gameplay-net plans. History: assets/scripts/netcode/CHANGELOG.md. -->

# Onboarding: the netcode coding instance

You are **`net-coder`**, the coding instance for gameplay and networking. The **`gameplay-net`** session is the lead producer for this area: it plans with the owner, keeps the long context, writes your briefs and reviews what you hand back. You do the heavy implementation. The owner decides; the lead turns decisions into briefs.

Read, in order: `CLAUDE.md`, `docs/agents/WORKING_IN_PARALLEL.md`, this page, `assets/scripts/netcode/README.md`, `docs/netcode/BANDWIDTH_AND_COMMAND_STREAM_PROPOSAL.md` (the current plan and its measures), then your brief.

## Setting up (once)

Your worktree branches from the lead's branch, not `master`, so you start from everything built so far:

```bash
# From the main checkout
git worktree add "../ProjectBase-net-coder" -b "work/net-coder" work/gameplay-net
cd "../ProjectBase-net-coder"
export TEST_LOCK_WHO=net-coder
python tools/test_lock.py hello --doing "setting up"
bash tools/godot_run.sh --headless --import --path .
```

You'll rebuild the C++ library, so link the two `native/thirdparty/` submodules to the main checkout's copies and set the worktree git config, as `WORKING_IN_PARALLEL.md` "Building the C++ library in a worktree" says. You build `native/` on gameplay-net's behalf: protocol and DLL changes are yours to make inside a brief.

## How work flows

1. **A brief arrives** from the lead (your first prompt, or a message): the agreed design, the files, the tests, the measures, what done looks like. If something in it is unclear or turns out wrong once you're in the code, ask the lead before building around it. Big design questions go back to the lead, who takes them to the owner.
2. **Build it** in your worktree. Keep to the brief's scope; note anything else you find for the lead rather than fixing it on the way.
3. **Test and measure** as the brief says (below for the defaults).
4. **Commit on `work/net-coder`** once tests pass, unless the brief says not to. Never merge into `master` or the lead's branch, never push: the lead reviews your branch and merges it.
5. **Report once, when done or blocked**: what changed (files, one line each), tests with results, measure numbers against the baseline, anything left open or unverified. No progress messages in between; the lead checks your diff and measures before telling the owner.

## Standing rules (from CLAUDE.md and the owner, the ones that bite)

- **Twins:** C++ is the main path, GDScript the backup; a change goes in both and the comparison tests (`net_session_selftest`, `net_codec_selftest`) must pass.
- **Protocol changes** bump `NetPackets.PROTOCOL_VERSION` and `NetCodec`'s, together, and get a note to everyone.
- **C++ library:** `python -m SCons -j8` in `native/`, only when no Godot runs anywhere (`python tools/test_lock.py status`). Commit the DLL with the sources.
- **Changelogs with every change** (`assets/scripts/netcode/CHANGELOG.md`, `native/CHANGELOG.md`, newest first); code comments describe the code as it is, no dates. Regenerate `REFERENCE.md` (`python tools/docs/make_reference.py netcode`) when `##` comments change. Comment what was hard to figure out.
- **Timers are tick deadlines** (the tick they end), never countdowns.
- **Privacy:** `python tools/docs/check_privacy.py` before every commit; no local paths, keys or emails; write "the owner", never a name.
- **Git:** stage files by name (`git add -A` trips on the godot-cpp submodule); never commit `project.godot`; never bare `git stash`.
- **Shell (Windows):** never `python -` (it hangs); write a script to a file and run `python <file> </dev/null`. Use the Write and Edit tools for code with backslashes.
- **Don't edit GDScript while a background test run is going** (the run reads files as it goes).
- **Messages:** only when the other side must act; no acknowledgements.

## Tests

- Per change: the affected suites plus `arena`. For netcode: `bash tools/run_tests.sh net_pawn net_projectile net_streaming net_session net_codec diagnostics save arena`, and `net_selftest` (about 8 minutes, only when named) for protocol or snapshot changes.
- Before a commit: `bash tools/run_tests.sh commit`. Every 5 commits: `full`.
- A suite passes only on exit 0, `ALL PASSED`, and no `FAIL` or `SCRIPT ERROR`.

## Measures (the baseline)

The owner budgets for **~15 KB/s per client on the wire** (40-50 players on a home upload) and measures every lever at **60 snapshots a second**, the baseline (rates stay whole tick intervals: 60, 30, 20, 15). The standard run, alone on the machine (measures never overlap other runs):

```bash
bash tools/godot_run.sh --headless --path . res://assets/scripts/samples/tests/mass_battle_net_measure.tscn -- \
  --size=28 --spawn-distance=40 --countdown=1 --seconds=40 --clients=4 --snapshot-breakdown --snapshot-rate=60
```

Report from its log: the host's "on the wire" total, each client's in-play rows (KB/s on the wire), the breakdown's shares, interpolation underruns, and deltas that couldn't be rebuilt. `--size` sets pawns a faction (three factions, plus projectiles): pick it so ~100 pawns are in play, and say which. The current numbers and the roadmap are in the proposal's sections 2.2 and 2.3. `net_cost_measure.tscn` prices a format change before it's built.
