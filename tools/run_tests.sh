#!/usr/bin/env bash
# Written by Claude (claude-fable-5-2), 2026-11-16: the project's test runner, checked in after the wider code audit. Before, each
# test scene was run by hand, and a scene can print "ALL PASSED" and exit 0 even though a script error skipped part of it. This
# runs the headless test scenes one at a time (never two Godots at once) and calls a suite passed only if all four hold:
#   - it exits 0 within its time limit
#   - it printed "ALL PASSED"
#   - it printed no line starting with FAIL
#   - it printed no SCRIPT ERROR (a network test also prints its other machines' script errors here)
# The runner itself exits 0 only if every suite it ran passed.
#
# Use, from Git Bash, anywhere:
#   bash tools/run_tests.sh commit               the commit set: the fewest suites that check every system works (before a commit;
#                                                about 1.5 minutes). It says how many commits ago the full suite last passed.
#   bash tools/run_tests.sh full                 every local suite (every few commits, and before a push; about 5 minutes)
#   bash tools/run_tests.sh full net             the same, plus the shorter network suites (net_pawn, net_streaming, net_projectile)
#   bash tools/run_tests.sh <name> [<name>...]   only suites whose file name contains one of these, e.g. replay kill_floor
#                                                (a slow suite such as net_selftest runs when it's named like this)
# Suites run with --fixed-fps 60: frames as fast as the machine allows, each counted as 1/60 s, so the game plays out the same in a
# third of the time. Those in REAL_TIME (they count real seconds) run in real time. REAL_TIME_ALL=1 runs every suite in real time,
# which also checks real frame pacing (dropped ticks, worker threads finishing between frames); worth doing now and then.
# Godot is looked for beside the project folder. To use another one:  GODOT="/path/to/godot" bash tools/run_tests.sh full
# Extra arguments for every Godot it starts: TEST_GODOT_ARGS="...".
# Claude 2026-12-05 (C6): another tick rate for every suite: TEST_TICK_RATE=80 bash tools/run_tests.sh net_pawn (passed after the scene
# as "-- --tick-rate=80", which TickDriver reads; a client takes its server's rate).
# Legacy tests (assets/legacy/) are never run.
# Claude 2026-11-30: every run takes the run lock first (tools/test_lock.py; see tools/README.md), so two people or Claude instances
# in one checkout never clash. Only what measures (measure, profile, stress) runs alone, and an import; every other run, network and
# real-time suites included (the owner's call), shares with others, as long as no two name the same suite. A network timing check
# that fails while another run loads the machine: run it again, or with TEST_EXCLUSIVE=1 to run alone. It waits up to TEST_LOCK_WAIT seconds (1800) for the lock, and logs the run in
# .git/test_runs/logbook.md under TEST_LOCK_WHO (set it to say who you are). TEST_LOCK_HELD=1: the caller holds it already.
# Claude 2026-11-30: two safeguards, after a stale class cache made test scenes fail to parse and sit for 10 minutes each:
#   - before running, tools/check_import.py compares the scripts' class_names with Godot's class cache; out of date (a rebase onto
#     someone's new classes, say), the run takes the lock exclusive and imports first, and stops if the cache is still out of date;
#   - every suite runs under tools/godot_watch.py, which stops it seconds after any script error (one that fails to load or parse,
#     or stops a _ready before the test quits: it fails the suite anyway), after 3 minutes
#     with no output (TEST_IDLE_SECONDS), past its time limit, or when this runner has gone, and stops everything it started.

cd "$(dirname "$0")/.." || exit 2
GODOT="${GODOT:-../Godot_v4.7.2-stable_win64_console.exe}"
if [ ! -x "$GODOT" ] && ! command -v "$GODOT" > /dev/null; then
  echo "Godot not found at $GODOT. Set GODOT to its path."
  exit 2
fi

