# PROTOTYPE - NOT FOR PRODUCTION
# Question: what does a flier need to see to orient in the air?
# Date: 2026-12-15
class_name FlightInstruments
extends Node3D
## Debug flight instruments for every version. What they show, and why, is
## listed in data/hud_catalogue.json (one entry per kind of information); this
## script turns FlightController.debug_state() plus the rig's world facts into
## values (derive()) and draws them.
##
## Lives in body space like a cockpit (the body only yaws), never fixed to the
## head; only the small look reticle follows the head (Meta comfort guidance).
## Groups: left = speed, right = height and energy, top = heading and goal,
## bottom = attitude, turn, lift and controls, centre = markers and warnings.

const CATALOGUE := "res://data/hud_catalogue.json"
const DIST := 2.0
const FAR := 8.0
const G := 9.8
const NOSE_COL := Color(0.2, 0.95, 1.0)
const LOOK_COL := Color(1.0, 0.35, 0.9)
const PATH_COL := Color(0.4, 1.0, 0.4)
const GUIDE_IN := Color(0.4, 1.0, 0.4, 0.9)
const GUIDE_OUT := Color(1.0, 0.7, 0.2, 0.9)
const ASK_COL := Color(1.0, 0.7, 0.2, 0.9)
const RING_COL := Color(1.0, 0.6, 0.15)
const WARN_COL := Color(1.0, 0.3, 0.25)
const DIM_COL := Color(1, 1, 1, 0.5)
const TEXT_COL := Color(1, 1, 1, 0.92)
## Seconds between text updates (text is slow to redraw on the headset).
const TEXT_EVERY := 0.1
## Seconds ahead shown by the predicted path.
const PREDICT_S := 2.0
## Centres of the three attitude dials.
const ROLL_DIAL := Vector3(-0.86, -0.64, -2.0)
const PITCH_DIAL := Vector3(-1.26, -0.64, -2.0)
const YAW_DIAL := Vector3(-1.26, -0.2, -2.0)
const DIAL_R := 0.17
## The three arm-width bars: left end, length, and height of each.
const ARM_X := -0.78
const ARM_LEN := 0.45
const ARM_Y := {"wing_control": -1.12, "drag": -1.19, "thrust_room": -1.26}
const WING_COL := Color(1.0, 0.8, 0.3, 0.95)
const HEAD_COL := Color(1.0, 0.35, 0.9, 0.95)
## Full length of the drag bar, m/s lost per second.
const DRAG_FULL := 16.0

## Cockpit frame: placed at the neutral eye position, facing neutral forward.
var frame: Node3D
var guide_mesh := ImmediateMesh.new()
var lines_mesh := ImmediateMesh.new()
var adi_mesh := ImmediateMesh.new()
var bars_mesh := ImmediateMesh.new()
var reticle_mesh := ImmediateMesh.new()
var speed_label: Label3D
var alt_label: Label3D
var heading_label: Label3D
var turn_label: Label3D
var panel_label: Label3D
var legend_label: Label3D
var warn_label: Label3D
var mode_label: Label3D
var version_label: Label3D
var dial_label: Label3D
var view_label: Label3D
var arms_label: Label3D
## Roll and pitch of the view (body space, radians): the cockpit tilts with the bird.
var view_roll := 0.0
var view_pitch := 0.0
## Catalogue labels by id.
var words: Dictionary = {}
var dial_captions: Array[Label3D] = []
## Last values by catalogue id (also what QA checks).
var live: Dictionary = {}
var neutral := Transform3D(Basis(), Vector3(0, 1.6, 0))
var _text_wait := 0.0
var _speed_s := 0.0
var _climb_s := 0.0
var _speed_trend := 0.0
var _climb_trend := 0.0


static func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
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


func _label(pos: Vector3, size: int, align: HorizontalAlignment, col: Color = TEXT_COL) -> Label3D:
	var l := Label3D.new()
	l.position = pos
	l.pixel_size = 0.0016
	l.font_size = size
	l.outline_size = 10
	l.no_depth_test = true
	l.modulate = col
	l.horizontal_alignment = align
	l.render_priority = 11
	l.outline_render_priority = 10
	frame.add_child(l)
	return l


