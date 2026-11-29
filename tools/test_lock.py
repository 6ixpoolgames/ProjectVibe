# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
"""Coordinates Godot runs between people and Claude instances working in one checkout: a run lock, a logbook and a notes board.

Two instances started tests at once in the same folder: their Godot processes overlapped (against the project's one-Godot rule), and
a network test's late-joining client was refused because the other instance's file edits changed the content hash mid-run. Every
Godot run goes through this lock now (tools/run_tests.sh and tools/godot_run.sh call it), and the logbook says who ran what, on
which tree, with what result, so a suite another instance just passed on the same tree needn't run again.

  python tools/test_lock.py acquire --who NAME --mode exclusive|shared --what "commit set" [--wait 1800] [--pid N]
  python tools/test_lock.py release --who NAME --result "27 passed" [--pid N]
  python tools/test_lock.py status                 who holds it, Godot processes running, the latest logbook lines, the notes
  python tools/test_lock.py note --who NAME "editing dialogue/, no Godot for 10 min"
  python tools/test_lock.py recent [SUITE]         recent results, marked when they ran on the tree as it is now

Modes. Exclusive runs alone: anything timing-sensitive (measures, profiles, stress runs, real-time suites, the network suites, whose
timing checks are flaky under load), imports (they write Godot's .godot caches), and anything run with tools/godot_run.sh unless
it says --shared. Shared runs (fixed-frame-rate, single-process suites, "full" and "commit" included) may overlap each other, but
never two naming the same suite ("full" and "commit" overlap each other): some suites keep a fixed scratch folder in user://. A
headless Godot running with no holder (someone not using the lock) counts as busy; a Godot editor only gets a warning. Rebuilding
the C++ library needs no Godot running at all (a running Godot holds the DLL): take the lock exclusive for it.
State lives in the git common folder's test_runs/ (.git/test_runs here; never committed): lock.json, logbook.md, notes.md. Every
worktree of the repository shares it, so instances in separate worktrees still take turns with Godot on one machine.
"""
import argparse
import ctypes
import hashlib
import json
import os
import subprocess
import sys
import time
from datetime import datetime

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))


def _state_folder():
    # The common git folder, shared by every worktree; build/test_runs/ outside a repository.
    try:
        common = subprocess.run(['git', 'rev-parse', '--git-common-dir'], cwd=ROOT, capture_output=True, text=True, timeout=10).stdout.strip()
        if common:
            return os.path.join(common if os.path.isabs(common) else os.path.join(ROOT, common), 'test_runs')
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.join(ROOT, 'build', 'test_runs')


STATE = _state_folder()
LOCK_FILE = os.path.join(STATE, 'lock.json')
GUARD = os.path.join(STATE, 'lock.guard')  # a directory: making one is atomic, so it guards lock.json's read-change-write
LOGBOOK = os.path.join(STATE, 'logbook.md')
NOTES = os.path.join(STATE, 'notes.md')
POLL_SECONDS = 10


def now_text():
    return datetime.now().strftime('%Y-%m-%d %H:%M:%S')


def pid_alive(pid):
    if pid <= 0:
        return False
    if os.name == 'nt':
        handle = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not handle:
            return False
        code = ctypes.c_ulong()
        ctypes.windll.kernel32.GetExitCodeProcess(handle, ctypes.byref(code))
        ctypes.windll.kernel32.CloseHandle(handle)
        return code.value == 259  # STILL_ACTIVE
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def godot_processes():
    """Running Godot processes as [(pid, headless)]. Headless ones are test runs; the others are editors or games being played."""
    found = []
    try:
        if os.name == 'nt':
            out = subprocess.run(['powershell', '-NoProfile', '-Command',
                                  "Get-CimInstance Win32_Process -Filter \"Name like 'Godot%'\" | ForEach-Object { \"$($_.ProcessId)`t$($_.CommandLine)\" }"],
                                 capture_output=True, text=True, timeout=30).stdout
        else:
            out = subprocess.run(['ps', '-eo', 'pid=,args='], capture_output=True, text=True, timeout=30).stdout
            out = '\n'.join(line.strip().replace(' ', '\t', 1) for line in out.splitlines() if 'godot' in line.lower())
        for line in out.splitlines():
            if '\t' not in line:
                continue
            pid, command = line.split('\t', 1)
            if pid.strip().isdigit():
                found.append((int(pid), '--headless' in command))
    except (OSError, subprocess.SubprocessError):
        pass
    return found


