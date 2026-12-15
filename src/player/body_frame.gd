# PROTOTYPE - NOT FOR PRODUCTION
# Question: does the bird always fly the way the player physically faces?
# Date: 2026-12-15
class_name BodyFrame
extends RefCounted
## Maps tracking space (where the headset reports poses, its zero direction is
## arbitrary) to BODY space, where -Z is where the player faces and the head
## stands over the bird. Every version reads body-space poses, so "front" is
## always the player's own front (playtest 3: Luna stood 173 degrees away from
## tracking forward, so forward thrust pushed backwards).

## Tracking space -> body space; also the XROrigin3D's transform under the rig.
var xform := Transform3D()
## The player's facing in tracking space, radians, + = left of tracking forward.
var yaw := 0.0
## Where the head stood (tracking space, floor plane) when last aligned.
var pos := Vector3.ZERO


## Horizontal facing of a head pose, radians (+ = left).
static func facing(head: Transform3D) -> float:
	var f := -head.basis.z
	if Vector2(f.x, f.z).length() < 0.2:
		# Looking almost straight up or down: the top of the head shows the facing.
		f = head.basis.y * (1.0 if f.y < 0.0 else -1.0)
	return atan2(-f.x, -f.z)


## Makes the player's current facing and place the body's front and centre.
func align(head: Transform3D) -> void:
	yaw = facing(head)
	pos = Vector3(head.origin.x, 0.0, head.origin.z)
	_rebuild()


## On a perch: turns the front towards where the player faces (time constant
## tau). Returns the turn in radians; the rig adds it to the bird's heading so
## the world itself stays still.
func follow(head: Transform3D, tau: float, dt: float) -> float:
	var d := wrapf(facing(head) - yaw, -PI, PI) * (1.0 - exp(-dt / maxf(tau, 1e-4)))
	yaw = wrapf(yaw + d, -PI, PI)
	_rebuild()
	return d


func _rebuild() -> void:
	xform = Transform3D(Basis(Vector3.UP, -yaw), Vector3.ZERO) * Transform3D(Basis(), -pos)


## A copy of raw input with head and hands in body space.
func to_body(input: Dictionary) -> Dictionary:
	var out := input.duplicate()
	for k in ["head", "left", "right"]:
		if out.has(k):
			out[k] = xform * (out[k] as Transform3D)
	return out
