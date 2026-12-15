# PROTOTYPE - NOT FOR PRODUCTION
# Question: can every build hold the current iteration plus the previous two, all runnable?
# Date: 2026-12-15
extends GdUnitTestSuite
## Locks the version rule (data/versions.json): every entry loads, implements
## FlightController, and flies a few seconds of bot input without errors.

const DT := 1.0 / 72.0


func test_default_version_is_listed() -> void:
	var d := VersionRegistry.data()
	assert_int(VersionRegistry.index_of(d["default"])).is_greater_equal(0)


func test_ids_are_unique() -> void:
	var seen := {}
	for e in VersionRegistry.entries():
		assert_bool(seen.has(e["id"])).override_failure_message("duplicate id %s" % e["id"]).is_false()
		seen[e["id"]] = true


func test_at_most_three_iterations() -> void:
	var its := {}
	for e in VersionRegistry.entries():
		its[int(e["iteration"])] = true
	assert_int(its.size()).is_less_equal(int(VersionRegistry.data()["max_iterations"]))


func test_every_entry_builds_a_controller() -> void:
	for e in VersionRegistry.entries():
		var c := VersionRegistry.make_controller(e)
		assert_object(c).override_failure_message(e["id"]).is_not_null()
		assert_bool(c is FlightController).override_failure_message(e["id"]).is_true()
		for key in ["crash_lookahead", "crash_fade_rate", "respawn_black_time", "respawn_fade_in",
				"vignette_yaw_full_deg", "vignette_accel_full", "vignette_min_radius"]:
			assert_bool(c.cfg.has(key)).override_failure_message("%s lacks %s" % [e["id"], key]).is_true()
		assert_dict(VersionRegistry.limits(e)).override_failure_message(e["id"]).is_not_empty()


func test_every_entry_perches_launches_and_flies() -> void:
	for e in VersionRegistry.entries():
		var c := VersionRegistry.make_controller(e)
		c.perch(0.0)
		for i in 30:
			var v := c.step({"intent": {}}, DT)
			assert_vector(v).override_failure_message("%s moved on the perch" % e["id"]).is_equal(Vector3.ZERO)
		# Each version's own launch: v1 spread and flap, v2 right trigger.
		var launch := {"spread": 1.0, "flap": 1.0, "rt": 1.0}
		for i in int(3.0 / DT):
			c.step({"intent": launch}, DT)
		assert_bool(c.perched).override_failure_message("%s did not launch" % e["id"]).is_false()
		assert_float(c.velocity.length()).override_failure_message(e["id"]).is_greater(0.5)
		assert_str(c.launch_hint()).is_not_empty()


func test_version_files_are_separate() -> void:
	# A version is frozen by never editing its files: no two iterations share them.
	var owner := {}
	for e in VersionRegistry.entries():
		for key in ["tuning", "limits", "controller"]:
			var path: String = e[key]
			if owner.has(path):
				assert_int(owner[path]).override_failure_message("%s shared across iterations" % path).is_equal(int(e["iteration"]))
			owner[path] = int(e["iteration"])
