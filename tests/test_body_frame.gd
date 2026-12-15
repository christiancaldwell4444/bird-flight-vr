# PROTOTYPE - NOT FOR PRODUCTION
# Question: does every version fly the way the player faces, wherever they stand in the room?
# Date: 2026-12-15
extends GdUnitTestSuite
## Regression for playtest 3: Luna stood 173 degrees from tracking forward and
## the right trigger pushed backwards. Runs the real game scene per version.

const MAIN := preload("res://src/main.tscn")


func _launch(id: String, facing: float, skip: bool = false) -> Dictionary:
	Main.boot_mode = "bot"
	Main.boot_version = id
	var main: Main = MAIN.instantiate()
	add_child(main)
	var bird := main.bird
	bird.set_physics_process(false)
	var pp := PosePuppet.new(1, false)
	ControlHarness.place_puppet(pp, -1, facing)
	var dt := 1.0 / 72.0
	for i in 60:
		bird.bot_pose = pp.input({"spread": 0.5}, 0.0)
		bird._physics_process(dt)
	if skip:
		bird.origin.transform = Transform3D()
	var gaze := -bird.camera.global_basis.z
	var eye := bird.camera.global_position
	for i in 72:
		bird.bot_pose = pp.input({"spread": 0.5, "rt": 1.0}, 0.0)
		bird._physics_process(dt)
		if skip:
			bird.origin.transform = Transform3D()
	var moved := bird.camera.global_position - eye
	var out := {"angle": rad_to_deg(Vector2(gaze.x, gaze.z).angle_to(Vector2(moved.x, moved.z))), "dist": moved.length(),
		"eye": eye, "gaze": gaze, "start": main.course.start_position(), "start_heading": main.course.start_heading()}
	main.free()
	return out


func test_thrust_goes_where_the_player_faces() -> void:
	for e in VersionRegistry.entries():
		for facing in [0.0, 90.0, 180.0, 270.0]:
			var r := _launch(e["id"], facing)
			var note := "%s facing %d: %s" % [e["id"], int(facing), str(r)]
			assert_float(r["dist"]).override_failure_message(note).is_greater(1.0)
			assert_float(absf(r["angle"])).override_failure_message(note).is_less(5.0)
			# The player starts over the perch, facing the course.
			var eye: Vector3 = r["eye"]
			var start: Vector3 = r["start"]
			assert_float(Vector2(eye.x - start.x, eye.z - start.z).length()).override_failure_message(note).is_less(0.2)
			var want := Vector3(0, 0, -1).rotated(Vector3.UP, r["start_heading"])
			assert_float((r["gaze"] as Vector3).angle_to(want)).override_failure_message(note).is_less(0.1)


func test_without_the_frame_the_check_fails() -> void:
	assert_float(absf(_launch("v4-a", 180.0, true)["angle"])).is_greater(90.0)


func test_turning_round_on_the_perch_keeps_the_world_still() -> void:
	var f := BodyFrame.new()
	f.align(Transform3D(Basis(), Vector3(0.5, 1.6, 0.2)))
	var heading := 0.3
	var before := Basis(Vector3.UP, heading) * f.xform.basis
	for i in 200:
		heading += f.follow(Transform3D(Basis(Vector3.UP, 2.0), Vector3(0.5, 1.6, 0.2)), 0.2, 1.0 / 72.0)
	var after := Basis(Vector3.UP, heading) * f.xform.basis
	assert_float(before.get_rotation_quaternion().angle_to(after.get_rotation_quaternion())).is_less(0.001)
	assert_float(wrapf(heading - 2.3, -PI, PI)).is_equal_approx(0.0, 0.01)