## Builds the nodes. camera gets the head-locked look reticle.
func build(camera: Node3D) -> void:
	name = "Instruments"
	for e in Tuning.read(CATALOGUE)["entries"]:
		words[e["id"]] = e["label"]
	frame = Node3D.new()
	frame.name = "Frame"
	add_child(frame)
	frame.add_child(_mesh_node(guide_mesh))
	frame.add_child(_mesh_node(bars_mesh))
	var adi := _mesh_node(adi_mesh)
	adi.position = ROLL_DIAL
	frame.add_child(adi)
	add_child(_mesh_node(lines_mesh))
	var ret := _mesh_node(reticle_mesh)
	ret.name = "LookReticle"
	camera.add_child(ret)
	_ring(reticle_mesh, Vector3(0, 0, -DIST), 0.025, 0.025, LOOK_COL, 20, true)

	var mid := HORIZONTAL_ALIGNMENT_CENTER
	speed_label = _label(Vector3(-0.86, 0.0, -DIST), 42, mid)
	alt_label = _label(Vector3(0.9, 0.0, -DIST), 42, mid)
	heading_label = _label(Vector3(0, 0.52, -DIST), 42, mid)
	warn_label = _label(Vector3(0, -0.24, -DIST), 54, mid, WARN_COL)
	mode_label = _label(Vector3(0, 0.35, -DIST), 32, mid)
	panel_label = _label(Vector3(0.0, -0.64, -DIST), 34, mid)
	turn_label = _label(Vector3(0.86, -0.64, -DIST), 34, mid)
	legend_label = _label(Vector3(0, -0.95, -DIST), 26, mid, Color(1, 1, 1, 0.7))
	legend_label.text = "cyan: bird's nose    magenta: your eyes    green: where you are going, and the next 2 seconds    orange: next ring, and what you ask for\n" \
		+ "centre ring: forward (inside it your head does not steer)    left stick click: hide    right stick click: front = where I face"
	version_label = _label(Vector3(0, 0.84, -DIST), 36, mid, Color(1.0, 0.92, 0.6))
	dial_label = _label(Vector3(0, 0.77, -DIST), 32, mid, Color(1.0, 0.8, 0.5))
	view_label = _label(Vector3(0, 0.91, -DIST), 28, mid, Color(1.0, 0.8, 0.5))
	arms_label = _label(Vector3(ARM_X - 0.03, -1.19, -DIST), 26, HORIZONTAL_ALIGNMENT_RIGHT)
	arms_label.line_spacing = 5.0
	for cap in [["ROLL", ROLL_DIAL], ["PITCH", PITCH_DIAL], ["YAW", YAW_DIAL]]:
		var l := _label((cap[1] as Vector3) + Vector3(0, -0.215, 0), 24, mid, Color(1, 1, 1, 0.7))
		l.text = cap[0]
		dial_captions.append(l)


## Sets the cockpit frame from a head pose (body space): position and yaw/pitch, never roll.
func set_neutral(head: Transform3D) -> void:
	var f := -head.basis.z
	var yaw := atan2(-f.x, -f.z)
	var pitch := asin(clampf(f.y, -1.0, 1.0))
	neutral = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), head.origin)
	frame.transform = neutral


## The cockpit's axes: neutral view, tilted with the view.
func cockpit() -> Basis:
	return Basis(Vector3.RIGHT, view_pitch) * Basis(Vector3.FORWARD, view_roll) * neutral.basis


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


## Filled upright bar between two heights.
static func _bar(m: ImmediateMesh, x: float, w: float, y0: float, y1: float, z: float, col: Color) -> void:
	if absf(y1 - y0) < 1e-4:
		return
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	m.surface_set_color(col)
	for p in [Vector3(x, y0, z), Vector3(x + w, y0, z), Vector3(x, y1, z), Vector3(x + w, y1, z)]:
		m.surface_add_vertex(p)
	m.surface_end()


