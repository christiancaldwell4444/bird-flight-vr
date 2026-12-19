# PROTOTYPE - NOT FOR PRODUCTION
# Question: what should the width of the arms control?
# Date: 2026-12-19
class_name V6Controller
extends V5Controller
## Version 6 (after playtest 5: every v5 variant was an improvement). All of
## them in one set-up: the wings steer all three axes (v5-D), the view rolls
## with the bird at half strength (v5-C) and now pitches with it too, and the
## ARM WIDTH sets how strongly the wings steer, from almost nothing with the
## arms in to more than v5 with the arms out. The head's light control never
## depends on the arm width. By data flag:
##   width_flies    (0) arm width also keeps its v5 effects (lift, glide, thrust)
##                  otherwise it has no direct effect on speed at all (A)
##   width_drags    (B, D) wide arms feel more air resistance at high speed
##   width_thrusts  (C, D) thrust grows from nothing (arms in) to the most (arms out)
## Extends v5's frozen classes, so v4-C, v5-D and v6 take over each other's flight.

## Pitch of the player's view, radians, + = looking up (ledger O3).
var view_nose := 0.0
## What the wings and the head each ask for, degrees (bank, nose) or degrees per second (turn).
var asked := {"bank": [0.0, 0.0], "nose": [0.0, 0.0], "turn": [0.0, 0.0]}


func setup(config: Dictionary) -> void:
	super.setup(config)
	model = V6FlightModel.new(cfg)


func perch(new_heading: float) -> void:
	view_nose = 0.0
	super.perch(new_heading)


## Arm width 0..1 over the part of the reach a player really uses in flight.
func width(spread: float) -> float:
	return clampf(inverse_lerp(_c("width_in_spread"), _c("width_out_spread"), spread), 0.0, 1.0)


## Value of a per-step table at a dial position (1 = first entry).
static func at_step(table: Array, step_no: float) -> float:
	var x := clampf(step_no - 1.0, 0.0, table.size() - 1.0)
	var i := mini(int(x), table.size() - 2)
	return lerpf(float(table[i]), float(table[i + 1]), x - i)


## How strongly the wings steer at this arm width (1 = as v5-D).
func wing_control(w: float) -> float:
	var n := _c("authority_range")
	return lerpf(at_step(cfg["wing_control_in"], n), at_step(cfg["wing_control_out"], n), w)


## Air resistance (m/s per second at wing_drag_speed) with the arms fully out.
func drag_max() -> float:
	if not cfg["width_drags"]:
		return 0.0
	return at_step(cfg["drag_steps"], 6.0 - _c("balance")) if cfg["width_balance"] else _c("wing_drag_max")


## Thrust strength with the arms fully out.
func thrust_max() -> float:
	return at_step(cfg["thrust_steps"], _c("balance")) if cfg["width_balance"] else _c("width_thrust_max")


