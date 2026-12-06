<!-- Written by Claude (claude-opus-5-5), 2026-12-06: the rendering setup, cel lighting model and graphics presets, for the owner's review. -->

# Rendering proposal: setup, cel shading, graphics presets

**Status:** agreed by the owner, 2026-12-06, with the answers in section 8. Not built yet; steps in section 7.

**Agreed so far (the owner, 2026-12-06):**
- Forward+ is the renderer (merged).
- One lighting model serves characters and environment alike.
- One graphics setting holds the presets.
- Cel shading comes first. The painterly experiment is shelved on `work/vfx-painterly`; a painted feel will come later from
  hand-painted textures.

## 1. Today

- **Renderer:** Forward+, with Godot's default environment. Two Mobile-only settings are left in `project.godot`.
- **Materials:** characters, props and terrain use standard (PBR) materials. There is no shared lighting model.
- **Faces:** the shader face (`assets/shaders/face/`, art-face's) is already cel-shaded. It splits light and shadow with a face
  shadow map and multiplies its layers by "the scene's shadow tint", which nothing else provides yet.
- **Outlines:** an inverted hull on the face, with vertex colour thinning it. The body and clothes are outlined the same way.
- **Effects:** VFX's shaders, and `VfxQuality` presets for effects only.

## 2. Rendering setup

One environment and light rig that every scene starts from, as resources a designer can edit.

| Setting | Proposal | Why |
|---|---|---|
| Tonemapping | **Linear**, with exposure and a white point, plus glow | Ramp and shadow colours are picked by eye; filmic curves (AgX, ACES) shift them. A colour grade (a lookup table) can come later as the one place to adjust mood |
| Ambient light | A flat colour, low | Cel shadows get their colour from the shadow tint, not from sky light bouncing into them |
| Global illumination, screen-space AO and reflections | **Off** by default; AO stays as a High/Ultra option | They darken and muddy flat-shaded areas; cel games mostly skip them |
| Sun shadows | 4 cascades, crisp (low soft-shadow filter) | The ramp makes the edge soft or hard; a blurred shadow map fights it |
| Anti-aliasing | **MSAA** (4x at Ultra) plus FXAA; no TAA | Outlines and ramp edges are thin, high-contrast lines. TAA smears them and ghosts effects drawn "on twos" |
| Fog and sky | Depth fog toward the horizon colour; a gradient sky | Gives distance without detail and grounds the flat colours |

These live in a `RenderingRig` scene (a `WorldEnvironment` and the sun) that samples and levels instance. The two leftover Mobile
settings get removed.

## 3. The cel lighting model

One shader include, `assets/shaders/cel/cel_lighting.gdshaderinc`, giving `light()` to every surface: characters, clothes, props
and terrain. It follows the method the gacha games share (Guilty Gear Xrd's GDC 2015 talk; Genshin and Honkai Star Rail as
recreated by the community).

| Part | What it does | Default when not supplied |
|---|---|---|
| **Ramp texture** | Light amount looked up in a painted gradient: one row per material kind (skin, cloth, metal, hair), giving band count, edge softness and shadow colour | A built-in two-band ramp with the global shadow tint |
| **Shadow tint** | Shadows are tinted, not darkened, so what's in shadow keeps its colour | A global shader uniform, shared with the shader face so faces and bodies match |
| **Control texture** (optional) | R: specular mask; G: painted shadow (folds always in shadow); B: which ramp row; A: inner lines | Neutral: no specular, no painted shadow, row 0, no lines |
| **Face shadow map** | Already in the shader face; nothing changes there | |
| **Rim light** | A thin light edge facing away from the camera. A Fresnel rim to start; a depth-based screen-space rim can replace it later | On, subtle |
| **Specular** | A hard-edged highlight; anisotropic "angel ring" highlights for hair later | Off unless the control texture has a mask |
| **Other lights** | Lamps and torches add flat-banded light without the shadow tint, as the face already does, so a torch never draws a second shadow line | |

**Global values** (project shader globals, so one change reaches every material):
- shadow tint;
- rim colour and strength;
- a light-direction override for cutscenes.

**Per-character values** go in instance uniforms, so thousands of pawns still share one material and batch.

**Smoothed normals:** the outline and shading need normals without hard-edge seams. These are baked into vertex colour or UV2 at
export (an art pipeline step in Blender) and are optional: without them, the mesh's own normals are used.

## 4. Outlines

- **Method:** keep the inverted hull, as on the face, for bodies, clothes and props.
- **Width:** in screen pixels, so lines don't thin with distance; vertex colour narrows them where needed.
- **Distance cutoff:** past a distance set by the preset, the hull isn't drawn at all. At 1000 pawns, a second draw of every
  character costs the most.
- **Later:** a post-process outline from depth and normals for terrain and large props, if hull lines there look wrong.

## 5. Graphics presets

One `GraphicsQuality` resource with **Low, Medium, High and Ultra** presets, grown from `VfxQuality`, which becomes its effects
section. A GameMode module applies it at start and when it changes, and the settings menu (UI's) calls it.

| Setting | Low | Medium | High | Ultra |
|---|---|---|---|---|
| Render scale | 0.75 | 1.0 | 1.0 | 1.0 |
| MSAA | off (FXAA only) | 2x | 4x | 4x |
| Sun shadow map / cascades | 2048 / 2 | 2048 / 4 | 4096 / 4 | 4096 / 4 |
| Shadow distance | 40 m | 60 m | 90 m | 120 m |
| Lamp shadows | off | off | on | on |
| Outline distance | 15 m | 30 m | 60 m | no limit |
| Ambient occlusion | off | off | off | on |
| Effects | VfxQuality low | medium | high | ultra |

These numbers are starting points to measure against, not settled values. Each preset gets measured on the mass battle, as the
effects presets were.

## 6. Who owns what

| Area | Owner |
|---|---|
| The rendering rig, the cel include, outlines, the presets and their module | **vfx** (this proposal's author), with gameplay-net reviewing the GameMode module |
| Ramp textures, control textures, smoothed-normal export, character materials | **art** and the 2D team |
| The shader face, adapted to read the global shadow tint and rim | **art-face** |
| Terrain and level materials using the include | **gameplay-net** or whoever owns the world when environment work starts |
| The graphics menu | **UI** |

## 7. Steps

| # | Step | Done when |
|---|---|---|
| 1 | Rendering rig, environment defaults, Mobile leftovers removed | Samples share one rig; a still of the arena under it |
| 2 | Cel include v0: built-in ramp, global shadow tint, rim, flat-banded lamps; a test scene with the mannequin, a prop set and terrain | Stills of standard against cel; the face and body read as one picture |
| 3 | Ramp and control textures; one character's set from art | That character matches its concept's light and shadow split |
| 4 | Outlines on bodies and props with the distance cutoff | No broken lines at hard edges with smoothed normals |
| 5 | `GraphicsQuality` presets and module; measured on the mass battle | A table of frame times per preset |
| 6 | Later: screen-space rim, hair highlights, colour grading, post-process outline | |

## 8. Open points, as answered (the owner, 2026-12-06)

The owner agreed with the proposal as written, which settles its three questions:

1. **Tonemapping:** Linear, to keep painted colours exact.
2. **Ownership:** vfx owns the cel include, the rig, outlines and the presets.
3. **Anti-aliasing:** MSAA without TAA.