## Values by catalogue id from a version's debug state and the rig's world facts.
## world: altitude (m), heading (rad), dt, head (body space), ring (body-space
## position or null), rings, ring_count, time, impact_s (INF = clear), perched,
## version (text). Ids whose value a version cannot give are left out.
func derive(d: Dictionary, world: Dictionary) -> Dictionary:
	var o := {}
	var speed := float(d.get("speed", 0.0))
	var climb := float(d.get("vertical_speed", 0.0))
	var dt := float(world.get("dt", 0.0))
	if dt > 0.0:
		# Trends: change per second, smoothed over about half a second.
		var k := 1.0 - exp(-dt / 0.5)
		_speed_trend = lerpf(_speed_trend, (speed - _speed_s) / 0.5, k)
		_climb_trend = lerpf(_climb_trend, (climb - _climb_s) / 0.5, k)
		_speed_s = lerpf(_speed_s, speed, k)
		_climb_s = lerpf(_climb_s, climb, k)
	o["horizon"] = 0.0
	for pair in [["bank", "bank_deg"], ["nose", "nose_pitch_deg"], ["thrust", "thrust"], ["brake", "brake"], ["wings", "wing"], ["g_load", "g_load"], ["slip", "slip_deg"], ["arms_live", "arm_authority"]]:
		if d.has(pair[1]):
			o[pair[0]] = float(d[pair[1]])
	if not o.has("nose"):
		o["nose"] = float(d.get("path_pitch_deg", 0.0))
	o["attitude"] = [float(o.get("bank", 0.0)), float(o["nose"])]
	o["nose_line"] = o["nose"]
	var head: Transform3D = world["head"]
	o["look_line"] = -head.basis.z
	var gaze: Vector3 = cockpit().inverse() * (-head.basis.z)
	o["forward_guide"] = [rad_to_deg(atan2(gaze.x, -gaze.z)), rad_to_deg(asin(clampf(gaze.y, -1.0, 1.0)))]
	o["heading"] = fposmod(-rad_to_deg(float(world["heading"])), 360.0)
	o["altitude"] = float(world["altitude"])
	o["speed"] = speed
	o["speed_trend"] = _speed_trend
	o["vertical_speed"] = climb
	o["vertical_trend"] = _climb_trend
	o["total_energy"] = float(world["altitude"]) + speed * speed / (2.0 * G)
	var vel: Vector3 = d.get("velocity", Vector3.ZERO)
	var flat := Vector2(vel.x, vel.z).length()
	o["glide_ratio"] = flat / -climb if climb < -0.2 else INF
	if d.has("stall_speed"):
		var stall := float(d["stall_speed"])
		o["speed_scale"] = [stall, float(d["max_speed"])]
		o["stall_margin"] = speed / stall - 1.0
		o["lift"] = [float(d["lift_available"]), float(d["lift_needed"])]
		o["stall_warning"] = bool(d.get("needs_airspeed", false)) and not world["perched"] \
			and float(d.get("rest", 0.0)) < 0.5 and float(o["thrust"]) < 0.1 and float(o["stall_margin"]) < 0.1
		o["overspeed_warning"] = speed > 0.9 * float(d["max_speed"])
	var turn := float(d.get("path_turn_deg", d.get("yaw_rate_deg", 0.0)))
	o["turn_rate"] = turn
	o["turn_radius"] = speed / deg_to_rad(absf(turn)) if absf(turn) > 0.5 and speed > 0.5 else INF
	o["flight_path"] = vel
	o["relative_wind"] = -vel
	o["predicted_path"] = predict(vel, turn, float(world["heading"]))
	if world.get("ring") != null:
		var to: Vector3 = (world["ring"] as Vector3) - head.origin
		o["next_ring"] = [to.length(), to.y, to]
	o["progress"] = [int(world.get("rings", 0)), int(world.get("ring_count", 0)), float(world.get("time", 0.0))]
	if d.has("bank_target_deg"):
		o["command_echo"] = [float(d["bank_target_deg"]), float(d["pitch_target_deg"])]
	if d.get("tilt_used", false):
		o["wing_tilt"] = [float(d["tilt_l_deg"]), float(d["tilt_r_deg"])]
		o["wing_pitch"] = float(d["wing_pitch_deg"])
	o["impact_warning"] = float(world.get("impact_s", INF))
	var mode := "FLYING"
	if world["perched"]:
		mode = "PERCHED"
	elif o.get("stall_warning", false):
		mode = "STALLED"
	elif float(d.get("rest", 0.0)) > 0.5:
		mode = "HOVER (arms down)" if speed < 1.0 else "STOPPING (arms down)"
	elif speed < 1.0:
		mode = "HOVER"
	o["mode"] = mode
	if d.has("turn_asked_deg"):
		o["pitch_dial"] = [float(o["nose"]), float(d["pitch_target_deg"]), rad_to_deg(asin(clampf(climb / speed, -1.0, 1.0))) if speed > 1.0 else 0.0]
		o["yaw_dial"] = [float(o["slip"]) if speed > 1.0 else 0.0, turn, float(d["turn_asked_deg"])]
	if d.has("wing_control"):
		o["wing_control"] = [float(d["wing_control"]), float(d["wing_control_max"]), float(d["head_control"])]
		if d["width_drags"]:
			o["drag"] = [float(d["drag_now"]), float(d["drag_width"])]
		if d["width_thrusts"]:
			o["thrust_room"] = [float(d["thrust_used"]), float(d["thrust_ready"]), float(d["thrust_top"])]
		o["who_asks"] = d["asked_split"]
	if world.get("view_pitch_line", "") != "":
		o["view_pitch"] = world["view_pitch_line"]
	if world.get("dial", "") != "":
		o["dial"] = world["dial"]
	o["version"] = str(world.get("version", ""))
	return o


## Offsets from the eye, body space, over the next PREDICT_S seconds if the
## present turn and climb go on.
static func predict(vel: Vector3, turn_deg: float, heading: float) -> Array:
	var pts: Array = []
	var v := Basis(Vector3.UP, heading).inverse() * vel
	var p := Vector3.ZERO
	var step := PREDICT_S / 16.0
	for i in 17:
		pts.append(p)
		p += v * step
		v = v.rotated(Vector3.UP, -deg_to_rad(turn_deg) * step)
	return pts


