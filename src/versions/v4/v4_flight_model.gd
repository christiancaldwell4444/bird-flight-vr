# PROTOTYPE - NOT FOR PRODUCTION
# Question: does banking a real wing lift feel like gliding in VR?
# Date: 2026-12-15
class_name V4FlightModel
extends RefCounted
## v4 "lift turn" flight. No engine nodes, so it is unit-testable.
##
## Rolling never turns the bird by itself. A bank tilts the wings' lift, its
## sideways part curves the VELOCITY, and the nose then swings round to the new
## airflow like a weathervane:
##   lift available  L = g * (V / stall_speed)^2 * area(spread)
##   sideways pull   a = min(g * tan(bank), L * sin(bank))
##   path turn rate  a / V  (so g * tan(bank) / V once there is enough lift,
##                   next to nothing when slow, nothing at a standstill)
##   nose            turns towards the path at a rate growing with airspeed
## In the vertical the path follows the nose the same way, through lift.
## Only the nose heading is ever applied to the player's rig (ledger C1).
##
## Data flags make the variants (data/v4/flight_tuning.json):
##   glide_default  false: spread arms brake, left trigger glides (as v3)
##                  true:  spread arms glide, left trigger is the air brake
##   true_glide     false: idle flapping holds height when level or nose-up
##                  true:  real gravity against real lift (sink, stall, zoom)

const G := 9.8

var cfg: Dictionary
var velocity := Vector3.ZERO
## Nose heading, radians. 0 faces -Z. Positive yaw_rate turns right, which lowers heading.
var heading := 0.0
var yaw_rate := 0.0
## Nose pitch, radians, + = nose up.
var pitch := 0.0
## Bank, radians, + = right wing down.
var bank := 0.0
var rudder := 0.0
var perched := true
## Speed change this tick, m/s per second (C3).
var tangential_accel := 0.0
## Instrument values from the last tick.
var thrust_level := 0.0
var brake_level := 0.0
## Lift the wings could make and the lift this flight needs, in g.
var lift_available := 0.0
var lift_needed := 1.0
## Sideslip, radians, + = the bird slides to the left of its nose.
var slip := 0.0
## Turn rate of the path (velocity), radians per second, + = right.
var path_turn := 0.0
## Felt load in g (1 = straight and level).
var g_load := 1.0
## Hover share 0..1 (arms down).
var rest_level := 0.0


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
	for k in ["yaw_rate", "pitch", "bank", "rudder", "tangential_accel", "thrust_level", "brake_level",
			"lift_available", "slip", "path_turn", "rest_level"]:
		set(k, 0.0)
	g_load = 1.0
	lift_needed = 1.0
	velocity = Vector3.ZERO


## Starts flying level and straight at speed (QA set-ups).
func start_flying(speed: float) -> void:
	perched = false
	velocity = forward() * speed


## Copies all flight state from another v4 model (mid-air variant switch).
func copy_state(o: V4FlightModel) -> void:
	for k in ["velocity", "heading", "yaw_rate", "pitch", "bank", "rudder", "perched", "tangential_accel",
			"thrust_level", "brake_level", "lift_available", "lift_needed", "slip", "path_turn", "g_load", "rest_level"]:
		set(k, o.get(k))


## First-order approach of x towards target with time constant tau, snapping
## when close so a still input gives exactly still output.
static func follow(x: float, target: float, tau: float, max_rate: float, dt: float) -> float:
	var nx := x + (target - x) * (1.0 - exp(-dt / maxf(tau, 1e-4)))
	nx = move_toward(x, nx, max_rate * dt)
	return target if absf(nx - target) < 1e-6 else nx


## Heading of a velocity (same convention as heading); fallback when it has none.
static func path_heading(v: Vector3, fallback: float) -> float:
	return atan2(-v.x, -v.z) if Vector2(v.x, v.z).length() > 0.05 else fallback


