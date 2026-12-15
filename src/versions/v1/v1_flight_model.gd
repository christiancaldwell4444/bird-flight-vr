# PROTOTYPE - NOT FOR PRODUCTION
# v1 (frozen): kept unchanged in behaviour so it can run beside newer versions. Do not tune.
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name V1FlightModel
extends RefCounted
## Pure flight model: no engine nodes, so it is unit-testable headless.
##
## The bird moves along a flight path set by heading (yaw) and path pitch.
## Only yaw is ever applied to the player's rig; path pitch changes where the
## bird travels, never how the camera is tilted (ledger C1).
## Diving trades height for speed and climbing trades speed for height, so a
## swoop is "dive, then pull up and coast high".

var cfg: Dictionary
var speed := 0.0
## Radians. 0 faces -Z. Positive yaw_rate turns right, which lowers heading.
var heading := 0.0
var path_pitch := 0.0
var yaw_rate := 0.0
var climb := 0.0
var perched := true
var flap_timer := 0.0
var flap_strength := 0.0
var flap_started := false
var tangential_accel := 0.0
## Seconds of hard acceleration used from the burst budget (ledger C3).
var accel_burst := 0.0
var velocity := Vector3.ZERO


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Unit vector of travel for the current heading and path pitch.
func travel_dir() -> Vector3:
	return Vector3(0, 0, -1).rotated(Vector3.RIGHT, path_pitch).rotated(Vector3.UP, heading)


## Puts the bird on a perch: stationary until the player launches (ledger C8).
func perch(new_heading: float) -> void:
	perched = true
	heading = new_heading
	speed = 0.0
	path_pitch = 0.0
	yaw_rate = 0.0
	climb = 0.0
	flap_timer = 0.0
	tangential_accel = 0.0
	accel_burst = 0.0
	velocity = Vector3.ZERO


## Advances the model by dt. intent keys: spread 0..1, bank -1..1 (+ = right),
## pitch -1..1 (+ = climb), flap 0..1 (a downstroke this tick, else 0).
## Returns the velocity to move the rig by.
func step(intent: Dictionary, dt: float) -> Vector3:
	var spread: float = clampf(float(intent.get("spread", 1.0)), 0.0, 1.0)
	var bank: float = clampf(float(intent.get("bank", 0.0)), -1.0, 1.0)
	var pitch_in: float = clampf(float(intent.get("pitch", 0.0)), -1.0, 1.0)
	var flap: float = clampf(float(intent.get("flap", 0.0)), 0.0, 1.0)
	flap_started = false

	if perched:
		velocity = Vector3.ZERO
		tangential_accel = 0.0
		if spread >= c("launch_spread") and (flap > 0.0 or pitch_in <= -c("launch_pitch")):
			perched = false
			speed = c("launch_speed")
			path_pitch = deg_to_rad(-c("launch_dive_deg"))
		else:
			return velocity

	# A downstroke starts a flap unless one is still running.
	if flap > 0.0 and flap_timer <= 0.0:
		flap_timer = c("flap_duration")
		flap_strength = flap
		flap_started = true

	# Path pitch: commanded by the player, pulled down when tucked or stalling.
	var target_deg := pitch_in * (c("max_climb_deg") if pitch_in > 0.0 else c("max_dive_deg"))
	var tuck := clampf(1.0 - spread / c("tuck_spread"), 0.0, 1.0)
	target_deg -= tuck * c("tuck_dive_deg")
	# Below stall speed the nose drops on its own, so climbing can never hold a bird at min speed.
	var stall := clampf((c("stall_speed") - speed) / (c("stall_speed") - c("min_speed")), 0.0, 1.0)
	target_deg = minf(target_deg, lerpf(c("max_climb_deg"), -c("stall_nose_drop_deg"), stall))
	target_deg = clampf(target_deg, -c("max_dive_deg") - c("tuck_dive_deg"), c("max_climb_deg"))
	path_pitch = move_toward(path_pitch, deg_to_rad(target_deg), deg_to_rad(c("pitch_rate_deg")) * dt)

	# Turning: rate-limited so the rig never jerks (ledger C2).
	var authority := lerpf(c("tuck_turn_authority"), 1.0, spread)
	var target_yaw := bank * deg_to_rad(c("max_turn_rate_deg")) * authority
	yaw_rate = move_toward(yaw_rate, target_yaw, deg_to_rad(c("yaw_accel_deg")) * dt)
	heading -= yaw_rate * dt

	# Speed along the path: gravity, drag, flap thrust, capped (ledger C3).
	var drag_k := lerpf(c("drag_tuck"), c("drag_open"), spread)
	var accel := -c("gravity") * sin(path_pitch) - drag_k * speed * speed
	var envelope := 0.0
	if flap_timer > 0.0:
		var phase := 1.0 - flap_timer / c("flap_duration")
		envelope = sin(PI * clampf(phase, 0.0, 1.0))
		accel += flap_strength * c("flap_thrust") * envelope
		flap_timer -= dt
	if accel > 0.0:
		# Ease into the top speed instead of hitting a wall.
		accel *= clampf((c("max_speed") - speed) / c("soft_max_band"), 0.0, 1.0)
	# Hard speed changes are allowed only in short bursts (ledger C3): once the
	# burst budget is spent the cap drops to a gentle sustained value, and the
	# budget refills slowly while acceleration stays gentle.
	var cap := c("accel_cap") if accel_burst < c("accel_burst_s") else c("accel_sustained")
	accel = clampf(accel, -cap, cap)
	if absf(accel) > c("accel_sustained"):
		accel_burst += dt
	else:
		accel_burst = maxf(0.0, accel_burst - dt * c("accel_burst_recover"))
	var new_speed := clampf(speed + accel * dt, c("min_speed"), c("max_speed"))
	tangential_accel = (new_speed - speed) / dt
	speed = new_speed

	# Vertical extra: gentle sink, smooth lift while a flap runs.
	var target_climb := flap_strength * c("flap_lift") * envelope - c("sink_rate")
	climb = move_toward(climb, target_climb, c("climb_accel") * dt)

	velocity = travel_dir() * speed + Vector3.UP * climb
	return velocity
