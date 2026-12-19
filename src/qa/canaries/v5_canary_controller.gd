# PROTOTYPE - NOT FOR PRODUCTION
# Question: does the v5 control suite catch real control defects?
# Date: 2026-12-19
extends V5Controller
## QA only ("test the testers"): v5 with one planted defect, named by defect.
## Each must be caught by the check named in data/v5/control_spec_*.json
## "canaries". Never used in play.

var defect := ""


## v5 flight whose tilted lift pulls out of the bank instead of into it.
class InvertedLift extends V5FlightModel:
	func side_pull(avail: float) -> float:
		return -super.side_pull(avail)


## Hand tilt with a planted defect.
class BadTilt extends V5WingTilt:
	var kind := ""

	func _angle(now: Quaternion, i: int, axis: Vector3) -> float:
		match kind:
			"tilt_inverted":
				return -super._angle(now, i, axis)
			"tilt_no_rest_angle":
				return twist_deg(now, Quaternion(), axis) + 20.0
			"tilt_from_arms":
				return super._angle(now, i, axis) - rad_to_deg(asin(clampf(axis.y, -1.0, 1.0)))
		return super._angle(now, i, axis)


func setup(config: Dictionary) -> void:
	super.setup(config)
	if defect == "inverted_lift":
		model = InvertedLift.new(cfg)
	if defect.begins_with("tilt_"):
		var bad := BadTilt.new(cfg)
		bad.kind = defect
		tilt = bad


func controls_from(r: Dictionary) -> Dictionary:
	var rr := r.duplicate()
	if defect == "arm_bias":
		rr["arm_deg"] = float(rr["arm_deg"]) + 8.0
	var out := super.controls_from(rr)
	match defect:
		"invert_yaw":
			out["rudder_deg_s"] = -float(out["rudder_deg_s"])
		"roll_into_pitch":
			out["pitch_target_deg"] = float(out["pitch_target_deg"]) + 0.5 * float(out["bank_target_deg"])
		"bank_yaws_at_hover":
			# v3's coupling: bank turns the bird whatever its speed.
			out["rudder_deg_s"] = float(out["rudder_deg_s"]) + 0.7 * float(out["bank_target_deg"])
		"discontinuity":
			if absf(float(rr["arm_deg"])) > 10.0:
				out["bank_target_deg"] = float(out["bank_target_deg"]) + 10.0 * signf(float(rr["arm_deg"])) * float(rr["arm_authority"])
	return out


func _roll_view(dt: float) -> void:
	super._roll_view(dt)
	match defect:
		"view_wrong_way":
			view_bank = -absf(view_bank) * signf(model.bank)
		"view_too_far":
			view_bank = model.bank * _c("view_roll_share") * 1.6


func adopt(other: FlightController) -> bool:
	var ok := super.adopt(other)
	if defect == "switch_jump":
		model.velocity = Vector3.ZERO
		model.heading += 0.3
		_sync()
	return ok
