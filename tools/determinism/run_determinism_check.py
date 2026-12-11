# Written by Claude (claude-opus-5-5), 2026-11-22: the determinism check (the owner's request). Plays the same match twice on this
# machine, from the same start, and compares a fingerprint of the state store after every tick: the standard desync checksum. If the
# runs ever differ, it plays both again with a dump of every row around the first differing tick, and names the entities and columns
# that went apart, with both values. One difference anywhere grows, so the first one is the one to fix.
#
# Run from the project folder (it starts Godot itself, one run at a time):
#   python tools/determinism/run_determinism_check.py                 the mass battle, 20 a faction, 1200 ticks
#   python tools/determinism/run_determinism_check.py --size 50 --ticks 3600 --runs 4 --ladder
# --runs N plays it N times and compares each with the first (a difference that comes and goes needs several). --ladder leaves the
# load ladder working (it follows how loaded the machine is, so it's a known source of difference). --arg passes an argument on to
# the run or the sample (--arg=--spawn-distance=40; --arg=--workers=0 runs every job on the main thread). --keep DIR keeps the files.
# Exit code 0: the runs agree; 1: they differ (a mismatch of ours); 2: a run failed; 3: they differ, but every difference starts at a
# physics move (see below).
# Claude 2026-12-10: every run is played (not only up to the first that differs), each compared with run 1, and the runs are grouped
# by outcome (identical fingerprint files). Each differing run's first difference is classified. "Starts at a physics move (engine
# contact order, known)": every entity that differs at the first differing tick moved by physics (move_and_slide, not the crowd
# mover's batch) on that tick or the one before, in either run. Jolt can hand back the same contacts in a different order from run to
# run, and its depenetration depends on it, so that is engine noise, not ours. Any other first difference is a mismatch: exit 1, and
# the first such run is played again with a dump to name the values. The run scene writes the physics moves to PATH.physics
# (CrowdMover.moved_by_physics_last_tick); --compare classifies too when both files have one beside them.
# Claude 2026-12-10, later: a first difference where some entities moved by physics on that very tick and others didn't counts as a
# physics move too: pawns read a physics-moved pawn later in the same tick (crowd separation, hits), so a millimetre's difference in
# it reaches them that tick. The others are named "(the same tick, read from it)".
# Claude 2026-11-23: --compare A.bin B.bin compares two fingerprint files made elsewhere (another machine or platform, each written by
# the run scene with --out=PATH, its .names file beside it) and names the first difference, without running anything.
# Claude 2026-12-10: the dump is read split on "\n" only; splitlines() also split rows whose values hold \r, \v or \f (ability cue
# names), and the dump step crashed.
# Godot is looked for beside the project folder, as tools/run_tests.sh does; set GODOT to use another.
#
# The run itself: assets/scripts/samples/tests/determinism_check.gd. Design: state store spec (deterministic replay).
import argparse
import hashlib
import os
import pathlib
import struct
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCENE = "res://assets/scripts/samples/tests/determinism_check.tscn"
GODOT = os.environ.get("GODOT", str(ROOT.parent / "Godot_v4.7.2-stable_win64_console.exe"))


def run(out, extra, label):
    command = [GODOT, "--headless", "--fixed-fps", "60", "--path", str(ROOT), SCENE, "--", "--out=" + str(out)] + extra
    result = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace")
    errors = [line for line in result.stdout.splitlines() + result.stderr.splitlines() if "SCRIPT ERROR" in line]
    if result.returncode != 0 or errors or not out.exists():
        print("%s failed (exit %d)" % (label, result.returncode))
        print("\n".join((errors or result.stderr.splitlines())[-20:]))
        sys.exit(2)


def read_fingerprints(path):
    """tick -> (checksum, {handle: row hash}, [column hash, layout by layout])"""
    data = path.read_bytes()
    ticks, at = {}, 0
    while at < len(data):
        tick, checksum = struct.unpack_from("<qq", data, at)
        count = struct.unpack_from("<i", data, at + 16)[0]
        at += 20
        rows = {}
        for _ in range(count):
            handle, row = struct.unpack_from("<qq", data, at)
            rows[handle] = row
            at += 16
        width = struct.unpack_from("<i", data, at)[0]
        at += 4
        columns = list(struct.unpack_from("<%dq" % width, data, at))
        at += 8 * width
        ticks[tick] = (checksum, rows, columns)
    return ticks


def read_names(path):
    """[column label: landings, then layout by layout], {handle: node path}"""
    columns, entities = ["landings (chunks and nav tiles, LandingLog)"], {}
    names = pathlib.Path(str(path) + ".names")
    if names.exists():
        for line in names.read_text(encoding="utf-8").splitlines():
            parts = line.split("\t")
            if parts[0] == "layout":
                columns += ["layout %s: %s" % (parts[1], name) for name in parts[2:]]
            elif parts[0] == "entity":
                entities[int(parts[1])] = parts[2]
    return columns, entities


