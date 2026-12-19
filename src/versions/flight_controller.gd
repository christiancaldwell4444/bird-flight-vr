# PROTOTYPE - NOT FOR PRODUCTION
# Question: can bird flight feel intuitive and enjoyable in VR without sickness?
# Date: 2026-12-15
class_name FlightController
extends RefCounted
## The contract every playable version implements (data/versions.json).
##
## BirdRig is version-agnostic: each tick it gathers raw input and calls step().
## A version owns how it reads that input and how it moves; nothing outside
## its folder depends on its internals, so a version can be frozen, replaced
## or dropped without touching the rest of the game.
##
## Raw input dictionary passed to step():
##   head, left, right : Transform3D in body space: -Z is where the player
##                       faces (src/player/body_frame.gd)
##   lt, rt            : trigger values 0..1
##   tracked           : bool, both hands tracked
##   intent            : optional Dictionary that bypasses pose reading
##                       (QA bots and the desktop keyboard)
##
## Comfort contract (design/ledger.md): only yaw is ever applied to the rig;
## heading and yaw_rate are what the rig applies.

## Merged tuning values for this version.
var cfg: Dictionary = {}
## Radians. 0 faces -Z. Positive yaw_rate turns right, which lowers heading.
var heading := 0.0
## Radians per second.
var yaw_rate := 0.0
## True while standing still on a perch (C8).
var perched := true
## World velocity returned by the last step().
var velocity := Vector3.ZERO


## Called once after construction with this version's tuning.
func setup(config: Dictionary) -> void:
	cfg = config


## Puts the bird on a perch facing new_heading: stationary until launch.
func perch(new_heading: float) -> void:
	perched = true
	heading = new_heading
	yaw_rate = 0.0
	velocity = Vector3.ZERO


## Advances one tick. Returns the world velocity to move the rig by.
func step(_input: Dictionary, _dt: float) -> Vector3:
	push_error("FlightController.step() not implemented")
	return Vector3.ZERO


## Keyboard intent for desktop quick looks; same shape as a bot intent.
func desktop_intent(_dt: float) -> Dictionary:
	return {}


## One HUD line describing the flight state (after the version label).
func hud_text() -> String:
	return ""


## Shown while perched: how to launch in this version.
func launch_hint() -> String:
	return ""


## Starts the bird flying straight ahead at speed (QA set-ups only).
func start_flying(_speed: float) -> void:
	perched = false


## On a perch: turns the bird's front by d radians (+ = left) as the player
## turns. Version models keep the heading themselves.
func turn_on_perch(d: float) -> void:
	heading += d
	var m: Variant = get("model")
	if m is Object:
		m.set("heading", heading)


## Takes over the full flight state of another controller of the same iteration
## (instant mid-air variant switch). False if this version cannot.
func adopt(_other: FlightController) -> bool:
	return false


## Makes where the player looks now their "forward" (versions whose head
## steers override this; the default does nothing).
func recenter(_head: Transform3D) -> void:
	pass


## Roll of the player's view, radians, + = right side down. Only versions with
## a logged override of comfort rule C1 return anything but 0 (ledger O2).
func view_roll() -> float:
	return 0.0


## Pitch of the player's view, radians, + = looking up. Only versions with a
## logged override of comfort rule C1 return anything but 0 (ledger O3).
func view_pitch() -> float:
	return 0.0


## What the perch tells the player to do to take off.
func perch_hint() -> String:
	return "Face where you want to go, then pull the right trigger"


## Sets the version's one live-tunable value (data/versions.json "dial").
func set_dial(key: String, value: float) -> void:
	cfg[key] = value


## Flight-instrument values for the shared overlay and session log. Versions
## add what they know (bank, nose pitch, thrust, brake, glide, wing, neutral
## head); the overlay shows whichever fields exist. Angles in degrees.
func debug_state() -> Dictionary:
	var horiz := Vector2(velocity.x, velocity.z).length()
	return {
		"speed": velocity.length(),
		"vertical_speed": velocity.y,
		"heading_deg": fposmod(-rad_to_deg(heading), 360.0),
		"yaw_rate_deg": rad_to_deg(yaw_rate),
		"path_pitch_deg": rad_to_deg(atan2(velocity.y, horiz)) if velocity.length() > 0.01 else 0.0,
		"velocity": velocity,
		"heading": heading,
	}


## Telemetry fields for the comfort lint and QA checks. Versions may override
## with their own exact values; the default derives them from velocity.
func telemetry(prev_speed: float, dt: float) -> Dictionary:
	var s := velocity.length()
	var horiz := Vector2(velocity.x, velocity.z).length()
	return {
		"speed": s,
		"tangential_accel": (s - prev_speed) / dt if not perched else 0.0,
		"path_pitch_deg": rad_to_deg(atan2(velocity.y, horiz)) if s > 0.01 else 0.0,
		"flap": 0,
	}

