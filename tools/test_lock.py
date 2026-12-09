# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
"""Coordinates several people or Claude instances working on this project at once: the run lock and its queue, a logbook, messages,
who's active and what each worktree changes, claims on shared files, and the integration lock. docs/agents/WORKING_IN_PARALLEL.md
says how to work with it; tools/README.md has the detail.

  python tools/test_lock.py hello --doing "units content"      say you're here and what you're on (also a heartbeat)
  python tools/test_lock.py status                            locks, the queue, Godot running, claims, the latest logbook lines
  python tools/test_lock.py who                               who's active, what each worktree changes, files two of them change
  python tools/test_lock.py note [--to NAME] "text"           a message, for everyone or for one instance
        --need fyi | ask --by WHEN                           what it needs: FYI (no reply) or ASK <to> by <when>
  python tools/test_lock.py inbox                             what's new for you since you last looked
  python tools/test_lock.py claim PATH... --why "reason"      before editing a shared file; unclaim PATH... when committed
  python tools/test_lock.py check-commit [--strict]           what you've staged that someone claimed, or another worktree changes
  python tools/test_lock.py recent [SUITE]                    recent results, marked when they ran on the tree as it is now
  python tools/test_lock.py cancel [--all] [--reason "..."]    stops your runs (or, with --who, another's): running and queued
  python tools/test_lock.py cancelled --pid N                 exit 0 if the run with this process id was cancelled (the runner asks)
  python tools/test_lock.py stop-file                         where the list of cancelled runs is (for tools/godot_watch.py)
  python tools/test_lock.py alive --pid N                     exit 0 if that process is still running (the runner asks about its starter)
  python tools/test_lock.py acquire [--lock integrate] --mode exclusive|shared --what "..." [--suites "..."] [--wait S] [--pid N]
  python tools/test_lock.py release [--lock integrate] --result "..." [--pid N]
  python tools/test_lock.py run --lock integrate [--what "..."] -- COMMAND...
                                                              holds a lock exactly while COMMAND runs (merging into master)
Who you are comes from --who or TEST_LOCK_WHO.

The run lock (the default lock; run_tests.sh and godot_run.sh take it). Exclusive runs alone: what measures (measures, profiles,
stress runs), imports (they write Godot's .godot caches), and anything run with tools/godot_run.sh unless it says --shared (or with
TEST_EXCLUSIVE=1). Shared runs, every other test run (network and real-time suites included, the owner's call), may overlap each
other, but never two naming the same suite ("full" and "commit" overlap each other): some suites keep a fixed scratch folder in
user://. A headless Godot running with no holder (someone not using the lock)
counts as busy; a Godot editor only gets a warning. Rebuilding the C++ library needs no Godot running at all (a running Godot holds
the DLL): take the run lock exclusive for it. Waiting runs queue first come, first served; a shared run may start past waiting
shared runs, never past a waiting exclusive one, so an exclusive run isn't starved. A run whose process ended is dropped as stale.

Other locks (--lock NAME) are always exclusive and ignore Godot: --lock integrate is taken to merge a branch into master, with
`run`, which holds it while the merge runs. A lock belongs to a process and is dropped as stale when that process ends, so a bare
`acquire` must name a process that outlives the work (--pid): its default, the caller's parent, is under Git Bash a helper that
exits at once, which is why `acquire` then `git merge` as two commands held nothing.

State lives in the git common folder's test_runs/ (.git/test_runs here; never committed), shared by every worktree of the
repository: lock.json (and lock-NAME.json), queue.json, logbook.md, notes.md, reads.json, instances.json, claims.json.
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
GUARD = os.path.join(STATE, 'lock.guard')  # a directory: making one is atomic, so it guards every read-change-write below
QUEUE = os.path.join(STATE, 'queue.json')
LOGBOOK = os.path.join(STATE, 'logbook.md')
NOTES = os.path.join(STATE, 'notes.md')
READS = os.path.join(STATE, 'reads.json')
INSTANCES = os.path.join(STATE, 'instances.json')
CLAIMS = os.path.join(STATE, 'claims.json')
STOPS = os.path.join(STATE, 'stops.json')  # runner process id -> why it was cancelled; cleared as the run releases
FORGET_HOURS = 24  # "who" drops an instance not heard from for longer
RUN_LOCK = 'run'
POLL_SECONDS = 10
ACTIVE_MINUTES = 30  # an instance not heard from for longer shows as quiet in "who"


def lock_file(name):
    return os.path.join(STATE, 'lock.json' if name == RUN_LOCK else 'lock-%s.json' % name)


def now_text():
    return datetime.now().strftime('%Y-%m-%d %H:%M:%S')


def seconds_since(text):
    try:
        return time.time() - time.mktime(time.strptime(text, '%Y-%m-%d %H:%M:%S'))
    except (ValueError, TypeError):
        return 1e9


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


def git(*args, cwd=ROOT):
    try:
        return subprocess.run(['git'] + list(args), cwd=cwd, capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        return ''


def tree_fingerprint():
    """The commit and a hash of every uncommitted change: two runs with the same fingerprint ran on the same files."""
    try:
        head = git('rev-parse', '--short', 'HEAD').strip()
        diff = subprocess.run(['git', 'diff', 'HEAD'], cwd=ROOT, capture_output=True).stdout
        untracked = subprocess.run(['git', 'ls-files', '--others', '--exclude-standard'], cwd=ROOT, capture_output=True).stdout
        return '%s+%s' % (head, hashlib.sha1(diff + b'\0' + untracked).hexdigest()[:8])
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
                    try:
                        os.rmdir(GUARD)
                    except OSError:
                        pass
                    continue
                time.sleep(0.1)

    def __exit__(self, *args):
        os.rmdir(GUARD)


def read_json(path, empty):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return empty


def write_json(path, value):
    os.makedirs(STATE, exist_ok=True)
    temporary = path + '.new'
    with open(temporary, 'w', encoding='utf-8') as f:
        json.dump(value, f, indent=1)
    os.replace(temporary, path)  # all at once, so nobody reads half a file


def log(line):
    os.makedirs(STATE, exist_ok=True)
    new = not os.path.exists(LOGBOOK)
    with open(LOGBOOK, 'a', encoding='utf-8') as f:
        if new:
            f.write('# Test run logbook\n\nWritten by tools/test_lock.py: one line as each run starts and ends, newest last.\n\n')
        f.write(line + '\n')


def seen(who, doing=None):
    """Notes that this instance is active (and what it's on, when it says), and which worktree it's in."""
    if not who or who == 'unnamed':
        return
    instances = read_json(INSTANCES, {})
    entry = instances.get(who, {})
    entry['last_seen'] = now_text()
    entry['worktree'] = ROOT
    if doing is not None:
        entry['doing'] = doing
    instances[who] = entry
    write_json(INSTANCES, instances)


# --- Locks and the queue ---


def live_holders(name):
    """The lock's holders whose process is still running; dead ones are dropped and logged."""
    holders = read_json(lock_file(name), [])
    alive = [h for h in holders if pid_alive(int(h.get('pid', 0)))]
    for gone in holders:
        if gone not in alive:
            log('%s  %-12s  stale    %s (its process ended without releasing)' % (now_text(), gone.get('who', '?'), gone.get('what', '')))
    if len(alive) != len(holders):
        write_json(lock_file(name), alive)
    return alive


def live_queue():
    queue = read_json(QUEUE, [])
    alive = [q for q in queue if pid_alive(int(q.get('pid', 0)))]
    if len(alive) != len(queue):
        write_json(QUEUE, alive)
    return alive


def overlap(a, b):
    """Suite names both runs name, with "full" and "commit" counting as one, since each runs most suites."""
    whole = {'full', 'commit'}
    a = {'full' if s in whole else s for s in a.split()}
    b = {'full' if s in whole else s for s in b.split()}
    return a & b


def blocked_by(name, mode, suites, holders, godots):
    if name != RUN_LOCK:
        return 'held by %s (%s)' % (holders[0]['who'], holders[0]['what']) if holders else ''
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
    if not args.pid and args.lock != RUN_LOCK:
        print('test_lock: note: a bare acquire of --lock %s is held by the calling shell\'s helper process, which under Git Bash '
              'exits at once, so the lock goes stale. Use: test_lock.py run --lock %s -- COMMAND' % (args.lock, args.lock))
    pid = args.pid or os.getppid()
    name = args.lock
    mode = args.mode if name == RUN_LOCK else 'exclusive'
    ticket = '%d-%s' % (pid, time.time())
    with Guard():
        queue = live_queue()
        queue.append({'ticket': ticket, 'who': args.who, 'pid': pid, 'lock': name, 'mode': mode, 'what': args.what,
                      'suites': args.suites, 'since': now_text()})
        write_json(QUEUE, queue)
        seen(args.who)
    show_unread(args.who)
    deadline = time.time() + args.wait
    said = ''
    while True:
        godots = godot_processes() if name == RUN_LOCK else []
        with Guard():
            queue = live_queue()
            holders = live_holders(name)
            mine = [i for i, q in enumerate(queue) if q['ticket'] == ticket]
            # Without its own entry (dropped as stale while it slept), everyone waiting counts as ahead of it.
            ahead = queue[:mine[0]] if mine else queue
            ahead = [q for q in ahead if q['lock'] == name]
            why = blocked_by(name, mode, args.suites, holders, godots)
            # First come, first served: nobody starts past a waiting exclusive run, and an exclusive run waits its turn.
            if not why and ahead and (mode == 'exclusive' or any(q['mode'] == 'exclusive' for q in ahead)):
                why = 'queued behind %s (%s)' % (ahead[0]['who'], ahead[0]['what'])
            if not why:
                holders.append({'who': args.who, 'pid': pid, 'mode': mode, 'what': args.what, 'suites': args.suites,
                                'since': now_text(), 'tree': tree_fingerprint()})
                write_json(lock_file(name), holders)
                write_json(QUEUE, [q for q in queue if q['ticket'] != ticket])
                label = mode if name == RUN_LOCK else name
                log('%s  %-12s  start    %-9s  %s  [tree %s]' % (now_text(), args.who, label, args.what, holders[-1]['tree']))
                break
            if time.time() >= deadline:
                write_json(QUEUE, [q for q in queue if q['ticket'] != ticket])
                print('test_lock: busy: %s. Gave up after %d s.' % (why, args.wait))
                return 3
        if why != said:
            print('test_lock: waiting: %s' % why, flush=True)
            said = why
        time.sleep(POLL_SECONDS)
    if name == RUN_LOCK and any(not headless for _, headless in godots):
        print('test_lock: note: a Godot editor or game is open; timings may be off, and project.godot must not be edited.')
    return 0


def run_holding(args):
    """Holds a lock exactly while a command runs: taken under this process's own id (so it lasts as long as the command, and goes
    stale if this process is killed), released with the command's exit code however it ends."""
    command = list(args.command_line)
    if command and command[0] == '--':
        command = command[1:]
    if not command:
        print('test_lock: run: name the command after --, e.g. run --lock integrate -- git -C <main checkout> merge --ff-only work/x')
        return 2
    args.pid = os.getpid()
    args.suites = ''
    if not args.what:
        args.what = ' '.join(command)
    code = acquire(args)
    if code != 0:
        return code
    result = 1
    try:
        result = subprocess.run(command).returncode
    except OSError as error:
        print('test_lock: run: could not start %s: %s' % (command[0], error))
        result = 127
    finally:
        args.result = 'exit %d' % result
        release(args)
    return result


def release(args):
    pid = args.pid or os.getppid()
    name = args.lock
    with Guard():
        holders = read_json(lock_file(name), [])
        mine = [h for h in holders if h['who'] == args.who and int(h['pid']) == pid]
        if not mine:
            return 0
        held = mine[0]
        holders.remove(held)
        write_json(lock_file(name), holders)
        label = held['mode'] if name == RUN_LOCK else name
        log('%s  %-12s  end      %-9s  %s: %s (%d s)  [tree %s]' % (now_text(), args.who, label, held['what'], args.result,
                                                                    int(seconds_since(held['since'])), held['tree']))
        stops = read_json(STOPS, {})
        if str(pid) in stops:
            stops.pop(str(pid))
            write_json(STOPS, stops)
        seen(args.who)
    return 0


def cancel(args):
    """Asks runs to stop: the holder's runner stops before its next suite and its watcher within a second; queued ones leave the queue."""
    with Guard():
        holders = live_holders(RUN_LOCK)
        queue = live_queue()
        targets = [h for h in holders if args.all or h['who'] == args.who]
        queued = [q for q in queue if args.all or q['who'] == args.who]
        if not targets and not queued:
            print('Nothing to cancel%s.' % ('' if args.all else ' for %s' % args.who))
            return 0
        stops = read_json(STOPS, {})
        for h in targets:
            stops[str(h['pid'])] = args.reason
            log('%s  %-12s  cancel   %s: %s' % (now_text(), h['who'], h['what'], args.reason))
            print('cancelling %s: %s' % (h['who'], h['what']))
        write_json(STOPS, stops)
        if queued:
            write_json(QUEUE, [q for q in queue if q not in queued])
            for q in queued:
                print('dropped from the queue: %s: %s' % (q['who'], q['what']))
    return 0


def cancelled_check(args):
    return 0 if str(args.pid) in read_json(STOPS, {}) else 1


def alive_check(args):
    return 0 if pid_alive(args.pid) else 1


def stop_file(_args):
    print(STOPS)
    return 0


# --- Messages ---


def read_notes():
    """Every note as (line number, time, who, to or '', text). Lines are 'time  who  [@to  ]text'."""
    notes = []
    if not os.path.exists(NOTES):
        return notes
    for number, line in enumerate(open(NOTES, encoding='utf-8')):
        line = line.rstrip('\n')
        if len(line) < 21 or not line[:4].isdigit():
            continue
        stamp, rest = line[:19], line[19:].strip()
        who, _, text = rest.partition('  ')
        text = text.strip()
        to = ''
        if text.startswith('@'):
            to, _, text = text[1:].partition('  ')
        notes.append((number, stamp, who.strip(), to.strip(), text.strip()))
    return notes


def unread_for(who):
    marker = int(read_json(READS, {}).get(who, -1))
    return [n for n in read_notes() if n[0] > marker and n[2] != who and n[3] in ('', who)]


def show_unread(who):
    unread = unread_for(who)
    if unread:
        print('test_lock: %d unread message(s) for %s (python tools/test_lock.py inbox to mark them read):' % (len(unread), who))
        for n in unread[-5:]:
            print('  %s  %s%s: %s' % (n[1], n[2], ' to you' if n[3] else '', n[4]))


NEED_TAGS = ('FYI', 'ASK ', 'DECISION')


def note(args):
    os.makedirs(STATE, exist_ok=True)
    text = ' '.join(args.text).replace('\n', ' ')
    # Every message says what it needs (WORKING_IN_PARALLEL.md, "Talking to each other"). An owner decision never goes on the
    # board: it goes on the department's card, where the dashboard's decisions inbox gathers them.
    if args.need == 'decision' or text.startswith('DECISION'):
        print("Owner decisions go on your department card's review list, not the board (WORKING_IN_PARALLEL.md).",
              file=sys.stderr)
        return 2
    if args.need == 'ask':
        if not args.to or not args.by:
            print('--need ask takes --to WHO and --by WHEN.', file=sys.stderr)
            return 2
        text = 'ASK %s by %s: %s' % (args.to, args.by, text)
    elif args.need == 'fyi':
        text = 'FYI: ' + text
    elif not text.startswith(NEED_TAGS):
        print('Note: say what it needs (--need fyi, or --need ask --by WHEN).', file=sys.stderr)
    with Guard():
        with open(NOTES, 'a', encoding='utf-8') as f:
            f.write('%s  %-12s  %s%s\n' % (now_text(), args.who, ('@%s  ' % args.to) if args.to else '', text))
        seen(args.who)
    return 0


def inbox(args):
    unread = unread_for(args.who)
    if not unread:
        print('Nothing new for %s.' % args.who)
    for n in unread:
        print('%s  %s%s: %s' % (n[1], n[2], ' (to you)' if n[3] else '', n[4]))
    notes = read_notes()
    if notes:
        with Guard():
            reads = read_json(READS, {})
            reads[args.who] = notes[-1][0]
            write_json(READS, reads)
            seen(args.who)
    return 0


# --- Who's here, and what they change ---


def worktrees():
    """Every worktree as (path, branch)."""
    found = []
    path = branch = None
    for line in git('worktree', 'list', '--porcelain').splitlines() + ['']:
        if line.startswith('worktree '):
            path = os.path.normpath(line[len('worktree '):])
        elif line.startswith('branch '):
            branch = line[len('branch '):].replace('refs/heads/', '')
        elif not line and path:
            found.append((path, branch or '(detached)'))
            path = branch = None
    return found


def submodule_paths():
    found = set()
    for line in git('config', '--file', '.gitmodules', '--get-regexp', 'path').splitlines():
        parts = line.split(' ', 1)
        if len(parts) == 2:
            found.add(parts[1].strip())
    return found


def changed_files(path, branch):
    """What a worktree changes: committed on its branch since master, and uncommitted. Leaves out submodules (their own local state)
    and untracked files nobody made (.uid files an import writes, Godot's ~ copies of a library): they aren't anyone's edit."""
    files = set()
    if branch not in ('master', '(detached)'):
        files.update(f for f in git('diff', '--name-only', 'master...HEAD', cwd=path).splitlines() if f)
    for line in git('-c', 'diff.ignoreSubmodules=all', 'status', '--porcelain', '--ignore-submodules=all', cwd=path).splitlines():
        if len(line) <= 3:
            continue
        name = line[3:].strip().strip('"').split(' -> ')[-1]
        # Untracked files nobody made: .uid files an import writes for new scripts, and Godot's ~ copies of a loaded library.
        if line.startswith('??') and (name.endswith('.uid') or os.path.basename(name).startswith('~')):
            continue
        files.add(name)
    skip = submodule_paths()
    return {f for f in files if f.rstrip('/') not in skip}


def owner_of_worktree(path, instances):
    names = [who for who, e in instances.items() if os.path.normpath(e.get('worktree', '')) == path]
    return ', '.join(sorted(names)) or '?'


def changes_by_worktree():
    instances = read_json(INSTANCES, {})
    return [(path, branch, owner_of_worktree(path, instances), changed_files(path, branch)) for path, branch in worktrees()]


def overlaps(changes):
    """Files changed in more than one worktree: {file: [owners]}."""
    by_file = {}
    for _, _, owner, files in changes:
        for f in files:
            by_file.setdefault(f, []).append(owner)
    return {f: owners for f, owners in by_file.items() if len(owners) > 1}


def hello(args):
    with Guard():
        seen(args.who, args.doing)
    show_unread(args.who)
    return 0


def forget_quiet(instances):
    """Drops instances not heard from for FORGET_HOURS (old names, finished sessions)."""
    kept = {name: e for name, e in instances.items() if seconds_since(e.get('last_seen')) <= FORGET_HOURS * 3600}
    if len(kept) != len(instances):
        with Guard():
            write_json(INSTANCES, kept)
    return kept


def who(_args):
    instances = forget_quiet(read_json(INSTANCES, {}))
    print('Instances:' if instances else 'No instance has said hello yet.')
    for name, e in sorted(instances.items()):
        quiet = seconds_since(e.get('last_seen')) > ACTIVE_MINUTES * 60
        print('  %-12s  %s, last seen %s%s, in %s' % (name, e.get('doing', '?'), e.get('last_seen', '?'), ' (quiet)' if quiet else '',
                                                    e.get('worktree', '?')))
    changes = changes_by_worktree()
    print('Worktrees:')
    for path, branch, owner, files in changes:
        print('  %s  [%s]  %s: %d file(s) changed' % (path, branch, owner, len(files)))
    shared = overlaps(changes)
    if shared:
        print('Changed in more than one worktree (a merge conflict coming; talk first):')
        for f, owners in sorted(shared.items()):
            print('  %s  (%s)' % (f, ', '.join(owners)))
    return 0


# --- Claims ---


def claimed_by_others(path, me, claims):
    path = path.replace('\\', '/')
    return [c for c in claims if c['who'] != me and (path == c['path'] or path.startswith(c['path'].rstrip('/') + '/'))]


def claim(args):
    with Guard():
        claims = read_json(CLAIMS, [])
        for path in args.paths:
            path = path.replace('\\', '/')
            taken = claimed_by_others(path, args.who, claims)
            if taken:
                print('%s is claimed by %s (%s): ask them first.' % (path, taken[0]['who'], taken[0]['why']))
                continue
            claims = [c for c in claims if not (c['who'] == args.who and c['path'] == path)]
            claims.append({'who': args.who, 'path': path, 'why': args.why, 'since': now_text()})
            print('claimed %s' % path)
        write_json(CLAIMS, claims)
        seen(args.who)
    return 0


def unclaim(args):
    with Guard():
        paths = {p.replace('\\', '/') for p in args.paths}
        claims = [c for c in read_json(CLAIMS, []) if not (c['who'] == args.who and (c['path'] in paths or not paths))]
        write_json(CLAIMS, claims)
        seen(args.who)
    return 0


def check_commit(args):
    staged = [f for f in git('diff', '--cached', '--name-only').splitlines() if f]
    claims = read_json(CLAIMS, [])
    here = os.path.normpath(ROOT)
    others = [c for c in changes_by_worktree() if c[0] != here]
    warnings = []
    for f in staged:
        for c in claimed_by_others(f, args.who, claims):
            warnings.append('%s is claimed by %s (%s)' % (f, c['who'], c['why']))
        for path, branch, owner, files in others:
            if f in files:
                warnings.append('%s is also changed in %s (%s, %s)' % (f, path, owner, branch))
    for w in warnings:
        print('WARNING: ' + w)
    if not warnings:
        print('%d staged file(s): none claimed by others or changed in another worktree.' % len(staged))
    return 1 if warnings and args.strict else 0


# --- Reading ---


def status(_args):
    names = sorted(['run'] + [f[5:-5] for f in os.listdir(STATE) if f.startswith('lock-') and f.endswith('.json')]) if os.path.isdir(STATE) else ['run']
    with Guard():
        locks = {name: live_holders(name) for name in names}
        queue = live_queue()
    for name, holders in locks.items():
        label = 'the run lock' if name == RUN_LOCK else 'the %s lock' % name
        if holders:
            print('Holding %s:' % label)
            for h in holders:
                print('  %s  %s  since %s: %s' % (h['who'], h['mode'], h['since'], h['what']))
        elif name == RUN_LOCK:
            print('Nobody holds the run lock.')
    if queue:
        print('Waiting, in order:')
        for q in queue:
            print('  %s  %s  %s since %s: %s' % (q['who'], q['lock'], q['mode'], q['since'], q['what']))
    godots = godot_processes()
    if godots:
        print('Godot running: ' + ', '.join('%d (%s)' % (pid, 'headless' if headless else 'editor or game') for pid, headless in godots))
    claims = read_json(CLAIMS, [])
    if claims:
        print('Claims:')
        for c in claims:
            print('  %s  %s since %s: %s' % (c['path'], c['who'], c['since'], c['why']))
    if os.path.exists(LOGBOOK):
        lines = [l.rstrip() for l in open(LOGBOOK, encoding='utf-8') if l[:4].isdigit()]
        print('Logbook, newest last:')
        for line in lines[-8:]:
            print('  ' + line)
    notes = read_notes()
    if notes:
        print('Latest notes (inbox for what\'s new for you):')
        for n in notes[-5:]:
            print('  %s  %s%s: %s' % (n[1], n[2], (' to ' + n[3]) if n[3] else '', n[4]))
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
    me = os.environ.get('TEST_LOCK_WHO', 'unnamed')

    def command(name, **kwargs):
        p = sub.add_parser(name, **kwargs)
        p.add_argument('--who', default=me)
        return p

    a = command('acquire')
    a.add_argument('--lock', default=RUN_LOCK)
    a.add_argument('--mode', choices=['exclusive', 'shared'], default='exclusive')
    a.add_argument('--what', default='a Godot run')
    a.add_argument('--suites', default='', help='for a shared run: the suite names or patterns it runs, space-separated')
    a.add_argument('--wait', type=int, default=int(os.environ.get('TEST_LOCK_WAIT', '1800')))
    a.add_argument('--pid', type=int, default=0, help='the process that holds the lock (default: the caller)')
    r = command('release')
    r.add_argument('--lock', default=RUN_LOCK)
    r.add_argument('--result', default='done')
    r.add_argument('--pid', type=int, default=0)
    w = command('run', help='hold a lock while a command runs')
    w.add_argument('--lock', default=RUN_LOCK)
    w.add_argument('--mode', choices=['exclusive', 'shared'], default='exclusive')
    w.add_argument('--what', default='')
    w.add_argument('--wait', type=int, default=int(os.environ.get('TEST_LOCK_WAIT', '1800')))
    w.add_argument('command_line', nargs=argparse.REMAINDER)
    command('status')
    command('who')
    h = command('hello')
    h.add_argument('--doing', default=None)
    n = command('note')
    n.add_argument('--to', default='')
    n.add_argument('--need', choices=('fyi', 'ask', 'decision'), default=None)
    n.add_argument('--by', default='')
    n.add_argument('text', nargs='+')
    command('inbox')
    c = command('claim')
    c.add_argument('paths', nargs='+')
    c.add_argument('--why', default='')
    u = command('unclaim')
    u.add_argument('paths', nargs='*')
    k = command('check-commit')
    k.add_argument('--strict', action='store_true')
    x = command('cancel')
    x.add_argument('--all', action='store_true')
    x.add_argument('--reason', default='cancelled')
    y = command('cancelled')
    y.add_argument('--pid', type=int, required=True)
    command('stop-file')
    v = command('alive')
    v.add_argument('--pid', type=int, required=True)
    e = command('recent')
    e.add_argument('suite', nargs='?', default='')
    args = parser.parse_args()
    return {'acquire': acquire, 'release': release, 'run': run_holding, 'status': status, 'who': who, 'hello': hello, 'note': note, 'inbox': inbox,
            'claim': claim, 'unclaim': unclaim, 'check-commit': check_commit, 'recent': recent, 'cancel': cancel,
            'cancelled': cancelled_check, 'stop-file': stop_file, 'alive': alive_check}[args.command](args)


if __name__ == '__main__':
    sys.exit(main())
