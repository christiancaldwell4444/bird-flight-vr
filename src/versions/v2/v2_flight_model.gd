# PROTOTYPE - NOT FOR PRODUCTION
# Question: does trigger flight with arm-spread grip feel natural in VR?
# Date: 2026-12-15
class_name V2FlightModel
extends RefCounted
## v2 "air grip" flight: a free 3D velocity, no engine nodes (unit-testable).
##
## The model faces heading (yaw) and model pitch (-90 nose down .. +90 nose up).
## Only yaw is ever applied to the player's rig; model pitch steers where the
## thrust and drag act, never how the camera is tilted (ledger C1).
## - Level or nose-up idle flight holds height; nose down dives with gravity,
##   nose up costs speed (a swoop trades speed for height).
## - Right trigger thrusts towards where you look and the model's front,
##   plus a lift along the model's up.
## - Air resistance slows you to a stop; grip (arm spread) makes it stronger
##   and the left trigger removes it along the model's front (glide).
## - Lateral speed the air removes is partly turned forward (carving).

var cfg: Dictionary
var velocity := Vector3.ZERO
## Radians. 0 faces -Z. Positive yaw_rate turns right, which lowers heading.
var heading := 0.0
var yaw_rate := 0.0
## Model pitch, radians, + = nose up.
var pitch := 0.0
var perched := true
## Speed change this tick, m/s per second (C3).
var tangential_accel := 0.0


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Unit vector the model faces.
func forward() -> Vector3:
	return Vector3(0, 0, -1).rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading)


## Unit vector out of the model's back (perpendicular to its front).
func up() -> Vector3:
	return Vector3.UP.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading)


## Stationary on a perch until the right trigger is pulled (C8).
func perch(new_heading: float) -> void:
	perched = true
	heading = new_heading
	yaw_rate = 0.0
	pitch = 0.0
	velocity = Vector3.ZERO
	tangential_accel = 0.0


## Starts flying level and straight at speed (QA set-ups).
func start_flying(speed: float) -> void:
	perched = false
	velocity = forward() * speed


## One tick. turn -1..1 (+ = right), pitch_in -1..1 (+ = nose up),
## spread 0..1, lt and rt 0..1, look = head forward in rig space,
## rest 0..1 = arms down by the sides (air brake as at full grip: hover).
## Returns the world velocity.
func step(turn: float, pitch_in: float, spread: float, lt: float, rt: float, look: Vector3, dt: float, rest: float = 0.0) -> Vector3:
	if perched:
		tangential_accel = 0.0
		velocity = Vector3.ZERO
		if rt >= c("launch_rt"):
			perched = false
		else:
			return velocity

	# Yaw, rate- and acceleration-limited (C2).
	var target_yaw := clampf(turn, -1.0, 1.0) * deg_to_rad(c("max_turn_rate_deg"))
	yaw_rate = move_toward(yaw_rate, target_yaw, deg_to_rad(c("yaw_accel_deg")) * dt)
	heading -= yaw_rate * dt

	# Model pitch follows the hands, rate-limited.
	var target_pitch := clampf(pitch_in, -1.0, 1.0) * deg_to_rad(c("max_pitch_deg"))
	pitch = move_toward(pitch, target_pitch, deg_to_rad(c("pitch_rate_deg")) * dt)

	var f := forward()
	var u := up()
	var grip := clampf(spread, 0.0, 1.0)
	var strength := grip / c("strength_half_spread")
	var speed0 := velocity.length()

	# Gravity along the model's front: pulls a dive, brakes a climb.
	var a := Vector3.ZERO
	if f.y < 0.0:
		a += f * (c("gravity") * c("dive_gravity_scale") * -f.y)
	else:
		a -= f * (c("gravity") * c("climb_gravity_scale") * f.y)

	if rt > 0.0:
		var world_look := look.rotated(Vector3.UP, heading)
		var tdir := world_look + f
		tdir = tdir.normalized() if tdir.length() > 1e-3 else f
		var fwd_part := tdir * (c("thrust_fwd") * (1.0 - c("thrust_nose_up_loss") * maxf(0.0, f.y)))
		a += (fwd_part + u * c("thrust_up")) * (rt * strength)

	# Soft top speed: pushes along the velocity fade out near max_speed.
	if speed0 > 0.01:
		var dir := velocity / speed0
		var along := a.dot(dir)
		if along > 0.0:
			var room := clampf((c("max_speed") - speed0) / c("soft_max_band"), 0.0, 1.0)
			a -= dir * along * (1.0 - room)

	var v := velocity + a * dt

	# Air resistance: forward axis (left trigger removes it), lateral axes carve.
	var vf := v.dot(f)
	var vp := v - f * vf
	# Arms down by the sides brake like full grip, so neutral settles into a hover.
	var brake := maxf(grip, clampf(rest, 0.0, 1.0))
	var kf := c("drag_fwd") * brake * brake * (1.0 - clampf(lt, 0.0, 1.0))
	var kl := c("drag_lateral") * maxf(brake, c("drag_lateral_floor"))
	var vf2 := vf * exp(-kf * dt)
	var vp2 := vp * exp(-kl * dt)
	if vf2 >= 0.0:
		vf2 += (vp.length() - vp2.length()) * c("carve_redirect")
	v = f * vf2 + vp2
	var s := v.length()
	if s > 0.0:
		v -= v / s * minf(s, c("drag_quad") * s * s * dt)

	# Speed changes are capped (C3).
	var s1 := v.length()
	var max_ds := c("accel_cap") * dt
	if s1 > 1e-6 and absf(s1 - speed0) > max_ds:
		v = v / s1 * maxf(0.0, speed0 + signf(s1 - speed0) * max_ds)
	tangential_accel = (v.length() - speed0) / dt
	velocity = v
	return velocity
