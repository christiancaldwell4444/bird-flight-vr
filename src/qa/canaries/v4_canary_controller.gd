# PROTOTYPE - NOT FOR PRODUCTION
# Question: does the v4 control suite catch real control defects?
# Date: 2026-12-15
extends V4Controller
## QA only ("test the testers"): v4 with one planted defect, named by defect.
## Each must be caught by the check named in data/v4/control_spec_*.json
## "canaries". Never used in play.

var defect := ""


## v4 flight whose tilted lift pulls out of the bank instead of into it.
class InvertedLift extends V4FlightModel:
	func side_pull(avail: float) -> float:
		return -super.side_pull(avail)


func setup(config: Dictionary) -> void:
	super.setup(config)
	if defect == "inverted_lift":
		model = InvertedLift.new(cfg)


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


func adopt(other: FlightController) -> bool:
	var ok := super.adopt(other)
	if defect == "switch_jump":
		model.velocity = Vector3.ZERO
		model.heading += 0.3
		_sync()
	return ok