func controls_from(r: Dictionary) -> Dictionary:
	var spread := float(r["spread"])
	var w := width(spread)
	var s := wing_control(w)
	var up := float(r["raised"])
	var h := _c("head_authority")
	var max_bank := _c("max_bank_deg")
	var max_pitch := _c("max_pitch_deg")
	var both := dead((float(r.get("tilt_l_deg", 0.0)) + float(r.get("tilt_r_deg", 0.0))) * 0.5, _c("tilt_deadzone_deg"))
	var sweep := dead(float(r.get("sweep_deg", 0.0)), _c("sweep_deadzone_deg"))
	var sweep_max := _c("sweep_max_deg")
	asked = {
		"bank": [clampf(dead(r["arm_deg"], _c("arm_deadzone_deg")) * _c("roll_gain") * s, -max_bank, max_bank) * up, h * _fine("roll", r) * up],
		"nose": [both * _c("tilt_nose_gain") * s * up, h * _fine("pitch", r) * up],
		"turn": [clampf(sweep * _c("sweep_gain") * s, -sweep_max, sweep_max) * up, -h * _fine("yaw", r) * up],
	}
	var out := {
		"bank_target_deg": clampf(asked["bank"][0] + asked["bank"][1], -max_bank, max_bank),
		"pitch_target_deg": clampf(asked["nose"][0] + asked["nose"][1], -max_pitch, max_pitch),
		"rudder_deg_s": float(asked["turn"][0]) + float(asked["turn"][1]),
		"wing_pitch_deg": 0.0, "lt": float(r["lt"]), "rt": float(r["rt"]), "rest": float(r["rest"]),
		"spread": spread,
	}
	# Turn tightness follows the width for the part of the bank the wings asked
	# for; the part the head asked for always turns the same.
	var by_wings := absf(float(asked["bank"][0]))
	var by_head := absf(float(asked["bank"][1]))
	if by_wings + by_head > 0.5:
		var tight := clampf(_c("turn_tightness") * s, _c("tightness_min"), _c("tightness_max"))
		out["turn_tightness"] = lerpf(_c("turn_tightness"), tight, by_wings / (by_wings + by_head))
	if not cfg["width_flies"]:
		# Lift and thrust as at one fixed arm width, whatever the arms do.
		out["spread"] = _c("flight_spread")
		out["thrust_strength"] = _c("flight_thrust")
	out["wing_drag"] = drag_max() * w
	if cfg["width_thrusts"]:
		# The trigger itself fades with the width, so a tucked bird gets nothing
		# of a stroke: no push, no lift from flapping, no launch.
		out["rt"] = float(r["rt"]) * w
		out["thrust_strength"] = thrust_max()
	return out


## Thrust at full trigger with the arms as they are, m/s per second before it fades with speed.
func thrust_ready() -> float:
	var w := width(float(readings["spread"]))
	if cfg["width_thrusts"]:
		return _c("thrust") * thrust_max() * w
	if cfg["width_flies"]:
		return _c("thrust") * clampf(float(readings["spread"]) / _c("strength_half_spread"), _c("strength_min"), _c("strength_max"))
	return _c("thrust") * _c("flight_thrust")


func _roll_view(dt: float) -> void:
	super._roll_view(dt)
	var want := model.pitch * _c("view_pitch_share") if not model.perched else 0.0
	view_nose = V4FlightModel.follow(view_nose, want, _c("view_roll_tau_s"), deg_to_rad(_c("view_roll_rate_deg")), dt)


func view_pitch() -> float:
	return view_nose


func adopt(other: FlightController) -> bool:
	if not super.adopt(other):
		return false
	view_nose = other.view_pitch()
	return true


func perch_hint() -> String:
	if cfg["width_thrusts"]:
		return "Spread your arms, face where you want to go, then pull the right trigger"
	return super.perch_hint()


func launch_hint() -> String:
	return "Arms out, right trigger: fly" if cfg["width_thrusts"] else super.launch_hint()


func debug_state() -> Dictionary:
	var d := super.debug_state()
	var m := model as V6FlightModel
	var spread := float(readings["spread"])
	var w := width(spread)
	d["wing"] = spread
	d["arm_width"] = w
	d["arm_authority"] = float(readings["raised"])
	d["wing_control"] = wing_control(w) * float(readings["raised"])
	d["wing_control_max"] = wing_control(1.0)
	# The head's light control as a share of the wings' at v5-D strength.
	d["head_control"] = _c("head_authority") * _c("fine_pitch_gain") / _c("tilt_nose_gain")
	d["asked_split"] = asked
	d["drag_now"] = m.total_drag
	d["drag_width"] = m.width_drag
	d["width_drags"] = bool(cfg["width_drags"])
	d["thrust_ready"] = thrust_ready()
	d["thrust_used"] = thrust_ready() * float(readings["rt"])
	d["thrust_top"] = _c("thrust") * float((cfg["thrust_steps"] as Array)[-1])
	d["width_thrusts"] = bool(cfg["width_thrusts"])
	d["view_pitch_deg"] = rad_to_deg(view_nose)
	var t := rad_to_deg(V4FlightModel.G * tan(deg_to_rad(float(controls["bank_target_deg"]))) * float(controls.get("turn_tightness", _c("turn_tightness"))) / maxf(velocity.length(), 5.0))
	d["turn_asked_deg"] = clampf(t + float(controls["rudder_deg_s"]), -_c("max_turn_rate_deg"), _c("max_turn_rate_deg"))
	return d