def tree_fingerprint():
    """The commit and a hash of every uncommitted change: two runs with the same fingerprint ran on the same files."""
    try:
        head = subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        diff = subprocess.run(['git', 'diff', 'HEAD'], cwd=ROOT, capture_output=True).stdout
        untracked = subprocess.run(['git', 'ls-files', '--others', '--exclude-standard'], cwd=ROOT, capture_output=True).stdout
        digest = hashlib.sha1(diff + b'\0' + untracked).hexdigest()[:8]
        return '%s+%s' % (head, digest)
    except OSError:
        return '?'


class Guard:
    def __enter__(self):
        os.makedirs(STATE, exist_ok=True)
        started = time.time()
        while True:
            try:
                os.mkdir(GUARD)
                return self
            except FileExistsError:
                if time.time() - started > 30:  # a guard left by a process that died mid-write
                    os.rmdir(GUARD)
                    continue
                time.sleep(0.1)

    def __exit__(self, *args):
        os.rmdir(GUARD)


def read_holders():
    try:
        with open(LOCK_FILE, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return []


def write_holders(holders):
    with open(LOCK_FILE, 'w', encoding='utf-8') as f:
        json.dump(holders, f, indent=1)


def log(line):
    os.makedirs(STATE, exist_ok=True)
    new = not os.path.exists(LOGBOOK)
    with open(LOGBOOK, 'a', encoding='utf-8') as f:
        if new:
            f.write('# Test run logbook\n\nWritten by tools/test_lock.py: one line as each run starts and ends, newest last.\n\n')
        f.write(line + '\n')


def live_holders():
    """The holders whose process is still running; dead ones are dropped and logged."""
    holders = read_holders()
    alive = [h for h in holders if pid_alive(int(h.get('pid', 0)))]
    for gone in holders:
        if gone not in alive:
            log('%s  %-12s  stale    %s (its process ended without releasing)' % (now_text(), gone.get('who', '?'), gone.get('what', '')))
    if len(alive) != len(holders):
        write_holders(alive)
    return alive


def overlap(a, b):
    """Suite names both runs name, with "full" and "commit" counting as one, since each runs most suites."""
    whole = {'full', 'commit'}
    a = {'full' if s in whole else s for s in a.split()}
    b = {'full' if s in whole else s for s in b.split()}
    return a & b


def blocked_by(mode, holders, godots, suites=''):
    if any(h['mode'] == 'exclusive' for h in holders):
        return 'an exclusive run by %s (%s)' % (holders[0]['who'], holders[0]['what'])
    if mode == 'exclusive' and holders:
        return 'shared runs by %s' % ', '.join(sorted({h['who'] for h in holders}))
    for h in holders:
        same = overlap(suites, h.get('suites', ''))
        if same:
            return 'a shared run by %s naming the same suites (%s)' % (h['who'], ', '.join(sorted(same)))
    foreign = [pid for pid, headless in godots if headless]
    if not holders and foreign:
        return 'headless Godot running outside the lock (pid %s): someone not using tools/test_lock.py' % ', '.join(map(str, foreign))
    return ''


def acquire(args):
    pid = args.pid or os.getppid()
    deadline = time.time() + args.wait
    said = ''
    while True:
        godots = godot_processes()
        with Guard():
            holders = live_holders()
            why = blocked_by(args.mode, holders, godots, args.suites)
            if not why:
                holders.append({'who': args.who, 'pid': pid, 'mode': args.mode, 'what': args.what, 'suites': args.suites, 'since': now_text(),
                                'tree': tree_fingerprint()})
                write_holders(holders)
                log('%s  %-12s  start    %-9s  %s  [tree %s]' % (now_text(), args.who, args.mode, args.what, holders[-1]['tree']))
                break
        if time.time() >= deadline:
            print('test_lock: busy: %s. Gave up after %d s.' % (why, args.wait))
            return 3
        if why != said:
            print('test_lock: waiting: %s' % why, flush=True)
            said = why
        time.sleep(POLL_SECONDS)
    if any(not headless for _, headless in godots):
        print('test_lock: note: a Godot editor or game is open; timings may be off, and project.godot must not be edited.')
    return 0


def release(args):
    pid = args.pid or os.getppid()
    with Guard():
        holders = read_holders()
        mine = [h for h in holders if h['who'] == args.who and int(h['pid']) == pid]
        if not mine:
            return 0
        held = mine[0]
        holders.remove(held)
        write_holders(holders)
        took = int(time.time() - time.mktime(time.strptime(held['since'], '%Y-%m-%d %H:%M:%S')))
        log('%s  %-12s  end      %-9s  %s: %s (%d s)  [tree %s]' % (now_text(), args.who, held['mode'], held['what'], args.result, took, held['tree']))
    return 0


def status(_args):
    holders = live_holders() if os.path.exists(STATE) else []
    print('Holding the lock:' if holders else 'Nobody holds the lock.')
    for h in holders:
        print('  %s  %s  since %s: %s' % (h['who'], h['mode'], h['since'], h['what']))
    godots = godot_processes()
    if godots:
        print('Godot running: ' + ', '.join('%d (%s)' % (pid, 'headless' if headless else 'editor or game') for pid, headless in godots))
    for path, title in [(LOGBOOK, 'Logbook, newest last'), (NOTES, 'Notes')]:
        if os.path.exists(path):
            lines = [l.rstrip() for l in open(path, encoding='utf-8') if l.strip() and not l.startswith(('#', 'Written by'))]
            print('%s:' % title)
            for line in lines[-12:]:
                print('  ' + line)
    return 0


def note(args):
    os.makedirs(STATE, exist_ok=True)
    with open(NOTES, 'a', encoding='utf-8') as f:
        f.write('%s  %-12s  %s\n' % (now_text(), args.who, ' '.join(args.text)))
    return 0


def recent(args):
    if not os.path.exists(LOGBOOK):
        print('No runs logged yet.')
        return 0
    tree = tree_fingerprint()
    ends = [l.rstrip() for l in open(LOGBOOK, encoding='utf-8') if '  end  ' in l and (not args.suite or args.suite in l)]
    for line in ends[-15:]:
        print(('= ' if ('[tree %s]' % tree) in line else '  ') + line)
    print('(= ran on the tree as it is now: %s)' % tree)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest='command', required=True)
    a = sub.add_parser('acquire')
    a.add_argument('--who', default=os.environ.get('TEST_LOCK_WHO', 'unnamed'))
    a.add_argument('--mode', choices=['exclusive', 'shared'], default='exclusive')
    a.add_argument('--what', default='a Godot run')
    a.add_argument('--suites', default='', help='for a shared run: the suite names or patterns it runs, space-separated')
    a.add_argument('--wait', type=int, default=int(os.environ.get('TEST_LOCK_WAIT', '1800')))
    a.add_argument('--pid', type=int, default=0, help='the process that holds the lock (default: the caller)')
    r = sub.add_parser('release')
    r.add_argument('--who', default=os.environ.get('TEST_LOCK_WHO', 'unnamed'))
    r.add_argument('--result', default='done')
    r.add_argument('--pid', type=int, default=0)
    sub.add_parser('status')
    n = sub.add_parser('note')
    n.add_argument('--who', default=os.environ.get('TEST_LOCK_WHO', 'unnamed'))
    n.add_argument('text', nargs='+')
    c = sub.add_parser('recent')
    c.add_argument('suite', nargs='?', default='')
    args = parser.parse_args()
    return {'acquire': acquire, 'release': release, 'status': status, 'note': note, 'recent': recent}[args.command](args)


if __name__ == '__main__':
    sys.exit(main())