# Suites "full" leaves out: slow ones (run by name, or with "net"), and scenes that are helpers or print numbers, not tests.
SLOW='net_selftest|net_streaming_selftest|net_pawn_selftest|net_projectile_selftest'
# The commit set (the owner's call, 2026-11-24): one or two suites per system, the ones that exercise it end to end, plus the
# twin comparisons that are cheap. Everything else runs with "full".
COMMIT_SUITES='tick_driver_selftest foundations_selftest state_store_selftest tick_state_selftest net_session_selftest save_load_selftest animation_selftest
  pawn_selftest tick_step_selftest rollback_coverage_selftest ability_selftest ability_steps_selftest combat_selftest
  hit_system_selftest effect_selftest status_selftest ai_behaviour_manager_selftest ai_perception_selftest ai_decider_selftest ai_batch_compare_selftest
  controller_manager_selftest path_follower_selftest chunk_streaming_selftest world_coordinator_selftest
  game_mode_selftest spawn_manager_selftest replay_selftest owned_tags_selftest arena_sample_selftest mass_battle_sample_selftest'
# Suites that count real seconds, so they always run in real time.
REAL_TIME='world_cursor_selftest'
# Where a passing full run notes its commit, and after how many commits "commit" asks for a full run again.
# In a worktree .git is a file, not a folder, so the stamp goes in the worktree's own git dir (one per worktree: each tests its own tree).
FULL_STAMP="$(git rev-parse --git-dir 2>/dev/null || echo .git)/last_full_test_run"
FULL_EVERY=5
NET_SUITES="assets/scripts/pawn/tests/net_pawn_selftest.tscn assets/scripts/streaming/tests/net_streaming_selftest.tscn assets/scripts/abilities/tests/net_projectile_selftest.tscn"

# The run lock: which mode this run needs, then wait for it. Released, with the result, however the run ends.
runner_pid=$(cat /proc/$$/winpid 2>/dev/null || echo $$) # the Windows id under Git Bash: godot_watch stops a suite if this runner goes
# The shell that started this runner: if it goes (a stopped tool call, a closed terminal), the run stops too, rather than carrying on
# alone. godot_watch watches both; the runner checks before each suite. Cancelling (test_lock.py cancel) stops it the same way.
starter_pid=$(cat /proc/$PPID/winpid 2>/dev/null || echo 0)
stop_file=$(python -I tools/test_lock.py stop-file)
should_stop() {
  if [ "$starter_pid" != "0" ] && ! python -I tools/test_lock.py alive --pid "$starter_pid"; then
    lock_result="stopped: the shell that started it has gone"
    return 0
  fi
  if python -I tools/test_lock.py cancelled --pid "$runner_pid"; then
    lock_result="cancelled"
    return 0
  fi
  return 1
}
stale_classes=$(python -I tools/check_import.py)
lock_mode=shared
[ -n "$stale_classes" ] && lock_mode=exclusive # an import first, which writes the class cache
[ "$TEST_EXCLUSIVE" = "1" ] && lock_mode=exclusive
for wanted in "$@"; do
  if echo "$wanted" | grep -qE "measure|profile|stress"; then lock_mode=exclusive; fi
done
lock_result="stopped before the end"
if [ "$TEST_LOCK_HELD" != "1" ]; then
  lock_pid=$runner_pid # so the lock can tell when this run ends
  python -I tools/test_lock.py acquire --mode "$lock_mode" --what "run_tests $*" --suites "$*" --pid "$lock_pid" || exit 3
  trap 'ram_release; python -I tools/test_lock.py release --pid "$lock_pid" --result "$lock_result"' EXIT
  export TEST_LOCK_HELD=1
fi
# The RAM the run needs, booked with the shared gate (tools/ram_booking.sh) once the lock is held. Suites run one at a time, but a
# network suite starts a server and clients, measured at about 1.1 GB together: 1.5 GB when the run may have one, else 1.
source tools/ram_booking.sh
[ -n "$lock_pid" ] || trap 'ram_release' EXIT
ram_gb=1
for wanted in "$@"; do
  if echo "$wanted" | grep -qE "net|full"; then ram_gb=1.5; fi