def first_difference(a, b):
    """The first tick where the runs differ, and the handles that differ there (or are only in one)."""
    for tick in sorted(set(a) | set(b)):
        if tick not in a or tick not in b:
            return tick, ["(the tick is only in one run)"]
        (sum_a, rows_a, _), (sum_b, rows_b, _) = a[tick], b[tick]
        if sum_a != sum_b or rows_a != rows_b:
            handles = sorted(h for h in set(rows_a) | set(rows_b) if rows_a.get(h) != rows_b.get(h))
            return tick, handles
    return None, []


def read_physics_moves(path):
    """tick -> the handles that moved by physics that tick, from PATH.physics; None if the run wrote none (an older run scene)."""
    physics = pathlib.Path(str(path) + ".physics")
    if not physics.exists():
        return None
    moves = {}
    for line in physics.read_text(encoding="utf-8").split("\n"):
        if not line:
            continue
        tick, handles = line.split("\t", 1)
        moves[int(tick)] = {int(h) for h in handles.split(",") if h}
    return moves


PHYSICS = "physics"
MISMATCH = "mismatch"


def classify(tick, handles, moves_a, moves_b):
    """(PHYSICS or MISMATCH, the differing handles that didn't move by physics). PHYSICS when every entity that differs at the first
    differing tick moved by physics on that tick or the one before, in either run (Claude 2026-12-10).
    Claude 2026-12-10, later: also PHYSICS when some of them moved by physics on that very tick and the rest didn't: a physics move
    that lands a millimetre apart is read by other pawns later in the same tick (the crowd mover's separation, which runs last; hits,
    after simulate), so their first difference is the same tick's, downstream of it. The others are still returned, to be named."""
    if moves_a is None or moves_b is None or not handles or not all(isinstance(h, int) for h in handles):
        return MISMATCH, list(handles)
    moved = set()
    moved_now = set()
    for moves in (moves_a, moves_b):
        moved |= moves.get(tick, set()) | moves.get(tick - 1, set())
        moved_now |= moves.get(tick, set())
    others = [h for h in handles if h not in moved]
    return (PHYSICS if not others or any(h in moved_now for h in handles) else MISMATCH), others


def describe(kind):
    return "starts at a physics move (engine contact order, known)" if kind == PHYSICS else "MISMATCH"


def differing_columns(a, b, tick, labels):
    cols_a, cols_b = a[tick][2], b[tick][2]
    if len(cols_a) != len(cols_b):
        return ["(the runs have different layouts)"]
    return [labels[i] if i < len(labels) else "column %d" % i for i in range(len(cols_a)) if cols_a[i] != cols_b[i]]


def read_dump(path):
    """(tick, handle, column) -> (owner, hash, value)"""
    out = {}
    # Split on "\n" alone: a value's text may hold \r, \v, \f or other characters that splitlines() and read_text() also take for
    # line ends (a StringName of raw bytes, say), which cut a row in two.
    for line in path.read_bytes().decode("utf-8", errors="replace").split("\n"):
        if not line:
            continue
        tick, handle, owner, column, value_hash, value = line.split("\t", 5)
        out[(int(tick), int(handle), column)] = (owner, value_hash, value)
    return out


def compare_files(path_a, path_b, show):
    """Two fingerprint files made elsewhere: the first differing tick, entities and columns, without dumps (Claude 2026-11-23)."""
    a, b = read_fingerprints(path_a), read_fingerprints(path_b)
    print("Comparing %s (%d ticks) with %s (%d ticks)" % (path_a.name, len(a), path_b.name, len(b)))
    tick, handles = first_difference(a, b)
    if tick is None:
        print("They agree: %d ticks, every entity's row the same every tick." % len(a))
        return 0
    labels, entities = read_names(path_a)
    print("They differ from tick %d (%d ticks in), in %d entities:" % (tick, tick - min(a), len(handles)))
    for handle in handles[:show]:
        print("  entity %s" % entities.get(handle, handle))
    if tick in a and tick in b:
        print("  columns: %s" % ", ".join(differing_columns(a, b, tick, labels)))
    later = sum(1 for t in a if t in b and a[t][:2] != b[t][:2])
    print("  %d of %d ticks differ in all." % (later, len(a)))
    kind, others = classify(tick, handles, read_physics_moves(path_a), read_physics_moves(path_b))
    print("  %s%s" % (describe(kind), " (%d differing entities not moved by physics then)" % len(others) if others else ""))
    return 3 if kind == PHYSICS else 1


