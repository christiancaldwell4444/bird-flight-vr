# PROTOTYPE - NOT FOR PRODUCTION
# Question: does tilting the controllers feel like pitching your wings?
# Date: 2026-12-19
class_name V5WingTilt
extends RefCounted
## Reads how far each hand has twisted its wing, in degrees, + = leading edge up
## (controller tipped back). Only rotation about the line between the hands
## counts, measured from the way that hand was held when the arms came up. So
## it does not matter where a controller points (in play they point 20 to 60
## degrees outwards) and raising an arm to bank never reads as a twist.
##
## The resting angle is captured over tilt_settle_s each time the arms come up
## (nothing happens meanwhile), follows the hands on a perch, and drifts slowly
## towards small steady offsets inside the dead zone.

var cfg: Dictionary
var _rest: Array[Quaternion] = [Quaternion(), Quaternion()]
var _trim := [0.0, 0.0]
var _settled := 0.0
var _have := false


func _init(config: Dictionary) -> void:
	cfg = config


func c(key: String) -> float:
	return float(cfg[key])


## Forgets the resting angle: the next arms-up captures it again.
func reset() -> void:
	_have = false
	_settled = 0.0
	_trim = [0.0, 0.0]


## Rotation of now relative to rest about axis, degrees.
static func twist_deg(now: Quaternion, rest: Quaternion, axis: Vector3) -> float:
	var q := now * rest.inverse()
	if q.w < 0.0:
		q = -q
	return rad_to_deg(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w))


## One tick. Returns the tilt of the left (x) and right (y) wing in degrees.
func read(left: Transform3D, right: Transform3D, raised: float, perched: bool, dt: float) -> Vector2:
	if raised < c("tilt_forget_raised"):
		reset()
		return Vector2.ZERO
	var now: Array[Quaternion] = [left.basis.get_rotation_quaternion(), right.basis.get_rotation_quaternion()]
	if perched or not _have:
		if _settled == 0.0:
			_rest = now
		var k := 1.0 - exp(-dt / c("tilt_capture_tau_s"))
		for i in 2:
			_rest[i] = _rest[i].slerp(now[i], k)
			_trim[i] = 0.0
		if raised > 0.9:
			_settled += dt
		_have = _settled >= c("tilt_settle_s")
		return Vector2.ZERO
	var line := right.origin - left.origin
	var axis := line.normalized() if Vector2(line.x, line.z).length() > 0.25 else Vector3.RIGHT
	var out := [0.0, 0.0]
	for i in 2:
		var a := _angle(now[i], i, axis)
		if absf(a - _trim[i]) < c("tilt_trim_window_deg"):
			_trim[i] = clampf(_trim[i] + (a - _trim[i]) * (1.0 - exp(-dt / c("tilt_trim_tau_s"))), -c("tilt_trim_max_deg"), c("tilt_trim_max_deg"))
		out[i] = a - _trim[i]
	return Vector2(out[0], out[1])


## Angle of hand i from its resting orientation (QA canaries override this).
func _angle(now: Quaternion, i: int, axis: Vector3) -> float:
	return twist_deg(now, _rest[i], axis)
