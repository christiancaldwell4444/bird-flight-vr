# PROTOTYPE - NOT FOR PRODUCTION
# Question: does trigger flight with arm-spread grip and blended steering feel natural in VR?
# Date: 2026-12-15
extends GdUnitTestSuite
## v2 maths: steering curves and rate kick, pose reading, flight model rules.

const DT := 1.0 / 72.0
const TUNING := "res://data/v2/flight_tuning.json"
var head := Transform3D(Basis(), Vector3(0, 1.6, 0))


func _cfg() -> Dictionary:
	return Tuning.load_cfg(TUNING)


func _hand(x: float, y: float, pitch_deg: float = -5.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)), Vector3(x, y, -0.2))


func _model() -> V2FlightModel:
	var m := V2FlightModel.new(_cfg())
	m.perch(0.0)
	return m


func _run(m: V2FlightModel, seconds: float, turn := 0.0, pitch := 0.0, spread := 0.5, lt := 0.0, rt := 0.0, look := Vector3(0, 0, -1)) -> void:
	for i in int(seconds / DT):
		m.step(turn, pitch, spread, lt, rt, look, DT)


# --- steering ---

func test_arm_curve_small_tilt_gives_moderate_turn() -> void:
	var s := V2Steering.new(_cfg())
	assert_float(s.arm_part(0.3)).is_between(0.3, 0.5)
	assert_float(s.arm_part(1.0)).is_equal_approx(0.5, 0.001)
	assert_float(s.arm_part(-0.3)).is_equal_approx(-s.arm_part(0.3), 0.0001)


func test_head_curve_has_a_free_look_cone_and_a_strong_end() -> void:
	var s := V2Steering.new(_cfg())
	assert_float(s.head_part(0.4)).is_less(0.08)
	assert_float(s.head_part(1.0)).is_between(0.8, 0.95)
	assert_float(s.head_part(-1.0)).is_equal_approx(-s.head_part(1.0), 0.0001)


func test_fast_tilt_kicks_then_settles() -> void:
	var s := V2Steering.new(_cfg())
	s.update(0.0, 0.0, DT)
	var peak := 0.0
	for i in int(2.0 / DT):
		peak = maxf(peak, s.update(0.6, 0.0, DT))
	var settled := s.update(0.6, 0.0, DT)
	assert_float(peak).is_greater(settled + 0.05)
	assert_float(settled).is_equal_approx(s.arm_part(0.6), 0.01)


# --- pose reading ---

func test_left_hand_higher_turns_right() -> void:
	var r := V2PoseReader.new(_cfg())
	var it := r.read(head, _hand(-0.7, 1.55), _hand(0.7, 1.15), 0.0, 0.0)
	assert_float(it["arm"]).is_greater(0.5)


func test_looking_right_is_positive_head() -> void:
	var r := V2PoseReader.new(_cfg())
	var look_right := Transform3D(Basis(Vector3.UP, deg_to_rad(-60.0)), Vector3(0, 1.6, 0))
	var it := r.read(look_right, _hand(-0.7, 1.35), _hand(0.7, 1.35), 0.0, 0.0)
	assert_float(it["head"]).is_greater(0.5)


func test_arms_half_out_is_half_grip() -> void:
	var r := V2PoseReader.new(_cfg())
	r.read(head, _hand(-0.8, 1.35), _hand(0.8, 1.35), 0.0, 0.0)
	var cfg := _cfg()
	var open_d := maxf(float(cfg["open_dist_min"]), 1.6 * float(cfg["open_frac"]))
	var half := (float(cfg["tuck_dist"]) + open_d) * 0.5
	var it := r.read(head, _hand(-half * 0.5, 1.35), _hand(half * 0.5, 1.35), 0.0, 0.0)
	assert_float(it["spread"]).is_equal_approx(0.5, 0.02)


# --- flight model ---

func test_perched_until_right_trigger() -> void:
	var m := _model()
	_run(m, 1.0, 1.0, -1.0, 1.0, 1.0, 0.0)
	assert_bool(m.perched).is_true()
	assert_vector(m.velocity).is_equal(Vector3.ZERO)
	_run(m, 0.5, 0.0, 0.0, 0.5, 0.0, 1.0)
	assert_bool(m.perched).is_false()


func test_full_spread_no_triggers_hovers() -> void:
	var m := _model()
	m.start_flying(20.0)
	_run(m, 2.0, 0.0, 0.0, 1.0)
	assert_float(m.velocity.length()).is_less(0.5)


func test_idle_level_holds_height() -> void:
	var m := _model()
	m.start_flying(15.0)
	_run(m, 5.0)
	assert_float(m.velocity.y).is_equal_approx(0.0, 0.001)


func test_left_trigger_glides_and_drag_stops_without_it() -> void:
	var a := _model()
	a.start_flying(20.0)
	_run(a, 5.0, 0.0, 0.0, 0.5, 1.0)
	var b := _model()
	b.start_flying(20.0)
	_run(b, 5.0)
	assert_float(a.velocity.length()).is_greater(17.0)
	assert_float(b.velocity.length()).is_less(8.0)


func test_nose_down_dive_is_fast_and_capped() -> void:
	var m := _model()
	m.start_flying(5.0)
	var cap := float(m.cfg["accel_cap"])
	for i in int(8.0 / DT):
		m.step(0.0, -1.0, 0.5, 1.0, 0.0, Vector3(0, 0, -1), DT)
		assert_float(absf(m.tangential_accel)).is_less_equal(cap + 0.01)
		assert_float(m.velocity.length()).is_less_equal(float(m.cfg["max_speed"]) + 0.01)
	assert_float(-m.velocity.y).is_greater(60.0)


func test_climbing_costs_speed() -> void:
	var m := _model()
	m.start_flying(40.0)
	_run(m, 3.0, 0.0, 0.5, 0.5, 1.0)
	assert_float(m.velocity.length()).is_less(40.0)
	assert_float(m.velocity.y).is_greater(0.0)


func test_yaw_rate_and_accel_capped() -> void:
	var m := _model()
	m.start_flying(15.0)
	var cap := deg_to_rad(float(m.cfg["max_turn_rate_deg"]))
	var acc := deg_to_rad(float(m.cfg["yaw_accel_deg"]))
	var last := 0.0
	for i in int(3.0 / DT):
		m.step(1.0 if (i / 50) % 2 == 0 else -1.0, 0.0, 0.5, 1.0, 0.0, Vector3(0, 0, -1), DT)
		assert_float(absf(m.yaw_rate)).is_less_equal(cap + 0.0001)
		assert_float(absf(m.yaw_rate - last) / DT).is_less_equal(acc + 0.001)
		last = m.yaw_rate


func test_turning_carves_velocity_round() -> void:
	var m := _model()
	m.start_flying(20.0)
	_run(m, 1.8, 1.0, 0.0, 0.5, 1.0)
	# After about 90 degrees of turn, most of the speed points the new way.
	assert_float(m.velocity.normalized().dot(m.forward())).is_greater(0.8)
	assert_float(m.velocity.length()).is_greater(14.0)
