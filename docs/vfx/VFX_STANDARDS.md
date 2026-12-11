<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the rules every visual effect follows, for every agent and person who makes them. History: docs/vfx/CHANGELOG.md. -->

# Visual effects: standards

Every visual effect made for this project follows these rules, whoever makes it: Claude, Codex, Antigravity or a person. They come from the agreed proposal ([VFX_PROPOSAL.md](VFX_PROPOSAL.md)). `tools/vfx/validate.sh` checks the ones a machine can check. The format itself is in [format/](format/README.md).

**Words:** "VFX" or "visual effects". `effects/` in this project means gameplay effects (damage, heals), so never call these "effects" alone in code or file names.

## 1. Who does what

| Who | Owns |
|---|---|
| **The owner** | Approving looks (from the preview GIFs) |
| **The art agents** (Antigravity, which keeps the art hub and its conventions; Codex; the Claude art and animation session) | House style and palettes; textures, flipbooks and glyph sheets; the character side: sockets, clip names, markers (the clip sidecar), proportion profiles; reviewing looks against the house style |
| **The VFX lead** (the `vfx` instance) | The runtime (`addons/maneki_vfx/`, a fork), the effect format, the tools, budgets, gameplay hooks (cues, seeding, release); making drafts game-ready and moving them into the repo |
| **Anyone making effects** (Codex, Antigravity, Claude, people) | Drafts in `art/vfx/`, checked and previewed with the tools here, handed to the VFX lead |

Nobody outside the VFX lead edits `ProjectBase/addons/maneki_vfx/`, `ProjectBase/assets/vfx/` or `ProjectBase/tools/vfx/` directly. Ask for a change in a handoff note (§8).

## 2. Files and names

