# PROTOTYPE - NOT FOR PRODUCTION
# Question: what should the width of the arms control?
# Date: 2026-12-19
extends GdUnitTestSuite
## v6: all of v5 in one, arm width as the strength of the wings, against
## data/v6/control_spec_*.json.

const DT := 1.0 / 72.0
const IDS := ["v6-0", "v6-a", "v6-b", "v6-c", "v6-d"]


func _make(id: String, cfg: Dictionary = {}) -> FlightController:
	var c := VersionRegistry.make_controller(VersionRegistry.entry(id))
	c.cfg.merge(cfg, true)
	return c


func _fly(c: FlightController, intent: Dictionary, secs: float, speed: float = 20.0) -> FlightController:
	c.start_flying(speed)
	for i in int(secs / DT):
		c.step({"intent": intent}, DT)
	return c


func _boot(id: String) -> Main:
	Main.boot_mode = "bot"
	Main.boot_version = id
	var main: Main = preload("res://src/main.tscn").instantiate()
	add_child(main)
	main.bird.set_physics_process(false)
	main.bird.place(Vector3(0, 300, 400), 0.0)
	main.bird._physics_process(DT)
	return main


func test_control_specs_pass_standing_and_seated() -> void:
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


func test_combined_at_full_v5_control_is_v5_d() -> void:
	# The approved flight: with the width's effect taken out, v6-0 must be v5-D.
	var out := {"wing_control_in": [1, 1, 1, 1, 1], "wing_control_out": [1, 1, 1, 1, 1]}
	for it in [{"spread": 1.0, "hand_pitch_deg": -30.0}, {"spread": 0.7, "arm_deg": 22.0, "rt": 0.6}, {"spread": 0.5, "sweep_deg": 30.0, "head_roll_deg": 25.0}, {"spread": 1.0, "head_pitch_deg": 45.0, "lt": 0.5}]:
		var want := _fly(_make("v5-d"), it, 4.0)
		var got := _fly(_make("v6-0", out), it, 4.0)
		assert_float(got.velocity.distance_to(want.velocity)).override_failure_message(str(it)).is_less(1e-3)
		assert_float(absf(got.heading - want.heading)).is_less(1e-4)


func test_arm_width_never_changes_speed_in_a() -> void:
	# Luna: "the wing spread should not have any direct effect on velocity".
	for it in [{}, {"rt": 1.0}, {"lt": 0.6}]:
		var ref := _fly(_make("v6-a"), _with(it, 0.0), 6.0)
		for s in [0.25, 0.5, 0.75, 1.0]:
			assert_float(_fly(_make("v6-a"), _with(it, s), 6.0).velocity.distance_to(ref.velocity)).override_failure_message("%s at width %s" % [it, s]).is_less(1e-5)


static func _with(it: Dictionary, spread: float) -> Dictionary:
	var m := it.duplicate()
	m["spread"] = spread
	return m


func test_other_variants_sit_at_the_middle_of_every_dial() -> void:
	# Luna: what a variant does not put on its dial sits in the middle of the range the others test.
	var b := _make("v6-b") as V6Controller
	var c := _make("v6-c") as V6Controller
	var d := _make("v6-d") as V6Controller
	for e in VersionRegistry.entries():
		if int(e["iteration"]) == 6 and e.has("dial"):
			var steps: Array = e["dial"]["steps"]
			assert_int(steps.size()).is_equal(5)
			assert_float(float(e["dial"]["default"])).override_failure_message(e["id"]).is_equal(float(steps[2]))
			for id in IDS:
				assert_float(float(_make(id).cfg[e["dial"]["key"]])).override_failure_message("%s in %s" % [e["dial"]["key"], id]).is_equal(float(steps[2]))
	assert_float(d.drag_max()).is_equal(b.drag_max())
	assert_float(d.thrust_max()).is_equal(c.thrust_max())
	# Each step of D trades one for the other.
	var b_steps: Array = VersionRegistry.entry("v6-b")["dial"]["steps"]
	var c_steps: Array = VersionRegistry.entry("v6-c")["dial"]["steps"]
	for i in 5:
		d.set_dial("balance", i + 1)
		assert_float(d.drag_max()).is_equal(float(b_steps[4 - i]))
		assert_float(d.thrust_max()).is_equal(float(c_steps[i]))


func test_trigger_launches_with_arms_out_only_where_width_is_thrust() -> void:
	for id in IDS:
		for spread in [0.05, 1.0]:
			var c := _make(id)
			c.perch(0.0)
			for i in 72:
				c.step({"intent": {"spread": spread, "rt": 1.0}}, DT)
			var stays: bool = id in ["v6-c", "v6-d"] and spread < 0.5
			assert_bool(c.perched).override_failure_message("%s at width %s" % [id, spread]).is_equal(stays)
		assert_bool("Spread your arms" in _make(id).perch_hint()).is_equal(id in ["v6-c", "v6-d"])


