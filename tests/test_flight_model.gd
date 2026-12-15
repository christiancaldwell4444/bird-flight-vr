# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends GdUnitTestSuite

const DT := 1.0 / 72.0


func _model() -> V1FlightModel:
	var m := V1FlightModel.new(Tuning.variant("wings"))
	m.perch(0.0)
	return m


func _run(m: V1FlightModel, intent: Dictionary, seconds: float) -> void:
	for i in int(seconds / DT):
		m.step(intent, DT)


func _launch(m: V1FlightModel) -> void:
	m.step({"spread": 1.0, "flap": 1.0}, DT)


func test_perched_bird_stays_still() -> void:
	var m := _model()
	for i in 200:
		var v := m.step({"spread": 0.5, "bank": 1.0, "pitch": 1.0}, DT)
		assert_vector(v).is_equal(Vector3.ZERO)
	assert_bool(m.perched).is_true()


func test_spread_and_flap_launches() -> void:
	var m := _model()
	_launch(m)
	assert_bool(m.perched).is_false()
	assert_float(m.speed).is_greater(0.0)


func test_diving_gains_speed_and_climbing_loses_it() -> void:
	var m := _model()
	_launch(m)
	_run(m, {"spread": 0.1, "pitch": -1.0}, 4.0)
	var fast := m.speed
	assert_float(fast).is_greater(20.0)
	_run(m, {"spread": 1.0, "pitch": 1.0}, 2.0)
	assert_float(m.speed).is_less(fast)


func test_speed_stays_in_bounds_under_any_input() -> void:
	var m := _model()
	_launch(m)
	var c := m.cfg
	var intents := [
		{"spread": 0.0, "pitch": -1.0}, {"spread": 1.0, "pitch": 1.0},
		{"spread": 1.0, "bank": 1.0, "flap": 1.0}, {"spread": 0.0, "bank": -1.0, "pitch": -1.0},
	]
	for k in 8:
		for i in int(5.0 / DT):
			m.step(intents[k % intents.size()], DT)
			assert_float(m.speed).is_between(float(c["min_speed"]) - 0.001, float(c["max_speed"]) + 0.001)
			assert_float(absf(m.tangential_accel)).is_less_equal(float(c["accel_cap"]) + 0.001)


func test_yaw_rate_and_yaw_accel_are_capped() -> void:
	var m := _model()
	_launch(m)
	var cap := deg_to_rad(float(m.cfg["max_turn_rate_deg"]))
	var acc := deg_to_rad(float(m.cfg["yaw_accel_deg"]))
	var last := 0.0
	for i in int(3.0 / DT):
		m.step({"spread": 1.0, "bank": 1.0 if (i / 50) % 2 == 0 else -1.0}, DT)
		assert_float(absf(m.yaw_rate)).is_less_equal(cap + 0.0001)
		assert_float(absf(m.yaw_rate - last) / DT).is_less_equal(acc + 0.001)
		last = m.yaw_rate


func test_hard_acceleration_stays_brief_under_repeated_dives() -> void:
	# Ledger C3: whatever the player does, hard speed changes stay a small share of flight.
	var m := _model()
	_launch(m)
	var limits := Tuning.limits()
	var thr := float(limits["C3_brief_accel_threshold"])
	var above := 0
	var total := 0
	for k in 10:
		var intent := {"spread": 0.1, "pitch": -1.0} if k % 2 == 0 else {"spread": 1.0, "pitch": 1.0}
		for i in int(4.0 / DT):
			m.step(intent, DT)
			total += 1
			if absf(m.tangential_accel) > thr:
				above += 1
	assert_float(float(above) / float(total)).is_less_equal(float(limits["C3_max_share_above_threshold"]))


func test_positive_bank_turns_right() -> void:
	var m := _model()
	_launch(m)
	_run(m, {"spread": 1.0, "bank": 1.0}, 1.0)
	# Facing -Z, a right turn swings travel towards +X.
	assert_float(m.travel_dir().x).is_greater(0.0)


func test_holding_climb_cannot_hover_at_min_speed() -> void:
	var m := _model()
	_launch(m)
	_run(m, {"spread": 1.0, "pitch": 1.0}, 15.0)
	assert_float(rad_to_deg(m.path_pitch)).is_less(15.0)
