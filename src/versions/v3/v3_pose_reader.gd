# PROTOTYPE - NOT FOR PRODUCTION
# Question: does RC-plane-style flight (arms roll, head points the nose) feel natural in VR?
# Date: 2026-12-15
class_name V3PoseReader
extends RefCounted
## Turns head and hand poses (XROrigin3D space) plus triggers into v3 readings:
##   spread 0..1      arm spread (auto-calibrated span): grip on the air
##   raised 0..1      1 = arms up for flight, 0 = hanging by the sides
##   rest 0..1        1 - raised: the neutral pose (hover, nothing steers)
##   arm_deg          angle of the line between the hands, + = left hand higher (bank right)
##   arm_authority    0..1: arm roll fades out as the arms come down or close
##   head_pitch_deg   head pitch from the player's neutral, + = looking up
##   head_yaw_deg     head yaw from the player's neutral, + = looking left
##   lt, rt 0..1      triggers
## The neutral (where "forward" is for the head) is captured while perched and
## can be recentred at any time.

var cfg: Dictionary
var span_max := 0.0
## Head yaw and pitch (degrees) the player holds as "forward".
var neutral_yaw_deg := 0.0
var neutral_pitch_deg := 0.0
## Head position (rig space) when neutral was captured.
var neutral_head := Vector3(0, 1.6, 0)
var _have_neutral := false


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Forgets the calibrated span (new perch).
func reset() -> void:
	span_max = 0.0


## Head yaw in degrees, + = looking left of the rig's forward.
static func head_yaw_deg(head: Transform3D) -> float:
	var fwd := -head.basis.z
	return rad_to_deg(atan2(-fwd.x, -fwd.z))


## Head pitch in degrees, + = looking up.
static func head_pitch_deg(head: Transform3D) -> float:
	return rad_to_deg(asin(clampf(-head.basis.z.y, -1.0, 1.0)))


## Makes where the player looks now their "forward". Pitch is limited to
## +-neutral_pitch_max_deg: forward is never far up or down.
func capture_neutral(head: Transform3D) -> void:
	neutral_yaw_deg = head_yaw_deg(head)
	neutral_pitch_deg = clampf(head_pitch_deg(head), -c("neutral_pitch_max_deg"), c("neutral_pitch_max_deg"))
	neutral_head = head.origin
	_have_neutral = true


## While perched: forward follows where the player faces, smoothed over
## neutral_follow_s so a glance does not move it.
func follow_neutral(head: Transform3D, dt: float) -> void:
	if not _have_neutral:
		capture_neutral(head)
		return
	var k := 1.0 - exp(-dt / c("neutral_follow_s"))
	neutral_yaw_deg += wrapf(head_yaw_deg(head) - neutral_yaw_deg, -180.0, 180.0) * k
	var p := clampf(head_pitch_deg(head), -c("neutral_pitch_max_deg"), c("neutral_pitch_max_deg"))
	neutral_pitch_deg += (p - neutral_pitch_deg) * k
	neutral_head = neutral_head.lerp(head.origin, k)


## Reads one tick of poses and triggers.
func read(head: Transform3D, left: Transform3D, right: Transform3D, lt: float, rt: float) -> Dictionary:
	var l := left.origin
	var r := right.origin
	var sep := l.distance_to(r)
	span_max = maxf(span_max, sep)
	var open_d := maxf(c("open_dist_min"), span_max * c("open_frac"))
	var spread := clampf(inverse_lerp(c("tuck_dist"), open_d, sep), 0.0, 1.0)

	var drop := head.origin.y - (l.y + r.y) * 0.5
	var raised := 1.0 - smoothstep(c("arms_raised_drop"), c("arms_rest_drop"), drop)
	var authority := raised * smoothstep(c("arm_roll_spread_from"), c("arm_roll_spread_full"), spread)
	var hsep := Vector2(l.x - r.x, l.z - r.z).length()
	var arm_deg := rad_to_deg(atan2(l.y - r.y, maxf(hsep, c("arm_min_sep"))))

	return {
		"spread": spread, "raised": raised, "rest": 1.0 - raised,
		"arm_deg": arm_deg, "arm_authority": authority,
		"head_pitch_deg": head_pitch_deg(head) - neutral_pitch_deg,
		"head_yaw_deg": wrapf(head_yaw_deg(head) - neutral_yaw_deg, -180.0, 180.0),
		"lt": clampf(lt, 0.0, 1.0), "rt": clampf(rt, 0.0, 1.0),
	}