static func _num(v: float, unit: String, limit: float = 999.0) -> String:
	return "-" if absf(v) > limit else "%d%s" % [int(round(v)), unit]


func _write_text() -> void:
	var l := live
	var w := words
	version_label.text = l["version"]
	dial_label.text = l.get("dial", "")
	view_label.text = l.get("view_pitch", "")
	var arms := PackedStringArray()
	for id in ARM_Y:
		if l.has(id):
			arms.append(w[id])
	arms_label.text = "\n".join(arms)
	var trend: float = l["speed_trend"]
	speed_label.text = "%s\n%d m/s %s" % [w["speed"], int(round(l["speed"])), "▲" if trend > 0.7 else ("▼" if trend < -0.7 else " ")]
	var vt: float = l["vertical_trend"]
	alt_label.text = "%s %d m\n%s %+.1f %s\n%s %d m\n%s %s" % [w["altitude"], int(round(l["altitude"])), w["vertical_speed"], l["vertical_speed"],
		"▲" if vt > 0.4 else ("▼" if vt < -0.4 else " "), w["total_energy"], int(round(l["total_energy"])), w["glide_ratio"], _num(l["glide_ratio"], " : 1", 99.0)]
	var top := "%s %03d" % [w["heading"], int(round(l["heading"])) % 360]
	if l.has("next_ring"):
		var r: Array = l["next_ring"]
		top += "\n%s %d of %d:  %d m,  %d m %s" % [w["next_ring"], l["progress"][0] + 1, l["progress"][1], int(round(r[0])), int(round(absf(r[1]))), "up" if r[1] > 0.0 else "down"]
	heading_label.text = top
	mode_label.text = l["mode"]

	var rows := PackedStringArray()
	var row := PackedStringArray()
	for id in ["thrust", "brake", "wings"]:
		if l.has(id):
			row.append("%s %d%%" % [w[id], int(round(float(l[id]) * 100.0))])
	rows.append("   ".join(row))
	var bank := float(l.get("bank", 0.0))
	var side := func(b: float) -> String: return "R" if b > 0.5 else ("L" if b < -0.5 else "")
	var echo: Array = l.get("command_echo", [])
	if l.has("bank"):
		rows.append("%s %d° %s%s" % [w["bank"], int(round(absf(bank))), side.call(bank),
			"  (%s %d° %s)" % [w["command_echo"], int(round(absf(echo[0]))), side.call(echo[0])] if echo.size() > 0 else ""])
	rows.append("%s %+d°%s" % [w["nose"], int(round(l["nose"])), "  (%s %+d°)" % [w["command_echo"], int(round(echo[1]))] if echo.size() > 0 else ""])
	if l.has("wing_tilt"):
		rows.append("%s L %+d°  R %+d°" % [w["wing_tilt"], int(round(l["wing_tilt"][0])), int(round(l["wing_tilt"][1]))])
	if l.has("arms_live"):
		rows.append("%s %s" % [w["arms_live"], "STEERING" if l["arms_live"] > 0.5 else "RESTING (not steering)"])
	panel_label.text = "\n".join(rows)

	rows = PackedStringArray()
	rows.append("%s %d°/s %s" % [w["turn_rate"], int(round(absf(l["turn_rate"]))), side.call(l["turn_rate"])])
	rows.append("%s %s" % [w["turn_radius"], _num(l["turn_radius"], " m")])
	if l.has("slip"):
		rows.append("%s %d°" % [w["slip"], int(round(absf(l["slip"])))])
	if l.has("g_load"):
		rows.append("%s %.1f g" % [w["g_load"], l["g_load"]])
	if l.has("lift"):
		rows.append("%s %s" % [w["lift"], "enough" if l["lift"][0] >= l["lift"][1] else "%d%%" % int(round(100.0 * l["lift"][0] / l["lift"][1]))])
	turn_label.text = "\n".join(rows)

	var warn := ""
	if l["impact_warning"] < 2.5 and not l["mode"] == "PERCHED":
		warn = "%s  %.1f s" % [w["impact_warning"], l["impact_warning"]]
	elif l.get("stall_warning", false):
		warn = w["stall_warning"]
	elif l.get("overspeed_warning", false):
		warn = w["overspeed_warning"]
	warn_label.text = warn


