<!-- Written by Claude (claude-opus-5-5), 2026-12-02: the art department's home in the repository, for its documentation. -->

# Art

The art department's documentation: how characters, outfits, props and animations are made, and how they get into the game. It's published on the wiki under **Designs → Art**.

**Status:** in use. Handbooks so far: [Outfit and body workflow](OUTFIT_WORKFLOW.md) (making outfits and setting proportions on the shared base body), [The shader face](SHADER_FACE.md) (the shared base head and the 2D face drawn on it), and the [concept and face-request standard](REQUESTS_CONCEPT_AND_FACE.md) (what concept sheets and face sets must look like).

## Where art lives

| What | Where | In git |
|---|---|---|
| Working files: `.blend` scenes, backups, renders, concept overlays | **The art hub**, a folder beside the project | No |
| The Blender pipeline scripts and the live-link add-on | `tools/blender_pipeline/`, beside the project | No |
| What the game uses: exported meshes, textures, animation libraries | `assets/3d/`, `assets/vfx/`, `art/` sets copied in | Only when the art rules say so (below) |
| **How art is made: handbooks, conventions, standards** | **`docs/art/`** (this folder) | **Yes** |

The art hub stays out of git: it's large, and much of it is work in progress. The game holds copies of finished assets.

## What goes here

- **Handbooks:** step-by-step workflows another artist, or another Claude session, can follow, such as the character workflow and the outfit workflow.
- **Conventions:** naming, scale and units, rig bone names (the humanoid names the animation system expects), file layout in the art hub.
- **Standards:** what a finished asset must meet before the game takes it (poly budgets, texture sizes, ground contacts on a rig).
- **Requests:** open asks from other departments, as the UI's `docs/ui/ART_REQUESTS.md` does for UI art.

A document's first lines say what it's for and its status (draft, in use, superseded).

## Rules for this folder

- **It's public.** The repository and the wiki are public: no local paths (a user folder carries the owner's name), keys, codes or emails. Write paths relative to the art hub or the project, for example "the art hub's `bases/`". Run `python tools/docs/check_privacy.py` before committing.
- **Character art the owner keeps private stays out.** A character's concept, renders and look are published only when the owner says so; a handbook can describe the method without them.
- **Images:** small diagrams that explain a step are fine (`docs/art/images/`). Renders and concept sheets stay in the art hub.
- **Art exports stay uncommitted** until the owner or the department taking them says otherwise. The mannequin and the Quaternius animation library are the committed test assets.

## Related

- Animation: [`assets/scripts/animation/README.md`](../../assets/scripts/animation/README.md) (the rig names, the look resources, foot IK's ground contacts) and the [animation proposal](../animation/ANIMATION_PROPOSAL.md).
- VFX: [VFX standards](../vfx/VFX_STANDARDS.md) (spell-family palettes, sockets on a character).
- UI: [UI art standards](../ui/UI_ART_STANDARDS.md) and [UI art requests](../ui/ART_REQUESTS.md).
