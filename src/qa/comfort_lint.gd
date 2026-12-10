# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name ComfortLint
extends RefCounted
## Checks a telemetry run against the comfort rules in design/ledger.md.
## Layer 1 of the perception suite: measurement only, no model judgment.
## Its own correctness is checked by planted-defect tests in tests/.


static func _rule(ok: bool, value: float, limit: float, note: String) -> Dictionary:
	return {"pass": ok, "value": snappedf(value, 0.001), "limit": limit, "note": note}


static func check(rows: Array, limits: Dictionary, dt: float) -> Dictionary:
	var rules := {}

	# C1: the rig never rolls or pitches.
	var max_rp := 0.0
	for r in rows:
		max_rp = maxf(max_rp, maxf(absf(r["rig_roll_deg"]), absf(r["rig_pitch_deg"])))
	var l1 := float(limits["C1_max_rig_roll_pitch_deg"])
	rules["C1_no_artificial_roll_pitch"] = _rule(max_rp <= l1, max_rp, l1, "max rig roll or pitch, degrees")

	# C2: yaw rate and yaw acceleration stay under their caps.
	var max_yaw := 0.0
	var max_yaw_acc := 0.0
	for r in rows:
		max_yaw = maxf(max_yaw, absf(r["yaw_rate_deg"]))
		if r["crash_state"] == "":
			max_yaw_acc = maxf(max_yaw_acc, absf(r["yaw_accel_deg"]))
	var l2 := float(limits["C2_max_yaw_rate_deg"])
	var l2a := float(limits["C2_max_yaw_accel_deg"])
	rules["C2_yaw_rate"] = _rule(max_yaw <= l2, max_yaw, l2, "max yaw rate, degrees per second")
	rules["C2_yaw_accel"] = _rule(max_yaw_acc <= l2a, max_yaw_acc, l2a, "max yaw acceleration, degrees per second squared")

	# C3: speed changes are capped and brief.
	var max_acc := 0.0
	var flying := 0
	var above := 0
	var thr := float(limits["C3_brief_accel_threshold"])
	for r in rows:
		if r["perched"] == 1 or r["crash_state"] != "":
			continue
		flying += 1
		var a := absf(r["tangential_accel"])
		max_acc = maxf(max_acc, a)
		if a > thr:
			above += 1
	var share := float(above) / float(maxi(flying, 1))
	var l3 := float(limits["C3_max_tangential_accel"])
	var l3s := float(limits["C3_max_share_above_threshold"])
	rules["C3_accel_cap"] = _rule(max_acc <= l3, max_acc, l3, "max speed change, m/s per second")
	rules["C3_accel_brief"] = _rule(share <= l3s, share, l3s, "share of flight time above %.1f m/s2" % thr)

	# C4: the screen is black at every contact.
	var min_fade := 1.0
	var contacts := 0
	for r in rows:
		if r["contact"] == 1:
			contacts += 1
			min_fade = minf(min_fade, r["fade"])
	var l4 := float(limits["C4_min_fade_at_contact"])
	rules["C4_black_on_contact"] = _rule(min_fade >= l4, min_fade, l4, "lowest fade at contact (%d contacts)" % contacts)

	# C5: when turning hard for a moment, the vignette has closed.
	var trig := float(limits["C5_vignette_trigger_yaw_deg"])
	var need := int(ceil(float(limits["C5_vignette_response_s"]) / dt))
	var max_rad := float(limits["C5_vignette_max_radius_when_triggered"])
	var run := 0
	var worst := 0.0
	for r in rows:
		if absf(r["yaw_rate_deg"]) >= trig:
			run += 1
			if run >= need:
				worst = maxf(worst, r["vignette"])
		else:
			run = 0
	rules["C5_vignette_responds"] = _rule(worst <= max_rad, worst, max_rad, "widest vignette during sustained hard turns (1 = open)")

	# C8: nothing moves while perched.
	var max_perch_speed := 0.0
	for i in range(1, rows.size()):
		var a: Dictionary = rows[i - 1]
		var b: Dictionary = rows[i]
		if a["perched"] == 1 and b["perched"] == 1 and a["crash_state"] == "" and b["crash_state"] == "":
			var d := Vector3(b["x"] - a["x"], b["y"] - a["y"], b["z"] - a["z"]).length() / dt
			max_perch_speed = maxf(max_perch_speed, d)
	var l8 := float(limits["C8_max_speed_while_perched"])
	rules["C8_still_on_perch"] = _rule(max_perch_speed <= l8, max_perch_speed, l8, "max movement while perched, m/s")

	var all_ok := true
	for k in rules:
		all_ok = all_ok and rules[k]["pass"]
	return {"pass": all_ok, "rules": rules}
