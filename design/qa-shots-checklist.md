<!-- PROTOTYPE - NOT FOR PRODUCTION -->
# Screenshot checklist (sight layer)

The agent checks each shot in `qa-out/shots/` against these lines and writes yes, no or unsure. A model's look is a hint, never the only gate: any "no" is confirmed by Luna before it blocks.

| Shot | Must show |
|---|---|
| 01_perch_start | Black beak low in view; version list readable ahead with the current version marked (>); first orange ring clearly visible ahead and below; launch hint text readable; ground grid gives a sense of height |
| 02_canyon_entry | Both canyon walls visible; next ring readable against the walls |
| 03_arch_approach | Arch and the ring under it both visible; gap obviously flyable |
| 04_hard_turn_vignette | Dark ring at the edges, centre clear; HUD still readable |
| 05_crash_fade_half | Scene about half dimmed to black evenly |
| 06_final_ring | Final ring visible above; far tower readable as a landmark |
| 07_instruments | Instruments readable at headset size: SPEED left, ALT and V/S right, HDG above, THRUST / AIR BRAKE / GLIDE / WINGS and BANK / NOSE below, legend at the bottom. Forward ring centred; attitude dial horizon tilted for a right bank (right end raised) and below centre (nose up). Cyan nose line with bird symbol banked right, magenta look line, green flight-path circle, faint horizon at eye level |
| All | No missing geometry, no pink or black missing-material surfaces, no z-fighting on the ground |
