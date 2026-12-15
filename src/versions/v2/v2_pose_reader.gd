# PROTOTYPE - NOT FOR PRODUCTION
# Question: does trigger flight with arm-spread grip feel natural in VR?
# Date: 2026-12-15
class_name V2PoseReader
extends RefCounted
## Turns head and hand poses (XROrigin3D space) plus triggers into a v2 intent:
##   spread 0..1  arm spread = grip on the air (auto-calibrated span)
##   arm   -1..1  arm tilt, + = right (left hand higher banks right)
##   head  -1..1  head roll + head turn relative to the body, + = right
##   pitch -1..1  average forward tilt of both hands, + = nose up
##   lt, rt 0..1  triggers
##   look         head forward, rig space
##   rest  0..1   arms down by the sides: 1 = neutral (hover, no steering)
##
## Neutral pose (arms by the sides, head forward) must neither turn nor move:
## arm steering and nose pitch fade out as the arms come down or close, small
## arm and head offsets sit inside deadzones, and head yaw is measured from
## the player's own forward, captured while perched.

var cfg: Dictionary
var span_max := 0.0
## Head yaw (degrees, + = left) the player faces when standing neutral.
var neutral_yaw_deg := 0.0


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


static func shape(x: float, deadzone: float) -> float:
	var m := clampf((absf(x) - deadzone) / (1.0 - deadzone), 0.0, 1.0)
	return signf(x) * m


## Head yaw in degrees, + = looking left of the rig's forward.
static func head_yaw_deg(head: Transform3D) -> float:
	var fwd := -head.basis.z
	return rad_to_deg(atan2(-fwd.x, -fwd.z))


## Shrinks x towards zero by deadzone, keeping its sign.
static func dead(x: float, deadzone: float) -> float:
	return signf(x) * maxf(0.0, absf(x) - deadzone)


## Remembers where the player faces as their neutral (call while perched).
func capture_neutral(head: Transform3D) -> void:
	neutral_yaw_deg = head_yaw_deg(head)


## Reads one tick of poses and triggers.
func read(head: Transform3D, left: Transform3D, right: Transform3D, lt: float, rt: float) -> Dictionary:
	var l := left.origin
	var r := right.origin
	var sep := l.distance_to(r)
	span_max = maxf(span_max, sep)
	var open_d := maxf(c("open_dist_min"), span_max * c("open_frac"))
	var spread := clampf(inverse_lerp(c("tuck_dist"), open_d, sep), 0.0, 1.0)

	# How far the arms are raised: 1 = up for flight, 0 = hanging by the sides.
	var drop := head.origin.y - (l.y + r.y) * 0.5
	var raised := 1.0 - smoothstep(c("arms_raised_drop"), c("arms_rest_drop"), drop)
	# Arms only steer when raised and open; a fixed reference width stops a
	# small height difference between close hands from reading as a big tilt.
	var arm_authority := raised * smoothstep(c("arm_steer_spread_from"), c("arm_steer_spread_full"), spread)
	var tilt := (l.y - r.y) / maxf(sep, c("arm_tilt_min_sep"))
	var arm := shape(clampf(tilt / c("arm_tilt_full"), -1.0, 1.0), c("arm_deadzone")) * arm_authority

	var roll_deg := dead(rad_to_deg(-asin(clampf(head.basis.x.y, -1.0, 1.0))), c("head_roll_deadzone_deg"))
	var yaw_left_deg := dead(wrapf(head_yaw_deg(head) - neutral_yaw_deg, -180.0, 180.0), c("head_yaw_deadzone_deg"))
	var h := roll_deg / c("head_roll_full_deg") - yaw_left_deg / c("head_yaw_full_deg")

	var fl := rad_to_deg(asin(clampf(-left.basis.z.y, -1.0, 1.0)))
	var fr := rad_to_deg(asin(clampf(-right.basis.z.y, -1.0, 1.0)))
	var hand_deg := (fl + fr) * 0.5 - c("pitch_neutral_deg")
	var pitch := shape(clampf(hand_deg / c("hand_pitch_full_deg"), -1.0, 1.0), c("pitch_deadzone")) * raised

	return {"spread": spread, "arm": arm, "head": clampf(h, -1.0, 1.0), "pitch": pitch,
		"lt": clampf(lt, 0.0, 1.0), "rt": clampf(rt, 0.0, 1.0), "look": (-head.basis.z).normalized(),
		"rest": 1.0 - raised}
