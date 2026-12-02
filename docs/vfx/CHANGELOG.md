# Visual effects: changelog

Newest first. The runtime fork (`addons/maneki_vfx/`), the house effects (`assets/vfx/`) and these docs. Tools: `tools/vfx/CHANGELOG.md`.


## 2026-12-02: documentation pass

- **New pages:**
  - [VFX_RUNTIME.md](VFX_RUNTIME.md): how the effects runtime builds and draws an effect, which layers run on the GPU and why, the clock, frame steps, pooling, shared materials, beams in shaders, costs and checks.
  - [VFX_QUALITY_PROPOSAL.md](VFX_QUALITY_PROPOSAL.md): the graphics quality settings, approved.
- **The VFX docs go up to the wiki:** the proposal, standards, runtime, quality settings and this changelog are in `tools/docs/build_wiki.py`'s spec list. Before, only the `assets/scripts/vfx/` system pages were.
- **The standards' budget section** has today's costs, plus how to keep layers on the GPU, the frame rate, and roles for the quality presets. The agents' `vfx-authoring` skill matches.
- **Updated:** the system README (status, sockets, frame steps, pooling, tests), the tools README (`compare_gpu.sh`, `measure_cpu.gd`), the roadmap (VFX v0 done, what's next), and the proposal's status.
## Refactor tags

| Where | What and why |
|---|---|

## 2026-12-02: layer values in C++

- **Layers read their values with C++** (gameplay-net, route A): position, rotation, scale, opacity and size, and a light's energy, range, colour and flicker, are read once at setup and evaluated by `VfxCurves` (native/src/vfx/). Placing a 3D layer and lighting a light are one C++ call each. The GDScript stays as the twin (`Base.use_native_curves`), and `vfx_native_selftest` compares the two: identical.
- **Per copy per frame**, GDScript then C++: cast 116 to 90 µs, dart 125 to 98, bolt 186 to 160, missile hit 51 to 37, shield 63 to 53. Effects drawn wholly on the GPU are unchanged.
- **For new layer kinds:** read values with `_f(slot, key, default, u)` and `_v3(...)`, and add slots after `Base.SLOT_COLOR`. A beam's or a burst's own values can move the same way.

## 2026-12-02: points worked out once a redraw

- **Point cache** (gameplay-net): while an effect redraws, each point is turned into the effect's space once, and the effect's inverse transform once. The off-screen check, beams and following layers had each worked them out again. Projectiles about 10% cheaper per frame (bolt 205 to 185 µs, dart 126 to 118; FORK.md).
- Test: `vfx_selftest` checks the points a redraw worked out match working them out directly.

## 2026-12-02: one update pass for every effect

- **One update pass** (gameplay-net, from the effects runtime review): every effect player is updated by a single pass a frame (`runtime/runner.gd`), not by its own `_process`.
  - The camera's frustum is worked out once a frame.
  - Each layer's timing is read from its definition once, at setup.
  - A moved point redraws in the next update only when the pass will run that effect.
  - About 5% off the per-frame update; this is the place a C++ update takes over (FORK.md).
- **Driving an effect by hand** (tests, measures): set it disabled and call its `_process`. `set_process(false)` no longer means "driven by hand", since every player has its own processing off.
- Test: `vfx_selftest` checks the pass drives an effect once a frame, skips a disabled one, and drops one that leaves the tree.

## 2026-12-02: the eldritch blast

- **A primary ranged attack in three parts,** in `assets/vfx/eldritch/`, made by `make_eldritch_blast.py`. It's the eldritch family's look: void purple with a violet-magenta accent, infernal runes and a five-point star.
  - `eldritch_blast_cast`, on `palm_r`: an infernal seal writes itself before the palm while motes are drawn in, then flares at 0.37 s (the cast clip's release, cue `launch`).
  - `eldritch_blast_bolt`, looping and steered by `head`, `tail` and `tail_far`: a void orb with a magenta rim, a purple wake, and jagged beams (lightning) crawling along the wake and forking off it, plus sparks.
  - `eldritch_blast_hit`: a flare, a shock ring, the seal stamped and burning away stroke by stroke, lightning lashing out, shards and void smoke.
- **Scenes** for a projectile's `visual_scene` and `impact_scene`: `eldritch_blast_bolt.tscn` and `eldritch_blast_hit.tscn` (`VfxEffectComponent`).
- **The base cue set** maps `cue.ability.eldritch_blast.cast` to the cast. The ability itself is gameplay-net's to make.
- **Seal texture:** `assets/vfx/textures/runes/seal_infernal.png` (make_runes, infernal, seed 13).
- **The owner's notes, second pass:**
  - The cast's seal floats upright in front of the caster at the muzzle (1.3 m up, 0.55 m ahead, as RangedAttackDefinition fires), like the shield's ward, and turns with her. Tendrils flow into it from her palm.
  - The lightning is slick and viscous, not jagged: each tendril is one smooth filament drawn inside a wide beam. Its path across the beam is a noise along it, sampled further on in time so it writhes, and its thickness swells and thins (`viscous_material`).
  - The impact's shock ring is a band of runes (`strip_infernal.png`) that keep their size in the world, so more of them appear as it grows. Each new one slides in at the seam, where it fades in. The size, band height and rune count are sampled from one growth curve, so they stay in step.
- **Third pass:**
  - **Runes wait, then fade in:** the impact ring's new runes follow the opening space a fifth of its life late, and each fades in on its own, one after another. A rune is identified by its strip repeat (`posterize` of its strip u) and its place in the strip (the texture's blue channel), and it shows once a lagging count passes it.
  - **The bolt is an elongated teardrop:** a beam from `tail` to `head`, shaped in its material, with a round hot head tapering back to a point and always lying along the flight. The bolt scene keeps `tail` 0.6 m back and `tail_far` 1.4 m back.
  - **Smoother tendrils:** they're thinner and dimmer so the drop reads, and kept off the ribbon's edges, where they had run flat and turned sharp corners.
- **Fourth pass:**
  - **Typewriter runes:** the impact's ring opens empty over its first 30%, then holds. Once it's about 85% open (18% into its life), runes are stamped one at a time round the ring, never ahead of the open space. The pace is worked out from the ring's life, so the inscription completes at 72% of it. Each rune lands white-hot and cools to violet over the next few. When the last one is stamped, every rune flares to a white glow at once and lingers for 16% of the life before the ring fades. The impact lasts 1.5 s.
  - **More particles:** 60 bigger, longer-lived shards, and 56 embers that drift up and flicker out.

## 2026-12-01: the base abilities' effects

- **Effects** in `assets/vfx/abilities/`, made by `make_ability_fx.py` with ability timings from their definitions. They're for a pawn with no rig: everything sits at the feet and works from the front (−Z).
  - `ability_dash`: speed streaks, a wind sheath and a kick ring.
  - `ability_parry`: a flash ring, a glint and sparks.
  - `ability_guard`: a held rune barrier, written in, chanting, breaking outward on release, using the new `seal_guard.png`.
  - `ability_heavy_attack_telegraph`: a 160° wedge, 2.7 m deep, filling over the 22-tick windup.
  - `ability_heavy_smash_telegraph`: a lane to an impact circle, 3 m long, over the 20-tick windup.
  - The base cue set, `base_ability_cues.tres`.
- **`wind_streaks.png`,** a tiling streak texture.
- **`make_runes.py`:** seals with a compound star ({6/2}, a hexagram) now trace every polygon; before, only one triangle was drawn.

## 2026-12-01: the VFX manager (proposal step 3)

- **`VfxManager`** is built in `assets/scripts/vfx/`: a GameMode module that plays cues keyed and seeded the same on every machine, safe under rollback, seekable for replays, capped by budget classes, and bound to sockets. Ability cues need no code. Details: that folder's README and CHANGELOG.
- **Not built yet:** cues from status effects, the snapshot cue section for hits (gameplay-net), cue tags, and a millisecond budget.

## 2026-12-01: the courier's real size; effects back to scale 1

- **The 0.8155 shrink was a mistake.** The courier's effects were made against `courier.glb` in Godot, where she was already about 1.6 m: the import is at scale 1.0, and the file is 1.65 units to the top of her hair, with her head bone at 1.43. The "1.95 units" was a measure from Blender. So the effects were already sized for a 1.60 m courier, and shrinking them made her look too big inside the shield. They're back to scale 1. The `scale` field stays, for effects that really were made at another size.
- **The preview figure** scales by art's measure: floor to the top of the skull, barefoot. That's `height` 1.60 over `model_height`, 1.6 for this file, so scale 1.0. It no longer fits the whole bounds, which include hair and shoes. The preview prints her height to the top of her hair each run.

## 2026-12-01: runes that write themselves; the ground seal

- **The shield:**
  - Each circle's runes write themselves during the raise, glyph after glyph, stroke by stroke (`write_on()` in `make_shield.py`).
  - The ward and the front ward carry six small generated seals on the hexagram's points (`seal_ring()`). The seals ride the hexagram's turn and draw themselves too.
- **`rune_seal_ground`** (`assets/vfx/common/`, made by `make_rune_seal.py`): a reusable seal on the ground that writes itself in the order its generator drew it, with a white-hot pen at the writing edge. It's held while the game wants it (a telegraph, a summoning, a ward), its runes gold with a chant sweeping round; on release it flares and fades. Cues: `written`, `released`.
- **Textures** (`assets/vfx/textures/runes/`): `seal_ward.png`, `seal_front.png` (512×128) and `seal_ground.png` (1024×1024).

## 2026-12-01: the shield's runes

- **Real runes:** the shield's glyphs were voronoi arcs, which read as curls. Now they're runes drawn by `tools/vfx/make_runes.py` and wrapped round each circle (`rune_band()` in `make_shield.py`):
  - carved runes in the wide outer band, the strip twice around,
  - a new band of fine sigils inside the hexagram, crawling the other way, bounded by a new ring at 0.465,
  - mixed script on the chest band, three times around,
  - on the small front ward, the scripts swapped, so it doesn't read as a copy.

  Each circle starts its strips at a different place.
- **The chant:** a soft highlight travels round the rune bands three times a turn, so runes flare as it passes (`chant_sweep.png`).
- **Gold:** the runes are picked out in gold at half their brightness, so thin strokes still read as gold under the bubble's blue.
- **Textures:** `assets/vfx/textures/runes/`, all 1024×64 or smaller, written by `make_shield.py` (CC0, our own).

## 2026-12-01: preview and measure tooling; the shield's gold

- **Shield:** the gold is `#ffae3c` (was `#ffd98a`, nearly white), so the glyphs and stars stay gold under glow. This was the trial's "gold turns white" finding, fixed by colour alone: `keep_hue` would have cost the circles their bloom. The look awaits the owner's approval.
- **The dart's preview flies:** `courier_missile_dart.preview.json` moves its points from the mannequin's palm to a target 3.4 m ahead.
- **First measurements** (in the standards, §7): 0.06–0.18 ms of frame time per effect, nearly all CPU; first spawns 40–160 ms.

## 2026-12-01: gameplay scale

- **Characters are at gameplay scale,** 1 unit = 1 metre, as the owner instructed art. The courier is now 1.60 m (she was 1.95 units) and Nightshade 1.72 m. The reference character for effects is the 1.60 m courier.
- **Fork: a top-level `"scale"` field** sizes a whole effect through its root node, and lights scale their range to match (see `addons/maneki_vfx/FORK.md`). The courier's four effects take `"scale": 0.8155` (1.60 / 1.95) rather than having every length rewritten; `make_shield.py` writes it.
- **Standards:**
  - Effects face −Z in the pawn's frame; models are exported facing +Z (glTF's front) and turned to the pawn's forward when attached.
  - Body-wrapping effects scale by the profile's `height` over 1.60 m.
  - The walk and run speeds were dropped from the proposal: they change when art re-bakes the clips.

