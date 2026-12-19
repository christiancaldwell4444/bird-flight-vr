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
	var rows: Array = _clean()
	rows[100]["rig_roll_deg"] = 3.0
	_fails_only(rows, "C1_no_artificial_roll_pitch")


func test_canary_yaw_spike() -> void:
	var rows: Array = _clean()
	for i in range(100, 160):
		rows[i]["yaw_rate_deg"] = 80.0
		rows[i]["vignette"] = 0.5
	_fails_only(rows, "C2_yaw_rate")


func test_canary_yaw_jerk() -> void:
	var rows: Array = _clean()
	rows[120]["yaw_accel_deg"] = 400.0
	_fails_only(rows, "C2_yaw_accel")


func test_canary_accel_spike() -> void:
	var rows: Array = _clean()
	rows[150]["tangential_accel"] = 12.0
	_fails_only(rows, "C3_accel_cap")


func test_canary_sustained_accel() -> void:
	var rows: Array = _clean()
	for i in range(0, 150):
		rows[i]["tangential_accel"] = 5.0
	_fails_only(rows, "C3_accel_brief")


func test_canary_visible_crash() -> void:
	var rows: Array = _clean()
	rows[200]["contact"] = 1
	rows[200]["fade"] = 0.4
	_fails_only(rows, "C4_black_on_contact")


func test_canary_vignette_stuck_open() -> void:
	var rows: Array = _clean()
	for i in range(100, 160):
		rows[i]["yaw_rate_deg"] = 40.0
	_fails_only(rows, "C5_vignette_responds")


func test_canary_drifting_perch() -> void:
	var rows: Array = _clean()
	for i in range(0, 50):
		rows[i]["perched"] = 1
		rows[i]["z"] = -0.05 * i
	_fails_only(rows, "C8_still_on_perch")


# Override O2: the view may roll with the bank, but only so far and so fast.
func _rolling(deg: float, rate: float) -> Dictionary:
	var rows: Array = _clean()
	for i in range(100, 160):
		rows[i].merge({"rig_roll_deg": deg, "view_roll_share": 0.5, "view_roll_rate_deg": rate, "view_roll_o2": 1}, true)
	for r in rows:
		r.merge({"view_roll_share": 0.5, "view_roll_rate_deg": 0.0})
	return ComfortLint.check(rows, Tuning.read("res://data/v5/comfort_limits_c.json"), DT)


func test_view_roll_within_the_dial_passes() -> void:
	assert_bool(_rolling(29.0, 90.0)["pass"]).is_true()


func test_canary_view_roll_beyond_the_dial() -> void:
	var res := _rolling(40.0, 90.0)
	assert_bool(res["rules"]["C1_view_roll_within_dial"]["pass"]).is_false()
	assert_bool(res["rules"]["C1_view_roll_rate"]["pass"]).is_true()


func test_canary_view_roll_too_fast() -> void:
	assert_bool(_rolling(20.0, 200.0)["rules"]["C1_view_roll_rate"]["pass"]).is_false()


func test_canary_view_pitch_under_the_override() -> void:
	var rows: Array = _clean()
	for r in rows:
		r.merge({"view_roll_share": 0.5, "view_roll_rate_deg": 0.0})
	rows[100]["rig_pitch_deg"] = 3.0
	assert_bool(ComfortLint.check(rows, Tuning.read("res://data/v5/comfort_limits_c.json"), DT)["rules"]["C1_no_view_pitch"]["pass"]).is_false()


# Override O3: the view may also pitch with the nose, in the same way.
func _pitching(deg: float, rate: float, nose: float = 60.0) -> Dictionary:
	var rows: Array = _clean()
	for r in rows:
		r.merge({"view_roll_share": 0.5, "view_roll_rate_deg": 0.0, "view_pitch_share": 0.5, "view_pitch_rate_deg": rate, "rig_pitch_deg": deg, "nose_pitch_deg": nose}, true)
	return ComfortLint.check(rows, Tuning.read("res://data/v6/comfort_limits.json"), DT)["rules"]


func test_view_pitch_within_its_share_passes() -> void:
	var rules := _pitching(30.0, 100.0)
	for k in ["C1_view_pitch_within_share", "C1_view_pitch_rate", "C1_view_pitch_right_way"]:
		assert_bool(rules[k]["pass"]).override_failure_message(k).is_true()


func test_canary_view_pitch_beyond_its_share_too_fast_or_wrong_way() -> void:
	assert_bool(_pitching(45.0, 10.0)["C1_view_pitch_within_share"]["pass"]).is_false()
	assert_bool(_pitching(20.0, 200.0)["C1_view_pitch_rate"]["pass"]).is_false()
	assert_bool(_pitching(-20.0, 10.0)["C1_view_pitch_right_way"]["pass"]).is_false()
