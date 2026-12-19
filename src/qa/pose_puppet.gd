# PROTOTYPE - NOT FOR PRODUCTION
# Question: do the controls do what the player's body says, through the real input path?
# Date: 2026-12-15
class_name PosePuppet
extends RefCounted
## Builds head and hand poses (XROrigin3D space) plus triggers from a plain pose
## description, with human proportions and seeded realism, so QA drives every
## version through the same input path as a player in a headset.
##
## Pose description keys (all optional):
##   arms          "out" (default) or "down" (hanging by the sides)
##   spread        0..1 for arms out (0 = hands together in front, 1 = full span)
##   arm_deg       angle of the line between the hands, + = left hand higher
##   head_yaw_deg  + = looking left of the body's forward
##   head_pitch_deg + = looking up
##   head_roll_deg + = head tilted towards the right shoulder
##   hand_pitch_deg + = both controllers tipped back (about the arm line)
##   sweep_deg      + = left hand forward, right hand back (arm line turned)
##   rt, lt        triggers 0..1
## The body may stand anywhere and face any way in tracking space (set facing_deg
## and stand), as a real player does. Realism (off with realism = false): up to
## 15 degrees more off that facing, hands sit 2-4 cm off, controllers hang at odd angles, tracking
## jitter (~3 mm, ~1 degree) and a slow head sway.

const EYE_HEIGHT := 1.6
## Bodies that sit: seed -> where the hands rest, eye height.
const SEATED := {6: ["lap", 1.18], 7: ["armrests", 1.25]}
const SHOULDER_WIDTH := 0.38
const ARM_LENGTH := 0.62
## Hand separation the v2/v3 readers treat as tucked and fully open (calibrated).
const TUCK_SEP := 0.3

var puppet_seed := 1
var realism := true
var rng := RandomNumberGenerator.new()
var body_yaw_deg := 0.0
## Which way the player physically stands facing, degrees left of tracking forward.
var facing_deg := 0.0
## Where the player stands on the floor, tracking space.
var stand := Vector3.ZERO
var hand_off_l := Vector3.ZERO
var hand_off_r := Vector3.ZERO
var hang_l := Vector3.ZERO
var hang_r := Vector3.ZERO
var sway_phase := 0.0
## How each controller rests in the hand with the arms out: in Luna's log of
## playtest 4 they point 20 to 60 degrees outwards and are tipped 0 to 30 back.
## Seated players: "" (standing), "lap" or "armrests" (where the hands rest).
var seat := ""
var eye := EYE_HEIGHT
var grip_l := Basis()
var grip_r := Basis()
## Multiplies the jitter amplitudes (jitter-rejection checks use 2+).
var jitter_scale := 1.0
## Separation of the hands at full span.
var full_sep := SHOULDER_WIDTH + 2.0 * ARM_LENGTH


func _init(p_seed: int = 1, p_realism: bool = true) -> void:
	puppet_seed = p_seed
	realism = p_realism
	rng.seed = p_seed
	if SEATED.has(p_seed):
		seat = SEATED[p_seed][0]
		eye = SEATED[p_seed][1]
	if realism:
		body_yaw_deg = rng.randf_range(-15.0, 15.0)
		# One hand sits 2-4 cm higher than the other, either side.
		var diff := rng.randf_range(0.02, 0.04) * (1.0 if rng.randf() < 0.5 else -1.0)
		var common := rng.randf_range(-0.03, 0.03)
		hand_off_l = Vector3(rng.randf_range(-0.02, 0.02), common + diff * 0.5, rng.randf_range(-0.03, 0.03))
		hand_off_r = Vector3(rng.randf_range(-0.02, 0.02), common - diff * 0.5, rng.randf_range(-0.03, 0.03))
		hang_l = Vector3(rng.randf_range(-60.0, -40.0), rng.randf_range(-15.0, 15.0), rng.randf_range(-25.0, 25.0))
		hang_r = Vector3(rng.randf_range(-60.0, -40.0), rng.randf_range(-15.0, 15.0), rng.randf_range(-25.0, 25.0))
		sway_phase = rng.randf_range(0.0, TAU)
		# Its own generator: the older versions' bodies stay exactly as they were.
		var g := RandomNumberGenerator.new()
		g.seed = p_seed + 1000
		grip_l = _rot_deg(Vector3(g.randf_range(0.0, 30.0), g.randf_range(20.0, 60.0), g.randf_range(-20.0, 20.0)))
		grip_r = _rot_deg(Vector3(g.randf_range(0.0, 30.0), g.randf_range(-60.0, -20.0), g.randf_range(-20.0, 20.0)))
	else:
		hang_l = Vector3(-50, 0, 0)
		hang_r = Vector3(-50, 0, 0)