## 2026-12-01: step 1, the fork and the standards

- **From art's review of the standards:**
  - Characters differ in size (each has a proportion profile), so effects are sized to the courier, and the game scales an effect that wraps a body.
  - Clips and sidecars are per character.
  - The art agents are Antigravity (keeper of the art hub), Codex and the Claude art and animation session.
  - The socket names were proposed in the hub's `BC_RIG.md`. The owner then gave VFX the naming call, so they're declared: added to the rig, never renaming a `J_Bip_*` bone.

- **Proposal agreed** (the owner, 2026-12-01): every recommendation in [VFX_PROPOSAL.md](VFX_PROPOSAL.md).
- **The fork:** maneki-vfx 0.2.0's runtime is in `addons/maneki_vfx/`, without its editor plugin, installer, autoload or tools (see `FORK.md`). The runtime itself is unchanged.
- **House effects:** the courier's magic missile (cast, dart, hit) and held shield, moved from the art trial into `assets/vfx/courier/`. They render the same through the fork as in the trial. Points were renamed to the socket names: the cast's `from` is now `palm_r`, and the shield's `hand` is now `palm_l`. The cast's comment names the clip's `release` marker instead of a frame number. `make_shield.py` still generates the shield.
- **Standards:** [VFX_STANDARDS.md](VFX_STANDARDS.md), the rules every effect follows whoever makes it, plus the format reference copied from upstream ([format/](format/README.md)). The `vfx-authoring` agent skill and rule, for Codex, Antigravity and other agents, live in the workspace's `.agents/` folder, outside the repository.
