# Written by Claude (claude-opus-5-5), 2026-11-30. History: tools/README.md.
"""Says whether this checkout's Godot class cache is out of date: a script declares a class_name the cache doesn't list (or lists at
another path), or the cache lists one no script declares any more.

Godot finds a script's class by name through .godot/global_script_class_cache.cfg, which only an import (or the editor) writes. A
worktree rebased onto someone else's new classes, with no import since, can't load scripts that use them: their scenes fail to
parse and, as test scenes, never quit. tools/run_tests.sh and tools/godot_run.sh ask this first, and import when it's stale.

  python tools/check_import.py            prints what's out of date (one line each) and exits 1, or exits 0 when it's current
"""
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
CACHE = os.path.join(ROOT, '.godot', 'global_script_class_cache.cfg')
SKIP = {'.godot', '.git', 'build', 'native', 'bin', 'addons_disabled'}
DECLARED = re.compile(r'^\s*class_name\s+([A-Za-z_][A-Za-z0-9_]*)', re.MULTILINE)
LISTED = re.compile(r'"class":\s*&"([^"]+)"[^}]*?"path":\s*"res://([^"]+)"', re.DOTALL)


def declared_classes():
    found = {}
    for folder, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in SKIP and not d.startswith('.')]
        for name in files:
            if not name.endswith('.gd'):
                continue
            path = os.path.join(folder, name)
            try:
                text = open(path, encoding='utf-8', errors='replace').read()
            except OSError:
                continue
            m = DECLARED.search(text)
            if m:
                found[m.group(1)] = os.path.relpath(path, ROOT).replace('\\', '/')
    return found


def listed_classes():
    if not os.path.exists(CACHE):
        return None
    text = open(CACHE, encoding='utf-8', errors='replace').read()
    return {m.group(1): m.group(2) for m in LISTED.finditer(text)}


def problems():
    listed = listed_classes()
    if listed is None:
        return ['no class cache (.godot/global_script_class_cache.cfg): never imported']
    out = []
    declared = declared_classes()
    for name, path in sorted(declared.items()):
        if name not in listed:
            out.append('%s (%s) is not in the class cache' % (name, path))
        elif listed[name] != path:
            out.append('%s moved: %s, the cache says %s' % (name, path, listed[name]))
    for name, path in sorted(listed.items()):
        if name not in declared and os.path.exists(os.path.join(ROOT, path)) is False:
            out.append('%s is in the class cache, but %s is gone' % (name, path))
    return out


if __name__ == '__main__':
    found = problems()
    for line in found:
        print(line)
    sys.exit(1 if found else 0)
