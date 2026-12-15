# PROTOTYPE - NOT FOR PRODUCTION
# Question: does RC-plane-style flight (arms roll, head points the nose) feel natural in VR?
# Date: 2026-12-15
class_name V3Controller
extends FlightController
## Version 3 (after playtest 2, Luna 2026-12-14): flies like an RC plane, then a bird.
## Arm tilt rolls the bird (fast), the head slowly points the nose (pitch) and
## adds a little rudder (yaw); turning comes mainly from bank. Right trigger
## thrusts forward and 30 degrees up in the bird's frame, left trigger glides,
## arm spread is grip, arms down by the sides is a still hover.
## Pipeline: V3PoseReader (poses -> readings) -> controls() -> V3FlightModel.

var reader: V3PoseReader
var model: V3FlightModel
## Readings and controls of the last tick (instruments, QA, session log).
var readings: Dictionary = {}
var controls: Dictionary = {}
var _desk_spread := 0.5
## Arm-level trim, degrees: the arm angle the player holds as "level" (like an
## RC plane's aileron trim). Only small, steady offsets inside the dead zone are
## absorbed, never a deliberate tilt.
var arm_trim_deg := 0.0


func setup(config: Dictionary) -> void:
	super.setup(config)
	reader = V3PoseReader.new(cfg)
	model = V3FlightModel.new(cfg)
	readings = neutral_readings()
	controls = controls_from(readings)


func perch(new_heading: float) -> void:
	# The arm-span calibration is kept across perches (respawns): the player's
	# reach does not change.
	model.perch(new_heading)
	arm_trim_deg = 0.0
	_sync()


func start_flying(speed: float) -> void:
	model.start_flying(speed)
	_sync()


## Readings of a player standing still: arms down, head forward.
static func neutral_readings() -> Dictionary:
	return {"spread": 0.2, "raised": 0.0, "rest": 1.0, "arm_deg": 0.0, "arm_authority": 0.0,
		"head_pitch_deg": 0.0, "head_yaw_deg": 0.0, "lt": 0.0, "rt": 0.0}


## Shrinks x towards zero by deadzone, keeping its sign.
static func dead(x: float, deadzone: float) -> float:
	return signf(x) * maxf(0.0, absf(x) - deadzone)


## Readings -> model controls (all gains and dead zones from the tuning file).
func controls_from(r: Dictionary) -> Dictionary:
	var max_bank := _c("max_bank_deg")
	var bank := clampf(dead(r["arm_deg"], _c("arm_deadzone_deg")) * _c("roll_gain"), -max_bank, max_bank) \
		* float(r["arm_authority"])
	# The head only steers while the arms are up: resting is free look.
	var head_auth := float(r["raised"])
	var max_pitch := _c("max_pitch_deg")
	var pitch := clampf(dead(r["head_pitch_deg"], _c("head_pitch_deadzone_deg")) * _c("pitch_gain"),
		-max_pitch, max_pitch) * head_auth
	var yaw_in := clampf(dead(r["head_yaw_deg"], _c("head_yaw_deadzone_deg"))
		/ (_c("head_yaw_full_deg") - _c("head_yaw_deadzone_deg")), -1.0, 1.0)
	# Looking left (+ yaw) turns left (- rudder).
	var rudder := -yaw_in * _c("rudder_max_deg") * head_auth
	return {"bank_target_deg": bank, "pitch_target_deg": pitch, "rudder_deg_s": rudder,
		"spread": float(r["spread"]), "lt": float(r["lt"]), "rt": float(r["rt"]), "rest": float(r["rest"])}


func _c(k: String) -> float:
	return float(cfg[k])


## Desktop or QA intent in reading form; missing keys are neutral flight with arms out.
static func normalize_intent(it: Dictionary) -> Dictionary:
	var r := {"spread": 0.5, "raised": 1.0, "rest": 0.0, "arm_deg": 0.0, "arm_authority": 1.0,
		"head_pitch_deg": 0.0, "head_yaw_deg": 0.0, "lt": 0.0, "rt": 0.0}
	for k in it:
		if r.has(k):
			r[k] = float(it[k])
	r["rest"] = 1.0 - r["raised"]
	return r


