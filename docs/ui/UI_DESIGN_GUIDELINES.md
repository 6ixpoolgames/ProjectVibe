<!-- Written by Claude (claude-opus-5-5), 2026-12-08: how a screen should behave and read, for every agent and person who builds one. History: assets/scripts/ui/CHANGELOG.md. -->

# UI design: guidelines

How a screen should behave and read. `UI_ART_STANDARDS.md` covers how UI art is drawn, and `UI_V0_PROPOSAL.md` how the
framework is built. This page covers what a player meets: whether they can read the screen, reach every control, tell where the
focus is, and trust what it says.

These guidelines cover behaviour and readability, not taste. Colours, fonts, caps, gradients and glow belong to each skin, so a
neon skin and a parchment skin both pass. The numbers are for the base resolution, 1280 × 720 at a UI scale of 1. Text and
controls grow with `UIPlayerSettings.ui_scale` and with the window.

These are guidelines, not rules. Nothing here has to be followed: a skin or a screen goes its own way when that suits our look,
and nothing is blocked on them. They're grouped by how much they usually matter:

- **Core** (F1 and on): what most often decides whether a player can read and use a screen.
- **Defaults** (R1 and on): house habits that usually help.
- **Finish**: starting values for polish.

**Checker:** guidelines marked *(checked)* are measured by `UIGuidelineCheck`, which gives notes, not verdicts:

- `check_skin(skin)` checks a skin's values.
- `check_screen(root)` checks an open screen.
- `assets/scripts/ui/tools/ui_guideline_report.tscn` reports on every skin.

## 1. Core

| Rule | What | How to meet it |
|---|---|---|
| **F1** *(checked)* | Text has a contrast of at least **4.5:1** against the panel or button behind it. | The checker reads the skin's real backgrounds. For a painted frame that's the middle of the frame, and a translucent panel is judged over both black and white. |
| **F2** *(checked)* | The focus highlight is plainly seen: around the focused control, an area at least that of a 2 px outline changes by **1.5:1 or more** from the control at rest. It appears at once, never animated in. | With a controller, the focus is the only cursor there is. The area test is WCAG 2.2's; the contrast is ours, softer than its 3:1, so a skin's focus can be a soft glow in its own colours. Painted skins get a lit ring and a glow round the focused button (`UISkin`). |
| **F3** *(checked)* | No text below **12 px**. | This covers every font size in the skin. |
| **F4** *(checked)* | Every control can be reached with a controller and with a keyboard. | Buttons, sliders, fields and lists keep `focus_mode = FOCUS_ALL`. Nothing works only on mouse hover. |
| **F5** *(checked when open)* | A screen takes the focus when it opens and gives it back when it closes. Back (Esc, or B on a controller) always closes the top screen or popup. | `UIScreen` and the popups do this already. A screen built another way would want to do it too. |
| **F6** | Nothing is shown by colour alone. | A state, a team, a rarity or an error also gets a word, an icon or a shape, for colour-blind players and for skins that recolour. |
| **F7** | States are honest: no "Saved" before the save is written, no progress the code doesn't have, no made-up numbers. | A value that's missing shows as missing ("—" or "Unknown"), not as a guess. |
| **F8** | Motion can be reduced. Opening transitions, pulses and shakes calm down when the player asks. | **Today:** no setting yet. **To build:** `UIPlayerSettings.reduce_motion`, which makes transitions instant and stops loops. |
| **F9** *(checked)* | Hint and muted text is at least **3:1** against its panel. | Disabled controls are exempt, but they also need a second sign besides fading, such as a lock icon or a reason in the tooltip. |
| **F10** | HUD text over the game reads on any background. | Use the `HUD` and `HUD_SMALL` variations, which are outlined. Check over the brightest and darkest scene in the game. |
| **F11** | Animations never block input. | A second press ends an animation and acts. Closing a screen is always instant (`UISkin` already does this). |

## 2. Defaults

