# PROTOTYPE - NOT FOR PRODUCTION
# Question: does every kind of information we claim to show really have a live value?
# Date: 2026-12-15
extends GdUnitTestSuite
## Checks data/hud_catalogue.json against the running game.

const MAIN := preload("res://src/main.tscn")


func _entries() -> Array:
	return Tuning.read(FlightInstruments.CATALOGUE)["entries"]


func test_catalogue_entries_are_complete() -> void:
	var groups: Array = Tuning.read(FlightInstruments.CATALOGUE)["groups"]
	var seen := {}
	for e in _entries():
		assert_bool(seen.has(e["id"])).override_failure_message("twice: %s" % e["id"]).is_false()
		seen[e["id"]] = true
		assert_bool(e["group"] in groups).override_failure_message(e["id"]).is_true()
		assert_bool(e["status"] in ["shown", "planned"]).override_failure_message(e["id"]).is_true()
		for k in ["question", "source", "diegetic_idea"]:
			assert_str(e[k]).override_failure_message("%s lacks %s" % [e["id"], k]).is_not_empty()


func test_every_shown_entry_has_a_live_value_in_v5_and_v6() -> void:
	for id in ["v5-a", "v5-b", "v5-c", "v5-d", "v6-0", "v6-a", "v6-b", "v6-c", "v6-d"]:
		Main.boot_mode = "bot"
		Main.boot_version = id
		var main: Main = MAIN.instantiate()
		add_child(main)
		var bird := main.bird
		bird.set_physics_process(false)
		for i in 72:
			bird.bot_intent = {"rt": 1.0, "arm_deg": 15.0}
			bird._physics_process(1.0 / 72.0)
		for e in _entries():
			if e["status"] == "shown":
				if e.has("only_in") and not id in e["only_in"]:
					assert_bool(bird.instruments.live.has(e["id"])).override_failure_message("%s: %s does nothing here" % [id, e["id"]]).is_false()
					continue
				assert_bool(bird.instruments.live.has(e["id"])).override_failure_message("%s: %s has no live value" % [id, e["id"]]).is_true()
		assert_str(bird.instruments.version_label.text).contains("Y = next, B = previous")
		assert_float(bird.instruments.live["speed"]).is_greater(1.0)
		main.free()


func test_predicted_path_curves_the_way_the_bird_turns() -> void:
	var right := FlightInstruments.predict(Vector3(0, 0, -15), 20.0, 0.0)
	var left := FlightInstruments.predict(Vector3(0, 0, -15), -20.0, 0.0)
	assert_float((right[-1] as Vector3).x).is_greater(3.0)
	assert_float((left[-1] as Vector3).x).is_less(-3.0)


func test_stall_warning_only_where_airspeed_holds_the_bird_up() -> void:
	for pair in [["v4-a", false], ["v4-c", true]]:
		var c := VersionRegistry.make_controller(VersionRegistry.entry(pair[0]))
		c.start_flying(4.0)
		c.step({"intent": {"spread": 1.0, "lt": 0.0}}, 1.0 / 72.0)
		var ins := FlightInstruments.new()
		var o := ins.derive(c.debug_state(), {"head": Transform3D(), "heading": 0.0, "altitude": 100.0, "perched": false})
		assert_bool(o["stall_warning"]).override_failure_message(pair[0]).is_equal(pair[1])
		ins.free()
