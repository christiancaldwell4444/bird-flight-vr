# PROTOTYPE - NOT FOR PRODUCTION
# Question: can a player fly v4 through the ring course with their body alone?
# Date: 2026-12-15
extends RefCounted
## QA pilot for v4 that flies with body poses (PosePuppet keys), never intents:
## arms tilt to bank towards the next ring, the head looks up or down towards
## it, triggers manage speed.


## Pose steering towards the next ring.
func pose(bird: BirdRig, course: Course, _dt: float) -> Dictionary:
	var ctl: V4Controller = bird.controller
	var m := ctl.model
	var c := course.ring_centers[course.next_ring]
	var n := course.ring_normals[course.next_ring]
	var pos := bird.camera.global_position
	# Rings are passed along their normal: line up on a point before the ring
	# first when we are beside it, past it, or too close to turn in.
	var along := (pos - c).dot(n)
	var off := ((pos - c) - n * along).length()
	var target := c
	if along > 2.0 or (along > -25.0 and off > 20.0):
		target = c - n * 40.0
	var d := target - pos
	var horiz := Vector2(d.x, d.z).length()
	var err := wrapf(Course.heading_to(pos, target) - m.heading, -PI, PI)
	var speed := m.velocity.length()
	# Wanted turn rate -> bank (coordinated turn) -> arm angle (gain 2, dead zone 5).
	var want_yaw := clampf(-err * 1.2, -0.8, 0.8)
	var bank := rad_to_deg(atan(want_yaw * maxf(speed, 15.0) / 9.8))
	bank = clampf(bank, -55.0, 55.0)
	var arm := 0.0
	if absf(bank) > 0.5:
		arm = signf(bank) * (absf(bank) / 2.0 + 5.0)
	# Look towards the ring's height (head pitch gain 1.3, dead zone 8).
	var want_nose := rad_to_deg(atan2(d.y, maxf(horiz, 1.0))) * 1.5
	want_nose = clampf(want_nose, -45.0, 45.0)
	# Correct the climb actually flown towards the climb wanted.
	if speed > 5.0:
		var flown := rad_to_deg(asin(clampf(m.velocity.y / speed, -1.0, 1.0)))
		want_nose = clampf(want_nose + (want_nose / 1.5 - flown) * 0.6, -45.0, 45.0)
	var head := 0.0
	if absf(want_nose) > 1.0:
		head = signf(want_nose) * (absf(want_nose) / 1.3 + 8.0)
	var rt := 1.0 if (m.perched or speed < 16.0 or d.y > 2.0) else 0.0
	var lt := 1.0 if speed < 22.0 else 0.0
	var spread := 0.5
	if ctl.cfg["glide_default"]:
		# Open arms glide; the left trigger brakes.
		rt = 1.0 if (m.perched or speed < 17.0 or (d.y > 2.0 and speed < 22.0)) else 0.0
		lt = clampf((speed - 24.0) / 8.0, 0.0, 1.0)
		spread = 0.8
	return {"arms": "out", "spread": spread, "arm_deg": arm, "head_pitch_deg": head, "rt": rt, "lt": lt}
