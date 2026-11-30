#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
# Checks visual effect files against the addon's format and the framework's house rules (docs/vfx/VFX_STANDARDS.md).
# Headless and quick, under the run lock (shared). Exits 1 if any file has an error.
#   bash tools/vfx/validate.sh assets/vfx/courier/*.vfx.json
#   bash tools/vfx/validate.sh ../art/wip/vfx/ember_burst/ember_burst.vfx.json
here="$(pwd)"
cd "$(dirname "$0")/../.." || exit 2
[ $# -gt 0 ] || { sed -n '3,7p' "$0"; exit 2; }
to_godot() {
  local full; full="$(cd "$here" && realpath -m "$1")"
  case "$full" in "$(pwd)"/*) echo "res://${full#"$(pwd)"/}" ;; *) cygpath -m "$full" 2>/dev/null || echo "$full" ;; esac
}
effects=()
for effect in "$@"; do effects+=("$(to_godot "$effect")"); done
bash tools/godot_run.sh --shared --headless --path . -s res://tools/vfx/vfx_validate.gd -- "${effects[@]}" 2>&1 \
  | grep -E "^(ok|WARN|ERROR) |^vfx_validate|SCRIPT ERROR|Parse Error"
exit "${PIPESTATUS[0]}"
