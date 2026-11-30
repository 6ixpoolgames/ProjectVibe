<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the effect format's reference, from maneki-vfx 0.2.0. History: docs/vfx/CHANGELOG.md. -->

# Effect format reference

These pages are maneki-vfx 0.2.0's own reference for the effect file format (MIT, by its authors), copied unchanged so the format can be looked up without the upstream repository. **The house rules in [VFX_STANDARDS.md](../VFX_STANDARDS.md) come first.** Where these pages disagree with them, the standards win.

| Page | What's in it |
|---|---|
| [catalog.md](catalog.md) | Every field, layer type, shader node and style, with its defaults. Look things up here. |
| [format.md](format.md) | How a spec is built: the timeline, curves, colours, node graphs, points, sustain. |
| [particles.md](particles.md) | Bursts: emission, motion, landing, bouncing, swirling. |
| [beams-lights-screens-decals.md](beams-lights-screens-decals.md) | Beams, lights, decals, flipbooks, soft edges. Screen layers need the VFX lead's sign-off. |
| [styles.md](styles.md) | The built-in styles and how a style changes an effect. |
| [polish-checklist.md](polish-checklist.md) | What makes an effect read well: timing, contrast, shape. |
| [models.md](models.md) | Effects that follow an animation: rigs, baked motion, anchors. |
| [user-assets.md](user-assets.md) | Your own textures, flipbooks and shaders. |
| [reference-matching.md](reference-matching.md) | Matching a reference clip or picture. |
| [artifacts.md](artifacts.md) | Visual faults and their fixes. |

**These pages name upstream commands. Use ours instead:**

| Upstream | Here |
|---|---|
| `scripts/validate.sh` | `bash tools/vfx/validate.sh <files>`: the addon's check plus the house rules, headless, a few seconds |
| `scripts/render.sh`, `movie.sh` | `bash tools/vfx/preview.sh <files>`: a GIF and a contact sheet per effect |
| `scripts/check.sh`, `install-addon.sh`, `migrate.sh` | Not used: the addon is already in the project (`addons/maneki_vfx/`) |
| `gallery.sh`, `read-clip.sh`, `read-picture.sh`, `tools/bake_motion.gd` | Not in the framework yet. Ask the VFX lead. |

Upstream also tells you to play hit stop, shake and screen flashes from effects. Here those are gameplay settings, so don't: see the standards.
