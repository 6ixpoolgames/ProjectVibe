#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
# Measures what visual effects cost (first spawn; CPU and GPU per effect with many on screen), alone under the run lock.
# Opens a window: it measures real drawing.
#   bash tools/vfx/measure.sh assets/vfx/courier/*.vfx.json
#   VFX_MEASURE_COPIES=50 VFX_MEASURE_SECONDS=5 bash tools/vfx/measure.sh assets/vfx/courier/courier_shield.vfx.json
# Writes a table to the console and build/vfx_measure.json.
cd "$(dirname "$0")/../.." || exit 2
[ $# -gt 0 ] || { sed -n '3,7p' "$0"; exit 2; }
here="$OLDPWD"
to_godot() {
  local full; full="$(cd "$here" && realpath -m "$1")"
  case "$full" in "$(pwd)"/*) echo "res://${full#"$(pwd)"/}" ;; *) cygpath -m "$full" 2>/dev/null || echo "$full" ;; esac
}
effects=()
for effect in "$@"; do effects+=("$(to_godot "$effect")"); done
mkdir -p build
bash tools/godot_run.sh --path . --resolution "${VFX_MEASURE_SIZE:-1280x720}" res://tools/vfx/vfx_measure.tscn -- "${effects[@]}" \
  --copies "${VFX_MEASURE_COPIES:-20}" --seconds "${VFX_MEASURE_SECONDS:-3}" --out res://build/vfx_measure.json 2>&1 \
  | grep -E "^vfx_measure|^effect |^[a-z0-9_]+ +[0-9.]+ |SCRIPT ERROR|Parse Error"
exit "${PIPESTATUS[0]}"
