# PROTOTYPE - NOT FOR PRODUCTION
# Question: does trigger flight with arm-spread grip feel natural in VR?
# Date: 2026-12-15
extends RefCounted
## QA bot that flies v2 through the ring course with v2 intents
## (arm and head steering, model pitch, triggers).


## Intent (v2 shape) steering towards the next ring.
func intent(bird: BirdRig, course: Course, _dt: float) -> Dictionary:
	var ctl: V2Controller = bird.controller
	var m := ctl.model
	var target := course.ring_centers[course.next_ring]
	var pos := bird.camera.global_position
	var d := target - pos
	var err := wrapf(Course.heading_to(pos, target) - m.heading, -PI, PI)
	# Arms for the fine turn, the head joins in for big corrections.
	var arm := clampf(-err * 3.0, -1.0, 1.0)
	var head := clampf(-err * 1.6, -1.0, 1.0)
	var horiz := Vector2(d.x, d.z).length()
	var want_deg := rad_to_deg(atan2(d.y, maxf(horiz, 1.0)))
	var pitch := clampf(want_deg / float(m.cfg["max_pitch_deg"]) * 2.0, -1.0, 1.0)
	var speed := m.velocity.length()
	var rt := 1.0 if (m.perched or speed < 16.0 or d.y > 2.0) else 0.0
	var lt := 1.0 if speed < 24.0 else 0.0
	var spread := 0.5
	# Too close to turn onto the ring at speed: brake with full grip, turn, go.
	if not m.perched and horiz < 45.0 and absf(err) > 0.6:
		rt = 0.0
		lt = 0.0
		spread = 1.0
	return {"spread": spread, "arm": arm, "head": head, "pitch": pitch, "lt": lt, "rt": rt}
