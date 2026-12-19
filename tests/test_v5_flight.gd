# PROTOTYPE - NOT FOR PRODUCTION
# Question: does tilting the controllers feel like pitching your wings?
# Date: 2026-12-19
extends GdUnitTestSuite
## v5: v4-C plus the tilt of the controllers, against data/v5/control_spec_*.json.

const DT := 1.0 / 72.0
const IDS := ["v5-a", "v5-b", "v5-c", "v5-d"]


func _fly(id: String, intent: Dictionary, secs: float, speed: float = 20.0) -> FlightController:
	var c := VersionRegistry.make_controller(VersionRegistry.entry(id))
	c.start_flying(speed)
	for i in int(secs / DT):
		c.step({"intent": intent}, DT)
	return c


func test_control_specs_pass_for_seed_3() -> void:
	for id in IDS:
		var e := VersionRegistry.entry(id)
		var res := ControlHarness.new(e, Tuning.read(e["control_spec"])).run([3, 6])
		for row in res["table"]:
			print("[SPEC] %s %s -> %s" % [id, row["plain"], row["result"]])
		var bad: Array = res["checks"].filter(func(c): return not c["pass"])
		assert_bool(res["pass"]).override_failure_message("%s\n%s" % [id, "\n".join(bad.map(
			func(c): return "%s: got %s, want %s" % [c["name"], str(c["value"]), str(c["want"])]))]).is_true()


func test_every_canary_is_caught() -> void:
	for id in IDS:
		var e := VersionRegistry.entry(id)
		for cn in ControlHarness.new(e, Tuning.read(e["control_spec"])).canaries(1):
			assert_bool(cn["caught"]).override_failure_message("%s: canary %s not caught by %s" % [id, cn["name"], cn["caught_by"]]).is_true()


func test_base_with_v4_c_tuning_is_v4_c() -> void:
	# The approved flight: apart from the tuned changes, v5-A must not differ.
	var old := VersionRegistry.tuning(VersionRegistry.entry("v4-c"))
	for it in [{"spread": 1.0}, {"spread": 0.7, "arm_deg": 22.0, "rt": 0.6}, {"spread": 0.4, "head_pitch_deg": -40.0}, {"spread": 1.0, "head_pitch_deg": 45.0, "lt": 0.5}]:
		var want := _fly("v4-c", it, 4.0)
		var got := VersionRegistry.make_controller(VersionRegistry.entry("v5-a"))
		got.cfg.merge(old, true)
		got.cfg["turn_tightness"] = 1.0
		got.start_flying(20.0)
		for i in int(4.0 / DT):
			got.step({"intent": it}, DT)
		assert_float(got.velocity.distance_to(want.velocity)).override_failure_message(str(it)).is_less(1e-4)
		assert_float(absf(got.heading - want.heading)).is_less(1e-5)


func test_arm_width_and_brake_read_as_in_v4_c() -> void:
	# Luna: the best arm-width and air-brake controls. Same poses, same readings.
	var a := VersionRegistry.make_controller(VersionRegistry.entry("v4-c"))
	var b := VersionRegistry.make_controller(VersionRegistry.entry("v5-a"))
	var pp := PosePuppet.new(2)
	var t := 0.0
	for c in [a, b]:
		c.start_flying(15.0)
	for s in [1.0, 0.8, 0.5, 0.3, 0.1]:
		for lt in [0.0, 0.4, 1.0]:
			for i in 10:
				var raw := pp.input({"arms": "out", "spread": s, "lt": lt}, t)
				t += DT
				a.step(raw, DT)
				b.step(raw, DT)
			assert_float(b.debug_state()["wing"]).is_equal_approx(a.debug_state()["wing"], 1e-6)
			assert_float(b.debug_state()["brake"]).override_failure_message("spread %s lt %s" % [s, lt]).is_equal_approx(a.debug_state()["brake"], 1e-6)


