# PROTOTYPE - NOT FOR PRODUCTION
# Question: what does a flier need to see to orient in the air?
# Date: 2026-12-15
class_name FlightInstruments
extends Node3D
## Debug flight instruments for every version (Luna, 2026-12-14): what a basic
## aircraft shows its pilot. Lives in the rig's space like a cockpit (fixed to
## the body, which only yaws), never fixed to the head; only the small look
## reticle follows the head (Meta comfort guidance).
##
## Shown, from FlightController.debug_state() (fields a version lacks are skipped):
##   speed, altitude above ground, vertical speed, heading, thrust, air brake,
##   glide (left trigger), wing extension, bank and nose pitch;
##   an attitude indicator (the bird's bank and pitch: the view itself never rolls);
##   a world horizon ring at eye level;
##   nose line + bird symbol (cyan), look line (magenta), flight-path marker (green);
##   the forward guide: a ring at the neutral head direction marking the free-look
##   zone that does not steer (green when the look sits inside it).

const DIST := 2.0
const FAR := 8.0
const NOSE_COL := Color(0.2, 0.95, 1.0)
const LOOK_COL := Color(1.0, 0.35, 0.9)
const PATH_COL := Color(0.4, 1.0, 0.4)
const GUIDE_IN := Color(0.4, 1.0, 0.4, 0.9)
const GUIDE_OUT := Color(1.0, 0.7, 0.2, 0.9)
const TEXT_COL := Color(1, 1, 1, 0.92)

## Cockpit frame: placed at the neutral eye position, facing neutral forward.
var frame: Node3D
var guide_mesh := ImmediateMesh.new()
var lines_mesh := ImmediateMesh.new()
var adi_mesh := ImmediateMesh.new()
var reticle_mesh := ImmediateMesh.new()
var speed_label: Label3D
var alt_label: Label3D
var heading_label: Label3D
var panel_label: Label3D
var legend_label: Label3D
var neutral := Transform3D(Basis(), Vector3(0, 1.6, 0))
var _free_yaw := 10.0
var _free_pitch := 8.0


static func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.disable_fog = true
	m.render_priority = 10
	return m


static func _mesh_node(mesh: ImmediateMesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1000.0
	return mi


func _label(pos: Vector3, size: int, align: HorizontalAlignment) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.pixel_size = 0.0016
	l.font_size = size
	l.outline_size = 10
	l.no_depth_test = true
	l.fixed_size = false
	l.modulate = TEXT_COL
	l.horizontal_alignment = align
	l.render_priority = 11
	l.outline_render_priority = 10
	frame.add_child(l)
	return l


## Builds the nodes. camera gets the head-locked look reticle.
func build(camera: Node3D) -> void:
	name = "Instruments"
	frame = Node3D.new()
	frame.name = "Frame"
	add_child(frame)
	frame.add_child(_mesh_node(guide_mesh))
	var adi := _mesh_node(adi_mesh)
	adi.position = Vector3(-0.95, -0.6, -DIST)
	frame.add_child(adi)
	add_child(_mesh_node(lines_mesh))
	var ret := _mesh_node(reticle_mesh)
	ret.name = "LookReticle"
	camera.add_child(ret)
	_ring(reticle_mesh, Vector3(0, 0, -DIST), 0.025, 0.025, LOOK_COL, 20, true)

	speed_label = _label(Vector3(-0.72, 0.0, -DIST), 44, HORIZONTAL_ALIGNMENT_RIGHT)
	alt_label = _label(Vector3(0.72, 0.0, -DIST), 44, HORIZONTAL_ALIGNMENT_LEFT)
	heading_label = _label(Vector3(0, 0.45, -DIST), 44, HORIZONTAL_ALIGNMENT_CENTER)
	panel_label = _label(Vector3(0.12, -0.62, -DIST), 38, HORIZONTAL_ALIGNMENT_CENTER)
	legend_label = _label(Vector3(0, -0.9, -DIST), 28, HORIZONTAL_ALIGNMENT_CENTER)
	legend_label.modulate = Color(1, 1, 1, 0.75)
	legend_label.text = "cyan: bird's nose     magenta: your eyes     green: where you are moving\n" \
		+ "ring: forward (look inside it and the head does not steer)\n" \
		+ "left stick click: hide instruments     right stick click: set forward to where you look"


## Sets the cockpit frame from a head pose (rig space): position and yaw/pitch, never roll.
func set_neutral(head: Transform3D) -> void:
	var f := -head.basis.z
	var yaw := atan2(-f.x, -f.z)
	var pitch := asin(clampf(f.y, -1.0, 1.0))
	neutral = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), head.origin)
	frame.transform = neutral


