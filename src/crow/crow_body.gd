# PROTOTYPE - NOT FOR PRODUCTION
# Question: does a modelled crow body make flight read as "being a crow"?
# Date: 2026-12-15
class_name CrowBody
extends Node3D
## The crow model as a self-contained body any scene can add.
##
## Loads the glTF built by tools/blender/build_crow.py (path in
## data/asset_crow.json), plays its named poses and can hide the head for
## first person. Holds no flight logic: the flight code tells it what to show.
## Built at real crow size (about 0.9 m wingspan); fit_wingspan() rescales.

const SPEC_PATH := "res://data/asset_crow.json"
## Poses the asset spec requires; the lint and tests/test_crow_asset.gd check them.
const POSES: Array[String] = ["glide", "dive", "flap", "perch"]

var model: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer


## Reads the asset spec (budgets, anatomy, pose list).
static func load_spec() -> Dictionary:
	var f := FileAccess.open(SPEC_PATH, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())


func _ready() -> void:
	var spec := load_spec()
	var scene: PackedScene = load("res://" + str(spec["output"]))
	model = scene.instantiate()
	add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	_use_vertex_colours(model)
	if anim.has_animation("flap"):
		anim.get_animation("flap").loop_mode = Animation.LOOP_LINEAR
	play_pose("glide", 0.0)


## Blends to one of POSES over blend_s seconds.
func play_pose(pose: String, blend_s: float = 0.2) -> void:
	if anim and anim.has_animation(pose):
		anim.play(pose, blend_s)


## Hides the head (and optionally the beak) so a first-person camera can sit inside it.
func set_first_person(on: bool, keep_beak: bool = true) -> void:
	_mesh("Crow_Head").visible = not on
	_mesh("Crow_Beak").visible = (not on) or keep_beak


## Scales the body so its spread wingspan equals span_m (for example the player's arm span).
func fit_wingspan(span_m: float) -> void:
	var w := _mesh("Crow_Body").get_aabb().size.x
	if w > 0.0:
		scale = Vector3.ONE * (span_m / w)


## Godot's glTF import keeps COLOR_0 but leaves vertex_color_use_as_albedo off,
## which renders the crow white. The style puts all colour in vertex colours
## (data/asset_crow.json look), so switch it on for every surface.
static func _use_vertex_colours(root: Node) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i) as BaseMaterial3D
			if mat:
				mat.vertex_color_use_as_albedo = true


func _mesh(mesh_name: String) -> MeshInstance3D:
	return model.find_child(mesh_name, true, false) as MeshInstance3D
