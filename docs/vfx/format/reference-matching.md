# Matching a reference, and seeing many effects at once

Read this when the user gives you a screenshot of their game, a reference clip or a picture to match ("make it
fit my game", "make it hit like this"), and when you need to look at many effects or styles side by side.

| Tool | What it gives you | Needs |
|---|---|---|
| `scripts/read-picture.sh <picture>` | A reading of a still: its background and its accents, a color for each role, the pixel grid, outlines, edges, glow, colors per shape; a zoomed region; a draft house style | nothing (headless, about a second) |
| `scripts/read-clip.sh <clip>` | The clip's timing as numbers (JSON) and a strip of its frames, each marked | ffmpeg and ffprobe |
| `scripts/render.sh <spec> --reference <picture, clip or clip report>` | One sheet: the reference beside your effect at the same scale, both measured by the same code | a display; ffmpeg for a clip |
| `scripts/gallery.sh <folder> --styles ...` | Every spec in a folder under chosen styles: one sheet each, an overview PNG and an HTML index | a display |

## What is measured, what is guessed, what you judge

| | Measured from the picture | Guessed | Yours to judge by looking |
|---|---|---|---|
| Colors | the background (what effects are drawn over) apart from the accents (what effects should match), each with its share of the pixels and where it is | how a color maps to `core` when nothing glows | whether the ranking fits the effect asked for |
| Pixel art | the size of one art pixel, as a fraction of the frame's width, with a confidence | | on the zoom, whether the art pixels are square and that size, before you keep `pixelate` |
| Outlines | a dark line round the shapes: its color, its width, how many shapes have one | | lines lighter than what they surround |
| Edges | one `edge_hardness` number on the accents, the same in every tool | | |
| Glow | soft halos round small bright shapes, and how far they reach | how strong to make the effect's glow | |
| Colors per shape | how many colors a small shape uses | | |
| Timing | from a clip only: window, holds, `frame_step`, flashes, hit | `frame_step` from a still | |
| Shapes | nothing | | silhouettes: round or pointed, how many lobes, how thick |

## 1. Read a still

```sh
scripts/read-picture.sh refs/forest.png
scripts/read-picture.sh refs/forest.png --crop 180,190,90,70
scripts/read-picture.sh refs/forest.png --style vfx/styles/house.json
```

The second reads one region (the spirits, a weapon); the third also drafts a house style.

It prints a short summary you can quote to the user, the `MVFX_PICTURE` line, then the paths of the zoomed
region (`.maneki-vfx/pictures/<name>.zoom.png`, the region magnified with square pixels), the style if you
asked for one and, last, the report (`.maneki-vfx/pictures/<name>.picture.json`). A summary:

```
forest.png: 720x270
Background, what effects are drawn over: #89d14f lime (13%), #65bb43 green (11%), #cbe658 lime (9%).
Colors, by how much they stand out: #d8f2f8 pale cyan (1%, 30 shapes), #f6c2c9 pale pink (3%, 32 shapes), ...
Suggested roles: core #f6fdfc, primary #d8f2f8, secondary #f6c2c9, accent #ef9464, outline #2a3c28, ...
Pixel art: one art pixel is 1.99 pixels of this picture (1/362 of the frame's width), confidence 0.91.
Outlines: yes, #2a3c28 dark green, 1 art pixel wide, round 45% of the shapes.
Edges on the accents: hard, edge_hardness 0.94 (edges 1.41 pixels wide at a 640-pixel-wide frame).
Glow: soft halos round 17 of 40 small bright shapes, reaching about 6 art pixels.
```

How it reads, so you know when to doubt it:

- **Background and accents.** The colors are grouped, then split. A color that is large, flat and spread over
  the frame is background, with the colors of its family (the same hue, lighter or darker): effects are drawn
  over it, so it is never a suggested effect color. The rest are ranked by how far they are from the
  background, how saturated or light they are, and how often they repeat in small shapes, so an accent at 1%
  of the pixels can lead. Colors that glow rank higher. Colors that are only the blend of two others at an
  edge, and the outline's color, are left out of the ranking.
- **Roles.** `primary`, `secondary` and `accent` are the leading accents of different hues. `core` is the
  brightest color inside the shapes that glow (else the lightest leading accent). `outline` is the dark line's
  color, `background` the ground, `shadow` a darker color of the ground's family. Each comes with its share,
  where it was found, and why. The ranking does not know what the effect is for: a pickup on a spirit wants
  the spirit's color first even if a flower color ranks above it. Swap them.
- **The pixel grid** comes from how often clear color changes repeat along rows and columns, and how closely
  they fall on one grid. The confidence is the lower of the two, so a smooth gradient, the bands of a slow one
  and JPEG blocks read as no grid. It needs art pixels of at least about 2 screen pixels. A screenshot shrunk
  with smoothing still reads, and so does one enlarged with smoothing or by a fraction such as 2.5; a picture
  shrunk and then enlarged without smoothing shows its enlargement's pixels as the sharpest grid, and that is
  what it reads. Under a confidence of 0.5 it says none was found. Shapes that are all one size on a flat
  ground fit several grids at once (squares 16 pixels wide fit 4, 8 and 16), and read below 0.6.
- **Outlines** are dark lines darker than both sides. A line lighter than one side (a pale rim, a blue-gray
  line round a white spirit) is not found: look at the zoom. Nor is a line lighter than the ground, or a few
  darker seams inside bright shapes.
- **Edges** are measured only where an accent meets something else, as the width of the change at a frame
  640 pixels wide, so a region and the whole picture give the same number, and so does the sheet.
- **Glow** looks at the brightest small shapes and asks whether the light falls off softly round them.
- **A region** (`--crop x,y,w,h`, in the picture's pixels) is read against the whole picture's background and
  pixel grid, and ranked as the subject: use it for "the spirits" or "the sword". `--frame WxH` gives the game
  view's size when the picture is itself a crop of it.

It takes about half a second for a 720x270 screenshot and about a second for a 1920x1080 one on a laptop.

## 2. Draft a house style from it

`--style vfx/styles/house.json` writes a style you then edit. Next to every field is a note (a key starting
with `_`, or a `comment` in a pass) that says `measured:` or `guessed:` and where the number came from:

- `palette`: the five roles, `dark` being the outline's color (else the ground's shadow).
- `passes`: `pixelate` sized to one art pixel and `outline` with `pixels` the line's width (both in game
  pixels: one art pixel is 1/362 of the frame's width, so 2.65 game pixels in a game 960 pixels wide),
  measured; an alpha `dither` on the same grid, guessed. The draft adds `pixelate`, `dither` and `frame_step`
  12 only for a grid read at a confidence of 0.6 or more. Between 0.5 and 0.6 it leaves them out, and its
  `_pixel_grid` note gives the `pixelate` pass to add if the zoom shows square art pixels.
- `edge_hardness`, `glow` (off when nothing glows) and `rules.max_colors` (colors per shape, plus one), measured;
  `frame_step` (12 for pixel art), `blend` (mix, so a dark line shows), the glow role kept additive and
  `rules.max_softness`, guessed.
- `direction`: what to build and what looks wrong, in words. Shapes are not read: it says to compare them.

The conversion to game pixels uses the project's window size (`display/window/size/viewport_width`): run it in
the user's project. Then validate it (`scripts/validate.sh vfx/styles/house.json`), read its brief, set
`exaggeration` and the timing from a clip if there is one, and render two or three effects with it.

`addons/maneki_vfx/tools/extract_style.gd --image <png> --out <style.json>` writes the same draft headless
(several `--image` are read as one picture), and `--clip <report>` drafts it from a clip (below).

## 3. Read a clip

```sh
scripts/read-clip.sh refs/hit.mp4
```

It prints a summary and warnings, then the strip's path and, last, the report's path (by default
`.maneki-vfx/clips/<name>.clip.json` and `.strip.png`). Open the strip: one tile per frame from just before the
effect to just after it, each with its frame number and milliseconds from the hit, and a bar over it: red the
hit, white a flash, magenta an inverted frame, blue a new drawing, gray a held one.

The report (`maneki-clip/0`):

| Field | Means | Use it for |
|---|---|---|
| `fps` | the clip's own frame rate | |
| `window` | first and last frame the effect is on screen (`start_s`, `end_s`, `duration_s`) | the effect's `duration`, and how long the tail lasts |
| `holds` | how many frames each drawing stays, in order; `drawing_starts` the frames where one changes | the timing's rhythm: a long hold right after the hit is a hit-stop |
| `drawings_per_s`, `frame_step` | drawings a second, snapped to a common step (0 is smooth) | the style's `frame_step` |
| `flashes`, `inverted`, `flashes_ms` | full-screen flash and negative frames | `screen_flash` layers: how many frames, at what offset |
| `hit` | the frame times count from: the first flash (`from` says what set it) | where the hit goes on your timeline |
| `peak` | `brightest`, `brightest_not_flash`, `largest` (most screen covered), with `peak_ms` | when the effect is biggest after the hit |
| `motion.summary` | where the effect travels before its peak, and whether it grows or shrinks after | anticipation, projectiles, how it dissipates |
| `effect_box` | where the effect is at its largest, in the clip's pixels | how big it is against the frame |
| `warnings` | what the reader could not trust | read every one |

The reader is honest about what it cannot see:

- **No flash: the hit is unsolved.** Times count from the window's first frame, and a warning says so. Watch
  the strip, find the impact frame, and read again with `--hit <seconds>` (clip seconds, frame / fps).
- **A camera pan** (the frame's edges shift): the window, holds and frame_step are not reliable. Ask the user
  for a clip where the camera holds still, or `--crop` to a part the camera does not sweep.
- **A busy background** (gameplay moving behind the effect): `--crop x,y,w,h` around the effect, in the clip's
  pixels, and read again.
- **Several shots:** it reads the longest; `--shot <n>` reads another. A big flash or an effect that fills the
  screen is not taken for a cut.
- **The effect must enter and leave inside one shot.** A clip that starts mid-effect, or cuts before the tail
  ends, fails with an error saying so. Ask for a longer clip (`--start` and `--duration` trim a long one).
- **Every frame new at 24 or 30 fps:** smooth, or animated on ones; the clip cannot tell which. Ask, or judge
  by eye.

Turn the report into a style: `extract_style.gd --clip <report>` reads the colors from the clip's own frames
inside the effect's window (flashes left out, cropped to the effect, against the shot's first frame as the
background) with the picture reader, and takes `frame_step` from the holds (marked measured):

```sh
"$(scripts/godot.sh)" --headless --path . --script res://addons/maneki_vfx/tools/extract_style.gd -- --clip .maneki-vfx/clips/hit.clip.json --out vfx/styles/house.json
```

## 4. Put the reference beside your effect

```sh
scripts/render.sh vfx/pickup.vfx.json --reference refs/forest.png
scripts/render.sh vfx/pickup.vfx.json --reference refs/forest.png --reference-crop 180,190,90,70
scripts/render.sh vfx/hit.vfx.json --reference refs/hit.mp4
scripts/render.sh vfx/hit.vfx.json --reference .maneki-vfx/clips/hit.clip.json
scripts/render.sh vfx/hit.vfx.json --reference refs/hit.mp4 --reference-frames consecutive --cols 10
```

A clip report as the reference (the fourth line) keeps the `--crop`, `--hit` and `--shot` it was read with.

The sheet (default `.maneki-vfx/sheets/<name>.vs.<reference>.png`):

- **A still: three large tiles.** The whole still, with the region in yellow and the effect's full size in
  cyan; the region, magnified with square pixels; your effect's largest frame at the same scale, one game pixel
  the same size in both. The region is `--reference-crop`, else the area round the largest piece of the
  reference's leading color. Your effect is drawn at the game's own size (the project's window), over the
  reference's ground color; a 2D effect at camera zoom 1, a 3D one framed by its `preview.extent` (a
  screenshot does not hold the camera's distance). When the effect is bigger than the region, its tile shows
  its middle and a warning gives its size.
- **A clip:** row 1 is the reference's own frames; row 2 is your effect at the same milliseconds from its own
  hit. `spread` (the default) runs from the reference's first effect frame to its last, the hit always one of
  them; `consecutive` shows frames one after another from two before the hit, where one-frame beats live. Each
  row is cropped to where its own effect goes across the tiles shown, and your effect is drawn over the
  reference's background color. Every tile says its milliseconds and its frame (or its time), and marks HIT,
  flash, "before it starts", "after it ends". Both timing reports are printed under the rows, your effect's
  from the same reader run on its own frames at 60 fps with the shake off: compare `frame_step`, holds, flash
  timing, `on screen from ... to ... ms` and when each is largest. The effect's hit is its first full-screen
  flash, else its first `hit_stop`, else its first `shake`; with none (or no hit in the reference) both rows
  count from where each effect first shows, and the sheet says so.
- **Under the tiles, both measured by the picture reader:** the reference's accents and ground, your
  effect's colors, then a COMPARED block: pixel grid, outline, edge hardness, glow and colors, each on both
  sides. Your effect is measured on its own frames drawn over black and over white (so its color and alpha are
  known, and the sheet's backdrop never colors it); the reference on its region (a still) or on its frames
  inside the effect window against the shot's first frame (a clip). A number that cannot be measured on one
  side says so instead of being compared.

Pass the clip reader's options with a `reference-` prefix: `--reference-crop` (for a still, the region),
`--reference-hit`, `--reference-shot`, `--reference-start`, `--reference-duration`. The `MVFX_REPORT` line
gains `reference`: what was compared, the region and both crop boxes, every tile's milliseconds, both readings
(`palette`), and the effect's timing.

**Look at silhouettes first.** Put your eyes on the region and the effect tile before any number: is the shape
round or pointed, how many lobes, how thick its parts, how big against the game's own sprites? A five-petal
flower drawn as a star can match every color and still look wrong; no number on the sheet catches it. Then,
biggest difference first: timing (from the printed numbers), size against the frame, colors, edges, glow.
Change one thing, render the comparison again.

## What not to do with a reference

Do not cut the reference into a texture for your effect. A crop of a frame bakes in that game's background and
copies its art. Measure the reference (timing, palette, size, edges) and build the shapes from the node
vocabulary, or from the user's own textures ([user-assets.md](user-assets.md)). No tool here turns a reference
into a tiling texture, on purpose.

## 5. See many effects: the gallery

```sh
scripts/gallery.sh vfx --styles all
scripts/gallery.sh vfx --styles own,toon,styles/house.json
```

The first renders every effect in `vfx/`, as written and under every built-in style.

It renders one sheet per effect and style, one at a time, and writes `.maneki-vfx/gallery/index.html` (open it
in a browser; image paths are relative, so the folder can be moved) and `overview.png` (split into pages when
long): one row per effect, grouped by folder, one column per style, each cell the effect at its largest. Open
the overview to compare styles at a glance, then the full sheet of anything that looks wrong. Each effect's
warnings are listed in the HTML. A spec that fails shows as FAILED and the rest still render. A second run
reuses every sheet whose spec, style, assets and addon have not changed, so it takes seconds; `--force`
renders everything again (do that after you change a texture a style uses), `--only <text>` limits it to the
specs whose path contains the text. Sheets of specs that no longer exist are removed on the next run.

Pass sizes are in game pixels, so a sheet's small tiles show a pixel style's grid as fine as the game would at
that size. To judge a pixel style's grid, look at one frame at the game's size (`render.sh <spec> --frame 0.2
--size 960x540`) or at a still comparison sheet.
