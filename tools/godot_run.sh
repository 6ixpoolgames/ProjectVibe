#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
# Runs Godot under the run lock (tools/test_lock.py), for what tools/run_tests.sh doesn't run: measures, profiles, imports, samples.
# Alone by default; --shared lets it overlap other shared runs (a single-process run whose timings don't matter). Waits for the lock,
# logs the run in .git/test_runs/logbook.md under TEST_LOCK_WHO, and releases it with Godot's exit code. A stale class cache
# (tools/check_import.py) is imported first, and Godot runs under tools/godot_watch.py: stopped at once if a script fails to load,
# or when this script has gone (no idle limit: a measure may be quiet for long). Its RAM is booked first with the studio's shared
# free-RAM gate (tools/ram_booking.sh): exit 4 if there's no room within RAMGATE_WAIT seconds.
#   bash tools/godot_run.sh --headless --path . res://assets/scripts/samples/tests/net_cost_measure.tscn
#   bash tools/godot_run.sh --headless --import --path .
#   bash tools/godot_run.sh --shared --headless --path . res://some_quick_check.tscn
cd "$(dirname "$0")/.." || exit 2
GODOT="${GODOT:-../Godot_v4.7.2-stable_win64_console.exe}"
mode=exclusive
if [ "$1" = "--shared" ]; then mode=shared; shift; fi
code=3
runner_pid=$(cat /proc/$$/winpid 2>/dev/null || echo $$)
importing=0
for argument in "$@"; do [ "$argument" = "--import" ] && importing=1; done
stale_classes=""
[ "$importing" = "0" ] && stale_classes=$(python -I tools/check_import.py)
[ -n "$stale_classes" ] && mode=exclusive
if [ "$TEST_LOCK_HELD" != "1" ]; then
  lock_pid=$runner_pid
  python -I tools/test_lock.py acquire --mode "$mode" --what "godot $*" --pid "$lock_pid" || exit 3
  trap 'ram_release; python -I tools/test_lock.py release --pid "$lock_pid" --result "exit $code"' EXIT
  export TEST_LOCK_HELD=1
fi
# The RAM it needs, booked with the shared gate (tools/ram_booking.sh) once the lock is held: 1 GB, about twice a size-60 mass battle.
source tools/ram_booking.sh
[ -n "$lock_pid" ] || trap 'ram_release' EXIT
ram_book 1 "godot $*" "$runner_pid" || { code=4; exit 4; }
if [ -n "$stale_classes" ]; then
  echo "godot_run: the class cache is out of date ($(echo "$stale_classes" | head -1)...): importing first."
  python -I tools/godot_watch.py --limit 900 --idle 300 --starter "$runner_pid" -- "$GODOT" --headless --import --path . > /dev/null 2>&1
fi
python -I tools/godot_watch.py --limit 86400 --idle 0 --starter "$runner_pid" -- "$GODOT" "$@"
code=$?
exit $code
