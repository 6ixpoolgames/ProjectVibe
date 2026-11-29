<!-- Written by Claude (claude-opus-5-5), 2026-11-17: the tags system's running changelog (the owner's call: history leaves the code
comments and lives here, next to the code). Newest first. Add an entry with every change; code comments say what the code does now,
this says how it got here and why. -->

# Tags changelog

Tags are this folder (`TagRegistry`, `Tags`, `OwnedTags`, `TagQuery`), the declarations file (`resources/tag_declarations.tres`, `TagDeclarationsRes`), the tools in `tools/tags/` and the Tag Picker editor plugin (`addons/tag_picker/`). Design: [docs/tags/TAG_SPEC.md](../../../docs/tags/TAG_SPEC.md); before it, [pawn spec](../../../docs/pawn/PAWN_SPEC.md) sections 7.1 and 8.10 and the netcode spec section 13. Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals (reusable, extensible, efficient, designer friendly). Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| More than 64 levels in a category | `TagRegistry` | The tag spec gives a category that outgrows its word a second one. Every caller's mask is one int today, so that waits until a category nears 64 levels; past it, tags get no bit with a warning | M |


## 2026-11-30

- **`ability.unparryable`** (an attack a parry can't deflect, in its extra_categories) and **`status.guarding`**. `Tags.ABILITY.UNPARRYABLE`, `Tags.STATUS.GUARDING`.
- **`status.combo`, `.1`, `.2`, `.3`** (step 10 of docs/pawn/UNITS_PROPOSAL.md): combo windows, granted by effects. `Tags.STATUS.COMBO*`. `effect.buff.combo` now also names a combo window.

## 2026-11-29

- **`OwnedTags` on any entity** (9d, step 9 of docs/pawn/ENTITIES_PROPOSAL.md): `entity` is its holder (any `Node3D`), `pawn` a typed shortcut; rollback uses the entity's own `TickStateComponent`. Its words go into the entity table's `owned_tags` column (`SharedEntityTable.push_tags`) each time a tag starts or stops being owned, so C++ can read them.
- **`bit_of` and `mask_of` remember their answers** by the tag as given, emptied when declarations, redirects or deprecations change or on `reset`. They cleaned the name each time (split, strip, join, a new StringName), and an ability's masks are worked out as a pawn spawns: about 0.4 ms of a goblin's spawn.

## 2026-11-28

- **`TagQuery.version`** goes up each time a list is assigned, so code that keeps a query's answer (the controller manager's input-block check, per-pawn cost proposal cut A2) knows when to ask again.

## 2026-11-24

- **Hit tags** (pawn spec 16.7): `ability.receive_hit`; `event.hit`, `event.hit.taken`, `event.reaction`, `event.reaction.knockback`, `event.revived`; `status.parrying`, `status.invulnerable`, `status.hit_immune`. Declared in `resources/tag_declarations.tres`, with constants in `Tags`.

- **An `event` category** (the pawn redesign's build step 3a, pawn spec 16.8): `event.damage.taken`, `event.health.depleted`, `event.health.low` (and their parents), with `Tags.EVENT` constants. Gameplay events are tags (pawn spec 16.9).

## 2026-11-23

- **`TagQuery.describe_words`, `words_of`, `shared`**, for the C++ decider, saved records and built-in defaults; `OwnedTags.version` goes up whenever ownership changes. New tags: `ai.stance.melee`, `ai.stance.ranged`, `status.has_ammo.ranged`.
- **Documentation pass:** `TagRegistry`'s class doc trimmed to the reference style.

## 2026-11-22

- **Owned tags and tag queries** (tag spec step 2, as agreed). `OwnedTags`, a new pawn part (`pawn.owned_tags`, in the pawn defaults between StatManager and EffectManager): the tags a pawn owns right now, counted, with their parents, as one word per category. The pawn's parts add theirs as sources, each new list replacing their last: a running timed ability its category and extra categories (from `AbilityBase.ends_at`'s setter), the EffectManager every active effect's tags (at once when a rollback or snapshot loads the list), the Death ability `status.dead`, the AI state manager its state's tag. Sources follow state that already rolls back, so nothing is stored twice. Game code adds loose tags (`add`, `remove`), which are a pushed state entry (`OwnedTags:loose_counts`) and roll back. `changed(tag, owned)` fires when a tag starts or stops being owned.
- **`TagQuery`**, a resource: `all_of`, `any_of`, `none_of`, compiled to one mask per category word on first use, so asking costs a few ANDs. A tag in a list covers the tags under it; an undeclared tag can't be owned (it fails `all_of`, counts for nothing elsewhere), and queries never add tags. The Tag Picker offers every category in its lists.
- **AI state tags:** `ai.state`, `ai.state.idle`, `ai.state.alert`, `ai.state.combat` declared, with `Tags.AI.STATE_*` constants. A state's tag is its `tag` setting, or `ai.state.<node name in snake case>`; the picker offers `ai` tags for it.
- **TagRegistry:** `known_bit_of` (a bit without adding the tag) and `generation` (goes up on every reset, so cached bits are worked out again).
- **Tests:** `owned_tags_selftest` (51 checks): counting, sources, parents, the signal, queries, and on a real pawn a Dash's run, a held effect, death, the AI's state, loose tags through a rollback. `pawn_initializer_selftest` lists the new part.