## Redraws everything; see derive() for d and world.
func refresh(d: Dictionary, world: Dictionary) -> void:
	view_roll = float(world.get("view_roll", 0.0))
	view_pitch = float(world.get("view_pitch", 0.0))
	frame.transform = Transform3D(cockpit(), neutral.origin)
	live = derive(d, world)
	var perched: bool = world["perched"]
	# The perch shows the version list and controls card instead of the panels.
	for l in dial_captions:
		l.visible = not perched
	for l in [speed_label, alt_label, panel_label, turn_label, warn_label, legend_label, mode_label, arms_label]:
		l.visible = not perched
	adi_mesh.clear_surfaces()
	bars_mesh.clear_surfaces()
	_text_wait -= float(world.get("dt", 0.0))
	if _text_wait <= 0.0:
		_text_wait = TEXT_EVERY
		_write_text()
	_draw_guide(d, world["head"])
	if not perched:
		_draw_bars()
		_draw_arm_bars()
		_draw_attitude()
	_draw_world_lines(world["head"], float(world["heading"]), perched)


## Forward guide: ellipse of the free-look zone at the neutral direction, with
## an arrow on its rim towards the next ring when that is out of view.
func _draw_guide(d: Dictionary, _head: Transform3D) -> void:
	var fy := float(d.get("free_look_yaw_deg", 10.0))
	var fp := float(d.get("free_look_pitch_deg", 8.0))
	var g: Array = live["forward_guide"]
	var inside := pow(g[0] / fy, 2.0) + pow(g[1] / fp, 2.0) <= 1.0
	var col := GUIDE_IN if inside else GUIDE_OUT
	_ring(guide_mesh, Vector3(0, 0, -DIST), tan(deg_to_rad(fy)) * DIST, tan(deg_to_rad(fp)) * DIST, col, 48, true)
	_seg(guide_mesh, [Vector3(-0.06, 0, -DIST), Vector3(0.06, 0, -DIST), Vector3(0, -0.06, -DIST), Vector3(0, 0.06, -DIST)], col)
	if live.has("next_ring"):
		var to: Vector3 = cockpit().inverse() * (live["next_ring"][2] as Vector3)
		var off := rad_to_deg(acos(clampf(-to.normalized().z, -1.0, 1.0)))
		if off > 20.0:
			var dir := Vector3(to.x, to.y, 0)
			dir = dir.normalized() if dir.length() > 0.01 else Vector3.RIGHT
			var c := Vector3(0, 0, -DIST) + dir * 0.44
			var s := Vector3(-dir.y, dir.x, 0)
			_seg(guide_mesh, [c - s * 0.05, c + dir * 0.09, c + s * 0.05, c + dir * 0.09, c - s * 0.05, c + s * 0.05], RING_COL)


## Speed scale (left), variometer and energy (right), lift (bottom right).
func _draw_bars() -> void:
	var z := -DIST
	var lo := -0.28
	var hi := 0.28
	# Speed: 0 to top speed on a square-root scale, so slow flight is readable.
	if live.has("speed_scale"):
		var stall: float = live["speed_scale"][0]
		var top: float = live["speed_scale"][1]
		var y := func(s: float) -> float: return lerpf(lo, hi, sqrt(clampf(s / top, 0.0, 1.0)))
		var x := -0.64
		_seg(bars_mesh, [Vector3(x, lo, z), Vector3(x, hi, z), Vector3(x - 0.03, hi * 1.0, z), Vector3(x + 0.03, hi, z)], DIM_COL)
		_bar(bars_mesh, x - 0.012, 0.024, lo, y.call(live["speed"]), z, Color(0.5, 0.85, 1.0, 0.8) if live["stall_margin"] > 0.1 else Color(1.0, 0.6, 0.2, 0.9))
		_seg(bars_mesh, [Vector3(x - 0.04, y.call(stall), z), Vector3(x + 0.04, y.call(stall), z)], WARN_COL)
		_seg(bars_mesh, [Vector3(x - 0.04, y.call(top * 0.9), z), Vector3(x + 0.04, y.call(top * 0.9), z)], WARN_COL)
	# Climb or sink: up from the middle is climbing (square-root scale, 20 m/s = full).
	var xv := 0.60
	var v: float = live["vertical_speed"]
	_seg(bars_mesh, [Vector3(xv, lo, z), Vector3(xv, hi, z), Vector3(xv - 0.04, 0, z), Vector3(xv + 0.04, 0, z)], DIM_COL)
	_bar(bars_mesh, xv - 0.012, 0.024, 0.0, signf(v) * hi * sqrt(clampf(absf(v) / 20.0, 0.0, 1.0)), z, PATH_COL if v > 0.0 else Color(1.0, 0.75, 0.3, 0.9))
	# Total energy: height part below, speed part on top.
	var xe := 0.53
	var alt: float = clampf(live["altitude"], 0.0, 400.0)
	var ya := lerpf(lo, hi, alt / 400.0)
	var yt := lerpf(lo, hi, clampf(live["total_energy"], 0.0, 400.0) / 400.0)
	_seg(bars_mesh, [Vector3(xe, lo, z), Vector3(xe, hi, z)], DIM_COL)
	_bar(bars_mesh, xe - 0.012, 0.024, lo, ya, z, Color(0.7, 0.7, 0.85, 0.7))
	_bar(bars_mesh, xe - 0.012, 0.024, ya, yt, z, Color(0.5, 0.85, 1.0, 0.9))
	# Lift available against needed (the mark).
	if live.has("lift"):
		var xl := 0.60
		var top_l := 3.0
		var y0 := -0.84
		var y1 := -0.46
		_seg(bars_mesh, [Vector3(xl, y0, z), Vector3(xl, y1, z)], DIM_COL)
		var have: float = clampf(live["lift"][0] / top_l, 0.0, 1.0)
		_bar(bars_mesh, xl - 0.012, 0.024, y0, lerpf(y0, y1, have), z, PATH_COL if live["lift"][0] >= live["lift"][1] else Color(1.0, 0.6, 0.2, 0.9))
		var yn := lerpf(y0, y1, clampf(live["lift"][1] / top_l, 0.0, 1.0))
		_seg(bars_mesh, [Vector3(xl - 0.04, yn, z), Vector3(xl + 0.04, yn, z)], Color.WHITE)


