# PROTOTYPE - NOT FOR PRODUCTION
# Question: does RC-plane-style flight (arms roll, head points the nose) behave as specified?
# Date: 2026-12-15
extends GdUnitTestSuite
## v3 controls through the real input path (PosePuppet poses), measured against
## data/v3/control_spec.json, plus the planted-defect canaries.

const DT := 1.0 / 72.0


func _entry() -> Dictionary:
	return VersionRegistry.entry("v3")


func _spec() -> Dictionary:
	return Tuning.read(_entry()["control_spec"])


func _fail_lines(checks: Array) -> String:
	return "\n".join(checks.filter(func(c): return not c["pass"]).map(
		func(c): return "%s: got %s, want %s" % [c["name"], str(c["value"]), str(c["want"])]))


func test_control_spec_passes_for_seed_1() -> void:
	var res := ControlHarness.new(_entry(), _spec()).run([1])
	for row in res["table"]:
		print("[SPEC] %s -> %s" % [row["plain"], row["result"]])
	assert_bool(res["pass"]).override_failure_message(_fail_lines(res["checks"])).is_true()


func test_every_canary_is_caught() -> void:
	for cn in ControlHarness.new(_entry(), _spec()).canaries(1):
		assert_bool(cn["caught"]).override_failure_message("canary %s not caught by %s" % [cn["name"], cn["caught_by"]]).is_true()


func test_symmetric_pose_gives_exactly_zero_turn() -> void:
	var c: V3Controller = VersionRegistry.make_controller(_entry())
	c.perch(0.0)
	var pp := PosePuppet.new(1, false)
	for i in 60:
		c.step(pp.input({"spread": 1.0}, 0.0), DT)
	c.start_flying(15.0)
	for i in int(5.0 / DT):
		c.step(pp.input({"spread": 0.5, "lt": 1.0}, 0.0), DT)
	assert_float(c.yaw_rate).is_equal(0.0)
	assert_float(c.model.bank).is_equal(0.0)


func test_view_only_ever_yaws() -> void:
	# The controller only hands the rig a heading; bank and nose pitch stay inside the model.
	var c: V3Controller = VersionRegistry.make_controller(_entry())
	c.start_flying(15.0)
	for i in int(2.0 / DT):
		c.step({"intent": {"arm_deg": 30.0, "head_pitch_deg": 30.0}}, DT)
	assert_float(absf(c.model.bank)).is_greater(0.3)
	assert_float(c.model.pitch).is_greater(0.2)
	assert_bool(c.heading != 0.0).is_true()


func test_perched_until_right_trigger() -> void:
	var c: V3Controller = VersionRegistry.make_controller(_entry())
	c.perch(0.0)
	for i in 72:
		assert_vector(c.step({"intent": {"arm_deg": 30.0, "lt": 1.0}}, DT)).is_equal(Vector3.ZERO)
	c.step({"intent": {"rt": 1.0}}, DT)
	assert_bool(c.perched).is_false()


func test_dive_with_nose_down_and_glide_is_fast() -> void:
	var c: V3Controller = VersionRegistry.make_controller(_entry())
	c.start_flying(10.0)
	for i in int(6.0 / DT):
		c.step({"intent": {"head_pitch_deg": -70.0, "lt": 1.0, "spread": 0.2}}, DT)
	assert_float(-c.velocity.y).is_greater(50.0)