def main():
    parser = argparse.ArgumentParser(description="Plays the same match twice and compares the state store after every tick.")
    parser.add_argument("--size", type=int, default=20, help="soldiers per faction (default 20)")
    parser.add_argument("--ticks", type=int, default=1200, help="ticks to play (default 1200, 20 s)")
    parser.add_argument("--ladder", action="store_true", help="leave the load ladder working")
    parser.add_argument("--runs", type=int, default=2, help="how many runs, each compared with the first (default 2)")
    parser.add_argument("--arg", action="append", default=[], help="an argument passed on to the sample, such as --arg=--spawn-distance=40")
    parser.add_argument("--keep", help="a folder to keep the files in")
    parser.add_argument("--show", type=int, default=12, help="differing entities and values to list (default 12)")
    parser.add_argument("--compare", nargs=2, metavar=("A", "B"), help="compare two fingerprint files instead of running")
    args = parser.parse_args()
    if args.compare:
        return compare_files(pathlib.Path(args.compare[0]), pathlib.Path(args.compare[1]), args.show)
    folder = pathlib.Path(args.keep) if args.keep else pathlib.Path(tempfile.mkdtemp(prefix="determinism_"))
    folder.mkdir(parents=True, exist_ok=True)
    extra = ["--size=%d" % args.size, "--ticks=%d" % args.ticks] + (["--ladder"] if args.ladder else []) + args.arg
    print("Determinism check: team size %d, %d ticks, load ladder %s" % (args.size, args.ticks, "on" if args.ladder else "off"))
    # Claude 2026-12-10: every run is played and compared with run 1; runs are grouped by outcome (identical files).
    count = max(args.runs, 2)
    first = first_moves = None
    outcomes = {}  # file bytes' hash -> run numbers
    differing = []  # (run, tick, handles, kind, others, fingerprints)
    labels, entities = None, None
    for n in range(1, count + 1):
        out = folder / ("run%d.bin" % n)
        run(out, extra, "Run %d" % n)
        outcomes.setdefault(hashlib.sha1(out.read_bytes()).hexdigest(), []).append(n)
        fingerprints = read_fingerprints(out)
        moves = read_physics_moves(out)
        if first is None:
            first, first_moves = fingerprints, moves
            labels, entities = read_names(out)
            continue
        tick, handles = first_difference(first, fingerprints)
        if tick is None:
            print("  run %d against run 1: the same" % n)
            continue
        kind, others = classify(tick, handles, first_moves, moves)
        differing.append((n, tick, handles, kind, others, fingerprints))
        print("  run %d against run 1: differs from tick %d, %s" % (n, tick, describe(kind)))
        for handle in handles[:args.show]:
            note = " (moved by physics)" if handle not in others else (" (the same tick, read from it)" if kind == PHYSICS else "")
            print("      entity %s%s" % (entities.get(handle, handle), note))
        if tick in first and tick in fingerprints:
            print("      columns: %s" % ", ".join(differing_columns(first, fingerprints, tick, labels)))
    groups = sorted(outcomes.values(), key=lambda runs: runs[0])
    print("Outcomes: %d runs, %d different: %s" % (count, len(groups), "; ".join("runs %s" % ",".join(map(str, g)) for g in groups)))
    if not differing:
        print("The runs agree: %d runs of %d ticks, every entity's row the same every tick." % (count, len(first)))
        return 0
    mismatches = [d for d in differing if d[3] == MISMATCH]
    if not mismatches:
        print("%d of %d runs differ from run 1, and every difference starts at a physics move (engine contact order, known): exit 3."
              % (len(differing), count - 1))
        if first_moves is None:
            print("(No physics file: an older run scene.)")
        print("Files: %s" % folder)
        return 3
    n, tick, handles, _, others, fingerprints = mismatches[0]
    runs = [first, fingerprints]
    print("MISMATCH: run %d differs from run 1 from tick %d (%d ticks in), in %d entities, %d of them not moved by physics then."
          % (n, tick, tick - min(runs[0]), len(handles), len(others)))
    for handle in others[:args.show]:
        print("  entity %s" % entities.get(handle, handle))
    print("  columns: %s" % ", ".join(differing_columns(runs[0], runs[1], tick, labels)))
    later = sum(1 for t in runs[0] if t in runs[1] and runs[0][t][:2] != runs[1][t][:2])
    print("  %d of %d ticks differ in all." % (later, len(runs[0])))
    # Again, with every row around that tick written out, to name what differs.
    dumps = []
    window = ["--dump-from=%d" % (tick - 1), "--dump-to=%d" % (tick + 1)]
    for name in ("dump_a", "dump_b"):
        dump = folder / (name + ".txt")
        run(folder / (name + ".bin"), extra + window + ["--dump=" + str(dump)], "Dump run " + name[-1])
        dumps.append(read_dump(dump))
    again, _ = first_difference(read_fingerprints(folder / "dump_a.bin"), read_fingerprints(folder / "dump_b.bin"))
    if again != tick:
        print("(The two dump runs first differ at tick %s, not %d: the difference comes and goes, so the values below may not show it.)" % (again, tick))
    a, b = dumps
    keys = sorted(set(a) | set(b))
    shown = 0
    for key in keys:
        if a.get(key, (None, None))[1] == b.get(key, (None, None))[1]:
            continue
        owner = (a.get(key) or b.get(key))[0]
        print("  tick %d  %s  %s:\n      %s\n      %s" % (key[0], owner, key[2], (a.get(key) or ("", "", "(missing)"))[2],
              (b.get(key) or ("", "", "(missing)"))[2]))
        shown += 1
        if shown >= args.show:
            break
    if shown == 0:
        print("  The dumps around that tick agree: the dump runs didn't go apart there.")
    print("Files: %s" % folder)
    return 1


if __name__ == "__main__":
    sys.exit(main())