- **One effect, one file:** `<name>.vfx.json`, with `name` in snake_case. The file's `"name"` field is the same `<name>`.
- **Name by owner, then what it is:** `<character or system>_<what>_<part>`, such as `courier_missile_cast`, `courier_missile_hit`, `footstep_dust_stone`.
- **Drafts:** `art/vfx/<name>/`, holding `<name>.vfx.json`, `renders/` (the previews), any textures it needs, and a `BC_STATUS.md` (the art hub's convention, `art/CONVENTIONS.md`: tier, last agent and date, next step, blockers, 15 lines at most).
- **Ready for review:** the same folder, its tier set to validated (status note and INDEX row), once it validates clean and has previews.
- **In the game:** `ProjectBase/assets/vfx/<group>/<name>.vfx.json`, put there by the VFX lead. Textures go in `ProjectBase/assets/vfx/textures/<set>/`, and house styles in `ProjectBase/assets/vfx/styles/`.
- **Textures:** PNG, power-of-two sizes, at most 1024 px on a side (flipbook sheets included). Runes, glyph atlases and whole seals come from `tools/vfx/make_runes.py` (see `tools/vfx/README.md`); keep the command that made a texture in the effect's make script, so it can be made again. Licence CC0 or our own; note the source in `BC_STATUS.md`.
- **No local paths** (anything under a user folder), keys, emails or other private details in anything that goes into `ProjectBase/`. The repository is public.

## 3. Space, scale and facing

- **3D only** (`"space": "3d"`). This framework makes no 2D games.
- **Units:** metres and seconds; characters are at gameplay scale, 1 unit = 1 metre. **+Y is up.**
- **Effects face −Z,** the pawn's forward (Godot's node forward, `Vector3.FORWARD`). An effect that has a front (a shield's ward, a slash, a cone) puts its front toward −Z, and the game spawns it in the pawn's frame. Character models are exported facing +Z (the glTF front, Godot's `MODEL_FRONT`) and turned to face the pawn's forward when attached, so a model's own facing never matters to an effect. The preview camera looks from the front of a pawn facing −Z.
- **Origins:**
  - An effect on a character puts its origin at the character's feet. Set `preview.ground` to 0.
  - An impact puts its origin at the point of impact.
  - A projectile's parts use named points, below.
- **Characters differ in size.** Each has its own proportion profile, whose `height` key is metres from the floor to the top of the skull, barefoot: the courier is 1.60 m and Nightshade 1.72 m (art's picks; the owner may change them). So:
  - **Size effects to the courier at 1.60 m,** the reference character, in metres, and say so in the comment.
  - **The `scale` field** (a fork addition) sizes a whole effect without rewriting its lengths. Use it only for an effect authored at another size, and say why in the comment. New effects leave it at 1.
  - **Don't rely on default point positions.** They only place the effect in the preview; in the game, points are bound to sockets on the actual character.
  - **An effect that wraps a body** (a shield bubble, an aura, a ground circle) says in its comment that it does. The game scales it at spawn by the character's height over 1.60 m, so don't make one copy per character.

## 4. Points and sockets

The game places an effect with **named points**, binding them to sockets on the character. Always use these socket names for points on a body:

| Point | Where |
|---|---|
| `palm_l`, `palm_r` | The palms |
| `foot_l`, `foot_r` | The soles |
| `chest` | Mid-chest |
| `head_top` | The top of the head |
| `weapon` | A held weapon's grip |

Projectiles and beams use `from`, `to`, `head`, `tail` and `tail_far`.

Give every point a default position in `"points"`, placed on the courier; the preview uses those.

**These socket names are declared** (the VFX lead, on the owner's authority, 2026-12-01) and recorded in the art hub's `BC_RIG.md` (paper-doll hub).
- They're **added** to the rig and never rename or move a `J_Bip_*` bone, so art's rigging is unchanged.
- Whether each is a bone or an empty, and where exactly it sits, is art's call.
- Until they're on the rig, the game binds stand-ins (`J_Bip_L/R_Middle1` for the palms).
- To get another socket, ask in `BC_RIG.md`; the VFX lead adds it here.

## 5. Timing: the animation says when

- **The animation owns *when*:** a marker in the clip, such as `release` on the cast clip. Clips are baked for each character, since hip height follows leg length, so markers come from each character's own sidecar. The ability owns *what fires* at that marker. The effect owns only its own timeline, starting at 0 when it's spawned.
- **Never copy a clip's time into an effect** to line them up. Name the marker in the comment instead ("spawned at the cast clip's `release` marker").
- **Cue events** (`"type": "cue"`) name moments the game may listen for (`launch`, `up`, `down`). Use short lowercase names.
- **Held effects** (shields, auras, charges) use `"sustain"` with an intro, a loop window and an outro. The game holds and releases them. Curves that must match across the loop must agree at the window's ends.

## 6. What an effect may not do

- **No screen flashes:** no `screen_flash` layers.
- **No hit stop or camera shake:** no `hit_stop` or `shake` events.

All three are gameplay settings, with the player's intensity sliders and photosensitivity caps. To ask for one, write it in the comment ("wants a short shake on hit"). Upstream's examples include them, so strip them out when starting from one.

- **Full-screen `screen` layers** (speed lines, rain over the screen) need the VFX lead's sign-off. The validator warns about them.
- **No randomness outside the format:** the game seeds every effect, so every machine and every replay draws the same thing. Never script random values into an effect.
- **No game logic:** effects are presentation only. They're never saved and never sent over the network.

## 7. Budgets (provisional)

**What effects cost, measured** (2026-12-02, the owner's PC; [VFX_RUNTIME.md](VFX_RUNTIME.md) has the table):
- **CPU per effect per frame**, at the game's 12 fps effect rate: an impact or dash 8–17 µs, a held shield 22 µs, a cast 34 µs, a projectile 47–71 µs. The CPU cost comes from what can't run on the GPU: following points, lights and beam ends.
- **GPU:** a few hundredths of a millisecond per effect, mostly overdraw from large soft layers.
- **First spawn:** 100–400 ms while shaders compile, a visible hitch. Effects are warmed up while a match loads, so author nothing that relies on spawning unseen effects mid-fight. Later spawns cost 0.35–2 ms; pooled ones less.

Measure a new effect with `tools/vfx/measure_cpu.gd` and `measure.sh` when it's bigger than the courier's shield.

**Keep layers on the GPU.** A layer that only depends on time is driven by its shader and costs the CPU nothing per frame ([VFX_RUNTIME.md](VFX_RUNTIME.md), "Which path a layer takes"):
- Give it a constant `position` and animate it with `size`, `scale`, `rotation` and `opacity` curves.
- Use `follow` only for a layer that must ride something moving (a hand, a projectile's head).
- In materials, use number curves, not colour curves: mix two palette colours by a number curve.
- Prefer straight or sagging beams. Jagged ones are rebuilt on the CPU on every strike.
- Use lights sparingly: one small light per big effect at most.

**Frame rate:** effects animate at the game's effect rate, 12 frames a second held between, for the hand-drawn look. An effect that must stay smooth (a telegraph whose timing must read exactly) sets `"frame_rate": 60`.

**Roles and quality** (the planned graphics settings, [VFX_QUALITY_PROPOSAL.md](VFX_QUALITY_PROPOSAL.md)):
- Give every layer its `role`.
- Lower quality presets drop whole roles (`ambient`, `smoke`, `distortion`, secondary `glow`), cut particle counts and turn lights off.
- Anything that carries gameplay information (a telegraph's shape, a guard's barrier, an impact's centre) is `core`, which is never dropped.
- **Overrides,** when a role-based rule gets one layer wrong: `"keep": "always"` builds it at every preset, and `"drop_below": "medium"` leaves it out below that preset.

Until the budget dials are set:
- **Layers:** 12 or fewer per effect.
- **One-shots:** 3 s or shorter. Impacts and hits about 0.3–0.8 s; casts as long as their clip.
- **Bursts:** as few particles as read well. Many hits may land at once, so an impact should still read with five on screen.
- **Glow:** keep a style's glow settings unless the look needs more. Gold and other saturated tints wash to white under bloom; try `keep_hue` or `backing` before raising brightness.

## 8. The loop for every effect

All commands run from `ProjectBase/`, in Git Bash. Set `TEST_LOCK_WHO` to your name first (`codex`, `antigravity`, ...); it labels your runs on the shared run lock. **Never run the Godot binary directly:** the tools take the run lock, so your runs don't clash with the other agents' tests.

```bash
export TEST_LOCK_WHO=codex
bash tools/vfx/validate.sh ../art/vfx/<name>/<name>.vfx.json
VFX_PREVIEW_OUT=../art/vfx/<name>/renders bash tools/vfx/preview.sh ../art/vfx/<name>/<name>.vfx.json
```

1. **Plan in words first:** what it is, where it's spawned, its points and cues, held or one-shot, how long. Start from the closest effect in `ProjectBase/assets/vfx/` (this project's) or `ProjectBase/addons/maneki_vfx/examples/` (upstream's, minus their screen flashes and shakes).
2. **Write the JSON** with a `comment` that says what the effect is, where it's spawned, its points and cues, and anything it wants from gameplay (shake, hit stop). Also add a `preview` block (`extent`, `center`, `ground`; `loops` for held effects).
3. **Validate:** `validate.sh`. Fix every error. Explain every warning in `BC_STATUS.md`.
4. **Preview:** `preview.sh` writes `<name>.gif` and `<name>_sheet.png`. Look at the contact sheet before calling it done, and revise. Several effects in one call share one Godot launch. The courier stands in for the character when the effect stands on the ground, playing the clip the effect's sidecar names, with socket points bound to her bones as in the game. For a projectile or beam, add a preview sidecar (`<name>.preview.json`) that moves its points, so it's seen in flight (`tools/vfx/README.md`). For a revision, `preview.sh --compare` writes the old and new side by side.
5. **Hand off:**
   - Set its tier to validated in its `BC_STATUS.md` and `art/INDEX.md` row (the folder stays where it is).
   - Update its `BC_STATUS.md`.
   - Leave a `BC_HANDOFF_<you>_to_vfx.md` saying what it's for and which clip or ability it goes with.
   - Tell the owner where the GIF is; they approve looks.

   The VFX lead then makes it game-ready and moves it into the repo.

The preview GIFs are for the owner, who often reviews from a phone. Keep them small: the default 480×360 at 25 fps is right.
