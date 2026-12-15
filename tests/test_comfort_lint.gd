# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends GdUnitTestSuite
## Tests the tester: each planted defect (canary) must make the lint fail on
## exactly the rule it targets, and clean telemetry must pass.

const DT := 1.0 / 72.0


func _row(i: int) -> Dictionary:
	return {"t": i * DT, "x": 0.0, "y": 100.0, "z": -float(i) * 14.0 * DT, "speed": 14.0,
		"heading_deg": 0.0, "yaw_rate_deg": 0.0, "yaw_accel_deg": 0.0, "path_pitch_deg": 0.0,
		"tangential_accel": 0.0, "vertical_vel": -0.8, "rig_roll_deg": 0.0, "rig_pitch_deg": 0.0,
		"vignette": 1.0, "fade": 0.0, "contact": 0, "crash_state": "", "perched": 0, "rings": 0, "flap": 0}


func _clean(n: int = 300) -> Array:
	var rows := []
	for i in n:
		rows.append(_row(i))
	return rows


func _fails_only(rows: Array, rule: String) -> void:
	var res := ComfortLint.check(rows, Tuning.read("res://tests/comfort_lint_reference.json"), DT)
	assert_bool(res["pass"]).is_false()
	for k in res["rules"]:
		assert_bool(res["rules"][k]["pass"]).override_failure_message("rule %s" % k).is_equal(k != rule)


func test_clean_flight_passes() -> void:
	assert_bool(ComfortLint.check(_clean(), Tuning.read("res://tests/comfort_lint_reference.json"), DT)["pass"]).is_true()


func test_canary_rig_roll() -> void:
	var rows := _clean()
	rows[100]["rig_roll_deg"] = 3.0
	_fails_only(rows, "C1_no_artificial_roll_pitch")


func test_canary_yaw_spike() -> void:
	var rows := _clean()
	for i in range(100, 160):
		rows[i]["yaw_rate_deg"] = 80.0
		rows[i]["vignette"] = 0.5
	_fails_only(rows, "C2_yaw_rate")


func test_canary_yaw_jerk() -> void:
	var rows := _clean()
	rows[120]["yaw_accel_deg"] = 400.0
	_fails_only(rows, "C2_yaw_accel")


func test_canary_accel_spike() -> void:
	var rows := _clean()
	rows[150]["tangential_accel"] = 12.0
	_fails_only(rows, "C3_accel_cap")


func test_canary_sustained_accel() -> void:
	var rows := _clean()
	for i in range(0, 150):
		rows[i]["tangential_accel"] = 5.0
	_fails_only(rows, "C3_accel_brief")


func test_canary_visible_crash() -> void:
	var rows := _clean()
	rows[200]["contact"] = 1
	rows[200]["fade"] = 0.4
	_fails_only(rows, "C4_black_on_contact")


func test_canary_vignette_stuck_open() -> void:
	var rows := _clean()
	for i in range(100, 160):
		rows[i]["yaw_rate_deg"] = 40.0
	_fails_only(rows, "C5_vignette_responds")


func test_canary_drifting_perch() -> void:
	var rows := _clean()
	for i in range(0, 50):
		rows[i]["perched"] = 1
		rows[i]["z"] = -0.05 * i
	_fails_only(rows, "C8_still_on_perch")
