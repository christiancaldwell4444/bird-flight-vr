<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Game Brief: Bird Flight (grey-box slice 1)

## In your words
"For our first production, let's make a simple game about flying around a 3D level as a bird, with a focus on making the swooping, gliding, and diving feel enjoyable and intuitive."

**Pitch:** Spread your arms and you are a bird: flap to climb, tuck to dive, pull up to swoop through a ring course. *(inferred (strong))*

**Genre:** VR flight, embodied (arms as wings).

**Controls:** Arms out = glide. Hands together = tuck and dive. Both hands sweep down fast after raising them = flap. Variant A (Wings steer): lower one hand to bank that way, tip both hands down to dive. Variant B (Head steer, after Eagle Flight): tilt your head to bank, look down to dive. Y switches variant, X respawns at the last ring. *(provisional)*

**Question:** Does arm-driven flight feel intuitive within a minute and enjoyable for ten, with no more than mild discomfort (Fast Motion Sickness score 0 to 3 out of 20)?

**Hooks:** Your own arms are the wings; height and speed trade like a real glider, so a dive pays off as a swoop.

## Look and references
- Look: grey-box only. Grey blocks and pillars, a checker grid ground for a sense of speed and height, orange next ring, green passed rings, a small orange beak low in view. No art. *(guessed)*
- References: Eagle Flight (head steering, beak, blinders in turns, fade on collision); Godot XR Tools glide (arm-span glide and flap detection).
- View: 3D first person · Camera: the player's own head; the game only ever turns you left or right, never tilts you.

## First minute
You stand on top of a 120 m tower, the first orange ring below. The text says to spread your arms and flap or tip your hands down. You do, drop off the edge, and the dive picks up speed through ring 1 and 2; pulling up carries you on into the canyon.

## Challenge
From ring 3 the canyon walls and pillars punish a sloppy line; ring 10 threads an arch; ring 11 needs flapping to climb. A crash fades to black and puts you back on the last ring, standing still until you launch.

## Core loop
- Read the next ring, choose dive, glide or flap.
- Trade height for speed and speed for height to reach it.
- Pass it, the next one lights up.

## Goal & fail state
- Pass all 12 rings. A session feels complete when the course is done in one flight; the timer gives a reason to fly it again.
- Crashing costs time only: fade, respawn on the last ring.

## Features
- [x] Flight model with dive, glide, flap, bank and stall recovery
- [x] Arm-wing controls, plus head-steer variant for side-by-side comparison
- [x] 12-ring grey-box course with canyon, arch and towers
- [x] Comfort layer: yaw-only rig, rate limits, vignette in turns and speed changes, beak, fade on crash, still perch
- [x] Desktop keyboard fallback (for QA and quick looks)

## Keep
-

## Avoid
-

## Out of scope
- Any art, audio, music or bird body (slice 2 and later)
- Seated mode, arm-span calibration screen, settings menu
- Score saving, menus, more than one level
- Hand-tracking without controllers

## Build order
1. Fly the course with variant A and B, comfort lint passing (this build).
2. Tune feel from Luna's play (feel sweeps, workflow 4).
3. Visible wings and body (rung 2), then sound.

---
**Kill condition:** if both variants still feel unintuitive or sickening after two tuning rounds, switch to controller-pointing flight (XR Tools flight) as the baseline.

**Who it's for / what they feel:** transformation, furry and therian players who want to feel what it is to be a bird.

**Games you love / don't:** *(not given)*
