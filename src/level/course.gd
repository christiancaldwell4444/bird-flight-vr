# PROTOTYPE - NOT FOR PRODUCTION
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name Course
extends Node3D
## Builds the grey-box course from data/course.json and tracks ring passes.
## Rings are passed in order; passing one makes it the respawn checkpoint.

signal ring_passed(index: int)

const COURSE_PATH := "res://data/course.json"

var data: Dictionary
var ring_centers: Array[Vector3] = []
var ring_normals: Array[Vector3] = []
var ring_nodes: Array[MeshInstance3D] = []
var next_ring := 0
var ring_radius := 7.0

var _mat_next := _flat(Color(1.0, 0.55, 0.1))
var _mat_later := _flat(Color(0.75, 0.5, 0.3, 0.6))
var _mat_done := _flat(Color(0.3, 0.8, 0.4, 0.5))


static func load_data() -> Dictionary:
	var f := FileAccess.open(COURSE_PATH, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())


static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _flat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	if col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _ready() -> void:
	data = load_data()
	ring_radius = float(data["ring_radius"])
	_build_ground()
	_build_blocks()
	_build_filler()
	_build_rings()


func start_position() -> Vector3:
	return vec(data["start"]["pos"])


func start_heading() -> float:
	return deg_to_rad(float(data["start"]["heading_deg"]))


## Heading (radians, FlightModel convention) that faces from a point to a target.
static func heading_to(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)


## Checkpoint for respawn: last passed ring (or the start), facing the next ring.
func checkpoint() -> Dictionary:
	if next_ring == 0:
		return {"pos": start_position(), "heading": start_heading()}
	var pos := ring_centers[next_ring - 1]
	var target := ring_centers[mini(next_ring, ring_centers.size() - 1)]
	var h: float = heading_to(pos, target) if next_ring < ring_centers.size() else heading_to(ring_centers[next_ring - 2], pos)
	return {"pos": pos, "heading": h}


func reset_progress() -> void:
	next_ring = 0
	_recolor()


## Call once per tick with the head's previous and current world positions.
func track(prev: Vector3, cur: Vector3) -> void:
	if next_ring >= ring_centers.size():
		return
	var c := ring_centers[next_ring]
	var n := ring_normals[next_ring]
	var a := (prev - c).dot(n)
	var b := (cur - c).dot(n)
	if a < 0.0 and b >= 0.0:
		var t := a / (a - b)
		var hit := prev.lerp(cur, t)
		if hit.distance_to(c) <= ring_radius:
			next_ring += 1
			_recolor()
			ring_passed.emit(next_ring - 1)


func finished() -> bool:
	return next_ring >= ring_centers.size()


func _build_ground() -> void:
	var size := float(data["ground_size"])
	var body := StaticBody3D.new()
	body.name = "Ground"
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	mesh.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://src/level/grid.gdshader")
	mesh.material_override = mat
	body.add_child(mesh)
	body.position = Vector3(100, 0, -300)
	add_child(body)


func _add_block(pos: Vector3, size: Vector3, col: Color, block_name: String) -> void:
	var body := StaticBody3D.new()
	body.name = block_name
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = _flat(col)
	body.add_child(mesh)
	add_child(body)


func _build_blocks() -> void:
	for b in data["blocks"]:
		_add_block(vec(b["pos"]), vec(b["size"]), Color(0.55, 0.57, 0.6), b["name"])


func _dist_to_ring_line(p: Vector2) -> float:
	var pts: Array[Vector2] = [Vector2(start_position().x, start_position().z)]
	for r in data["rings"]:
		var v := vec(r["pos"])
		pts.append(Vector2(v.x, v.z))
	var best := INF
	for i in range(pts.size() - 1):
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p))
	return best


func _build_filler() -> void:
	var f: Dictionary = data["filler"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f["seed"])
	var placed := 0
	var tries := 0
	while placed < int(f["count"]) and tries < 2000:
		tries += 1
		var x := rng.randf_range(float(f["area_min"][0]), float(f["area_max"][0]))
		var z := rng.randf_range(float(f["area_min"][1]), float(f["area_max"][1]))
		var h := rng.randf_range(float(f["height_range"][0]), float(f["height_range"][1]))
		var w := rng.randf_range(float(f["width_range"][0]), float(f["width_range"][1]))
		var p := Vector2(x, z)
		if _dist_to_ring_line(p) < float(f["clearance_from_ring_line"]) + w * 0.5:
			continue
		var clear := true
		for b in data["blocks"]:
			var bp := vec(b["pos"])
			if Vector2(bp.x, bp.z).distance_to(p) < float(f["clearance_from_blocks"]) + w:
				clear = false
				break
		if not clear:
			continue
		var shade := rng.randf_range(0.42, 0.62)
		_add_block(Vector3(x, h * 0.5, z), Vector3(w, h, w), Color(shade, shade, shade + 0.03), "Pillar%d" % placed)
		placed += 1


func _build_rings() -> void:
	var prev := start_position()
	var rings: Array = data["rings"]
	for i in rings.size():
		var c := vec(rings[i]["pos"])
		var nxt: Vector3 = vec(rings[i + 1]["pos"]) if i + 1 < rings.size() else c + (c - prev)
		var n := ((c - prev).normalized() + (nxt - c).normalized()).normalized()
		ring_centers.append(c)
		ring_normals.append(n)
		var mesh := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = ring_radius - 0.5
		torus.outer_radius = ring_radius + 0.5
		mesh.mesh = torus
		mesh.name = "Ring%d" % i
		add_child(mesh)
		# TorusMesh lies in the XZ plane; point its axis (Y) along the travel normal.
		mesh.global_position = c
		mesh.global_basis = Basis(Quaternion(Vector3.UP, n))
		ring_nodes.append(mesh)
		prev = c
	_recolor()


func _recolor() -> void:
	for i in ring_nodes.size():
		if i < next_ring:
			ring_nodes[i].material_override = _mat_done
		elif i == next_ring:
			ring_nodes[i].material_override = _mat_next
		else:
			ring_nodes[i].material_override = _mat_later