done
if ! ram_book "$ram_gb" "run_tests $*" "$runner_pid"; then
  lock_result="no room in RAM"
  exit 4
fi

# The class cache out of date: import, then check again.
if [ -n "$stale_classes" ]; then
  echo "The class cache is out of date ($(echo "$stale_classes" | wc -l) script(s), such as: $(echo "$stale_classes" | head -1)): importing first."
  python -I tools/godot_watch.py --limit 900 --idle 300 --starter "$runner_pid" --starter "$starter_pid" --stop-file "$stop_file" --stop-key "$runner_pid" -- "$GODOT" --headless --import --path . > /dev/null 2>&1
  stale_classes=$(python -I tools/check_import.py)
  if [ -n "$stale_classes" ]; then
    lock_result="stopped: the class cache is still out of date after an import"
    echo "Still out of date after an import:"
    echo "$stale_classes" | head -5
    exit 2
  fi
fi

failed_suites=()
ran=0
stopping=0
# A failed suite's whole output is kept here (build/ isn't committed), so a failure that doesn't come back can still be read.
LOG_DIR="build/test_logs"

# Runs one suite and prints one line for it; when it fails, up to five of its failure lines, and its whole output goes to $LOG_DIR. $1: what to show, $2: seconds allowed, the rest:
# Godot's arguments.
run_suite() {
  local name="$1" limit="$2"
  shift 2
  if [ "$stopping" = "1" ] || should_stop; then
    stopping=1
    return
  fi
  local started=$(date +%s) out code pace="--fixed-fps 60"
  if [ "$REAL_TIME_ALL" = "1" ] || echo "$name" | grep -qE "^($REAL_TIME)$"; then pace=""; fi
  local rate_args=()
  if [ -n "$TEST_TICK_RATE" ]; then rate_args=(-- "--tick-rate=$TEST_TICK_RATE"); fi
  out=$(python -I tools/godot_watch.py --limit "$limit" --idle "${TEST_IDLE_SECONDS:-180}" --starter "$runner_pid" --starter "$starter_pid" --stop-file "$stop_file" --stop-key "$runner_pid" --     "$GODOT" --headless $pace $TEST_GODOT_ARGS --path . "$@" "${rate_args[@]}" 2>&1)
  code=$?
  local passed=$(echo "$out" | grep -cE "^ *(ok|PASS) ")
  local failed=$(echo "$out" | grep -cE "^ *FAIL")
  local errors=$(echo "$out" | grep -c "SCRIPT ERROR")
  local all_passed=$(echo "$out" | grep -c "ALL PASSED")
  # What it left alive at exit (Godot's own count; --verbose names them). Not a failure yet, but each one is a leak to fix.
  local leaked=$(echo "$out" | grep -oE "[0-9]+ ObjectDB instances were leaked" | grep -oE "^[0-9]+")
  local in_use=$(echo "$out" | grep -oE "[0-9]+ resources still in use at exit" | grep -oE "^[0-9]+")
  local leaks=""
  [ -n "$leaked$in_use" ] && leaks=" leaked=${leaked:-0} resources_in_use=${in_use:-0}"
  local verdict="PASSED"
  if [ "$code" -ne 0 ] || [ "$failed" -ne 0 ] || [ "$errors" -ne 0 ] || [ "$all_passed" -eq 0 ]; then
    verdict="FAILED"
    failed_suites+=("$name")
  fi
  ran=$((ran + 1))
  local why=""
  [ "$code" -eq 124 ] && why=" (ran out of time: ${limit}s)"
  [ "$code" -eq 125 ] && why=" (a script error: stopped at once; a parse error may be a stale class cache, which a run imports first)"
  [ "$code" -eq 126 ] && why=" (printed nothing for ${TEST_IDLE_SECONDS:-180}s: stopped)"
  [ "$code" -eq 127 ] && why=" (its runner or the shell that started it has gone: stopped)" && stopping=1 && lock_result="stopped: the shell that started it has gone"
  [ "$code" -eq 128 ] && why=" (cancelled)" && stopping=1 && lock_result="cancelled"
  [ "$all_passed" -eq 0 ] && [ "$code" -lt 124 ] && why=" (never printed ALL PASSED)"
  echo "$verdict  $name  checks=$passed fail=$failed script_errors=$errors exit=$code $(( $(date +%s) - started ))s$leaks$why"
  if [ "$verdict" = "FAILED" ]; then
    echo "$out" | grep -E "^ *FAIL|SCRIPT ERROR" | head -5
    mkdir -p "$LOG_DIR"
    local log="$LOG_DIR/${name}_$(date +%Y%m%d_%H%M%S).log"
    echo "$out" > "$log"
    echo "  full output: $log"
  fi
}

