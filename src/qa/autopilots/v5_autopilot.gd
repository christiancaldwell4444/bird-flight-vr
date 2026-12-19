# PROTOTYPE - NOT FOR PRODUCTION
# Question: can a player fly v5 through the ring course with their body alone?
# Date: 2026-12-19
extends RefCounted
## QA pilot for v5 that flies with body poses (PosePuppet keys), never intents:
## arms tilt to bank towards the next ring, the head looks up or down towards
## it (in v5-D the hands do), the wings correct the climb, triggers manage speed.

## Seconds since the arms came up: the hands stay level while their resting
## angle is captured.
var _up := 0.0
## The ring being flown to and the seconds spent on it.
var _ring := -1
var _since_ring := 0.0
const CIRCLE_S := 12.0


## Pose steering towards the next ring.
func pose(bird: BirdRig, course: Course, dt: float) -> Dictionary:
	var ctl: V5Controller = bird.controller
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
	# A point inside the tightest turn can only be circled, never reached. When
	# no ring has come for a while, fly straight on until it can be reached, as a
	# person would.
	_since_ring = 0.0 if course.next_ring != _ring or m.perched else _since_ring + dt
	_ring = course.next_ring
	var tightest := speed * speed / (9.8 * tan(deg_to_rad(55.0)) * float(ctl.cfg["turn_tightness"]))
	if _since_ring > CIRCLE_S and absf(err) > 0.5 \
			and Vector2(horiz * sin(absf(err)) - tightest, horiz * cos(err)).length() < tightest * 1.2:
		bank = 0.0
	var arm := 0.0
	if absf(bank) > 0.5:
		arm = signf(bank) * (absf(bank) / 2.0 + 5.0)
	# Look towards the ring's height (head pitch gain 1.3, dead zone 8).
	var want_nose := rad_to_deg(atan2(d.y, maxf(horiz, 1.0))) * 1.5
	want_nose = clampf(want_nose, -45.0, 45.0)
	_up = 0.0 if m.perched else _up + dt
	var hands := 0.0
	var dz := float(ctl.cfg["tilt_deadzone_deg"])
	# Correct the climb actually flown towards the climb wanted.
	if speed > 5.0:
		var flown := rad_to_deg(asin(clampf(m.velocity.y / speed, -1.0, 1.0)))
		var fix := (want_nose / 1.5 - flown) * 0.6
		if ctl.cfg["tilt_wings"]:
			hands = clampf(fix, -20.0, 20.0)
			hands = signf(hands) * (absf(hands) / float(ctl.cfg["wing_pitch_gain"]) + dz) if absf(hands) > 0.5 else 0.0
		else:
			want_nose = clampf(want_nose + fix, -45.0, 45.0)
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
	if ctl.cfg["wings_fly"]:
		hands = signf(want_nose) * (absf(want_nose) / float(ctl.cfg["tilt_nose_gain"]) + dz) if absf(want_nose) > 1.0 else 0.0
		head = 0.0
	if _up < 0.7:
		hands = 0.0
	return {"arms": "out", "spread": spread, "arm_deg": arm, "head_pitch_deg": head, "hand_pitch_deg": hands, "rt": rt, "lt": lt}