## What the arm width does right now, as bars growing to the right.
## Wing control: how strongly the wings steer; magenta mark = the head's
## constant share. Drag: all air resistance, the yellow end = from the arms.
## Thrust: the mark = what a full pull would give with these arms, filled = in use.
func _draw_arm_bars() -> void:
	var z := -DIST
	var span := func(id: String, from: float, to: float, col: Color) -> void:
		var y: float = ARM_Y[id]
		var a := ARM_X + ARM_LEN * clampf(from, 0.0, 1.0)
		_bar(bars_mesh, a, ARM_LEN * (clampf(to, 0.0, 1.0) - clampf(from, 0.0, 1.0)), y - 0.016, y + 0.016, z, col)
	var mark := func(id: String, at: float, col: Color) -> void:
		var x := ARM_X + ARM_LEN * clampf(at, 0.0, 1.0)
		_seg(bars_mesh, [Vector3(x, ARM_Y[id] - 0.028, z), Vector3(x, ARM_Y[id] + 0.028, z)], col)
	for id in ARM_Y:
		if live.has(id):
			_seg(bars_mesh, [Vector3(ARM_X, ARM_Y[id], z), Vector3(ARM_X + ARM_LEN, ARM_Y[id], z)], DIM_COL)
	if live.has("wing_control"):
		# The bar is twice v5-D's control long, the most any dial step gives.
		var v: Array = live["wing_control"]
		span.call("wing_control", 0.0, v[0] / 2.0, WING_COL)
		mark.call("wing_control", v[1] / 2.0, Color.WHITE)
		mark.call("wing_control", v[2] / 2.0, HEAD_COL)
	if live.has("drag"):
		var v: Array = live["drag"]
		span.call("drag", 0.0, (v[0] - v[1]) / DRAG_FULL, Color(0.7, 0.7, 0.85, 0.8))
		span.call("drag", (v[0] - v[1]) / DRAG_FULL, v[0] / DRAG_FULL, WING_COL)
	if live.has("thrust_room"):
		var v: Array = live["thrust_room"]
		span.call("thrust_room", 0.0, v[0] / v[2], PATH_COL)
		mark.call("thrust_room", v[1] / v[2], Color.WHITE)


## Who steers: two short ticks inside each dial, yellow = what the wings ask
## for, magenta = what the head asks for.
func _draw_who_asks(a: Dictionary) -> void:
	var tick := func(c: Vector3, dir: Vector2, r0: float, col: Color) -> void:
		var d := Vector3(dir.x, dir.y, 0)
		_seg(adi_mesh, [c + d * r0 * DIAL_R, c + d * (r0 + 0.16) * DIAL_R], col)
	for i in 2:
		var col: Color = [WING_COL, HEAD_COL][i]
		var r0: float = [0.42, 0.24][i]
		var bank := deg_to_rad(clampf(float(a["bank"][i]), -90.0, 90.0))
		# Roll: from the top, the way the bird's back would lean.
		tick.call(Vector3.ZERO, Vector2(sin(bank), cos(bank)), r0, col)
		var nose := deg_to_rad(clampf(float(a["nose"][i]), -90.0, 90.0))
		tick.call(PITCH_DIAL - ROLL_DIAL, Vector2(cos(nose), sin(nose)), r0, col)
		var turn := deg_to_rad(clampf(float(a["turn"][i]) * 1.8, -120.0, 120.0))
		tick.call(YAW_DIAL - ROLL_DIAL, Vector2(sin(turn), cos(turn)), r0, col)