| Rule | What | Why |
|---|---|---|
| **R1** *(checked)* | Body text is **18 px or more**. | Players often sit far away, or play on a TV. At 1080p this is 27 px, about what console guidance asks for. |
| **R2** *(checked)* | Hint and muted text is **4.5:1** too, not just 3:1. | Hints are usually what a new player needs most. |
| **R3** *(checked)* | Buttons are at least **32 px** tall. | Mouse targets and the focus highlight both need room. |
| **R4** *(checked)* | At most one main action per screen (`PRIMARY_BUTTON`). | Two "main" buttons means neither is. |
| **R5** | Give at most about **4 choices** at a point of decision. More goes in a list, tabs or a second step. | People hold about four things in mind at once. |
| **R6** | Prefer undo to "are you sure?". Keep confirmation for what can't be undone. | A question asked every time gets clicked through. |
| **R7** | Button labels name the action: "Delete save" and "Keep save", not "OK" and "Cancel". | The player can choose without rereading the question. |
| **R8** | Errors say what went wrong and what to do: "No free slot: drop or sell an item", not "Invalid". | |
| **R9** | Animate one or two things at a time on a screen. | Movement pulls the eye, so many moving things pull it nowhere. |
| **R10** | A screen opens with the focus on the likely choice: Resume, the first item, or the safe answer in a dangerous question. | One press does the common thing. |
| **R11** | Focus moves the way it looks: Down goes to what's below. Lists wrap from the end to the start, and grids don't. | Godot's automatic neighbours mostly do this. Set them by hand where a layout fools it. |

## 3. Finish

Starting values, set per skin rather than fixed here:

- **Motion:** 120 ms for small changes (a press, a hover), 220 ms for a panel or popup, 420 ms for a whole-screen change. Exits take
  about two thirds of the entrance. Ease out (fast, then settling) on the way in.
  - Today a skin's `transition_seconds` is 0.12 s; screens are short changes.
- **Spacing:** steps of 4 px (4, 8, 12, 16, 24, 40, 64). Keep related things tight and leave more space between groups. Put more
  space above a heading than below it.
- **Type:** about three sizes in use on one screen, two font families at most, and two weights.
- **Line length:** about 45–75 characters per line for reading text such as dialogue, tooltips and lore.
- **Dialogue and subtitles:** text stays up long enough to read, at about 15 characters a second, and never less than 1.5 s. The player can
  always advance or hold it.
- **TV margins:** keep vital HUD inside the middle 90% of the screen.

## 4. Review

Use this when a screen is built or a skin changes, and as part of the look pass. Adapted from Impeccable's critique.

1. **Run the checker** and read its notes. Each is a prompt to look, not an order: change what looks wrong on screen, keep what's
   ours on purpose.
2. **Play the screen as four players:**
   - **Controller only:** never touch the mouse. Can you reach everything, and is the focus always visible?
   - **First-timer:** is it clear what this screen is for and what to press?
   - **Power user:** are the common actions one press away, with no needless confirmations?
   - **Stress tester:** press Back mid-animation, mash a button, fill every slot, use an empty list, and long names in other
     languages.
3. **Score** the screen on four points, each 0 to 4:
   - Is it **clear** what the screen is and does?
   - Is the **feedback** immediate and honest?
   - Is it **consistent** with the other screens?
   - Is it **forgiving** (Back, undo)?

   Anything under 2 is worth another look.
4. **Use fresh eyes.** For a big screen, a reviewer that didn't build it does steps 2 and 3. A subagent with only this page and
   the screen will do.

## 5. Sources

Ideas borrowed, not code. The tiers, honest states and review personas come from **Hallmark** (Nutlope/hallmark, MIT). The critique
scoring and the cognitive-load limit come from **Impeccable** (pbakaus/impeccable, Apache-2.0). The focus, motion and error-wording rules
come from **UI UX Pro Max** (nextlevelbuilder/ui-ux-pro-max-skill, MIT). The rule that skins hold every value comes from **Astryx**
(meta/astryx, MIT). Contrast ratios follow WCAG 2.

Their visual-taste bans were left out on purpose. They include tracked capitals, purple gradients, glass and no pure black. In a
game those are a skin's choices.
