<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Game Brief: Bird Flight (grey-box slice 1)

## In your words
"For our first production, let's make a simple game about flying around a 3D level as a bird, with a focus on making the swooping, gliding, and diving feel enjoyable and intuitive."

**Pitch:** Spread your arms and you are a bird: flap to climb, tuck to dive, pull up to swoop through a ring course. *(inferred (strong))*

**Genre:** VR flight, embodied (arms as wings).

**Controls (v4, current; three variants):** Face where you want to go: that is the bird's front. Right trigger = fly, mostly forward and a little up. Arm tilt = bank, and the bank curves your path like a glider: the slower you are the less it does. Head = slowly points the nose, up to climb, down to dive. Arms down = hover. A: hold the left trigger to glide, arms wide brake. B: gliding is the default, the left trigger is the air brake. C: as B, with real gravity and lift. Y / B = next / previous version, at any moment; X respawns at the last ring. v2 and v3 are kept for comparison.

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
- [x] Version list in game: current iteration plus the previous two (v2, v3, v4-A/B/C), with a version line always on the instruments and a controls card on the perch
- [x] v4 "lift turn" flight in three variants: banking curves the path through lift (default v4-A)
- [x] Information catalogue (`data/hud_catalogue.json`): every kind of information that helps a flier, 37 shown, 9 planned, each with an idea for a diegetic form
- [x] v3 "RC bird" flight: arm tilt rolls, turning from bank; the head slowly points the nose and adds a little yaw; thrust forward and 30 degrees up; glide, grip and hover as v2 (default version; v1 and v2 kept)
- [x] Flight instruments for every version (cockpit-fixed): speed, altitude, vertical speed, heading, thrust, air brake, glide, wings, bank, nose, attitude, horizon, nose/look/flight-path markers, forward ring and recentre
- [x] QA with simulated bodies through the real pose reading, a written control spec, planted-defect canaries; play sessions logged locally for a scan
- [x] v2 air-grip flight: trigger thrust and glide, arm-spread grip and hover, blended arm and head steering with a rate kick, fast dives, swoops that climb

## Keep
- Arms outstretched: the soaring, gliding sensation of wings (playtest 1).
- The beak as a fixed reference; now black, towards a crow (playtest 1).
- The instruments: excellent, keep developing them (playtest 3).
- Arms down by the sides, head forward = a still hover that never turns (playtest 2).

## Avoid
- Flapping the arms to fly: tiring, little space, the main source of queasiness (playtest 1).

## Out of scope
- Any art, audio, music or bird body (slice 2 and later)
- Seated mode, arm-span calibration screen, settings menu
- Score saving, menus, more than one level
- Hand-tracking without controllers

## Build order
1. Fly the course with variant A and B, comfort lint passing (this build).
2. Tune feel from Luna's play (feel sweeps, workflow 4). Iteration 2 (v2) done from playtest 1; iteration 3 (v3, RC bird) from playtest 2; iteration 4 (v4, lift turn, three variants) from playtest 3; playtest 4 next. After that, turn the useful readouts into diegetic signs. Later, more bird-like: stall and speed-dependent control authority.
3. Visible wings and body (rung 2): a modelled crow, Blender asset workflow in its own thread; then sound.
4. After the grey-box settles: back to planning, a full project interview for the whole game's vision.

---
**Kill condition:** if both variants still feel unintuitive or sickening after two tuning rounds, switch to controller-pointing flight (XR Tools flight) as the baseline.

**Who it's for / what they feel:** transformation, furry and therian players who want to feel what it is to be a bird.

**Games you love / don't:** *(not given)*
