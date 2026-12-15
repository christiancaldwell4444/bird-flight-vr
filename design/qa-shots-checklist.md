<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Screenshot checklist (sight layer)

The agent checks each shot in `qa-out/shots/` against these lines and writes yes, no or unsure. A model's look is a hint, never the only gate: any "no" is confirmed by Luna before it blocks.

| Shot | Must show |
|---|---|
| 01_perch_start | Black beak low in view; version line at the top; version list on the left with the current version marked (>) and controls card on the right, neither covering the centre ring nor each other; first orange ring clearly visible ahead and below; launch hint readable; ground grid gives a sense of height |
| 02_canyon_entry | Both canyon walls visible; next ring readable against the walls |
| 03_arch_approach | Arch and the ring under it both visible; gap obviously flyable |
| 04_hard_turn_vignette | Dark ring at the edges, centre clear; HUD still readable |
| 05_crash_fade_half | Scene about half dimmed to black evenly |
| 06_final_ring | Final ring visible above; far tower readable as a landmark |
| 07_instruments | Version line on top; HDG and RING above the centre; SPEED with its bar (red stall and top marks) left; ALT, V/S, ENERGY, GLIDE RATIO with two bars right; attitude dial with slip string, controls and bank/nose (asked) below; TURN, RADIUS, SLIP, LOAD, LIFT with the lift bar bottom right. No text over other text. Dial horizon tilted for a right bank (right end raised) and below centre (nose up), orange asked-for line steeper. Cyan nose line, magenta look line, green path marker with wind strokes, green predicted path curving right, orange arrow pointing right to the orange diamond |
| 08_warnings | STALL warning large and red under the centre ring, STALLED above it; speed bar orange below its red stall mark; lift bar orange below its white needed mark; sink bar orange below the middle |
| All | No missing geometry, no pink or black missing-material surfaces, no z-fighting on the ground |

## Crow asset (`qa-out/assets/crow/shots/`, from `tools/asset.sh crow`)

| Shot | Must show |
|---|---|
| 01_three_quarter_glide | Reads as a crow at a glance: blue-black, stout beak, five splayed primaries per wing, rounded tail |
| 02_top_silhouette | Symmetric wings; wingspan about twice the body length; fingered tips; fan tail, not a wedge |
| 03_side_perch | Wings folded along the back, legs down, three toes forward and one back; nothing through the body |
| 04_front_glide | Slight upward dihedral; wings level with each other |
| 05_flap_up / 06_flap_down | Clear up and down extremes of the wingbeat; wings never pass through the body |
| 07_dive | Wings swept back and narrower than in glide |
| 08_head_closeup | Eye visible, beak black and straight with only the tip curving, bristles over the beak base |
| All | No holes, no stray triangles, no white or pink surfaces, form readable despite the dark colour |
