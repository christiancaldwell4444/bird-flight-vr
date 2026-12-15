# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
extends GdUnitTestSuite

const DT := 1.0 / 72.0
var head := Transform3D(Basis(), Vector3(0, 1.6, 0))


func _hand(x: float, y: float, pitch_deg: float = -5.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)), Vector3(x, y, -0.2))


func test_arms_out_level_is_open_glide() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	var i := w.compute(head, _hand(-0.7, 1.35), _hand(0.7, 1.35), DT, "arms")
	assert_float(i["spread"]).is_greater(0.95)
	assert_float(i["bank"]).is_equal_approx(0.0, 0.001)
	assert_float(i["pitch"]).is_equal_approx(0.0, 0.001)


func test_hands_together_is_tucked() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	var i := w.compute(head, _hand(-0.15, 1.3), _hand(0.15, 1.3), DT, "arms")
	assert_float(i["spread"]).is_equal(0.0)


func test_right_hand_lower_banks_right() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	var i := w.compute(head, _hand(-0.7, 1.55), _hand(0.7, 1.15), DT, "arms")
	assert_float(i["bank"]).is_greater(0.5)


func test_hands_tipped_down_dives() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	var i := w.compute(head, _hand(-0.7, 1.35, -40.0), _hand(0.7, 1.35, -40.0), DT, "arms")
	assert_float(i["pitch"]).is_less(-0.5)


func test_downstroke_after_raise_flaps_once() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	w.compute(head, _hand(-0.6, 1.7), _hand(0.6, 1.7), DT, "arms")
	var i := w.compute(head, _hand(-0.6, 1.64), _hand(0.6, 1.64), DT, "arms")
	assert_float(i["flap"]).is_greater(0.0)
	var j := w.compute(head, _hand(-0.6, 1.58), _hand(0.6, 1.58), DT, "arms")
	assert_float(j["flap"]).is_equal(0.0)


func test_slow_lowering_is_not_a_flap() -> void:
	var w := V1WingInput.new(Tuning.variant("wings"))
	w.compute(head, _hand(-0.6, 1.7), _hand(0.6, 1.7), DT, "arms")
	var i := w.compute(head, _hand(-0.6, 1.695), _hand(0.6, 1.695), DT, "arms")
	assert_float(i["flap"]).is_equal(0.0)


func test_head_tilt_right_banks_right_in_head_variant() -> void:
	var w := V1WingInput.new(Tuning.variant("gaze"))
	var tilted := Transform3D(Basis(Vector3.FORWARD, deg_to_rad(20.0)), Vector3(0, 1.6, 0))
	var i := w.compute(tilted, _hand(-0.7, 1.35), _hand(0.7, 1.35), DT, "head")
	assert_float(i["bank"]).is_greater(0.3)


func test_head_look_down_dives_in_head_variant() -> void:
	var w := V1WingInput.new(Tuning.variant("gaze"))
	var down := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-30.0)), Vector3(0, 1.6, 0))
	var i := w.compute(down, _hand(-0.7, 1.35), _hand(0.7, 1.35), DT, "head")
	assert_float(i["pitch"]).is_less(-0.5)