func test_view_tilts_about_the_head_without_moving_it() -> void:
	var main := _boot("v6-0")
	var bird := main.bird
	bird.controller.start_flying(20.0)
	var worst := 0.0
	for i in 144:
		bird.bot_intent = {"arm_deg": 18.0, "hand_pitch_deg": 22.0, "spread": 0.623, "rt": 1.0}
		bird._physics_process(DT)
		worst = maxf(worst, bird.head_pose().origin.distance_to(bird.body_head().origin))
	assert_float(worst).is_less(1e-4)
	# The detector itself: tilting about the floor instead would carry the head along.
	var about_floor := Transform3D(bird.view_tilt(), Vector3.ZERO) * bird.body_head()
	assert_float(about_floor.origin.distance_to(bird.body_head().origin)).is_greater(0.2)
	# Nose up: the view looks up by half. Right bank: right side down by half.
	var d := bird.controller.debug_state()
	assert_float(rad_to_deg(bird.view_pitch)).is_equal_approx(float(d["nose_pitch_deg"]) * 0.5, 1.0)
	assert_float(float(d["nose_pitch_deg"])).is_greater(15.0)
	assert_float(rad_to_deg(asin(-bird.head_pose().basis.z.y))).is_equal_approx(rad_to_deg(bird.view_pitch), 0.1)
	assert_float(bird.head_pose().basis.x.y).is_less(-0.1)
	main.free()


func test_view_eases_level_when_switching_away() -> void:
	var main := _boot("v6-0")
	var bird := main.bird
	bird.controller.start_flying(20.0)
	for i in 144:
		bird.bot_intent = {"arm_deg": 18.0, "hand_pitch_deg": 22.0, "spread": 0.623, "rt": 1.0}
		bird._physics_process(DT)
	bird.switch_version("v4-c")
	for i in 72:
		var last := [bird.view_roll, bird.view_pitch]
		bird._physics_process(DT)
		assert_float(absf(bird.view_roll - last[0])).is_less(deg_to_rad(1.0))
		assert_float(absf(bird.view_pitch - last[1])).is_less(deg_to_rad(1.0))
	assert_float(bird.view_roll).is_equal_approx(0.0, 1e-6)
	assert_float(bird.view_pitch).is_equal_approx(0.0, 1e-6)
	main.free()


func test_left_stick_sets_view_pitch_for_every_v6_version() -> void:
	var main := _boot("v6-a")
	var bird := main.bird
	assert_str(bird.view_pitch_line()).contains("50%")
	for y in [-0.9, -1.0, 0.0, -0.9, 0.1]:
		bird._read_flick(y, 0)
	assert_str(bird.view_pitch_line()).contains(" 0%")
	# The right stick is its own: the dial has not moved.
	assert_float(bird.dial_value()).is_equal(3.0)
	bird.switch_version("v6-d")
	assert_float(float(bird.cfg["view_pitch_share"])).is_equal(0.0)
	bird.controller.start_flying(20.0)
	for i in 144:
		bird.bot_intent = {"hand_pitch_deg": 25.0, "spread": 0.8, "rt": 1.0}
		bird._physics_process(DT)
	assert_float(absf(bird.view_pitch)).is_less(1e-6)
	# Versions whose view never pitches have no such setting.
	bird.switch_version("v5-d")
	assert_str(bird.view_pitch_line()).is_empty()
	main.free()


func test_every_dial_step_has_words() -> void:
	var main := _boot("v6-a")
	for id in ["v6-a", "v6-b", "v6-c", "v6-d"]:
		main.bird.switch_version(id)
		for i in 9:
			main.bird.step_dial(-1)
		var seen := {}
		for i in 5:
			seen[main.bird.dial_line()] = true
			main.bird.step_dial(1)
		assert_int(seen.size()).override_failure_message("%s: %s" % [id, seen.keys()]).is_equal(5)
	main.free()


func test_nose_held_up_without_speed_never_slides_backwards() -> void:
	for id in IDS:
		for spread in [0.1, 1.0]:
			var c := _make(id)
			c.start_flying(12.0)
			var worst := 0.0
			for i in int(16.0 / DT):
				var up := i * DT < 6.0
				c.step({"intent": {"spread": spread, "hand_pitch_deg": 45.0 if up else 0.0, "head_pitch_deg": 40.0 if up else 0.0}}, DT)
				worst = minf(worst, c.velocity.dot(Basis(Vector3.UP, c.heading) * Vector3.FORWARD))
			assert_float(worst).override_failure_message("%s went backwards at %.1f m/s" % [id, -worst]).is_greater(-1.5)
