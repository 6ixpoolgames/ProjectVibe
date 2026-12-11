# Written by Claude (claude-opus-5-5), 2026-12-09. History: tools/README.md.
# Sourced by run_tests.sh and godot_run.sh: books the RAM a Godot run needs with the studio's shared free-RAM gate
# (studio-tools/ramgate, beside this checkout) before Godot starts, so a test run, a Blender session and a model load starting at
# once don't push the machine into swap. It sits beside the run lock, not instead of it. Without the gate (another machine, a fresh
# clone) nothing is booked and the run goes ahead.
#   RAMGATE_GB=3   book more than the run's default (measured 2026-12-09: a run with network suites ~1.1 GB, a mass battle ~0.5 GB)
#   RAMGATE_WAIT=300   seconds to wait for room (120); RAMGATE_SKIP=1 books nothing
RAMGATE="${RAMGATE:-../studio-tools/ramgate/ramgate.py}"
ram_booking=""

# ram_book <gb> <what> <pid>: books, waiting up to RAMGATE_WAIT seconds for room; returns 1 (the gate says why) if there's none.
# A run started by another runner (RAMGATE_BOOKED set) books nothing: the outer one did.
ram_book() {
  [ "$RAMGATE_SKIP" = "1" ] && return 0
  [ -n "$RAMGATE_BOOKED" ] && return 0
  [ -f "$RAMGATE" ] || return 0
  # Settle 60 s: by then Godot's own use shows in free RAM, so holding the booking longer would count it twice.
  ram_booking=$(python -I "$RAMGATE" reserve --gb "${RAMGATE_GB:-$1}" --who "${TEST_LOCK_WHO:-unknown}" --what "$2" --pid "$3" \
    --wait "${RAMGATE_WAIT:-120}" --settle 60) || return 1
  export RAMGATE_BOOKED=1
}

# Ends the booking early (the run is over); safe to call twice.
ram_release() {
  if [ -n "$ram_booking" ]; then
    python -I "$RAMGATE" release "$ram_booking" > /dev/null 2>&1
    ram_booking=""
  fi
}
