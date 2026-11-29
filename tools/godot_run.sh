#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
# Runs Godot under the run lock (tools/test_lock.py), for what tools/run_tests.sh doesn't run: measures, profiles, imports, samples.
# Alone by default; --shared lets it overlap other shared runs (a single-process run whose timings don't matter). Waits for the lock,
# logs the run in .git/test_runs/logbook.md under TEST_LOCK_WHO, and releases it with Godot's exit code.
#   bash tools/godot_run.sh --headless --path . res://assets/scripts/samples/tests/net_cost_measure.tscn
#   bash tools/godot_run.sh --headless --import --path .
#   bash tools/godot_run.sh --shared --headless --path . res://some_quick_check.tscn
cd "$(dirname "$0")/.." || exit 2
GODOT="${GODOT:-../Godot_v4.7.2-stable_win64_console.exe}"
mode=exclusive
if [ "$1" = "--shared" ]; then mode=shared; shift; fi
code=3
if [ "$TEST_LOCK_HELD" != "1" ]; then
  lock_pid=$(cat /proc/$$/winpid 2>/dev/null || echo $$)
  python -I tools/test_lock.py acquire --mode "$mode" --what "godot $*" --pid "$lock_pid" || exit 3
  trap 'python -I tools/test_lock.py release --pid "$lock_pid" --result "exit $code"' EXIT
  export TEST_LOCK_HELD=1
fi
"$GODOT" "$@"
code=$?
exit $code
