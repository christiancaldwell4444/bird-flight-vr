# PROTOTYPE - NOT FOR PRODUCTION
# Question: what should the width of the arms control?
# Date: 2026-12-19
class_name V6FlightModel
extends V5FlightModel
## v5-D's flight with three values that the arm width may move every tick:
## how tightly a bank turns, how hard a stroke pushes, and extra air resistance.
## They are put in front of the tuning file (c()), so the flight itself is v5's.

## This tick's values, by tuning key.
var live := {}
## Air resistance from the arm width and in total, m/s lost per second.
var width_drag := 0.0
var total_drag := 0.0
var _tight := 0.0


func _init(config: Dictionary) -> void:
	super(config)
	_tight = float(cfg["turn_tightness"])


func c(key: String) -> float:
	return float(live[key]) if live.has(key) else float(cfg[key])


func copy_state(o: V4FlightModel) -> void:
	super.copy_state(o)
	_tight = (o as V6FlightModel)._tight if o is V6FlightModel else float(cfg["turn_tightness"])


## Extra slowing at speed s, m/s per second: d40 (its value at wing_drag_speed)
## times the cube of the speed, so a slow glide hardly feels it and a dive does.
static func drag_at(s: float, d40: float, ref: float, most: float) -> float:
	return minf(d40 * pow(s / ref, 3.0), most)


## ctl adds to v5's: turn_tightness (absent = nothing steers the bank: keep the
## last), thrust_strength (strokes, 1 = v5 at half width; absent = by spread)
## and wing_drag (m/s per second at wing_drag_speed).
func step(ctl: Dictionary, dt: float) -> Vector3:
	live.clear()
	if ctl.has("turn_tightness"):
		_tight = follow(_tight, float(ctl["turn_tightness"]), c("roll_tau_s"), INF, dt)
	live["turn_tightness"] = _tight
	if ctl.has("thrust_strength"):
		var by_spread := clampf(float(ctl["spread"]) / c("strength_half_spread"), c("strength_min"), c("strength_max"))
		live["thrust"] = float(cfg["thrust"]) * float(ctl["thrust_strength"]) / by_spread
	var s := velocity.length()
	width_drag = drag_at(s, float(ctl.get("wing_drag", 0.0)), c("wing_drag_speed"), c("wing_drag_cap"))
	if s > 1.0:
		live["drag_quad"] = float(cfg["drag_quad"]) + width_drag / (s * s)
	super.step(ctl, dt)
	s = velocity.length()
	total_drag = 0.0 if perched else c("drag_quad") * s * s \
		+ c("drag_induced") / pow(maxf(s, c("stall_speed")), 2.0) * (1.0 - rest_level) + c("drag_brake") * brake_level * s
	return velocity
