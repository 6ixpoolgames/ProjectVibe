# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
"""Runs one Godot command and watches it, so a broken run ends in seconds instead of sitting until its time limit.

A test scene whose script fails to load never quits, nor does one whose _ready stops at a script error before it quits: each sat for
the runner's full 10 minutes, suite after suite, while holding the run lock. This runs the command, passes its output through, and
stops it (with every process it started: Godot's console binary starts a second Godot) when:
  - a script fails to load or parse, or any script error is printed (the runner fails a suite on one anyway): a few seconds later,
    so the errors around it print;
  - it prints nothing for --idle seconds;
  - it runs past --limit seconds;
  - any process it watches (--starter, one or more: the runner, and the shell that started the runner) has gone, so a stopped run
    leaves nothing behind;
  - its run was cancelled (python tools/test_lock.py cancel): --stop-file names the shared list of cancelled runs, --stop-key this
    run's entry in it.
Exit codes: Godot's own; 124 past the limit; 125 a script error (load, parse or run); 126 idle too long; 127 its starter went;
128 cancelled.

  python tools/godot_watch.py --limit 600 --idle 180 -- <godot> <arguments...>
"""
import argparse
import ctypes
import os
import queue
import signal
import subprocess
import sys
import threading
import time

FATAL = ('Failed to load script', 'Parse Error:', 'SCRIPT ERROR')
GRACE_SECONDS = 3.0


def alive(pid):
    if pid <= 0:
        return False
    if os.name == 'nt':
        handle = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)
        if not handle:
            return False
        code = ctypes.c_ulong()
        ctypes.windll.kernel32.GetExitCodeProcess(handle, ctypes.byref(code))
        ctypes.windll.kernel32.CloseHandle(handle)
        return code.value == 259
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def cancelled(stop_file, key):
    """True if the shared list of cancelled runs names this run."""
    try:
        import json
        with open(stop_file, encoding='utf-8') as f:
            return str(key) in json.load(f)
    except (OSError, ValueError):
        return False


def stop_tree(process):
    """Stops the process and everything it started."""
    if process.poll() is not None:
        return
    if os.name == 'nt':
        subprocess.run(['taskkill', '/PID', str(process.pid), '/T', '/F'], capture_output=True)
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except OSError:
            process.kill()
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass


def main():
    # Godot's output can hold any character (a test printing raw bytes as text); Windows' console encoding can't take them all, and a
    # crash here would fail the suite.
    sys.stdout.reconfigure(errors='replace')
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--limit', type=float, default=600.0, help='seconds it may run in all')
    parser.add_argument('--idle', type=float, default=180.0, help='seconds it may print nothing (0: no limit)')
    parser.add_argument('--starter', type=int, action='append', default=[], help='a process whose end stops this run (repeatable; default: the one that started this)')
    parser.add_argument('--stop-file', default='', help='the shared list of cancelled runs (test_lock.py stop-file)')
    parser.add_argument('--stop-key', default='', help="this run's key in it (its runner's process id)")
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command and args.command[0] == '--' else args.command
    if not command:
        parser.error('no command to run')
    starters = [pid for pid in args.starter if pid > 0] or [os.getppid()]
    checked_stop = 0.0
    kwargs = {'creationflags': subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == 'nt' else {'start_new_session': True}
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **kwargs)
    lines = queue.Queue()

    def read():
        for raw in iter(process.stdout.readline, b''):
            lines.put(raw)
        lines.put(None)

    threading.Thread(target=read, daemon=True).start()
    started = last_output = time.time()
    fatal_at = 0.0
    verdict = 0
    finished = False
    while True:
        try:
            raw = lines.get(timeout=0.5)
        except queue.Empty:
            raw = b''
        now = time.time()
        if raw is None:
            finished = True
            break
        if raw:
            last_output = now
            text = raw.decode('utf-8', errors='replace')
            sys.stdout.write(text)
            sys.stdout.flush()
            if not fatal_at and any(f in text for f in FATAL):
                fatal_at = now
        if fatal_at and now - fatal_at > GRACE_SECONDS:
            verdict = 125
            print('godot_watch: a script error; stopped (a script that fails to load, or a _ready stopped by an error, never quits)', flush=True)
            break
        if now - started > args.limit:
            verdict = 124
            print('godot_watch: ran past its limit of %d s; stopped' % args.limit, flush=True)
            break
        if args.idle > 0 and now - last_output > args.idle:
            verdict = 126
            print('godot_watch: printed nothing for %d s; stopped' % args.idle, flush=True)
            break
        if not all(alive(pid) for pid in starters):
            verdict = 127
            print('godot_watch: the run that started it has gone; stopped', flush=True)
            break
        if args.stop_file and args.stop_key and now - checked_stop > 0.5:
            checked_stop = now
            if cancelled(args.stop_file, args.stop_key):
                verdict = 128
                print('godot_watch: its run was cancelled; stopped', flush=True)
                break
    if finished:
        code = process.wait()
        # A load failure that still let it exit: report it the same way, so the runner can tell.
        return 125 if fatal_at and code == 0 else code
    stop_tree(process)
    return verdict


if __name__ == '__main__':
    sys.exit(main())
