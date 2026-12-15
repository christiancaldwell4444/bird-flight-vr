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

var cfg: Dictionary
var span_max := 0.0


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


static func shape(x: float, deadzone: float) -> float:
	var m := clampf((absf(x) - deadzone) / (1.0 - deadzone), 0.0, 1.0)
	return signf(x) * m


## Reads one tick of poses and triggers.
func read(head: Transform3D, left: Transform3D, right: Transform3D, lt: float, rt: float) -> Dictionary:
	var l := left.origin
	var r := right.origin
	var sep := l.distance_to(r)
	span_max = maxf(span_max, sep)
	var open_d := maxf(c("open_dist_min"), span_max * c("open_frac"))
	var spread := clampf(inverse_lerp(c("tuck_dist"), open_d, sep), 0.0, 1.0)

	var tilt := (l.y - r.y) / maxf(sep, 0.3)
	var arm := shape(clampf(tilt / c("arm_tilt_full"), -1.0, 1.0), c("arm_deadzone"))

	var roll_deg := rad_to_deg(-asin(clampf(head.basis.x.y, -1.0, 1.0)))
	var fwd := -head.basis.z
	# Heading convention: positive yaw looks left, so a right look is negative.
	var yaw_left_deg := rad_to_deg(atan2(-fwd.x, -fwd.z))
	var h := roll_deg / c("head_roll_full_deg") - yaw_left_deg / c("head_yaw_full_deg")

	var fl := rad_to_deg(asin(clampf(-left.basis.z.y, -1.0, 1.0)))
	var fr := rad_to_deg(asin(clampf(-right.basis.z.y, -1.0, 1.0)))
	var hand_deg := (fl + fr) * 0.5 - c("pitch_neutral_deg")
	var pitch := shape(clampf(hand_deg / c("hand_pitch_full_deg"), -1.0, 1.0), c("pitch_deadzone"))

	return {"spread": spread, "arm": arm, "head": clampf(h, -1.0, 1.0), "pitch": pitch,
		"lt": clampf(lt, 0.0, 1.0), "rt": clampf(rt, 0.0, 1.0), "look": fwd.normalized()}