func test_view_rolls_about_the_head_without_moving_it() -> void:
	Main.boot_mode = "bot"
	Main.boot_version = "v5-c"
	var main: Main = preload("res://src/main.tscn").instantiate()
	add_child(main)
	var bird := main.bird
	bird.set_physics_process(false)
	bird.place(Vector3(0, 300, 400), 0.0)
	bird._physics_process(DT)
	bird.controller.start_flying(20.0)
	var worst := 0.0
	for i in 72:
		bird.bot_intent = {"arm_deg": 27.5}
		bird._physics_process(DT)
		worst = maxf(worst, bird.head_pose().origin.distance_to(bird.body_head().origin))
	assert_float(worst).is_less(1e-4)
	# Right bank: the right side of the view goes down, by half the bank.
	assert_float(V5Controller.head_roll_deg(bird.head_pose())).is_equal_approx(22.5, 1.0)
	# Switching away levels the view smoothly.
	var last := bird.view_roll
	bird.switch_version("v5-a")
	for i in 72:
		bird._physics_process(DT)
		assert_float(absf(bird.view_roll - last)).is_less(deg_to_rad(1.0))
		last = bird.view_roll
	assert_float(last).is_equal_approx(0.0, 1e-6)
	main.free()


func test_dial_steps_apply_and_persist() -> void:
	Main.boot_mode = "bot"
	Main.boot_version = "v5-a"
	var main: Main = preload("res://src/main.tscn").instantiate()
	add_child(main)
	var bird := main.bird
	bird.set_physics_process(false)
	for i in 9:
		bird.step_dial(1)
	assert_float(bird.controller.cfg["turn_tightness"]).is_equal_approx(1.45, 1e-6)
	bird.switch_version("v5-b")
	assert_float(bird.controller.cfg["turn_tightness"]).is_equal_approx(1.15, 1e-6)
	bird.switch_version("v5-a")
	assert_float(bird.controller.cfg["turn_tightness"]).is_equal_approx(1.45, 1e-6)
	# One step per flick of the stick, however long it is held.
	for y in [0.9, 1.0, 0.8, -0.1, -0.9, -1.0]:
		bird._read_flick(y)
	assert_float(bird.dial_value()).is_equal_approx(1.3, 1e-6)
	main.free()


func test_twist_reads_the_same_wherever_the_controller_points() -> void:
	for yaw in [-70.0, -30.0, 0.0, 30.0, 70.0]:
		var rest := Quaternion(Vector3.UP, deg_to_rad(yaw)) * Quaternion(Vector3.RIGHT, deg_to_rad(20.0))
		var tilted := Quaternion(Vector3.RIGHT, deg_to_rad(25.0)) * rest
		assert_float(V5WingTilt.twist_deg(tilted, rest, Vector3.RIGHT)).is_equal_approx(25.0, 0.01)
		# Raising the arm 30 degrees turns the hand about the forward axis only.
		var raised := Quaternion(Vector3.FORWARD, deg_to_rad(30.0)) * rest
		assert_float(V5WingTilt.twist_deg(raised, rest, Vector3(cos(deg_to_rad(30.0)), -sin(deg_to_rad(30.0)), 0))).is_equal_approx(0.0, 0.01)


func test_v4_c_hands_over_to_v5_and_back_in_mid_air() -> void:
	for pair in [["v4-c", "v5-a"], ["v5-b", "v4-c"], ["v5-a", "v5-c"], ["v5-d", "v5-b"]]:
		var a := _fly(pair[0], {"arm_deg": 20.0, "hand_pitch_deg": 20.0}, 1.0)
		var b := VersionRegistry.make_controller(VersionRegistry.entry(pair[1]))
		assert_bool(b.adopt(a)).is_true()
		assert_vector(b.velocity).is_equal(a.velocity)
		b.step({"intent": {"arm_deg": 20.0}}, DT)
		assert_float(b.velocity.distance_to(a.velocity)).override_failure_message(str(pair)).is_less(1.0)


func test_nose_held_up_without_speed_never_slides_backwards() -> void:
	# Found by replaying Luna's playtest 4 hands through v5-D: 10 s of flying tail first.
	for id in ["v5-a", "v5-b", "v5-c", "v5-d"]:
		var c := VersionRegistry.make_controller(VersionRegistry.entry(id))
		c.start_flying(12.0)
		var worst := 0.0
		for i in int(16.0 / DT):
			var up := i * DT < 6.0
			c.step({"intent": {"spread": 1.0, "hand_pitch_deg": 45.0 if up else 0.0, "head_pitch_deg": 40.0 if up else 0.0}}, DT)
			worst = minf(worst, c.velocity.dot(Basis(Vector3.UP, c.heading) * Vector3.FORWARD))
		assert_float(worst).override_failure_message("%s went backwards at %.1f m/s" % [id, -worst]).is_greater(-1.5)