run_scene() {
  local limit=600
  [[ "$1" == *net_selftest* ]] && limit=900 # about 8 minutes on its own
  run_suite "$(basename "$1" .tscn)" "$limit" "res://$1"
}

mapfile -t every < <(find assets/scripts addons -name '*_selftest.tscn' -not -path 'assets/legacy/*' | sort)

if [ "$1" = "commit" ]; then
  for scene in "${every[@]}"; do
    for wanted in $COMMIT_SUITES; do
      if [ "$(basename "$scene" .tscn)" = "$wanted" ]; then run_scene "$scene"; break; fi
    done
  done
  if [ -f "$FULL_STAMP" ]; then
    since=$(git rev-list --count "$(cat "$FULL_STAMP")"..HEAD 2>/dev/null || echo "?")
    echo "The full suite last passed $since commit(s) ago."
    if [ "$since" != "?" ] && [ "$since" -ge "$FULL_EVERY" ]; then echo "That's $FULL_EVERY or more: run 'bash tools/run_tests.sh full' soon."; fi
  else
    echo "No passing full run on record: run 'bash tools/run_tests.sh full' soon."
  fi
elif [ "$1" = "full" ]; then
  for scene in "${every[@]}"; do
    if ! echo "$scene" | grep -qE "$SLOW"; then run_scene "$scene"; fi
  done
  # The navigation test is a plain script, not a scene.
  run_suite "nav_selftest" 300 --script res://assets/scripts/navigation/tests/nav_selftest.gd
  if [ "$2" = "net" ]; then
    for scene in $NET_SUITES; do run_scene "$scene"; done
  fi
elif [ $# -gt 0 ]; then
  for scene in "${every[@]}"; do
    for wanted in "$@"; do
      if [[ "$(basename "$scene")" == *"$wanted"* ]]; then run_scene "$scene"; break; fi
    done
  done
  for wanted in "$@"; do # the navigation test is a plain script, not a scene
    if [[ "nav_selftest" == *"$wanted"* ]]; then
      run_suite "nav_selftest" 300 --script res://assets/scripts/navigation/tests/nav_selftest.gd
      break
    fi
  done
  if [ "$ran" -eq 0 ]; then
    echo "No suite matched: $*. Suites are the *_selftest scenes; stress and compare scenes are run by hand."
    exit 2
  fi
else
  sed -n '2,24p' "$0"
  exit 2
fi

echo
if [ "$stopping" = "1" ]; then
  echo "=== stopped after $ran suite(s): $lock_result ==="
  exit 3
fi
if [ "${#failed_suites[@]}" -eq 0 ]; then
  lock_result="all $ran passed"
  echo "=== all $ran suites passed ==="
  if [ "$1" = "full" ]; then git rev-parse HEAD > "$FULL_STAMP" 2>/dev/null; fi
  exit 0
fi
lock_result="${#failed_suites[@]} of $ran FAILED: ${failed_suites[*]}"
echo "=== ${#failed_suites[@]} of $ran suites FAILED: ${failed_suites[*]} ==="
exit 1
