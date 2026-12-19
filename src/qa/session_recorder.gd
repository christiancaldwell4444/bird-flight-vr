# PROTOTYPE - NOT FOR PRODUCTION
# Question: what did the player's body actually do while flying?
# Date: 2026-12-15
class_name SessionRecorder
extends RefCounted
## Writes a compact per-tick log of every play session (headset or desktop) to
## user://sessions/session_<date>_<time>.csv: raw head and hand poses, triggers,
## the version's interpreted controls and the bird's state. tools/pull-sessions.ps1
## collects them (PC and Quest) and tools/session-scan.ps1 reads them.
## The files are the player's motion data: they stay on the machine (sessions/
## is gitignored) and are never committed.

const DIR := "user://sessions"
## Log every n-th physics tick (72 Hz / 3 = 24 rows per second).
const EVERY := 3
const POSE_KEYS := ["head", "left", "right"]
const CTL_KEYS := ["arm_deg", "arm_trim_deg", "head_pitch_deg", "head_yaw_deg", "bank_target_deg",
	"pitch_target_deg", "rudder_deg_s", "wing", "rest", "thrust", "brake", "glide", "bank_deg", "nose_pitch_deg",
	"slip_deg", "path_turn_deg", "lift_available", "g_load",
	"wing_pitch_deg", "tilt_l_deg", "tilt_r_deg", "sweep_deg", "head_roll_deg", "view_roll_deg",
	"view_pitch_deg", "arm_width", "wing_control", "drag_now", "drag_width", "thrust_ready", "thrust_used"]

var file: FileAccess
var path := ""
var _n := 0
var _t := 0.0
var _since_flush := 0.0


## Opens a new session file. mode: "xr" or "desktop".
func start(mode: String) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var d := Time.get_datetime_dict_from_system()
	path = "%s/session_%04d%02d%02d_%02d%02d%02d_%s.csv" % [DIR, d["year"], d["month"], d["day"], d["hour"], d["minute"], d["second"], mode]
	file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("SessionRecorder: cannot write %s" % path)
		return
	var cols := PackedStringArray(["t", "version", "tracked", "lt", "rt"])
	for k in POSE_KEYS:
		for a in ["px", "py", "pz", "qx", "qy", "qz", "qw"]:
			cols.append("%s_%s" % [k, a])
	cols.append_array(PackedStringArray(CTL_KEYS))
	cols.append_array(PackedStringArray(["x", "y", "z", "speed", "vertical_speed", "heading_deg", "yaw_rate_deg",
		"tangential_accel", "perched", "rings", "crash_state", "vignette", "altitude",
		"facing_deg", "dial", "view_pitch_share"]))
	file.store_line(",".join(cols))


## One tick from the rig: its input (poses in body space from iteration 4 on;
## facing_deg = the way the player physically faced in tracking space) and the controller's state.
func log_tick(rig: BirdRig, input: Dictionary, dt: float) -> void:
	_t += dt
	_n += 1
	if file == null or _n % EVERY != 0:
		return
	var vals := PackedStringArray([str(snappedf(_t, 0.001)), rig.version_id, "1" if input.get("tracked", false) else "0",
		str(snappedf(float(input.get("lt", 0.0)), 0.001)), str(snappedf(float(input.get("rt", 0.0)), 0.001))])
	for k in POSE_KEYS:
		var tr: Transform3D = input.get(k, Transform3D())
		var q := tr.basis.get_rotation_quaternion()
		for v in [tr.origin.x, tr.origin.y, tr.origin.z, q.x, q.y, q.z, q.w]:
			vals.append(str(snappedf(v, 0.0001)))
	var d: Dictionary = rig.controller.debug_state()
	for k in CTL_KEYS:
		vals.append(str(snappedf(float(d.get(k, 0.0)), 0.001)) if d.has(k) else "")
	var p := rig.global_position
	vals.append_array(PackedStringArray([str(snappedf(p.x, 0.01)), str(snappedf(p.y + 1.6, 0.01)), str(snappedf(p.z, 0.01)),
		str(snappedf(float(d["speed"]), 0.01)), str(snappedf(float(d["vertical_speed"]), 0.01)),
		str(snappedf(float(d["heading_deg"]), 0.01)), str(snappedf(float(d["yaw_rate_deg"]), 0.01)),
		str(snappedf(rig._tangential, 0.01)), "1" if rig.controller.perched else "0",
		str(rig.course.next_ring if rig.course else 0), rig.crash_state, str(snappedf(rig.vignette_radius, 0.01)),
		str(snappedf(rig.altitude, 0.1)), str(snappedf(rad_to_deg(rig.frame.yaw), 0.1)),
		"" if is_nan(rig.dial_value()) else str(rig.dial_value()),
		str(rig.cfg["view_pitch_share"]) if rig.cfg.has("view_pitch_share") else ""]))
	file.store_line(",".join(vals))
	_since_flush += dt * EVERY
	if _since_flush >= 2.0:
		file.flush()
		_since_flush = 0.0


func close() -> void:
	if file:
		file.close()
		file = null
