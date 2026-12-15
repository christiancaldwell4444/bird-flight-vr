# PROTOTYPE - NOT FOR PRODUCTION
# Question: does the v3 control suite catch real control defects?
# Date: 2026-12-15
extends V3Controller
## QA only ("test the testers"): v3 with one planted defect, named by defect.
## Each must be caught by the control-response check named in
## data/v3/control_spec.json "canaries". Never used in play.

var defect := ""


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
		"discontinuity":
			if absf(float(rr["arm_deg"])) > 10.0:
				out["bank_target_deg"] = float(out["bank_target_deg"]) + 10.0 * signf(float(rr["arm_deg"])) * float(rr["arm_authority"])
	return out
