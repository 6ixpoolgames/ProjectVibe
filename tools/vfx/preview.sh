#!/usr/bin/env bash
# Written by Claude (claude-opus-5-5), 2026-12-01. History: tools/vfx/CHANGELOG.md.
# Renders visual effects to GIFs and contact sheets in one Godot run, under the run lock (shared: it can run beside tests).
# Opens a small window for the run: rendering needs a GPU, so it can't be headless.
#   bash tools/vfx/preview.sh assets/vfx/courier/courier_shield.vfx.json [more effects...]
#   bash tools/vfx/preview.sh assets/vfx/courier/*.vfx.json
#   bash tools/vfx/preview.sh --compare assets/vfx/courier/courier_shield.vfx.json   # also <name>_compare.gif: last preview | this one
#   VFX_PREVIEW_OUT=../art/wip/vfx/ember_burst/renders bash tools/vfx/preview.sh ../art/wip/vfx/ember_burst/ember_burst.vfx.json
# Effect paths and VFX_PREVIEW_OUT may be anywhere (relative to where you run it). VFX_PREVIEW_SIZE (480x360), VFX_PREVIEW_FPS (25), VFX_PREVIEW_FRAME_RATE (12, the game's effect rate; 0 smooth),
# VFX_PREVIEW_STILLS="0.1,0.2,0.5" (also <name>_stills.png: full-size frames at those seconds).
# Output: <out>/<name>.gif and <out>/<name>_sheet.png (default out: build/vfx_previews). Same seed every run.
here="$(pwd)"
cd "$(dirname "$0")/../.." || exit 2
[ $# -gt 0 ] || { sed -n '3,10p' "$0"; exit 2; }
compare=""
if [ "$1" = "--compare" ]; then compare="--compare"; shift; fi
# Godot wants Windows paths for files outside the project (drafts in art/wip/vfx/, say); inside it, res:// paths.
to_godot() {
  local full; full="$(cd "$here" && realpath -m "$1")"
  case "$full" in "$(pwd)"/*) echo "res://${full#"$(pwd)"/}" ;; *) cygpath -m "$full" 2>/dev/null || echo "$full" ;; esac
}
out="${VFX_PREVIEW_OUT:-build/vfx_previews}"
size="${VFX_PREVIEW_SIZE:-480x360}"
fps="${VFX_PREVIEW_FPS:-25}"
out_full="$(cd "$here" && mkdir -p "$out" && cd "$out" && pwd)"
[ "$out" = "build/vfx_previews" ] && out_full="$(mkdir -p build/vfx_previews && cd build/vfx_previews && pwd)"
# Only this batch's raw frames go: the folder may be shared, or anywhere VFX_PREVIEW_OUT points.
for effect in "$@"; do rm -f "$out_full/$(basename "$effect" .vfx.json).rgb"; done
effects=()
for effect in "$@"; do effects+=("$(to_godot "$effect")"); done
bash tools/godot_run.sh --shared --path . --resolution "$size" --fixed-fps "$fps"   res://tools/vfx/vfx_preview.tscn -- "${effects[@]}" --out "$(to_godot "$out_full")" --fps "$fps" --frame-rate "${VFX_PREVIEW_FRAME_RATE:-12}"
code=$?
stills=()
[ -n "$VFX_PREVIEW_STILLS" ] && stills=(--stills "$VFX_PREVIEW_STILLS")
python tools/vfx/make_previews.py "$out_full" $compare "${stills[@]}" || code=1
echo "preview: $out_full"
exit $code
