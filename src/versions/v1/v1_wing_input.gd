# PROTOTYPE - NOT FOR PRODUCTION
# v1 (frozen): kept unchanged in behaviour so it can run beside newer versions. Do not tune.
# Question: can arm-driven bird flight (flap, glide, bank, dive) feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-10
class_name V1WingInput
extends RefCounted
## Turns head and hand poses (in XROrigin3D space) into a flight intent.
##
## Arms out = wings open (glide). Hands together = tucked (dive).
## A fast downstroke of both hands after raising them = flap.
## Steering depends on the variant:
##   "arms": one hand lower than the other banks that way; tipping both hands
##           down dives, up climbs.
##   "head": tilt your head to bank, look down to dive (Eagle Flight style).

var cfg: Dictionary
var span_max := 0.0
var armed := true
var _last_l := Vector3.ZERO
var _last_r := Vector3.ZERO
var _has_last := false


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


static func shape(x: float, deadzone: float) -> float:
	var m := clampf((absf(x) - deadzone) / (1.0 - deadzone), 0.0, 1.0)
	return signf(x) * m


func compute(head: Transform3D, left: Transform3D, right: Transform3D, dt: float, steer: String) -> Dictionary:
	var l := left.origin
	var r := right.origin
	var sep := l.distance_to(r)
	# Auto-calibrate arm span: open wings = 85% of the widest span seen.
	span_max = maxf(span_max, sep)
	var open_d := maxf(c("open_dist_min"), span_max * c("open_frac"))
	var spread := clampf(inverse_lerp(c("tuck_dist"), open_d, sep), 0.0, 1.0)

	var bank := 0.0
	var pitch := 0.0
	if steer == "head":
		var roll_deg := rad_to_deg(-asin(clampf(head.basis.x.y, -1.0, 1.0)))
		bank = shape(clampf(roll_deg / c("head_bank_full_deg"), -1.0, 1.0), c("bank_deadzone"))
		var look_deg := rad_to_deg(asin(clampf(-head.basis.z.y, -1.0, 1.0)))
		pitch = shape(clampf(look_deg / c("head_pitch_full_deg"), -1.0, 1.0), c("pitch_deadzone"))
	else:
		# Left hand higher than right = right wing down = turn right.
		var tilt := (l.y - r.y) / maxf(sep, 0.3)
		bank = shape(clampf(tilt / c("bank_full"), -1.0, 1.0), c("bank_deadzone"))
		var fl := rad_to_deg(asin(clampf(-left.basis.z.y, -1.0, 1.0)))
		var fr := rad_to_deg(asin(clampf(-right.basis.z.y, -1.0, 1.0)))
		var hand_deg := (fl + fr) * 0.5 - c("pitch_neutral_deg")
		pitch = shape(clampf(hand_deg / c("pitch_full_deg"), -1.0, 1.0), c("pitch_deadzone"))

	# Flap: both hands sweep down fast after being raised near head height.
	# Re-arming needs the hands up again and not still moving down.
	var flap := 0.0
	var rearm_y := head.origin.y - c("rearm_below_head")
	var down_l := 0.0
	var down_r := 0.0
	if _has_last and dt > 0.0:
		down_l = (_last_l.y - l.y) / dt
		down_r = (_last_r.y - r.y) / dt
		if armed and down_l > c("flap_min_speed") and down_r > c("flap_min_speed"):
			flap = clampf(((down_l + down_r) * 0.5) / c("flap_full_speed"), 0.3, 1.0)
			armed = false
	if flap == 0.0 and l.y > rearm_y and r.y > rearm_y and down_l <= 0.2 and down_r <= 0.2:
		armed = true
	_last_l = l
	_last_r = r
	_has_last = true

	return {"spread": spread, "bank": bank, "pitch": pitch, "flap": flap}
