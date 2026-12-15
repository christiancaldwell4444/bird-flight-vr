# PROTOTYPE - NOT FOR PRODUCTION
# Question: does the crow glTF import into Godot the way the asset spec says?
# Date: 2026-12-15
extends GdUnitTestSuite
## Engine-side half of the asset checks; tools/blender/asset_lint.py is the file-side half.


func _crow() -> CrowBody:
	var c: CrowBody = auto_free(CrowBody.new())
	add_child(c)
	return c


func test_skeleton_within_bone_budget() -> void:
	var c := _crow()
	var budget: int = int(CrowBody.load_spec()["budget"]["max_bones"])
	assert_int(c.skeleton.get_bone_count()).is_greater(0)
	assert_int(c.skeleton.get_bone_count()).is_less_equal(budget)


func test_has_every_pose() -> void:
	var c := _crow()
	for pose in CrowBody.POSES:
		assert_bool(c.anim.has_animation(pose)).override_failure_message("missing pose " + pose).is_true()
	assert_int(c.anim.get_animation("flap").loop_mode).is_equal(Animation.LOOP_LINEAR)


func test_faces_model_front() -> void:
	var c := _crow()
	var beak := c.model.find_child("Crow_Beak", true, false) as MeshInstance3D
	var body := c.model.find_child("Crow_Body", true, false) as MeshInstance3D
	assert_float(beak.get_aabb().get_center().z).is_greater(body.get_aabb().get_center().z)
	assert_float(Vector3.MODEL_FRONT.z).is_equal(1.0)


func test_first_person_hides_head_keeps_beak() -> void:
	var c := _crow()
	c.set_first_person(true)
	assert_bool((c.model.find_child("Crow_Head", true, false) as Node3D).visible).is_false()
	assert_bool((c.model.find_child("Crow_Beak", true, false) as Node3D).visible).is_true()


func test_fit_wingspan_scales_to_arm_span() -> void:
	var c := _crow()
	c.fit_wingspan(1.8)
	var w := (c.model.find_child("Crow_Body", true, false) as MeshInstance3D).get_aabb().size.x
	assert_float(w * c.scale.x).is_equal_approx(1.8, 0.001)


func test_colour_comes_from_vertex_colours() -> void:
	var c := _crow()
	var body := c.model.find_child("Crow_Body", true, false) as MeshInstance3D
	var mat := body.mesh.surface_get_material(0) as BaseMaterial3D
	assert_object(mat).is_not_null()
	assert_bool(mat.get_flag(BaseMaterial3D.FLAG_ALBEDO_FROM_VERTEX_COLOR)).is_true()
	assert_int(body.mesh.get_surface_count()).is_equal(1)
