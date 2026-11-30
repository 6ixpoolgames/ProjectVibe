# Visual effects: changelog

Newest first. The runtime fork (`addons/maneki_vfx/`), the house effects (`assets/vfx/`) and these docs. Tools: `tools/vfx/CHANGELOG.md`.

## Refactor tags

| Where | What and why |
|---|---|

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