## Sideways pull of the tilted lift, m/s2, + = right. avail = lift available, m/s2.
func side_pull(avail: float) -> float:
	return minf(G * tan(absf(bank)), avail * sin(absf(bank))) * signf(bank)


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
	var glide_default := bool(cfg["glide_default"])
	var true_glide := bool(cfg["true_glide"])
	var grip := clampf(float(ctl["spread"]), 0.0, 1.0)
	var rest := clampf(float(ctl.get("rest", 0.0)), 0.0, 1.0)
	rest_level = rest

	var v0 := velocity
	var speed0 := v0.length()
	var area := lerpf(c("area_min"), 1.0, grip)
	# Lift available as an acceleration: only air met nose-on makes lift.
	var airspeed := maxf(v0.dot(forward()), 0.0)
	var avail := G * pow(airspeed / c("stall_speed"), 2.0) * area

	# Attitude: bank fast, nose slow, rudder slow.
	var bt := deg_to_rad(clampf(float(ctl["bank_target_deg"]), -c("max_bank_deg"), c("max_bank_deg")))
	bank = follow(bank, bt, c("roll_tau_s"), deg_to_rad(c("roll_rate_max_deg")), dt)
	var pt := deg_to_rad(clampf(float(ctl["pitch_target_deg"]), -c("max_pitch_deg"), c("max_pitch_deg")))
	if true_glide:
		# Too slow to fly: the nose sinks by itself, which brings the speed back.
		pt -= deg_to_rad(c("stall_nose_drop_deg")) * (1.0 - clampf(avail / G, 0.0, 1.0)) * (1.0 - maxf(rt, rest))
	pitch = follow(pitch, pt, c("pitch_tau_s"), deg_to_rad(c("pitch_slew_deg")), dt)
	rudder = follow(rudder, deg_to_rad(float(ctl["rudder_deg_s"])), c("rudder_tau_s"), INF, dt)

	lift_available = avail / G
	lift_needed = 1.0 / cos(bank)

	# 1. Sideways: the tilted lift curves the path, the rudder nudges it.
	var max_turn := deg_to_rad(c("max_turn_rate_deg"))
	var side := side_pull(avail)
	var turn := clampf(side / maxf(speed0, 1.0) + rudder, -max_turn, max_turn)
	var v := v0.rotated(Vector3.UP, -turn * dt)

	# 2. Vertical: lift swings the path towards where the nose points. A true
	# glider flies a little below its nose (glide angle, steeper when slow or tucked).
	var climb_now := asin(clampf(v.y / speed0, -1.0, 1.0)) if speed0 > 0.05 else 0.0
	# Flapping lifts the path a little above the nose.
	var climb_want := pitch + deg_to_rad(c("flap_climb_deg")) * rt
	if true_glide:
		climb_want -= deg_to_rad(c("glide_angle_deg")) * pow(c("glide_speed") / maxf(speed0, 10.0), 2.0) / area \
			* (1.0 - rest) * (1.0 - rt)
	var flap := maxf(rt, rest) if true_glide else 1.0
	var support := 1.0
	if true_glide:
		support = minf(1.0, minf(maxf(lift_available * cos(bank), rt), cos(bank) / cos(deg_to_rad(c("bank_hold_deg")))))
		support = lerpf(support, 1.0, rest)
	var normal := 0.0
	if speed0 > 0.5:
		var rate := minf(c("path_follow_per_ms") * speed0 * area, c("path_follow_max"))
		var room := minf(c("pull_max"), maxf(avail * cos(bank) - G * support * float(true_glide), 0.0))
		normal = clampf((climb_want - climb_now) * rate * speed0, -minf(c("pull_max"), avail), room)
		var swing := normal / speed0 * dt
		var azimuth := path_heading(v, heading)
		var climb_new := clampf(climb_now + swing, -PI * 0.499, PI * 0.499)
		v = Vector3(-sin(azimuth) * cos(climb_new), sin(climb_new), -cos(azimuth) * cos(climb_new)) * speed0

	# 3. Forces that change speed.
	var f := forward()
	var u := up()
	var a := Vector3.ZERO
	if true_glide:
		# Gravity, less the part the lift carries (lift acts square to the airflow,
		# so only gravity along the path is left: height and speed trade freely).
		var d := v / maxf(speed0, c("lift_min_speed"))
		a += Vector3(0, -G, 0) + (Vector3.UP - d * d.y) * (G * support)
		# Wings held flat against a fall: the stalled bird mushes down, never drops.
		# (Square to the nose but not to the bank, so a stalled bird never slews.)
		var back := Vector3.UP.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, heading)
		var w := v.dot(back)
		var fall := c("fall_speed_open") / sqrt(area)
		a -= back * (G * (1.0 - support) * w * absf(w) / (fall * fall))
	else:
		# Idle flapping holds height: nose down pulls along the front, nose up costs
		# speed (never pushes the bird backwards).
		if f.y < 0.0:
			a += f * (G * c("dive_gravity_scale") * -f.y)
		else:
			a -= f * (G * c("climb_gravity_scale") * f.y * clampf(v.dot(f) / 3.0, 0.0, 1.0))
		a.y -= c("bank_sink_accel") * smoothstep(deg_to_rad(c("bank_sink_from_deg")), deg_to_rad(c("max_bank_deg")), absf(bank))
	var strength := clampf(grip / c("strength_half_spread"), c("strength_min"), c("strength_max"))
	thrust_level = rt * strength / c("strength_max")
	if rt > 0.0:
		var th := deg_to_rad(c("thrust_angle_deg"))
		# Flapping pushes less the faster the bird already flies.
		var fade := 1.0 - clampf(inverse_lerp(c("thrust_full_to_speed"), c("thrust_zero_speed"), speed0), 0.0, 1.0)
		a += (f * cos(th) + u * sin(th)) * (c("thrust") * rt * strength * fade)
	if speed0 > 0.01:
		var dir := v / speed0
		var along := a.dot(dir)
		if along > 0.0:
			a -= dir * along * (1.0 - clampf((c("max_speed") - speed0) / c("soft_max_band"), 0.0, 1.0))
	v += a * dt

	# 4. Air resistance.
	var brake := maxf(lt, rest) if glide_default else maxf(grip, rest)
	brake_level = brake * brake * (1.0 if glide_default else 1.0 - lt)
	v *= exp(-c("drag_brake") * brake_level * dt)
	var s := v.length()
	if s > 0.0:
		var drag := c("drag_quad") * s * s
		if true_glide:
			drag += c("drag_induced") / pow(maxf(s, c("stall_speed")), 2.0) * pow(cos(climb_now), 2.0) * (1.0 - rest)
		v -= v / s * minf(s, drag * dt)
	# Flapping steadies a slow bird: drift across its nose dies out. Gone at flying speed.
	var slow := 1.0 - smoothstep(c("steady_from_speed"), c("steady_to_speed"), speed0)
	var across := v - f * v.dot(f)
	v -= across * (1.0 - exp(-c("steady_rate") * slow * flap * dt))
	if v.length() < c("stop_speed") and a.length() < 0.5:
		v = Vector3.ZERO

	# The path never turns faster than the view may (C2).
	if Vector2(v.x, v.z).length() > 2.0 and Vector2(v0.x, v0.z).length() > 2.0:
		var dh := wrapf(path_heading(v, heading) - path_heading(v0, heading), -PI, PI)
		if absf(dh) > max_turn * dt:
			v = v.rotated(Vector3.UP, signf(dh) * max_turn * dt - dh)
		path_turn = -clampf(dh / dt, -max_turn, max_turn)
	else:
		path_turn = 0.0
	# Speed changes are capped (C3).
	var s1 := v.length()
	var max_ds := c("accel_cap") * dt
	if s1 > 1e-6 and absf(s1 - speed0) > max_ds:
		v = v / s1 * maxf(0.0, speed0 + signf(s1 - speed0) * max_ds)
	tangential_accel = (v.length() - speed0) / dt
	velocity = v
	g_load = sqrt(pow(support * cos(climb_now) + normal / G, 2.0) + pow(side / G, 2.0))

	# 5. The nose swings towards the airflow, harder the faster the bird flies.
	slip = wrapf(path_heading(v, heading) - heading, -PI, PI)
	if absf(slip) < 1e-4:
		slip = 0.0
	var vane := minf(c("weathervane_per_ms") * maxf(v.dot(forward()), 0.0), c("weathervane_max"))
	var target_yaw := clampf(rudder - slip * vane, -max_turn, max_turn)
	yaw_rate = move_toward(yaw_rate, target_yaw, deg_to_rad(c("yaw_accel_deg")) * dt)
	heading -= yaw_rate * dt
	return velocity