static func _ring(m: ImmediateMesh, c: Vector3, rx: float, ry: float, col: Color, n: int, clear: bool) -> void:
	if clear:
		m.clear_surfaces()
	m.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	m.surface_set_color(col)
	for i in n + 1:
		var a := TAU * i / n
		m.surface_add_vertex(c + Vector3(cos(a) * rx, sin(a) * ry, 0))
	m.surface_end()


static func _seg(m: ImmediateMesh, pts: Array, col: Color) -> void:
	m.surface_begin(Mesh.PRIMITIVE_LINES)
	m.surface_set_color(col)
	for p in pts:
		m.surface_add_vertex(p)
	m.surface_end()


## Redraws everything. d = controller.debug_state(); head = camera transform
## (rig space); altitude = metres above the ground below; label_line = the
## version/rings/time line.
func refresh(d: Dictionary, head: Transform3D, altitude: float, heading: float) -> void:
	if not visible:
		return
	_free_yaw = float(d.get("free_look_yaw_deg", 10.0))
	_free_pitch = float(d.get("free_look_pitch_deg", 8.0))

	# Forward guide: ellipse of the free-look zone at the neutral direction.
	var gaze_local := neutral.basis.inverse() * (-head.basis.z)
	var gy := rad_to_deg(atan2(gaze_local.x, -gaze_local.z))
	var gp := rad_to_deg(asin(clampf(gaze_local.y, -1.0, 1.0)))
	var inside := pow(gy / _free_yaw, 2.0) + pow(gp / _free_pitch, 2.0) <= 1.0
	var col := GUIDE_IN if inside else GUIDE_OUT
	var rx := tan(deg_to_rad(_free_yaw)) * DIST
	var ry := tan(deg_to_rad(_free_pitch)) * DIST
	_ring(guide_mesh, Vector3(0, 0, -DIST), rx, ry, col, 48, true)
	_seg(guide_mesh, [Vector3(-0.06, 0, -DIST), Vector3(0.06, 0, -DIST), Vector3(0, -0.06, -DIST), Vector3(0, 0.06, -DIST)], col)

	# Readouts.
	var speed := float(d.get("speed", 0.0))
	speed_label.text = "SPEED\n%d m/s" % int(round(speed))
	alt_label.text = "ALT %d m\nV/S %+.1f m/s" % [int(round(altitude)), float(d.get("vertical_speed", 0.0))]
	heading_label.text = "HDG %03d" % int(round(fposmod(-rad_to_deg(heading), 360.0)))
	var row1 := PackedStringArray()
	for k in [["thrust", "THRUST"], ["brake", "AIR BRAKE"], ["glide", "GLIDE"], ["wing", "WINGS"]]:
		if d.has(k[0]):
			row1.append("%s %d%%" % [k[1], int(round(float(d[k[0]]) * 100.0))])
	var bank := float(d.get("bank_deg", 0.0))
	var nose := float(d.get("nose_pitch_deg", d.get("path_pitch_deg", 0.0)))
	var row2 := "BANK %d° %s     NOSE %+d°" % [int(round(absf(bank))), ("R" if bank > 0.5 else ("L" if bank < -0.5 else "")), int(round(nose))]
	if float(d.get("rest", 0.0)) > 0.5:
		row2 += "     HOVER (arms down)"
	panel_label.text = "   ".join(row1) + "\n" + row2

	# Attitude indicator: the bird's horizon, rolled by bank, shifted by nose pitch.
	adi_mesh.clear_surfaces()
	var r := 0.17
	_ring(adi_mesh, Vector3.ZERO, r, r, Color(1, 1, 1, 0.8), 40, false)
	var b := deg_to_rad(bank)
	var off := clampf(-nose / 90.0, -1.0, 1.0) * r
	# The world turns the other way: a right bank lifts the horizon's right end.
	var dir := Vector2(cos(b), sin(b))
	var nrm := Vector2(-dir.y, dir.x)
	var c := nrm * off
	var h1 := c + dir * r * 0.95
	var h2 := c - dir * r * 0.95
	_seg(adi_mesh, [Vector3(h1.x, h1.y, 0), Vector3(h2.x, h2.y, 0)], Color(0.55, 0.8, 1.0))
	var g1 := c + nrm * -0.03
	_seg(adi_mesh, [Vector3(c.x, c.y, 0), Vector3(g1.x, g1.y, 0)], Color(0.7, 0.5, 0.3))
	_seg(adi_mesh, [Vector3(-0.07, 0, 0), Vector3(-0.02, 0, 0), Vector3(0.02, 0, 0), Vector3(0.07, 0, 0),
		Vector3(-0.02, 0, 0), Vector3(0, -0.015, 0), Vector3(0, -0.015, 0), Vector3(0.02, 0, 0)], Color(1, 0.85, 0.2))

	# Lines in rig space (the rig faces the bird's heading).
	lines_mesh.clear_surfaces()
	var eye := head.origin
	var anchor := neutral.origin + Vector3(0, -0.45, -0.25)
	var att := Basis(Vector3.RIGHT, deg_to_rad(nose)) * Basis(Vector3.FORWARD, b)
	var nose_dir := att * Vector3.FORWARD
	var nose_pt := eye + nose_dir * FAR
	_seg(lines_mesh, [anchor, nose_pt], NOSE_COL)
	var wing := att * Vector3.RIGHT * 0.45
	var tail := att * Vector3.UP * 0.18
	_seg(lines_mesh, [nose_pt - wing, nose_pt + wing, nose_pt, nose_pt + tail], NOSE_COL)
	var look_pt := eye + (-head.basis.z) * FAR
	_seg(lines_mesh, [anchor + Vector3(0, -0.02, 0), look_pt], LOOK_COL)
	var vel: Vector3 = d.get("velocity", Vector3.ZERO)
	if vel.length() > 0.5:
		var vr := (Basis(Vector3.UP, heading).inverse() * vel).normalized()
		var p := eye + vr * FAR
		var right := vr.cross(Vector3.UP).normalized() if absf(vr.y) < 0.99 else Vector3.RIGHT
		var up := right.cross(vr).normalized()
		lines_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		lines_mesh.surface_set_color(PATH_COL)
		for i in 25:
			var a := TAU * i / 24.0
			lines_mesh.surface_add_vertex(p + (right * cos(a) + up * sin(a)) * 0.2)
		lines_mesh.surface_end()
		_seg(lines_mesh, [p + right * 0.2, p + right * 0.42, p - right * 0.2, p - right * 0.42, p + up * 0.2, p + up * 0.36], PATH_COL)
	# World horizon at eye level, all the way round.
	lines_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	lines_mesh.surface_set_color(Color(1, 1, 1, 0.55))
	for i in 97:
		var a := TAU * i / 96.0
		lines_mesh.surface_add_vertex(Vector3(eye.x + cos(a) * 400.0, eye.y, eye.z + sin(a) * 400.0))
	lines_mesh.surface_end()