## Hand separation that the v2/v3 readers read as this spread once calibrated.
func sep_for_spread(s: float) -> float:
	var open_d := maxf(0.9, full_sep * 0.85)
	return lerpf(TUCK_SEP, open_d, clampf(s, 0.0, 1.0))


func _jit_pos() -> Vector3:
	if not realism:
		return Vector3.ZERO
	var a := 0.003 * jitter_scale
	return Vector3(rng.randfn(0.0, a), rng.randfn(0.0, a), rng.randfn(0.0, a))


func _jit_rot() -> Basis:
	if not realism:
		return Basis()
	var a := deg_to_rad(1.0) * jitter_scale
	return Basis.from_euler(Vector3(rng.randfn(0.0, a), rng.randfn(0.0, a), rng.randfn(0.0, a)))


func _rot_deg(e: Vector3) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))


## Raw input (the FlightController.step() shape) for pose p at time t seconds.
func input(p: Dictionary, t: float) -> Dictionary:
	var body := Basis(Vector3.UP, deg_to_rad(body_yaw_deg + facing_deg))
	var yaw := float(p.get("head_yaw_deg", 0.0))
	var pitch := float(p.get("head_pitch_deg", 0.0))
	var roll := float(p.get("head_roll_deg", 0.0))
	if realism:
		yaw += 1.5 * sin(t * TAU / 4.3 + sway_phase)
		pitch += 1.0 * sin(t * TAU / 5.1 + sway_phase * 1.7)
	# Yaw (+ left), then pitch (+ up), then roll (+ right ear down).
	var hb := body * Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(pitch)) \
		* Basis(Vector3.FORWARD, deg_to_rad(roll))
	var head := Transform3D(hb * _jit_rot(), body * Vector3(0, eye, 0) + _jit_pos())

	var lp: Vector3
	var rp: Vector3
	var lb: Basis
	var rb: Basis
	var hp := float(p.get("hand_pitch_deg", 0.0))
	var tip := Basis(Vector3.RIGHT, deg_to_rad(hp))
	if p.get("arms", "out") == "down":
		lp = Vector3(-0.2, 0.86, 0.05)
		rp = Vector3(0.2, 0.86, 0.05)
		if seat != "":
			var rest := Vector3(0.12, eye - 0.55, -0.25) if seat == "lap" else Vector3(0.29, eye - 0.5, -0.15)
			lp = Vector3(-rest.x, rest.y, rest.z)
			rp = rest
		lb = tip * _rot_deg(hang_l)
		rb = tip * _rot_deg(hang_r)
	else:
		var half := sep_for_spread(float(p.get("spread", 0.5))) * 0.5
		var a := deg_to_rad(float(p.get("arm_deg", 0.0)))
		var center := Vector3(0, eye - float(p.get("drop", 0.3)), -0.25)
		var line := Basis(Vector3.UP, deg_to_rad(-float(p.get("sweep_deg", 0.0)))) * Vector3(half * cos(a), -half * sin(a), 0)
		lp = center - line
		rp = center + line
		lb = Basis(Vector3.FORWARD, a) * tip * grip_l
		rb = Basis(Vector3.FORWARD, a) * tip * grip_r
	lp += hand_off_l
	rp += hand_off_r
	head.origin += stand
	return {
		"head": head,
		"left": Transform3D(body * lb * _jit_rot(), stand + body * lp + _jit_pos()),
		"right": Transform3D(body * rb * _jit_rot(), stand + body * rp + _jit_pos()),
		"lt": float(p.get("lt", 0.0)), "rt": float(p.get("rt", 0.0)), "tracked": true,
	}