- **One registry for every kind of tag** (tag spec step 1, agreed with the owner): `TagRegistry` now holds ability, effect and navigation tags, and the AI's and a pawn's status. A tag's first level is its category (`ability`, `effect`, `status`, `ai`, `nav`), each numbering its own levels in its own 64-bit word, so today's one-AND checks are unchanged. `navigation/NavTags` and `effects/EffectTags`, copies of the same rules, are gone (the refactor row is done). New: `category_of`, `get_categories`, `word_of`, `description_of`, `is_deprecated`, `declare_redirects`, `declare_deprecated`; `names_of` takes the category; `category_mask_of_list` is `full_mask_of_list` (the name EffectTags and NavTags used), since "category" now means the first level. A list mixing categories warns.
- **Every tag renamed with its category:** `combat.melee` is `ability.combat.melee`, `damage.poison` is `effect.damage.poison`, `point.cover` is `nav.point.cover`. The Death ability's category is `ability.death` (it was `status.dead`, which stays as the pawn's condition for owned tags). Saved resources and scenes were rewritten; every old name has a redirect.
- **Declarations:** `TagDeclarationsRes` holds each tag with a one-line description, plus `redirects` and `deprecated`. One base file (`resources/tag_declarations.tres`, the three merged); a game lists more in the project setting `project_base/tags/extra_declaration_files` (the old `project_base/tags/declarations_path` and `project_base/nav/tag_declarations_path` are gone).
- **Constants grouped by category:** `Tags.ABILITY.COMBAT_MELEE`, `Tags.EFFECT.DAMAGE_POISON`, `Tags.STATUS.DEAD`, `Tags.NAV.POINT_COVER`; `ALL` is the category itself. The groups are in capitals because an inner class named `Effect` would clash with the effects system's `Effect` (Godot refuses it).
- **Tag Picker:** each tag property names the categories its dropdown offers; nav markers' `tag` gets a dropdown too; deprecated tags are hidden.
- **Tools:** `tools/tags/apply_redirects.py` rewrites old names in saved scenes and resources (and lists any left in scripts); `tools/tags/make_tag_reference.py` writes `docs/tags/TAGS.md`, every tag with its description and old names.
- **Tests:** `tag_registry_selftest` covers categories, words, redirects, deprecation, descriptions and the grouped constants; `nav_tags_selftest` is gone with `NavTags` (its checks are the same rules).

## 2026-11-18

- **Comments rewritten to the reference style** (the documentation pass): the `TagRegistry` class comment cut to the bit rules (the corner cases moved to the README's "How it works"); the `Tags` class comment shortened. `GDScript note:` teaching comments removed, keeping any non-obvious fact shortened.

## 2026-11-17

- **Comments cleaned up** for the documentation pass: dated notes moved here, doc comments in Godot's markup so the editor's help and `REFERENCE.md` show them properly. `MOVEMENT_BASIC` and `MOVEMENT_ADVANCED` got a doc line each, and `get_tag_count` a brief. The REFACTOR row above is marked in `TagRegistry`.

## 2026-11-15

- **`combat.parry`** declared, with `Tags.COMBAT_PARRY`, for `ParryAbility` (pawn spec 8.15).

## 2026-11-10

- **Typo protection** (pawn spec 8.10, the owner's request): `Tags` holds the declared tags as constants, so code can't misspell one, and the Tag Picker plugin gives designers dropdowns, from `TagRegistry.read_declared_tags()` (reads the file only, so it's safe in the editor).
- **Groups:** `movement.basic` (walk, sprint, jump) and `movement.advanced` (dash), now that an ability can carry several tags (`extra_categories`) and the AI asks for a group (`AbilityManager.action_for_tag`).
- **Combo tags** (pawn spec 8.11): `combo.second` and `combo.finisher`, which a swing's boosts raise so the next press picks them.

## 2026-11-04

- **`TagRegistry`** (pawn spec 7.1, netcode spec 13): declared tag names to bits, the same on every machine, with masks that hold parent levels; the netcode handshake compares its `content_hash()`. The any-level search (`level_mask`, `matches_level`: "sword" finding `combat.melee.sword` and `crafting.sword`) was taken out the same day: the owner wants it made more robust before it's offered, so tier 0 matches from the root only.