## Attitude dial: the bird's horizon rolled by bank and shifted by nose pitch;
## orange = what the arms and head ask for; below it the slip string.
func _draw_attitude() -> void:
	var r := 0.17
	_ring(adi_mesh, Vector3.ZERO, r, r, Color(1, 1, 1, 0.8), 40, false)
	var bank: float = live["attitude"][0]
	var nose: float = live["attitude"][1]
	_dial_horizon(bank, nose, r * 0.95, Color(0.55, 0.8, 1.0), true)
	if live.has("pitch_dial"):
		_draw_pitch_dial(live["pitch_dial"])
		_draw_yaw_dial(live["yaw_dial"])
	if live.has("who_asks"):
		_draw_who_asks(live["who_asks"])
	if live.has("command_echo"):
		_dial_horizon(live["command_echo"][0], live["command_echo"][1], r * 0.6, ASK_COL, false)
	_seg(adi_mesh, [Vector3(-0.07, 0, 0), Vector3(-0.02, 0, 0), Vector3(0.02, 0, 0), Vector3(0.07, 0, 0),
		Vector3(-0.02, 0, 0), Vector3(0, -0.015, 0), Vector3(0, -0.015, 0), Vector3(0.02, 0, 0)], Color(1, 0.85, 0.2))
	if live.has("wing_tilt"):
		# Each wing from its tip: level = resting angle, front edge (inner end) up = tilted back.
		for side in [0, 1]:
			var c := Vector3(-0.235 if side == 0 else 0.235, 0, 0)
			var t := deg_to_rad(clampf(live["wing_tilt"][side], -70.0, 70.0))
			var front := Vector3(cos(t) * (1.0 if side == 0 else -1.0), sin(t), 0) * 0.05
			_seg(adi_mesh, [c - Vector3(0.05, 0, 0), c + Vector3(0.05, 0, 0)], DIM_COL)
			_seg(adi_mesh, [c - front, c + front], ASK_COL)
	if live.has("slip"):
		# A string tied at the top, blown away from the side the bird slides to.
		var top := Vector3(0, 0.30, 0)
		var a := deg_to_rad(clampf(live["slip"] * 3.0, -60.0, 60.0))
		_seg(adi_mesh, [top, top + Vector3(sin(a), -cos(a), 0) * 0.1], Color(1.0, 0.5, 0.5) if absf(live["slip"]) > 10.0 else Color.WHITE)
		_seg(adi_mesh, [top + Vector3(0, -0.11, 0), top + Vector3(0, -0.125, 0)], DIM_COL)


## Side view, the bird facing right: cyan = nose, orange = nose asked for,
## green = where the path really climbs or sinks, against a level horizon.
func _draw_pitch_dial(v: Array) -> void:
	var c := PITCH_DIAL - ROLL_DIAL
	_ring(adi_mesh, c, DIAL_R, DIAL_R, Color(1, 1, 1, 0.8), 40, false)
	_seg(adi_mesh, [c + Vector3(-DIAL_R, 0, 0), c + Vector3(DIAL_R, 0, 0)], DIM_COL)
	var at := func(deg: float, r: float) -> Vector3: return c + Vector3(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)), 0) * r
	_seg(adi_mesh, [at.call(v[1], 0.6 * DIAL_R), at.call(v[1], DIAL_R)], ASK_COL)
	_seg(adi_mesh, [at.call(v[2], 0.8 * DIAL_R), at.call(v[2], 1.25 * DIAL_R)], PATH_COL)
	var nose: Vector3 = at.call(v[0], 0.9 * DIAL_R)
	var tail: Vector3 = at.call(v[0] + 180.0, 0.5 * DIAL_R)
	var fin: Vector3 = tail + (nose - tail).normalized().rotated(Vector3.BACK, PI * 0.6) * 0.04
	_seg(adi_mesh, [tail, nose, tail, fin], NOSE_COL)


## Top view, the nose always up: green = the way the bird really travels (its
## slip, three times enlarged); on the rim cyan = turn rate, orange = turn
## asked for (a quarter of the rim = 50 degrees a second).
func _draw_yaw_dial(v: Array) -> void:
	var c := YAW_DIAL - ROLL_DIAL
	_ring(adi_mesh, c, DIAL_R, DIAL_R, Color(1, 1, 1, 0.8), 40, false)
	# + = clockwise from straight up.
	var at := func(deg: float, r: float) -> Vector3: return c + Vector3(sin(deg_to_rad(deg)), cos(deg_to_rad(deg)), 0) * r
	_seg(adi_mesh, [at.call(0.0, 0.9 * DIAL_R), at.call(0.0, 1.1 * DIAL_R)], DIM_COL)
	var travel := clampf(-float(v[0]) * 3.0, -80.0, 80.0)
	_seg(adi_mesh, [at.call(travel, 0.1 * DIAL_R), at.call(travel, 0.85 * DIAL_R)], PATH_COL)
	_seg(adi_mesh, [at.call(180.0, 0.45 * DIAL_R), at.call(0.0, 0.6 * DIAL_R), c + Vector3(-0.07, 0, 0), c + Vector3(0.07, 0, 0)], NOSE_COL)
	_seg(adi_mesh, [at.call(v[2] * 1.8, 0.75 * DIAL_R), at.call(v[2] * 1.8, DIAL_R)], ASK_COL)
	_seg(adi_mesh, [at.call(v[1] * 1.8, DIAL_R), at.call(v[1] * 1.8, 1.25 * DIAL_R)], NOSE_COL)


