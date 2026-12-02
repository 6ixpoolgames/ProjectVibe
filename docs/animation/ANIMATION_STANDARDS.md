<!-- Written by Claude (claude-opus-5-5), 2026-12-02: the standard for clips we animate ourselves. History: assets/scripts/animation/CHANGELOG.md. -->

# Animation: standards for clips we make ourselves

Every clip we animate in house (hand-keyed on the control rig, as `anim_dash.py` and `anim_swing.py` are, or re-baked onto it, as
`anim_rebake.py` does) follows the **twelve principles of animation** (Frank Thomas and Ollie Johnston, *The Illusion of Life: Disney
Animation*, 1981), adapted for a game the player controls. This page says what each principle means and how it applies here. The
checklist at the end goes with every new clip. Shared library clips (Quaternius) and motion capture are judged by the same list, but
aren't reworked to it unless they're ours to change.

## What changes in a game

The principles came from film, where the animator controls every frame. In a game the player does, and that changes several of them:

- **Responsiveness against weight.** A player's move has to start when the button is pressed, so long wind-ups feel like input lag.
  Weight goes into the follow-through instead, after the action has already happened.
- **The camera isn't ours.** In play the player moves the camera, so staging comes from pose, silhouette, the level and its lighting.
- **Gameplay owns the timing.** A clip is stretched to its ability's ticks (`ActionClip.fit`), so the poses must sit at the same
  proportions as the ability's windup, hit and recovery. Markers in the clip (a cast's `release`) can set gameplay timing (step timing
  from a marker), so moving one moves the game.
- **Seen from afar, in crowds.** Actions are often read from a distance, small, and among many others: silhouettes and exaggeration
  carry more than detail.

## The twelve principles, and how we apply them

| # | Principle | What it means | How we apply it |
|---|---|---|---|
| 1 | **Squash and stretch** | Bodies deform to show weight and flexibility, keeping their volume. | The game rig only turns its bones (the export holds limb scale and position at the standing pose), so squash and stretch is done with poses: a crouch before a jump, a lean into a dash, a body that lengthens on the release. Never with bone scale. |
| 2 | **Anticipation** | A small opposite move before the main one (a crouch, a draw-back) so the eye is ready. | **Player moves:** 1 or 2 frames at 30 fps (the dash's coil), or overlapped with the start of the move. **Enemy and AI attacks:** long and clear (telegraphs), so the player can read and answer them. **Big committed moves** (a heavy smash): longer anticipation is the cost of the reward, and that's a design choice made with gameplay. |
| 3 | **Staging** | Present one idea at a time, unmistakably. | Strong, readable silhouettes in the key poses: the weapon arm clear of the body, the lunge visible from the side and from above. Check key poses from the game camera's usual angles, not only the side. |
| 4 | **Straight ahead and pose to pose** | Animating frame after frame, or setting key poses first and filling in. | Pose to pose: key poses as data in the anim scripts (a windup, a hit, a follow-through, a recovery), so they survive changes in timing and in the rig. Straight-ahead work (cloth, hair) is left to physics: spring bones. |
| 5 | **Follow through and overlapping action** | Loose parts keep going after the body stops; parts move at different rates. | Hair, skirt, scarf and satchel: spring bones (`CharacterSpringBones`), not keys. In the body: the hips lead and the hands trail, and the head settles last. Mark the frame where the player may act again (the recovery's cancel point), so the follow-through can finish when nobody cancels it and is cut cleanly when someone does. |
| 6 | **Slow in and slow out** | Motion eases out of a pose and into the next. | Eased keys (Bezier, auto handles) on holds and settles. Strikes snap: fast in, with the ease spent on the follow-through. A move that starts instantly at full speed looks weightless unless its weight shows afterwards. |
| 7 | **Arcs** | Natural motion travels on curved paths. | Hands, weapon tips and the head move on arcs, so place IK hand targets along an arc (several keys), not as straight jumps between two points. Check the path from above as well as the side. Break an arc on purpose only for an impact or a snap. |
| 8 | **Secondary action** | Smaller actions that support the main one without stealing it. | The free hand guards, the head tracks the target (`HeadLook`, which fades out under full-body clips: key the head yourself there), the face reacts. Keep them small: the main action reads first. |
| 9 | **Timing** | The number of frames sets speed, weight and mood. | Key at 30 fps in the proportions of the ability's ticks (`anim_swing.py`: windup to frame 4, hit to 6, recovery to 12 for 8, 4 and 12 ticks). Heavier characters and weapons take more frames to start and to stop, not to travel. |
| 10 | **Exaggeration** | Push poses beyond the real, with balance across the scene. | Push key poses further than looks right in Blender at close range: they're read small and from afar. Keep the amount consistent across a character's clips, so none looks out of place beside the others. |
| 11 | **Solid drawing** (body mechanics) | Forms with volume, weight and balance. | Weight and balance: the centre of mass over the supporting foot, feet planted where they bear weight (foot IK keeps them on the ground), no knees crossing (aim the knee targets over the toes), no limbs through the body. Check the deformation poses (`rig_poses.py`). |
| 12 | **Appeal** | A character worth watching: clear, consistent and alive. | Each character keeps one recognisable way of moving (her stance, her timing, how far she pushes a pose). Idles live a little: breathing, a weight shift, a small fidget for characters seen up close. |

## The checklist for every clip we make

Before a clip is exported:

1. **Timing:** the key poses sit at the proportions of its ability's ticks, and its markers are where gameplay needs them. Changing a
   marker's time is announced to VFX and gameplay-net (they time against it).
2. **Responsiveness:** a player's move shows its result within a frame or two; the anticipation is short or overlapped. An enemy's
   attack reads in advance.
3. **Weight:** it eases into holds and settles, it snaps into strikes, and the weight shows in the follow-through. The cancel frame is
   marked.
4. **Arcs and silhouette:** hands and the head travel on arcs; the key poses read from the game camera's angles.
5. **Mechanics:** feet on the ground, knees over the toes, the body balanced over its support, nothing through the body.
6. **Standards:** keyed on the control rig at today's standing pose, flat-footed in the export (the game adds each character's heel),
   only the hips move and every other bone only turns, on the floor (`rig_export.py` checks it).
7. **Checked in Godot:** `tools/animation/clip_check.gd` (soles, standing height, knee gap) and a look from the game's camera.

## Sources

- Thomas, F. and Johnston, O. (1981). *The Illusion of Life: Disney Animation*. The twelve principles:
  [Wikipedia](https://en.wikipedia.org/wiki/Twelve_basic_principles_of_animation).
- Lasseter, J. (1987). *Principles of traditional animation applied to 3D computer animation*. SIGGRAPH Computer Graphics 21(4).
- Cooper, J. *Game Anim: Video Game Animation Explained*, chapter excerpt:
  [The 12 principles of animation in video games](https://www.gamedeveloper.com/production/the-12-principles-of-animation-in-video-games)
  (responsiveness against weight, a cancel frame for follow-through, posed squash and stretch, exaggeration for distant cameras).
- Totten, C. (2021). [12 principles for game animation](https://www.gamedeveloper.com/game-platforms/12-principles-for-game-animation)
  (anticipation as the player's problem and the enemy's telegraph, staging through the level).
