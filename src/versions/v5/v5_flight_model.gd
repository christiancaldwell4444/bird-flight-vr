# PROTOTYPE - NOT FOR PRODUCTION
# Question: does tilting the controllers feel like pitching your wings?
# Date: 2026-12-19
class_name V5FlightModel
extends V4FlightModel
## v4-C's flight with wings that pitch separately from the body. step() is v4's
## (frozen there) with the three lines that use wing_pitch; with level wings and
## v4-C's tuning it is v4-C exactly (tests/test_v5_flight.gd holds it to that).

## Pitch of the wings against the body, radians, + = leading edges up.
var wing_pitch := 0.0
## Part of the nose angle that comes from the stall droop, radians (quick_nose only).
var droop := 0.0


func perch(new_heading: float) -> void:
	super.perch(new_heading)
	wing_pitch = 0.0
	droop = 0.0


func copy_state(o: V4FlightModel) -> void:
	super.copy_state(o)
	wing_pitch = (o as V5FlightModel).wing_pitch if o is V5FlightModel else 0.0
	droop = (o as V5FlightModel).droop if o is V5FlightModel else 0.0


## Sideways pull of the tilted lift. turn_tightness scales a real level turn;
## pulling the wings back in a bank tightens it further, easing them forward
## opens it. Never more than the lift there is.
func side_pull(avail: float) -> float:
	var pull := c("turn_tightness") * (1.0 + c("wing_pitch_turn") * wing_pitch / deg_to_rad(c("wing_pitch_ref_deg")))
	return minf(G * tan(absf(bank)) * pull, avail * sin(absf(bank))) * signf(bank)


## One tick. ctl: bank_target_deg, pitch_target_deg, rudder_deg_s (+ = right),
## spread, lt, rt, rest (0..1), wing_pitch_deg (+ = leading edges up). Returns the world velocity.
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
	var drop := 0.0
	if true_glide:
		# Too slow to fly: the nose sinks by itself, which brings the speed back.
		drop = deg_to_rad(c("stall_nose_drop_deg")) * (1.0 - clampf(avail / G, 0.0, 1.0)) * (1.0 - maxf(rt, rest))
	if bool(cfg["quick_nose"]):
		# The pilot's part of the nose answers quicker; the stall droop stays as slow as ever.
		# At speed the nose may lead the path only so far. Further, the air no longer
		# meets the wings nose-on: they stall, a dive cannot be pulled out of, and a
		# bird that ran out of speed would fall tail first.
		var path := asin(clampf(v0.y / speed0, -1.0, 1.0)) if speed0 > 0.05 else 0.0
		var lead := deg_to_rad(lerpf(180.0, c("nose_lead_max_deg"), smoothstep(c("nose_lead_from_speed"), c("nose_lead_full_speed"), speed0)))
		# Without lift the nose cannot be held high either, unless the bird flaps.
		var held := maxf(clampf(avail / G, 0.0, 1.0), maxf(rt, rest))
		pt = minf(pt, deg_to_rad(lerpf(c("stalled_nose_max_deg"), c("max_pitch_deg"), held)))
		var asked := follow(pitch - droop, clampf(pt, path - lead, path + lead), c("quick_nose_tau_s"), deg_to_rad(c("quick_nose_slew_deg")), dt)
		droop = follow(droop, -drop, c("pitch_tau_s"), deg_to_rad(c("pitch_slew_deg")), dt)
		pitch = asked + droop
	else:
		droop = 0.0
		pitch = follow(pitch, pt - drop, c("pitch_tau_s"), deg_to_rad(c("pitch_slew_deg")), dt)
	# The wings pitch in the shoulders: quicker than the body's nose, slower than a roll.
	wing_pitch = follow(wing_pitch, deg_to_rad(float(ctl.get("wing_pitch_deg", 0.0))), c("wing_pitch_tau_s"), INF, dt)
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
	# Pitched wings meet the air at a steeper or flatter angle: the path bends
	# away from the nose at once, as far as the lift allows.
	climb_want += wing_pitch * (1.0 - rest)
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
		# Pulling the wings back costs speed: hard back is a flare. Easing them
		# forward costs nothing, so the drop turns into speed.
		drag += c("drag_wing_pitch") * pow(maxf(wing_pitch, 0.0) / deg_to_rad(c("wing_pitch_ref_deg")), 2.0) * s * (1.0 - rest)
		v -= v / s * minf(s, drag * dt)
	# Flapping steadies a slow bird: drift across its nose dies out. Gone at flying speed.
	var slow := 1.0 - smoothstep(c("steady_from_speed"), c("steady_to_speed"), speed0)
	var across := v - f * v.dot(f)
	v -= across * (1.0 - exp(-c("steady_rate") * slow * flap * dt))
	if bool(cfg["quick_nose"]):
		# Wings do not glide tail first: backward drift in a stall dies out.
		var ahead := Basis(Vector3.UP, heading) * Vector3.FORWARD
		v -= ahead * minf(v.dot(ahead), 0.0) * (1.0 - exp(-c("tail_first_drag") * dt))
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
