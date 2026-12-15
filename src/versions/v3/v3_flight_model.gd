# PROTOTYPE - NOT FOR PRODUCTION
# Question: does RC-plane-style flight (arms roll, head points the nose) feel natural in VR?
# Date: 2026-12-15
class_name V3FlightModel
extends RefCounted
## v3 "RC bird" flight: full attitude (heading, nose pitch, bank) and a free 3D
## velocity. No engine nodes, so it is unit-testable.
##
## Only heading is ever applied to the player's rig (ledger C1): nose pitch and
## bank are the bird's own state, shown on the instruments, never on the view.
## - Bank follows its target quickly; turning comes from bank like a plane:
##   yaw rate = g_turn * tan(bank) / max(speed, turn_speed_ref), plus a small
##   slow rudder from the head. Velocity turns with the heading (coordinated).
## - Nose pitch follows its target slowly.
## - Right trigger thrusts along the bird's front tilted thrust_angle_deg up in
##   its own frame (leans with bank).
## - Air grip, glide and gravity along the front as in v2 (copied, not shared).

var cfg: Dictionary
var velocity := Vector3.ZERO
## Radians. 0 faces -Z. Positive yaw_rate turns right, which lowers heading.
var heading := 0.0
var yaw_rate := 0.0
## Nose pitch, radians, + = nose up.
var pitch := 0.0
## Bank, radians, + = right wing down (turns right).
var bank := 0.0
## Smoothed head rudder, radians per second, + = right.
var rudder := 0.0
var perched := true
## Speed change this tick, m/s per second (C3).
var tangential_accel := 0.0
## Instrument values from the last tick, 0..1.
var thrust_level := 0.0
var brake_level := 0.0


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Unit vector the bird's nose points along.
func forward() -> Vector3:
	return Vector3(0, 0, -1).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading)


## Unit vector out of the bird's back, leaning with bank.
func up() -> Vector3:
	return Vector3(sin(bank), cos(bank), 0).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading)


## Stationary on a perch until the right trigger is pulled (C8).
func perch(new_heading: float) -> void:
	perched = true
	heading = new_heading
	yaw_rate = 0.0
	pitch = 0.0
	bank = 0.0
	rudder = 0.0
	velocity = Vector3.ZERO
	tangential_accel = 0.0
	thrust_level = 0.0
	brake_level = 0.0


## Starts flying level and straight at speed (QA set-ups).
func start_flying(speed: float) -> void:
	perched = false
	velocity = forward() * speed


## First-order approach of x towards target with time constant tau, snapping
## when close so a still input gives exactly still output.
static func follow(x: float, target: float, tau: float, max_rate: float, dt: float) -> float:
	var nx := x + (target - x) * (1.0 - exp(-dt / maxf(tau, 1e-4)))
	nx = move_toward(x, nx, max_rate * dt)
	return target if absf(nx - target) < 1e-6 else nx


## One tick. ctl: bank_target_deg, pitch_target_deg, rudder_deg_s (+ = right),
## spread, lt, rt, rest (0..1). Returns the world velocity.
func step(ctl: Dictionary, dt: float) -> Vector3:
	var rt := clampf(float(ctl["rt"]), 0.0, 1.0)
	var lt := clampf(float(ctl["lt"]), 0.0, 1.0)
	if perched:
		tangential_accel = 0.0
		velocity = Vector3.ZERO
		if rt >= c("launch_rt"):
			perched = false
		else:
			return velocity

	# Attitude: bank fast, nose slow, rudder slow.
	var bt := deg_to_rad(clampf(float(ctl["bank_target_deg"]), -c("max_bank_deg"), c("max_bank_deg")))
	bank = follow(bank, bt, c("roll_tau_s"), deg_to_rad(c("roll_rate_max_deg")), dt)
	var pt := deg_to_rad(clampf(float(ctl["pitch_target_deg"]), -c("max_pitch_deg"), c("max_pitch_deg")))
	pitch = follow(pitch, pt, c("pitch_tau_s"), deg_to_rad(c("pitch_slew_deg")), dt)
	rudder = follow(rudder, deg_to_rad(float(ctl["rudder_deg_s"])), c("rudder_tau_s"), INF, dt)

	# Yaw from bank (coordinated turn) plus rudder, rate- and acceleration-limited (C2).
	var speed0 := velocity.length()
	var bank_turn := c("turn_g") * tan(bank) / maxf(speed0, c("turn_speed_ref"))
	var max_yaw := deg_to_rad(c("max_turn_rate_deg"))
	var target_yaw := clampf(bank_turn + rudder, -max_yaw, max_yaw)
	yaw_rate = move_toward(yaw_rate, target_yaw, deg_to_rad(c("yaw_accel_deg")) * dt)
	heading -= yaw_rate * dt
	velocity = velocity.rotated(Vector3.UP, -yaw_rate * dt)

	var f := forward()
	var u := up()
	var grip := clampf(float(ctl["spread"]), 0.0, 1.0)
	var rest := clampf(float(ctl.get("rest", 0.0)), 0.0, 1.0)

	# Gravity along the front: pulls a dive, brakes a climb; level holds height.
	var a := Vector3.ZERO
	if f.y < 0.0:
		a += f * (c("gravity") * c("dive_gravity_scale") * -f.y)
	else:
		a -= f * (c("gravity") * c("climb_gravity_scale") * f.y)

	# Thrust: along the front, tilted up in the bird's own frame.
	var strength := clampf(grip / c("strength_half_spread"), c("strength_min"), c("strength_max"))
	thrust_level = rt * strength / c("strength_max")
	if rt > 0.0:
		var th := deg_to_rad(c("thrust_angle_deg"))
		a += (f * cos(th) + u * sin(th)) * (c("thrust") * rt * strength)

	# Steep bank costs a little height unless the player pulls up.
	a.y -= c("bank_sink_accel") * smoothstep(deg_to_rad(c("bank_sink_from_deg")), deg_to_rad(c("max_bank_deg")), absf(bank))

	# Soft top speed: pushes along the velocity fade out near max_speed.
	if speed0 > 0.01:
		var dir := velocity / speed0
		var along := a.dot(dir)
		if along > 0.0:
			var room := clampf((c("max_speed") - speed0) / c("soft_max_band"), 0.0, 1.0)
			a -= dir * along * (1.0 - room)

	var v := velocity + a * dt

	# Air resistance (as v2): forward axis (left trigger removes it), other axes carve.
	var vf := v.dot(f)
	var vp := v - f * vf
	var brake := maxf(grip, rest)
	var kf := c("drag_fwd") * brake * brake * (1.0 - lt)
	brake_level = brake * brake * (1.0 - lt)
	var kl := c("drag_lateral") * maxf(brake, c("drag_lateral_floor"))
	var vf2 := vf * exp(-kf * dt)
	var vp2 := vp * exp(-kl * dt)
	if vf2 >= 0.0:
		vf2 += (vp.length() - vp2.length()) * c("carve_redirect")
	v = f * vf2 + vp2
	var s := v.length()
	if s > 0.0:
		v -= v / s * minf(s, c("drag_quad") * s * s * dt)
	# Settle to an exact stop when nothing pushes (hover holds position).
	if v.length() < c("stop_speed") and a.length() < 0.5:
		v = Vector3.ZERO

	# Speed changes are capped (C3).
	var s1 := v.length()
	var max_ds := c("accel_cap") * dt
	if s1 > 1e-6 and absf(s1 - speed0) > max_ds:
		v = v / s1 * maxf(0.0, speed0 + signf(s1 - speed0) * max_ds)
	tangential_accel = (v.length() - speed0) / dt
	velocity = v
	return velocity
