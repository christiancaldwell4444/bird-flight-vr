# PROTOTYPE - NOT FOR PRODUCTION
# Question: does banking curve the path like a glider, whichever way the player stands?
# Date: 2026-12-15
extends GdUnitTestSuite
## v4 variants through the real input path, against data/v4/control_spec_*.json.

const DT := 1.0 / 72.0
const IDS := ["v4-a", "v4-b", "v4-c"]


func _fail_lines(checks: Array) -> String:
	return "\n".join(checks.filter(func(c): return not c["pass"]).map(
		func(c): return "%s: got %s, want %s" % [c["name"], str(c["value"]), str(c["want"])]))


func test_control_specs_pass_for_seed_3() -> void:
	# Body 3 faces 180 degrees from tracking forward, as Luna did.
	for id in IDS:
		var e := VersionRegistry.entry(id)
		var res := ControlHarness.new(e, Tuning.read(e["control_spec"])).run([3])
		for row in res["table"]:
			print("[SPEC] %s %s -> %s" % [id, row["plain"], row["result"]])
		assert_bool(res["pass"]).override_failure_message("%s\n%s" % [id, _fail_lines(res["checks"])]).is_true()


func test_every_canary_is_caught() -> void:
	for id in IDS:
		var e := VersionRegistry.entry(id)
		for cn in ControlHarness.new(e, Tuning.read(e["control_spec"])).canaries(1):
			assert_bool(cn["caught"]).override_failure_message("%s: canary %s not caught by %s" % [id, cn["name"], cn["caught_by"]]).is_true()


func test_looking_up_at_hover_never_drifts_backwards() -> void:
	# v3 slid back at 3 m/s when the player looked up while slow.
	for id in ["v4-a", "v4-b"]:
		var c := VersionRegistry.make_controller(VersionRegistry.entry(id))
		c.start_flying(0.0)
		for i in int(3.0 / DT):
			c.step({"intent": {"head_pitch_deg": 35.0, "spread": 0.7}}, DT)
		assert_float(c.velocity.length()).override_failure_message(id).is_less(0.05)


func test_turn_radius_grows_with_speed_squared() -> void:
	var radius := []
	for v in [15.0, 30.0]:
		var c := VersionRegistry.make_controller(VersionRegistry.entry("v4-b"))
		c.start_flying(v)
		for i in int(1.0 / DT):
			c.step({"intent": {"arm_deg": 20.0, "spread": 1.0}}, DT)
		radius.append(c.velocity.length() / absf(c.yaw_rate) / pow(c.velocity.length(), 2.0))
	assert_float(radius[0] / radius[1]).is_between(0.85, 1.15)