func _dial_horizon(bank: float, nose: float, half: float, col: Color, ground_tick: bool) -> void:
	var b := deg_to_rad(bank)
	# The world turns the other way: a right bank lifts the horizon's right end.
	var dir := Vector2(cos(b), sin(b))
	var nrm := Vector2(-dir.y, dir.x)
	var c := nrm * clampf(-nose / 90.0, -1.0, 1.0) * 0.17
	var h1 := c + dir * half
	var h2 := c - dir * half
	_seg(adi_mesh, [Vector3(h1.x, h1.y, 0), Vector3(h2.x, h2.y, 0)], col)
	if ground_tick:
		var g1 := c + nrm * -0.03
		_seg(adi_mesh, [Vector3(c.x, c.y, 0), Vector3(g1.x, g1.y, 0)], Color(0.7, 0.5, 0.3))


## Markers that point into the world: nose, look, path, wind, prediction, ring, horizon.
func _draw_world_lines(head: Transform3D, heading: float, perched: bool) -> void:
	lines_mesh.clear_surfaces()
	var eye := head.origin
	var anchor := neutral.origin + Vector3(0, -0.45, -0.25)
	var att := Basis(Vector3.RIGHT, deg_to_rad(live["attitude"][1])) * Basis(Vector3.FORWARD, deg_to_rad(live["attitude"][0]))
	var nose_pt := eye + att * Vector3.FORWARD * FAR
	_seg(lines_mesh, [anchor, nose_pt], NOSE_COL)
	var wing := att * Vector3.RIGHT * 0.45
	var tail := att * Vector3.UP * 0.18
	_seg(lines_mesh, [nose_pt - wing, nose_pt + wing, nose_pt, nose_pt + tail], NOSE_COL)
	_seg(lines_mesh, [anchor + Vector3(0, -0.02, 0), eye + (live["look_line"] as Vector3) * FAR], LOOK_COL)
	var vel: Vector3 = live["flight_path"]
	if vel.length() > 0.5 and not perched:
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
		# Relative wind: six short still strokes round the path marker, longer = faster air.
		var streaks: Array = []
		var reach := 0.15 + 0.5 * clampf(vel.length() / 60.0, 0.0, 1.0)
		for i in 6:
			var a := TAU * (i + 0.5) / 6.0
			var q := right * cos(a) + up * sin(a)
			streaks.append(p + q * 0.65)
			streaks.append(p + q * (0.65 + reach))
		_seg(lines_mesh, streaks, Color(0.8, 0.95, 1.0, 0.45))
		# Where the bird will be, dropped a little below the eyes so it reads as a track.
		lines_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		var pts: Array = live["predicted_path"]
		for i in range(1, pts.size()):
			lines_mesh.surface_set_color(Color(PATH_COL, 0.9 - 0.6 * i / pts.size()))
			lines_mesh.surface_add_vertex(eye + Vector3(0, -0.8, 0) + (pts[i] as Vector3))
		lines_mesh.surface_end()
	if live.has("next_ring"):
		# Diamond on the next ring, always the same size to the eye.
		var to: Vector3 = (live["next_ring"][2] as Vector3).normalized()
		var rr := to.cross(Vector3.UP).normalized() if absf(to.y) < 0.99 else Vector3.RIGHT
		var ru := rr.cross(to)
		var c := eye + to * FAR
		_seg(lines_mesh, [c + ru * 0.22, c + rr * 0.22, c + rr * 0.22, c - ru * 0.22, c - ru * 0.22, c - rr * 0.22, c - rr * 0.22, c + ru * 0.22], RING_COL)
	# World horizon at eye level, all the way round.
	lines_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	lines_mesh.surface_set_color(Color(1, 1, 1, 0.55))
	for i in 97:
		var a := TAU * i / 96.0
		lines_mesh.surface_add_vertex(Vector3(eye.x + cos(a) * 400.0, eye.y, eye.z + sin(a) * 400.0))
	lines_mesh.surface_end()