func step(input: Dictionary, dt: float) -> Vector3:
	if input.has("intent"):
		readings = normalize_intent(input["intent"])
	elif not input.get("tracked", false):
		# Hands lost: glide straight on, nothing steers.
		readings = normalize_intent({"lt": 1.0, "arm_authority": 0.0})
	else:
		readings = reader.read(input["head"], input["left"], input["right"], float(input["lt"]), float(input["rt"]))
	_trim(dt)
	controls = controls_from(readings)
	model.step(controls, dt)
	# Forward is captured while standing on the perch, never from the launch
	# tick itself (a player looking down at the drop as they launch).
	if model.perched and not input.has("intent") and input.get("tracked", false):
		reader.follow_neutral(input["head"], dt)
	_sync()
	return velocity


## Follows small steady arm offsets (|arm - trim| < arm_trim_window_deg) while
## the arms are up, then reads the arm angle relative to that trim.
func _trim(dt: float) -> void:
	var a := float(readings["arm_deg"])
	if not model.perched and float(readings["arm_authority"]) > 0.5 and absf(a - arm_trim_deg) < _c("arm_trim_window_deg"):
		arm_trim_deg += (a - arm_trim_deg) * (1.0 - exp(-dt / _c("arm_trim_tau_s")))
		arm_trim_deg = clampf(arm_trim_deg, -_c("arm_trim_max_deg"), _c("arm_trim_max_deg"))
	readings["arm_deg"] = a - arm_trim_deg


## Makes where the player looks now their "forward".
func recenter(head: Transform3D) -> void:
	reader.capture_neutral(head)


func _sync() -> void:
	heading = model.heading
	yaw_rate = model.yaw_rate
	perched = model.perched
	velocity = model.velocity


func desktop_intent(_dt: float) -> Dictionary:
	if Input.is_physical_key_pressed(KEY_1):
		_desk_spread = 0.0
	elif Input.is_physical_key_pressed(KEY_2):
		_desk_spread = 0.5
	elif Input.is_physical_key_pressed(KEY_3):
		_desk_spread = 1.0
	var k := func(key: Key) -> float: return 1.0 if Input.is_physical_key_pressed(key) else 0.0
	return {
		"spread": _desk_spread,
		"arm_deg": (k.call(KEY_D) - k.call(KEY_A)) * 20.0,
		"head_pitch_deg": (k.call(KEY_S) - k.call(KEY_W)) * 30.0,
		"head_yaw_deg": (k.call(KEY_Q) - k.call(KEY_E)) * 30.0,
		"rt": k.call(KEY_SPACE),
		"lt": k.call(KEY_SHIFT),
	}


func hud_text() -> String:
	return ""


func launch_hint() -> String:
	return "Right trigger: fly.  Tilt arms: roll.  Look: point the nose.  Left trigger: glide.  Arms down: hover"


func telemetry(_prev_speed: float, _dt: float) -> Dictionary:
	return {
		"speed": model.velocity.length(),
		"tangential_accel": model.tangential_accel,
		"path_pitch_deg": rad_to_deg(model.pitch),
		"flap": 0,
	}


func debug_state() -> Dictionary:
	var d := super.debug_state()
	d["nose_pitch_deg"] = rad_to_deg(model.pitch)
	d["bank_deg"] = rad_to_deg(model.bank)
	d["thrust"] = model.thrust_level
	d["brake"] = model.brake_level
	d["glide"] = float(controls["lt"])
	d["wing"] = float(controls["spread"])
	d["rest"] = float(controls["rest"])
	d["bank_target_deg"] = float(controls["bank_target_deg"])
	d["pitch_target_deg"] = float(controls["pitch_target_deg"])
	d["rudder_deg_s"] = float(controls["rudder_deg_s"])
	d["arm_deg"] = float(readings["arm_deg"])
	d["arm_trim_deg"] = arm_trim_deg
	d["head_pitch_deg"] = float(readings["head_pitch_deg"])
	d["head_yaw_deg"] = float(readings["head_yaw_deg"])
	d["neutral_yaw_deg"] = reader.neutral_yaw_deg
	d["neutral_pitch_deg"] = reader.neutral_pitch_deg
	d["neutral_head"] = reader.neutral_head
	d["free_look_yaw_deg"] = float(cfg["head_yaw_deadzone_deg"])
	d["free_look_pitch_deg"] = float(cfg["head_pitch_deadzone_deg"])
	return d
