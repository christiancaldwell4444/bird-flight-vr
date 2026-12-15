# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends RefCounted
## QA bot that flies v1 through the ring course (moved unchanged from qa_runner).

var _flap_cd := 0.0


## Intent (v1 shape) steering towards the next ring.
func intent(bird: BirdRig, course: Course, dt: float) -> Dictionary:
	var ctl: V1Controller = bird.controller
	var m := ctl.model
	var target := course.ring_centers[course.next_ring]
	var pos := bird.camera.global_position
	var d := target - pos
	var err := wrapf(Course.heading_to(pos, target) - m.heading, -PI, PI)
	var bank := clampf(-err * 2.5, -1.0, 1.0)
	var horiz := Vector2(d.x, d.z).length()
	var want_deg := rad_to_deg(atan2(d.y, maxf(horiz, 1.0)))
	var pitch := want_deg / (float(m.cfg["max_climb_deg"]) if want_deg > 0.0 else float(m.cfg["max_dive_deg"]))
	pitch = clampf(pitch * 1.5, -1.0, 1.0)
	_flap_cd -= dt
	var flap := 0.0
	if m.perched or ((m.speed < 12.0 or (d.y > 0.0 and m.speed < 18.0)) and _flap_cd <= 0.0):
		flap = 1.0
		_flap_cd = 0.8
	if m.perched:
		pitch = -1.0
	return {"spread": 1.0, "bank": bank, "pitch": pitch, "flap": flap}
